package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;

#if hl
private typedef Mp3Reader = hl.Abstract<"fmt_mp3">;
#end

/** Decode a bounded ByteArray slice using the same float decoder as the HashLink sound backend. */
class SwfAvm2Mp3 {
	#if hl
	@:hlNative("fmt","mp3_open") static function open():Mp3Reader return null;
	@:hlNative("fmt","mp3_decode_frame") static function decode(reader:Mp3Reader,src:hl.Bytes,size:Int,pos:Int,
		dst:hl.Bytes,capacity:Int,offset:Int):Int return 0;
	@:hlNative("fmt","mp3_frame_info") static function info(reader:Mp3Reader,bitrate:hl.Ref<Int>,channels:hl.Ref<Int>,
		frameBytes:hl.Ref<Int>,rate:hl.Ref<Int>,layer:hl.Ref<Int>):Void {}
	#end

	public static function load(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Pcm {
		var src = Std.downcast(a[0],SwfAvm2ByteArray);
		if (src == null) rt.throwAvmError("TypeError","Expected compressed audio bytes",2007);
		var length = AS.toUInt(a[1]);
		if (src.position < 0 || length > src.byteLength-src.position) rt.throwAvmError("EOFError","Truncated audio",2030);
		#if hl
		var count = Std.int(length), end = src.position+count, pos = src.position, bytes = src.data;
		function invalid() rt.throwAvmError("IOError","Invalid or unsupported MP3 data",2124);
		if (count < 4) invalid();
		if (count >= 10 && bytes.get(pos) == 73 && bytes.get(pos+1) == 68 && bytes.get(pos+2) == 51) {
			var tag = 0;
			for (i in 6...10) {
				var b = bytes.get(pos+i);
				if (b > 127) invalid();
				tag = (tag<<7) | b;
			}
			pos += 10+tag+(bytes.get(pos+3) == 4 && (bytes.get(pos+5)&16) != 0 ? 10 : 0);
		}
		if (end-pos >= 128 && bytes.get(end-128) == 84 && bytes.get(end-127) == 65 && bytes.get(end-126) == 71) end -= 128;
		var stream = open(), frame = Bytes.alloc(1152*8), pcm = new SwfAvm2ByteArray(rt);
		pcm.littleEndian = true;
		var rate = 0, channels = 0;
		while (pos < end) {
			if (end-pos < 4 || bytes.get(pos) != 255 || (bytes.get(pos+1)&0xe6) != 0xe2) invalid();
			var n = decode(stream,bytes.getData(),end,pos,frame.getData(),frame.length,0);
			var kbps = 0, ch = 0, size = 0, hz = 0, layer = 0;
			info(stream,kbps,ch,size,hz,layer);
			if (n <= 0 || n > 1152 || layer != 3 || size < 4 || size > end-pos ||
				(ch != 1 && ch != 2) || hz < 8000 || hz > 48000 || (rate != 0 && (hz != rate || ch != channels))) invalid();
			channels = ch;
			rate = hz;
			var copied = n*channels*4;
			pcm.ensureCapacity(pcm.byteLength+copied);
			pcm.data.blit(pcm.byteLength,frame,0,copied);
			pcm.byteLength += copied;
			pos += size;
		}
		if (pcm.byteLength == 0) invalid();
		var result = new SwfAvm2Pcm(rt,[pcm,Std.int(pcm.byteLength/(4*channels)),"float",channels == 2,rate],count);
		src.position += count;
		return result;
		#else
		rt.throwAvmError("IOError","MP3 decoding requires the HashLink fmt backend",2124);
		return null;
		#end
	}
}
