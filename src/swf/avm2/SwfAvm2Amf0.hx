package swf.avm2;

import swf.avm2.SwfAvm2ByteArray as Buffer;
import haxe.io.Bytes;

/** AMF0 values used by Flash Remoting envelopes and RTMP commands. */
class SwfAvm2Amf0 {
	final stream:Buffer;
	final objects:Array<Dynamic> = [];
	final written:haxe.ds.ObjectMap<Dynamic,Int> = new haxe.ds.ObjectMap();
	var remaining = 65536;
	var embedded:SwfAvm2Amf;

	public function new(b:Buffer) this.stream = b;

	function check(depth:Int) {
		if (depth > 48 || --remaining < 0) fail("AMF0 value limit");
	}

	function fail(reason:String) {
		if (stream.runtime != null) stream.runtime.throwAvmError("IOError",reason,2032);
		throw reason;
	}

	public function write(v:Dynamic,depth:Int = 0):Void {
		check(depth);
		if (v == null) return stream.writeByte(5);
		if (SwfAvm2Undefined.is(v)) return stream.writeByte(6);
		if (Std.isOfType(v,Bool)) {
			stream.writeByte(1);
			return stream.writeBoolean(v);
		}
		if (Std.isOfType(v,Float) || Std.isOfType(v,Int)) {
			stream.writeByte(0);
			return stream.writeDouble(v);
		}
		if (Std.isOfType(v,String)) {
			var length = Bytes.ofString(v).length;
			if (length <= 65535) {
				stream.writeByte(2);
				return stream.writeUTF(v);
			}
			stream.writeByte(12);
			stream.writeInt(length);
			return stream.writeUTFBytes(v);
		}
		var id = written.get(v);
		if (id != null) {
			stream.writeByte(7);
			return stream.writeShort(id);
		}
		written.set(v,objects.length);
		objects.push(v);
		var date = Std.downcast(v,SwfAvm2Date);
		if (date != null) {
			stream.writeByte(11);
			stream.writeDouble(date.timeMs);
			return stream.writeShort(0);
		}
		var items = Std.downcast(v,Array);
		if (items != null) {
			stream.writeByte(10);
			stream.writeInt(items.length);
			for (child in items) write(child,depth+1);
			return;
		}
		var r = Std.downcast(v,SwfAvm2Record), obj = Std.downcast(v,SwfAvm2Object);
		if (r == null && obj == null) fail("Unsupported AMF0 value");
		var keys = r == null ? obj.dynPropKeys() : [for (k in r.values.keys()) k];
		if (obj != null && obj.classInfo != null) for (k => st in obj.classInfo.slotsByName)
			if (st.isPublic == true && k == st.name && !keys.contains(k)) keys.push(k);
		keys.sort(Reflect.compare);
		stream.writeByte(3);
		for (k in keys) {
			if (k == SwfAvm2Record.TYPES_TAG || k == "") continue;
			var val = r == null ? obj.get(k) : r.values.get(k);
			if (Std.isOfType(val,SwfAvm2Function)) continue;
			stream.writeUTF(k);
			write(val,depth+1);
		}
		stream.writeShort(0);
		stream.writeByte(9);
	}

	public function read(depth:Int = 0):Dynamic {
		check(depth);
		var tag = stream.readUnsignedByte();
		switch tag {
			case 0: return stream.readDouble();
			case 1: return stream.readBoolean();
			case 2: return stream.readUTF();
			case 5: return null;
			case 6: return SwfAvm2Undefined.VALUE;
			case 7:
				var index = stream.readUnsignedShort();
				if (index >= objects.length) fail("Invalid AMF0 reference");
				return objects[index];
			case 3,8:
				if (tag == 8) stream.readInt();
				var rec = new SwfAvm2Record();
				objects.push(rec);
				while (true) {
					var key = stream.readUTF();
					if (key == "" && stream.position < stream.byteLength && stream.data.get(stream.position) == 9) {
						stream.position++;
						break;
					}
					var child = read(depth+1);
					if (key != SwfAvm2Record.TYPES_TAG) rec.values.set(key,child);
				}
				return rec;
			case 10:
				var n = stream.readInt();
				if (n < 0 || n > remaining || n > stream.byteLength-stream.position) fail("Invalid AMF0 array");
				var a:Array<Dynamic> = [];
				objects.push(a);
				for (i in 0...n) a.push(read(depth+1));
				return a;
			case 11:
				var date = new SwfAvm2Date(stream.runtime,[stream.readDouble()]);
				stream.readShort();
				objects.push(date);
				return date;
			case 12:
				var n = stream.readInt();
				if (n < 0) fail("Invalid AMF0 string");
				return stream.readUTFBytes(n);
			case 17:
				if (embedded == null) embedded = new SwfAvm2Amf(stream);
				return embedded.read(0);
			default: fail("Unsupported AMF0 marker");
		}
		return null;
	}
}
