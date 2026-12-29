package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

private typedef ParsedNumber = {value:Float, start:Int, end:Int, currency:String};

@:access(swf.avm2.SwfAvm2Builtins)
class SwfAvm2NumberFormats {
	static function configure(a:Array<Dynamic>, money:Bool):SwfAvm2Record {
		var r = SwfAvm2Locales.base(money ? "CurrencyFormatter" : "NumberFormatter", a);
		var m = r.values, locale:String = m.get("actualLocaleIDName");
		var comma = ["fr-FR","de-DE","es-ES","tr-TR"].contains(locale);
		m.set("decimalSeparator", comma ? "," : ".");
		m.set("groupingSeparator", locale == "fr-FR" ? "\u202f" : comma ? "." : ",");
		m.set("groupingPattern", locale == "hi-IN" ? "3;2;*" : "3;*");
		m.set("useGrouping", true);
		m.set("digitsType", 48);
		m.set("fractionalDigits", money && locale == "ja-JP" ? 0 : 2);
		m.set("trailingZeros", true);
		m.set("leadingZero", true);
		m.set("negativeSymbol", "-");
		if (!money) m.set("negativeNumberFormat", 1);
		else {
			var currency = switch (locale) {
				case "zh-CN": ["CNY", "¥"];
				case "zh-TW": ["TWD", "NT$"];
				case "ja-JP": ["JPY", "¥"];
				case "en-GB": ["GBP", "£"];
				case "tr-TR": ["TRY", "₺"];
				case "hi-IN": ["INR", "₹"];
				case "de-DE", "es-ES", "fr-FR": ["EUR", "€"];
				default: ["USD", "$"];
			};
			m.set("currencyISOCode", currency[0]);
			m.set("currencySymbol", currency[1]);
			m.set("positiveCurrencyFormat", comma ? 3 : 0);
			m.set("negativeCurrencyFormat", comma ? 8 : 1);
		}
		r.write = (key, value) -> {
			var invalid = switch (key) {
				case "fractionalDigits": AS.toInt32(value) < 0 || AS.toInt32(value) > 20;
				case "groupingPattern": !~/^[1-9](;[1-9])*(;\*)?$/.match(AS.toString(value));
				case "negativeNumberFormat": AS.toUInt(value) > 4;
				case "positiveCurrencyFormat": AS.toUInt(value) > 3;
				case "negativeCurrencyFormat": AS.toUInt(value) > 15;
				case "digitsType": AS.toUInt(value) > 65526;
				case "decimalSeparator", "groupingSeparator", "negativeSymbol": value == null || AS.toString(value).length != 1;
				default: false;
			};
			m.set("lastOperationStatus", invalid ? "illegalArgumentError" : "noError");
			return invalid;
		};
		return r;
	}

	@:avm2Factory("flash.globalization.NumberFormatter")
	public static function number(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return configure(a, false);

	@:avm2Factory("flash.globalization.CurrencyFormatter")
	public static function money(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record return configure(a, true);

	@:avm2Factory("flash.globalization.NumberParseResult")
	public static function result(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["NumberParseResult","flash.globalization.NumberParseResult"]);
		r.values.set("value", a.length > 0 ? AS.toNumber(a[0]) : Math.NaN);
		r.values.set("startIndex", a.length > 1 ? AS.toInt32(a[1]) : 0x7fffffff);
		r.values.set("endIndex", a.length > 2 ? AS.toInt32(a[2]) : 0x7fffffff);
		return r;
	}

	@:avm2Factory("flash.globalization.CurrencyParseResult")
	public static function moneyResult(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["CurrencyParseResult","flash.globalization.CurrencyParseResult"]);
		r.values.set("value", a.length > 0 ? AS.toNumber(a[0]) : Math.NaN);
		r.values.set("currencyString", a.length > 1 ? AS.toString(a[1]) : "");
		return r;
	}

	static function group(value:String, pattern:String, sep:String):String {
		var sizes = pattern.split(";"), i = 0, end = value.length, parts = [];
		while (end > 0 && i < sizes.length) {
			var repeated = sizes[i] == "*";
			var size = Std.parseInt(sizes[repeated ? i-1 : i]);
			if (size == null || size <= 0 || end <= size) break;
			parts.unshift(value.substring(end-size, end));
			end -= size;
			if (!repeated) i++;
		}
		parts.unshift(value.substr(0, end));
		return parts.join(sep);
	}

	static final positive = ["$n","n$","$ n","n $"];
	static final negative = ["($n)","-$n","$-n","$n-","(n$)","-n$","n-$","n$-","-n $","-$ n","n $-","$ n-","$ -n","n- $","($ n)","(n $)"];
	static final numeric = ["(n)", "-n", "- n", "n-", "n -"];

	static function format(r:SwfAvm2Record, value:Float, currency:Null<String>):String {
		var m = r.values;
		m.set("lastOperationStatus", "noError");
		if (!Math.isFinite(value) || Math.abs(value) >= 1e21) return AS.toString(value);
		var pieces = AS.formatFixed(Math.abs(value), AS.toInt32(m.get("fractionalDigits"))).split(".");
		var whole = pieces[0], fraction = pieces.length > 1 ? pieces[1] : "";
		if (!AS.truthy(m.get("trailingZeros"))) fraction = ~/0+$/.replace(fraction, "");
		if (whole == "0" && fraction != "" && !AS.truthy(m.get("leadingZero"))) whole = "";
		if (AS.truthy(m.get("useGrouping"))) whole = group(whole, m.get("groupingPattern"), m.get("groupingSeparator"));
		var n = fraction == "" ? whole : whole + AS.toString(m.get("decimalSeparator")) + fraction;
		var zero = AS.toInt32(m.get("digitsType"));
		if (zero != 48) {
			var out = new StringBuf();
			for (i in 0...n.length) {
				var c = n.charCodeAt(i);
				out.addChar(c >= 48 && c <= 57 ? c - 48 + zero : c);
			}
			n = out.toString();
		}
		var pattern = if (currency == null) value < 0 ? numeric[AS.toInt32(m.get("negativeNumberFormat"))] : "n";
			else if (value < 0) negative[AS.toInt32(m.get("negativeCurrencyFormat"))];
			else positive[AS.toInt32(m.get("positiveCurrencyFormat"))];
		var result = new StringBuf();
		for (i in 0...pattern.length) {
			var c = pattern.charAt(i);
			result.add(switch (c) { case "n": n; case "$": currency; case "-": AS.toString(m.get("negativeSymbol")); default: c; });
		}
		return result.toString();
	}

	static function parse(r:SwfAvm2Record, s:String, money:Bool, strict:Bool):ParsedNumber {
		var m = r.values, zero = AS.toInt32(m.get("digitsType"));
		var decimal:String = m.get("decimalSeparator"), sep:String = m.get("groupingSeparator"), minus:String = m.get("negativeSymbol");
		var symbols:Array<String> = money ? [m.get("currencyISOCode"), m.get("currencySymbol")] : [];
		var symbol = "", first = 0, end = s.length;
		function digit(i:Int):Int {
			if (i >= end) return -1;
			var c = s.charCodeAt(i);
			if (c >= 48 && c <= 57) return c - 48;
			return c >= zero && c < zero+10 ? c-zero : -1;
		}
		function space(i:Int):Bool return i < end && (StringTools.isSpace(s,i) || s.charCodeAt(i) == 160 || s.charCodeAt(i) == 8239);
		function skip(i:Int):Int { while (space(i)) i++; return i; }
		function currency(i:Int):Int {
			if (money && symbol == "") for (key in symbols) if (key != "" && s.substr(i,key.length) == key) {
				symbol = key;
				return skip(i+key.length);
			}
			return i;
		}
		function fail():ParsedNumber {
			m.set("lastOperationStatus", "parseError");
			return {value:Math.NaN, start:0x7fffffff, end:0x7fffffff, currency:""};
		}
		first = skip(first);
		if (!strict && !money) while (first < end && digit(first) < 0 && ![minus,"+","(",decimal].contains(s.charAt(first))) first++;
		var parens = s.charAt(first) == "(", i = currency(parens ? skip(first+1) : first);
		var negative = s.charAt(i) == minus;
		if (negative || s.charAt(i) == "+") i = currency(skip(i+1));
		var digits = 0, dot = false, buf = new StringBuf();
		while (i < end) {
			var n = digit(i);
			if (n >= 0) { buf.addChar(48 + n); digits++; }
			else if (!dot && s.charAt(i) == decimal) { dot = true; buf.add("."); }
			else if (dot || s.charAt(i) != sep || digits == 0 || digit(i+1) < 0) break;
			i++;
		}
		if (digits == 0) return fail();
		var after = skip(i);
		var next = currency(after);
		if (next != after) i = next;
		if (!negative && !parens && s.charAt(skip(i)) == minus) { negative = true; i = currency(skip(i)+1); }
		if (parens) {
			if (s.charAt(skip(i)) != ")") return fail();
			i = skip(i)+1;
		}
		if (strict && skip(i) != end) return fail();
		m.set("lastOperationStatus", "noError");
		var value = Std.parseFloat(buf.toString());
		return {value:negative || parens ? -value : value, start:first, end:i, currency:symbol};
	}

	@:avm2Method("flash.globalization.NumberFormatter.formatInt", 0)
	@:avm2Method("flash.globalization.NumberFormatter.formatUint", 1)
	@:avm2Method("flash.globalization.NumberFormatter.formatNumber", 2)
	@:avm2Method("flash.globalization.NumberFormatter.parse", 3)
	@:avm2Method("flash.globalization.NumberFormatter.parseNumber", 4)
	public static function bindNumber(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, function(a):Dynamic {
			if (op < 3) return format(r, op == 0 ? AS.toInt32(a[0]) : op == 1 ? AS.toUInt(a[0]) : AS.toNumber(a[0]), null);
			var parsed = parse(r, AS.toString(a[0]), false, op == 4);
			if (op == 4) return parsed.value;
			return result(rt, [parsed.value, parsed.start, parsed.end]);
		});
	}

	@:avm2Method("flash.globalization.CurrencyFormatter.format", 0)
	@:avm2Method("flash.globalization.CurrencyFormatter.parse", 1)
	@:avm2Method("flash.globalization.CurrencyFormatter.setCurrency", 2)
	@:avm2Method("flash.globalization.CurrencyFormatter.formattingWithCurrencySymbolIsSafe", 3)
	public static function bindCurrency(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		var m = r.values;
		return new SwfAvm2Function(rt, null, null, function(a):Dynamic {
			switch (op) {
				case 0: return format(r, AS.toNumber(a[0]), m.get(a.length > 1 && AS.truthy(a[1]) ? "currencySymbol" : "currencyISOCode"));
				case 1:
					var parsed = parse(r, AS.toString(a[0]), true, true);
					return moneyResult(rt, [parsed.value, parsed.currency]);
				case 2:
					var iso = AS.toString(a[0]).toUpperCase();
					if (!~/^[A-Z]{3}$/.match(iso) || a[1] == null) m.set("lastOperationStatus","illegalArgumentError");
					else {
						m.set("currencyISOCode", iso);
						m.set("currencySymbol", AS.toString(a[1]));
						m.set("lastOperationStatus","noError");
					}
					return null;
				default: return AS.toString(a[0]).toUpperCase() == m.get("currencyISOCode");
			}
		});
	}
}
