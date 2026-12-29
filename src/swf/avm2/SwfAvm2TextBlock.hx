package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2TextLine.LineAtom;

private typedef Run = {start:Int, end:Int, element:SwfAvm2TextElements};

/** Text layout for a horizontal block. Keep the line chain separate from the display list. */
@:avm2Aliases("flash.text.engine","TextLineValidity","TextLineCreationResult")
@:avm2String("flash.text.engine.TextLineValidity.VALID","valid")
@:avm2String("flash.text.engine.TextLineValidity.INVALID","invalid")
@:avm2String("flash.text.engine.TextLineValidity.STATIC","static")
@:avm2String("flash.text.engine.TextLineCreationResult.COMPLETE","complete")
@:avm2String("flash.text.engine.TextLineCreationResult.SUCCESS","success")
@:avm2String("flash.text.engine.TextLineCreationResult.INSUFFICIENT_WIDTH","insufficientWidth")
@:avm2String("flash.text.engine.TextLineCreationResult.EMERGENCY","emergency")
class SwfAvm2TextBlock extends SwfAvm2Record {
	final rt:SwfAvm2Runtime;
	var text:Null<String>;
	final runs:Array<Run> = [];
	var content:SwfAvm2TextElements;
	final lines:Array<SwfAvm2TextLine> = [];

	@:avm2Factory("flash.text.engine.TextBlock")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2TextBlock(rt,a);

	function new(rt:SwfAvm2Runtime,a:Array<Dynamic>) {
		super();
		this.rt = rt;
		tagTypes(["TextBlock","flash.text.engine.TextBlock"]);
		var keys = ["content","tabStops","textJustifier","lineRotation","baselineZero","bidiLevel","applyNonLinearFontScaling","baselineFontDescription","baselineFontSize"];
		var defaults:Array<Dynamic> = [null,null,null,"rotate0","roman",0,true,null,12.0];
		for (i => key in keys) values.set(key,i < a.length ? a[i] : defaults[i]);
		if (values.get("textJustifier") == null) values.set("textJustifier",rt.constructNative("flash.text.engine.SpaceJustifier",[]));
		values.set("textLineCreationResult",null);
		updateContent(values.get("content"));
		read = key -> switch (key) {
			case "firstLine": lines.length == 0 ? null : lines[0].obj;
			case "lastLine": lines.length == 0 ? null : lines[lines.length-1].obj;
			case "firstInvalidLine":
				var result = null;
				for (l in lines) if (l.obj.get("validity") != "valid") { result = l.obj; break; }
				result;
			default: null;
		};
		write = (key,v) -> {
			if (key == "content") updateContent(v);
			else if (keys.contains(key)) invalidate();
			return false;
		};
	}

	function updateContent(v:Dynamic) {
		var el = Std.downcast(v,SwfAvm2TextElements);
		if (v != null && (el == null || el.parent != null || (el.block != null && el.block != this)))
			rt.throwAvmError("ArgumentError","Content already attached",2004);
		if (content != null) content.block = null;
		content = el;
		if (el != null) el.block = this;
		invalidate();
	}

	override public function traceContents(enqueue:Dynamic->Void) {
		for (l in lines) enqueue(l.obj);
	}

	public function invalidate() {
		releaseData();
		for (l in lines) l.obj.setDynPropBoxed("validity","invalid");
	}

	function releaseData() {
		text = null;
		runs.resize(0);
	}

	function source():String {
		if (text == null) {
			var out = new StringBuf();
			if (content != null) content.walk(el -> {
				var s = el.content;
				if (s == null || s == "") return;
				runs.push({start:out.length,end:out.length+s.length,element:el});
				out.add(s);
			});
			text = out.toString();
		}
		return text;
	}

	static inline function high(c:Int):Bool return c >= 0xd800 && c <= 0xdbff;
	static inline function low(c:Int):Bool return c >= 0xdc00 && c <= 0xdfff;
	static function next(s:String,i:Int):Int {
		if (i+1 < s.length && ((high(s.charCodeAt(i)) && low(s.charCodeAt(i+1))) || (s.charAt(i) == "\r" && s.charAt(i+1) == "\n"))) return i+2;
		return i+1;
	}
	static function prev(s:String,i:Int):Int return i > 1 && next(s,i-2) == i ? i-2 : i-1;

	static function category(s:String,i:Int):Int {
		if (StringTools.isSpace(s,i)) return 0;
		var c = s.charCodeAt(i);
		if (c >= 0x3000 && c <= 0x9fff) return 2;
		return (c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 || c > 127) ? 1 : 3;
	}
	public static function wordBoundary(s:String,i:Int):Bool {
		return i == 0 || i == s.length || category(s,i) == 2 || category(s,i) != category(s,i-1);
	}

	function boundary(i:Int, forward:Bool, word:Bool):Int {
		var s = source();
		if (i < 0 || i > s.length) rt.throwAvmError("RangeError","Invalid character offset",2006);
		if (forward ? i == s.length : i == 0) return -1;
		do i = forward ? next(s,i) : prev(s,i) while (word && !wordBoundary(s,i));
		return i;
	}

	function lineOf(value:Dynamic):SwfAvm2TextLine {
		var obj = Std.downcast(value,SwfAvm2Object);
		if (obj == null || obj.uiPeer == null || obj.uiPeer.layoutLine == null || obj.runtime != rt)
			rt.throwAvmError("ArgumentError","Expected a text line",2004);
		return obj.uiPeer.layoutLine;
	}

	function unlink(first:Int, count:Int) {
		var left = first > 0 ? lines[first-1].obj : null;
		var right = first+count < lines.length ? lines[first+count].obj : null;
		if (left != null) left.setDynPropBoxed("nextLine",right);
		if (right != null) right.setDynPropBoxed("previousLine",left);
		for (l in lines.splice(first,count)) {
			l.obj.setDynPropBoxed("validity","invalid");
			for (k in ["textBlock","nextLine","previousLine"]) l.obj.setDynPropBoxed(k,null);
		}
	}

	function layout(a:Array<Dynamic>,reuse:Bool):Dynamic {
		var offset = reuse ? 1 : 0;
		var old = reuse ? lineOf(a[0]) : null;
		var last = a.length > offset && a[offset] != null ? lineOf(a[offset]) : null;
		var width = a.length > offset+1 ? AS.toNumber(a[offset+1]) : 1000000.;
		var indent = a.length > offset+2 ? AS.toNumber(a[offset+2]) : 0.;
		var fit = a.length > offset+3 && AS.truthy(a[offset+3]);
		if (!(width >= 0 && width <= 1000000) || !Math.isFinite(indent) || (last != null &&
			(last.obj.get("textBlock") != this || last.obj.get("validity") != "valid" || last == old))
			|| (old != null && old.obj.get("textBlock") != null && old.obj.get("textBlock") != this))
			rt.throwAvmError("ArgumentError","Invalid text line parameters",2004);
		var s = source(), start = last == null ? 0 : last.end;
		if (start >= s.length) { values.set("textLineCreationResult","complete"); return null; }
		var base = AS.toNumber(values.get("baselineFontSize"));
		if (!Math.isFinite(base) || base <= 0) base = 12;
		var atoms:Array<LineAtom> = [];
		var i = start, x = indent, run = 0, wrap = 0, emergency = false;
		while (run < runs.length && runs[run].end <= start) run++;
		var measure = rt.uiContext == null ? null : rt.uiContext.backend.createText();
		var advances:Map<String,Float> = [];
		while (i < s.length && atoms.length < 1000000) {
			while (run < runs.length && i >= runs[run].end) run++;
			var el = runs[run].element;
			var end = next(s,i), glyph = s.substring(i,end);
			var br = glyph == "\r" || glyph == "\n" || glyph == "\r\n";
			var f = Std.downcast(el.values.get("elementFormat"),SwfAvm2Record);
			var size = f == null ? base : AS.toNumber(f.values.get("fontSize"));
			if (!(size > 0 && size <= 720)) size = base;
			var advance = 0.;
			if (!el.isText) advance = Math.max(0.,AS.toNumber(el.values.get("elementWidth")));
			else if (glyph == "\t") advance = 4*size*0.5;
			else if (!br) {
				var key = Std.string(size)+"|"+glyph;
				if (!advances.exists(key)) {
					if (measure != null) { measure.fontSize = size; measure.text = glyph; }
					advances.set(key,measure == null ? size*0.5 : measure.textWidth);
				}
				advance = advances.get(key);
				if (f != null) advance = Math.max(0,advance+AS.toNumber(f.values.get("trackingLeft"))+AS.toNumber(f.values.get("trackingRight")));
			}
			if (!br && x+advance > width) {
				if (atoms.length > 0) {
					if (wrap != 0) atoms.resize(wrap);
					break;
				}
				if (!fit) break;
				emergency = true;
			}
			atoms.push({begin:i,end:end,x:x,width:advance,size:size,el:el,word:wordBoundary(s,i)});
			x += advance;
			i = end;
			if (StringTools.isSpace(s,i-1) || category(s,i-1) == 2) wrap = atoms.length;
			if (br || emergency) break;
		}
		if (measure != null) measure.dispose();
		if (atoms.length == 0) { values.set("textLineCreationResult","insufficientWidth"); return null; }
		var index = last == null ? 0 : lines.indexOf(last)+1;
		if (old != null && lines.indexOf(old) >= 0 && lines.indexOf(old) < index)
			rt.throwAvmError("ArgumentError","Cannot reuse an earlier line",2004);
		if (index < lines.length) unlink(index,lines.length-index);
		var line = old == null ? lineOf(rt.constructNative("flash.text.engine.TextLine",[])) : old;
		line.layout(this,atoms,s,width,indent);
		lines.push(line);
		if (last != null) {
			last.obj.setDynPropBoxed("nextLine",line.obj);
			line.obj.setDynPropBoxed("previousLine",last.obj);
		}
		values.set("textLineCreationResult",emergency ? "emergency" : "success");
		return line.obj;
	}

	@:avm2Method("flash.text.engine.TextBlock.createTextLine",0)
	@:avm2Method("flash.text.engine.TextBlock.recreateTextLine",1)
	@:avm2Method("flash.text.engine.TextBlock.releaseLineCreationData",2)
	@:avm2Method("flash.text.engine.TextBlock.releaseLines",3)
	@:avm2Method("flash.text.engine.TextBlock.getTextLineAtCharIndex",4)
	@:avm2Method("flash.text.engine.TextBlock.findNextAtomBoundary",5)
	@:avm2Method("flash.text.engine.TextBlock.findPreviousAtomBoundary",6)
	@:avm2Method("flash.text.engine.TextBlock.findNextWordBoundary",7)
	@:avm2Method("flash.text.engine.TextBlock.findPreviousWordBoundary",8)
	@:avm2Method("flash.text.engine.TextBlock.dump",9)
	public static function bind(rt:SwfAvm2Runtime,r:SwfAvm2Record,op:Int):SwfAvm2Function {
		var b:SwfAvm2TextBlock = cast r;
		return new SwfAvm2Function(rt,null,null,function(a):Dynamic {
			switch (op) {
				case 0,1: return b.layout(a,op == 1);
				case 2: b.releaseData();
				case 3:
					var start = b.lines.indexOf(b.lineOf(a[0])), end = b.lines.indexOf(b.lineOf(a[1]));
					if (start < 0 || end < start) rt.throwAvmError("ArgumentError","Invalid line range",2004);
					b.unlink(start,end-start+1);
				case 4:
					var index = AS.toInt32(a[0]);
					for (l in b.lines) if (l.start <= index && l.end > index) return l.obj;
				case 5,6,7,8: return b.boundary(AS.toInt32(a[0]),(op & 1) == 1,op >= 7);
				case 9: return "<TextBlock>" + StringTools.htmlEscape(b.source()) + "</TextBlock>";
			}
			return null;
		});
	}
}
