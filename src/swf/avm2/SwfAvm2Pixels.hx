package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;

private typedef PixelRect = { x:Int, y:Int, w:Int, h:Int };

/** Bulk operations on CPU-backed RGBA pixels. The public packed representation is ARGB. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2Pixels {
	static inline function color(data:Bytes, i:Int):Int
		return (data.get(i+3)<<24) | (data.get(i)<<16) | (data.get(i+1)<<8) | data.get(i+2);

	static inline function put(data:Bytes, i:Int, c:Int, transparent:Bool):Void {
		data.set(i, (c>>>16)&255);
		data.set(i+1, (c>>>8)&255);
		data.set(i+2, c&255);
		data.set(i+3, transparent ? c>>>24 : 255);
	}

	static function clip(p:SwfAvm2UiPeer, value:Dynamic):PixelRect {
		var r = Std.downcast(value, SwfAvm2Record);
		if (r == null) return {x:0,y:0,w:p.bmdWidth,h:p.bmdHeight};
		var x = Std.int(Math.max(0, Math.min(p.bmdWidth, r.gx)));
		var y = Std.int(Math.max(0, Math.min(p.bmdHeight, r.gy)));
		var right = Std.int(Math.max(x, Math.min(p.bmdWidth, r.gx+r.gw)));
		var bottom = Std.int(Math.max(y, Math.min(p.bmdHeight, r.gy+r.gh)));
		return {x:x,y:y,w:right-x,h:bottom-y};
	}

	public static function method(p:SwfAvm2UiPeer, name:String):SwfAvm2Function {
		var rt = p.owner.runtime;
		var fn:Array<Dynamic>->Dynamic = switch (name) {
			case "getPixels", "setPixels", "getVector", "setVector", "copyPixelsToByteArray", "histogram", "encode":
				args -> bulk(p, name, args);
			case "compare": args -> compare(p, other(args[0]));
			case "lock": _ -> { p.bitmapLocked = true; null; };
			case "unlock": _ -> {
				p.bitmapLocked = false;
				if (p.bitmapPending) p.notifyBitmapUsers();
				null;
			};
			case "scroll": args -> { scroll(p, AS.toInt32(args[0]), AS.toInt32(args[1])); null; };
			case "floodFill": args -> { fill(p, AS.toInt32(args[0]), AS.toInt32(args[1]), AS.toInt32(args[2])); null; };
			case "hitTest": args -> hit(p, args);
			case "copyChannel", "threshold", "merge": args -> transfer(p, name, args);
			default: null;
		};
		if (fn == null) return null;
		return new SwfAvm2Function(rt, p.owner, null, args -> {
			if (p.bmdRgba == null) rt.throwAvmError("ArgumentError", "Invalid BitmapData", 2015);
			return fn(args);
		});
	}

	static function bulk(p:SwfAvm2UiPeer, name:String, args:Array<Dynamic>):Dynamic {
		var rt = p.owner.runtime, data = p.bmdRgba;
		var area = clip(p, args.length > 0 ? args[0] : null);
		var count = area.w * area.h;
		var out:SwfAvm2ByteArray = null, v:SwfAvm2Vector = null;
		var bins:Array<SwfAvm2Vector> = null;
		switch (name) {
			case "getVector":
				if (count > SwfAvm2Vector.MAX_VECTOR_LEN) rt.throwAvmError("RangeError", "Vector length limit", 1125);
				v = new SwfAvm2Vector(rt, "uint", count);
			case "setVector":
				v = Std.downcast(args[1], SwfAvm2Vector);
				if (v == null || v.getLength() < count) rt.throwAvmError("RangeError", "Not enough pixels", 1125);
			case "getPixels", "encode":
				out = new SwfAvm2ByteArray(rt);
				out.ensureCapacity(4 * count);
			case "setPixels", "copyPixelsToByteArray":
				out = Std.downcast(args[1], SwfAvm2ByteArray);
				if (out == null) rt.throwAvmError("TypeError", "Expected ByteArray", 2007);
				if (name == "setPixels") {
					if (out.byteLength - out.position < 4 * count) rt.throwAvmError("EOFError", "End of file", 2030);
				} else out.ensureCapacity(out.position + 4 * count);
			case "histogram":
				bins = [for (_ in 0...4) new SwfAvm2Vector(rt, "Number", 256)];
		}
		var j = 0;
		for (y in area.y...area.y+area.h) {
			var i = (y*p.bmdWidth+area.x)*4;
			for (x in 0...area.w) {
				switch (name) {
					case "getVector": v.setAt(j, AS.toUInt(color(data,i)));
					case "setVector": put(data,i,AS.toInt32(v.getAt(j)),p.bmdTransparent);
					case "setPixels": put(data,i,out.readInt(),p.bmdTransparent);
					case "histogram":
						for (channel in 0...4) {
							var sample = data.get(i+channel);
							bins[channel].setFloatAt(sample,bins[channel].getFloatAt(sample)+1);
						}
					default: out.writeInt(color(data,i));
				}
				i += 4;
				j++;
			}
		}
		switch (name) {
			case "getPixels": return out;
			case "getVector": return v;
			case "setPixels", "setVector": if (count > 0) p.notifyBitmapUsers();
			case "histogram":
				var result = new SwfAvm2Vector(rt, "__AS3__.vec.Vector.<Number>", 4);
				for (i in 0...4) result.setAt(i,bins[i]);
				return result;
			case "encode":
				var options = Std.downcast(args[1], SwfAvm2Record);
				if (options == null || !options.matchesTaggedType("flash.display.PNGEncoderOptions"))
					rt.throwAvmError("ArgumentError", "Only PNGEncoderOptions is supported", 2008);
				if (count == 0) return null;
				var png = format.png.Tools.build32ARGB(area.w, area.h, out.data, AS.truthy(options.values.get("fastCompression")) ? 1 : 9);
				var sink = new haxe.io.BytesOutput();
				new format.png.Writer(sink).write(png);
				var result = args.length > 2 ? Std.downcast(args[2], SwfAvm2ByteArray) : null;
				if (result == null) result = new SwfAvm2ByteArray(rt);
				result.writeBytes(SwfAvm2ByteArray.fromBytes(rt,sink.getBytes()));
				return result;
		}
		return null;
	}

	static function other(value:Dynamic):SwfAvm2UiPeer {
		var obj = Std.downcast(value, SwfAvm2Object);
		var peer = obj != null ? obj.uiPeer : null;
		return peer != null && peer.bitmapDataObj != null ? peer.bitmapDataObj.uiPeer : peer;
	}

	static function compare(a:SwfAvm2UiPeer, b:SwfAvm2UiPeer):Dynamic {
		if (b == null || b.bmdRgba == null) return -2;
		if (a.bmdWidth != b.bmdWidth) return -3;
		if (a.bmdHeight != b.bmdHeight) return -4;
		var diff:SwfAvm2Object = null;
		for (i in 0...a.bmdWidth*a.bmdHeight) {
			var k = 4*i;
			if (color(a.bmdRgba,k) == color(b.bmdRgba,k)) continue;
			if (diff == null) diff = a.owner.runtime.constructNative("flash.display.BitmapData",[a.bmdWidth,a.bmdHeight,true,0]);
			var buf = diff.uiPeer.bmdRgba;
			for (c in 0...4) buf.set(k+c, (a.bmdRgba.get(k+c)-b.bmdRgba.get(k+c)) & 255);
			if ((color(buf,k) & 0xFFFFFF) != 0) buf.set(k+3,255);
			else for (c in 0...3) buf.set(k+c,255);
		}
		if (diff != null) return diff;
		return 0;
	}

	static function scroll(p:SwfAvm2UiPeer, dx:Int, dy:Int):Void {
		var w = p.bmdWidth, h = p.bmdHeight, data = p.bmdRgba;
		if (dx <= -w || dx >= w || dy <= -h || dy >= h || (dx == 0 && dy == 0)) return;
		var width = (w-Std.int(Math.abs(dx)))*4;
		var height = h-Std.int(Math.abs(dy));
		var row = Bytes.alloc(width);
		for (j in 0...height) {
			var y = dy > 0 ? height-1-j : j-dy;
			var i = (y*w+(dx < 0 ? -dx : 0))*4;
			row.blit(0,data,i,width);
			data.blit(i+(dy*w+dx)*4,row,0,width);
		}
		p.notifyBitmapUsers();
	}

	static function fill(p:SwfAvm2UiPeer, x:Int, y:Int, c:Int):Void {
		var w = p.bmdWidth, h = p.bmdHeight, data = p.bmdRgba;
		if (x < 0 || y < 0 || x >= w || y >= h) return;
		if (!p.bmdTransparent) c |= 0xFF000000;
		var start = y*w+x, old = color(data,start*4);
		if (old == c) return;
		// Mark before pushing, so every pixel enters the stack at most once.
		var stack:Array<Int> = [];
		function visit(index:Int):Void {
			if (color(data,index*4) != old) return;
			put(data,index*4,c,true);
			stack.push(index);
		}
		visit(start);
		while (stack.length > 0) {
			var index:Int = stack.pop();
			var col = index % w;
			if (col > 0) visit(index-1);
			if (col+1 < w) visit(index+1);
			if (index >= w) visit(index-w);
			if (index+w < w*h) visit(index+w);
		}
		p.notifyBitmapUsers();
	}

	static function hit(p:SwfAvm2UiPeer, args:Array<Dynamic>):Bool {
		var origin = Std.downcast(args[0], SwfAvm2Record);
		var limit = AS.toInt32(args[1]);
		var r = Std.downcast(args[2], SwfAvm2Record);
		var src = other(args[2]);
		if (src != null) r = args.length > 3 ? Std.downcast(args[3], SwfAvm2Record) : null;
		if (origin == null || (src == null && r == null) || (src != null && src.bmdRgba == null)) return false;
		var x = (r == null ? 0 : Std.int(r.gx)) - Std.int(origin.gx);
		var y = (r == null ? 0 : Std.int(r.gy)) - Std.int(origin.gy);
		var width = src != null ? src.bmdWidth : r.geomKind == SwfAvm2Record.GEOM_RECT ? Std.int(r.gw) : 1;
		var height = src != null ? src.bmdHeight : r.geomKind == SwfAvm2Record.GEOM_RECT ? Std.int(r.gh) : 1;
		var second = args.length > 4 ? AS.toInt32(args[4]) : 1;
		var endX = Std.int(Math.min(p.bmdWidth, (x:Float)+width));
		var endY = Std.int(Math.min(p.bmdHeight, (y:Float)+height));
		for (j in Std.int(Math.max(y,0))...endY) for (i in Std.int(Math.max(x,0))...endX) {
			if (p.bmdRgba.get((j*p.bmdWidth+i)*4+3) < limit) continue;
			if (src == null || src.bmdRgba.get(((j-y)*width+i-x)*4+3) >= second) return true;
		}
		return false;
	}

	static function channel(flag:Int):Int {
		return switch (flag) { case 1: 0; case 2: 1; case 4: 2; case 8: 3; default: -1; }
	}

	static function transfer(p:SwfAvm2UiPeer, name:String, a:Array<Dynamic>):Dynamic {
		var src = other(a[0]), rect = Std.downcast(a[1],SwfAvm2Record), dest = Std.downcast(a[2],SwfAvm2Record);
		if (src == null || src.bmdRgba == null || rect == null || dest == null)
			p.owner.runtime.throwAvmError("TypeError","Expected bitmap, rectangle and point",2007);
		var dx = Std.int(dest.gx), dy = Std.int(dest.gy);
		var area = clip(src,rect);
		var from = src == p ? src.bmdRgba.sub(0,src.bmdRgba.length) : src.bmdRgba;
		var data = p.bmdRgba;
		var op = "", mask = -1, bound = 0, replacement = 0, copy = false;
		var sChannel = 0, dChannel = 0, factors:Array<Int> = [];
		switch (name) {
			case "threshold":
				op = AS.toString(a[3]);
				if (["==","!=","<","<=",">",">="].indexOf(op) < 0)
					p.owner.runtime.throwAvmError("ArgumentError", "Invalid threshold operation", 2008);
				if (a.length > 6) mask = AS.toInt32(a[6]);
				bound = (AS.toInt32(a[4]) & mask) ^ 0x80000000;
				if (a.length > 5) replacement = AS.toInt32(a[5]);
				copy = a.length > 7 && AS.truthy(a[7]);
			case "copyChannel":
				sChannel = channel(AS.toInt32(a[3]));
				dChannel = channel(AS.toInt32(a[4]));
				if (sChannel < 0 || dChannel < 0 || (dChannel == 3 && !p.bmdTransparent)) return null;
			case "merge":
				for (i in 3...7) factors.push(Std.int(Math.max(0,Math.min(256,AS.toInt32(a[i])))));
		}
		var hits = 0;
		for (y in area.y...area.y+area.h) {
			var targetY = dy + y - Std.int(rect.gy);
			if (targetY < 0 || targetY >= p.bmdHeight) continue;
			for (x in area.x...area.x+area.w) {
				var targetX = dx + x - Std.int(rect.gx);
				if (targetX < 0 || targetX >= p.bmdWidth) continue;
				var i = (y*src.bmdWidth+x)*4, j = (targetY*p.bmdWidth+targetX)*4;
				switch (name) {
					case "copyChannel": data.set(j+dChannel, from.get(i+sChannel));
					case "merge":
						for (c in 0...(p.bmdTransparent ? 4 : 3)) {
							var f = factors[c];
							data.set(j+c, (from.get(i+c)*f + data.get(j+c)*(256-f)) >>> 8);
						}
					case "threshold":
						var pixel = color(from,i), val = (pixel & mask) ^ 0x80000000;
						var match = switch (op) {
							case "==": val == bound; case "!=": val != bound;
							case ">": val > bound; case ">=": val >= bound;
							case "<": val < bound; default: val <= bound;
						}
						if (match) hits++;
						if (match || copy) put(data,j,match ? replacement : pixel,p.bmdTransparent);
				}
			}
		}
		p.notifyBitmapUsers();
		if (name == "threshold") return hits;
		return null;
	}
}
