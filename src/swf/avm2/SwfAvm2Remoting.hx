package swf.avm2;

import swf.avm2.SwfAvm2ByteArray as Buffer;
import haxe.io.Bytes;

/** Single-call HTTP Flash Remoting packets. Headers and arguments are serialized at call time. */
class SwfAvm2Remoting {
	final headers:Map<String,{required:Bool,body:Buffer}> = [];

	public function new() {}

	public function header(rt:SwfAvm2Runtime,name:String,required:Bool,value:Dynamic) {
		if (value == null) {
			headers.remove(name);
			return;
		}
		var body = new Buffer(rt);
		new SwfAvm2Amf0(body).write(value);
		headers.set(name,{required:required,body:body});
	}

	public function encode(rt:SwfAvm2Runtime,method:String,id:Int,args:Array<Dynamic>,version:Int):Buffer {
		var out = new Buffer(rt), data = new Buffer(rt);
		out.writeShort(version);
		var keys = [for (k in headers.keys()) k];
		if (keys.length > 256) rt.throwAvmError("RangeError","Too many AMF headers",2006);
		out.writeShort(keys.length);
		for (name in keys) {
			var item = headers.get(name);
			out.writeUTF(name);
			out.writeBoolean(item.required);
			out.writeInt(item.body.byteLength);
			out.writeBytes(item.body);
		}
		out.writeShort(1);
		out.writeUTF(method);
		out.writeUTF("/"+id);
		if (version == 0) new SwfAvm2Amf0(data).write(args);
		else {
			data.writeByte(10);
			data.writeInt(args.length);
			for (value in args) {
				data.writeByte(17);
				SwfAvm2Amf.writeObject(data,value);
			}
		}
		out.writeInt(data.byteLength);
		out.writeBytes(data);
		out.position = 0;
		return out;
	}

	static function field(b:Buffer):Dynamic {
		var size = b.readInt(), start = b.position;
		var result = new SwfAvm2Amf0(b).read();
		if (size != -1 && size != b.position-start) throw "Invalid AMF field length";
		return result;
	}

	public static function decode(bytes:Bytes,id:Int):{ok:Bool,value:Dynamic} {
		if (bytes == null || bytes.length > Buffer.MAX_BYTEARRAY_LEN) throw "Invalid AMF response";
		var b = Buffer.fromBytes(null,bytes);
		var version = b.readUnsignedShort(), count = b.readUnsignedShort();
		if (version != 0 && version != 3 || count > 256) throw "Invalid AMF envelope";
		for (_ in 0...count) {
			b.readUTF();
			if (b.readBoolean()) throw "Unknown required AMF header";
			field(b);
		}
		if (b.readUnsignedShort() != 1) throw "Expected one AMF response";
		var key = b.readUTF(), ok = key == "/"+id+"/onResult";
		if (!ok && key != "/"+id+"/onStatus") throw "Mismatched AMF response";
		b.readUTF();
		var value = field(b);
		if (b.position != b.byteLength) throw "Trailing AMF data";
		return {ok:ok,value:value};
	}
}
