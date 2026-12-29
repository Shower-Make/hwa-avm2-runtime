package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Display-list view for an optional host accessibility bridge. Child zero is the attached object. */
@:avm2Aliases("flash.accessibility","Accessibility")
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2Accessibility extends SwfAvm2Record {
	public var target:SwfAvm2UiPeer;
	final selected:Array<SwfAvm2Object> = [];

	function new() {
		super();
		tagTypes(["AccessibilityImplementation","flash.accessibility.AccessibilityImplementation"]);
		values.set("stub",false);
		values.set("errno",0);
	}

	override public function traceContents(enqueue:Dynamic->Void) {
		if (target != null) enqueue(target.owner);
		for (obj in selected) if (!obj.disposed && obj.uiPeer != null && obj.uiPeer.parentObj == target?.owner) enqueue(obj);
	}

	public function detach() {
		selected.resize(0);
		target = null;
	}

	@:avm2Getter("flash.accessibility.Accessibility.active")
	public static function active(rt:SwfAvm2Runtime):Bool
		return rt.uiContext != null && rt.uiContext.onAccessibilityEvent != null;

	@:avm2Static("flash.accessibility.Accessibility.sendEvent")
	public static function send(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var obj = Std.downcast(a[0],SwfAvm2Object);
		if (obj == null || obj.runtime != rt || obj.uiPeer == null || !obj.uiPeer.isDisplayPeer())
			rt.throwAvmError("TypeError","Expected display object",1034);
		if (active(rt)) rt.uiContext.onAccessibilityEvent(obj,AS.toInt32(a[1]),AS.toInt32(a[2]),a.length > 3 && AS.truthy(a[3]));
		return null;
	}

	@:avm2Static("flash.accessibility.Accessibility.updateProperties")
	public static function update(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		if (rt.uiContext != null && rt.uiContext.onAccessibilityUpdate != null) rt.uiContext.onAccessibilityUpdate();
		return null;
	}

	@:avm2Factory("flash.accessibility.AccessibilityProperties")
	public static function properties(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var rec = new SwfAvm2Record().tagTypes(["AccessibilityProperties","flash.accessibility.AccessibilityProperties"]);
		for (k in ["description","name","shortcut"]) rec.values.set(k,"");
		for (k in ["forceSimple","noAutoLabeling","silent"]) rec.values.set(k,false);
		return rec;
	}

	@:avm2Factory("flash.accessibility.AccessibilityImplementation")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record return new SwfAvm2Accessibility();

	static function attr(p:SwfAvm2UiPeer,key:String):Dynamic {
		var props = Std.downcast(p.owner.get("accessibilityProperties"),SwfAvm2Record);
		return props == null ? null : props.values.get(key);
	}

	function child(id:Int):SwfAvm2UiPeer {
		if (target == null || target.owner.disposed) return null;
		if (id == 0) return target;
		if (AS.truthy(attr(target,"forceSimple"))) return null;
		var obj = target.getChildAt(id-1);
		if (obj == null || obj.disposed) return null;
		var p = obj.uiPeer ?? SwfAvm2UiPeer.ensure(target.ctx,obj);
		return AS.truthy(attr(p,"silent")) ? null : p;
	}

	function ids(selection:Bool):Array<Dynamic> {
		var out:Array<Dynamic> = [];
		if (target != null && !target.owner.disposed) for (i in 0...target.getChildCount()) {
			var c = child(i+1);
			if (c != null && (!selection || selected.contains(c.owner))) out.push(i+1);
		}
		return out;
	}

	function query(rt:SwfAvm2Runtime,op:Int,a:Array<Dynamic>):Dynamic {
		values.set("errno",0);
		switch op {
			case 3,8: return ids(op == 8);
			case 5:
				if (target != null && target.ctx != null) for (i in 0...target.getChildCount()) {
					var c = child(i+1);
					if (c != null && c.owner == target.ctx.stageFocus) return i+1;
				}
				return 0;
			default:
		}
		var id = op >= 11 ? 0 : AS.toInt32(a[op == 2 ? 1 : 0]), p = child(id);
		if (p == null) {
			values.set("errno",1);
			if (op == 7 || op == 9) rt.throwAvmError("Error","Missing accessibility role or state",op == 7 ? 2143 : 2144);
			if (op == 13) return false;
			return null;
		}
		var obj = p.owner, button = p.buttonMode || p.hasDirectListeners("click");
		switch op {
			case 0:
				if (button && p.mouseEnabled) p.dispatchEventObject(rt.constructNative("flash.events.MouseEvent",["click",true,false]));
			case 1:
				var b = p.globalBounds(obj);
				return b == null ? null : SwfAvm2Geometry.rectangle(b.x,b.y,b.width,b.height);
			case 2:
				var flags = AS.toInt32(a[0]);
				if (p.ctx != null && (flags & 1) != 0) p.ctx.stageFocus = obj;
				if ((flags & 2) != 0) selected.resize(0);
				if ((flags & 16) != 0) selected.remove(obj);
				else if ((flags & 14) != 0 && !selected.contains(obj)) selected.push(obj);
			case 4: return button ? "Press" : null;
			case 6:
				var name = attr(p,"name");
				return name != null && name != "" ? name : p.displayText != null ? p.displayText.text : obj.get("name");
			case 7: return button ? 0x2b : p.displayText != null ? 0x2a : 0x0a;
			case 9:
				var state = p.mouseEnabled ? 0 : 1;
				if (selected.contains(obj)) state |= 2;
				if (p.ctx != null && p.ctx.stageFocus == obj) state |= 4;
				if (obj.get("visible") == false) state |= 0x8000;
				if (p.tabEnabled) state |= 0x100000;
				return state;
			case 10: return p.displayText == null ? null : p.displayText.text;
			case 11,12: return p.displayText == null ? null : op == 11 ? p.selectionEnd : p.selectionStart;
			case 13:
				var label = Std.downcast(a[0],SwfAvm2Record), b = p.globalBounds(obj);
				return b != null && label != null && !AS.truthy(attr(p,"noAutoLabeling")) &&
					label.gy < b.yMax && label.gy + label.gh > b.yMin && label.gx+label.gw <= b.xMin && b.xMin-label.gx-label.gw <= 20;
		}
		return null;
	}

	@:avm2Method("flash.accessibility.AccessibilityImplementation.accDoDefaultAction",0)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.accLocation",1)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.accSelect",2)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.getChildIDArray",3)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accDefaultAction",4)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accFocus",5)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accName",6)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accRole",7)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accSelection",8)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accState",9)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_accValue",10)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_selectionActiveIndex",11)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.get_selectionAnchorIndex",12)
	@:avm2Method("flash.accessibility.AccessibilityImplementation.isLabeledBy",13)
	public static function bind(rt:SwfAvm2Runtime,r:SwfAvm2Record,op:Int):SwfAvm2Function {
		var impl:SwfAvm2Accessibility = cast r;
		return new SwfAvm2Function(rt,null,null,a -> impl.query(rt,op,a));
	}
}
