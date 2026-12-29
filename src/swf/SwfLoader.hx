package swf;
import display.Affine2D;
import display.filter.ColorMatrix;
import format.abc.Data.ABCData;
import format.abc.Reader;
import format.swf.Data.CXA;
import format.swf.Data.Matrix;
import format.swf.Reader as SwfReader2;
import format.swf.Tools;
import format.tools.Inflate;
import haxe.crypto.Adler32;
import haxe.zip.Uncompress;
import swf.vendor.lzma.LzmaAlone;

import format.swf.Data;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.io.BytesInput;
import swf.SwfModel.SwfFrame;
import swf.SwfModel.SwfImportedSymbol;
import swf.SwfModel.SwfLibraryLink;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfPlacement;
import swf.SwfModel.SwfScript;
import swf.SwfModel.SwfSoundEvent;
import swf.SwfModel.SwfSymbol;
import display.filter.ColorMatrix.ColorMatrixOps;

/** Loads SWF tags into a backend-independent symbol and timeline model. */
class SwfLoader {
	static inline var IMPORT_ASSETS = 57;
	static inline var IMPORT_ASSETS2 = 71;
	static inline var START_SOUND = 15;
	static inline var START_SOUND2 = 89;
	static inline var DEFINE_FONT_NAME = 88;
	static inline var DEFINE_BITS_JPEG4 = 90;
	static inline var DEFINE_FONT4 = 91;
	static inline var TWIPS_PER_PIXEL = 20.0;

	public static function load(bytes:Bytes, ?resolveLibrary:String->Null<Bytes>):SwfMovie
		return loadInternal(bytes, resolveLibrary, new Map());

	static function loadInternal(bytes:Bytes, resolveLibrary:String->Null<Bytes>, activeLibraries:Map<String, Bool>):SwfMovie {
		var normalized = normalize(bytes);
		var reader = new SwfReader(new BytesInput(normalized));
		var header = reader.readHeader();
		var tags = reader.readTagList();
		var movie = new SwfMovie(header);
		indexTags(movie, tags);
		movie.frames = parseTimeline(tags);
		for (tag in tags) switch (tag) {
			case TUnknown(86,payload): readScenes(movie,payload);
			default:
		}

		if (resolveLibrary != null) {
			var urls:Map<String, Bool> = new Map();
			for (link in movie.libraryLinks) urls.set(link.url, true);
			for (url in urls.keys()) {
				var library:Null<SwfMovie> = null;
				if (!activeLibraries.exists(url)) {
					var libraryBytes = resolveLibrary(url);
					if (libraryBytes != null) {
						activeLibraries.set(url, true);
						library = loadInternal(libraryBytes, resolveLibrary, activeLibraries);
						activeLibraries.remove(url);
						movie.libraries.set(url, library);
					}
				}
				if (library == null) library = movie.libraries.get(url);
				for (imported in importsForUrl(tags, url)) {
					var externalId:Null<Int> = library == null ? null : library.exportedSymbols.get(imported.name);
					movie.importedSymbols.set(imported.localId,
						new SwfImportedSymbol(new SwfLibraryLink(url, imported.name, imported.localId), library, externalId));
				}
			}
		}
		return movie;
	}

	public static function parseABC(script:SwfScript):ABCData {
		if (script == null || script.abcBytes == null) throw "DoABC script is null";
		return new Reader(new BytesInput(script.abcBytes)).read();
	}

	public static function matrixToAffine(matrix:Matrix):Affine2D {
		var sx = matrix != null && matrix.scale != null ? matrix.scale.x : 1.0;
		var sy = matrix != null && matrix.scale != null ? matrix.scale.y : 1.0;
		var rs0 = matrix != null && matrix.rotate != null ? matrix.rotate.rs0 : 0.0;
		var rs1 = matrix != null && matrix.rotate != null ? matrix.rotate.rs1 : 0.0;
		var tx = matrix == null || matrix.translate == null ? 0.0 : matrix.translate.x / TWIPS_PER_PIXEL;
		var ty = matrix == null || matrix.translate == null ? 0.0 : matrix.translate.y / TWIPS_PER_PIXEL;
		return {a: sx, b: rs0, c: rs1, d: sy, x: tx, y: ty};
	}

	static function normalize(bytes:Bytes):Bytes {
		if (bytes == null || bytes.length < 8) throw "Invalid SWF: header is truncated";
		var signature = bytes.getString(0, 3);
		var version = bytes.get(3);
		var declaredLength = readUInt32LE(bytes, 4);
		var body = switch (signature) {
			case "FWS": bytes.sub(8, bytes.length - 8);
			case "CWS": decompressCws(bytes, declaredLength - 8);
			case "ZWS": decompressZws(bytes, declaredLength);
			default: throw 'Invalid SWF signature: $signature';
		};
		if (body.length + 8 != declaredLength) throw "Invalid SWF: declared file length does not match decompressed data";
		var headerBytes = movieHeaderLength(body);
		var tags = normalizeTagList(body, headerBytes, body.length);
		var output = new BytesOutput();
		output.writeString("FWS");
		output.writeByte(version);
		output.writeInt32(headerBytes + tags.length + 8);
		output.write(body.sub(0, headerBytes));
		output.write(tags);
		return output.getBytes();
	}

	static function decompressCws(bytes:Bytes, expected:Int):Bytes {
		#if (hl || eval)
		if (bytes.length < 10 || expected <= 0) throw "Invalid CWS header";
		var cmf = bytes.get(8), flags = bytes.get(9);
		if ((cmf & 15) != 8 || cmf > 0x78 || (flags & 32) != 0 || ((cmf << 8) + flags) % 31 != 0)
			throw "Invalid CWS zlib header";
		var pos = 10;
		var output = new BytesOutput();
		var buffer = Bytes.alloc(65536);
		var inflater = new Uncompress(-15);
		try {
			inflater.setFlushMode(SYNC);
			while (pos < bytes.length) {
				var part = inflater.execute(bytes, pos, buffer, 0);
				pos += part.read;
				if (part.write > expected - output.length) throw "Invalid CWS: data exceeds declared length";
				output.writeBytes(buffer, 0, part.write);
				if (part.done) break;
				if (part.read == 0 && part.write == 0) throw "Invalid CWS: incomplete DEFLATE stream";
			}
		} catch (error:Dynamic) {
			inflater.close();
			throw error;
		}
		inflater.close();
		var remaining = bytes.length - pos;
		if (remaining < 3 || output.length != expected) throw "Invalid CWS: truncated stream or length mismatch";
		var body = output.getBytes();
		var checksum = Adler32.make(body);
		for (i in 0...(remaining == 3 ? 3 : 4))
			if (bytes.get(pos + i) != ((checksum >>> (24 - i * 8)) & 255)) throw "Invalid CWS: Adler-32 mismatch";
		return body;
		#else
		return Inflate.run(bytes.sub(8, bytes.length - 8));
		#end
	}

	static function decompressZws(bytes:Bytes, declaredLength:Int):Bytes {
		if (bytes.length < 17) throw "Invalid ZWS: header is truncated";
		if (declaredLength <= 8) throw "Invalid ZWS: invalid uncompressed length";
		var compressedLength = readUInt32LE(bytes, 8);
		var payloadLength = bytes.length - 17;
		if (compressedLength != payloadLength && compressedLength != payloadLength + 5)
			throw 'Invalid ZWS: compressed length mismatch ${compressedLength} != ${payloadLength}';
		return LzmaAlone.decodeRaw(bytes, 12, declaredLength - 8);
	}

	static function movieHeaderLength(body:Bytes):Int {
		if (body.length < 1) throw "Invalid SWF: missing movie header";
		var rectBits = body.get(0) >> 3;
		var length = Std.int((5 + 4 * rectBits + 7) / 8) + 4;
		if (length > body.length) throw "Invalid SWF: truncated movie header";
		return length;
	}

	static function normalizeTagList(bytes:Bytes, start:Int, end:Int, nested:Bool = false):Bytes {
		var pos = start;
		var output = new BytesOutput();
		var hasEnd = false;
		while (pos < end) {
			if (pos + 2 > end) throw "Invalid SWF: truncated tag header";
			var header = bytes.get(pos) | (bytes.get(pos + 1) << 8);
			pos += 2;
			var tagId = header >> 6;
			var length = header & 63;
			if (length == 63) {
				if (pos + 4 > end) throw "Invalid SWF: truncated extended tag length";
				length = readUInt32LE(bytes, pos);
				pos += 4;
			}
			if (length < 0 || length > end - pos) throw 'Invalid SWF: tag $tagId exceeds its containing timeline';
			if ((tagId == 59 && length == 0) || (nested && length >= 2 && length <= 4 && isDefinitionStub(tagId))) {
				pos += length;
				continue;
			}
			var payload = bytes.sub(pos, length);
			pos += length;
			if (tagId == 39) {
				if (length < 4) throw "Invalid SWF: short DefineSprite tag";
				payload = concat(payload.sub(0, 4), normalizeTagList(payload, 4, payload.length, true));
			}
			writeTag(output, tagId, payload);
			if (tagId == 0) {
				hasEnd = true;
				if (pos < end) output.write(bytes.sub(pos, end - pos));
				break;
			}
		}
		if (!hasEnd) output.writeUInt16(0);
		return output.getBytes();
	}

	static function isDefinitionStub(tagId:Int):Bool return switch (tagId) {
		case 2, 22, 32, 83, 46, 84,
			6, 20, 21, 35, 36,
			10, 13, 48, 62, 75, 91,
			34, 39: true;
		default: false;
	}

	static function writeTag(output:BytesOutput, tagId:Int, payload:Bytes):Void {
		if (payload.length < 63) output.writeUInt16((tagId << 6) | payload.length);
		else {
			output.writeUInt16((tagId << 6) | 63);
			output.writeInt32(payload.length);
		}
		output.write(payload);
	}

	static function readUInt32LE(bytes:Bytes, pos:Int):Int
		return bytes.get(pos) | (bytes.get(pos + 1) << 8) | (bytes.get(pos + 2) << 16) | (bytes.get(pos + 3) << 24);

	static function concat(a:Bytes, b:Bytes):Bytes {
		var output = new BytesOutput();
		output.write(a);
		output.write(b);
		return output.getBytes();
	}

	public static function decodeSwfString(bytes:Bytes, pos:Int, len:Int):String {
		if (bytes == null || len <= 0 || pos < 0 || pos >= bytes.length)
			return "";
		var maxLen = bytes.length - pos;
		var actualLen = len < maxLen ? len : maxLen;
		while (actualLen > 0 && bytes.get(pos + actualLen - 1) == 0)
			actualLen--;
		if (actualLen <= 0)
			return "";
		var decoded:Null<String> = try bytes.getString(pos, actualLen) catch (_:Dynamic) null;
		if (decoded != null && decoded != "")
			return decoded;
		var buf = new StringBuf();
		for (k in 0...actualLen) {
			var b = bytes.get(pos + k);
			if (b >= 0x20 && b < 0x7F)
				buf.addChar(b);
		}
		return buf.toString();
	}

	/** DefineSceneAndFrameLabelData uses EncodedU32 offsets. Ignore malformed metadata atomically. */
	static function readScenes(movie:SwfMovie, bytes:Bytes):Void {
		var pos = 0;
		function uint():Int {
			var result = 0;
			for (i in 0...5) {
				if (pos >= bytes.length) throw "truncated scene tag";
				var b = bytes.get(pos++);
				if (i == 4 && b > 7) throw "oversized scene offset";
				result |= (b & 127) << (7*i);
				if (b < 128) return result;
			}
			throw "invalid scene offset";
		}
		function table(scenes:Bool):Array<{offset:Int,name:String}> {
			var count = uint();
			if (count > (bytes.length-pos)/2 || count > 65536) throw "invalid scene count";
			var result = [], last = -1;
			for (i in 0...count) {
				var offset = uint(), begin = pos;
				if (offset >= movie.frames.length || (scenes && (offset <= last || (i == 0 && offset != 0)))) throw "invalid scene frame";
				while (pos < bytes.length && bytes.get(pos) != 0) pos++;
				if (pos == bytes.length) throw "unterminated scene";
				result.push({offset:offset,name:bytes.getString(begin,pos-begin)});
				pos++;
				last = offset;
			}
			return result;
		}
		if (movie.scenes.length > 0) return;
		try {
			var scenes = table(true), labels = table(false);
			for (s in scenes) movie.scenes.push(s);
			for (item in labels) {
				var frame = movie.frames[item.offset];
				if (frame.label == null) movie.frames[item.offset] = new SwfFrame(frame.index,item.name,frame.placements,frame.scripts,frame.sounds);
			}
		} catch (_:Dynamic) {}
	}

	static function indexTags(movie:SwfMovie, tags:Array<SWFTag>):Void {
		var pendingFontNames:Map<Int, String> = new Map();
		for (tag in tags) {
			switch (tag) {
				case TClip(id, _, nested):
					var symbol = new SwfSymbol(id, tag);
					symbol.frames = parseTimeline(nested);
					movie.symbols.set(id, symbol);
					indexTags(movie, nested);
				case TButton(id, _, records):
					var btnSym = new SwfSymbol(id, tag);
					var built = SwfTextButtonDecoder.buildButtonFrames(records);
					btnSym.frames = built.frames;
					btnSym.buttonHitPlacements = built.hitPlacements;
					btnSym.isButton = true;
					movie.symbols.set(id, btnSym);
				case TShape(id, _), TMorphShape(id, _), TFont(id, _), TFontInfo(id, _), TBinaryData(id, _):
					movie.symbols.set(id, new SwfSymbol(id, tag));
				case TBitsLossless(data), TBitsLossless2(data):
					movie.symbols.set(data.cid, new SwfSymbol(data.cid, tag));
				case TJPEGTables(data): movie.jpegTables = data;
				case TBitsJPEG(id, _):
					movie.symbols.set(id, new SwfSymbol(id, tag));
				case TSound(data):
					movie.symbols.set(data.sid, new SwfSymbol(data.sid, tag));
				case TExport(exports):
					for (asset in exports) movie.exportedSymbols.set(asset.name, asset.cid);
				case TExportAssets(symbols):
					for (asset in symbols) movie.exportedSymbols.set(asset.className, asset.cid);
				case TSymbolClass(symbols):
					for (symbol in symbols) {
						movie.classSymbols.set(symbol.cid, symbol.className);
						if (symbol.className != null) {
							var cleanName = StringTools.trim(symbol.className);
							if (cleanName != "")
								movie.symbolClasses.set(cleanName, symbol.cid);
						}
					}
				case TActionScript3(abcBytes, context):
					movie.scripts.push(new SwfScript(abcBytes, context == null ? 0 : context.id,
						context == null ? "" : context.label));
				case TUnknown(tagId, payload) if (tagId == DEFINE_FONT4):
					if (payload != null && payload.length >= 4) {
						var cid = payload.get(0) | (payload.get(1) << 8);
						var flags = payload.get(2);
						var hasFontData = (flags & 4) != 0;
						var isItalic = (flags & 2) != 0;
						var isBold = (flags & 1) != 0;
						var nulPos = 3;
						while (nulPos < payload.length && payload.get(nulPos) != 0)
							nulPos++;
						var fname = decodeSwfString(payload, 3, nulPos - 3);
						var f4Tag = TFont(cid, FDFont3({
							shiftJIS: false,
							isSmall: false,
							isANSI: false,
							isItalic: isItalic,
							isBold: isBold,
							language: LangCode.LCNone,
							name: fname,
							glyphs: [],
							layout: null
						}));
						var fSym = new SwfSymbol(cid, f4Tag);
						if (fname != "")
							fSym.displayFontName = fname;
						var dataPos = nulPos + 1;
						if (hasFontData && dataPos < payload.length)
							fSym.embeddedFontData = payload.sub(dataPos, payload.length - dataPos);
						movie.symbols.set(cid, fSym);
					}
				case TUnknown(tagId, payload) if (tagId == DEFINE_FONT_NAME):
					if (payload != null && payload.length >= 3) {
						var cid = payload.get(0) | (payload.get(1) << 8);
						var nulPos = 2;
						while (nulPos < payload.length && payload.get(nulPos) != 0)
							nulPos++;
						var dname = decodeSwfString(payload, 2, nulPos - 2);
						if (dname != "")
							pendingFontNames.set(cid, dname);
					}
				case TUnknown(tagId, payload) if (tagId == SwfTextButtonDecoder.DEFINE_TEXT || tagId == SwfTextButtonDecoder.DEFINE_TEXT2):
					try {
						var runs = [];
						var shapeTag = SwfTextButtonDecoder.parseStaticTextAsShape(movie, tagId, payload, runs);
						if (shapeTag != null) switch (shapeTag) {
							case TShape(sid, _):
								var staticTextSym = new SwfSymbol(sid, shapeTag);
								staticTextSym.isStaticText = true;
								staticTextSym.staticRuns = runs;
								movie.symbols.set(sid, staticTextSym);
							default:
						}
					} catch (_:Dynamic) {}
				case TUnknown(tagId, payload) if (tagId == SwfTextButtonDecoder.DEFINE_EDIT_TEXT):
					try {
						var def = SwfTextButtonDecoder.parseEditText(payload);
						if (def != null) {
							var editSym = new SwfSymbol(def.characterId, tag);
							editSym.editText = def;
							movie.symbols.set(def.characterId, editSym);
						}
					} catch (_:Dynamic) {}
				case TUnknown(tagId, payload) if (tagId == DEFINE_BITS_JPEG4):
					if (payload != null && payload.length >= 8) {
						try {
							var jIn = new BytesInput(payload);
							var cid = jIn.readUInt16();
							var alphaOffset = jIn.readInt32();
							jIn.readUInt16();
							if (alphaOffset >= 0 && 8 + alphaOffset <= payload.length) {
								var imgData = jIn.read(alphaOffset);
								var alphaData = jIn.read(payload.length - 8 - alphaOffset);
								var jpegTag = TBitsJPEG(cid, JDJPEG3(imgData, alphaData));
								movie.symbols.set(cid, new SwfSymbol(cid, jpegTag));
							}
						} catch (_:Dynamic) {}
					}
				case TUnknown(tagId, payload) if (tagId == IMPORT_ASSETS || tagId == IMPORT_ASSETS2):
					var parsed = parseImportAssets(tagId, payload);
					for (asset in parsed.assets)
						movie.libraryLinks.push(new SwfLibraryLink(parsed.url, asset.name, asset.localId));
				default:
			}
		}
		for (cid => dname in pendingFontNames) {
			var sym = movie.symbols.get(cid);
			if (sym != null && (sym.displayFontName == null || sym.displayFontName == ""))
				sym.displayFontName = dname;
		}
	}

	static function parseImportAssets(tagId:Int, payload:Bytes):{url:String, assets:Array<{name:String, localId:Int}>} {
		var input = new BytesInput(payload);
		var url = input.readUntil(0);
		if (tagId == IMPORT_ASSETS2) input.read(2);
		var count = input.readUInt16();
		var assets = [];
		for (_ in 0...count) {
			var localId = input.readUInt16();
			var name = input.readUntil(0);
			assets.push({name: name, localId: localId});
		}
		return {url: url, assets: assets};
	}

	static function importsForUrl(tags:Array<SWFTag>, url:String):Array<{name:String, localId:Int}> {
		var found = [];
		for (tag in tags) switch (tag) {
			case TUnknown(tagId, payload) if (tagId == IMPORT_ASSETS || tagId == IMPORT_ASSETS2):
				var parsed = parseImportAssets(tagId, payload);
				if (parsed.url == url) for (asset in parsed.assets) found.push(asset);
			case TClip(_, _, children):
				for (asset in importsForUrl(children, url)) found.push(asset);
			default:
		}
		return found;
	}

	static function parseTimeline(tags:Array<SWFTag>):Array<SwfFrame> {
		var frames:Array<SwfFrame> = [];
		var displayList:Map<Int, SwfPlacement> = new Map();
		var nextInstanceId = 0;
		var label:Null<String> = null;
		var frameScripts:Array<Bytes> = [];
		var sounds:Array<SwfSoundEvent> = [];
		for (tag in tags) {
			switch (tag) {
				case TPlaceObject2(po), TPlaceObject3(po):
					var old = displayList.get(po.depth);
					if (po.cid != null || old != null) {
						var instanceId = po.cid != null ? nextInstanceId++ : old.instanceId;
						var extra = Std.downcast(po, ExtendedPlacement);
						var visible = extra == null ? null : extra.visible;
						if (visible == null && po.move && old != null) visible = old.visible;
						var placement = new SwfPlacement(po.depth,
							po.cid == null ? old.characterId : po.cid,
							instanceId,
							po.instanceName == null && po.move && old != null ? old.instanceName : po.instanceName,
							po.matrix == null && po.move && old != null ? cloneMatrix(old.transform) : matrixToAffine(po.matrix),
							po.color == null && po.move && old != null ? old.alpha : alphaFromColor(po.color),
							po.ratio == null && po.move && old != null ? old.ratio : (po.ratio == null ? 0 : po.ratio),
							po.clipDepth == null && po.move && old != null ? old.clipDepth : po.clipDepth,
							po.blendMode == null && po.move && old != null ? old.blendMode : po.blendMode,
							po.filters == null && po.move && old != null ? old.filters :
								(po.filters == null ? null : SwfFilterMapper.map(po.filters)),
							po.color == null && po.move && old != null ? old.colorTransform : colorTransformFromColor(po.color), visible);
						displayList.set(po.depth, placement);
					}
				case TRemoveObject2(depth): displayList.remove(depth);
				case TFrameLabel(frameLabel, _): label = frameLabel;
				case TDoActions(data): frameScripts.push(data);
				case TUnknown(tagId, data) if (tagId == START_SOUND || tagId == START_SOUND2):
					try sounds.push(new SwfSoundEvent(data, tagId == START_SOUND2))
					catch (error:Dynamic) trace('Invalid SWF sound tag $tagId on frame ${frames.length + 1}: $error');
				case TShowFrame:
					var depths = [for (depth in displayList.keys()) depth];
					depths.sort(Reflect.compare);
					var placements = [for (depth in depths) displayList.get(depth).copy()];
					frames.push(new SwfFrame(frames.length, label, placements, frameScripts, sounds));
					label = null;
					frameScripts = [];
					sounds = [];
				default:
			}
		}
		return frames;
	}

	static function cloneMatrix(m:Affine2D):Affine2D
		return {a: m.a, b: m.b, c: m.c, d: m.d, x: m.x, y: m.y};

	static function alphaFromColor(color:Null<CXA>):Float {
		if (color == null || color.mult == null) return 1.0;
		return color.mult.a / 256.0;
	}

	static function colorTransformFromColor(color:Null<CXA>):Null<ColorMatrix> {
		if (color == null) return null;
		var mult = color.mult;
		var add = color.add;
		var red = mult == null ? 1.0 : mult.r / 256.0;
		var green = mult == null ? 1.0 : mult.g / 256.0;
		var blue = mult == null ? 1.0 : mult.b / 256.0;
		var addRed = add == null ? 0.0 : add.r;
		var addGreen = add == null ? 0.0 : add.g;
		var addBlue = add == null ? 0.0 : add.b;
		var addAlpha = add == null ? 0.0 : add.a;
		if (red == 1 && green == 1 && blue == 1 && addRed == 0 && addGreen == 0 && addBlue == 0 && addAlpha == 0)
			return null;
		return ColorMatrixOps.fromMulAdd(red, green, blue, 1, addRed, addGreen, addBlue, addAlpha);
	}
}

private class ExtendedPlacement extends PlaceObject {
	public var visible:Null<Bool>;
}

private class SwfReader extends SwfReader2 {
	override public function readTag():SWFTag {
		var bi = Std.downcast(i, BytesInput);
		if (bi != null) {
			var savedPos = bi.position;
			var h = bi.readUInt16();
			var id = h >> 6;
			if (id == 82) {
				var len = h & 63;
				if (len == 63) len = bi.readInt32();
				var payload = bi.read(len);
				if (payload.length < 5)
					return TActionScript3(Bytes.alloc(0), {id: 0, label: ""});
				var flagsId = payload.getInt32(0);
				var nulPos = 4;
				while (nulPos < payload.length && payload.get(nulPos) != 0)
					nulPos++;
				var label = try payload.getString(4, nulPos - 4) catch (_:Dynamic) "";
				var abcStart = nulPos < payload.length ? nulPos + 1 : payload.length;
				return TActionScript3(payload.sub(abcStart, payload.length - abcStart), {id: flagsId, label: label});
			}
			bi.position = savedPos;
		}
		return super.readTag();
	}

	override function readFontInfo(len:Int, ver:Int):SWFTag {
		var cid = i.readUInt16();
		var nameLen = i.readByte();
		var nameBytes = i.read(nameLen);
		var name = try nameBytes.toString() catch (_:Dynamic) "";

		bits.reset();
		bits.readBits(2);
		var isSmall = bits.readBit();
		var shiftJIS = bits.readBit();
		var isANSI = bits.readBit();
		var isItalic = bits.readBit();
		var isBold = bits.readBit();
		var hasWideCodes = bits.readBit();
		var language = if (ver == 2) readLanguage() else LangCode.LCNone;

		var headerUsed = (ver == 2 ? 5 : 4) + nameLen;
		var num_glyphs = len > headerUsed ? (len - headerUsed) : 0;
		var code_table = new Array<Int>();
		if (hasWideCodes) {
			num_glyphs >>= 1;
			for (_ in 0...num_glyphs)
				code_table.push(i.readUInt16());
		} else {
			for (_ in 0...num_glyphs)
				code_table.push(i.readByte());
		}

		var fi_data:FIData = {
			name: name,
			isSmall: isSmall,
			isItalic: isItalic,
			isBold: isBold,
			codeTable: code_table
		};

		return TFontInfo(cid, switch (ver) {
			case 1: FIDFont1(shiftJIS, isANSI, hasWideCodes, fi_data);
			case 2: FIDFont2(language, fi_data);
			default: throw error();
		});
	}

	override function readPlaceObject(v3:Bool):PlaceObject {
		if (!v3) return super.readPlaceObject(false);
		var f = i.readByte(), extra = i.readByte();
		var po = new ExtendedPlacement();
		po.depth = i.readUInt16();
		po.move = (f & 1) != 0;
		po.hasImage = (extra & 16) != 0;
		if ((extra & 8) != 0) po.className = i.readUntil(0);
		if ((f & 2) != 0) po.cid = i.readUInt16();
		if ((f & 4) != 0) po.matrix = readMatrix();
		if ((f & 8) != 0) po.color = readCXA();
		if ((f & 16) != 0) po.ratio = i.readUInt16();
		if ((f & 32) != 0) po.instanceName = i.readUntil(0);
		if ((f & 64) != 0) po.clipDepth = i.readUInt16();
		if ((extra & 1) != 0) po.filters = readFilters();
		if ((extra & 2) != 0) po.blendMode = readBlendMode();
		if ((extra & 4) != 0) po.bitmapCache = i.readByte();
		if ((extra & 32) != 0) po.visible = i.readByte() != 0;
		if ((extra & 64) != 0) readRGBA();
		if ((f & 128) != 0) po.events = readClipEvents();
		return po;
	}

	override function readShape(len:Int, ver:Int):SWFTag {
		var id = i.readUInt16();
		if (ver <= 3) {
			var bounds = readRect();
			var sws = readShapeWithStyle(ver);
			return TShape(id, switch (ver) {
				case 1: SHDShape1(bounds, sws);
				case 2: SHDShape2(bounds, sws);
				case 3: SHDShape3(bounds, sws);
				default: throw error();
			});
		}

		var shapeBounds = readRect();
		var edgeBounds = readRect();
		bits.reset();
		bits.readBits(5);
		var useWinding = bits.readBit();
		var useNonScalingStroke = bits.readBit();
		var useScalingStroke = bits.readBit();
		bits.reset();
		var shapes = readShapeWithStyle(ver);

		return TShape(id, SHDShape4({
			shapeBounds: shapeBounds,
			edgeBounds: edgeBounds,
			useWinding: useWinding,
			useNonScalingStroke: useNonScalingStroke,
			useScalingStroke: useScalingStroke,
			shapes: shapes
		}));
	}

	override function readShapeRecords(ver:Int):Array<ShapeRecord> {
		bits.reset();
		var fillBits = bits.readBits(4);
		var lineBits = bits.readBits(4);
		var recs = new Array<ShapeRecord>();
		do {
			if (bits.readBit()) {
				if (bits.readBit()) {
					var nbits = bits.readBits(4) + 2;
					var isGeneral = bits.readBit();
					var isVertical = (!isGeneral) ? bits.readBit() : false;
					var dx = (isGeneral || !isVertical) ? Tools.signExtend(bits.readBits(nbits), nbits) : 0;
					var dy = (isGeneral || isVertical) ? Tools.signExtend(bits.readBits(nbits), nbits) : 0;
					recs.push(SHREdge(dx, dy));
				} else {
					var nbits = bits.readBits(4) + 2;
					var cdx = Tools.signExtend(bits.readBits(nbits), nbits);
					var cdy = Tools.signExtend(bits.readBits(nbits), nbits);
					var adx = Tools.signExtend(bits.readBits(nbits), nbits);
					var ady = Tools.signExtend(bits.readBits(nbits), nbits);
					recs.push(SHRCurvedEdge(cdx, cdy, adx, ady));
				}
			} else {
				var flags = bits.readBits(5);
				if (flags == 0) {
					recs.push(SHREnd);
					break;
				} else {
					var cdata:ShapeChangeRec = {
						moveTo: null,
						fillStyle0: null,
						fillStyle1: null,
						lineStyle: null,
						newStyles: null
					};
					if ((flags & 1) != 0) {
						var mbits = bits.readBits(5);
						var dx = Tools.signExtend(bits.readBits(mbits), mbits);
						var dy = Tools.signExtend(bits.readBits(mbits), mbits);
						cdata.moveTo = {dx: dx, dy: dy};
					}
					if ((flags & 2) != 0) cdata.fillStyle0 = {idx: bits.readBits(fillBits)};
					if ((flags & 4) != 0) cdata.fillStyle1 = {idx: bits.readBits(fillBits)};
					if ((flags & 8) != 0) cdata.lineStyle = {idx: bits.readBits(lineBits)};
					if ((flags & 16) != 0) {
						bits.reset();
						var fst = readFillStyles(ver);
						var lst = readLineStyles(ver);
						bits.reset();
						fillBits = bits.readBits(4);
						lineBits = bits.readBits(4);
						cdata.newStyles = {fillStyles: fst, lineStyles: lst};
					}
					recs.push(SHRChange(cdata));
				}
			}
		} while (true);
		return recs;
	}

	override function readFont2Data(ver:Int):FontData {
		bits.reset();
		var hasLayout = bits.readBit();
		var shiftJIS = bits.readBit();
		var isSmall = bits.readBit();
		var isANSI = bits.readBit();
		var hasWideOffsets = bits.readBit();
		var hasWideCodes = bits.readBit();
		var isItalic = bits.readBit();
		var isBold = bits.readBit();

		var language = readLanguage();
		var nameLen = i.readByte();
		var nameBytes = nameLen > 0 ? i.read(nameLen) : Bytes.alloc(0);
		var name = SwfLoader.decodeSwfString(nameBytes, 0, nameBytes.length);
		var num_glyphs = i.readUInt16();

		var offset_table = new Array<Int>();
		var shape_data_length:Int = 0;
		if (hasWideOffsets) {
			var first_glyph_offset = num_glyphs * 4 + 4;
			for (_ in 0...num_glyphs)
				offset_table.push(readInt() - first_glyph_offset);
			if (num_glyphs > 0) {
				var code_table_offset = readInt();
				shape_data_length = code_table_offset - first_glyph_offset;
			} else if (Std.isOfType(i, BytesInput)) {
				var bi:BytesInput = cast i;
				var rem = bi.length - bi.position;
				if (rem == 4 || rem >= 12) readInt();
			}
		} else {
			var first_glyph_offset = num_glyphs * 2 + 2;
			for (_ in 0...num_glyphs)
				offset_table.push(i.readUInt16() - first_glyph_offset);
			if (num_glyphs > 0) {
				var code_table_offset = i.readUInt16();
				shape_data_length = code_table_offset - first_glyph_offset;
			} else if (Std.isOfType(i, BytesInput)) {
				var bi:BytesInput = cast i;
				var rem = bi.length - bi.position;
				if (rem == 2 || rem >= 10) i.readUInt16();
			}
		}

		var glyph_shapes = readGlyphs(shape_data_length < 0 ? 0 : shape_data_length, offset_table);
		var glyphs = new Array<Font2GlyphData>();
		if (hasWideCodes) {
			for (j in 0...num_glyphs)
				glyphs.push({charCode: i.readUInt16(), shape: glyph_shapes[j]});
		} else {
			for (j in 0...num_glyphs)
				glyphs.push({charCode: i.readByte(), shape: glyph_shapes[j]});
		}

		var layout:Null<FontLayoutData> = null;
		if (hasLayout) {
			try {
				var ascent = i.readInt16();
				var descent = i.readInt16();
				var leading = i.readInt16();
				var advance_table = new Array<Int>();
				for (_ in 0...num_glyphs)
					advance_table.push(i.readInt16());
				var glyph_layout = new Array<FontLayoutGlyphData>();
				for (j in 0...num_glyphs)
					glyph_layout.push({advance: advance_table[j], bounds: readRect()});
				var num_kerning = i.readUInt16();
				var kerning = new Array<FontKerningData>();
				for (_ in 0...num_kerning)
					kerning.push(readKerningRecord(hasWideCodes));
				layout = {
					ascent: ascent,
					descent: descent,
					leading: leading,
					glyphs: glyph_layout,
					kerning: kerning
				};
			} catch (_:Dynamic) {
				layout = null;
			}
		}

		var f2data:Font2Data = {
			shiftJIS: shiftJIS,
			isSmall: isSmall,
			isANSI: isANSI,
			isItalic: isItalic,
			isBold: isBold,
			language: language,
			name: name,
			glyphs: glyphs,
			layout: layout
		};

		return switch (ver) {
			case 2: FDFont2(hasWideCodes, f2data);
			case 3: FDFont3(f2data);
			default: throw error();
		};
	}

	override function readBlendMode():BlendMode {
		return switch (i.readByte()) {
			case 0, 1: BNormal;
			case 2: BLayer;
			case 3: BMultiply;
			case 4: BScreen;
			case 5: BLighten;
			case 6: BDarken;
			case 7: BDifference;
			case 8: BAdd;
			case 9: BSubtract;
			case 10: BInvert;
			case 11: BAlpha;
			case 12: BErase;
			case 13: BOverlay;
			case 14: BHardLight;
			default: BNormal;
		};
	}

	override function readFilter():Filter {
		var n = i.readByte();
		if (n == 5) {
			var mx = i.readByte();
			var my = i.readByte();
			i.readFloat();
			i.readFloat();
			for (_ in 0...(mx * my)) i.readFloat();
			readRGBA();
			i.readByte();
			return FBlur({blurX: 0, blurY: 0, passes: 0});
		}
		return switch (n) {
			case 0: FDropShadow({color: readRGBA(), color2: null, blurX: readFixed(), blurY: readFixed(), angle: readFixed(), distance: readFixed(), strength: readFixed8(), flags: readFilterFlags(false)});
			case 1: FBlur({blurX: readFixed(), blurY: readFixed(), passes: i.readByte() >> 3});
			case 2: FGlow({color: readRGBA(), color2: null, blurX: readFixed(), blurY: readFixed(), angle: 0, distance: 0, strength: readFixed8(), flags: readFilterFlags(false)});
			case 3: FBevel({color: readRGBA(), color2: readRGBA(), blurX: readFixed(), blurY: readFixed(), angle: readFixed(), distance: readFixed(), strength: readFixed8(), flags: readFilterFlags(true)});
			case 4: FGradientGlow(readFilterGradient());
			case 6:
				var a = new Array();
				for (_ in 0...20) a.push(i.readFloat());
				FColorMatrix(a);
			case 7: FGradientBevel(readFilterGradient());
			default: throw error();
		};
	}

	override function readLanguage():LangCode {
		return switch (i.readByte()) {
			case 0: LCNone;
			case 1: LCLatin;
			case 2: LCJapanese;
			case 3: LCKorean;
			case 4: LCSimplifiedChinese;
			case 5: LCTraditionalChinese;
			default: LCNone;
		};
	}

	override function readCXAColor(nbits:Int):RGBA {
		inline function channel():Int
			return Tools.signExtend(bits.readBits(nbits), nbits);
		return {r: channel(), g: channel(), b: channel(), a: channel()};
	}
}
