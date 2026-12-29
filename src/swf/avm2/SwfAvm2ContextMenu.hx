package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** The menu model is independent of any native window system. */
class SwfAvm2ContextMenu {
	static final builtins = ["forwardAndBack", "loop", "play", "print", "quality", "rewind", "save", "zoom"];
	static final clipboard = ["clear", "copy", "cut", "paste", "selectAll"];

	static function flags(name:String, options:Array<String>, initial:Bool):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes([name, "flash.ui." + name]);
		for (key in options) r.values.set(key, initial);
		return r;
	}

	@:avm2Factory("flash.ui.ContextMenuBuiltInItems")
	public static function builtInItems(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		return flags("ContextMenuBuiltInItems", builtins, true);
	}

	@:avm2Factory("flash.ui.ContextMenuClipboardItems")
	public static function clipboardItems(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		return flags("ContextMenuClipboardItems", clipboard, false);
	}

	static function copyFlags(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Record {
		if (r == null) return null;
		var copy:SwfAvm2Record = rt.constructNative(r.primaryQualifiedTypeName(), []);
		for (key in (r.matchesTaggedType("ContextMenuBuiltInItems") ? builtins : clipboard))
			copy.values.set(key, r.values.get(key));
		return copy;
	}

	@:avm2Method("flash.ui.ContextMenuBuiltInItems.clone")
	@:avm2Method("flash.ui.ContextMenuClipboardItems.clone")
	public static function cloneFlags(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, _ -> copyFlags(rt, r));
	}

	static function copyItem(item:SwfAvm2Object):Dynamic {
		return item.runtime.constructNative("flash.ui.ContextMenuItem",
			[for (key in ["caption", "separatorBefore", "enabled", "visible"]) item.get(key)]);
	}

	@:avm2Peer("flash.ui.ContextMenuItem", "PK_DISPATCHER")
	public static function item(peer:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = peer.owner;
		obj.setDynPropBoxed("caption", a.length > 0 ? AS.toString(a[0]) : "");
		obj.setDynPropBoxed("separatorBefore", a.length > 1 && AS.truthy(a[1]));
		obj.setDynPropBoxed("enabled", a.length < 3 || AS.truthy(a[2]));
		obj.setDynPropBoxed("visible", a.length < 4 || AS.truthy(a[3]));
		obj.setDynPropBoxed("clone", new SwfAvm2Function(obj.runtime, obj, null, _ -> copyItem(obj)));
	}

	@:avm2Peer("flash.ui.ContextMenu", "PK_DISPATCHER")
	public static function menu(peer:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = peer.owner, rt = obj.runtime;
		obj.setDynPropBoxed("customItems", []);
		obj.setDynPropBoxed("builtInItems", rt.constructNative("flash.ui.ContextMenuBuiltInItems", []));
		obj.setDynPropBoxed("clipboardItems", rt.constructNative("flash.ui.ContextMenuClipboardItems", []));
		obj.setDynPropBoxed("clipboardMenu", false);
		obj.setDynPropBoxed("link", null);
		obj.setDynPropBoxed("hideBuiltInItems", new SwfAvm2Function(rt, obj, null, _ -> {
			var flags = Std.downcast(obj.get("builtInItems"), SwfAvm2Record);
			if (flags != null) for (key in builtins) flags.values.set(key, false);
			return null;
		}));
		obj.setDynPropBoxed("clone", new SwfAvm2Function(rt, obj, null, _ -> {
			var copy:SwfAvm2Object = rt.constructNative("flash.ui.ContextMenu", []);
			for (key in ["builtInItems", "clipboardItems"]) copy.set(key, copyFlags(rt, Std.downcast(obj.get(key), SwfAvm2Record)));
			for (key in ["clipboardMenu", "link"]) copy.set(key, obj.get(key));
			var items:Array<Dynamic> = obj.get("customItems");
			copy.set("customItems", items == null ? null : [for (item in items)
				if (Std.isOfType(item, SwfAvm2Object) && (cast item:SwfAvm2Object).className == "flash.ui.ContextMenuItem")
					copyItem(item) else item]);
			return copy;
		}));
	}
}
