package swf.avm2;

import display.Affine2D;
import display.MatrixOps;
import swf.SwfModel.SwfStaticRun;
import swf.avm2.SwfAvm2Builtins as AS;

private typedef SnapshotRun = {
	var start:Int;
	var run:SwfStaticRun;
	var m:Affine2D;
	var lineBreak:Bool;
}

/** Snapshot local coordinates are in pixels, with one index per decoded SWF glyph. */
class SwfAvm2TextSnapshot extends SwfAvm2Record {
	var text = "";
	var color = 0xffff00;
	final runs:Array<SnapshotRun> = [];
	final selected:Array<Bool> = [];

	function new() {
		super();
		tagTypes(["TextSnapshot","flash.text.TextSnapshot"]);
		values.set("charCount",0);
	}

	@:avm2Factory("flash.text.TextSnapshot")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2TextSnapshot();

	public static function capture(rt:SwfAvm2Runtime,clip:swf.SwfMovieClipInstance):SwfAvm2TextSnapshot {
		var s:SwfAvm2TextSnapshot = rt.constructNative("flash.text.TextSnapshot",[]);
		if (clip == null) return s;
		var str = new StringBuf(), y = 0.;
		clip.visitStaticText((run,m) -> {
			s.runs.push({start:str.length,run:run,m:m,lineBreak:str.length > 0 && Math.abs(m.y-y) > 0.5});
			str.add(run.text);
			y = m.y;
		});
		s.text = str.toString();
		s.selected.resize(s.text.length);
		s.values.set("charCount",s.text.length);
		return s;
	}

	function extract(start:Int,end:Int,onlySelected:Bool,breaks:Bool):String {
		if (!onlySelected && !breaks) return text.substring(start,end);
		var out = new StringBuf(), pending = false;
		for (item in runs) {
			if (item.start >= end) break;
			if (item.lineBreak && breaks && out.length > 0) pending = true;
			var left = item.start > start ? item.start : start, right = item.start+item.run.text.length;
			for (i in left...(right > end ? end : right)) if (!onlySelected || selected[i]) {
				if (pending) { out.add("\n"); pending = false; }
				out.add(text.charAt(i));
			}
		}
		return out.toString();
	}

	function runInfo(start:Int,end:Int):Array<Dynamic> {
		var result:Array<Dynamic> = [];
		for (item in runs) {
			var run = item.run, m = item.m, x = 0.;
			if (item.start >= end) break;
			if (item.start + run.text.length <= start) continue;
			for (j => advance in run.advances) {
				var i = j + item.start;
				if (i >= end) break;
				if (i >= start) {
					var r = new SwfAvm2Record(), f = r.values;
					f.set("indexInRun",j);
					f.set("selected",selected[i] == true);
					f.set("font",run.font);
					f.set("color",run.color);
					f.set("height",run.height);
					f.set("matrix_a",m.a); f.set("matrix_b",m.b);
					f.set("matrix_c",m.c); f.set("matrix_d",m.d);
					f.set("matrix_tx",m.x+x*m.a); f.set("matrix_ty",m.y+x*m.b);
					for (k in 0...4) {
						var point = MatrixOps.transform(m,k == 0 || k == 3 ? x : x+advance,k < 2 ? -run.height : 0.);
						f.set("corner"+k+"x",point.x);
						f.set("corner"+k+"y",point.y);
					}
					result.push(r);
				}
				x += advance;
			}
		}
		return result;
	}

	function hit(px:Float,py:Float,limit:Float):Int {
		var nearest = -1, best = limit*limit;
		for (item in runs) {
			var m = item.m, x = 0.;
			if (m.a*m.d == m.c*m.b) continue;
			var pt = MatrixOps.inverseTransform(m,px,py), y = Math.max(-item.run.height,Math.min(0.,pt.y));
			for (j => advance in item.run.advances) {
				var right = x+advance;
				var clamped = Math.max(Math.min(x,right),Math.min(Math.max(x,right),pt.x));
				if (pt.x == clamped && pt.y == y) return item.start+j;
				var p = MatrixOps.transform(m,clamped,y);
				var d = (px-p.x)*(px-p.x)+(py-p.y)*(py-p.y);
				if (d <= best && (nearest < 0 || d < best)) { best = d; nearest = item.start+j; }
				x = right;
			}
		}
		return nearest;
	}

	@:avm2Method("flash.text.TextSnapshot.findText",0)
	@:avm2Method("flash.text.TextSnapshot.getSelected",1)
	@:avm2Method("flash.text.TextSnapshot.getSelectedText",2)
	@:avm2Method("flash.text.TextSnapshot.getText",3)
	@:avm2Method("flash.text.TextSnapshot.getTextRunInfo",4)
	@:avm2Method("flash.text.TextSnapshot.hitTestTextNearPos",5)
	@:avm2Method("flash.text.TextSnapshot.setSelectColor",6)
	@:avm2Method("flash.text.TextSnapshot.setSelected",7)
	public static function bind(rt:SwfAvm2Runtime,r:SwfAvm2Record,op:Int):SwfAvm2Function {
		var s:SwfAvm2TextSnapshot = cast r;
		return new SwfAvm2Function(rt,null,null,function(a):Dynamic {
			switch op {
				case 2: return s.extract(0,s.text.length,true,a.length > 0 && AS.truthy(a[0]));
				case 5: return s.hit(AS.toNumber(a[0]),AS.toNumber(a[1]),a.length > 2 ? AS.toNumber(a[2]) : 0.);
				case 6: s.color = a.length == 0 ? 0xffff00 : AS.toInt32(a[0]) & 0xffffff; return null;
			}
			var start = AS.toInt32(a[0]);
			if (start < 0) start = 0;
			if (op == 0) {
				var pattern = AS.toString(a[1]);
				return AS.truthy(a[2]) ? s.text.indexOf(pattern,start) : s.text.toLowerCase().indexOf(pattern.toLowerCase(),start);
			}
			var end = AS.toInt32(a[1]);
			if (end > s.text.length) end = s.text.length;
			if (end < 0) end = 0;
			if (start > end) start = end;
			switch op {
				case 1:
					for (i in start...end) if (s.selected[i]) return true;
					return false;
				case 3: return s.extract(start,end,false,a.length > 2 && AS.truthy(a[2]));
				case 4: return s.runInfo(start,end);
				case 7:
					var flag = AS.truthy(a[2]);
					for (i in start...end) s.selected[i] = flag;
			}
			return null;
		});
	}
}
