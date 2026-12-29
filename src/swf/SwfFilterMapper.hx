package swf;
import format.swf.Data.GradientFilterData;
import format.swf.Data.RGBA;

import format.swf.Data.Filter;
import format.swf.Data.FilterData;
import format.swf.Data.BlurFilterData;
import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfGradientStop;

/** Converts format.swf filters into backend-neutral display filter descriptions. */
class SwfFilterMapper {
	public static function map(filters:Null<Array<Filter>>):Array<SwfFilterSpec> {
		var result:Array<SwfFilterSpec> = [];
		if (filters == null) return result;
		for (filter in filters) {
			var mapped:Null<SwfFilterSpec> = switch (filter) {
				case FDropShadow(data): dropShadow(data);
				case FBlur(data): blur(data);
				case FGlow(data): glow(data);
				case FBevel(data): bevel(data);
				case FGradientGlow(data): gradientGlow(data);
				case FColorMatrix(data): ColorMatrix(data);
				case FGradientBevel(data): gradientBevel(data);
			};
			if (mapped != null) result.push(mapped);
		}
		return result;
	}

	static function blur(data:BlurFilterData):SwfFilterSpec {
		return Blur(toPixels(data.blurX), toPixels(data.blurY), data.passes);
	}

	static function dropShadow(data:FilterData):SwfFilterSpec {
		return DropShadow(color(data.color), alpha(data.color), toPixels(data.blurX), toPixels(data.blurY),
			toPixels(data.angle), toPixels(data.distance), strength(data.strength), data.flags, false);
	}

	static function glow(data:FilterData):SwfFilterSpec {
		return Glow(color(data.color), alpha(data.color), toPixels(data.blurX), toPixels(data.blurY),
			strength(data.strength), data.flags);
	}

	static function bevel(data:FilterData):SwfFilterSpec {
		return Bevel(color(data.color), alpha(data.color), color(data.color2), alpha(data.color2),
			toPixels(data.blurX), toPixels(data.blurY), toPixels(data.angle), toPixels(data.distance),
			strength(data.strength), data.flags);
	}

	static function gradientGlow(data:GradientFilterData):SwfFilterSpec {
		return GradientGlow(stops(data.colors), toPixels(data.data.blurX), toPixels(data.data.blurY),
			toPixels(data.data.angle), toPixels(data.data.distance), strength(data.data.strength), data.data.flags);
	}

	static function gradientBevel(data:GradientFilterData):SwfFilterSpec {
		return GradientBevel(stops(data.colors), toPixels(data.data.blurX), toPixels(data.data.blurY),
			toPixels(data.data.angle), toPixels(data.data.distance), strength(data.data.strength), data.data.flags);
	}

	static function stops(colors:Array<{color:RGBA, position:Int}>):Array<SwfGradientStop> {
		return [for (stop in colors) {
			color: color(stop.color),
			alpha: alpha(stop.color),
			position: stop.position / 255.0
		}];
	}

	static inline function toPixels(value:Int):Float return value / 65536.0;
	static inline function strength(value:Int):Float return value / 256.0;
	static inline function color(value:Null<{r:Int, g:Int, b:Int, a:Int}>):Int
		return value == null ? 0 : (value.r << 16) | (value.g << 8) | value.b;
	static inline function alpha(value:Null<{r:Int, g:Int, b:Int, a:Int}>):Float
		return value == null ? 0 : value.a / 255.0;
}
