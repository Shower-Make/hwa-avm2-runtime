package swf;
import format.swf.Data.Matrix;
import format.swf.Data.Rect;

import display.Affine2D;
import format.swf.Data.FillStyle;
import format.swf.Data.LineStyle;
import format.swf.Data.ShapeData;
import swf.SwfBitmapDecoder.SwfBitmapData;

/** CPU-built triangle data for a textured SWF vector shape. */
typedef SwfMeshVertex = {x:Float, y:Float, u:Float, v:Float};
typedef SwfMeshBatch = {style:FillStyle, repeat:Bool, smooth:Bool, vertices:Array<SwfMeshVertex>};
typedef SwfShapeMeshData = {batches:Array<SwfMeshBatch>, bounds:{x:Float,y:Float,width:Float,height:Float}};

/**
	Converts SWF fill edges into textured trapezoid triangles. The edge arrangement
	keeps the original fill rule, including holes and disconnected islands, while
	avoiding a full CPU raster pass for every shape.
*/
class SwfShapeMesh {
	static inline var TWIPS = 20.0;

	/** Both tessellation and CPU baking use these contours, in twips. */
	public static function contours(shape:ShapeData):{bounds:Rect, fills:Array<MeshFill>} {
		var info = switch (shape) {
			case SHDShape1(b, s), SHDShape2(b, s), SHDShape3(b, s): {bounds:b, styles:s, winding:false};
			case SHDShape4(s): {bounds:s.shapeBounds, styles:s.shapes, winding:s.useWinding};
		};
		var fills = [for (style in info.styles.fillStyles) new MeshFill(style, info.winding)];
		var strokes = [for (style in info.styles.lineStyles) new MeshStroke(style)];
		var lineBase = 0;
		var fill0 = 0, fill1 = 0, base = 0, line = 0, x = 0.0, y = 0.0;
		for (record in info.styles.shapeRecords) switch (record) {
			case SHRChange(c):
				if (c.moveTo != null) { x = c.moveTo.dx; y = c.moveTo.dy; }
				if (c.fillStyle0 != null) fill0 = c.fillStyle0.idx == 0 ? 0 : base + c.fillStyle0.idx;
				if (c.fillStyle1 != null) fill1 = c.fillStyle1.idx == 0 ? 0 : base + c.fillStyle1.idx;
				if (c.lineStyle != null) line = c.lineStyle.idx == 0 ? 0 : lineBase + c.lineStyle.idx;
				if (c.newStyles != null) {
					lineBase = strokes.length;
					for (style in c.newStyles.lineStyles) strokes.push(new MeshStroke(style));
					base = fills.length;
					for (style in c.newStyles.fillStyles) fills.push(new MeshFill(style, info.winding));
				}
			case SHREdge(dx, dy):
				if (line > strokes.length) throw "SWF shape references an invalid line style";
				if (line != 0) strokes[line - 1].edges.push({x0:x,y0:y,x1:x+dx,y1:y+dy});
				addEdge(fills, fill0, fill1, x, y, x + dx, y + dy);
				x += dx; y += dy;
			case SHRCurvedEdge(cdx, cdy, adx, ady):
				if (line > strokes.length) throw "SWF shape references an invalid line style";
				var cx = x + cdx, cy = y + cdy, ex = cx + adx, ey = cy + ady;
				flatten(fills, fill0, fill1, x, y, cx, cy, ex, ey, 0, line == 0 ? null : strokes[line - 1]);
				x = ex; y = ey;
			case SHREnd:
		}

		for (stroke in strokes) {
			if (stroke.edges.length == 0) continue;
			var style:FillStyle = switch (stroke.style.data) {
				case LSRGB(rgb): FSSolid(rgb);
				case LSRGBA(rgba): FSSolidAlpha(rgba);
				case LS2(s): switch (s.fill) {
					case LS2FColor(color): FSSolidAlpha(color);
					case LS2FStyle(fill): fill;
					case null: continue;
				}
			};
			if (style.match(FSSolidAlpha({a:0}))) continue;
			fills.push(new MeshFill(style, true, stroke.roundOutline()));
		}
		return {bounds:info.bounds, fills:fills};
	}

	public static function build(shape:ShapeData, bitmapFor:Int->Null<SwfBitmapData>):Null<SwfShapeMeshData> {
		var info = contours(shape);
		var batches = [];
		for (fill in info.fills) {
			if (fill.edges.length == 0) continue;
			var mapping = mappingFor(fill.style, bitmapFor);
			if (mapping == null) return null;
			var vertices:Array<SwfMeshVertex> = [];
			triangulateFill(fill.edges, fill.winding, mapping, vertices);
			if (vertices.length > 0) {
				var needsRepeat = mapping.repeat;
				if (needsRepeat && mapping.bitmap != null) {
					needsRepeat = false;
					for (v in vertices) {
						if (v.u < -0.001 || v.u > 1.001 || v.v < -0.001 || v.v > 1.001) {
							needsRepeat = true;
							break;
						}
					}
				}
				batches.push({style:fill.style, repeat:needsRepeat, smooth:mapping.smooth, vertices:vertices});
			}
		}
		var b = info.bounds;
		return {batches:batches, bounds:{x:b.left / TWIPS, y:b.top / TWIPS,
			width:(b.right - b.left) / TWIPS, height:(b.bottom - b.top) / TWIPS}};
	}

	/** Map local pixels back into the bitmap or gradient coordinate system. */
	public static function inverseFillMatrix(matrix:Matrix):Null<Affine2D> {
		var m = SwfLoader.matrixToAffine(matrix);
		var det = m.a * m.d - m.b * m.c;
		if (det == 0) return null;
		var k = TWIPS / det;
		return {a:m.d * k, b:-m.b * k, c:-m.c * k, d:m.a * k,
			x:(m.c * m.y - m.d * m.x) * k, y:(m.b * m.x - m.a * m.y) * k};
	}

	static function mappingFor(style:FillStyle, bitmapFor:Int->Null<SwfBitmapData>):{bitmap:Null<SwfBitmapData>, inverse:Null<Affine2D>, repeat:Bool, smooth:Bool} {
		return switch (style) {
			case FSBitmap(id, matrix, repeat, smooth):
				if (id == 65535) return null;
				var inverse = inverseFillMatrix(matrix);
				if (inverse == null) return null;
				var bitmap = bitmapFor(id);
				if (bitmap == null) return null;
				{bitmap:bitmap, inverse:inverse, repeat:repeat, smooth:smooth};
			case FSSolid(_) | FSSolidAlpha(_): {bitmap:null, inverse:null, repeat:false, smooth:false};
			case FSLinearGradient(_, _), FSRadialGradient(_, _), FSFocalGradient(_, _): null;
		};
	}

	static function addEdge(fills:Array<MeshFill>, f0:Int, f1:Int, x0:Float, y0:Float, x1:Float, y1:Float):Void {
		if (f0 == f1) return;
		if (f0 > fills.length || f1 > fills.length) throw "SWF shape references an invalid fill style";
		if (f0 > 0) fills[f0 - 1].edges.push({x0:x1,y0:y1,x1:x0,y1:y0});
		if (f1 > 0) fills[f1 - 1].edges.push({x0:x0,y0:y0,x1:x1,y1:y1});
	}

	static function flatten(fills:Array<MeshFill>, f0:Int, f1:Int, x0:Float, y0:Float,
		cx:Float, cy:Float, x1:Float, y1:Float, depth:Int, stroke:Null<MeshStroke>):Void {
		if (depth >= 10 || (Math.abs(x0 + x1 - 2 * cx) <= 10 && Math.abs(y0 + y1 - 2 * cy) <= 10)) {
			addEdge(fills, f0, f1, x0, y0, x1, y1);
			if (stroke != null) stroke.edges.push({x0:x0,y0:y0,x1:x1,y1:y1});
			return;
		}
		var lx=(x0+cx)*0.5, ly=(y0+cy)*0.5, rx=(cx+x1)*0.5, ry=(cy+y1)*0.5;
		var mx=(lx+rx)*0.5, my=(ly+ry)*0.5;
		flatten(fills,f0,f1,x0,y0,lx,ly,mx,my,depth+1,stroke);
		flatten(fills,f0,f1,mx,my,rx,ry,x1,y1,depth+1,stroke);
	}

	static function triangulateFill(edges:Array<MeshEdge>, winding:Bool, mapping:{bitmap:Null<SwfBitmapData>, inverse:Null<Affine2D>, repeat:Bool, smooth:Bool}, output:Array<SwfMeshVertex>):Void {
		var ys:Array<Float> = [];
		for (e in edges) { ys.push(e.y0); ys.push(e.y1); }
		ys.sort(Reflect.compare);
		var unique:Array<Float> = [];
		for (value in ys) if (unique.length == 0 || Math.abs(value - unique[unique.length - 1]) > 0.00001) unique.push(value);
		var crossings:Array<MeshCrossing> = [];
		for (i in 0...(unique.length - 1)) {
			var y0 = unique[i], y1 = unique[i + 1];
			if (y1 - y0 <= 0.00001) continue;
			var ym = (y0 + y1) * 0.5;
			crossings.resize(0);
			for (e in edges) if ((e.y0 <= ym && ym < e.y1) || (e.y1 <= ym && ym < e.y0))
				crossings.push({x:atY(e,ym), direction:e.y1 > e.y0 ? 1 : -1, edge:e});
			crossings.sort((a,b) -> Reflect.compare(a.x,b.x));
			var count = 0;
			var left:Null<MeshEdge> = null;
			for (crossing in crossings) {
				var before = winding ? count != 0 : (count & 1) != 0;
				count = winding ? count + crossing.direction : count + 1;
				var after = winding ? count != 0 : (count & 1) != 0;
				if (!before && after) left = crossing.edge;
				else if (before && !after && left != null) {
					var lx0=atY(left,y0)/TWIPS, lx1=atY(left,y1)/TWIPS;
					var rx0=atY(crossing.edge,y0)/TWIPS, rx1=atY(crossing.edge,y1)/TWIPS;
					var top={x:lx0,y:y0/TWIPS}, topRight={x:rx0,y:y0/TWIPS};
					var bottomRight={x:rx1,y:y1/TWIPS}, bottom={x:lx1,y:y1/TWIPS};
					triangle(output,top,topRight,bottomRight,mapping);
					triangle(output,top,bottomRight,bottom,mapping);
					left = null;
				}
			}
		}
	}

	static inline function atY(e:MeshEdge,y:Float):Float return e.x0 + (y-e.y0)*(e.x1-e.x0)/(e.y1-e.y0);

	static function triangle(out:Array<SwfMeshVertex>, a:{x:Float,y:Float}, b:{x:Float,y:Float}, c:{x:Float,y:Float}, mapping:{bitmap:Null<SwfBitmapData>, inverse:Null<Affine2D>, repeat:Bool, smooth:Bool}):Void {
		if (Math.abs((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)) < 0.000001) return;
		out.push(vertex(a,mapping));
		out.push(vertex(b,mapping));
		out.push(vertex(c,mapping));
	}

	static function vertex(p:{x:Float,y:Float}, mapping:{bitmap:Null<SwfBitmapData>, inverse:Null<Affine2D>, repeat:Bool, smooth:Bool}):SwfMeshVertex {
		if (mapping.bitmap == null) return {x:p.x,y:p.y,u:0,v:0};
		var m=mapping.inverse, u=p.x*m.a+p.y*m.c+m.x, v=p.x*m.b+p.y*m.d+m.y;
		return {x:p.x,y:p.y,u:u/mapping.bitmap.width,v:v/mapping.bitmap.height};
	}
}

class MeshFill {
	public final style:FillStyle;
	public final winding:Bool;
	public final edges:Array<MeshEdge>;
	public function new(style:FillStyle, winding:Bool, ?edges:Array<MeshEdge>) {
		this.style = style;
		this.winding = winding;
		this.edges = edges ?? [];
	}
}
private class MeshStroke {
	public final style:LineStyle;
	public final edges:Array<MeshEdge> = [];
	public function new(style:LineStyle) this.style = style;

	// Each segment contributes a capsule. Nonzero winding unions the overlaps
	// before drawing so translucent joins receive the stroke color only once.
	public function roundOutline():Array<MeshEdge> {
		var result:Array<MeshEdge> = [];
		var radius = style.width == 0 ? 10.0 : style.width * 0.5;
		var steps = Std.int(Math.max(4, Math.min(32, Math.ceil(Math.sqrt(radius)))));
		for (e in edges) {
			if (e.x0 == e.x1 && e.y0 == e.y1) continue;
			var angle = Math.atan2(e.y1 - e.y0, e.x1 - e.x0) + Math.PI * 0.5;
			var ax = e.x0 + Math.cos(angle) * radius, ay = e.y0 + Math.sin(angle) * radius;
			var x = ax, y = ay;
			for (end in 0...2) {
				var cx = end == 0 ? e.x0 : e.x1, cy = end == 0 ? e.y0 : e.y1;
				for (i in 0...(steps + 1)) {
					if (end == 0 && i == 0) continue;
					var a = angle + Math.PI * (end + i / steps);
					var nx = cx + Math.cos(a) * radius, ny = cy + Math.sin(a) * radius;
					result.push({x0:x,y0:y,x1:nx,y1:ny});
					x = nx;
					y = ny;
				}
			}
			result.push({x0:x,y0:y,x1:ax,y1:ay});
		}
		return result;
	}
}
private typedef MeshEdge = {x0:Float,y0:Float,x1:Float,y1:Float};
private typedef MeshCrossing = {x:Float,direction:Int,edge:MeshEdge};
