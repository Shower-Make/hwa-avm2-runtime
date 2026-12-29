package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;

/** Flash package functions. The generated factories preserve the global:name snapshot identifiers. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2Globals {
	static inline function firstString(a:Array<Dynamic>):String
		return a == null || a.length == 0 ? "" : AS.toString(a[0]);

	@:avm2Function("flash.utils.getTimer")
	public static function getTimer(rt:SwfAvm2Runtime, _:Array<Dynamic>):Int
		return Std.int(rt.logicalTick * (1000.0 / 60.0));

	@:avm2Function("flash.utils.escapeMultiByte", 1)
	public static function escapeMultiByte(_:SwfAvm2Runtime, args:Array<Dynamic>):String
		return AS.multiByte(firstString(args), false);

	@:avm2Function("flash.utils.unescapeMultiByte", 1)
	public static function unescapeMultiByte(_:SwfAvm2Runtime, args:Array<Dynamic>):String
		return AS.multiByte(firstString(args), true);

	@:avm2Function("flash.utils.getDefinitionByName")
	public static function getDefinitionByName(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic
		return rt.definitionByName(firstString(args));

	@:avm2Function("flash.utils.getQualifiedClassName")
	public static function getQualifiedClassName(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var v = args == null || args.length == 0 ? null : args[0];
		if (v == null || SwfAvm2Undefined.is(v))
			return "null";
		if (Std.isOfType(v, SwfAvm2Object))
			return SwfAvm2Runtime.formatAs3QName((cast v : SwfAvm2Object).className);
		if (Std.isOfType(v, SwfAvm2Class))
			return SwfAvm2Runtime.formatAs3QName((cast v : SwfAvm2Class).className);
		if (Std.isOfType(v, SwfAvm2Asset))
			return SwfAvm2Runtime.formatAs3QName((cast v : SwfAvm2Asset).className);
		if (Std.isOfType(v, SwfAvm2Vector))
			return '__AS3__.vec::Vector.<${SwfAvm2Runtime.formatAs3QName((cast v : SwfAvm2Vector).elementTypeName)}>';
		if (Std.isOfType(v, SwfAvm2VectorType))
			return '__AS3__.vec::Vector.<${SwfAvm2Runtime.formatAs3QName((cast v : SwfAvm2VectorType).elementTypeName)}>';
		if (Std.isOfType(v, SwfAvm2Dictionary))
			return "flash.utils::Dictionary";
		if (Std.isOfType(v, SwfAvm2ByteArray))
			return "flash.utils::ByteArray";
		if (Std.isOfType(v, SwfAvm2RegExp))
			return "RegExp";
		if (Std.isOfType(v, SwfAvm2Date))
			return "Date";
		if (Std.isOfType(v, SwfAvm2Function))
			return "builtin.as$0::MethodClosure";
		if (Std.isOfType(v, Array))
			return "Array";
		if (Std.isOfType(v, String))
			return "String";
		if (Std.isOfType(v, Bool))
			return "Boolean";
		if (Std.isOfType(v, Int))
			return "int";
		if (Std.isOfType(v, Float))
			return "Number";
		if (Std.isOfType(v, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast v;
			if (rec.hasRawValues() && rec.rawValues().exists("__errorClass"))
				return Std.string(rec.rawValues().get("__errorClass"));
			var tagged = rec.primaryQualifiedTypeName();
			if (tagged != null)
				return SwfAvm2Runtime.formatAs3QName(tagged);
		}
		return "Object";
	}

	@:avm2Function("flash.utils.getQualifiedSuperclassName")
	public static function getQualifiedSuperclassName(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var v = args == null || args.length == 0 ? null : args[0];
		if (v == null || SwfAvm2Undefined.is(v))
			return null;
		if (Std.isOfType(v, SwfAvm2Object)) {
			var ci = (cast v : SwfAvm2Object).classInfo;
			return ci != null && ci.superName != null ? SwfAvm2Runtime.formatAs3QName(ci.superName) : "Object";
		}
		if (Std.isOfType(v, SwfAvm2Class)) {
			var ci = (cast v : SwfAvm2Class).classInfo;
			return ci != null && ci.superName != null ? SwfAvm2Runtime.formatAs3QName(ci.superName) : "Object";
		}
		return "Object";
	}

	@:avm2Function("flash.utils.describeType")
	public static function describeType(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		return SwfAvm2Xml.describeObject(rt, args != null && args.length > 0 ? args[0] : null);
	}

	@:avm2Function("flash.utils.setTimeout")
	public static function setTimeout(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic
		return schedule(rt, args, false);

	@:avm2Function("flash.utils.setInterval")
	public static function setInterval(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic
		return schedule(rt, args, true);

	static function schedule(rt:SwfAvm2Runtime, args:Array<Dynamic>, isRepeat:Bool):Dynamic {
		if (rt.uiContext == null || args == null || args.length < 2)
			return 0;
		var fn = Std.downcast(args[0], SwfAvm2Function);
		if (fn == null)
			return 0;
		var delay = AS.toNumber(args[1]);
		var rest = args.length > 2 ? args.slice(2) : [];
		return rt.uiContext.registerTimer(delay, isRepeat, 0, fn, rest, null);
	}

	@:avm2Function("flash.utils.clearInterval")
	@:avm2Function("flash.utils.clearTimeout")
	public static function clearTimeout(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		if (rt.uiContext != null && args != null && args.length > 0)
			rt.uiContext.cancelTimer(AS.toInt32(args[0]));
		return null;
	}

	@:avm2Function("flash.net.registerClassAlias")
	public static function registerClassAlias(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var cls = Std.downcast(args[1], SwfAvm2Class);
		if (args[0] == null || cls == null) rt.throwAvmError("TypeError", "Expected alias and class", 2007);
		var alias = AS.toString(args[0]);
		if (alias == "") rt.throwAvmError("ArgumentError", "Empty alias", 2004);
		rt.amfAliases.remove(rt.aliasForClass(cls.className));
		rt.amfAliases.set(alias, cls.className);
		return null;
	}

	@:avm2Function("flash.net.getClassByAlias")
	public static function getClassByAlias(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var name = rt.amfAliases.get(AS.toString(args[0]));
		var cls = name == null ? null : rt.resolveClassOrAsset(name);
		if (cls == null) rt.throwAvmError("ReferenceError", "Unknown class alias", 1014);
		return cls;
	}

	@:avm2Function("flash.net.navigateToURL")
	public static function navigateToURL(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		return null;
	}

	@:avm2Function("flash.system.fscommand")
	public static function fscommand(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		#if sys
		if (rt.uiContext != null && args != null && args.length > 0 && args[0] != null) {
			var cmd = StringTools.trim(AS.toString(args[0])).toLowerCase();
			if (cmd == "quit")
				rt.playback.requestExit(0);
		}
		#end
		return null;
	}

	@:avm2Function("flash.crypto.generateRandomBytes", 1)
	public static function generateRandomBytes(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2ByteArray {
		var count = args != null && args.length > 0 ? AS.toInt32(args[0]) : 0;
		if (count < 1 || count > 1024)
			rt.throwAvmError("ArgumentError", "generateRandomBytes requires 1..1024 bytes", 2004);
		var ba = new SwfAvm2ByteArray(rt);
		for (_ in 0...count)
			ba.writeByte(Std.int(rt.nextRandom() * 256.0) & 0xFF);
		ba.position = 0;
		return ba;
	}

	@:avm2Function("flash.debugger.enterDebugger")
	public static function enterDebugger(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Function("flash.media.avSendToURL", 1)
	public static function avSendToURL(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic
		return SwfAvm2Http.send(rt, args);

	@:avm2Function("flash.media.scanHardware")
	public static function scanHardware(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Function("flash.profiler.profile", 1)
	public static function profilerProfile(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Function("flash.profiler.showRedrawRegions")
	public static function showRedrawRegions(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Static("flash.net.SharedObject.getLocal")
	public static function getLocal(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		if (rt == null) return new SwfAvm2Record();
		return SwfAvm2UiPeer.getSharedObject(rt, a == null || a.length == 0 ? "default" : AS.toString(a[0]));
	}

	@:avm2Static("flash.media.SoundMixer.stopAll")
	public static function stopAll(rt:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic {
		if (rt != null && rt.uiContext != null && rt.uiContext.capabilities.media != null)
			rt.uiContext.capabilities.media.stopAllSounds();
		else if (rt != null && rt.uiContext != null && rt.uiContext.onStopAllSounds != null)
			rt.uiContext.onStopAllSounds();
		return null;
	}

	@:avm2Static("flash.text.Font.enumerateFonts")
	public static function enumerateFonts(rt:SwfAvm2Runtime, _:Array<Dynamic>):Array<Dynamic> {
		var list:Array<Dynamic> = [];
		if (rt != null) for (font in rt.registeredFonts) list.push(font);
		if (list.length == 0) {
			var f = new SwfAvm2Record();
			f.tagTypes(["Font", "flash.text.Font"]);
			f.values.set("fontName", "SimHei");
			f.values.set("fontStyle", "regular");
			f.values.set("fontType", "embedded");
			f.values.set("hasGlyphs",SwfAvm2FontTools.glyphs(rt,null));
			list.push(f);
		}
		return list;
	}

	@:avm2Static("flash.text.Font.registerFont")
	public static function registerFont(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		if (rt != null && a != null && a.length > 0 && a[0] != null) rt.registerFontClass(a[0]);
		return null;
	}

	// Existing placeholders. No cursor backend is connected here.
	@:avm2Static("flash.ui.Mouse.show")
	@:avm2Static("flash.ui.Mouse.hide")
	public static function mouseVisibility(rt:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic {
		return null;
	}

	@:avm2Static("flash.system.System.gc")
	public static function gc(rt:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic {
		if (rt != null) rt.collectGarbage();
		return null;
	}
}
