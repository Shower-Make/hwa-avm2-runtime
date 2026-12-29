package swf.avm2;

import haxe.Json;

/**
 * Native ActionScript 3 `JSON.parse` / `JSON.stringify` & lightweight E4X-compatible `XML` / `XMLList`
 * so master & branch SWFs can parse `config/*.json`, `meta.json`, `font1.xml`, and `describeType()` natively.
 */
class SwfAvm2Json {
	public static function parse(text:String):Dynamic {
		if (text == null)
			return null;
		var trimmed = StringTools.trim(text);
		if (trimmed.length > 0 && trimmed.charCodeAt(0) == 0xFEFF)
			trimmed = trimmed.substr(1);
		var raw = Json.parse(trimmed);
		return fromHaxeValue(raw);
	}

	public static function fromHaxeValue(v:Dynamic):Dynamic {
		if (v == null || Std.isOfType(v, Bool) || Std.isOfType(v, Int) || Std.isOfType(v, Float) || Std.isOfType(v, String))
			return v;
		if (Std.isOfType(v, Array)) {
			var arr:Array<Dynamic> = cast v;
			var out:Array<Dynamic> = [];
			out.resize(arr.length);
			for (i in 0...arr.length)
				out[i] = fromHaxeValue(arr[i]);
			return out;
		}
		var rec = new SwfAvm2Record();
		for (f in Reflect.fields(v))
			rec.values.set(f, fromHaxeValue(Reflect.field(v, f)));
		return rec;
	}

	public static function stringify(v:Dynamic, ?space:Dynamic):String {
		var plain = toHaxeValue(v, 0);
		var indent:Null<String> = null;
		if (space != null && !SwfAvm2Undefined.is(space)) {
			if (Std.isOfType(space, String))
				indent = cast space;
			else if (Std.isOfType(space, Int) || Std.isOfType(space, Float)) {
				var n = Std.int(Math.min(10, Math.max(0, SwfAvm2Builtins.toNumber(space))));
				if (n > 0)
					indent = StringTools.lpad("", " ", n);
			}
		}
		return indent != null ? Json.stringify(plain, null, indent) : Json.stringify(plain);
	}

	public static function toHaxeValue(v:Dynamic, depth:Int):Dynamic {
		if (v == null || SwfAvm2Undefined.is(v) || depth > 24)
			return null;
		if (Std.isOfType(v, Bool) || Std.isOfType(v, Int) || Std.isOfType(v, Float) || Std.isOfType(v, String))
			return v;
		if (Std.isOfType(v, Array)) {
			var arr:Array<Dynamic> = cast v;
			return [for (item in arr) toHaxeValue(item, depth + 1)];
		}
		if (Std.isOfType(v, SwfAvm2Vector)) {
			var vec:SwfAvm2Vector = cast v;
			return [for (i in 0...vec.getLength()) toHaxeValue(vec.getAt(i), depth + 1)];
		}
		if (Std.isOfType(v, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast v;
			var out:Dynamic = {};
			for (k => val in rec.values) {
				if (k == SwfAvm2Record.TYPES_TAG || Std.isOfType(val, SwfAvm2Function))
					continue;
				Reflect.setField(out, k, toHaxeValue(val, depth + 1));
			}
			return out;
		}
		if (Std.isOfType(v, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast v;
			var out:Dynamic = {};
			if (obj.classInfo != null && !obj.isStaticContainer) {
				for (name => st in obj.classInfo.slotsByName) {
					if (name.indexOf(":") >= 0)
						continue;
					Reflect.setField(out, name, toHaxeValue(obj.getSlot(st.slotId), depth + 1));
				}
			}
			for (k in obj.dynPropKeys()) {
				var dv = obj.getDynProp(k);
				if (!Std.isOfType(dv, SwfAvm2Function))
					Reflect.setField(out, k, toHaxeValue(dv, depth + 1));
			}
			return out;
		}
		return Std.string(v);
	}
}
