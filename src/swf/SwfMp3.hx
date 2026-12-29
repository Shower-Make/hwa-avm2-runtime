package swf;
import format.mp3.Reader;
import format.mp3.Tools;

import haxe.io.Bytes;
import haxe.io.BytesInput;

class SwfMp3 {
	/** Some DefineSound payloads contain a stray seven-byte SWF tag prefix.
	    Only remove it when complete, contiguous Layer III frames account for
	    the entire declared sample count. Never scan past a broken frame. */
	public static function frames(bytes:Bytes, samples:Int):Bytes {
		var end = bytes.length - 7;
		if (end < 6 || (bytes.get(end) & 63) != 63 || samples <= 0) return bytes;
		var input = new BytesInput(bytes);
		var reader = new Reader(input);
		while (input.position < end) {
			var pos = input.position;
			if (end - pos < 6 || bytes.get(pos) != 255 || (bytes.get(pos + 1) & 0xe0) != 0xe0) return bytes;
			if (reader.seekFrame() != FT_MP3) return bytes;
			var header = reader.readFrameHeader();
			if (header == null || header.layer != Layer3) return bytes;
			var length = Tools.getSampleDataSizeHdr(header);
			if (length <= 0 || length > end - input.position) return bytes;
			input.position += length;
			samples -= Tools.getSampleCountHdr(header);
			if (samples < 0) return bytes;
		}
		return samples == 0 ? bytes.sub(0, end) : bytes;
	}
}
