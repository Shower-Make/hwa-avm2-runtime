package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import display.IDisplayMeshBackend.MeshVertex;

/** Graphics data descriptors share the same paths, mesh batches and resource lifetimes as Graphics. */
@:avm2Aliases("flash.display","IGraphicsFill","IGraphicsStroke","GradientType","SpreadMethod","InterpolationMethod")
@:avm2String("flash.display.GradientType.LINEAR","linear")
@:avm2String("flash.display.GradientType.RADIAL","radial")
@:avm2String("flash.display.SpreadMethod.PAD","pad")
@:avm2String("flash.display.SpreadMethod.REFLECT","reflect")
@:avm2String("flash.display.SpreadMethod.REPEAT","repeat")
@:avm2String("flash.display.InterpolationMethod.RGB","rgb")
@:avm2String("flash.display.InterpolationMethod.LINEAR_RGB","linearRGB")
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2GraphicsData {
	static function make(type:String,category:String,a:Array<Dynamic>,keys:Array<String>,defaults:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes([type,"flash.display."+type,"IGraphicsData","flash.display.IGraphicsData",category,"flash.display."+category]);
		for (i => k in keys) r.values.set(k,i < a.length ? a[i] : defaults[i]);
		return r;
	}

	@:avm2Factory("flash.display.GraphicsSolidFill")
	public static function solid(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsSolidFill","IGraphicsFill",a,["color","alpha"],[0,1.]);

	@:avm2Factory("flash.display.GraphicsEndFill")
	public static function end(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsEndFill","IGraphicsFill",a,[],[]);

	@:avm2Factory("flash.display.GraphicsBitmapFill")
	public static function bitmap(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsBitmapFill","IGraphicsFill",a,["bitmapData","matrix","repeat","smooth"],[null,null,true,false]);

	@:avm2Factory("flash.display.GraphicsGradientFill")
	public static function gradient(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsGradientFill","IGraphicsFill",a,
			["type","colors","alphas","ratios","matrix","spreadMethod","interpolationMethod","focalPointRatio"],
			["linear",null,null,null,null,"pad","rgb",0.]);

	@:avm2Factory("flash.display.GraphicsStroke")
	public static function stroke(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsStroke","IGraphicsStroke",a,["thickness","pixelHinting","scaleMode","caps","joints","miterLimit","fill"],
			[Math.NaN,false,"normal","none","round",3.,null]);

	@:avm2Factory("flash.display.GraphicsTrianglePath")
	public static function triangles(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record
		return make("GraphicsTrianglePath","IGraphicsPath",a,["vertices","indices","uvtData","culling"],[null,null,null,"none"]);

	static function apply(p:SwfAvm2UiPeer,r:SwfAvm2Record,line:Bool) {
		var m = r.values;
		function call(name:String,keys:Array<String>) p.buildMethod(name).call([for (k in keys) m.get(k)]);
		if (r.matchesTaggedType("GraphicsShaderFill")) {
			SwfAvm2Shader.begin(p,line,[m.get("shader"),m.get("matrix")]);
		} else if (r.matchesTaggedType("GraphicsSolidFill")) {
			if (line) {
				p.gfxLineColor = AS.toInt32(m.get("color")) & 0xffffff;
				p.gfxLineAlpha = AS.toNumber(m.get("alpha"));
			} else call("beginFill",["color","alpha"]);
		} else if (r.matchesTaggedType("GraphicsBitmapFill")) {
			call(line ? "lineBitmapStyle" : "beginBitmapFill",["bitmapData","matrix","repeat","smooth"]);
		} else if (r.matchesTaggedType("GraphicsGradientFill")) {
			call(line ? "lineGradientStyle" : "beginGradientFill",["type","colors","alphas","ratios","matrix","spreadMethod","interpolationMethod","focalPointRatio"]);
		} else if (!line && r.matchesTaggedType("GraphicsStroke")) {
			var fill = Std.downcast(m.get("fill"),SwfAvm2Record);
			p.buildMethod("lineStyle").call(fill == null ? [] : [m.get("thickness")]);
			if (fill != null) apply(p,fill,true);
		} else if (!line && r.matchesTaggedType("GraphicsEndFill")) call("endFill",[]);
		else if (!line && r.matchesTaggedType("GraphicsPath")) call("drawPath",["commands","data","winding"]);
		else if (!line && r.matchesTaggedType("GraphicsTrianglePath")) call("drawTriangles",["vertices","indices","uvtData","culling"]);
		else p.owner.runtime.throwAvmError("ArgumentError","Unsupported graphics element",2004);
	}

	static function read(p:SwfAvm2UiPeer,recurse:Bool):SwfAvm2Vector {
		var rt = p.owner.runtime;
		var result = new SwfAvm2Vector(rt,"flash.display.IGraphicsData");
		function add(r:SwfAvm2Record) result.setAt(result.getLength(),r);
		var pending = [p.parentObj];
		while (pending.length != 0) {
			var owner = pending.pop();
			if (owner == null || owner.disposed || owner.uiPeer == null) continue;
			var peer = owner.uiPeer;
			if (recurse) {
				var n = peer.getChildCount();
				while (n > 0) pending.push(peer.getChildAt(--n));
			}
			var g = peer.graphicsObj == null ? null : peer.graphicsObj.uiPeer;
			if (g == null) continue;
			for (batch in g.graphicsBatches) {
				var bmd:SwfAvm2Object = null;
				if (batch.tile != null) for (ref in g.gfxBitmapRefs) if (ref.uiPeer != null && ref.uiPeer.getBitmapDataTile() == batch.tile) {
					bmd = ref; break;
				}
				add(bmd == null ? solid(rt,[batch.color,batch.alpha]) : bitmap(rt,[bmd,null,batch.repeat,batch.smooth]));
				var xy = new SwfAvm2Vector(rt,"Number"), uv = bmd == null ? null : new SwfAvm2Vector(rt,"Number");
				for (v in batch.vertices) {
					var pos = peer == p.parentObj.uiPeer ? SwfAvm2Geometry.point(v.x,v.y) :
						p.parentObj.uiPeer.globalToLocalFast(peer.localToGlobalFast(SwfAvm2Geometry.point(v.x,v.y),true),true);
					xy.setAt(xy.getLength(),pos.gx);
					xy.setAt(xy.getLength(),pos.gy);
					if (uv != null) { uv.setAt(uv.getLength(),v.u); uv.setAt(uv.getLength(),v.v); }
				}
				add(triangles(rt,[xy,null,uv,"none"]));
				add(end(rt,[]));
			}
		}
		return result;
	}

	public static function method(p:SwfAvm2UiPeer,name:String):SwfAvm2Function {
		var rt = p.owner.runtime;
		return new SwfAvm2Function(rt,p.owner,null,function(a):Dynamic {
			switch (name) {
				case "beginShaderFill","lineShaderStyle": SwfAvm2Shader.begin(p,name == "lineShaderStyle",a);
				case "readGraphicsData": return read(p,a.length == 0 || AS.truthy(a[0]));
				case "drawGraphicsData":
					var vec = Std.downcast(a[0],SwfAvm2Vector);
					if (vec == null) rt.throwAvmError("TypeError","Expected graphics data",2007);
					for (v in vec.items) {
						var r = Std.downcast(v,SwfAvm2Record);
						if (r == null) rt.throwAvmError("TypeError","Invalid graphics record",1034);
						apply(p,r,false);
					}
				case "lineBitmapStyle":
					var obj = Std.downcast(a[0],SwfAvm2Object);
					if (obj == null || obj.uiPeer == null || obj.uiPeer.bmdWidth <= 0) rt.throwAvmError("TypeError","Expected BitmapData",2007);
					p.lineFill = bitmap(rt,a);
				case "lineGradientStyle":
					var colors:Array<Dynamic> = a[1], alphas:Array<Dynamic> = a[2], ratios:Array<Dynamic> = a[3];
					if (colors == null || alphas == null || ratios == null || colors.length == 0 || colors.length > 15 ||
						colors.length != alphas.length || colors.length != ratios.length || (a[0] != "linear" && a[0] != "radial"))
						rt.throwAvmError("ArgumentError","Invalid gradient stops",2004);
					p.lineFill = gradient(rt,[a[0],colors.copy(),alphas.copy(),ratios.copy(),a.length > 4 ? a[4] : null]);
			}
			return null;
		});
	}

	/** Map line endpoints through the inverse fill matrix. */
	public static function map(m:SwfAvm2Record,x:Float,y:Float):{x:Float,y:Float} {
		if (m == null) return {x:x,y:y};
		function n(k:String) return AS.toNumber(SwfAvm2Geometry.get(m,k));
		var a = n("a"), b = n("b"), c = n("c"), d = n("d"), det = a*d-b*c;
		if (Math.abs(det) < 1e-12) return {x:x,y:y};
		x -= n("tx"); y -= n("ty");
		return {x:(d*x-c*y)/det,y:(a*y-b*x)/det};
	}

	public static function segment(p:SwfAvm2UiPeer,x0:Float,y0:Float,x1:Float,y1:Float,nx:Float,ny:Float) {
		if (p.lineFill.matchesTaggedType("GraphicsShaderFill")) {
			var verts:Array<MeshVertex> = [];
			p.addQuadVertices(verts,x0+nx,y0+ny,x1+nx,y1+ny,x1-nx,y1-ny,x0-nx,y0-ny);
			SwfAvm2Shader.paint(p,p.lineFill,verts);
			return;
		}
		var style = p.lineFill.values, matrix = Std.downcast(style.get("matrix"),SwfAvm2Record);
		var image = Std.downcast(style.get("bitmapData"),SwfAvm2Object);
		var tile = image == null ? null : image.uiPeer.getBitmapDataTile();
		var steps = image != null ? 1 : 16;
		var colors:Array<Dynamic> = style.get("colors"), alphas:Array<Dynamic> = style.get("alphas"), ratios:Array<Dynamic> = style.get("ratios");
		for (i in 0...steps) {
			var a = i/steps, b = (i+1)/steps;
			var ax = x0+(x1-x0)*a, ay = y0+(y1-y0)*a, bx = x0+(x1-x0)*b, by = y0+(y1-y0)*b;
			var verts:Array<MeshVertex> = [];
			p.addQuadVertices(verts,ax+nx,ay+ny,bx+nx,by+ny,bx-nx,by-ny,ax-nx,ay-ny);
			var color = 0xffffff, alpha = 1.;
			if (image != null) {
				for (v in verts) {
					var uv = map(matrix,v.x,v.y);
					v.u = uv.x/image.uiPeer.bmdWidth;
					v.v = uv.y/image.uiPeer.bmdHeight;
				}
			} else {
				var xy = map(matrix,(ax+bx)/2,(ay+by)/2);
				var t = matrix == null ? (a+b)/2 : style.get("type") == "radial" ?
					Math.sqrt(xy.x*xy.x+xy.y*xy.y)/819.2 : xy.x/1638.4+0.5;
				t = Math.max(0,Math.min(255,t*255));
				var j = 0;
				while (j+1 < ratios.length && AS.toNumber(ratios[j+1]) <= t) j++;
				var k = j+1 == ratios.length ? j : j+1;
				var f = k == j ? 0. : Math.max(0.,(t-AS.toNumber(ratios[j]))/Math.max(1.,AS.toNumber(ratios[k])-AS.toNumber(ratios[j])));
				color = 0;
				for (shift in [0,8,16]) color |= Math.round(((AS.toInt32(colors[j])>>>shift)&255)*(1-f) + ((AS.toInt32(colors[k])>>>shift)&255)*f)<<shift;
				alpha = AS.toNumber(alphas[j])*(1-f)+AS.toNumber(alphas[k])*f;
			}
			p.pushGraphicsBatch({vertices:verts,color:color,alpha:alpha,tile:tile,repeat:AS.truthy(style.get("repeat")),smooth:AS.truthy(style.get("smooth"))},image);
		}
	}
}
