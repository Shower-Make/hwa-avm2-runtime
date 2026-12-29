package swf.avm2;

import format.pbj.Data;
import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;

private typedef Operand = { dst:Array<Int>, src:Array<Int>, op:PBJOpcode, texture:Int };
private typedef Texture = { pixels:Bytes, width:Int, height:Int };
private typedef Uniform = { name:String, slots:Array<Int> };

/** A small, bounded Pixel Bender CPU backend shared by graphics and ShaderJob. */
class SwfAvm2PixelBender extends SwfAvm2Record {
	final rt:SwfAvm2Runtime;
	final instructions:Array<Operand> = [];
	final uniforms:Array<Uniform> = [];
	final images:Map<Int,String> = [];
	var coords:Array<Int>;
	var output:Array<Int>;
	var registers = 0;
	public var channels(get,never):Int;
	inline function get_channels():Int return output == null ? 0 : output.length;

	public function new(runtime:SwfAvm2Runtime,code:SwfAvm2ByteArray) {
		super();
		rt = runtime;
		tagTypes(["ShaderData","flash.display.ShaderData"]);
		if (code == null) return;
		if (code.byteLength > 65536 || code.byteLength < 8) fail("Invalid PBJ length");
		var pbj:PBJ = null;
		try pbj = new format.pbj.Reader(new haxe.io.BytesInput(code.toExactBytes())).read()
		catch (_:Dynamic) fail("Invalid PBJ bytecode");
		if (pbj.version != 1 || pbj.name == null || pbj.code.length > 1024 || pbj.parameters.length > 128)
			fail("Unsupported PBJ header");
		values.set("name",pbj.name);
		for (meta in pbj.metadatas) if (meta.key != SwfAvm2Record.TYPES_TAG)
			values.set(meta.key,metadata(meta.value));
		for (p in pbj.parameters) {
			if (p.name == SwfAvm2Record.TYPES_TAG) fail("Invalid shader parameter");
			var obj:SwfAvm2Record;
			switch p.p {
				case Parameter(type,out,reg):
					var indices = slots(reg);
					var width = switch type {
						case TFloat,TInt: 1;
						case TFloat2,TInt2: 2;
						case TFloat3,TInt3: 3;
						case TFloat4,TInt4: 4;
						default: 0;
					};
					if (width == 0 || width != indices.length) fail("Unsupported PBJ parameter width");
					if (out) {
						if (output != null) fail("Multiple shader outputs");
						output = indices;
						continue;
					}
					if (p.name == "_OutCoord") {
						if (width != 2) fail("Expected float2 coordinates");
						coords = indices;
						continue;
					}
					obj = rt.constructNative("flash.display.ShaderParameter",[]);
					obj.values.set("type",Type.enumConstructor(type).substr(1).toLowerCase());
					obj.values.set("index",uniforms.length);
					obj.values.set("value",[for (_ in 0...width) 0.]);
					uniforms.push({name:p.name,slots:indices});
				case Texture(ch,index):
					if (ch < 1 || ch > 4 || images.exists(index)) fail("Invalid PBJ sampler");
					obj = rt.constructNative("flash.display.ShaderInput",[]);
					obj.values.set("index",index);
					obj.values.set("channels",ch);
					images.set(index,p.name);
			}
			for (meta in p.metas) if (meta.key != SwfAvm2Record.TYPES_TAG) {
				var v = metadata(meta.value);
				obj.values.set(meta.key,v);
				if (meta.key == "defaultValue") obj.values.set("value",Type.enumParameters(meta.value));
			}
			values.set(p.name,obj);
		}
		if (output == null || pbj.code.length == 0) fail("Missing shader output");
		for (op in pbj.code) {
			var args = Type.enumParameters(op);
			var tex = -1, src:Array<Int> = [];
			switch op {
				case OpNop: continue;
				case OpLoadFloat(_,_),OpLoadInt(_,_):
				case OpSampleNearest(_,reg,t),OpSampleLinear(_,reg,t):
					if (!images.exists(t)) fail("Undeclared shader input");
					tex = t;
					src = slots(reg);
					if (src.length < 2) fail("Invalid shader coordinates");
				case OpMov(_,_),OpAdd(_,_),OpSub(_,_),OpMul(_,_),OpDiv(_,_),OpMin(_,_),OpMax(_,_),OpPow(_,_),
					OpRcp(_,_),OpSin(_,_),OpCos(_,_),OpSqrt(_,_),OpAbs(_,_),OpFloor(_,_),OpCeil(_,_),OpFract(_,_),
					OpFloatToInt(_,_),OpIntToFloat(_,_),OpMod(_,_),OpStep(_,_),OpExp(_,_),OpLog(_,_),OpSign(_,_):
					src = slots(cast args[1]);
				default: fail("Unsupported PBJ operation "+Type.enumConstructor(op));
			}
			var dst = slots(cast args[0]);
			if (tex == -1 && src.length > 1 && src.length < dst.length) fail("Invalid PBJ swizzle");
			instructions.push({op:op,dst:dst,src:src,texture:tex});
		}
	}

	static function metadata(c:PBJConst):Dynamic {
		var args = Type.enumParameters(c);
		return args.length == 1 ? args[0] : args;
	}

	function fail(reason:String) rt.throwAvmError("ArgumentError",reason,2004);

	function slots(reg:PBJReg):Array<Int> {
		var base:Int, fields:Array<PBJChannel>;
		switch reg {
			case RFloat(n,sw): base = n*8; fields = sw;
			case RInt(n,sw): base = n*8+4; fields = sw;
		}
		if (base < 0 || base >= 1024 || (fields != null && fields.length == 0)) fail("Invalid shader register");
		if (base+4 > registers) registers = base+4;
		if (fields == null) return [base,base+1,base+2,base+3];
		var out = [];
		for (f in fields) {
			var i = Type.enumIndex(f);
			if (i >= 4) fail("Matrix registers are unsupported");
			out.push(base+i);
		}
		return out;
	}

	static inline function texel(t:Texture,x:Int,y:Int,k:Int):Float {
		return x < 0 || y < 0 || x >= t.width || y >= t.height ? 0. : t.pixels.get((y*t.width+x)*4+k)/255.;
	}

	static function sample(t:Texture,x:Float,y:Float,k:Int,smooth:Bool):Float {
		if (!Math.isFinite(x) || !Math.isFinite(y)) return 0.;
		if (!smooth) return texel(t,Math.floor(x),Math.floor(y),k);
		x -= 0.5;
		y -= 0.5;
		var i = Math.floor(x), j = Math.floor(y), u = x-i, v = y-j;
		return (texel(t,i,j,k)*(1-u)+texel(t,i+1,j,k)*u)*(1-v) + (texel(t,i,j+1,k)*(1-u)+texel(t,i+1,j+1,k)*u)*v;
	}

	/** Produce a private result before committing the target, even when input and output are the same bitmap. */
	public function render(w:Int,h:Int,bitmap:Bool,opaque:Bool = false,left:Int = 0,top:Int = 0,?matrix:SwfAvm2Record):Bytes {
		if (output == null || (bitmap && channels != 4)) fail("Expected RGBA shader output");
		if (w <= 0 || h <= 0 || w > 4096 || h > 4096 || w*h > 1048576 || w*h*(registers+instructions.length*4.) > 64000000.)
			rt.throwAvmError("RangeError","Shader work limit exceeded",2006);
		var initial = [for (_ in 0...registers) 0.];
		for (u in uniforms) {
			var param = Std.downcast(values.get(u.name),SwfAvm2Record);
			var parts = param == null ? null : Std.downcast(param.values.get("value"),Array);
			if (parts == null || parts.length != u.slots.length) fail("Invalid uniform "+u.name);
			for (i => slot in u.slots) initial[slot] = AS.toNumber(parts[i]);
		}
		var textures:Array<Texture> = [];
		for (index => name in images) {
			var param = Std.downcast(values.get(name),SwfAvm2Record);
			var image = param == null ? null : Std.downcast(param.values.get("input"),SwfAvm2Object);
			if (image == null || image.disposed || image.uiPeer == null || image.uiPeer.bmdRgba == null) fail("Expected bitmap input "+name);
			var b = image.uiPeer;
			textures[index] = {width:b.bmdWidth,height:b.bmdHeight,pixels:b.bmdRgba};
		}
		var result = Bytes.alloc(w*h*(bitmap ? 4 : channels*4)), pos = 0;
		var regs = initial.copy(), tmp = [0.,0.,0.,0.];
		var origin = SwfAvm2GraphicsData.map(matrix,left+0.5,top+0.5);
		var dx = SwfAvm2GraphicsData.map(matrix,left+1.5,top+0.5), dy = SwfAvm2GraphicsData.map(matrix,left+0.5,top+1.5);
		for (y in 0...h) for (x in 0...w) {
			for (i in 0...registers) regs[i] = initial[i];
			if (coords != null) {
				regs[coords[0]] = origin.x+(dx.x-origin.x)*x+(dy.x-origin.x)*y;
				regs[coords[1]] = origin.y+(dx.y-origin.y)*x+(dy.y-origin.y)*y;
			}
			for (step in instructions) {
				var src = step.src, dst = step.dst;
				for (k => slot in dst) {
					var v = src.length == 0 ? 0. : regs[src.length == 1 || step.texture >= 0 ? src[0] : src[k]], d = regs[slot];
					tmp[k] = switch step.op {
						case OpLoadFloat(_,n): n;
						case OpLoadInt(_,n): n;
						case OpMov(_,_),OpIntToFloat(_,_): v;
						case OpFloatToInt(_,_): Std.int(v);
						case OpAdd(_,_): d+v;
						case OpSub(_,_): d-v;
						case OpMul(_,_): d*v;
						case OpDiv(_,_): d/v;
						case OpPow(_,_): Math.pow(d,v);
						case OpMod(_,_): d%v;
						case OpStep(_,_): d < v ? 0. : 1.;
						case OpMin(_,_): Math.min(d,v);
						case OpMax(_,_): Math.max(d,v);
						case OpRcp(_,_): 1./v;
						case OpSin(_,_): Math.sin(v);
						case OpCos(_,_): Math.cos(v);
						case OpSqrt(_,_): Math.sqrt(v);
						case OpExp(_,_): Math.exp(v);
						case OpLog(_,_): Math.log(v);
						case OpSign(_,_): v < 0 ? -1. : v > 0 ? 1. : 0.;
						case OpAbs(_,_): Math.abs(v);
						case OpFloor(_,_): Math.ffloor(v);
						case OpCeil(_,_): Math.fceil(v);
						case OpFract(_,_): v-Math.ffloor(v);
						case OpSampleNearest(_,_,t): sample(textures[t],v,regs[src[1]],k,false);
						case OpSampleLinear(_,_,t): sample(textures[t],v,regs[src[1]],k,true);
						default: throw "Unexpected PBJ instruction";
					}
				}
				for (k => slot in dst) regs[slot] = tmp[k];
			}
			for (k => slot in output) {
				var f = regs[slot];
				if (bitmap) result.set(pos++,opaque && k == 3 ? 255 : !(f > 0) ? 0 : f >= 1 ? 255 : Math.round(255*f));
				else { result.setFloat(pos,f); pos += 4; }
			}
		}
		return result;
	}
}
