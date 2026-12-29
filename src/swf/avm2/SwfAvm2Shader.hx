package swf.avm2;

import display.IDisplayMeshBackend.MeshVertex;
import swf.avm2.SwfAvm2Builtins as AS;

@:access(swf.avm2.SwfAvm2UiPeer)
@:avm2Aliases("flash.display","ShaderPrecision","ShaderParameterType")
@:avm2String("flash.display.ShaderPrecision.FAST","fast")
@:avm2String("flash.display.ShaderPrecision.FULL","full")
@:avm2String("flash.events.ShaderEvent.COMPLETE","complete")
@:avm2String("flash.display.ShaderParameterType.FLOAT","float")
@:avm2String("flash.display.ShaderParameterType.FLOAT2","float2")
@:avm2String("flash.display.ShaderParameterType.FLOAT3","float3")
@:avm2String("flash.display.ShaderParameterType.FLOAT4","float4")
@:avm2String("flash.display.ShaderParameterType.INT","int")
@:avm2String("flash.display.ShaderParameterType.INT2","int2")
@:avm2String("flash.display.ShaderParameterType.INT3","int3")
@:avm2String("flash.display.ShaderParameterType.INT4","int4")
class SwfAvm2Shader {
	static function value(name:String):SwfAvm2Record return new SwfAvm2Record().tagTypes([name,"flash.display."+name]);

	@:avm2Factory("flash.display.Shader")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = value("Shader");
		r.values.set("precisionHint","full");
		r.values.set("data",a.length == 0 || a[0] == null ? null : data(rt,a));
		r.write = (name,v) -> {
			if (name == "byteCode") {
				r.values.set("data",data(rt,[v]));
				return true;
			}
			if (name == "data" && !Std.isOfType(v,SwfAvm2PixelBender)) rt.throwAvmError("TypeError","Expected ShaderData",1034);
			if (name == "precisionHint" && v != "fast" && v != "full") rt.throwAvmError("ArgumentError","Invalid precision",2008);
			return false;
		};
		return r;
	}

	@:avm2Factory("flash.display.ShaderData")
	public static function data(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var code = Std.downcast(a[0],SwfAvm2ByteArray);
		if (a.length > 0 && code == null) rt.throwAvmError("TypeError","Expected PBJ bytes",2007);
		return new SwfAvm2PixelBender(rt,code);
	}

	@:avm2Factory("flash.display.ShaderParameter")
	public static function parameter(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = value("ShaderParameter");
		r.values.set("index",0);
		r.values.set("value",null);
		r.values.set("type",null);
		return r;
	}

	@:avm2Factory("flash.display.ShaderInput")
	public static function input(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = value("ShaderInput");
		for (name in ["index","channels","width","height"]) r.values.set(name,0);
		r.values.set("input",null);
		r.write = (name,v) -> {
			if (name == "input") {
				var obj = Std.downcast(v,SwfAvm2Object);
				if (obj != null && obj.uiPeer != null && obj.uiPeer.bmdWidth > 0) {
					r.values.set("width",obj.uiPeer.bmdWidth);
					r.values.set("height",obj.uiPeer.bmdHeight);
				}
			}
			return false;
		};
		return r;
	}

	static function program(rt:SwfAvm2Runtime,v:Dynamic):SwfAvm2PixelBender {
		var shader = Std.downcast(v,SwfAvm2Record);
		var result = shader == null ? null : Std.downcast(shader.values.get("data"),SwfAvm2PixelBender);
		if (result == null || result.channels == 0) rt.throwAvmError("ArgumentError","Shader has no executable program",2004);
		return result;
	}

	@:avm2Factory("flash.display.GraphicsShaderFill")
	public static function fill(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["GraphicsShaderFill","flash.display.GraphicsShaderFill",
			"IGraphicsFill","flash.display.IGraphicsFill","IGraphicsData","flash.display.IGraphicsData"]);
		r.values.set("shader",a.length > 0 ? a[0] : null);
		r.values.set("matrix",a.length > 1 ? a[1] : null);
		return r;
	}

	public static function begin(p:SwfAvm2UiPeer,line:Bool,a:Array<Dynamic>) {
		var rt = p.owner.runtime;
		if (program(rt,a[0]).channels != 4) rt.throwAvmError("ArgumentError","Expected four shader channels",2004);
		var style = fill(rt,a);
		if (line) p.lineFill = style;
		else {
			p.gfxBeginFillFast(0xffffff,1.);
			p.shaderFill = style;
		}
	}

	public static function paint(p:SwfAvm2UiPeer,style:SwfAvm2Record,vertices:Array<MeshVertex>) {
		if (vertices.length == 0) return;
		var x0 = vertices[0].x, y0 = vertices[0].y, x1 = x0, y1 = y0;
		for (v in vertices) {
			x0 = Math.min(x0,v.x); y0 = Math.min(y0,v.y);
			x1 = Math.max(x1,v.x); y1 = Math.max(y1,v.y);
		}
		var rt = p.owner.runtime;
		if (!Math.isFinite(x0+y0+x1+y1) || x0 < -1e8 || y0 < -1e8 || x1 > 1e8 || y1 > 1e8)
			rt.throwAvmError("RangeError","Invalid shader bounds",2006);
		var left = Math.floor(x0), top = Math.floor(y0), w = Math.ceil(x1)-left, h = Math.ceil(y1)-top;
		if (w <= 0 || h <= 0) return;
		var pixels = program(rt,style.values.get("shader")).render(w,h,true,false,left,top,Std.downcast(style.values.get("matrix"),SwfAvm2Record));
		var bmd:SwfAvm2Object = rt.constructNative("flash.display.BitmapData",[1,1,true,0]);
		bmd.uiPeer.initBitmapDataRgba(w,h,pixels);
		for (v in vertices) {
			v.u = (v.x-left)/w;
			v.v = (v.y-top)/h;
		}
		p.pushGraphicsBatch({vertices:vertices,color:0xffffff,alpha:1.,tile:bmd.uiPeer.getBitmapDataTile(),repeat:false,smooth:true},bmd);
	}

	@:avm2Event("ShaderEvent")
	public static function event(m:Map<String,Dynamic>,a:Array<Dynamic>) {
		for (i => key in ["bitmapData","byteArray","vector"]) m.set(key,i+3 < a.length ? a[i+3] : null);
	}

	@:avm2Peer("flash.display.ShaderJob","PK_DISPATCHER")
	public static function job(p:SwfAvm2UiPeer,a:Array<Dynamic>) {
		var obj = p.owner, rt = obj.runtime, generation = 0;
		for (i => key in ["shader","target","width","height"]) obj.setDynPropBoxed(key,i < a.length ? a[i] : i >= 2 ? 0 : null);
		obj.setDynPropBoxed("progress",0.);
		obj.setDynPropBoxed("cancel",new SwfAvm2Function(rt,obj,null,_ -> {
			generation++;
			obj.setDynPropBoxed("progress",0.);
			return null;
		}));
		obj.setDynPropBoxed("start",new SwfAvm2Function(rt,obj,null,args -> {
			var id = ++generation;
			obj.setDynPropBoxed("progress",0.);
			if ((args.length > 0 && AS.truthy(args[0])) || p.ctx == null) execute(p,false);
			else p.ctx.enqueueAsync(() -> {
				if (!obj.disposed && id == generation) execute(p,true);
			},obj);
			return null;
		}));
	}

	static function execute(p:SwfAvm2UiPeer,async:Bool) {
		var obj = p.owner, rt = obj.runtime, target = obj.get("target"), shader = program(rt,obj.get("shader"));
		var bmd = Std.downcast(target,SwfAvm2Object), ba = Std.downcast(target,SwfAvm2ByteArray), vec = Std.downcast(target,SwfAvm2Vector);
		var w = AS.toInt32(obj.get("width")), h = AS.toInt32(obj.get("height"));
		if (bmd != null && bmd.uiPeer != null && bmd.uiPeer.bmdRgba != null) {
			var dst = bmd.uiPeer;
			w = dst.bmdWidth;
			h = dst.bmdHeight;
			dst.bmdRgba = shader.render(w,h,true,!dst.bmdTransparent);
			dst.notifyBitmapUsers();
		} else if (ba != null || (vec != null && vec.elementTypeName == "Number")) {
			var data = shader.render(w,h,false), count = data.length >> 2;
			if (ba != null) {
				ba.setLength(data.length);
				ba.data.blit(0,data,0,data.length);
				ba.position = 0;
			} else {
				if (vec.getLength() != count) vec.setLength(count);
				for (i in 0...count) vec.setAt(i,data.getFloat(i*4));
			}
		} else rt.throwAvmError("TypeError","Invalid shader target",1034);
		obj.setDynPropBoxed("progress",1.);
		if (async) p.dispatchEventObject(rt.constructNative("flash.events.ShaderEvent",["complete",false,false,bmd,ba,vec]));
	}
}
