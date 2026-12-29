package swf.avm2;

/**
 * Deterministic, rollback-safe ActionScript 3 `Date` object.
 *
 * CRITICAL FOR ROLLBACK NETCODE:
 * Zero-argument `new Date()` NEVER reads host wall-clock `Sys.time()` — it derives
 * timestamp strictly from a fixed deterministic epoch + `runtime.logicalTick * (1000 / 60)`,
 * guaranteeing bit-identical simulation across peers and GGPO rollbacks while supporting
 * full UTC calendar arithmetic for explicit timestamps!
 */
class SwfAvm2Date {
	/** Deterministic base epoch: 2020-01-01T00:00:00.000Z in milliseconds. */
	public static inline var DETERMINISTIC_BASE_MS:Float = 1577836800000.0;

	public var timeMs:Float;
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(?runtime:SwfAvm2Runtime, ?args:Array<Dynamic>) {
		if (args == null || args.length == 0) {
			var tick = runtime != null ? @:privateAccess runtime.logicalTick : 0;
			this.timeMs = DETERMINISTIC_BASE_MS + Math.floor(tick * (1000.0 / 60.0));
		} else if (args.length == 1) {
			var v = args[0];
			if (Std.isOfType(v, String))
				this.timeMs = parseDateString(cast v);
			else
				this.timeMs = timeClip(SwfAvm2Builtins.toNumber(v));
		} else {
			this.timeMs = utcFromComponents(args);
		}
	}

	public static function utcFromComponents(args:Array<Dynamic>):Float {
		var y = args.length > 0 ? SwfAvm2Builtins.toInt32(args[0]) : 1970;
		if (y >= 0 && y <= 99)
			y += 1900;
		var m = args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) : 0;
		var d = args.length > 2 ? SwfAvm2Builtins.toInt32(args[2]) : 1;
		var hh = args.length > 3 ? SwfAvm2Builtins.toInt32(args[3]) : 0;
		var mm = args.length > 4 ? SwfAvm2Builtins.toInt32(args[4]) : 0;
		var ss = args.length > 5 ? SwfAvm2Builtins.toInt32(args[5]) : 0;
		var ms = args.length > 6 ? SwfAvm2Builtins.toInt32(args[6]) : 0;

		var adjYear:Int = y + Math.floor(m / 12.0);
		var adjMonth:Int = m - Math.floor(m / 12.0) * 12;
		var days = daysFromCivil(adjYear, adjMonth + 1, d);
		return timeClip(days * 86400000.0 + hh * 3600000.0 + mm * 60000.0 + ss * 1000.0 + ms);
	}

	public static function parseDateString(s:String):Float {
		if (s == null)
			return Math.NaN;
		var trimmed = StringTools.trim(s);
		var iso = ~/^(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})(?:[T\s](\d{1,2}):(\d{1,2})(?::(\d{1,2})(?:\.(\d{1,3}))?)?)?/;
		if (iso.match(trimmed)) {
			var y = Std.parseInt(iso.matched(1));
			var m = Std.parseInt(iso.matched(2)) - 1;
			var d = Std.parseInt(iso.matched(3));
			var hh = iso.matched(4) != null ? Std.parseInt(iso.matched(4)) : 0;
			var mm = iso.matched(5) != null ? Std.parseInt(iso.matched(5)) : 0;
			var ss = iso.matched(6) != null ? Std.parseInt(iso.matched(6)) : 0;
			var msStr = iso.matched(7);
			var ms = 0;
			if (msStr != null) {
				while (msStr.length < 3)
					msStr += "0";
				ms = Std.parseInt(msStr);
			}
			return utcFromComponents([y, m, d, hh, mm, ss, ms]);
		}
		return Math.NaN;
	}

	static inline function timeClip(t:Float):Float {
		if (!Math.isFinite(t) || Math.abs(t) > 8.64e15)
			return Math.NaN;
		return t < 0 ? Math.fceil(t) : Math.ffloor(t);
	}

	// Howard Hinnant civil-from-days / days-from-civil algorithm (pure UTC, zero OS timezone drift!)
	static function daysFromCivil(y:Int, m:Int, d:Int):Float {
		var yr = m <= 2 ? y - 1 : y;
		var era = Math.floor(yr / 400.0);
		var yoe = yr - era * 400;
		var mp = m > 2 ? m - 3 : m + 9;
		var doy = Std.int(Math.floor((153 * mp + 2) / 5.0)) + d - 1;
		var doe = yoe * 365 + Std.int(Math.floor(yoe / 4.0)) - Std.int(Math.floor(yoe / 100.0)) + doy;
		return era * 146097.0 + doe - 719468.0;
	}

	function decompose():Null<{year:Int, month:Int, date:Int, day:Int, hours:Int, minutes:Int, seconds:Int, ms:Int}> {
		if (!Math.isFinite(timeMs))
			return null;
		var totalDays = Math.floor(timeMs / 86400000.0);
		var remMs = timeMs - totalDays * 86400000.0;
		if (remMs < 0) {
			remMs += 86400000.0;
			totalDays -= 1;
		}
		var hh = Std.int(Math.floor(remMs / 3600000.0));
		remMs -= hh * 3600000.0;
		var mm = Std.int(Math.floor(remMs / 60000.0));
		remMs -= mm * 60000.0;
		var ss = Std.int(Math.floor(remMs / 1000.0));
		var ms:Int = Std.int(remMs - ss * 1000.0);

		var z = totalDays + 719468.0;
		var era = Math.floor(z / 146097.0);
		var doe = z - era * 146097.0;
		var yoe = Math.floor((doe - Math.floor(doe / 1460.0) + Math.floor(doe / 36524.0) - Math.floor(doe / 146096.0)) / 365.0);
		var y = yoe + era * 400.0;
		var doy = doe - (365.0 * yoe + Math.floor(yoe / 4.0) - Math.floor(yoe / 100.0));
		var mp = Math.floor((5.0 * doy + 2.0) / 153.0);
		var d = Std.int(doy - Math.floor((153.0 * mp + 2.0) / 5.0) + 1.0);
		var m = Std.int(mp < 10.0 ? mp + 3.0 : mp - 9.0);
		var year = Std.int(y + (m <= 2 ? 1.0 : 0.0));
		var dow = Std.int(((totalDays + 4.0) % 7.0 + 7.0) % 7.0);
		return {year: year, month: m - 1, date: d, day: dow, hours: hh, minutes: mm, seconds: ss, ms: ms};
	}

	public function formatIso():String {
		var c = decompose();
		if (c == null)
			return "Invalid Date";
		inline function p2(v:Int):String return v < 10 ? '0$v' : '$v';
		inline function p3(v:Int):String return v < 10 ? '00$v' : (v < 100 ? '0$v' : '$v');
		return '${c.year}-${p2(c.month + 1)}-${p2(c.date)}T${p2(c.hours)}:${p2(c.minutes)}:${p2(c.seconds)}.${p3(c.ms)}Z';
	}

	// Component setters use the same deterministic UTC basis as all getters.
	function change(part:Int, args:Array<Dynamic>):Float {
		if (args == null || args.length == 0 || (!Math.isFinite(timeMs) && part != 0))
			return timeMs = Math.NaN;
		if (!Math.isFinite(timeMs)) timeMs = 0;
		var d = decompose();
		var fields:Array<Float> = [d.year, d.month, d.date, d.hours, d.minutes, d.seconds, d.ms];
		var end = part < 3 ? 3 : 7;
		for (i in 0...args.length) {
			if (part + i >= end) break;
			var value = SwfAvm2Builtins.toNumber(args[i]);
			if (!Math.isFinite(value)) return timeMs = Math.NaN;
			fields[part + i] = value < 0 ? Math.fceil(value) : Math.ffloor(value);
		}
		var year = fields[0] + Math.ffloor(fields[1] / 12);
		if (Math.abs(year) > 1000000) return timeMs = Math.NaN;
		var month = Std.int(fields[1] - Math.ffloor(fields[1] / 12) * 12);
		var days = daysFromCivil(Std.int(year), month + 1, 1) + fields[2] - 1;
		return timeMs = timeClip(days * 86400000.0 + fields[3] * 3600000.0 + fields[4] * 60000.0 + fields[5] * 1000.0 + fields[6]);
	}

	static final WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
	static final MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

	public function formatDatePart():String {
		var c = decompose();
		if (c == null) return "Invalid Date";
		var dd = c.date < 10 ? '0${c.date}' : '${c.date}';
		return '${WEEKDAYS[c.day]} ${MONTHS[c.month]} $dd ${c.year}';
	}

	public function formatTimePart():String {
		var c = decompose();
		if (c == null) return "Invalid Date";
		inline function p2(v:Int):String return v < 10 ? '0$v' : '$v';
		return '${p2(c.hours)}:${p2(c.minutes)}:${p2(c.seconds)} GMT+0000';
	}

	public function getProperty(rt:SwfAvm2Runtime, prop:String):Dynamic {
		var c = decompose();
		return switch (prop) {
			case "time": timeMs;
			case "timezoneOffset": 0; // Sandboxed deterministic UTC timezone (0 drift across locales)
			case "fullYear", "fullYearUTC": c == null ? Math.NaN : c.year;
			case "month", "monthUTC": c == null ? Math.NaN : c.month;
			case "date", "dateUTC": c == null ? Math.NaN : c.date;
			case "day", "dayUTC": c == null ? Math.NaN : c.day;
			case "hours", "hoursUTC": c == null ? Math.NaN : c.hours;
			case "minutes", "minutesUTC": c == null ? Math.NaN : c.minutes;
			case "seconds", "secondsUTC": c == null ? Math.NaN : c.seconds;
			case "milliseconds", "millisecondsUTC": c == null ? Math.NaN : c.ms;
			case "getTime", "valueOf": new SwfAvm2Function(rt, null, null, _ -> timeMs);
			case "setTime":
				new SwfAvm2Function(rt, null, null, a -> {
					timeMs = timeClip(a != null && a.length > 0 ? SwfAvm2Builtins.toNumber(a[0]) : Math.NaN);
					timeMs;
				});
			case "setFullYear", "setUTCFullYear": new SwfAvm2Function(rt, null, null, a -> change(0, a));
			case "setMonth", "setUTCMonth": new SwfAvm2Function(rt, null, null, a -> change(1, a));
			case "setDate", "setUTCDate": new SwfAvm2Function(rt, null, null, a -> change(2, a));
			case "setHours", "setUTCHours": new SwfAvm2Function(rt, null, null, a -> change(3, a));
			case "setMinutes", "setUTCMinutes": new SwfAvm2Function(rt, null, null, a -> change(4, a));
			case "setSeconds", "setUTCSeconds": new SwfAvm2Function(rt, null, null, a -> change(5, a));
			case "setMilliseconds", "setUTCMilliseconds": new SwfAvm2Function(rt, null, null, a -> change(6, a));
			case "getTimezoneOffset": new SwfAvm2Function(rt, null, null, _ -> 0);
			case "getFullYear", "getUTCFullYear": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.year; });
			case "getMonth", "getUTCMonth": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.month; });
			case "getDate", "getUTCDate": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.date; });
			case "getDay", "getUTCDay": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.day; });
			case "getHours", "getUTCHours": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.hours; });
			case "getMinutes", "getUTCMinutes": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.minutes; });
			case "getSeconds", "getUTCSeconds": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.seconds; });
			case "getMilliseconds", "getUTCMilliseconds": new SwfAvm2Function(rt, null, null, _ -> { var d = decompose(); d == null ? Math.NaN : d.ms; });
			case "toString", "toUTCString", "toISOString", "toLocaleString": new SwfAvm2Function(rt, null, null, _ -> formatIso());
			case "toDateString", "toLocaleDateString": new SwfAvm2Function(rt, null, null, _ -> formatDatePart());
			case "toTimeString", "toLocaleTimeString": new SwfAvm2Function(rt, null, null, _ -> formatTimePart());
			default: SwfAvm2Undefined.VALUE;
		};
	}

	public function setProperty(prop:String, value:Dynamic):Bool {
		var part = switch (prop) {
			case "fullYear", "fullYearUTC": 0;
			case "month", "monthUTC": 1;
			case "date", "dateUTC": 2;
			case "hours", "hoursUTC": 3;
			case "minutes", "minutesUTC": 4;
			case "seconds", "secondsUTC": 5;
			case "milliseconds", "millisecondsUTC": 6;
			default: -1;
		};
		if (part >= 0) {
			change(part, [value]);
			return true;
		}
		if (prop == "time") {
			timeMs = timeClip(SwfAvm2Builtins.toNumber(value));
			return true;
		}
		return false;
	}
}
