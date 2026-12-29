package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;

/** Owned PCM data. Sound.extract always produces stereo float frames at 44100 Hz. */
class SwfAvm2Pcm {
	public final data:Bytes;
	public final sourceBytes:Int;
	public final rate:Float;
	public final frames:Int;
	public final channels:Int;
	public final floats:Bool;
	final littleEndian:Bool;
	var cursor = 0;

	public function new(rt:SwfAvm2Runtime, a:Array<Dynamic>, compressedBytes:Int = 0) {
		var src = Std.downcast(a[0], SwfAvm2ByteArray);
		if (src == null) rt.throwAvmError("TypeError", "Expected PCM byte array", 2007);
		var count = AS.toUInt(a[1]);
		var format = a.length > 2 ? AS.toString(a[2]) : "float";
		if (format != "float" && format != "short") rt.throwAvmError("ArgumentError", "Invalid PCM format", 2008);
		floats = format == "float";
		channels = a.length < 4 || AS.truthy(a[3]) ? 2 : 1;
		rate = a.length > 4 ? AS.toNumber(a[4]) : 44100.0;
		if (compressedBytes == 0 && ![44100.0, 22050.0, 11025.0, 48000.0].contains(rate)) rt.throwAvmError("ArgumentError", "Unsupported PCM rate", 2008);
		var needed = count * channels * (floats ? 4 : 2);
		if (needed > src.byteLength - src.position) rt.throwAvmError("EOFError", "Truncated PCM samples", 2030);
		frames = Std.int(count);
		littleEndian = src.littleEndian;
		data = src.data.sub(src.position, Std.int(needed));
		sourceBytes = compressedBytes == 0 ? data.length : compressedBytes;
		src.position += data.length;
	}

	/** Copy the owned sample bytes and the Sound.extract cursor across rollback. */
	public function copy():SwfAvm2Pcm {
		var src = SwfAvm2ByteArray.fromBytes(null, data);
		src.littleEndian = littleEndian;
		var clone = new SwfAvm2Pcm(null, [src, frames, floats ? "float" : "short", channels == 2, rate], sourceBytes);
		clone.cursor = cursor;
		return clone;
	}

	function sample(frame:Int, channel:Int):Float {
		var index = frame * channels + (channels == 1 ? 0 : channel);
		if (floats) {
			var p = index * 4;
			if (littleEndian) return data.getFloat(p);
			var bits = (data.get(p)<<24) | (data.get(p+1)<<16) | (data.get(p+2)<<8) | data.get(p+3);
			return haxe.io.FPHelper.i32ToFloat(bits);
		}
		var p = index * 2;
		var word = littleEndian ? data.getUInt16(p) : (data.get(p)<<8) | data.get(p+1);
		return ((word << 16) >> 16) / 32768.0;
	}

	public function extract(rt:SwfAvm2Runtime, a:Array<Dynamic>):Int {
		var dest = Std.downcast(a[0], SwfAvm2ByteArray);
		if (dest == null) rt.throwAvmError("TypeError", "Expected output byte array", 2007);
		var start = a.length > 2 ? AS.toNumber(a[2]) : -1.0, length = AS.toNumber(a[1]);
		if (!Math.isFinite(start) || !Math.isFinite(length) || length < 0 || start < -1)
			rt.throwAvmError("RangeError", "Invalid sample range", 2006);
		var limit = Math.floor(frames * 44100.0 / rate);
		var first = start < 0 ? cursor : Std.int(Math.min(start, limit));
		var count = Std.int(Math.min(length, limit-first));
		if (count > 0) {
			if (dest.position < 0 || dest.position > SwfAvm2ByteArray.MAX_BYTEARRAY_LEN - count*8)
				rt.throwAvmError("RangeError", "PCM output exceeds byte array quota", 2006);
			dest.ensureCapacity(dest.position + count*8);
		}
		for (i in first...first+count) {
			var pos = i * rate / 44100.0, index = Std.int(pos), t = pos-index;
			for (ch in 0...2) {
				var value = sample(index, ch);
				if (t != 0 && index+1 < frames) value += (sample(index+1, ch)-value) * t;
				dest.writeFloat(value);
			}
		}
		cursor = first + count;
		return count;
	}
}
