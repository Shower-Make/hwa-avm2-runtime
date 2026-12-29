package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

@:avm2Aliases("flash.globalization", "DateTimeStyle", "DateTimeNameStyle", "DateTimeNameContext")
@:avm2String("flash.globalization.DateTimeStyle.LONG","long")
@:avm2String("flash.globalization.DateTimeStyle.MEDIUM","medium")
@:avm2String("flash.globalization.DateTimeStyle.SHORT","short")
@:avm2String("flash.globalization.DateTimeStyle.NONE","none")
@:avm2String("flash.globalization.DateTimeStyle.CUSTOM","custom")
@:avm2String("flash.globalization.DateTimeNameStyle.FULL","full")
@:avm2String("flash.globalization.DateTimeNameStyle.LONG_ABBREVIATION","longAbbreviation")
@:avm2String("flash.globalization.DateTimeNameStyle.SHORT_ABBREVIATION","shortAbbreviation")
@:avm2String("flash.globalization.DateTimeNameContext.FORMAT","format")
@:avm2String("flash.globalization.DateTimeNameContext.STANDALONE","standalone")
@:avm2String("flash.globalization.LastOperationStatus.PATTERN_SYNTAX_ERROR","patternSyntaxError")
@:access(swf.avm2.SwfAvm2Date)
class SwfAvm2DateFormatter {
	static final names = [
		"en" => ["January February March April May June July August September October November December","Sunday Monday Tuesday Wednesday Thursday Friday Saturday"],
		"de" => ["Januar Februar März April Mai Juni Juli August September Oktober November Dezember","Sonntag Montag Dienstag Mittwoch Donnerstag Freitag Samstag"],
		"fr" => ["janvier février mars avril mai juin juillet août septembre octobre novembre décembre","dimanche lundi mardi mercredi jeudi vendredi samedi"],
		"es" => ["enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre","domingo lunes martes miércoles jueves viernes sábado"],
		"tr" => ["Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık","Pazar Pazartesi Salı Çarşamba Perşembe Cuma Cumartesi"],
		"hi" => ["जनवरी फ़रवरी मार्च अप्रैल मई जून जुलाई अगस्त सितंबर अक्तूबर नवंबर दिसंबर","रविवार सोमवार मंगलवार बुधवार गुरुवार शुक्रवार शनिवार"],
		"zh" => ["一月 二月 三月 四月 五月 六月 七月 八月 九月 十月 十一月 十二月","星期日 星期一 星期二 星期三 星期四 星期五 星期六"],
		"ja" => ["1月 2月 3月 4月 5月 6月 7月 8月 9月 10月 11月 12月","日曜日 月曜日 火曜日 水曜日 木曜日 金曜日 土曜日"]
	];

	@:avm2Factory("flash.globalization.DateTimeFormatter")
	public static function make(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = SwfAvm2Locales.base("DateTimeFormatter", a);
		styles(r, a.length > 1 ? AS.toString(a[1]) : "long", a.length > 2 ? AS.toString(a[2]) : "long");
		return r;
	}

	static function styles(r:SwfAvm2Record, date:String, time:String) {
		var valid = ["short","medium","long","none"];
		var m = r.values;
		if (!valid.contains(date) || !valid.contains(time)) {
			m.set("lastOperationStatus","illegalArgumentError");
			if (m.exists("pattern")) return;
			date = time = "long";
		}
		var locale:String = m.get("actualLocaleIDName");
		var us = locale == "en-US", asia = locale == "ja-JP" || StringTools.startsWith(locale,"zh");
		var dp = switch (date) {
			case "none": "";
			case "short": us ? "M/d/yy" : asia ? "yyyy/M/d" : locale == "de-DE" ? "dd.MM.yy" : "dd/MM/yyyy";
			case "medium": us ? "MMM d, yyyy" : asia ? "yyyy/MM/dd" : "d MMM yyyy";
			default: us ? "MMMM d, yyyy" : asia ? "yyyy年M月d日" : locale == "de-DE" ? "d. MMMM yyyy" : "d MMMM yyyy";
		};
		var tp = time == "none" ? "" : (us ? "h:mm" : "HH:mm") + (time == "short" ? "" : ":ss")
			+ (us ? " a" : "") + (time == "long" ? " z" : "");
		m.set("dateStyle",date);
		m.set("timeStyle",time);
		m.set("pattern",StringTools.trim(dp + " " + tp));
	}

	static function list(lang:String, month:Bool, style:String):Array<String> {
		var full = names.get(lang)[month ? 0 : 1].split(" ");
		if (style == "full") return full;
		var short = style == "shortAbbreviation";
		if (lang == "zh" || lang == "ja") {
			if (month) return [for (i in 1...13) i + "月"];
			return [for (s in full) lang == "ja" ? s.charAt(0) : (short ? "" : "周") + s.substr(2)];
		}
		return [for (s in full) s.substr(0,short ? 1 : 3)];
	}

	static function render(r:SwfAvm2Record, date:SwfAvm2Date, lang:String):String {
		var d = date == null ? null : date.decompose();
		if (d == null) { r.values.set("lastOperationStatus","illegalArgumentError"); return ""; }
		var pattern:String = r.values.get("pattern");
		var out = new StringBuf(), i = 0, literal = false;
		function pad(n:Int, size:Int):String return StringTools.lpad(Std.string(n),"0",size);
		while (i < pattern.length) {
			var start = i, c = pattern.charAt(i++);
			if (c == "'") {
				if (pattern.charAt(i) == "'") { i++; out.add("'"); } else literal = !literal;
				continue;
			}
			if (literal) { out.add(c); continue; }
			while (i < pattern.length && pattern.charAt(i) == c) i++;
			var count = i-start;
			var style = count == 5 ? "shortAbbreviation" : count >= 4 ? "full" : "longAbbreviation";
			out.add(switch (c) {
				case "y": pad(count == 2 ? d.year % 100 : d.year,count);
				case "M","L": count < 3 ? pad(d.month+1,count) : list(lang,true,style)[d.month];
				case "d": pad(d.date,count);
				case "E","c": list(lang,false,style)[d.day];
				case "H": pad(d.hours,count);
				case "h": pad(d.hours%12 == 0 ? 12 : d.hours%12,count);
				case "k": pad(d.hours == 0 ? 24 : d.hours,count);
				case "K": pad(d.hours%12,count);
				case "m": pad(d.minutes,count);
				case "s": pad(d.seconds,count);
				case "S": StringTools.rpad(pad(d.ms,3),"0",count).substr(0,count);
				case "a": lang == "zh" ? (d.hours < 12 ? "上午" : "下午") : (d.hours < 12 ? "AM" : "PM");
				case "z","v": "UTC";
				case "Z": "+0000";
				case "X": "Z";
				default: pattern.substring(start,i);
			});
		}
		return out.toString();
	}

	@:avm2Method("flash.globalization.DateTimeFormatter.getDateStyle",0)
	@:avm2Method("flash.globalization.DateTimeFormatter.getTimeStyle",1)
	@:avm2Method("flash.globalization.DateTimeFormatter.getDateTimePattern",2)
	@:avm2Method("flash.globalization.DateTimeFormatter.setDateTimeStyles",3)
	@:avm2Method("flash.globalization.DateTimeFormatter.setDateTimePattern",4)
	@:avm2Method("flash.globalization.DateTimeFormatter.getFirstWeekday",5)
	@:avm2Method("flash.globalization.DateTimeFormatter.getMonthNames",6)
	@:avm2Method("flash.globalization.DateTimeFormatter.getWeekdayNames",7)
	@:avm2Method("flash.globalization.DateTimeFormatter.format",8)
	@:avm2Method("flash.globalization.DateTimeFormatter.formatUTC",9)
	public static function bind(rt:SwfAvm2Runtime, r:SwfAvm2Record, op:Int):SwfAvm2Function {
		var m = r.values, locale:String = m.get("actualLocaleIDName"), lang = locale.substr(0,2);
		return new SwfAvm2Function(rt,null,null,function(a):Dynamic {
			m.set("lastOperationStatus","noError");
			switch (op) {
				case 0,1,2: return m.get(["dateStyle","timeStyle","pattern"][op]);
				case 3: styles(r,AS.toString(a[0]),AS.toString(a[1]));
				case 4:
					var p = AS.toString(a[0]);
					if (p.length > 1024 || p.split("'").length % 2 == 0) m.set("lastOperationStatus","patternSyntaxError");
					else {
						m.set("dateStyle","custom");
						m.set("timeStyle","custom");
						m.set("pattern",p);
					}
				case 5: return ["en-US","zh-TW","ja-JP","hi-IN"].contains(locale) ? 0 : 1;
				case 6,7:
					var style = a.length > 0 ? AS.toString(a[0]) : "full";
					if (!["full","longAbbreviation","shortAbbreviation"].contains(style)) {
						m.set("lastOperationStatus","illegalArgumentError");
						return null;
					}
					var v = new SwfAvm2Vector(rt,"String");
					for (i => value in list(lang,op == 6,style)) v.setAt(i,value);
					return v;
				// Both follow the VM's deterministic UTC clock.
				default: return render(r,Std.downcast(a[0],SwfAvm2Date),lang);
			}
			return null;
		});
	}
}
