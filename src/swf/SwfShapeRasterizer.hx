package swf;
import format.swf.Data.InterpolationMode;
import format.swf.Data.Matrix;
import format.swf.Data.SpreadMode;
import format.swf.Tools;

import display.Affine2D;
import swf.SwfShapeMesh.MeshFill;
import format.swf.Data.Gradient;
import format.swf.Data.ShapeData;
import haxe.io.Bytes;
import swf.SwfBitmapDecoder.SwfBitmapData;

/** Rasterized fill geometry. x/y are local pixels relative to the shape's registration point. */
typedef SwfRasterShape = {x:Float, y:Float, pixelScale:Float, bitmap:SwfBitmapData};

/** Bakes SWF fill edges into a reusable RGBA image. No renderer or GPU is needed here. */
class SwfShapeRasterizer {
	static inline var TWIPS = 20.0;
	static inline var SAMPLES = 2;
	static inline var SAMPLE_COUNT = SAMPLES * SAMPLES;
	static inline var MAX_PIXELS = 4194304;
	static inline var MAX_DIMENSION = 8192;
	// Preserve the native detail visible at the smallest composed timeline scale.
	static inline var MAX_NATIVE_SCALE = 4.0;

	public static function pixelScaleForTransform(matrix:Affine2D):Float {
		if (matrix == null) return 1.0;
		var frobenius = matrix.a * matrix.a + matrix.b * matrix.b + matrix.c * matrix.c + matrix.d * matrix.d;
		var determinant = matrix.a * matrix.d - matrix.b * matrix.c;
		var discriminant = Math.max(0, frobenius * frobenius - 4 * determinant * determinant);
		var minEigenvalue = (frobenius - Math.sqrt(discriminant)) * 0.5;
		if (minEigenvalue <= 0) return MAX_NATIVE_SCALE;
		return Math.min(MAX_NATIVE_SCALE, Math.max(1.0, Math.ceil(1.0 / Math.sqrt(minEigenvalue))));
	}

	public static function rasterize(shape:ShapeData, bitmapFor:Int->Null<SwfBitmapData>, pixelScale:Float = 1.0,
			?onProgress:Void->Void):Null<SwfRasterShape> {
		if (pixelScale <= 0) pixelScale = 1.0;
		var info = SwfShapeMesh.contours(shape);
		var b = info.bounds;
		if (b.right <= b.left || b.bottom <= b.top) return null;
		var left = 0, top = 0, width = 0, height = 0;
		// Reduce texture density only. The tile must still span the original local bounds.
		while (true) {
			left = Math.floor(b.left / TWIPS * pixelScale);
			top = Math.floor(b.top / TWIPS * pixelScale);
			width = Math.ceil(b.right / TWIPS * pixelScale) - left;
			height = Math.ceil(b.bottom / TWIPS * pixelScale) - top;
			var area = width * 1.0 * height;
			if (area <= MAX_PIXELS && width <= MAX_DIMENSION && height <= MAX_DIMENSION) break;
			pixelScale *= Math.min(Math.sqrt(MAX_PIXELS / area), MAX_DIMENSION / Math.max(width, height)) * 0.999;
		}

		var active = [for (fill in info.fills) if (fill.edges.length > 0) new ShapePaint(fill, bitmapFor)];
		if (active.length == 0) return null;
		var rgba = Bytes.alloc(width * height * 4);
		var row = [for (_ in 0...(width * SAMPLE_COUNT)) 0];
		var nonempty = false;
		for (py in 0...height) {
			if ((py & 31) == 0 && onProgress != null) onProgress();
			for (i in 0...row.length) row[i] = 0;
			for (subY in 0...SAMPLES) {
				var sy = (top + py + (subY + 0.5) / SAMPLES) / pixelScale;
				for (paint in active) paint.scan(row, width, subY, sy, left / pixelScale, pixelScale);
			}
			for (px in 0...width) {
				var a = 0, r = 0, g = 0, b = 0;
				for (s in 0...SAMPLE_COUNT) {
					var c = row[px * SAMPLE_COUNT + s];
					a += c >>> 24;
					r += (c >>> 16) & 255;
					g += (c >>> 8) & 255;
					b += c & 255;
				}
				if (a == 0) continue;
				var p = (py * width + px) * 4;
				rgba.set(p, Math.round(r * 255.0 / a));
				rgba.set(p + 1, Math.round(g * 255.0 / a));
				rgba.set(p + 2, Math.round(b * 255.0 / a));
				rgba.set(p + 3, Math.round(a / SAMPLE_COUNT));
				nonempty = true;
			}
		}
		if (nonempty)
			bleedTransparentEdgeRgb(rgba, width, height);
		return nonempty ? {x: left / pixelScale, y: top / pixelScale,
			bitmap: new SwfBitmapData(width, height, rgba), pixelScale: pixelScale} : null;
	}

	/**
	 * 将字形/形状边缘相邻的 `alpha == 0` 透明像素的隐藏 RGB 扩展为邻近实心像素颜色（保持 `alpha = 0` 不变），
	 * 消除 GPU 双线性插值在边缘与默认黑底 `(0,0,0,0)` 混合产生的灰黑镶边。
	 */
	static function bleedTransparentEdgeRgb(rgba:Bytes, width:Int, height:Int):Void {
		if (width <= 1 || height <= 1)
			return;
		var rowStride = width << 2;
		for (y in 0...height) {
			var rowOff = y * rowStride;
			for (x in 0...width) {
				var p = rowOff + (x << 2);
				if (rgba.get(p + 3) != 0)
					continue;
				var rSum = 0, gSum = 0, bSum = 0, wSum = 0;
				if (x > 0) {
					var aL = rgba.get(p - 1);
					if (aL > 0) { rSum += rgba.get(p - 4) * aL; gSum += rgba.get(p - 3) * aL; bSum += rgba.get(p - 2) * aL; wSum += aL; }
				}
				if (x + 1 < width) {
					var aR = rgba.get(p + 7);
					if (aR > 0) { rSum += rgba.get(p + 4) * aR; gSum += rgba.get(p + 5) * aR; bSum += rgba.get(p + 6) * aR; wSum += aR; }
				}
				if (y > 0) {
					var up = p - rowStride;
					var aU = rgba.get(up + 3);
					if (aU > 0) { rSum += rgba.get(up) * aU; gSum += rgba.get(up + 1) * aU; bSum += rgba.get(up + 2) * aU; wSum += aU; }
				}
				if (y + 1 < height) {
					var dn = p + rowStride;
					var aD = rgba.get(dn + 3);
					if (aD > 0) { rSum += rgba.get(dn) * aD; gSum += rgba.get(dn + 1) * aD; bSum += rgba.get(dn + 2) * aD; wSum += aD; }
				}
				if (wSum > 0) {
					rgba.set(p, Std.int((rSum + (wSum >> 1)) / wSum));
					rgba.set(p + 1, Std.int((gSum + (wSum >> 1)) / wSum));
					rgba.set(p + 2, Std.int((bSum + (wSum >> 1)) / wSum));
				}
			}
		}
	}

}

private typedef ShapeEdge = {x0:Float, y0:Float, x1:Float, y1:Float};
private typedef Crossing = {x:Float, direction:Int};

@:access(swf.SwfShapeRasterizer)
private class ShapePaint {
	final winding:Bool;
	final scanEdges:Array<ShapeEdge>;
	final activeEdges:Array<ShapeEdge> = [];
	final crossings:Array<Crossing> = [];
	final crossingPool:Array<Crossing> = [];
	var nextEdge:Int = 0;
	var solid:Int = 0;
	var bitmap:SwfBitmapData;
	var gradient:Null<ShapeGradient>;
	var inverse:Affine2D;
	var repeat:Bool;
	var smooth:Bool;

	public function new(fill:MeshFill, bitmapFor:Int->Null<SwfBitmapData>) {
		winding = fill.winding;
		var unit = SwfShapeRasterizer.TWIPS;
		scanEdges = [for (e in fill.edges) if (e.y0 != e.y1)
			{x0:e.x0 / unit, y0:e.y0 / unit, x1:e.x1 / unit, y1:e.y1 / unit}];
		scanEdges.sort((a, b) -> Reflect.compare(Math.min(a.y0, a.y1), Math.min(b.y0, b.y1)));
		switch (fill.style) {
			case FSSolid(c): solid = pack(c.r, c.g, c.b, 255);
			case FSSolidAlpha(c): solid = premultiply(pack(c.r, c.g, c.b, c.a));
			case FSLinearGradient(m, grad): gradient = new ShapeGradient(m, grad, false, 0);
			case FSRadialGradient(m, grad): gradient = new ShapeGradient(m, grad, true, 0);
			case FSFocalGradient(m, focal): gradient = new ShapeGradient(m, focal.data, true, Tools.signExtend(focal.focalPoint, 16) / 256.0);
			case FSBitmap(id, m, repeat, smooth):
				// 65535 is Flash's sentinel for a missing bitmap fill.
				if (id == 65535) return;
				inverse = SwfShapeMesh.inverseFillMatrix(m);
				if (inverse == null) return;
				bitmap = bitmapFor(id);
				if (bitmap == null) {
					inverse = null;
					return;
				}
				this.repeat = repeat;
				this.smooth = smooth;
		}
	}

	public function scan(row:Array<Int>, width:Int, subY:Int, y:Float, left:Float, pixelScale:Float):Void {
		crossings.resize(0);
		var activeCount = 0;
		for (e in activeEdges) {
			if (Math.max(e.y0, e.y1) <= y) continue;
			activeEdges[activeCount++] = e;
			addCrossing(e, y);
		}
		activeEdges.resize(activeCount);
		while (nextEdge < scanEdges.length && Math.min(scanEdges[nextEdge].y0, scanEdges[nextEdge].y1) <= y) {
			var e = scanEdges[nextEdge++];
			if (Math.max(e.y0, e.y1) <= y) continue;
			activeEdges.push(e);
			addCrossing(e, y);
		}
		crossings.sort((a, b) -> Reflect.compare(a.x, b.x));
		var count = 0, previous = 0.0;
		var samples = SwfShapeRasterizer.SAMPLES;
		for (c in crossings) {
			if (count != 0 && c.x > previous) {
				var first = Math.ceil((previous - left) * pixelScale * samples - 0.5);
				var end = Math.ceil((c.x - left) * pixelScale * samples - 0.5);
				if (first < 0) first = 0;
				if (end > width * samples) end = width * samples;
				for (ix in first...end) {
					var color = fillColor(left + (ix + 0.5) / (pixelScale * samples), y);
					var index = Std.int(ix / samples) * SwfShapeRasterizer.SAMPLE_COUNT + subY * samples + ix % samples;
					if (color != 0) row[index] = over(color, row[index]);
				}
			}
			count = winding ? count + c.direction : 1 - count;
			previous = c.x;
		}
	}

	inline function fillColor(x:Float, y:Float):Int
		return bitmap != null ? sampleBitmap(x, y) : gradient != null ? gradient.sample(x, y) : solid;

	inline function addCrossing(edge:ShapeEdge, y:Float):Void {
		var i = crossings.length;
		var crossing = i < crossingPool.length ? crossingPool[i] : null;
		if (crossing == null) {
			crossing = {x: 0, direction: 0};
			crossingPool.push(crossing);
		}
		crossing.x = edge.x0 + (y - edge.y0) * (edge.x1 - edge.x0) / (edge.y1 - edge.y0);
		crossing.direction = edge.y1 > edge.y0 ? 1 : -1;
		crossings.push(crossing);
	}

	function sampleBitmap(x:Float, y:Float):Int {
		var u = x * inverse.a + y * inverse.c + inverse.x;
		var v = x * inverse.b + y * inverse.d + inverse.y;
		if (!smooth) return pixel(Math.floor(u), Math.floor(v));
		u -= 0.5;
		v -= 0.5;
		var ix = Math.floor(u), iy = Math.floor(v), fx = u - ix, fy = v - iy;
		return lerp(lerp(pixel(ix, iy), pixel(ix + 1, iy), fx),
			lerp(pixel(ix, iy + 1), pixel(ix + 1, iy + 1), fx), fy);
	}

	inline function pixel(x:Int, y:Int):Int {
		var w = bitmap.width, h = bitmap.height;
		if (repeat) {
			x = x % w;
			y = y % h;
			if (x < 0) x += w;
			if (y < 0) y += h;
		} else {
			x = x < 0 ? 0 : (x >= w ? w - 1 : x);
			y = y < 0 ? 0 : (y >= h ? h - 1 : y);
		}
		return premultiply(bitmap.getARGB(x, y));
	}

	public static inline function pack(r:Int, g:Int, b:Int, a:Int):Int return (a << 24) | (r << 16) | (g << 8) | b;
	static inline function channel(c:Int, shift:Int):Int return (c >>> shift) & 255;
	static inline function scale(c:Int, a:Int):Int return Std.int((c * a + 127) / 255);
	public static inline function premultiply(c:Int):Int {
		var a = c >>> 24;
		return a == 255 ? c : pack(scale(channel(c, 16), a), scale(channel(c, 8), a), scale(channel(c, 0), a), a);
	}
	static inline function blend(a:Int, b:Int, t:Float):Int return Math.round(a + (b - a) * t);
	static inline function lerp(a:Int, b:Int, t:Float):Int return a == b ? a : pack(
		blend(channel(a, 16), channel(b, 16), t), blend(channel(a, 8), channel(b, 8), t),
		blend(channel(a, 0), channel(b, 0), t), blend(a >>> 24, b >>> 24, t));
	static inline function over(src:Int, dst:Int):Int {
		var a = src >>> 24, inv = 255 - a;
		return inv == 0 || dst == 0 ? src : pack(channel(src, 16) + scale(channel(dst, 16), inv),
			channel(src, 8) + scale(channel(dst, 8), inv), channel(src, 0) + scale(channel(dst, 0), inv), a + scale(dst >>> 24, inv));
	}
}

/** SWF's canonical gradient space is a 32768-twip square centered at the origin. */
private class ShapeGradient {
	final inverse:Affine2D;
	final radial:Bool;
	final focal:Float;
	final spread:SpreadMode;
	final interpolate:InterpolationMode;
	final ramp:Array<Int> = [];

	public function new(matrix:Matrix, data:Gradient, radial:Bool, focal:Float) {
		this.radial = radial;
		this.focal = focal;
		spread = data.spread;
		interpolate = data.interpolate;
		inverse = SwfShapeMesh.inverseFillMatrix(matrix);
		var stops:Array<{position:Float, color:Int}> = [];
		for (record in data.data) switch (record) {
			case GRRGB(position, color): stops.push({position:position / 255.0, color:ShapePaint.pack(color.r, color.g, color.b, 255)});
			case GRRGBA(position, color): stops.push({position:position / 255.0, color:ShapePaint.pack(color.r, color.g, color.b, color.a)});
		}
		stops.sort((a, b) -> Reflect.compare(a.position, b.position));
		// Gradient ratios are UI8. Interpolate and premultiply once per ratio.
		for (i in 0...256) ramp.push(stops.length == 0 ? 0 : colorAt(stops, i / 255.0));
	}

	public function sample(x:Float, y:Float):Int {
		if (inverse == null) return ramp[radial ? 0 : 128];
		var gx = (x * inverse.a + y * inverse.c + inverse.x) / 16384.0;
		var t = (gx + 1.0) * 0.5;
		if (radial) {
			var gy = (x * inverse.b + y * inverse.d + inverse.y) / 16384.0;
			if (focal == 0) t = Math.sqrt(gx * gx + gy * gy);
			else {
				// Distance from the focus divided by the distance to the unit circle along that ray.
				var dx = gx - focal, distance2 = dx * dx + gy * gy;
				var dot = focal * dx;
				var denom = Math.sqrt(Math.max(0, dot * dot + distance2 * (1 - focal * focal))) - dot;
				t = distance2 == 0 ? 0 : denom <= 0 ? 1 : distance2 / denom;
			}
		}
		return ramp[Math.round(applySpread(t) * 255)];
	}

	function colorAt(stops:Array<{position:Float, color:Int}>, t:Float):Int {
		if (t <= stops[0].position) return ShapePaint.premultiply(stops[0].color);
		var last = stops[stops.length - 1];
		if (t >= last.position) return ShapePaint.premultiply(last.color);
		for (i in 1...stops.length) {
			var right = stops[i], left = stops[i - 1];
			if (t > right.position) continue;
			var range = right.position - left.position;
			var amount = range <= 0 ? 1.0 : (t - left.position) / range;
			return ShapePaint.premultiply(interpolateColor(left.color, right.color, amount));
		}
		return ShapePaint.premultiply(last.color);
	}

	function applySpread(value:Float):Float return switch (spread) {
		case SMRepeat: value - Math.floor(value);
		case SMReflect:
			var repeated = value - Math.floor(value / 2.0) * 2.0;
			repeated > 1.0 ? 2.0 - repeated : repeated;
		case SMPad | SMReserved: value < 0 ? 0 : value > 1 ? 1 : value;
	}

	function interpolateColor(a:Int, b:Int, amount:Float):Int {
		var linear = interpolate == IMLinearRGB;
		return ShapePaint.pack(interpolateChannel((a >>> 16) & 255, (b >>> 16) & 255, amount, linear),
			interpolateChannel((a >>> 8) & 255, (b >>> 8) & 255, amount, linear),
			interpolateChannel(a & 255, b & 255, amount, linear),
			Math.round(((a >>> 24) & 255) + (((b >>> 24) & 255) - ((a >>> 24) & 255)) * amount));
	}

	static function interpolateChannel(a:Int, b:Int, amount:Float, linear:Bool):Int {
		if (!linear) return Math.round(a + (b - a) * amount);
		var x = toLinear(a / 255.0), y = toLinear(b / 255.0);
		var value = x + (y - x) * amount;
		return Math.round(toSrgb(value) * 255.0);
	}

	static inline function toLinear(value:Float):Float
		return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
	static inline function toSrgb(value:Float):Float
		return value <= 0.0031308 ? value * 12.92 : 1.055 * Math.pow(value, 1.0 / 2.4) - 0.055;
}
