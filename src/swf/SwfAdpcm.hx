package swf;

import format.tools.BitsInput;
import haxe.io.Bytes;
import haxe.io.BytesInput;

/** SWF DefineSound ADPCM to interleaved signed 16-bit little-endian PCM. */
class SwfAdpcm {
	static final steps = [
		7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,88,97,107,
		118,130,143,157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,724,796,876,
		963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,2749,3024,3327,3660,4026,4428,
		4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899,15289,16818,18500,
		20350,22385,24623,27086,29794,32767
	];
	static final indexChanges = [
		[-1, 2],
		[-1, -1, 2, 4],
		[-1, -1, -1, -1, 2, 4, 6, 8],
		[-1, -1, -1, -1, -1, -1, -1, -1, 1, 2, 4, 6, 8, 10, 13, 16]
	];

	public static function decode(data:Bytes, samples:Int, stereo:Bool):Bytes {
		var channels = stereo ? 2 : 1;
		if (samples < 0 || samples > 0x3fffffff / channels) throw "Invalid SWF ADPCM sample count";
		if (samples == 0) return Bytes.alloc(0);
		var bits = new BitsInput(new BytesInput(data));
		var width = bits.readBits(2) + 2;
		var blocks = Math.ceil(samples / 4096);
		var required = 2 + channels * (blocks * 22.0 + (samples - blocks) * 1.0 * width);
		if (data.length * 8.0 < required) throw "Truncated SWF ADPCM samples";
		var output = Bytes.alloc(samples * channels * 2);
		var sign = 1 << (width - 1);
		var changes = indexChanges[width - 2];
		var predictor = [0, 0], index = [0, 0];
		var pos = 0;
		for (frame in 0...samples) for (ch in 0...channels) {
			// Each 4096-frame block starts with an absolute sample and step index per channel.
			if ((frame & 4095) == 0) {
				predictor[ch] = (bits.readBits(16) << 16) >> 16;
				index[ch] = bits.readBits(6);
			} else {
				var code = bits.readBits(width);
				var step = steps[index[ch]], delta = 0, mask = sign >> 1;
				while (mask > 0) {
					if ((code & mask) != 0) delta += step;
					step >>= 1;
					mask >>= 1;
				}
				delta += step;
				var value = predictor[ch] + ((code & sign) == 0 ? delta : -delta);
				predictor[ch] = value < -32768 ? -32768 : value > 32767 ? 32767 : value;
				var next = index[ch] + changes[code & (sign - 1)];
				index[ch] = next < 0 ? 0 : next > 88 ? 88 : next;
			}
			output.setUInt16(pos, predictor[ch] & 0xffff);
			pos += 2;
		}
		return output;
	}
}
