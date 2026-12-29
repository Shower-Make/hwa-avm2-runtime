package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** VM lifecycle requests affect this runtime's scheduler only. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2Playback {
	public var paused(default,null) = false;
	public var exitCode(default,null):Null<Int>;
	public var onExit:Null<Int->Void>;

	public function new() {}

	public function requestExit(code:Int) {
		if (exitCode != null) return;
		exitCode = code;
		paused = true;
		if (onExit != null) onExit(code);
	}

	@:avm2Static("flash.system.System.pause")
	public static function pause(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.playback.paused = true;
		return null;
	}

	@:avm2Static("flash.system.System.resume")
	public static function resume(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		if (rt.playback.exitCode == null) rt.playback.paused = false;
		return null;
	}

	@:avm2Static("flash.system.System.exit")
	public static function exit(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.playback.requestExit(a.length == 0 ? 0 : AS.toInt32(a[0]));
		return null;
	}

	@:avm2Static("flash.system.System.pauseForGCIfCollectionImminent")
	public static function maybeCollect(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var threshold = a.length == 0 ? 0.75 : AS.toNumber(a[0]);
		if (rt.allocsSinceGc >= 512*Math.max(0.,Math.min(1.,threshold))) rt.collectGarbage();
		return null;
	}

	@:avm2Static("flash.system.System.disposeXML")
	public static function disposeXML(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var x = Std.downcast(a[0],SwfAvm2Xml);
		if (x == null || x.node == null) return null;
		if (x.attrName != null) x.node.remove(x.attrName);
		else {
			if (x.node.parent != null) x.node.parent.removeChild(x.node);
			if (x.node.nodeType == Xml.Element || x.node.nodeType == Xml.Document)
				for (child in [for (c in x.node) c]) x.node.removeChild(child);
		}
		return null;
	}
}
