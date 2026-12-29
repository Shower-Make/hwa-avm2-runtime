package swf;
import display.Affine2D;

import display.IDisplayNode;
import display.IDisplayMeshBackend.MeshBatch;
import display.IDisplayBackend;
import display.IDisplayTile;
import display.IDisplayTileFactory;
import haxe.ds.ObjectMap;
import swf.SwfBitmapDecoder.SwfBitmapData;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;
import swf.SwfShapeMesh.SwfShapeMeshData;
import swf.avm2.SwfAbcModule;
import swf.SwfGeometry;

/** Per-player asset cache. Definitions and tiles are shared; each placement gets its own image node. */
class SwfVisualAssets {
	static inline var TWIPS = 20.0;
	static inline var MAX_RASTER_SCALE = 4.0;
	static inline var BISHA_PORTRAIT_MIN_W = 508.0;
	static inline var BISHA_PORTRAIT_MIN_H = 360.0;
	static inline var MAX_PREWARM_LINKAGE_SHAPES = 16;

	static final movieLeases:ObjectMap<SwfMovie, Int> = new ObjectMap();

	static function retainMovie(movie:SwfMovie):Void {
		if (movie == null) return;
		movieLeases.set(movie, (movieLeases.get(movie) ?? 0) + 1);
	}

	static function releaseMovie(movie:SwfMovie):Void {
		if (movie == null) return;
		var cur = (movieLeases.get(movie) ?? 0) - 1;
		if (cur <= 0) {
			movieLeases.remove(movie);
			SwfAbcModule.evict(movie);
			SwfGeometry.evict(movie);
			SwfMovieClipInstance.evictMovieCache(movie);
		} else {
			movieLeases.set(movie, cur);
		}
	}

	final host:SwfDisplayHost;
	final owners:ObjectMap<SwfSymbol, SwfMovie> = new ObjectMap();
	final bitmaps:ObjectMap<SwfSymbol, SwfBitmapData> = new ObjectMap();
	final tiles:ObjectMap<SwfSymbol, IDisplayTile> = new ObjectMap();
	final retiredTiles:Array<IDisplayTile> = [];
	final shapeMeshes:ObjectMap<SwfSymbol, Null<SwfShapeMeshData>> = new ObjectMap();
	final indexedSymbols:Array<SwfSymbol> = [];
	final indexedMovies:Array<SwfMovie> = [];
	final pixelScales:ObjectMap<SwfSymbol, Float> = new ObjectMap();
	final sampledClipScales:ObjectMap<SwfSymbol, Float> = new ObjectMap();
	var bulkPreloading = false;
	var disposed = false;
	var disposeRequested = false;
	var displayLeases = 0;

	public function new(movie:SwfMovie, hostOrBackend:Dynamic, ?legacyUploader:IDisplayTileFactory, rootSymbolId:Int = 0) {
		if (Std.isOfType(hostOrBackend, IDisplayBackend)) {
			var legacyBackend:IDisplayBackend = cast hostOrBackend;
			var uploader = legacyUploader == null ? legacyBackend.createTileFactory() : legacyUploader;
			if (uploader == null) throw "SWF display backend did not provide a tile factory";
			this.host = SwfDisplayHostAdapter.fromLegacy(legacyBackend, uploader);
		} else {
			this.host = cast hostOrBackend;
		}
		index(movie, new ObjectMap<SwfMovie, Bool>());
		if (rootSymbolId == 0 && movie != null && movie.exportedSymbols.exists("main_mc"))
			rootSymbolId = movie.exportedSymbols.get("main_mc");
		if (rootSymbolId == 0 && movie != null) for (id in movie.classSymbols.keys()) {
			var className = movie.classSymbols.get(id);
			if (className != null && className.toLowerCase().indexOf("main_mc") >= 0) { rootSymbolId = id; break; }
		}
		if (movie != null && rootSymbolId != 0)
			sampleTimeline(movie, rootSymbolId, identity(), new ObjectMap<SwfSymbol, Bool>(), 0);
		else if (movie != null)
			for (frame in movie.frames) for (placement in frame.placements)
				sampleTimeline(movie, placement.characterId, placement.transform, new ObjectMap<SwfSymbol, Bool>(), 0);
	}

	public function pixelScaleFor(symbol:SwfSymbol):Float {
		var s = pixelScales.get(symbol) ?? 1.0;
		if (symbol != null && symbol.isStaticText && s < 2.5)
			return 2.5;
		return s;
	}

	static function identity():Affine2D return {a:1, b:0, c:0, d:1, x:0, y:0};

	static function compose(parent:Affine2D, local:Affine2D):Affine2D return {
		a: parent.a * local.a + parent.c * local.b,
		b: parent.b * local.a + parent.d * local.b,
		c: parent.a * local.c + parent.c * local.d,
		d: parent.b * local.c + parent.d * local.d,
		x: parent.a * local.x + parent.c * local.y + parent.x,
		y: parent.b * local.x + parent.d * local.y + parent.y
	};

	function sampleTimeline(movie:SwfMovie, symbolId:Int, transform:Affine2D,
		active:ObjectMap<SwfSymbol, Bool>, depth:Int):Void {
		if (depth > 32) return;
		var symbol = movie.symbols.get(symbolId);
		var owner = movie;
		if (symbol == null) {
			var imported = movie.importedSymbols.get(symbolId);
			if (imported == null || imported.library == null || imported.externalCharacterId == null) return;
			owner = imported.library;
			symbol = owner.symbols.get(imported.externalCharacterId);
		}
		if (symbol == null) return;
		switch (symbol.definition) {
			case TShape(_, _):
				var scale = SwfShapeRasterizer.pixelScaleForTransform(transform);
				pixelScales.set(symbol, Math.max(pixelScales.get(symbol) ?? 1.0, scale));
				return;
			case TClip(_, _, _), TButton(_, _, _):
			default: return;
		}
		var clipScale = SwfShapeRasterizer.pixelScaleForTransform(transform);
		if (active.exists(symbol) || clipScale <= (sampledClipScales.get(symbol) ?? 0.0)) return;
		sampledClipScales.set(symbol, clipScale);
		active.set(symbol, true);
		for (frame in symbol.frames) for (placement in frame.placements)
			sampleTimeline(owner, placement.characterId, compose(transform, placement.transform), active, depth + 1);
		active.remove(symbol);
	}

	function index(movie:SwfMovie, seen:ObjectMap<SwfMovie, Bool>):Void {
		if (movie == null || seen.exists(movie)) return;
		seen.set(movie, true);
		indexedMovies.push(movie);
		retainMovie(movie);
		for (symbol in movie.symbols) {
			owners.set(symbol, movie);
			indexedSymbols.push(symbol);
		}
		for (library in movie.libraries) index(library, seen);
	}

	/** Bake the complete visual library before the first frame is displayed, then release CPU RGBA staging buffers. */
	public function preloadAll():Void {
		ensureAlive();
		bulkPreloading = true;
		try {
			for (symbol in indexedSymbols) switch (symbol.definition) {
				case TBitsLossless(_), TBitsLossless2(_), TBitsJPEG(_, _): tileFor(symbol);
				default:
			}
			for (symbol in indexedSymbols) prepareShape(symbol);
			prewarmLinkagePortraits();
		} catch (e:Dynamic) {
			bulkPreloading = false;
			bitmaps.clear();
			throw e;
		}
		bulkPreloading = false;
		bitmaps.clear();
	}

	function prewarmLinkagePortraits():Void {
		var candidates:Array<SwfSymbol> = [];
		var seen = new ObjectMap<SwfSymbol, Bool>();
		for (m in indexedMovies) {
			for (_ => id in m.exportedSymbols) {
				var s = m.symbols.get(id);
				if (s != null && !seen.exists(s) && !pixelScales.exists(s) && s.definition.match(TShape(_, _))) {
					seen.set(s, true);
					candidates.push(s);
				}
			}
			for (id => _ in m.classSymbols) {
				var s = m.symbols.get(id);
				if (s != null && !seen.exists(s) && !pixelScales.exists(s) && s.definition.match(TShape(_, _))) {
					seen.set(s, true);
					candidates.push(s);
				}
			}
		}
		if (candidates.length <= MAX_PREWARM_LINKAGE_SHAPES) {
			for (sym in candidates)
				tileForAtMinSize(sym, BISHA_PORTRAIT_MIN_W, BISHA_PORTRAIT_MIN_H);
		}
	}

	/** Warm only the requested clips of a shared effect library, including imported & bitmap fills, then free CPU RGBA buffers. */
	public function preloadClips(movie:SwfMovie, ids:Array<Int>):Void {
		ensureAlive();
		bulkPreloading = true;
		try {
			var seen = new ObjectMap<SwfSymbol, Bool>();
			function visit(ownerMovie:SwfMovie, id:Int):Void {
				if (ownerMovie == null) return;
				var symbol = ownerMovie.symbols.get(id);
				var nextOwner = ownerMovie;
				if (symbol == null) {
					var imp = ownerMovie.importedSymbols.get(id);
					if (imp == null || imp.library == null || imp.externalCharacterId == null) return;
					nextOwner = imp.library;
					symbol = nextOwner.symbols.get(imp.externalCharacterId);
				}
				if (symbol == null || seen.exists(symbol)) return;
				seen.set(symbol, true);
				switch (symbol.definition) {
					case TClip(_, _, _), TButton(_, _, _):
						for (frame in symbol.frames) for (place in frame.placements) visit(nextOwner, place.characterId);
					case TShape(_, _):
						prepareShape(symbol);
						var mesh = shapeMeshes.get(symbol);
						if (mesh != null) for (batch in mesh.batches) switch (batch.style) {
							case FSBitmap(bitmapId, _, _, _): visit(nextOwner, bitmapId);
							default:
						}
					default: tileFor(symbol);
				}
			}
			for (id in ids) {
				sampleTimeline(movie, id, identity(), new ObjectMap(), 0);
				visit(movie, id);
			}
		} catch (e:Dynamic) {
			bulkPreloading = false;
			bitmaps.clear();
			throw e;
		}
		bulkPreloading = false;
		bitmaps.clear();
	}

	function prepareShape(symbol:SwfSymbol):Void {
		switch (symbol.definition) {
			case TShape(_, shape):
				if (symbol.isStaticText) {
					shapeMeshes.set(symbol, null);
					tileFor(symbol);
					return;
				}
				var mesh = SwfShapeMesh.build(shape, id -> bitmapFor(owners.get(symbol), id));
				shapeMeshes.set(symbol, mesh);
				if (mesh == null) tileFor(symbol);
				else if (!bulkPreloading) bitmaps.clear();
			default:
		}
	}

	public var preparedShapeMeshCount(get, never):Int;
	function get_preparedShapeMeshCount():Int {
		var count=0;
		for (mesh in shapeMeshes) if (mesh != null) count++;
		return count;
	}

	public function bitmapFor(movie:SwfMovie, id:Int):Null<SwfBitmapData> {
		ensureAlive();
		if (movie == null) return null;
		var symbol = movie.symbols.get(id);
		if (symbol == null) {
			var link = movie.importedSymbols.get(id);
			if (link == null || link.library == null || link.externalCharacterId == null) return null;
			symbol = link.library.symbols.get(link.externalCharacterId);
		}
		return symbol == null ? null : decodeBitmap(symbol);
	}

	function decodeBitmap(symbol:SwfSymbol):Null<SwfBitmapData> {
		if (bitmaps.exists(symbol)) return bitmaps.get(symbol);
		var bitmap = switch (symbol.definition) {
			case TBitsLossless(data): SwfBitmapDecoder.decode(data, false);
			case TBitsLossless2(data): SwfBitmapDecoder.decode(data, true);
			case TBitsJPEG(id, data): SwfBitmapDecoder.decodeJpeg(id, data, host.decodeImage, owners.get(symbol).jpegTables);
			default: return null;
		};
		if (bulkPreloading && bitmap != null)
			bitmaps.set(symbol, bitmap);
		return bitmap;
	}

	public function tileFor(symbol:SwfSymbol):Null<IDisplayTile> {
		ensureAlive();
		if (tiles.exists(symbol)) return tiles.get(symbol);
		var owner = owners.get(symbol);
		if (owner == null) throw 'SWF symbol ${symbol.characterId} does not belong to this asset cache';
		var bitmap:SwfBitmapData = null;
		var x:Float = 0, y:Float = 0;
		var pixelScale = pixelScaleFor(symbol);
		switch (symbol.definition) {
			case TShape(_, shape):
				var raster = SwfShapeRasterizer.rasterize(shape, id -> bitmapFor(owner, id), pixelScale, host.assetWorkProgress);
				if (raster != null) {
					bitmap = raster.bitmap;
					pixelScale = raster.pixelScale;
					x = raster.x;
					y = raster.y;
				}
			case TBitsLossless(_), TBitsLossless2(_), TBitsJPEG(_, _): bitmap = decodeBitmap(symbol);
			default:
		}
		var tile = bitmap == null ? null : host.createRgba(bitmap.width, bitmap.height, bitmap.rawRGBA(), x, y,
			bitmap.width / pixelScale, bitmap.height / pixelScale);
		tiles.set(symbol, tile);
		if (!bulkPreloading)
			bitmaps.clear();
		return tile;
	}

	public function tileForAtMinSize(symbol:SwfSymbol, minWidth:Float, minHeight:Float):Null<IDisplayTile> {
		ensureAlive();
		if (symbol == null) return null;
		switch (symbol.definition) {
			case TShape(_, shape):
				var info = SwfShapeMesh.contours(shape);
				var b = info.bounds;
				var natW = (b.right - b.left) / TWIPS;
				var natH = (b.bottom - b.top) / TWIPS;
				if (natW > 0 && natH > 0) {
					var curScale = pixelScaleFor(symbol);
					var reqScale = Math.min(MAX_RASTER_SCALE, Math.ceil(Math.max(minWidth / natW, minHeight / natH)));
					if (reqScale > curScale) {
						pixelScales.set(symbol, reqScale);
						var oldTile = tiles.get(symbol);
						if (oldTile != null) {
							retiredTiles.push(oldTile);
							tiles.remove(symbol);
						}
					}
				}
			default:
		}
		return tileFor(symbol);
	}

	public function createLeaf(symbol:SwfSymbol):Null<IDisplayNode> {
		if (symbol != null && !shapeMeshes.exists(symbol)) {
			switch (symbol.definition) {
				case TShape(_, _): prepareShape(symbol);
				default:
			}
		}
		var mesh = shapeMeshes.get(symbol);
		if (mesh != null) {
			var meshNode = createShapeMeshNode(mesh, owners.get(symbol));
			if (meshNode != null) return meshNode;
		}
		var tile = tileFor(symbol);
		if (tile == null) return null;
		var image = host.createImage(tile, null);
		if (image == null) throw "SWF backend does not support image nodes";
		image.setSmooth(true);
		return image.node;
	}

	function createShapeMeshNode(data:SwfShapeMeshData, owner:SwfMovie):IDisplayNode {
		var batches:Array<MeshBatch> = [];
		for (batch in data.batches) {
			var color = 0xFFFFFF;
			var alpha = 1.0;
			var tile:IDisplayTile = null;
			switch (batch.style) {
				case FSBitmap(id, _, _, _):
					tile = tileForBitmapId(owner, id);
					if (tile == null) continue;
				case FSSolid(rgb): color = (rgb.r << 16) | (rgb.g << 8) | (rgb.b);
				case FSSolidAlpha(rgba):
					color = (rgba.r << 16) | (rgba.g << 8) | rgba.b;
					alpha = rgba.a / 255.0;
				default: continue;
			}
			batches.push({
				vertices: batch.vertices,
				color: color,
				alpha: alpha,
				tile: tile,
				repeat: batch.repeat,
				smooth: batch.smooth
			});
		}
		return host.createMesh(batches);
	}

	function tileForBitmapId(owner:SwfMovie, id:Int):Null<IDisplayTile> {
		var symbol=owner == null ? null : owner.symbols.get(id);
		if (symbol == null && owner != null) {
			var imported=owner.importedSymbols.get(id);
			if (imported != null && imported.library != null && imported.externalCharacterId != null)
				symbol=imported.library.symbols.get(imported.externalCharacterId);
		}
		return symbol == null ? null : tileFor(symbol);
	}

	public function retain():Void {
		ensureAlive();
		displayLeases++;
	}

	public function release():Void {
		if (displayLeases > 0) displayLeases--;
		if (disposeRequested && displayLeases == 0) disposeNow();
	}

	public function requestDispose():Void {
		disposeRequested = true;
		if (displayLeases == 0) disposeNow();
	}

	public function dispose():Void {
		disposeRequested = true;
		if (displayLeases == 0) disposeNow();
	}

	function disposeNow():Void {
		if (disposed) return;
		disposed = true;
		for (tile in tiles) if (tile != null) host.disposeTile(tile);
		tiles.clear();
		for (tile in retiredTiles) if (tile != null) host.disposeTile(tile);
		retiredTiles.resize(0);
		shapeMeshes.clear();
		bitmaps.clear();
		owners.clear();
		indexedSymbols.resize(0);
		pixelScales.clear();
		sampledClipScales.clear();
		for (m in indexedMovies) releaseMovie(m);
		indexedMovies.resize(0);
	}

	function ensureAlive():Void {
		if (disposed) throw "SWF visual assets have been disposed";
	}
}

