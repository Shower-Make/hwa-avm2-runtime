package swf.avm2;

import haxe.ds.ObjectMap;
import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as B;

private typedef AmfTraits = {
	var name:String;
	var fields:Array<String>;
	var extensible:Bool;
}

/** One AMF3 context per readObject/writeObject. Reference tables never cross calls. */
@:allow(swf.avm2.SwfAvm2Amf0)
class SwfAvm2Amf {
	static inline var LIMIT = 1048576;
	final stream:SwfAvm2ByteArray;
	final vm:SwfAvm2Runtime;
	final strings:Array<String> = [];
	final objects:Array<Dynamic> = [];
	final traits:Array<AmfTraits> = [];
	final stringIds:Map<String, Int> = new Map();
	final objectIds:ObjectMap<Dynamic, Int> = new ObjectMap();
	var remaining:Int = LIMIT;

	function new(stream:SwfAvm2ByteArray) {
		this.stream = stream;
		this.vm = stream.runtime;
	}

	public static function writeObject(dest:SwfAvm2ByteArray, value:Dynamic):Void {
		var tmp = new SwfAvm2ByteArray(dest.runtime);
		if (dest.objectEncoding == 0) new SwfAvm2Amf0(tmp).write(value);
		else {
			var codec = new SwfAvm2Amf(tmp);
			if (dest.objectEncoding != 3) codec.fail("Expected AMF0 or AMF3");
			codec.write(value, 0);
		}
		dest.writeBytes(tmp);
	}

	public static function readObject(src:SwfAvm2ByteArray):Dynamic {
		var codec = new SwfAvm2Amf(src);
		if (src.objectEncoding != 0 && src.objectEncoding != 3) codec.fail("Expected AMF0 or AMF3");
		var little = src.littleEndian;
		var start = src.position;
		src.littleEndian = false;
		try {
			var result = src.objectEncoding == 0 ? new SwfAvm2Amf0(src).read() : codec.read(0);
			src.littleEndian = little;
			return result;
		} catch (e:Dynamic) {
			src.position = start;
			src.littleEndian = little;
			throw e;
		}
	}

	function fail(msg:String):Void {
		if (vm != null) vm.throwAvmError("IOError", msg, 2030);
		throw msg;
	}

	function enter(depth:Int):Void {
		if (depth > 128 || --remaining < 0) fail("AMF3 value limit exceeded");
	}

	function writeU29(n:Int):Void {
		n &= 0x1fffffff;
		if (n >= 0x200000) {
			stream.writeByte((n >>> 22) | 128);
			stream.writeByte((n >>> 15) | 128);
			stream.writeByte((n >>> 8) | 128);
			stream.writeByte(n);
		} else {
			if (n >= 0x4000) stream.writeByte((n >>> 14) | 128);
			if (n >= 128) stream.writeByte((n >>> 7) | 128);
			stream.writeByte(n & 127);
		}
	}

	function u29():Int {
		var n = 0;
		for (_ in 0...3) {
			var b = stream.readUnsignedByte();
			n = (n << 7) | (b & 127);
			if (b < 128) return n;
		}
		return (n << 8) | stream.readUnsignedByte();
	}

	function writeString(s:String):Void {
		if (s == "") { stream.writeByte(1); return; }
		var idx = stringIds.get(s);
		if (idx != null) { writeU29(idx << 1); return; }
		stringIds.set(s, strings.length);
		strings.push(s);
		var bytes = Bytes.ofString(s);
		writeU29((bytes.length << 1) | 1);
		stream.writeUTFBytes(s);
	}

	function string():String {
		var h = u29(), index = h >>> 1;
		if ((h & 1) == 0) {
			if (index >= strings.length) fail("Bad AMF3 string reference");
			return strings[index];
		}
		if (index == 0) return "";
		if (strings.length >= LIMIT) fail("AMF3 string limit exceeded");
		var s = stream.readUTFBytes(index);
		strings.push(s);
		return s;
	}

	function write(v:Dynamic, depth:Int):Void {
		enter(depth);
		if (SwfAvm2Undefined.is(v)) return stream.writeByte(0);
		if (v == null) return stream.writeByte(1);
		if (Std.isOfType(v, Bool)) return stream.writeByte(v == true ? 3 : 2);
		if (Std.isOfType(v, Int) && v >= -268435456 && v < 268435456) {
			stream.writeByte(4);
			return writeU29(v);
		}
		if (Std.isOfType(v, Float) || Std.isOfType(v, Int)) {
			stream.writeByte(5);
			return stream.writeDouble(v);
		}
		if (Std.isOfType(v, String)) {
			stream.writeByte(6);
			return writeString(v);
		}
		var vector = Std.downcast(v, SwfAvm2Vector);
		var marker = if (Std.isOfType(v, SwfAvm2Date)) 8;
			else if (Std.isOfType(v, Array)) 9;
			else if (Std.isOfType(v, SwfAvm2Xml)) 11;
			else if (Std.isOfType(v, SwfAvm2ByteArray)) 12;
			else if (vector != null) vector.isIntVec ? 13 : vector.isUintVec ? 14 : vector.isFloatVec ? 15 : 16;
			else if (Std.isOfType(v, SwfAvm2Dictionary)) 17;
			else if (Std.isOfType(v, SwfAvm2Object) || Std.isOfType(v, SwfAvm2Record)) 10;
			else { fail("Unsupported AMF3 value"); 0; }
		stream.writeByte(marker);
		var id = objectIds.get(v);
		if (id != null) return writeU29(id << 1);
		objectIds.set(v, objects.length);
		objects.push(v);
		switch (marker) {
			case 8:
				stream.writeByte(1);
				stream.writeDouble((cast v:SwfAvm2Date).timeMs);
			case 9:
				var items:Array<Dynamic> = cast v;
				writeU29((items.length << 1) | 1);
				stream.writeByte(1);
				for (item in items) write(item, depth + 1);
			case 10:
				var obj = Std.downcast(v, SwfAvm2Object);
				var record = Std.downcast(v, SwfAvm2Record);
				var alias = obj != null && vm != null ? vm.aliasForClass(obj.className) : "";
				var keys = obj != null ? obj.dynPropKeys() : [for (k in record.values.keys()) k];
				var sealed:Array<String> = [];
				if (obj != null && obj.classInfo != null) {
					for (k => st in obj.classInfo.slotsByName)
						if (st.isPublic == true && !st.isConst && k == st.name && !sealed.contains(k)) sealed.push(k);
				}
				sealed.sort(Reflect.compare);
				keys.sort(Reflect.compare);
				var extensible = obj == null || obj.isDynamicObject() || keys.length > 0;
				writeU29((sealed.length << 4) | (extensible ? 11 : 3));
				writeString(alias);
				for (k in sealed) writeString(k);
				for (k in sealed) write(obj.get(k), depth + 1);
				if (extensible) {
					for (k in keys) {
						if (k == "" || k == SwfAvm2Record.TYPES_TAG || sealed.contains(k)) continue;
						var val:Dynamic = obj == null ? record.values.get(k) : obj.get(k);
						if (Std.isOfType(val, SwfAvm2Function)) continue;
						writeString(k);
						write(val, depth + 1);
					}
					stream.writeByte(1);
				}
			case 11:
				var xml:SwfAvm2Xml = cast v;
				var text = xml.node == null ? xml.toValueString() : xml.node.toString();
				writeU29((Bytes.ofString(text).length << 1) | 1);
				stream.writeUTFBytes(text);
			case 12:
				var bytes:SwfAvm2ByteArray = cast v;
				writeU29((bytes.byteLength << 1) | 1);
				stream.writeBytes(bytes);
			case 13,14,15,16:
				writeU29((vector.getLength() << 1) | 1);
				stream.writeBoolean(vector.fixed);
				if (marker == 16) writeString(vector.elementTypeName);
				for (i in 0...vector.getLength()) {
					switch (marker) {
						case 13,14: stream.writeInt(B.toInt32(vector.getAt(i)));
						case 15: stream.writeDouble(vector.getFloatAt(i));
						default: write(vector.getAt(i), depth + 1);
					}
				}
			case 17:
				var dict:SwfAvm2Dictionary = cast v;
				writeU29((dict.size() << 1) | 1);
				stream.writeBoolean(dict.weakKeys);
				for (i in 0...dict.size()) {
					write(dict.keyAt(i), depth + 1);
					write(dict.valueAt(i), depth + 1);
				}
		}
	}

	function read(depth:Int):Dynamic {
		enter(depth);
		var tag = stream.readUnsignedByte();
		switch (tag) {
			case 0: return SwfAvm2Undefined.VALUE;
			case 1: return null;
			case 2,3: return tag == 3;
			case 4: return (u29() << 3) >> 3;
			case 5: return stream.readDouble();
			case 6: return string();
			default: if (tag > 17) fail("Bad AMF3 marker");
		}
		var h = u29(), n = h >>> 1;
		if ((h & 1) == 0) {
			if (n >= objects.length) fail("Bad AMF3 object reference");
			return objects[n];
		}
		if (tag == 9 || tag >= 13) {
			var stride = switch (tag) { case 13,14: 4; case 15: 8; case 17: 2; default: 1; };
			if (n > remaining || n * stride > stream.byteLength - stream.position)
				fail("Bad AMF3 collection size");
		}
		switch (tag) {
			case 7,11:
				var xml = SwfAvm2Xml.parse(stream.readUTFBytes(n));
				objects.push(xml);
				return xml;
			case 8:
				var date = new SwfAvm2Date(vm, [stream.readDouble()]);
				objects.push(date);
				return date;
			case 9:
				var result:Array<Dynamic> = [];
				objects.push(result);
				if (string() != "") fail("Associative AMF3 arrays are not supported");
				for (_ in 0...n) result.push(read(depth + 1));
				return result;
			case 10:
				var t:AmfTraits;
				if ((h & 2) == 0) {
					if (h >>> 2 >= traits.length) fail("Bad AMF3 traits reference");
					t = traits[h >>> 2];
				} else {
					if ((h & 4) != 0) fail("Externalizable AMF3 objects are not supported");
					var count = h >>> 4;
					if (count > remaining || count > stream.byteLength - stream.position) fail("Bad AMF3 trait count");
					t = {name:string(), fields:[for (_ in 0...count) string()], extensible:(h & 8) != 0};
					traits.push(t);
				}
				var typed:SwfAvm2Object = null;
				if (vm != null && t.name != "" && vm.amfAliases.exists(t.name))
					typed = vm.instantiateByName(vm.amfAliases.get(t.name));
				var plain = typed == null ? new SwfAvm2Record() : null;
				var value:Dynamic = typed != null ? (typed:Dynamic) : plain;
				objects.push(value);
				function field(k:String) {
					var child = read(depth + 1);
					if (typed != null) {
						var slot = typed.classInfo.slotsByName.get(k);
						if (slot != null && slot.isPublic == true && !slot.isConst) typed.setSlot(slot.slotId, child);
						else if (slot == null && typed.isDynamicObject()) typed.setDynPropBoxed(k, child);
					} else if (k != SwfAvm2Record.TYPES_TAG) plain.values.set(k, child);
				}
				for (k in t.fields) field(k);
				if (t.extensible) while (true) {
					var k = string();
					if (k == "") break;
					field(k);
				}
				return value;
			case 12:
				if (n > stream.byteLength - stream.position) fail("Truncated AMF3 bytes");
				var bytes = new SwfAvm2ByteArray(vm, n);
				if (n > 0) stream.readBytes(bytes, 0, n);
				objects.push(bytes);
				return bytes;
			case 13,14,15,16:
				var fixed = stream.readBoolean();
				var type = switch (tag) { case 13: "int"; case 14: "uint"; case 15: "Number"; default: string(); };
				var vector = new SwfAvm2Vector(vm, type == "" ? "*" : type, n, fixed);
				objects.push(vector);
				for (i in 0...n) {
					switch (tag) {
						case 13: vector.setIntAt(i, stream.readInt());
						case 14: vector.setAt(i, stream.readUnsignedInt());
						case 15: vector.setFloatAt(i, stream.readDouble());
						default: vector.setAt(i, read(depth + 1));
					}
				}
				return vector;
			case 17:
				var dict = new SwfAvm2Dictionary(stream.readBoolean());
				objects.push(dict);
				for (_ in 0...n) {
					var key = read(depth + 1);
					dict.set(key, read(depth + 1));
				}
				return dict;
			default: fail("Unknown AMF3 tag"); return null;
		}
	}
}
