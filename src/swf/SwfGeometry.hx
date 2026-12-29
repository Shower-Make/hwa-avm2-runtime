package swf;
import display.Affine2D;
import format.swf.Data.Rect;
import haxe.ds.ObjectMap;
import haxe.io.Bytes;

import swf.SwfModel.SwfFrame;
import swf.SwfModel.SwfMovie;
import tools.geom.Bounds;

/** Shared deterministic geometry helpers for SWF symbol and display bounds. */
class SwfGeometry {
	static inline var TWIPS = 20.0;
	static final cachedBounds:ObjectMap<SwfMovie, Map<Int, Bounds>> = new ObjectMap();
	static final cachedEmpty:ObjectMap<SwfMovie, Map<Int, Bool>> = new ObjectMap();
	static final activeScratch:Map<Int, Bool> = new Map();

	public static function evict(movie:SwfMovie):Void {
		if (movie == null) return;
		cachedBounds.remove(movie);
		cachedEmpty.remove(movie);
	}



	/** Fast zero-Map, single-Bounds path for liveBoxes/geometry on immutable SWF symbol bounds. */
	public static function symbolTransformedBounds(movie:SwfMovie, id:Int, matrix:Affine2D):Null<Bounds> {
		var raw = cachedRawSymbolBounds(movie, id);
		return (raw == null || raw.isEmpty()) ? null : transform(raw, matrix);
	}

	static function cachedRawSymbolBounds(movie:SwfMovie, id:Int):Null<Bounds> {
		if (movie == null) return null;
		var bMap = cachedBounds.get(movie);
		if (bMap != null) {
			var hit = bMap.get(id);
			if (hit != null) return hit;
		}
		var eMap = cachedEmpty.get(movie);
		if (eMap != null && eMap.exists(id)) return null;

		activeScratch.clear();
		var computed:Null<Bounds> = null;
		try {
			computed = computeSymbolBounds(movie, id, activeScratch, 0);
		} catch (e:Dynamic) {
			activeScratch.clear();
			throw e;
		}
		activeScratch.clear();
		if (computed == null || computed.isEmpty()) {
			if (eMap == null) {
				eMap = new Map();
				cachedEmpty.set(movie, eMap);
			}
			eMap.set(id, true);
			return null;
		}
		if (bMap == null) {
			bMap = new Map();
			cachedBounds.set(movie, bMap);
		}
		bMap.set(id, computed);
		return computed;
	}

	public static function symbolBounds(movie:SwfMovie, id:Int, ?active:Map<Int, Bool>, depth:Int = 0):Null<Bounds> {
		if (depth == 0 && (active == null || !active.keys().hasNext())) {
			var raw = cachedRawSymbolBounds(movie, id);
			if (raw == null) return null;
			var copy = new Bounds();
			copy.xMin = raw.xMin;
			copy.yMin = raw.yMin;
			copy.xMax = raw.xMax;
			copy.yMax = raw.yMax;
			return copy;
		}
		return computeSymbolBounds(movie, id, active ?? new Map(), depth);
	}

	static function computeSymbolBounds(movie:SwfMovie, id:Int, active:Map<Int, Bool>, depth:Int):Null<Bounds> {
		if (depth > 16 || active.exists(id)) return null;
		var symbol = movie.symbols.get(id);
		if (symbol == null) return null;
		if (symbol.editText != null) {
			var eb = new Bounds();
			eb.set(symbol.editText.x, symbol.editText.y, symbol.editText.width, symbol.editText.height);
			return eb;
		}
		var shapeRect:Null<Rect> = switch (symbol.definition) {
			case TShape(_, shape): switch (shape) {
				case SHDShape1(bounds, _), SHDShape2(bounds, _), SHDShape3(bounds, _): bounds;
				case SHDShape4(data): data.shapeBounds;
			}
			case TMorphShape(_, shape): switch (shape) {
				case MSDShape1(data): data.startBounds;
				case MSDShape2(data): data.startBounds;
			}
			case TBitsLossless(d), TBitsLossless2(d):
				var bb = new Bounds();
				bb.set(0, 0, d.width, d.height);
				return bb;
			case TBitsJPEG(_, jd):
				var jBytes = switch (jd) {
					case JDJPEG1(b), JDJPEG2(b), JDJPEG3(b, _): b;
				};
				var dim = extractCompressedImageSize(jBytes);
				if (dim != null) {
					var jb = new Bounds();
					jb.set(0, 0, dim.w, dim.h);
					return jb;
				}
				null;
			default: null;
		};
		if (shapeRect != null) {
			var bounds = new Bounds();
			bounds.set(shapeRect.left / TWIPS, shapeRect.top / TWIPS,
				(shapeRect.right - shapeRect.left) / TWIPS, (shapeRect.bottom - shapeRect.top) / TWIPS);
			return bounds;
		}
		var placements = symbol.buttonHitPlacements != null && symbol.buttonHitPlacements.length > 0
			? symbol.buttonHitPlacements
			: (symbol.frames.length > 0 ? symbol.frames[0].placements : null);
		if (placements == null || placements.length == 0) return null;
		active.set(id, true);
		var union = new Bounds();
		try {
			for (placement in placements) {
				var child = computeSymbolBounds(movie, placement.characterId, active, depth + 1);
				if (child != null) unionInto(union, transform(child, placement.transform));
			}
		} catch (e:Dynamic) {
			active.remove(id);
			throw e;
		}
		active.remove(id);
		return union.isEmpty() ? null : union;
	}

	/** Zero-intermediate-allocation 4-corner affine AABB transform. */
	public static function transform(source:Bounds, matrix:Affine2D):Bounds {
		var x0 = source.xMin, y0 = source.yMin, x1 = source.xMax, y1 = source.yMax;
		var a = matrix.a, b = matrix.b, c = matrix.c, d = matrix.d, tx = matrix.x, ty = matrix.y;

		var px0 = x0 * a + y0 * c + tx;
		var py0 = x0 * b + y0 * d + ty;
		var minX = px0, maxX = px0, minY = py0, maxY = py0;

		var px1 = x1 * a + y0 * c + tx;
		var py1 = x1 * b + y0 * d + ty;
		if (px1 < minX) minX = px1; else if (px1 > maxX) maxX = px1;
		if (py1 < minY) minY = py1; else if (py1 > maxY) maxY = py1;

		var px2 = x1 * a + y1 * c + tx;
		var py2 = x1 * b + y1 * d + ty;
		if (px2 < minX) minX = px2; else if (px2 > maxX) maxX = px2;
		if (py2 < minY) minY = py2; else if (py2 > maxY) maxY = py2;

		var px3 = x0 * a + y1 * c + tx;
		var py3 = x0 * b + y1 * d + ty;
		if (px3 < minX) minX = px3; else if (px3 > maxX) maxX = px3;
		if (py3 < minY) minY = py3; else if (py3 > maxY) maxY = py3;

		if (maxX - minX < 0.001) maxX = minX + 0.001;
		if (maxY - minY < 0.001) maxY = minY + 0.001;

		var output = new Bounds();
		output.xMin = minX;
		output.yMin = minY;
		output.xMax = maxX;
		output.yMax = maxY;
		return output;
	}

	public static function unionInto(target:Bounds, source:Bounds):Void {
		if (source == null || source.isEmpty()) return;
		if (target.isEmpty()) {
			target.xMin = source.xMin; target.yMin = source.yMin;
			target.xMax = source.xMax; target.yMax = source.yMax;
		} else {
			if (source.xMin < target.xMin) target.xMin = source.xMin;
			if (source.yMin < target.yMin) target.yMin = source.yMin;
			if (source.xMax > target.xMax) target.xMax = source.xMax;
			if (source.yMax > target.yMax) target.yMax = source.yMax;
		}
	}

	static function extractCompressedImageSize(bytes:Bytes):Null<{w:Int, h:Int}> {
		if (bytes == null || bytes.length < 10)
			return null;
		var len = bytes.length;
		// PNG: 89 50 4E 47 0D 0A 1A 0A + IHDR length(4) + 'IHDR'(4) + width(4) + height(4)
		if (len >= 24 && bytes.get(0) == 0x89 && bytes.get(1) == 0x50 && bytes.get(2) == 0x4E && bytes.get(3) == 0x47) {
			var w = (bytes.get(16) << 24) | (bytes.get(17) << 16) | (bytes.get(18) << 8) | bytes.get(19);
			var h = (bytes.get(20) << 24) | (bytes.get(21) << 16) | (bytes.get(22) << 8) | bytes.get(23);
			return (w > 0 && h > 0) ? {w: w, h: h} : null;
		}
		// GIF87a / GIF89a
		if (bytes.get(0) == 0x47 && bytes.get(1) == 0x49 && bytes.get(2) == 0x46 && bytes.get(3) == 0x38) {
			var w = bytes.get(6) | (bytes.get(7) << 8);
			var h = bytes.get(8) | (bytes.get(9) << 8);
			return (w > 0 && h > 0) ? {w: w, h: h} : null;
		}
		// JPEG (including SWF DefineBitsJPEG2 leading FF D9 FF D8 header)
		var pos = 0;
		while (pos + 1 < len) {
			if (bytes.get(pos) != 0xFF) {
				pos++;
				continue;
			}
			while (pos < len && bytes.get(pos) == 0xFF)
				pos++;
			if (pos >= len)
				break;
			var marker = bytes.get(pos++);
			if (marker == 0x00 || marker == 0xD8 || marker == 0xD9 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7))
				continue;
			if ((marker >= 0xC0 && marker <= 0xC3) || (marker >= 0xC5 && marker <= 0xC7)
				|| (marker >= 0xC9 && marker <= 0xCB) || (marker >= 0xCD && marker <= 0xCF)) {
				if (pos + 6 < len) {
					var h = (bytes.get(pos + 3) << 8) | bytes.get(pos + 4);
					var w = (bytes.get(pos + 5) << 8) | bytes.get(pos + 6);
					if (w > 0 && h > 0)
						return {w: w, h: h};
				}
				break;
			}
			if (pos + 1 >= len)
				break;
			var segLen = (bytes.get(pos) << 8) | bytes.get(pos + 1);
			if (segLen < 2)
				break;
			pos += segLen;
		}
		return null;
	}
}
