package swf.avm2;

import display.IDisplayMeshBackend.MeshVertex;
import swf.avm2.SwfAvm2Builtins as AS;
import swf.SwfShapeMesh;

/** Flash graphics commands are kept as ordinary vectors so AS3 can edit or reuse a path. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2GraphicsPath {
	static final sizes = [0,2,2,4,4,4,6];

	@:avm2Factory("flash.display.GraphicsPath")
	public static function create(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var path = new SwfAvm2Record();
		path.tagTypes(["GraphicsPath", "flash.display.GraphicsPath", "IGraphicsPath", "flash.display.IGraphicsPath",
			"IGraphicsData", "flash.display.IGraphicsData"]);
		var winding = args.length > 2 ? AS.toString(args[2]) : "evenOdd";
		validateWinding(rt, winding);
		path.values.set("winding", winding);
		path.values.set("commands", args.length > 0 ? args[0] : null);
		path.values.set("data", args.length > 1 ? args[1] : null);
		path.write = (name, value) -> {
			if (name == "winding") validateWinding(rt, AS.toString(value));
			return false;
		};
		return path;
	}

	@:avm2Method("flash.display.GraphicsPath.moveTo", 1)
	@:avm2Method("flash.display.GraphicsPath.lineTo", 2)
	@:avm2Method("flash.display.GraphicsPath.curveTo", 3)
	@:avm2Method("flash.display.GraphicsPath.wideMoveTo", 4)
	@:avm2Method("flash.display.GraphicsPath.wideLineTo", 5)
	@:avm2Method("flash.display.GraphicsPath.cubicCurveTo", 6)
	public static function bindCommand(rt:SwfAvm2Runtime, path:SwfAvm2Record, op:Int):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, a -> {
			var wide = op == 4 || op == 5;
			if (a.length < (wide ? 2 : sizes[op])) rt.throwAvmError("ArgumentError", "Missing path coordinates", 1063);
			var commands = Std.downcast(path.values.get("commands"), SwfAvm2Vector);
			var data = Std.downcast(path.values.get("data"), SwfAvm2Vector);
			if (commands == null) path.values.set("commands", commands = new SwfAvm2Vector(rt, "int"));
			if (data == null) path.values.set("data", data = new SwfAvm2Vector(rt, "Number"));
			var ci = commands.getLength(), di = data.getLength();
			if (commands.fixed || data.fixed || ci >= SwfAvm2Vector.MAX_VECTOR_LEN || di > SwfAvm2Vector.MAX_VECTOR_LEN-sizes[op])
				rt.throwAvmError("RangeError","Cannot extend graphics path",1126);
			commands.setAt(ci,op);
			for (j in 0...sizes[op]) data.setAt(di+j, wide && j < 2 ? 0. : AS.toNumber(a[wide ? j-2 : j]));
			return null;
		});
	}

	static function validateWinding(rt:SwfAvm2Runtime, winding:String):Void {
		if (winding != "evenOdd" && winding != "nonZero") rt.throwAvmError("ArgumentError","Invalid winding",2008);
	}

	static function submit(p:SwfAvm2UiPeer, vertices:Array<MeshVertex>):Void {
		if (vertices.length == 0) return;
		p.pushFillBatch({vertices:vertices, color:p.gfxFillColor, alpha:p.gfxFillAlpha, tile:p.gfxFillTile,
			repeat:p.gfxFillTile != null, smooth:true}, p.gfxFillBitmapObj);
		p.rebuildGraphicsMesh();
	}

	public static function draw(p:SwfAvm2UiPeer, name:String, args:Array<Dynamic>):Void {
		if (name == "copyFrom") {
			var source = Std.downcast(args[0],SwfAvm2Object);
			var other = source == null ? null : source.uiPeer;
			if (other == null || other == p || other.parentObj == null || p.parentObj == null) return;
			p.clearGraphicsBatches();
			for (batch in other.graphicsBatches) p.pushGraphicsBatch(batch);
			for (ref in other.gfxBitmapRefs) p.gfxBitmapRefs.push(ref);
			var dest = p.parentObj.uiPeer, src = other.parentObj.uiPeer;
			dest.gfxBounds = null;
			if (src.gfxBounds != null) p.expandGfxBounds(src.gfxBounds.x,src.gfxBounds.y,src.gfxBounds.width,src.gfxBounds.height);
			p.gfxPenX = other.gfxPenX;
			p.gfxPenY = other.gfxPenY;
			p.rebuildGraphicsMesh();
			return;
		}
		if (name == "drawTriangles") return triangles(p, args);
		var rt = p.owner.runtime;
		var path = name == "drawPath";
		var cmds = path ? Std.downcast(args[0],SwfAvm2Vector) : null;
		var data = path ? Std.downcast(args[1],SwfAvm2Vector) : null;
		var winding = path && args.length > 2 ? AS.toString(args[2]) : "evenOdd";
		validateWinding(rt,winding);
		if (path && (cmds == null || data == null)) rt.throwAvmError("TypeError","Path requires commands and data",2007);
		var count = path ? cmds.getLength() : 1;
		var cursor = 0;
		var x = path ? 0. : p.gfxPenX, y = path ? 0. : p.gfxPenY;
		var startX = x, startY = y;
		var edges:Array<{x0:Float,y0:Float,x1:Float,y1:Float}> = [];
		var fill = path && p.gfxFillActive && p.gfxFillAlpha > 0;
		function edge(nx:Float,ny:Float):Void {
			if (fill && y != ny) edges.push({x0:x*20,y0:y*20,x1:nx*20,y1:ny*20});
		}
		function line(nx:Float,ny:Float) {
			edge(nx,ny);
			p.pushLineSegment(x,y,nx,ny);
			x = nx;
			y = ny;
		}
		function next():Float {
			return path ? AS.toNumber(data.getAt(cursor++)) : AS.toNumber(args[cursor++]);
		}
		// Bound the work passed to the CPU scanline tessellator.
		var segments = 0;
		for (i in 0...count) {
			var op = path ? AS.toInt32(cmds.getAt(i)) : name == "curveTo" ? 3 : 6;
			if (op < 0 || op >= sizes.length || cursor + sizes[op] > (path ? data.getLength() : args.length))
				rt.throwAvmError("ArgumentError","Invalid graphics path",2004);
			if (op == 0) continue;
			segments += op == 3 || op == 6 ? 16 : 1;
			if (segments > 4096) rt.throwAvmError("RangeError","Graphics path exceeds segment limit",1000);
			if (op == 4 || op == 5) cursor += 2;
			var ax = next(), ay = next();
			if (op == 1 || op == 4) {
				edge(startX,startY);
				x = startX = ax;
				y = startY = ay;
			} else if (op == 2 || op == 5) {
				line(ax,ay);
			} else {
				var x0 = x, y0 = y, bx = next(), by = next();
				var cx = op == 6 ? next() : 0., cy = op == 6 ? next() : 0.;
				for (k in 1...17) {
					var t = k/16., u = 1.-t;
					if (op == 3) line(x0*u*u+2*ax*u*t+bx*t*t, y0*u*u+2*ay*u*t+by*t*t);
					else line(x0*u*u*u+3*ax*u*u*t+3*bx*u*t*t+cx*t*t*t, y0*u*u*u+3*ay*u*u*t+3*by*u*t*t+cy*t*t*t);
				}
			}
		}
		p.gfxPenX = x;
		p.gfxPenY = y;
		if (fill && edges.length > 0) {
			edge(startX,startY);
			var verts:Array<MeshVertex> = [];
			@:privateAccess SwfShapeMesh.triangulateFill(edges,winding == "nonZero",
				{bitmap:null,inverse:null,repeat:false,smooth:true},verts);
			if (verts.length > 0) {
				var minX = verts[0].x, maxX = minX, minY = verts[0].y, maxY = minY;
				for (v in verts) {
					minX = Math.min(minX,v.x); minY = Math.min(minY,v.y);
					maxX = Math.max(maxX,v.x); maxY = Math.max(maxY,v.y);
					if (p.gfxFillTile != null) { v.u = v.x/p.gfxFillTile.width; v.v = v.y/p.gfxFillTile.height; }
				}
				p.expandGfxBounds(minX,minY,maxX-minX,maxY-minY);
				submit(p,verts);
			}
		}
	}

	static function triangles(p:SwfAvm2UiPeer,args:Array<Dynamic>):Void {
		var positions = Std.downcast(args[0],SwfAvm2Vector);
		var indices = args.length > 1 ? Std.downcast(args[1],SwfAvm2Vector) : null;
		var uv = args.length > 2 ? Std.downcast(args[2],SwfAvm2Vector) : null;
		var cull = args.length > 3 ? AS.toString(args[3]) : "none";
		var rt = p.owner.runtime;
		if (positions == null) rt.throwAvmError("TypeError","Missing vertices",2007);
		if (cull != "none" && cull != "positive" && cull != "negative")
			rt.throwAvmError("ArgumentError","Invalid triangle culling",2008);
		var n = positions.getLength() >> 1, count = indices == null ? n : indices.getLength();
		if (positions.getLength() % 2 != 0 || count % 3 != 0 || count > 196608 ||
			(uv != null && uv.getLength() != n*2 && uv.getLength() != n*3))
			rt.throwAvmError("ArgumentError","Invalid triangle data",2004);
		var stride = uv != null && uv.getLength() == n*3 ? 3 : 2;
		function vertex(i:Int):MeshVertex {
			var k = indices == null ? i : AS.toInt32(indices.getAt(i));
			if (k < 0 || k >= n) rt.throwAvmError("RangeError","Invalid vertex index",1125);
			return {x:AS.toNumber(positions.getAt(2*k)), y:AS.toNumber(positions.getAt(2*k+1)),
				u:uv == null ? 0. : AS.toNumber(uv.getAt(k*stride)), v:uv == null ? 0. : AS.toNumber(uv.getAt(k*stride+1))};
		}
		var out:Array<MeshVertex> = [];
		for (i in 0...Std.int(count/3)) {
			var a = vertex(3*i), b = vertex(3*i+1), c = vertex(3*i+2);
			var sign = (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x);
			if (sign == 0 || (sign > 0 && cull == "positive") || (sign < 0 && cull == "negative")) continue;
			var x = Math.min(a.x,Math.min(b.x,c.x)), y = Math.min(a.y,Math.min(b.y,c.y));
			p.expandGfxBounds(x,y,Math.max(a.x,Math.max(b.x,c.x))-x,Math.max(a.y,Math.max(b.y,c.y))-y);
			out.push(a); out.push(b); out.push(c);
		}
		submit(p,out);
	}
}
