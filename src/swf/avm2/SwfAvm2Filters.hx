package swf.avm2;

@:access(swf.avm2.SwfAvm2Runtime)
@:avm2Filter("ConvolutionFilter")
@:avm2Filter("DisplacementMapFilter")
@:avm2Filter("BitmapFilter")
class SwfAvm2Filters {
	public static function create(rt:SwfAvm2Runtime, args:Array<Dynamic>, name:String, qualified:String, type:String,
			init:Null<(SwfAvm2Record, Array<Dynamic>)->Void>):SwfAvm2Record {
		var record = new SwfAvm2Record();
		record.values.set("type", type);
		if (init != null) init(record, args);
		record.tagTypes([name, qualified, "BitmapFilter", "flash.filters.BitmapFilter"]);
		attachClone(rt, record);
		return record;
	}

	@:avm2Filter("BlurFilter", "blur")
	public static function blur(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		record.values.set("blurX", argument(args, 0, 4.0));
		record.values.set("blurY", argument(args, 1, 4.0));
		record.values.set("quality", argument(args, 2, 1));
		record.values.set("passes", argument(args, 2, 1));
	}

	@:avm2Filter("GlowFilter", "glow")
	public static function glow(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		setColorAlphaBlurFilter(record, args, 0, 1, 2, 3, 4, 5, 6, 7, 0xFF0000, 1.0, 6.0, 6.0, 2.0);
	}

	@:avm2Filter("ColorMatrixFilter", "colorMatrix")
	public static function colorMatrix(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		var matrix = args.length > 0 && args[0] != null ? toDynArray(args[0]) : identityColorMatrix();
		record.values.set("values", matrix);
		record.values.set("matrix", matrix);
	}

	static function attachClone(rt:SwfAvm2Runtime, record:SwfAvm2Record):Void {
		record.values.set("clone", new SwfAvm2Function(rt, null, null, _ -> {
			var c = new SwfAvm2Record();
			for (k => v in record.values)
				if (k != "clone") c.values.set(k, v);
			attachClone(rt, c);
			return c;
		}));
	}

	static function setColorAlphaBlurFilter(record:SwfAvm2Record, args:Array<Dynamic>, color:Int, alpha:Int, blurX:Int, blurY:Int, strength:Int, quality:Int,
			inner:Int, knockout:Int, defaultColor:Int = 0, defaultAlpha:Float = 1.0, defaultBlurX:Float = 4.0, defaultBlurY:Float = 4.0,
			defaultStrength:Float = 1.0):Void {
		record.values.set("color", Std.int(argument(args, color, defaultColor)));
		record.values.set("alpha", argument(args, alpha, defaultAlpha));
		record.values.set("blurX", argument(args, blurX, defaultBlurX));
		record.values.set("blurY", argument(args, blurY, defaultBlurY));
		record.values.set("strength", argument(args, strength, defaultStrength));
		record.values.set("passes", argument(args, quality, 1));
		record.values.set("inner", argument(args, inner, false));
		record.values.set("knockout", argument(args, knockout, false));
		record.values.set("ontop", false);
	}

	static function identityColorMatrix():Array<Dynamic>
		return [
			1.0, 0.0, 0.0, 0.0, 0.0,
			0.0, 1.0, 0.0, 0.0, 0.0,
			0.0, 0.0, 1.0, 0.0, 0.0,
			0.0, 0.0, 0.0, 1.0, 0.0
		];

	@:avm2Filter("DropShadowFilter", "dropShadow")
	public static function setDropShadowFilter(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		record.values.set("distance", argument(args, 0, 4.0));
		record.values.set("angle", argument(args, 1, 45.0));
		record.values.set("color", Std.int(argument(args, 2, 0)));
		record.values.set("alpha", argument(args, 3, 1.0));
		record.values.set("blurX", argument(args, 4, 4.0));
		record.values.set("blurY", argument(args, 5, 4.0));
		record.values.set("strength", argument(args, 6, 1.0));
		record.values.set("passes", argument(args, 7, 1));
		record.values.set("inner", argument(args, 8, false));
		record.values.set("knockout", argument(args, 9, false));
		record.values.set("hideObject", argument(args, 10, false));
		record.values.set("ontop", false);
	}

	@:avm2Filter("BevelFilter", "bevel")
	public static function setBevelFilter(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		record.values.set("distance", argument(args, 0, 4.0));
		record.values.set("angle", argument(args, 1, 45.0));
		record.values.set("highlightColor", Std.int(argument(args, 2, 0xFFFFFF)));
		record.values.set("highlightAlpha", argument(args, 3, 1.0));
		record.values.set("shadowColor", Std.int(argument(args, 4, 0)));
		record.values.set("shadowAlpha", argument(args, 5, 1.0));
		record.values.set("blurX", argument(args, 6, 4.0));
		record.values.set("blurY", argument(args, 7, 4.0));
		record.values.set("strength", argument(args, 8, 1.0));
		record.values.set("passes", argument(args, 9, 1));
		record.values.set("filterType", argument(args, 10, "inner"));
		record.values.set("inner", Std.string(argument(args, 10, "inner")).toLowerCase() == "inner");
		record.values.set("ontop", Std.string(argument(args, 10, "inner")).toLowerCase() == "outer");
		record.values.set("knockout", argument(args, 11, false));
	}

	@:avm2Filter("GradientGlowFilter", "gradientGlow")
	@:avm2Filter("GradientBevelFilter", "gradientBevel")
	public static function setGradientFilter(record:SwfAvm2Record, args:Array<Dynamic>):Void {
		record.values.set("distance", argument(args, 0, 4.0));
		record.values.set("angle", argument(args, 1, 45.0));
		record.values.set("colors", gradientStops(argument(args, 2, []), argument(args, 3, []), argument(args, 4, [])));
		record.values.set("blurX", argument(args, 5, 4.0));
		record.values.set("blurY", argument(args, 6, 4.0));
		record.values.set("strength", argument(args, 7, 1.0));
		record.values.set("passes", argument(args, 8, 1));
		var filterType = Std.string(argument(args, 9, "inner")).toLowerCase();
		record.values.set("filterType", filterType);
		record.values.set("inner", filterType == "inner");
		record.values.set("ontop", filterType == "outer");
		record.values.set("knockout", argument(args, 10, false));
	}

	static function toDynArray(v:Dynamic):Array<Dynamic> {
		return v != null && Std.isOfType(v, Array) ? (cast v : Array<Dynamic>) : [];
	}

	static function gradientStops(colors:Dynamic, alphas:Dynamic, ratios:Dynamic):Array<Dynamic> {
		var colorList = toDynArray(colors);
		if (colorList.length == 0)
			return [];
		var result:Array<Dynamic> = [];
		var alphaList = toDynArray(alphas);
		var ratioList = toDynArray(ratios);
		for (i in 0...colorList.length) {
			var stop = new SwfAvm2Record();
			stop.values.set("color", Std.int(colorList[i]));
			stop.values.set("alpha", i < alphaList.length ? alphaList[i] : 1.0);
			stop.values.set("position", (i < ratioList.length ? SwfAvm2Runtime.toFloat(ratioList[i]) : 0.0) / 255.0);
			result.push(stop);
		}
		return result;
	}

	static function argument(args:Array<Dynamic>, index:Int, fallback:Dynamic):Dynamic
		return args != null && index < args.length && args[index] != null && !SwfAvm2Undefined.is(args[index]) ? args[index] : fallback;
}
