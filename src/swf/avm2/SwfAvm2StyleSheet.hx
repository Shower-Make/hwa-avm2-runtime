package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** A StyleSheet keeps the AS3 style objects separate from the converted TextFormats. */
class SwfAvm2StyleSheet {
	final styles:Map<String, SwfAvm2Record> = new Map();
	final names:Array<String> = [];

	@:avm2Peer("flash.text.StyleSheet", "PK_DISPATCHER")
	public static function init(peer:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		new SwfAvm2StyleSheet(peer.owner);
	}

	function new(owner:SwfAvm2Object) {
		var rt = owner.runtime;
		function method(name:String, fn:Array<Dynamic>->Dynamic) {
			owner.setDynPropBoxed(name, new SwfAvm2Function(rt, owner, null, fn));
		}
		owner.getters.set("styleNames", new SwfAvm2Function(rt, owner, null, _ -> names.copy()));
		owner.hasInstanceAccessors = true;
		method("clear", _ -> {
			styles.clear();
			names.resize(0);
			return null;
		});
		method("getStyle", a -> copy(styles.get(AS.toString(a[0]).toLowerCase())));
		method("setStyle", a -> {
			setStyle(AS.toString(a[0]), Std.downcast(a[1], SwfAvm2Record));
			return null;
		});
		method("parseCSS", a -> {
			if (a.length > 0 && a[0] != null) parse(AS.toString(a[0]));
			return null;
		});
		method("transform", a -> transform(Std.downcast(a[0], SwfAvm2Record)));
	}

	static function copy(source:SwfAvm2Record):SwfAvm2Record {
		var dst = new SwfAvm2Record();
		if (source != null) for (k => v in source.values)
			if (k != SwfAvm2Record.TYPES_TAG) dst.values.set(k, v);
		return dst;
	}

	function setStyle(name:String, style:SwfAvm2Record):Void {
		name = name.toLowerCase();
		if (!styles.exists(name)) names.push(name);
		styles.set(name, copy(style));
	}

	static function camelCase(key:String):String {
		var parts = key.split("-");
		var result = parts[0];
		for (i in 1...parts.length) result += parts[i].charAt(0).toUpperCase() + parts[i].substr(1);
		return result;
	}

	// Flash supports a small, flat subset of CSS. Do not fetch imports or URLs.
	function parse(css:String):Void {
		css = ~/\/\*[\s\S]*?\*\//g.replace(css, "");
		var start = 0;
		while (start < css.length) {
			var open = css.indexOf("{", start);
			if (open < 0) break;
			var close = css.indexOf("}", open+1);
			if (close < 0) break;
			var style = new SwfAvm2Record();
			for (item in css.substring(open+1, close).split(";")) {
				var colon = item.indexOf(":");
				if (colon <= 0) continue;
				var key = StringTools.trim(item.substr(0, colon));
				var value = StringTools.trim(item.substr(colon+1));
				if (key != "" && value != "") style.values.set(camelCase(key), value);
			}
			for (selector in css.substring(start, open).split(",")) {
				var name = StringTools.trim(selector);
				if (name != "") setStyle(name, style);
			}
			start = close+1;
		}
	}

	static function transform(style:SwfAvm2Record):SwfAvm2Record {
		if (style == null) return null;
		var fmt = SwfAvm2UiPeer.constructTextFormat([]);
		for (key => raw in style.values) {
			var value = AS.toString(raw);
			switch (key) {
				case "color":
					if (~/^#[a-fA-F0-9]{6}$/.match(value)) fmt.values.set("color", Std.parseInt("0x" + value.substr(1)));
				case "fontStyle": if (value == "italic" || value == "normal") fmt.values.set("italic", value == "italic");
				case "fontWeight": if (value == "bold" || value == "normal") fmt.values.set("bold", value == "bold");
				case "textDecoration": if (value == "underline" || value == "none") fmt.values.set("underline", value == "underline");
				case "textAlign": fmt.values.set("align", value);
				case "display": fmt.values.set("display", value);
				case "kerning": fmt.values.set("kerning", value == "true" || value == "1");
				case "fontFamily":
					var fonts = [for (f in value.split(",")) switch (StringTools.trim(f)) {
						case "monospace": "_typewriter";
						case "sans-serif": "_sans";
						case "serif": "_serif";
						case name: name;
					}];
					fmt.values.set("font", fonts.join(","));
				case "fontSize", "marginLeft", "marginRight", "textIndent", "leading", "letterSpacing":
					var number = Std.parseFloat(value);
					if (!Math.isFinite(number) || (key == "fontSize" && number <= 0)) continue;
					var prop = switch (key) {
						case "fontSize": "size";
						case "marginLeft": "leftMargin";
						case "marginRight": "rightMargin";
						case "textIndent": "indent";
						default: key;
					};
					fmt.values.set(prop, number);
				default:
			}
		}
		return fmt;
	}
}
