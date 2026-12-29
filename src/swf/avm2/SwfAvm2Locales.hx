package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

private class LocaleParts {
	public var language:String;
	public var script = "";
	public var region = "";
	public var variant = "";
	public final keys:Map<String,String> = [];

	public function new(name:String) {
		var sections = name.split("@");
		var parts = StringTools.replace(sections[0], "_", "-").split("-");
		language = parts.shift().toLowerCase();
		if (parts.length > 0 && ~/^[a-zA-Z]{4}$/.match(parts[0])) {
			var s = parts.shift();
			script = s.charAt(0).toUpperCase() + s.substr(1).toLowerCase();
		}
		if (parts.length > 0 && ~/^([a-zA-Z]{2}|[0-9]{3})$/.match(parts[0])) region = parts.shift().toUpperCase();
		variant = parts.join("_");
		if (sections.length > 1) for (kv in sections[1].split(";")) {
			var i = kv.indexOf("=");
			if (i > 0) keys.set(StringTools.trim(kv.substr(0,i)).toLowerCase(), StringTools.trim(kv.substr(i+1)));
		}
	}

	public function effectiveScript():String {
		if (script != "" || language != "zh") return script;
		return switch (region) {
			case "TW", "HK", "MO": "Hant";
			case "CN", "SG": "Hans";
			default: "";
		}
	}

	public function score(other:LocaleParts, keyword:String):Int {
		if (language != other.language) return -1;
		var a = effectiveScript(), b = other.effectiveScript();
		if (a != "" && b != "" && a != b) return -1;
		return (a == b ? 8 : 0) + (region == other.region ? 4 : 0) + (variant == other.variant ? 2 : 0)
			+ (keys.get(keyword) == other.keys.get(keyword) ? 1 : 0);
	}
}

/** A deterministic subset of locale data. No dependency on the OS user profile. */
@:avm2Aliases("flash.globalization", "LastOperationStatus", "CollatorMode")
@:avm2String("flash.globalization.LocaleID.DEFAULT", "i-default")
@:avm2String("flash.globalization.CollatorMode.MATCHING", "matching")
@:avm2String("flash.globalization.CollatorMode.SORTING", "sorting")
@:avm2String("flash.globalization.LastOperationStatus.NO_ERROR", "noError")
@:avm2String("flash.globalization.LastOperationStatus.PARSE_ERROR", "parseError")
@:avm2String("flash.globalization.LastOperationStatus.ILLEGAL_ARGUMENT_ERROR", "illegalArgumentError")
@:avm2String("flash.globalization.LastOperationStatus.USING_DEFAULT_WARNING", "usingDefaultWarning")
@:avm2String("flash.globalization.LastOperationStatus.USING_FALLBACK_WARNING", "usingFallbackWarning")
class SwfAvm2Locales {
	static final supported = ["en-US", "en-GB", "zh-CN", "zh-TW", "ja-JP", "de-DE", "fr-FR", "es-ES", "tr-TR", "hi-IN"];

	static function strings(rt:SwfAvm2Runtime, items:Array<String>):SwfAvm2Vector {
		var vec = new SwfAvm2Vector(rt, "String", items.length);
		for (i => s in items) vec.setAt(i, s);
		return vec;
	}

	@:avm2Static("flash.globalization.DateTimeFormatter.getAvailableLocaleIDNames")
	@:avm2Static("flash.globalization.StringTools.getAvailableLocaleIDNames")
	@:avm2Static("flash.globalization.Collator.getAvailableLocaleIDNames")
	@:avm2Static("flash.globalization.NumberFormatter.getAvailableLocaleIDNames")
	@:avm2Static("flash.globalization.CurrencyFormatter.getAvailableLocaleIDNames")
	public static function names(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic return strings(rt, supported);

	static function preferred(want:LocaleParts, have:Array<LocaleParts>, keyword:String):Int {
		var best = -1, result = -1;
		for (i => option in have) {
			var score = want.score(option, keyword);
			if (score > best) {
				result = i;
				best = score;
			}
		}
		return result;
	}

	@:avm2Static("flash.globalization.LocaleID.determinePreferredLocales")
	public static function determine(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		var want = Std.downcast(a[0], SwfAvm2Vector), have = Std.downcast(a[1], SwfAvm2Vector);
		if (want == null || have == null) rt.throwAvmError("TypeError", "Expected locale name vectors", 2007);
		var keyword = a.length > 2 ? AS.toString(a[2]).toLowerCase() : "userinterface";
		var options = [for (s in have.items) new LocaleParts(AS.toString(s))];
		var results = [], used:Map<String,Bool> = [];
		var byLanguage:Map<String,Array<LocaleParts>> = [], indexes:Map<String,Array<Int>> = [];
		for (i => option in options) {
			var lang = option.language;
			if (!byLanguage.exists(lang)) { byLanguage.set(lang, []); indexes.set(lang, []); }
			byLanguage.get(lang).push(option);
			indexes.get(lang).push(i);
		}
		var budget = 1000000;
		for (s in want.items) {
			var choice = new LocaleParts(AS.toString(s));
			var group = byLanguage.get(choice.language);
			if (group == null) continue;
			budget -= group.length;
			if (budget < 0) rt.throwAvmError("RangeError", "Locale comparison limit", 2006);
			var id = preferred(choice, group, keyword);
			if (id < 0) continue;
			var name = AS.toString(have.getAt(indexes.get(choice.language)[id]));
			if (!used.exists(name)) { used.set(name, true); results.push(name); }
		}
		return strings(rt, results);
	}

	public static function base(type:String, args:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes([type, "flash.globalization." + type]);
		var requested = args.length == 0 ? "i-default" : AS.toString(args[0]);
		var name = requested == "i-default" ? "en-US" : requested;
		var parts = new LocaleParts(name);
		var index = preferred(parts, [for (s in supported) new LocaleParts(s)], "");
		var actual = supported[index < 0 ? 0 : index];
		r.values.set("requestedLocaleIDName", requested);
		r.values.set("actualLocaleIDName", actual);
		r.values.set("lastOperationStatus", index < 0 ? "usingDefaultWarning" :
			actual.toLowerCase() != StringTools.replace(name, "_", "-").toLowerCase() ? "usingFallbackWarning" : "noError");
		return r;
	}

	@:avm2Factory("flash.globalization.LocaleID")
	public static function locale(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["LocaleID", "flash.globalization.LocaleID"]);
		r.values.set("name", a.length > 0 ? AS.toString(a[0]) : "i-default");
		r.values.set("lastOperationStatus", "noError");
		return r;
	}

	@:avm2Method("flash.globalization.LocaleID.getLanguage", 0)
	@:avm2Method("flash.globalization.LocaleID.getScript", 1)
	@:avm2Method("flash.globalization.LocaleID.getRegion", 2)
	@:avm2Method("flash.globalization.LocaleID.getVariant", 3)
	@:avm2Method("flash.globalization.LocaleID.getKeysAndValues", 4)
	@:avm2Method("flash.globalization.LocaleID.isRightToLeft", 5)
	public static function component(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		var name = AS.toString(r.values.get("name"));
		var p = new LocaleParts(name == "i-default" ? "en-US" : name);
		return new SwfAvm2Function(rt, null, null, function(_):Dynamic {
			switch (op) {
				case 0: return p.language;
				case 1: return p.script;
				case 2: return p.region;
				case 3: return p.variant;
				case 4:
					var keys = new SwfAvm2Record();
					for (k => v in p.keys) keys.values.set(k,v);
					return keys;
				default:
					return p.script == "" ? ["ar","he","fa","ur","yi","ps","dv","ug","sd"].contains(p.language)
						: ["Arab","Hebr","Syrc","Thaa","Nkoo","Adlm"].contains(p.script);
			}
		});
	}

	@:avm2Factory("flash.globalization.StringTools")
	public static function stringTools(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return base("StringTools", a);

	static function changeCase(s:String, upper:Bool, turkish:Bool):String {
		if (turkish) s = upper ? s.split("i").join("İ").split("ı").join("I") : s.split("I").join("ı").split("İ").join("i");
		return upper ? s.split("ß").join("SS").toUpperCase() : s.toLowerCase();
	}

	@:avm2Method("flash.globalization.StringTools.toLowerCase", 0)
	@:avm2Method("flash.globalization.StringTools.toUpperCase", 1)
	public static function caseMethod(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, a -> changeCase(AS.toString(a[0]), op == 1, r.values.get("actualLocaleIDName") == "tr-TR"));
	}

	@:avm2Factory("flash.globalization.Collator")
	public static function collator(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = base("Collator", a), matching = a.length > 1 && a[1] == "matching";
		for (k in ["ignoreCase", "ignoreCharacterWidth", "ignoreKanaType"]) r.values.set(k, matching);
		for (k in ["ignoreDiacritics", "ignoreSymbols", "numericComparison"]) r.values.set(k, false);
		return r;
	}

	static function normalize(r:SwfAvm2Record, s:String):String {
		var m = r.values, width = AS.truthy(m.get("ignoreCharacterWidth")), kana = AS.truthy(m.get("ignoreKanaType"));
		var accents = AS.truthy(m.get("ignoreDiacritics")), symbols = AS.truthy(m.get("ignoreSymbols"));
		var out = new StringBuf();
		for (i in 0...s.length) {
			var c = s.charCodeAt(i);
			if (width && c >= 0xff01 && c <= 0xff5e) c -= 0xfee0;
			if (kana && c >= 0x30a1 && c <= 0x30f6) c -= 0x60;
			if (symbols && (c <= 0x2f || (c >= 58 && c <= 64) || (c >= 91 && c <= 96) || (c >= 123 && c <= 126))) continue;
			if (accents) {
				if (c >= 0x300 && c < 0x370) continue;
				var idx = "ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖÙÚÛÜÝàáâãäåçèéêëìíîïñòóôõöùúûüýÿ".indexOf(String.fromCharCode(c));
				if (idx >= 0) c = "AAAAAACEEEEIIIINOOOOOUUUUYaaaaaaceeeeiiiinooooouuuuyy".charCodeAt(idx);
			}
			out.addChar(c);
		}
		return AS.truthy(m.get("ignoreCase")) ? changeCase(out.toString(), false, m.get("actualLocaleIDName") == "tr-TR") : out.toString();
	}

	static inline function digit(s:String, i:Int):Bool return i < s.length && s.charCodeAt(i) >= 48 && s.charCodeAt(i) <= 57;

	static function compare(a:String, b:String, numeric:Bool):Int {
		var i = 0, j = 0;
		while (i < a.length && j < b.length) {
			if (numeric && digit(a,i) && digit(b,j)) {
				while (a.charAt(i) == "0") i++;
				while (b.charAt(j) == "0") j++;
				var start = i, other = j;
				while (digit(a,i)) i++;
				while (digit(b,j)) j++;
				if (i-start != j-other) return i-start < j-other ? -1 : 1;
				var x = a.substring(start,i), y = b.substring(other,j);
				if (x != y) return x < y ? -1 : 1;
			} else {
				var x = a.charCodeAt(i++), y = b.charCodeAt(j++);
				if (x != y) return x < y ? -1 : 1;
			}
		}
		return i < a.length ? 1 : j < b.length ? -1 : 0;
	}

	@:avm2Method("flash.globalization.Collator.compare", 0)
	@:avm2Method("flash.globalization.Collator.equals", 1)
	public static function comparison(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, function(a):Dynamic {
			var result = compare(normalize(r, AS.toString(a[0])), normalize(r, AS.toString(a[1])), AS.truthy(r.values.get("numericComparison")));
			if (op == 1) return result == 0;
			return result;
		});
	}
}
