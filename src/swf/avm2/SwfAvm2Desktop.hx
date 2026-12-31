package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

private typedef ClipEntry = {
	var value:Dynamic;
	var handler:Null<SwfAvm2Function>;
	var serializable:Bool;
	var resolving:Bool;
}

/** Per-runtime clipboard and explicit host bridge. No OS clipboard or script evaluation. */
@:avm2Aliases("flash.external", "ExternalInterface")
@:avm2Aliases("flash.desktop", "ClipboardFormats", "ClipboardTransferMode")
@:avm2String("flash.desktop.ClipboardFormats.TEXT_FORMAT", "air:text")
@:avm2String("flash.desktop.ClipboardFormats.HTML_FORMAT", "air:html")
@:avm2String("flash.desktop.ClipboardFormats.RICH_TEXT_FORMAT", "air:rtf")
@:avm2String("flash.desktop.ClipboardFormats.BITMAP_FORMAT", "air:bitmap")
@:avm2String("flash.desktop.ClipboardFormats.URL_FORMAT", "air:url")
@:avm2String("flash.desktop.ClipboardTransferMode.CLONE_ONLY", "cloneOnly")
@:avm2String("flash.desktop.ClipboardTransferMode.CLONE_PREFERRED", "clonePreferred")
@:avm2String("flash.desktop.ClipboardTransferMode.ORIGINAL_ONLY", "originalOnly")
@:avm2String("flash.desktop.ClipboardTransferMode.ORIGINAL_PREFERRED", "originalPreferred")
class SwfAvm2Desktop {
	public var externalCall:Null<(String, Array<Dynamic>)->Dynamic>;
	/** AIR NativeApplication singleton owned by this runtime, when requested. */
	public var nativeApplication:Null<SwfAvm2Object>;
	final callbacks:Map<String, SwfAvm2Function> = [];
	var clipboard:Null<ClipboardRecord>;

	public function new() {}

	public function dispose():Void {
		callbacks.clear();
		externalCall = null;
		nativeApplication = null;
		if (clipboard != null) clipboard.clear();
		clipboard = null;
	}

	public function traceGcRoots(enqueue:Dynamic->Void):Void {
		for (fn in callbacks) enqueue(fn);
		if (clipboard != null) enqueue(clipboard);
		if (nativeApplication != null) enqueue(nativeApplication);
	}

	public function invokeCallback(name:String, args:Array<Dynamic>):Dynamic {
		var fn = callbacks.get(name);
		return fn == null ? null : fn.call(args);
	}

	@:avm2Getter("flash.external.ExternalInterface.available")
	public static function available(rt:SwfAvm2Runtime):Bool {
		return rt != null && (rt.desktop.externalCall != null ||
			(rt.host != null && Reflect.hasField(rt.host, "externalCall")));
	}

	@:avm2Static("flash.external.ExternalInterface.addCallback")
	public static function register(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var name = AS.toString(args[0]);
		if (args[1] == null) rt.desktop.callbacks.remove(name);
		else {
			var fn = Std.downcast(args[1], SwfAvm2Function);
			if (fn == null) rt.throwAvmError("TypeError", "Expected a callback function", 1034);
			rt.desktop.callbacks.set(name, fn);
		}
		return null;
	}

	@:avm2Static("flash.external.ExternalInterface.call")
	public static function call(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		if (args.length == 0 || !available(rt)) return null;
		var name = AS.toString(args[0]), values = args.slice(1);
		if (rt.desktop.externalCall != null) return rt.desktop.externalCall(name, values);
		return Reflect.callMethod(rt.host, Reflect.field(rt.host, "externalCall"), [name, values]);
	}

	@:avm2Value("flash.desktop.Clipboard.generalClipboard")
	public static function general(rt:SwfAvm2Runtime):SwfAvm2Record {
		if (rt.desktop.clipboard == null) rt.desktop.clipboard = cast rt.constructNative("flash.desktop.Clipboard", []);
		return rt.desktop.clipboard;
	}

	@:avm2Static("flash.system.System.setClipboard")
	public static function setText(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var clip:ClipboardRecord = cast general(rt);
		clip.clear();
		clip.put("air:text", AS.toString(args[0]), null, true);
		return null;
	}

	@:avm2Factory("flash.desktop.Clipboard")
	public static function create(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		return new ClipboardRecord();
	}

	@:avm2Method("flash.desktop.Clipboard.clear", 0)
	@:avm2Method("flash.desktop.Clipboard.clearData", 1)
	@:avm2Method("flash.desktop.Clipboard.hasFormat", 2)
	@:avm2Method("flash.desktop.Clipboard.setData", 3)
	@:avm2Method("flash.desktop.Clipboard.setDataHandler", 4)
	@:avm2Method("flash.desktop.Clipboard.getData", 5)
	public static function bind(rt:SwfAvm2Runtime, rec:SwfAvm2Record, op:Int):SwfAvm2Function {
		var clip:ClipboardRecord = cast rec;
		return new SwfAvm2Function(rt, null, null, function(a):Dynamic {
			if (op == 0) { clip.clear(); return null; }
			if (a.length == 0 || a[0] == null) rt.throwAvmError("TypeError", "Expected clipboard format", 2007);
			var format = AS.toString(a[0]);
			switch (op) {
				case 1: clip.remove(format); return null;
				case 2: return clip.entries.exists(format);
				case 3, 4:
					var handler = op == 4 ? Std.downcast(a[1], SwfAvm2Function) : null;
					if (a[1] == null || (op == 4 && handler == null)) return false;
					clip.put(format, op == 3 ? a[1] : null, handler, a.length < 3 || AS.truthy(a[2]));
					return true;
				default: return clip.fetch(rt, format, a.length > 1 ? AS.toString(a[1]) : "originalPreferred");
			}
		});
	}
}

private class ClipboardRecord extends SwfAvm2Record {
	public final entries:Map<String, ClipEntry> = [];
	final formats:Array<String> = [];
	public function new() {
		super();
		tagTypes(["Clipboard", "flash.desktop.Clipboard"]);
		read = key -> key == "formats" ? formats.copy() : null;
	}

	public function clear():Void {
		formats.resize(0);
		entries.clear();
	}

	public function remove(format:String):Void {
		var index = formats.indexOf(format);
		if (index < 0) return;
		formats.splice(index, 1);
		entries.remove(format);
	}

	public function put(format:String, value:Dynamic, fn:SwfAvm2Function, serializable:Bool):Void {
		if (!entries.exists(format)) formats.push(format);
		entries.set(format, {value:value, handler:fn, serializable:serializable, resolving:false});
	}

	override public function traceContents(enqueue:Dynamic->Void):Void {
		for (item in entries) enqueue(item.handler == null ? item.value : item.handler);
	}

	public function fetch(rt:SwfAvm2Runtime, format:String, mode:String):Dynamic {
		var item = entries.get(format);
		if (item == null || item.resolving) return null;
		if (!item.serializable && mode == "cloneOnly") return null;
		if (item.handler != null) {
			item.resolving = true;
			try item.value = item.handler.call([]) catch (e:Dynamic) {
				item.resolving = false;
				throw e;
			}
			item.resolving = false;
			item.handler = null;
		}
		if (item.serializable && (mode == "cloneOnly" || mode == "clonePreferred")) {
			var ba = new SwfAvm2ByteArray(rt);
			SwfAvm2Amf.writeObject(ba, item.value);
			ba.position = 0;
			return SwfAvm2Amf.readObject(ba);
		}
		return item.value;
	}
}
