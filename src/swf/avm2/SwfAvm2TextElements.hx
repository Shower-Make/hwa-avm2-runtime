package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Text engine content model. Layout and line breaking are separate from editing the tree. */
@:avm2Aliases("flash.text.engine", "ContentElement")
@:allow(swf.avm2.SwfAvm2TextBlock)
class SwfAvm2TextElements extends SwfAvm2Record {
	final rt:SwfAvm2Runtime;
	final children:Array<SwfAvm2TextElements> = [];
	var parent:Null<SwfAvm2TextElements>;
	var block:Null<SwfAvm2TextBlock>;

	function ownerBlock():SwfAvm2TextBlock {
		var node = this;
		while (node.parent != null) node = node.parent;
		return node.block;
	}

	function changed() {
		var b = ownerBlock();
		if (b != null) b.invalidate();
	}
	var content:Null<String>;
	final isGroup:Bool;
	final isText:Bool;

	function new(rt:SwfAvm2Runtime, type:String, a:Array<Dynamic>) {
		super();
		this.rt = rt;
		tagTypes([type, "flash.text.engine." + type, "ContentElement", "flash.text.engine.ContentElement"]);
		isGroup = type == "GroupElement";
		isText = type == "TextElement";
		var offset = type == "GraphicElement" ? 3 : 1;
		values.set("elementFormat", a.length > offset ? a[offset] : null);
		values.set("eventMirror", a.length > offset+1 ? a[offset+1] : null);
		values.set("textRotation", a.length > offset+2 ? a[offset+2] : "rotate0");
		values.set("userData", null);
		if (isGroup) {
			if (a.length > 0 && a[0] != null) replace(0, 0, vector(a[0]));
		} else if (isText) {
			content = a.length == 0 || a[0] == null ? null : AS.toString(a[0]);
		} else {
			values.set("graphic", a.length > 0 ? a[0] : null);
			values.set("elementWidth", a.length > 1 ? AS.toNumber(a[1]) : 15.0);
			values.set("elementHeight", a.length > 2 ? AS.toNumber(a[2]) : 15.0);
			content = String.fromCharCode(65007);
		}
		read = function(key):Dynamic {
			return switch (key) {
				case "text", "rawText": text();
				case "groupElement": parent;
				case "textBlock": ownerBlock();
				case "textBlockBeginIndex": begin();
				case "elementCount" if (isGroup): children.length;
				default: null;
			}
		};
		write = (key,v) -> {
			if (key == "text" && isText) {
				content = v == null ? null : AS.toString(v);
				changed();
				return true;
			}
			if (["elementFormat","textRotation","eventMirror","graphic","elementHeight","elementWidth"].contains(key)) changed();
			return ["textBlock","text", "rawText", "groupElement", "elementCount", "textBlockBeginIndex"].contains(key);
		};
	}

	override public function traceContents(enqueue:Dynamic->Void):Void {
		if (block != null) enqueue(block);
		if (parent != null) enqueue(parent);
		for (c in children) enqueue(c);
	}

	@:avm2Factory("flash.text.engine.TextElement")
	public static function makeText(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2TextElements(rt, "TextElement", a);

	@:avm2Factory("flash.text.engine.GraphicElement")
	public static function makeGraphic(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2TextElements(rt, "GraphicElement", a);

	@:avm2Factory("flash.text.engine.GroupElement")
	public static function makeGroup(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2TextElements(rt, "GroupElement", a);

	function text():String {
		if (!isGroup) return content;
		var out = new StringBuf();
		walk(node -> { if (node.content != null) out.add(node.content); });
		return out.toString();
	}

	function walk(fn:SwfAvm2TextElements->Void) {
		var pending = [this];
		while (pending.length > 0) {
			var item = pending.pop();
			if (item.isGroup) {
				var i = item.children.length;
				while (i > 0) pending.push(item.children[--i]);
			} else fn(item);
		}
	}

	function length():Int {
		var size = 0;
		walk(node -> { if (node.content != null) size += node.content.length; });
		return size;
	}

	function begin():Int {
		var index = 0, node = this;
		while (node.parent != null) {
			for (child in node.parent.children) {
				if (child == node) break;
				index += child.length();
			}
			node = node.parent;
		}
		return index;
	}

	function range(start:Int, end:Int, limit:Int, nonEmpty:Bool = false) {
		if (start < 0 || start > end || end > limit || (nonEmpty && start == end))
			rt.throwAvmError("RangeError", "Invalid element range", 2006);
	}

	function invalid():Void rt.throwAvmError("ArgumentError", "Invalid content element", 2004);

	function vector(input:Dynamic):Array<SwfAvm2TextElements> {
		if (input == null) return [];
		var vec = Std.downcast(input, SwfAvm2Vector);
		if (vec == null) invalid();
		return [for (v in vec.items) Std.downcast(v, SwfAvm2TextElements)];
	}

	/** Validate ownership and cycles before changing either side of a parent link. */
	function replace(first:Int, end:Int, add:Array<SwfAvm2TextElements>):Array<SwfAvm2TextElements> {
		range(first, end, children.length);
		if (children.length - (end-first) + add.length > SwfAvm2Vector.MAX_VECTOR_LEN)
			rt.throwAvmError("RangeError", "Element vector quota exceeded", 2006);
		var removed = children.slice(first, end);
		var reusable = new haxe.ds.ObjectMap<SwfAvm2TextElements,Bool>();
		for (child in removed) reusable.set(child, true);
		var seen = new haxe.ds.ObjectMap<SwfAvm2TextElements,Bool>();
		var node = this;
		while (node != null) { seen.set(node, true); node = node.parent; }
		for (item in add) {
			if (item == null || item.block != null || seen.exists(item) || (item.parent != null && !reusable.exists(item))) invalid();
			seen.set(item,true);
		}
		var tail = children.slice(end);
		children.resize(first);
		for (item in removed) item.parent = null;
		for (item in add) { item.parent = this; children.push(item); }
		for (item in tail) children.push(item);
		changed();
		return removed;
	}

	@:avm2Method("flash.text.engine.TextElement.replaceText")
	public static function edit(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function {
		var self:SwfAvm2TextElements = cast r;
		return new SwfAvm2Function(rt, null, null, a -> {
			var start = AS.toInt32(a[0]), end = AS.toInt32(a[1]), s = self.content ?? "";
			self.range(start, end, s.length);
			self.content = s.substring(0,start) + AS.toString(a[2]) + s.substr(end);
			self.changed();
			return null;
		});
	}

	@:avm2Method("flash.text.engine.GroupElement.getElementAt", 0)
	@:avm2Method("flash.text.engine.GroupElement.getElementAtCharIndex", 1)
	@:avm2Method("flash.text.engine.GroupElement.getElementIndex", 2)
	@:avm2Method("flash.text.engine.GroupElement.setElements", 3)
	@:avm2Method("flash.text.engine.GroupElement.replaceElements", 4)
	@:avm2Method("flash.text.engine.GroupElement.groupElements", 5)
	@:avm2Method("flash.text.engine.GroupElement.ungroupElements", 6)
	@:avm2Method("flash.text.engine.GroupElement.splitTextElement", 7)
	@:avm2Method("flash.text.engine.GroupElement.mergeTextElements", 8)
	public static function bind(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		var self:SwfAvm2TextElements = cast r;
		return new SwfAvm2Function(rt, null, null, a -> self.change(op,a));
	}

	function change(op:Int, a:Array<Dynamic>):Dynamic {
		if (op == 2) return children.indexOf(Std.downcast(a[0], SwfAvm2TextElements));
		if (op == 3) { replace(0,children.length,vector(a[0])); return null; }
		var first = AS.toInt32(a[0]), end = a.length > 1 ? AS.toInt32(a[1]) : 0;
		if (op == 1) {
			if (first >= 0) for (child in children) {
				first -= child.length();
				if (first < 0) return child;
			}
			rt.throwAvmError("RangeError", "Invalid character index", 2006);
		}
		if (op == 4) {
			var old = replace(first,end,vector(a[2]));
			var output = new SwfAvm2Vector(rt, "flash.text.engine.ContentElement", old.length);
			for (i => child in old) output.setAt(i, child);
			return output;
		}
		range(first, op == 5 || op == 8 ? end : first+1, children.length, true);
		var current = children[first];
		switch (op) {
			case 0: return current;
			case 5:
				var group:SwfAvm2TextElements = rt.constructNative("flash.text.engine.GroupElement", []);
				group.replace(0,0,replace(first,end,[group]));
				return group;
			case 6:
				if (!current.isGroup) invalid();
				if (children.length - 1 + current.children.length > SwfAvm2Vector.MAX_VECTOR_LEN) invalid();
				replace(first, first+1, current.replace(0,current.children.length,[]));
				return null;
			case 7:
				if (!current.isText) invalid();
				var s = current.content ?? "";
				range(end,end+1,s.length);
				var next:SwfAvm2TextElements = rt.constructNative("flash.text.engine.TextElement",
					[s.substr(end), current.values.get("elementFormat"), current.values.get("eventMirror"), current.values.get("textRotation")]);
				replace(first+1,first+1,[next]);
				current.content = s.substr(0,end);
				return next;
			default:
				var merged = new StringBuf();
				for (i in first...end) {
					if (!children[i].isText) invalid();
					if (children[i].content != null) merged.add(children[i].content);
				}
				replace(first+1,end,[]);
				current.content = merged.toString();
				return current;
		}
	}
}
