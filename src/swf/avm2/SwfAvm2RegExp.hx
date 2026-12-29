package swf.avm2;

/**
 * Sandboxed, rollback-safe ActionScript 3 `RegExp` runtime object.
 * Supports `/pattern/gimxs` flags, stateful `lastIndex`, `test()`, `exec()`,
 * and powers full regex `String.replace`, `String.match`, `String.search`, and `String.split`.
 */
class SwfAvm2RegExp {
	public final source:String;
	public final flags:String;
	public final global:Bool;
	public final ignoreCase:Bool;
	public final multiline:Bool;
	public final dotall:Bool;
	public final extended:Bool;
	public var lastIndex:Int = 0;
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	final ereg:Null<EReg>;
	final groupCount:Int;

	public function new(pattern:String = "", flagsStr:String = "") {
		this.source = pattern == null ? "" : pattern;
		var g = false, ic = false, m = false, s = false, x = false;
		if (flagsStr != null) {
			for (i in 0...flagsStr.length) {
				switch (flagsStr.charAt(i)) {
					case "g": g = true;
					case "i": ic = true;
					case "m": m = true;
					case "s": s = true;
					case "x": x = true;
					default:
				}
			}
		}
		this.global = g;
		this.ignoreCase = ic;
		this.multiline = m;
		this.dotall = s;
		this.extended = x;

		var canon = (g ? "g" : "") + (ic ? "i" : "") + (m ? "m" : "") + (s ? "s" : "") + (x ? "x" : "");
		this.flags = canon;

		var hxFlags = (ic ? "i" : "") + (m ? "m" : "") + (s ? "s" : "");
		var effectiveSrc = x ? stripExtendedWhitespace(this.source) : this.source;
		this.groupCount = countCapturingGroups(effectiveSrc);
		var compiled:Null<EReg> = null;
		try {
			compiled = new EReg(effectiveSrc, hxFlags);
		} catch (_:Dynamic) {
			compiled = null;
		}
		this.ereg = compiled;
	}

	static function stripExtendedWhitespace(src:String):String {
		var buf = new StringBuf();
		var inClass = false;
		var i = 0;
		while (i < src.length) {
			var ch = src.charAt(i);
			if (ch == "\\" && i + 1 < src.length) {
				buf.add(ch);
				buf.add(src.charAt(i + 1));
				i += 2;
				continue;
			}
			if (ch == "[")
				inClass = true;
			else if (ch == "]")
				inClass = false;
			if (!inClass && (ch == " " || ch == "\t" || ch == "\r" || ch == "\n")) {
				i++;
				continue;
			}
			buf.add(ch);
			i++;
		}
		return buf.toString();
	}

	static function countCapturingGroups(src:String):Int {
		var count = 0;
		var inClass = false;
		var i = 0;
		while (i < src.length) {
			var ch = src.charAt(i);
			if (ch == "\\" && i + 1 < src.length) {
				i += 2;
				continue;
			}
			if (ch == "[")
				inClass = true;
			else if (ch == "]")
				inClass = false;
			else if (!inClass && ch == "(") {
				if (!(i + 1 < src.length && src.charAt(i + 1) == "?"))
					count++;
			}
			i++;
		}
		return count;
	}

	public function execRaw(str:String, ?overrideStart:Int):Null<{index:Int, len:Int, groups:Array<Dynamic>}> {
		if (ereg == null || str == null)
			return null;
		var start = overrideStart != null ? overrideStart : (global ? lastIndex : 0);
		if (start < 0 || start > str.length) {
			if (global && overrideStart == null)
				lastIndex = 0;
			return null;
		}
		if (!ereg.matchSub(str, start)) {
			if (global && overrideStart == null)
				lastIndex = 0;
			return null;
		}
		var pos = ereg.matchedPos();
		if (global && overrideStart == null)
			lastIndex = pos.pos + pos.len;
		var groups:Array<Dynamic> = [ereg.matched(0)];
		for (g in 1...groupCount + 1) {
			var mv:Null<String> = null;
			try {
				mv = ereg.matched(g);
			} catch (_:Dynamic) {
				mv = null;
			}
			groups.push(mv == null ? SwfAvm2Undefined.VALUE : mv);
		}
		return {index: pos.pos, len: pos.len, groups: groups};
	}

	/** AS3 `re.exec(str)`: returns an Array (or null) containing `[fullMatch, group1, ...]`. */
	public function exec(str:String):Dynamic {
		var m = execRaw(str);
		if (m == null)
			return null;
		return m.groups;
	}

	public function test(str:String):Bool {
		return execRaw(str) != null;
	}

	public function getProperty(runtime:SwfAvm2Runtime, prop:String):Dynamic {
		return switch (prop) {
			case "source": source;
			case "global": global;
			case "ignoreCase": ignoreCase;
			case "multiline": multiline;
			case "dotall": dotall;
			case "extended": extended;
			case "lastIndex": lastIndex;
			case "test":
				new SwfAvm2Function(runtime, null, null, args -> test(args != null && args.length > 0 ? SwfAvm2Builtins.toString(args[0]) : "undefined"));
			case "exec":
				new SwfAvm2Function(runtime, null, null, args -> exec(args != null && args.length > 0 ? SwfAvm2Builtins.toString(args[0]) : "undefined"));
			case "toString":
				new SwfAvm2Function(runtime, null, null, _ -> '/$source/$flags');
			default:
				SwfAvm2Undefined.VALUE;
		};
	}

	public function setProperty(prop:String, value:Dynamic):Bool {
		if (prop == "lastIndex") {
			lastIndex = SwfAvm2Builtins.toInt32(value);
			return true;
		}
		return false;
	}
}
