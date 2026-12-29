package swf.avm2;

import haxe.io.Bytes;
import haxe.io.FPHelper;

/**
 * Sandboxed, rollback-safe ActionScript 3 `flash.utils.ByteArray`.
 * Supports Big/Little Endian IDataInput/IDataOutput operations, bracket byte indexing,
 * zlib/deflate compression, 16 MB per-buffer memory quota, and Domain Memory (Alchemy MOPS).
 */
class SwfAvm2ByteArray {
	public static inline var MAX_BYTEARRAY_LEN:Int = 16 * 1024 * 1024; // 16 MB sandbox cap

	public final runtime:Null<SwfAvm2Runtime>;
	public var data:Bytes;
	public var byteLength:Int = 0;
	public var position:Int = 0;
	public var littleEndian:Bool = false; // AS3 ByteArray defaults to Endian.BIG_ENDIAN
	public var objectEncoding:Int = 3; // AMF3
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(?runtime:SwfAvm2Runtime, initialCapacity:Int = 64) {
		this.runtime = runtime;
		var cap = initialCapacity < 16 ? 16 : initialCapacity;
		this.data = Bytes.alloc(cap);
	}

	public static function fromBytes(runtime:Null<SwfAvm2Runtime>, src:Bytes):SwfAvm2ByteArray {
		var ba = new SwfAvm2ByteArray(runtime, src.length > 16 ? src.length : 16);
		ba.data.blit(0, src, 0, src.length);
		ba.byteLength = src.length;
		return ba;
	}

	public function toExactBytes():Bytes {
		return data.sub(0, byteLength);
	}

	public function ensureCapacity(needed:Int):Void {
		if (needed < 0 || needed > MAX_BYTEARRAY_LEN) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'ByteArray size $needed exceeds sandbox limit', 1000);
			throw "ByteArray quota exceeded";
		}
		if (needed <= data.length)
			return;
		var nextCap = data.length < 16 ? 16 : data.length;
		while (nextCap < needed)
			nextCap = nextCap << 1;
		if (nextCap > MAX_BYTEARRAY_LEN)
			nextCap = MAX_BYTEARRAY_LEN;
		var grown = Bytes.alloc(nextCap);
		grown.blit(0, data, 0, byteLength);
		data = grown;
	}

	public function setLength(newLen:Int):Void {
		if (newLen < 0)
			newLen = 0;
		ensureCapacity(newLen);
		if (newLen > byteLength)
			data.fill(byteLength, newLen - byteLength, 0);
		byteLength = newLen;
		if (position > byteLength)
			position = byteLength;
	}

	inline function checkAvailable(count:Int):Void {
		if (count < 0 || position < 0 || count > byteLength || position > byteLength - count) {
			if (runtime != null)
				runtime.throwAvmError("EOFError", "End of file was encountered.", 2030);
			throw "EOFError";
		}
	}

	inline function prepareWrite(count:Int):Int {
		if (count < 0 || position < 0 || count > MAX_BYTEARRAY_LEN || position > MAX_BYTEARRAY_LEN - count) {
			if (runtime != null)
				runtime.throwAvmError("MemoryError", "ByteArray capacity limit exceeded", 1000);
			throw "MemoryError";
		}
		var endPos = position + count;
		ensureCapacity(endPos);
		if (position > byteLength)
			data.fill(byteLength, position - byteLength, 0);
		if (endPos > byteLength)
			byteLength = endPos;
		var p = position;
		position = endPos;
		return p;
	}

	public function clear():Void {
		byteLength = 0;
		position = 0;
	}

	public function readUnsignedByte():Int {
		checkAvailable(1);
		return data.get(position++);
	}

	public function readByte():Int {
		var v = readUnsignedByte();
		return v >= 128 ? v - 256 : v;
	}

	public function writeByte(v:Int):Void {
		var p = prepareWrite(1);
		data.set(p, v & 0xFF);
	}

	public function readBoolean():Bool
		return readUnsignedByte() != 0;

	public function writeBoolean(v:Bool):Void
		writeByte(v ? 1 : 0);

	public function readUnsignedShort():Int {
		checkAvailable(2);
		var b0 = data.get(position++);
		var b1 = data.get(position++);
		return littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1);
	}

	public function readShort():Int {
		var v = readUnsignedShort();
		return v >= 32768 ? v - 65536 : v;
	}

	public function writeShort(v:Int):Void {
		var p = prepareWrite(2);
		if (littleEndian) {
			data.set(p, v & 0xFF);
			data.set(p + 1, (v >>> 8) & 0xFF);
		} else {
			data.set(p, (v >>> 8) & 0xFF);
			data.set(p + 1, v & 0xFF);
		}
	}

	public function readInt():Int {
		checkAvailable(4);
		var b0 = data.get(position++);
		var b1 = data.get(position++);
		var b2 = data.get(position++);
		var b3 = data.get(position++);
		return littleEndian ? (b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)) : ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3);
	}

	public function readUnsignedInt():Float {
		var raw = readInt();
		return raw < 0 ? (raw : Float) + 4294967296.0 : (raw : Float);
	}

	public function writeInt(v:Int):Void {
		var p = prepareWrite(4);
		if (littleEndian) {
			data.set(p, v & 0xFF);
			data.set(p + 1, (v >>> 8) & 0xFF);
			data.set(p + 2, (v >>> 16) & 0xFF);
			data.set(p + 3, (v >>> 24) & 0xFF);
		} else {
			data.set(p, (v >>> 24) & 0xFF);
			data.set(p + 1, (v >>> 16) & 0xFF);
			data.set(p + 2, (v >>> 8) & 0xFF);
			data.set(p + 3, v & 0xFF);
		}
	}

	public function readFloat():Float {
		var bits = readInt();
		return FPHelper.i32ToFloat(bits);
	}

	public function writeFloat(v:Float):Void {
		writeInt(FPHelper.floatToI32(v));
	}

	public function readDouble():Float {
		checkAvailable(8);
		var first = readInt();
		var second = readInt();
		return littleEndian ? FPHelper.i64ToDouble(first, second) : FPHelper.i64ToDouble(second, first);
	}

	public function writeDouble(v:Float):Void {
		var i64 = FPHelper.doubleToI64(v);
		if (littleEndian) {
			writeInt(i64.low);
			writeInt(i64.high);
		} else {
			writeInt(i64.high);
			writeInt(i64.low);
		}
	}

	public function readUTFBytes(len:Int):String {
		if (len < 0)
			len = 0;
		checkAvailable(len);
		var s = data.getString(position, len);
		position += len;
		return s;
	}

	public function writeUTFBytes(s:String):Void {
		if (s == null || s.length == 0)
			return;
		var b = Bytes.ofString(s);
		var p = prepareWrite(b.length);
		data.blit(p, b, 0, b.length);
	}

	// Charset is independent of the endian used for binary numbers.
	static function charset(raw:String):String {
		var cs = raw == null ? "" : raw.toLowerCase().split("-").join("").split("_").join("");
		return switch (cs) {
			case "utf16", "utf16le", "unicode", "ucs2": "le";
			case "utf16be", "unicodefffe": "be";
			case "iso88591", "latin1": "latin";
			case "ascii", "usascii": "ascii";
			default: "utf8";
		};
	}

	public function writeMultiByte(text:String, encoding:String):Void {
		var cs = charset(encoding);
		if (cs == "utf8") return writeUTFBytes(text);
		if (cs == "latin" || cs == "ascii") {
			var p = prepareWrite(text.length);
			var max = cs == "latin" ? 255 : 127;
			for (i in 0...text.length) {
				var ch = StringTools.fastCodeAt(text, i);
				data.set(p++, ch <= max ? ch : 63);
			}
			return;
		}
		// RawNative is UTF-16LE on the HashLink targets.
		var raw = Bytes.ofString(text, haxe.io.Encoding.RawNative);
		var p = prepareWrite(raw.length);
		if (cs == "le") data.blit(p, raw, 0, raw.length);
		else for (i in 0...raw.length) data.set(p + i, raw.get(i ^ 1));
	}

	public function readMultiByte(length:Int, encoding:String):String {
		var cs = charset(encoding);
		if (cs == "utf8") return readUTFBytes(length);
		checkAvailable(length);
		var p = position;
		position += length;
		if (cs == "latin" || cs == "ascii") {
			var out = new StringBuf();
			for (i in 0...length) {
				var ch = data.get(p+i);
				out.addChar(cs == "ascii" && ch > 127 ? 0xfffd : ch);
			}
			return out.toString();
		}
		var size = length & ~1;
		var raw = data.sub(p, size);
		if (cs == "be") for (i in 0...size) raw.set(i, data.get(p + (i ^ 1)));
		return raw.getString(0, size, haxe.io.Encoding.RawNative) + (size == length ? "" : "\uFFFD");
	}

	public function readUTF():String {
		var len = readUnsignedShort();
		return readUTFBytes(len);
	}

	public function writeUTF(s:String):Void {
		var b = Bytes.ofString(s == null ? "" : s);
		if (b.length > 65535 && runtime != null)
			runtime.throwAvmError("RangeError", "UTF string exceeds 65535 bytes", 2006);
		writeShort(b.length);
		var p = prepareWrite(b.length);
		data.blit(p, b, 0, b.length);
	}

	public function readBytes(dest:SwfAvm2ByteArray, offset:Int = 0, length:Int = 0):Void {
		if (dest == null)
			return;
		var avail = byteLength - position;
		var count = length == 0 ? avail : length;
		if (count < 0 || offset < 0) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", "Invalid offset or length in readBytes", 2006);
			return;
		}
		checkAvailable(count);
		if (count == 0)
			return;
		if (offset > MAX_BYTEARRAY_LEN - count) {
			if (runtime != null)
				runtime.throwAvmError("MemoryError", "ByteArray readBytes destination overflow", 1000);
			throw "MemoryError";
		}
		dest.ensureCapacity(offset + count);
		if (offset > dest.byteLength)
			dest.data.fill(dest.byteLength, offset - dest.byteLength, 0);
		dest.data.blit(offset, data, position, count);
		if (offset + count > dest.byteLength)
			dest.byteLength = offset + count;
		position += count;
	}

	public function writeBytes(src:SwfAvm2ByteArray, offset:Int = 0, length:Int = 0):Void {
		if (src == null || src.byteLength == 0)
			return;
		if (offset < 0)
			offset = 0;
		if (offset >= src.byteLength)
			return;
		var count = length <= 0 ? (src.byteLength - offset) : Std.int(Math.min(length, src.byteLength - offset));
		if (count <= 0)
			return;
		var srcSlice = src == this ? src.data.sub(offset, count) : null;
		var p = prepareWrite(count);
		if (srcSlice != null)
			data.blit(p, srcSlice, 0, count);
		else
			data.blit(p, src.data, offset, count);
	}

	public function compress(algorithm:String = "zlib"):Void {
		var raw = toExactBytes();
		var compressed = haxe.zip.Compress.run(raw, 6);
		if (algorithm == "deflate" && compressed.length >= 6)
			compressed = compressed.sub(2, compressed.length - 6);
		ensureCapacity(compressed.length);
		data.blit(0, compressed, 0, compressed.length);
		byteLength = compressed.length;
		position = byteLength;
	}

	public function uncompress(algorithm:String = "zlib"):Void {
		if (byteLength == 0) {
			position = 0;
			return;
		}
		var raw = toExactBytes();
		var out = algorithm == "deflate" ? haxe.zip.InflateImpl.run(new haxe.io.BytesInput(raw)) : haxe.zip.Uncompress.run(raw);
		ensureCapacity(out.length);
		data.blit(0, out, 0, out.length);
		byteLength = out.length;
		position = 0;
	}

	// ---- Direct Little-Endian Domain Memory (Alchemy MOPS 0x35..0x3E) ----
	inline function checkMopsBounds(addr:Int, width:Int):Void {
		if (addr < 0 || width < 0 || byteLength < width || addr > byteLength - width) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'Domain memory access [$addr..${addr + width}) out of bounds $byteLength', 1506);
			throw "RangeError #1506";
		}
	}

	public inline function mopsLi8(addr:Int):Int {
		checkMopsBounds(addr, 1);
		return data.get(addr);
	}

	public inline function mopsLi16(addr:Int):Int {
		checkMopsBounds(addr, 2);
		return data.get(addr) | (data.get(addr + 1) << 8);
	}

	public inline function mopsLi32(addr:Int):Int {
		checkMopsBounds(addr, 4);
		return data.getInt32(addr);
	}

	public inline function mopsLf32(addr:Int):Float {
		checkMopsBounds(addr, 4);
		return data.getFloat(addr);
	}

	public inline function mopsLf64(addr:Int):Float {
		checkMopsBounds(addr, 8);
		return data.getDouble(addr);
	}

	public inline function mopsSi8(addr:Int, val:Int):Void {
		checkMopsBounds(addr, 1);
		data.set(addr, val & 0xFF);
	}

	public inline function mopsSi16(addr:Int, val:Int):Void {
		checkMopsBounds(addr, 2);
		data.set(addr, val & 0xFF);
		data.set(addr + 1, (val >>> 8) & 0xFF);
	}

	public inline function mopsSi32(addr:Int, val:Int):Void {
		checkMopsBounds(addr, 4);
		data.setInt32(addr, val);
	}

	public inline function mopsSf32(addr:Int, val:Float):Void {
		checkMopsBounds(addr, 4);
		data.setFloat(addr, val);
	}

	public inline function mopsSf64(addr:Int, val:Float):Void {
		checkMopsBounds(addr, 8);
		data.setDouble(addr, val);
	}

	public function getAt(index:Int):Dynamic {
		if (index < 0 || index >= byteLength)
			return SwfAvm2Undefined.VALUE;
		return data.get(index);
	}

	public function setAt(index:Int, value:Int):Void {
		if (index < 0)
			return;
		if (index >= byteLength)
			setLength(index + 1);
		data.set(index, value & 0xFF);
	}

	/** A single AVM thread owns this buffer. Compare and update without running user code in between. */
	public function compareInt(offset:Int, expected:Int, replacement:Int):Int {
		if (offset < 0 || (offset & 3) != 0 || offset > byteLength - 4) {
			if (runtime != null) runtime.throwAvmError("RangeError", "Expected an aligned 32-bit word within the buffer", 2006);
			throw "RangeError";
		}
		var old = data.getInt32(offset);
		if (old == expected) data.setInt32(offset, replacement);
		return old;
	}

	public function compareLength(expected:Int, replacement:Int):Int {
		var old = byteLength;
		if (old == expected) {
			ensureCapacity(replacement);
			setLength(replacement);
		}
		return old;
	}

	public function getProperty(rt:SwfAvm2Runtime, prop:String):Dynamic {
		return switch (prop) {
			case "length": byteLength;
			case "position": position;
			case "bytesAvailable": byteLength > position ? (byteLength - position) : 0;
			case "endian": littleEndian ? "littleEndian" : "bigEndian";
			case "objectEncoding": objectEncoding;
			case "atomicCompareAndSwapIntAt":
				new SwfAvm2Function(rt, null, null, a -> compareInt(SwfAvm2Builtins.toInt32(a[0]),
					SwfAvm2Builtins.toInt32(a[1]), SwfAvm2Builtins.toInt32(a[2])));
			case "atomicCompareAndSwapLength":
				new SwfAvm2Function(rt, null, null, a -> compareLength(SwfAvm2Builtins.toInt32(a[0]), SwfAvm2Builtins.toInt32(a[1])));
			case "clear": new SwfAvm2Function(rt, null, null, _ -> { clear(); null; });
			case "readBoolean": new SwfAvm2Function(rt, null, null, _ -> readBoolean());
			case "writeBoolean": new SwfAvm2Function(rt, null, null, a -> { writeBoolean(a != null && a.length > 0 && SwfAvm2Builtins.truthy(a[0])); null; });
			case "readByte": new SwfAvm2Function(rt, null, null, _ -> readByte());
			case "readUnsignedByte": new SwfAvm2Function(rt, null, null, _ -> readUnsignedByte());
			case "writeByte": new SwfAvm2Function(rt, null, null, a -> { writeByte(a != null && a.length > 0 ? SwfAvm2Builtins.toInt32(a[0]) : 0); null; });
			case "readShort": new SwfAvm2Function(rt, null, null, _ -> readShort());
			case "readUnsignedShort": new SwfAvm2Function(rt, null, null, _ -> readUnsignedShort());
			case "writeShort": new SwfAvm2Function(rt, null, null, a -> { writeShort(a != null && a.length > 0 ? SwfAvm2Builtins.toInt32(a[0]) : 0); null; });
			case "readInt": new SwfAvm2Function(rt, null, null, _ -> readInt());
			case "readUnsignedInt": new SwfAvm2Function(rt, null, null, _ -> readUnsignedInt());
			case "writeInt", "writeUnsignedInt": new SwfAvm2Function(rt, null, null, a -> { writeInt(a != null && a.length > 0 ? SwfAvm2Builtins.toInt32(a[0]) : 0); null; });
			case "readFloat": new SwfAvm2Function(rt, null, null, _ -> readFloat());
			case "writeFloat": new SwfAvm2Function(rt, null, null, a -> { writeFloat(a != null && a.length > 0 ? SwfAvm2Builtins.toNumber(a[0]) : 0.0); null; });
			case "readDouble": new SwfAvm2Function(rt, null, null, _ -> readDouble());
			case "writeDouble": new SwfAvm2Function(rt, null, null, a -> { writeDouble(a != null && a.length > 0 ? SwfAvm2Builtins.toNumber(a[0]) : 0.0); null; });
			case "readUTF": new SwfAvm2Function(rt, null, null, _ -> readUTF());
			case "writeUTF": new SwfAvm2Function(rt, null, null, a -> { writeUTF(a != null && a.length > 0 ? SwfAvm2Builtins.toString(a[0]) : ""); null; });
			case "readObject":
				new SwfAvm2Function(rt, null, null, _ -> SwfAvm2Amf.readObject(this));
			case "writeObject":
				new SwfAvm2Function(rt, null, null, a -> { SwfAvm2Amf.writeObject(this, a[0]); null; });
			case "readMultiByte":
				new SwfAvm2Function(rt, null, null, a -> readMultiByte(SwfAvm2Builtins.toInt32(a[0]), SwfAvm2Builtins.toString(a[1])));
			case "writeMultiByte":
				new SwfAvm2Function(rt, null, null, a -> { writeMultiByte(SwfAvm2Builtins.toString(a[0]), SwfAvm2Builtins.toString(a[1])); null; });
			case "readUTFBytes":
				new SwfAvm2Function(rt, null, null, a -> readUTFBytes(a != null && a.length > 0 ? SwfAvm2Builtins.toInt32(a[0]) : 0));
			case "writeUTFBytes":
				new SwfAvm2Function(rt, null, null, a -> { writeUTFBytes(a != null && a.length > 0 ? SwfAvm2Builtins.toString(a[0]) : ""); null; });
			case "readBytes":
				new SwfAvm2Function(rt, null, null, a -> {
					var dst = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2ByteArray) : null;
					var off = a != null && a.length > 1 ? SwfAvm2Builtins.toInt32(a[1]) : 0;
					var len = a != null && a.length > 2 ? SwfAvm2Builtins.toInt32(a[2]) : 0;
					readBytes(dst, off, len);
					null;
				});
			case "writeBytes":
				new SwfAvm2Function(rt, null, null, a -> {
					var src = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2ByteArray) : null;
					var off = a != null && a.length > 1 ? SwfAvm2Builtins.toInt32(a[1]) : 0;
					var len = a != null && a.length > 2 ? SwfAvm2Builtins.toInt32(a[2]) : 0;
					writeBytes(src, off, len);
					null;
				});
			case "compress":
				new SwfAvm2Function(rt, null, null, a -> { compress(a != null && a.length > 0 ? SwfAvm2Builtins.toString(a[0]) : "zlib"); null; });
			case "deflate":
				new SwfAvm2Function(rt, null, null, _ -> { compress("deflate"); null; });
			case "uncompress":
				new SwfAvm2Function(rt, null, null, a -> { uncompress(a != null && a.length > 0 ? SwfAvm2Builtins.toString(a[0]) : "zlib"); null; });
			case "inflate":
				new SwfAvm2Function(rt, null, null, _ -> { uncompress("deflate"); null; });
			case "toString":
				new SwfAvm2Function(rt, null, null, _ -> byteLength == 0 ? "" : data.getString(0, byteLength));
			default:
				var idx = Std.parseInt(prop);
				if (idx != null && idx >= 0 && Std.string(idx) == prop)
					return getAt(idx);
				SwfAvm2Undefined.VALUE;
		};
	}

	public function setProperty(prop:String, value:Dynamic):Bool {
		switch (prop) {
			case "length":
				setLength(Std.int(SwfAvm2Builtins.toUInt(value)));
				return true;
			case "position":
				position = Std.int(Math.max(0, SwfAvm2Builtins.toUInt(value)));
				return true;
			case "endian":
				littleEndian = SwfAvm2Builtins.toString(value) == "littleEndian";
				return true;
			case "objectEncoding":
				objectEncoding = SwfAvm2Builtins.toInt32(value);
				return true;
			default:
				var idx = Std.parseInt(prop);
				if (idx != null && idx >= 0 && Std.string(idx) == prop) {
					setAt(idx, SwfAvm2Builtins.toInt32(value));
					return true;
				}
				return false;
		}
	}
}
