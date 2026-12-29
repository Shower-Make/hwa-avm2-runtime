package swf.avm2;
import display.BlendMode as DisplayBlendMode;

import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfFilterSpecOps;
import display.filter.SwfFilterSpec.SwfGradientStop;
import swf.avm2.SwfAvm2Record;
import format.swf.Data.BlendMode;

/** Converts the narrow AVM2 display properties to the engine-neutral SWF state. */
class SwfAvm2DisplayBridge {
	public static function blendModeName(mode:DisplayBlendMode):String {
		return switch (mode) {
			case DisplayBlendMode.Alpha: "normal";
			case DisplayBlendMode.None: "none";
			case DisplayBlendMode.Add: "add";
			case DisplayBlendMode.Multiply: "multiply";
			case DisplayBlendMode.Screen: "screen";
			case DisplayBlendMode.Sub: "subtract";
			case DisplayBlendMode.Erase: "erase";
			case DisplayBlendMode.Max: "lighten";
			case DisplayBlendMode.Min: "darken";
			case DisplayBlendMode.Invert: "invert";
		};
	}

	public static function blendModeValue(value:Dynamic):DisplayBlendMode
		return DisplayBlendMode.fromConfigString(value == null ? "normal" : Std.string(value));

	/** Keep the Flash spelling even when the renderer has no equivalent mode. */
	public static function normalizeBlendModeName(value:String):String {
		if (value == null || StringTools.trim(value) == "") return "normal";
		var name = StringTools.trim(value).toLowerCase();
		if (name.charAt(0) == "_") name = name.substr(1);
		return switch (name) {
			case "alpha": "alpha";
			case "sub": "subtract";
			case "max": "lighten";
			case "min": "darken";
			case "hard_light": "hardlight";
			default: name;
		};
	}

	public static function flashBlendModeName(mode:Null<BlendMode>):String {
		return switch (mode) {
			case null, BNormal: "normal";
			case BLayer: "layer";
			case BMultiply: "multiply";
			case BScreen: "screen";
			case BLighten: "lighten";
			case BDarken: "darken";
			case BDifference: "difference";
			case BAdd: "add";
			case BSubtract: "subtract";
			case BInvert: "invert";
			case BAlpha: "alpha";
			case BErase: "erase";
			case BOverlay: "overlay";
			case BHardLight: "hardlight";
		};
	}

	/** The returned records are readable by the existing AVM2 getproperty path. */
	public static function filtersValue(filters:Null<Array<SwfFilterSpec>>):Array<Dynamic> {
		if (filters == null) return [];
		var out:Array<Dynamic> = [for (filter in filters) (filterValue(filter) : Dynamic)];
		return out;
	}

	/** Accepts records produced by filtersValue and the narrow host-side array form. */
	public static function filtersValueToSpecs(value:Dynamic):Array<SwfFilterSpec> {
		if (value == null) return [];
		if (Std.isOfType(value, Array)) {
			var result:Array<SwfFilterSpec> = [];
			for (entry in (cast value:Array<Dynamic>)) {
				var filter = filterSpec(entry);
				if (filter != null) result.push(filter);
			}
			return result;
		}
		var single = filterSpec(value);
		return single == null ? [] : [single];
	}

	static function filterValue(filter:SwfFilterSpec):SwfAvm2Record {
		var result = new SwfAvm2Record();
		switch (filter) {
			case Blur(x, y, passes):
				result.values.set("type", "blur");
				result.values.set("blurX", x);
				result.values.set("blurY", y);
				result.values.set("passes", passes);
			case Glow(color, alpha, x, y, strength, flags):
				common(result, "glow", x, y, strength, flags);
				result.values.set("color", color);
				result.values.set("alpha", alpha);
			case DropShadow(color, alpha, x, y, angle, distance, strength, flags, hideObject):
				common(result, "dropShadow", x, y, strength, flags);
				result.values.set("color", color);
				result.values.set("alpha", alpha);
				result.values.set("angle", angle);
				result.values.set("distance", distance);
				result.values.set("hideObject", hideObject);
			case Bevel(highlightColor, highlightAlpha, shadowColor, shadowAlpha, x, y, angle, distance, strength, flags):
				common(result, "bevel", x, y, strength, flags);
				result.values.set("highlightColor", highlightColor);
				result.values.set("highlightAlpha", highlightAlpha);
				result.values.set("shadowColor", shadowColor);
				result.values.set("shadowAlpha", shadowAlpha);
				result.values.set("angle", angle);
				result.values.set("distance", distance);
			case GradientGlow(colors, x, y, angle, distance, strength, flags):
				common(result, "gradientGlow", x, y, strength, flags);
				var cArr:Array<Dynamic> = [for (color in colors) (stopValue(color) : Dynamic)];
				result.values.set("colors", cArr);
				result.values.set("angle", angle);
				result.values.set("distance", distance);
			case ColorMatrix(values):
				result.values.set("type", "colorMatrix");
				var vArr:Array<Dynamic> = values == null ? [] : [for (v in values) (v : Dynamic)];
				result.values.set("values", vArr);
			case GradientBevel(colors, x, y, angle, distance, strength, flags):
				common(result, "gradientBevel", x, y, strength, flags);
				var cArr:Array<Dynamic> = [for (color in colors) (stopValue(color) : Dynamic)];
				result.values.set("colors", cArr);
				result.values.set("angle", angle);
				result.values.set("distance", distance);
		}
		return result;
	}

	static function common(result:SwfAvm2Record, type:String, blurX:Float, blurY:Float,
			strength:Float, flags:{inner:Bool, knockout:Bool, ontop:Bool, passes:Int}):Void {
		result.values.set("type", type);
		result.values.set("blurX", blurX);
		result.values.set("blurY", blurY);
		result.values.set("strength", strength);
		result.values.set("inner", flags.inner);
		result.values.set("knockout", flags.knockout);
		result.values.set("ontop", flags.ontop);
		result.values.set("passes", flags.passes);
	}

	static function stopValue(stop:SwfGradientStop):SwfAvm2Record {
		var result = new SwfAvm2Record();
		result.values.set("color", stop.color);
		result.values.set("alpha", stop.alpha);
		result.values.set("position", stop.position);
		return result;
	}

	static function filterSpec(value:Dynamic):Null<SwfFilterSpec> {
		if (value == null) return null;
		if (Std.isOfType(value, SwfAvm2Record) == false && Std.isOfType(value, SwfFilterSpec) == false) {
			// Plain anonymous objects are also accepted for host tests and generated bridge values.
			if (Reflect.hasField(value, "type") == false) return null;
		}
		var type = Std.string(field(value, "type")).toLowerCase();
		var flags = readFlags(value);
		return switch (type) {
			case "blur": Blur(number(field(value, "blurX")), number(field(value, "blurY")), integer(field(value, "passes"), 1));
			case "glow": Glow(integer(field(value, "color")), number(field(value, "alpha"), 1),
				number(field(value, "blurX")), number(field(value, "blurY")), number(field(value, "strength"), 1), flags);
			case "dropshadow", "drop_shadow": DropShadow(integer(field(value, "color")), number(field(value, "alpha"), 1),
				number(field(value, "blurX")), number(field(value, "blurY")), number(field(value, "angle")),
				number(field(value, "distance")), number(field(value, "strength"), 1), flags,
				boolean(field(value, "hideObject")));
			case "bevel": Bevel(integer(field(value, "highlightColor")), number(field(value, "highlightAlpha"), 1),
				integer(field(value, "shadowColor")), number(field(value, "shadowAlpha"), 1), number(field(value, "blurX")),
				number(field(value, "blurY")), number(field(value, "angle")), number(field(value, "distance")),
				number(field(value, "strength"), 1), flags);
			case "gradientglow", "gradient_glow": GradientGlow(readStops(field(value, "colors")),
				number(field(value, "blurX")), number(field(value, "blurY")), number(field(value, "angle")),
				number(field(value, "distance")), number(field(value, "strength"), 1), flags);
			case "colormatrix", "color_matrix": ColorMatrix(readNumbers(field(value, "values")));
			case "gradientbevel", "gradient_bevel": GradientBevel(readStops(field(value, "colors")),
				number(field(value, "blurX")), number(field(value, "blurY")), number(field(value, "angle")),
				number(field(value, "distance")), number(field(value, "strength"), 1), flags);
			default: null;
		};
	}

	static function field(value:Dynamic, name:String):Dynamic {
		if (Std.isOfType(value, SwfAvm2Record)) return (cast value:SwfAvm2Record).values.get(name);
		return Reflect.getProperty(value, name);
	}

	static function readFlags(value:Dynamic):{inner:Bool, knockout:Bool, ontop:Bool, passes:Int} {
		var nested = field(value, "flags");
		var source = nested == null ? value : nested;
		return {
			inner: boolean(field(source, "inner")),
			knockout: boolean(field(source, "knockout")),
			ontop: boolean(field(source, "ontop")),
			passes: integer(field(source, "passes"), 1),
		};
	}

	static function readStops(value:Dynamic):Array<SwfGradientStop> {
		if (!Std.isOfType(value, Array)) return [];
		return [for (entry in (cast value:Array<Dynamic>)) {
			color: integer(field(entry, "color")),
			alpha: number(field(entry, "alpha"), 1),
			position: number(field(entry, "position"))
		}];
	}

	static function readNumbers(value:Dynamic):Array<Float> {
		if (!Std.isOfType(value, Array)) return [];
		return [for (entry in (cast value:Array<Dynamic>)) number(entry)];
	}

	static function number(value:Dynamic, fallback:Float = 0):Float {
		if (value == null) return fallback;
		if (Std.isOfType(value, Int)) return ((cast value : Int) : Float);
		if (Std.isOfType(value, Float)) {
			var f:Float = cast value;
			return Math.isNaN(f) ? fallback : f;
		}
		var parsed = Std.parseFloat(Std.string(value));
		return Math.isNaN(parsed) ? fallback : parsed;
	}

	static function integer(value:Dynamic, fallback:Int = 0):Int {
		if (value == null) return fallback;
		if (Std.isOfType(value, String)) {
			var parsed = Std.parseInt(cast value);
			return parsed == null ? fallback : parsed;
		}
		return Std.int(value);
	}

	static function boolean(value:Dynamic, fallback:Bool = false):Bool {
		if (value == null) return fallback;
		if (Std.isOfType(value, Bool)) return value;
		return Std.string(value).toLowerCase() == "true" || integer(value) != 0;
	}
}
