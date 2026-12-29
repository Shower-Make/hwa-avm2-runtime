package swf;

import display.Affine2D;
import display.filter.ColorMatrix;
import display.filter.ColorMatrix.ColorMatrixOps;
import format.swf.Data;
import format.swf.Tools;
import format.tools.BitsInput;
import haxe.io.Bytes;
import haxe.io.BytesInput;
import swf.SwfModel.SwfEditTextDef;
import swf.SwfModel.SwfFrame;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfPlacement;
import swf.SwfModel.SwfSymbol;

/**
 * Decodes SWF Tag 11/33 (DefineText / DefineText2 -> vector TShape),
 * Tag 34 (DefineButton2 -> 3-state Up/Over/Down frames + hit-test placements),
 * and Tag 37 (DefineEditText -> dynamic IDisplayText metadata).
 */
class SwfTextButtonDecoder {
	public static inline var DEFINE_TEXT:Int = 11;
	public static inline var DEFINE_TEXT2:Int = 33;
	public static inline var DEFINE_EDIT_TEXT:Int = 37;
	static inline var TWIPS_PER_PIXEL:Float = 20.0;

	public static function buildButtonFrames(records:Array<ButtonRecord>):{frames:Array<SwfFrame>, hitPlacements:Array<SwfPlacement>} {
		var upList:Array<SwfPlacement> = [];
		var overList:Array<SwfPlacement> = [];
		var downList:Array<SwfPlacement> = [];
		var hitList:Array<SwfPlacement> = [];
		var instCounter = 0;
		if (records != null) {
			for (rec in records) {
				if (rec == null || rec.cid == 0) continue;
				var mat = SwfLoader.matrixToAffine(rec.matrix);
				var alpha = (rec.color == null || rec.color.mult == null) ? 1.0 : (rec.color.mult.a / 256.0);
				var ct = colorMatrixFromCxa(rec.color);
				var flt = rec.filters == null ? null : SwfFilterMapper.map(rec.filters);
				inline function makePlace():SwfPlacement {
					return new SwfPlacement(rec.depth, rec.cid, instCounter++, null,
						{a: mat.a, b: mat.b, c: mat.c, d: mat.d, x: mat.x, y: mat.y},
						alpha, 0, null, rec.blendMode, flt, ct, null);
				}
				if (rec.stateUp) upList.push(makePlace());
				if (rec.stateOver) overList.push(makePlace());
				if (rec.stateDown) downList.push(makePlace());
				if (rec.stateHitTest) hitList.push(makePlace());
			}
		}
		sortByDepth(upList);
		sortByDepth(overList);
		sortByDepth(downList);
		sortByDepth(hitList);
		if (upList.length == 0 && hitList.length > 0)
			upList = [for (p in hitList) p.copy()];
		if (overList.length == 0)
			overList = [for (p in upList) p.copy()];
		if (downList.length == 0)
			downList = [for (p in overList) p.copy()];
		if (hitList.length == 0)
			hitList = [for (p in upList) p.copy()];
		return {
			frames: [
				new SwfFrame(0, "up", upList, []),
				new SwfFrame(1, "over", overList, []),
				new SwfFrame(2, "down", downList, [])
			],
			hitPlacements: hitList
		};
	}

	static function sortByDepth(list:Array<SwfPlacement>):Void {
		list.sort((a, b) -> a.depth - b.depth);
	}

	static function colorMatrixFromCxa(color:Null<CXA>):Null<ColorMatrix> {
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

	public static function parseEditText(payload:Bytes):Null<SwfEditTextDef> {
		if (payload == null || payload.length < 6) return null;
		var input = new BytesInput(payload);
		var bits = new BitsInput(input);
		var cid = input.readUInt16();
		var rect = readRect(bits);
		bits.reset();
		var f1 = input.readByte();
		var f2 = input.readByte();
		var hasFont = (f1 & 0x01) != 0;
		var hasMaxLength = (f1 & 0x02) != 0;
		var hasTextColor = (f1 & 0x04) != 0;
		var readOnly = (f1 & 0x08) != 0;
		var multiline = (f1 & 0x20) != 0;
		var wordWrap = (f1 & 0x40) != 0;
		var hasText = (f1 & 0x80) != 0;

		var isHtml = (f2 & 0x02) != 0;
		var hasLayout = (f2 & 0x20) != 0;
		var hasFontClass = (f2 & 0x80) != 0;

		var fontId = 0;
		if (hasFont) fontId = input.readUInt16();
		if (hasFontClass) readCString(input);
		var fontHeight = 240; // 12pt default
		if (hasFont) fontHeight = input.readUInt16();

		var textColor = 0xFFFFFF;
		var textAlpha = 1.0;
		if (hasTextColor) {
			var r = input.readByte();
			var g = input.readByte();
			var b = input.readByte();
			var a = input.readByte();
			textColor = (r << 16) | (g << 8) | b;
			textAlpha = a / 255.0;
		}
		if (hasMaxLength) input.readUInt16();

		var align = "left";
		if (hasLayout) {
			var alignCode = input.readByte();
			align = switch (alignCode) {
				case 1: "right";
				case 2: "center";
				default: "left";
			};
			input.readUInt16(); // leftMargin
			input.readUInt16(); // rightMargin
			input.readUInt16(); // indent
			input.readInt16(); // leading
		}
		var variableName = readCString(input);
		var rawText = hasText ? readCString(input) : "";
		var initialText = isHtml ? stripSimpleHtml(rawText) : rawText;

		return {
			characterId: cid,
			fontId: fontId,
			x: rect.left / TWIPS_PER_PIXEL,
			y: rect.top / TWIPS_PER_PIXEL,
			width: Math.max(4.0, (rect.right - rect.left) / TWIPS_PER_PIXEL),
			height: Math.max(4.0, (rect.bottom - rect.top) / TWIPS_PER_PIXEL),
			fontSize: Math.max(8.0, fontHeight / TWIPS_PER_PIXEL),
			textColor: textColor,
			alpha: textAlpha,
			align: align,
			wordWrap: wordWrap,
			multiline: multiline,
			readOnly: readOnly,
			isHtml: isHtml,
			variableName: variableName,
			initialText: initialText
		};
	}

	public static function stripSimpleHtml(html:String):String {
		if (html == null || html == "") return "";
		var s = StringTools.replace(html, "<br/>", "\n");
		s = StringTools.replace(s, "<br>", "\n");
		s = StringTools.replace(s, "<BR/>", "\n");
		s = StringTools.replace(s, "<BR>", "\n");
		s = StringTools.replace(s, "</p>", "\n");
		s = StringTools.replace(s, "</P>", "\n");
		var out = new StringBuf();
		var inTag = false;
		for (i in 0...s.length) {
			var c = s.charCodeAt(i);
			if (c == "<".code) {
				inTag = true;
			} else if (c == ">".code) {
				inTag = false;
			} else if (!inTag) {
				out.addChar(c);
			}
		}
		var clean = out.toString();
		clean = StringTools.replace(clean, "&lt;", "<");
		clean = StringTools.replace(clean, "&gt;", ">");
		clean = StringTools.replace(clean, "&quot;", "\"");
		clean = StringTools.replace(clean, "&apos;", "'");
		clean = StringTools.replace(clean, "&amp;", "&");
		if (StringTools.endsWith(clean, "\n"))
			clean = clean.substr(0, clean.length - 1);
		return clean;
	}

	/**
	 * Decodes Tag 11 (DefineText) or Tag 33 (DefineText2) into a vector TShape(cid, SHDShape3(...))
	 * by transforming embedded DefineFont glyph outlines directly into shape records.
	 */
	public static function parseStaticTextAsShape(movie:SwfMovie, tagId:Int, payload:Bytes, ?runs:Array<swf.SwfModel.SwfStaticRun>):Null<SWFTag> {
		if (payload == null || payload.length < 10) return null;
		var hasAlpha = (tagId == DEFINE_TEXT2);
		var input = new BytesInput(payload);
		var bits = new BitsInput(input);
		var cid = input.readUInt16();
		var bounds = readRect(bits);
		bits.reset();
		var textMat = readTwipMatrix(bits);
		bits.reset();
		var glyphBits = input.readByte();
		var advanceBits = input.readByte();

		var fillStyles:Array<FillStyle> = [];
		var colorToFillIdx:Map<Int, Int> = new Map();
		var outRecords:Array<ShapeRecord> = [];

		var curFontId = 0;
		var curColorKey = 0xFFFFFFFF;
		var curColor:RGBA = {r: 255, g: 255, b: 255, a: 255};
		var curX = 0.0;
		var curY = 0.0;
		var curHeight = 240.0;

		while (input.position < payload.length) {
			var flags = input.readByte();
			if (flags == 0) break;
			if ((flags & 0x80) != 0) {
				var hasFont = (flags & 0x08) != 0;
				var hasColor = (flags & 0x04) != 0;
				var hasYOffset = (flags & 0x02) != 0;
				var hasXOffset = (flags & 0x01) != 0;
				if (hasFont) curFontId = input.readUInt16();
				if (hasColor) {
					var r = input.readByte();
					var g = input.readByte();
					var b = input.readByte();
					var a = hasAlpha ? input.readByte() : 255;
					curColor = {r: r, g: g, b: b, a: a};
					curColorKey = (a << 24) | (r << 16) | (g << 8) | b;
				}
				if (hasXOffset) curX = readSI16(input);
				if (hasYOffset) curY = readSI16(input);
				if (hasFont) curHeight = input.readUInt16();
				if (input.position >= payload.length) break;
				flags = input.readByte();
				if (flags == 0) break;
			}

			var glyphCount = flags & 0x7F;
			var fillIdx = colorToFillIdx.get(curColorKey);
			if (fillIdx == null) {
				fillStyles.push(FSSolidAlpha(curColor));
				fillIdx = fillStyles.length; // 1-based SWF fill index
				colorToFillIdx.set(curColorKey, fillIdx);
			}

			var fontSym = movie.symbols.get(curFontId);
			var glyphShapes = extractFontGlyphs(fontSym);
			var emScale = isFont3(fontSym) ? 20480.0 : 1024.0;
			var gScale = curHeight / emScale;
			var text = new StringBuf(), advances:Array<Float> = [];
			var font = "", codes:Array<Int> = null, glyphs:Array<format.swf.Data.Font2GlyphData> = null;
			if (fontSym != null && runs != null) switch (fontSym.definition) {
				case TFont(_, FDFont2(_,d)), TFont(_,FDFont3(d)):
					font = d.name;
					glyphs = d.glyphs;
				case TFontInfo(_,FIDFont1(_,_,_,d)), TFontInfo(_,FIDFont2(_,d)):
					font = d.name;
					codes = d.codeTable;
				default:
			}
			var start = display.MatrixOps.transform(textMat,curX,curY);

			bits.reset();
			for (_ in 0...glyphCount) {
				var gIdx = glyphBits > 0 ? bits.readBits(glyphBits) : 0;
				var gAdv = advanceBits > 0 ? Tools.signExtend(bits.readBits(advanceBits), advanceBits) : 0;
				if (glyphShapes != null && gIdx >= 0 && gIdx < glyphShapes.length) {
					appendTransformedGlyph(outRecords, glyphShapes[gIdx].shapeRecords, fillIdx, curX, curY, gScale, textMat);
				}
				if (codes != null || glyphs != null) {
					var cp = codes != null && gIdx >= 0 && gIdx < codes.length ? codes[gIdx] :
						glyphs != null && gIdx >= 0 && gIdx < glyphs.length ? glyphs[gIdx].charCode : 0xfffd;
					text.addChar(cp);
					advances.push(gAdv / 20.);
				}
				curX += gAdv;
			}
			if (advances.length > 0) runs.push({
				text:text.toString(),font:font,color:curColorKey & 0xffffff,height:curHeight/20.,
				matrix:{a:textMat.a,b:textMat.b,c:textMat.c,d:textMat.d,x:start.x/20.,y:start.y/20.},advances:advances
			});
			bits.reset();
		}

		outRecords.push(SHREnd);
		var shapeWithStyle:ShapeWithStyleData = {
			fillStyles: fillStyles,
			lineStyles: [],
			shapeRecords: outRecords
		};
		return TShape(cid, SHDShape3(bounds, shapeWithStyle));
	}

	static function isFont3(sym:Null<SwfSymbol>):Bool {
		if (sym == null) return false;
		return switch (sym.definition) {
			case TFont(_, FDFont3(_)): true;
			default: false;
		};
	}

	static function extractFontGlyphs(sym:Null<SwfSymbol>):Null<Array<ShapeWithoutStyleData>> {
		if (sym == null) return null;
		return switch (sym.definition) {
			case TFont(_, FDFont1(d)): d.glyphs;
			case TFont(_, FDFont2(_, d)): [for (g in d.glyphs) g.shape];
			case TFont(_, FDFont3(d)): [for (g in d.glyphs) g.shape];
			default: null;
		};
	}

	static function appendTransformedGlyph(out:Array<ShapeRecord>, records:Array<ShapeRecord>, fillIdx:Int,
			offX:Float, offY:Float, scale:Float, mat:Affine2D):Void {
		var gx = 0.0;
		var gy = 0.0;
		var txCur = 0;
		var tyCur = 0;
		inline function mapX(px:Float, py:Float):Int {
			var lx = px * scale + offX;
			var ly = py * scale + offY;
			return Math.round(lx * mat.a + ly * mat.c + mat.x);
		}
		inline function mapY(px:Float, py:Float):Int {
			var lx = px * scale + offX;
			var ly = py * scale + offY;
			return Math.round(lx * mat.b + ly * mat.d + mat.y);
		}
		// Reset active fill before each glyph so previous glyph state does not leak
		out.push(SHRChange({
			moveTo: null,
			fillStyle0: {idx: 0},
			fillStyle1: {idx: 0},
			lineStyle: {idx: 0},
			newStyles: null
		}));
		for (rec in records) {
			switch (rec) {
				case SHRChange(c):
					var mv:Null<SCRMoveTo> = null;
					if (c.moveTo != null) {
						gx = c.moveTo.dx;
						gy = c.moveTo.dy;
						txCur = mapX(gx, gy);
						tyCur = mapY(gx, gy);
						mv = {dx: txCur, dy: tyCur};
					}
					var f0:Null<SCRIndex> = c.fillStyle0 == null ? null : {idx: c.fillStyle0.idx == 0 ? 0 : fillIdx};
					var f1:Null<SCRIndex> = c.fillStyle1 == null ? null : {idx: c.fillStyle1.idx == 0 ? 0 : fillIdx};
					out.push(SHRChange({
						moveTo: mv,
						fillStyle0: f0,
						fillStyle1: f1,
						lineStyle: null,
						newStyles: null
					}));
				case SHREdge(dx, dy):
					gx += dx;
					gy += dy;
					var nx = mapX(gx, gy);
					var ny = mapY(gx, gy);
					var ddx = nx - txCur;
					var ddy = ny - tyCur;
					if (ddx != 0 || ddy != 0) {
						out.push(SHREdge(ddx, ddy));
						txCur = nx;
						tyCur = ny;
					}
				case SHRCurvedEdge(cdx, cdy, adx, ady):
					var cgx = gx + cdx;
					var cgy = gy + cdy;
					gx = cgx + adx;
					gy = cgy + ady;
					var cx = mapX(cgx, cgy);
					var cy = mapY(cgx, cgy);
					var ax = mapX(gx, gy);
					var ay = mapY(gx, gy);
					out.push(SHRCurvedEdge(cx - txCur, cy - tyCur, ax - cx, ay - cy));
					txCur = ax;
					tyCur = ay;
				case SHREnd:
			}
		}
	}

	static function readRect(bits:BitsInput):Rect {
		bits.reset();
		var nbits = bits.readBits(5);
		return {
			left: Tools.signExtend(bits.readBits(nbits), nbits),
			right: Tools.signExtend(bits.readBits(nbits), nbits),
			top: Tools.signExtend(bits.readBits(nbits), nbits),
			bottom: Tools.signExtend(bits.readBits(nbits), nbits)
		};
	}

	static function readTwipMatrix(bits:BitsInput):Affine2D {
		bits.reset();
		var sx = 1.0, sy = 1.0, b = 0.0, c = 0.0;
		if (bits.readBit()) {
			var nbits = bits.readBits(5);
			sx = Tools.signExtend(bits.readBits(nbits), nbits) / 65536.0;
			sy = Tools.signExtend(bits.readBits(nbits), nbits) / 65536.0;
		}
		if (bits.readBit()) {
			var nbits = bits.readBits(5);
			b = Tools.signExtend(bits.readBits(nbits), nbits) / 65536.0;
			c = Tools.signExtend(bits.readBits(nbits), nbits) / 65536.0;
		}
		var ntrans = bits.readBits(5);
		var tx = ntrans > 0 ? Tools.signExtend(bits.readBits(ntrans), ntrans) : 0;
		var ty = ntrans > 0 ? Tools.signExtend(bits.readBits(ntrans), ntrans) : 0;
		return {a: sx, b: b, c: c, d: sy, x: tx, y: ty};
	}

	static function readSI16(input:BytesInput):Int {
		var v = input.readUInt16();
		return v >= 32768 ? v - 65536 : v;
	}

	static function readCString(input:BytesInput):String {
		var out = new haxe.io.BytesOutput();
		while (true) {
			var b:Int;
			try {
				b = input.readByte();
			} catch (_:Dynamic) {
				break;
			}
			if (b == 0) break;
			out.writeByte(b);
		}
		return out.getBytes().toString();
	}
}
