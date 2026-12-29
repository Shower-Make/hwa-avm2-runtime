package swf.avm2;

import display.ui.IDisplayText;
import swf.avm2.SwfAvm2Builtins as AS;

private typedef TextLine = {start:Int, end:Int, visibleEnd:Int, paragraph:Int, paragraphEnd:Int};

/** Text indices include hard line terminators. Visual widths use the active backend. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2TextLines {
	final peer:SwfAvm2UiPeer;
	var measure:IDisplayText;
	var lines:Array<TextLine> = [];
	var text:String;
	var size:Float;
	var wrapWidth:Float;

	public function new(peer:SwfAvm2UiPeer) this.peer = peer;
	public function dispose():Void {
		if (measure != null) measure.dispose();
		measure = null;
	}

	static public function has(name:String):Bool {
		return switch (name) {
			case "getLineIndexOfChar", "getLineOffset", "getLineLength", "getLineText", "getFirstCharInParagraph",
				"getParagraphLength", "getRawText", "getTextRuns", "getLineMetrics", "getCharBoundaries", "getCharIndexAtPoint",
				"getLineIndexAtPoint": true;
			default: false;
		}
	}

	function width(start:Int, end:Int):Float {
		if (start >= end) return 0;
		if (measure == null) measure = peer.ctx.backend.createText();
		measure.fontSize = size;
		measure.wordWrap = false;
		measure.text = text.substring(start,end);
		return measure.textWidth;
	}

	function lineBreak(start:Int, end:Int):Int {
		if (wrapWidth <= 0 || end <= start+1) return end;
		var lo = start+1, hi = lo+1;
		while (hi < end && width(start,hi) <= wrapWidth) {
			lo = hi;
			hi = start + 2*(hi-start);
		}
		if (hi > end) hi = end;
		while (lo < hi) {
			var mid = (lo+hi+1) >> 1;
			if (width(start,mid) <= wrapWidth) lo = mid; else hi = mid-1;
		}
		if (lo < end) {
			var pos = lo;
			while (pos > start && text.charAt(pos-1) != " " && text.charAt(pos-1) != "\t") pos--;
			if (pos > start) return pos;
		}
		return lo;
	}

	public function count():Int {
		var display = peer.displayText;
		var nextWidth = display.wordWrap ? Math.max(1,display.fieldWidth-4) : 0.;
		if (text == display.text && size == display.fontSize && wrapWidth == nextWidth) return lines.length;
		text = display.text;
		size = display.fontSize;
		wrapWidth = nextWidth;
		lines.resize(0);
		var para = 0;
		while (para <= text.length) {
			var last = para;
			while (last < text.length && text.charCodeAt(last) != 10 && text.charCodeAt(last) != 13) last++;
			var stop = last < text.length ? last+1 : last;
			if (stop < text.length && text.charCodeAt(last) == 13 && text.charCodeAt(stop) == 10) stop++;
			var start = para;
			do {
				var next = lineBreak(start,last);
				lines.push({start:start, end:next == last ? stop : next, visibleEnd:next, paragraph:para, paragraphEnd:stop});
				start = next;
			} while (start < last);
			if (last == text.length) break;
			para = stop;
		}
		return lines.length;
	}

	function lineOf(index:Int):Int {
		if (index < 0 || index >= text.length) return -1;
		var lo = 0, hi = lines.length-1;
		while (lo < hi) {
			var mid = (lo+hi) >> 1;
			if (index < lines[mid].end) hi = mid; else lo = mid+1;
		}
		return lo;
	}

	public function query(name:String, args:Array<Dynamic>):Dynamic {
		count();
		var index = args.length > 0 ? AS.toInt32(args[0]) : 0;
		var rt = peer.owner.runtime;
		var byPoint = name == "getLineIndexAtPoint" || name == "getCharIndexAtPoint";
		var height = Math.max(1,peer.displayText.textHeight / lines.length);
		switch (name) {
			case "getRawText": return text;
			case "getTextRuns":
				var end = args.length > 1 ? AS.toInt32(args[1]) : -1;
				if (end == -1) end = text.length;
				if (index < 0 || end < index || end > text.length) rt.throwAvmError("RangeError","Invalid text range",2006);
				if (end == index) return [];
				var run = new SwfAvm2Record();
				run.tagTypes(["TextRun","flash.text.TextRun"]);
				run.values.set("beginIndex",index);
				run.values.set("endIndex",end);
				run.values.set("textFormat",SwfAvm2UiPeer.cloneTextFormatRecord(peer.ensureCurrentTextFormat()));
				return [run];
			case "getLineIndexOfChar": return lineOf(index);
			case "getCharBoundaries", "getFirstCharInParagraph", "getParagraphLength":
				var number = lineOf(index);
				if (number < 0) {
					if (name == "getCharBoundaries") return null;
					return -1;
				}
				var line = lines[number];
				if (name == "getFirstCharInParagraph") return line.paragraph;
				if (name == "getParagraphLength") return line.paragraphEnd-line.paragraph;
				if (index >= line.visibleEnd) return null;
				var advance = width(line.start,index);
				return SwfAvm2Geometry.rectangle(left(line)+advance,2+number*height,width(line.start,index+1)-advance,height);
			default:
		}
		if (byPoint) {
			index = Math.floor((AS.toNumber(args[1])-2)/height);
			if (index < 0 || index >= lines.length) return -1;
		}
		if (index < 0 || index >= lines.length) rt.throwAvmError("RangeError","Invalid line index",2006);
		var l = lines[index];
		switch (name) {
			case "getLineOffset": return l.start;
			case "getLineLength": return l.end-l.start;
			case "getLineText": return text.substring(l.start,l.end);
			case "getLineMetrics":
				var m = new SwfAvm2Record();
				m.tagTypes(["TextLineMetrics","flash.text.TextLineMetrics"]);
				m.values.set("x",left(l));
				m.values.set("width",width(l.start,l.visibleEnd));
				m.values.set("height",height);
				// The display abstraction exposes total height but not font baseline metrics.
				m.values.set("ascent",size*0.8);
				m.values.set("descent",size*0.2);
				m.values.set("leading",height-size);
				return m;
			default:
				var x = AS.toNumber(args[0])-left(l);
				if (x < 0 || x >= width(l.start,l.visibleEnd)) return -1;
				if (name == "getLineIndexAtPoint") return index;
				var lo = l.start, hi = l.visibleEnd;
				while (lo+1 < hi) {
					var mid = (lo+hi)>>1;
					if (width(l.start,mid) > x) hi = mid; else lo = mid;
				}
				return lo;
		}
	}

	function left(l:TextLine):Float {
		var display = peer.displayText;
		return switch (display.align) {
			case "right": display.fieldWidth - 2 - width(l.start,l.visibleEnd);
			case "center": (display.fieldWidth - width(l.start,l.visibleEnd))/2;
			default: 2.;
		};
	}
}
