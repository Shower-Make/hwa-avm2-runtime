package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

typedef LineAtom = {
	var begin:Int;
	var end:Int;
	var x:Float;
	var width:Float;
	var size:Float;
	var el:SwfAvm2TextElements;
	var word:Bool;
}

@:avm2Aliases("flash.text.engine","TextLineMirrorRegion")
class SwfAvm2TextLine {
	public final obj:SwfAvm2Object;
	public var start(default,null) = 0;
	public var end(default,null) = 0;
	var atoms:Array<LineAtom> = [];
	var boxes:Map<Int,SwfAvm2Record> = [];
	var ascent = 0.;
	var descent = 0.;
	var level = 0;

	@:avm2Getter("flash.text.engine.TextLine.MAX_LINE_WIDTH")
	public static function maxWidth(rt:SwfAvm2Runtime):Dynamic return 1000000;

	@:avm2Peer("flash.text.engine.TextLine","PK_TEXT")
	public static function init(p:SwfAvm2UiPeer,a:Array<Dynamic>) {
		p.layoutLine = new SwfAvm2TextLine(p.owner);
	}

	function new(owner:SwfAvm2Object) {
		obj = owner;
		for (name in ["getAtomBidiLevel","getAtomBounds","getAtomCenter","getAtomGraphic","getAtomIndexAtCharIndex",
			"getAtomIndexAtPoint","getAtomTextBlockBeginIndex","getAtomTextBlockEndIndex","getAtomTextRotation",
			"getAtomWordBoundaryOnLeft","getBaselinePosition","getMirrorRegion","dump","flushAtomData"])
			put(name,new SwfAvm2Function(obj.runtime,obj,null,a -> query(name,a)));
		for (name in ["textBlock","previousLine","nextLine","mirrorRegions","userData"]) put(name,null);
		put("validity","invalid");
	}

	inline function put(key:String,value:Dynamic) obj.setDynPropBoxed(key,value);

	public function traceRoots(enqueue:Dynamic->Void) {
		for (atom in atoms) enqueue(atom.el);
	}

	public function layout(block:SwfAvm2TextBlock,list:Array<LineAtom>,text:String,width:Float,indent:Float) {
		atoms = list;
		boxes.clear();
		var last = atoms[atoms.length-1];
		start = atoms[0].begin;
		end = last.end;
		level = AS.toInt32(block.values.get("bidiLevel"));
		var raw = text.substring(start,end), size = 0., graphic = false;
		for (atom in atoms) {
			if (atom.el.matchesTaggedType("GraphicElement")) {
				graphic = true;
				size = Math.max(size,AS.toNumber(atom.el.values.get("elementHeight")));
			}
			size = Math.max(size,atom.size);
		}
		ascent = size*0.8;
		descent = size-ascent;
		var measured = last.x+last.width-indent;
		put("textBlock",block);
		put("textBlockBeginIndex",start);
		put("rawTextLength",end-start);
		put("atomCount",atoms.length);
		put("textWidth",measured);
		put("unjustifiedTextWidth",measured);
		put("specifiedWidth",width);
		put("textHeight",size);
		put("ascent",ascent);
		put("totalAscent",ascent);
		put("descent",descent);
		put("totalDescent",descent);
		put("validity","valid");
		put("hasTabs",raw.indexOf("\t") >= 0);
		put("hasGraphicElement",graphic);
		put("nextLine",null);
		put("previousLine",null);
		var display = obj.uiPeer.displayText;
		if (display != null) {
			display.fontSize = atoms[0].size;
			var f = Std.downcast(atoms[0].el.values.get("elementFormat"),SwfAvm2Record);
			display.textColor = f == null ? 0 : AS.toInt32(f.values.get("color"));
			display.fieldWidth = Math.max(measured,1);
			display.fieldHeight = size;
			display.node.x = indent;
			display.node.y = -ascent;
			display.text = ~/[\r\n]+$/.replace(raw,"");
		}
		var regions = new SwfAvm2Vector(obj.runtime,"flash.text.engine.TextLineMirrorRegion");
		var i = 0;
		while (i < atoms.length) {
			var first = atoms[i++], mirror = first.el.values.get("eventMirror");
			if (mirror == null) continue;
			while (i < atoms.length && atoms[i].el == first.el) i++;
			var stop = atoms[i-1];
			var region = new SwfAvm2Record().tagTypes(["TextLineMirrorRegion","flash.text.engine.TextLineMirrorRegion"]);
			region.values.set("mirror",mirror);
			region.values.set("element",first.el);
			region.values.set("textLine",obj);
			region.values.set("bounds",SwfAvm2Geometry.rectangle(first.x,-ascent,stop.x+stop.width-first.x,size));
			regions.setAt(regions.getLength(),region);
		}
		put("mirrorRegions",regions.getLength() > 0 ? regions : null);
	}

	function query(name:String,a:Array<Dynamic>):Dynamic {
		switch (name) {
			case "flushAtomData": boxes.clear(); return null;
			case "dump": return '<TextLine begin="$start" end="$end" atoms="' + atoms.length + '"/>';
			case "getBaselinePosition":
				return switch (AS.toString(a[0])) {
					case "ascent","ideographicTop": -ascent;
					case "descent","ideographicBottom": descent;
					case "ideographicCenter": (descent-ascent)/2;
					default: 0.;
				}
			case "getMirrorRegion":
				var regions = Std.downcast(obj.get("mirrorRegions"),SwfAvm2Vector);
				if (regions != null) for (entry in regions.items)
					if ((cast entry:SwfAvm2Record).values.get("mirror") == a[0]) return entry;
				return null;
			case "getAtomIndexAtPoint":
				var point = obj.uiPeer.globalToLocalFast(SwfAvm2Geometry.point(AS.toNumber(a[0]),AS.toNumber(a[1])),true);
				if (point.gy >= -ascent && point.gy < descent)
					for (i => atom in atoms) if (point.gx >= atom.x && point.gx < atom.x+atom.width) return i;
				return -1;
			default:
		}
		var i = AS.toInt32(a[0]);
		if (name == "getAtomIndexAtCharIndex") {
			for (j => atom in atoms) if (i >= atom.begin && i < atom.end) return j;
			return -1;
		}
		if (i < 0 || i >= atoms.length) obj.runtime.throwAvmError("RangeError","Invalid atom index",2006);
		var atom = atoms[i];
		switch (name) {
			case "getAtomBidiLevel": return level;
			case "getAtomBounds":
				if (!boxes.exists(i)) boxes.set(i,SwfAvm2Geometry.rectangle(atom.x,-ascent,atom.width,ascent+descent));
				var box = boxes.get(i);
				return SwfAvm2Geometry.rectangle(box.gx,box.gy,box.gw,box.gh);
			case "getAtomCenter": return atom.x + atom.width*0.5;
			case "getAtomGraphic": return atom.el.values.get("graphic");
			case "getAtomTextBlockBeginIndex": return atom.begin;
			case "getAtomTextBlockEndIndex": return atom.end;
			case "getAtomTextRotation": return atom.el.values.get("textRotation");
			default: return atom.word;
		}
	}
}
