package display.filter;

/**
 * Backend-neutral SWF filter descriptions. Numeric blur/offset values are pixels,
 * colors are 0xRRGGBB and alpha/strength are normalized where applicable.
 */
enum SwfFilterSpec {
Blur(blurX:Float, blurY:Float, passes:Int);
Glow(color:Int, alpha:Float, blurX:Float, blurY:Float, strength:Float, flags:SwfFilterFlags);
DropShadow(color:Int, alpha:Float, blurX:Float, blurY:Float, angle:Float, distance:Float, strength:Float,
	flags:SwfFilterFlags, hideObject:Bool);
Bevel(highlightColor:Int, highlightAlpha:Float, shadowColor:Int, shadowAlpha:Float,
	blurX:Float, blurY:Float, angle:Float, distance:Float, strength:Float, flags:SwfFilterFlags);
GradientGlow(colors:Array<SwfGradientStop>, blurX:Float, blurY:Float, angle:Float, distance:Float, strength:Float, flags:SwfFilterFlags);
ColorMatrix(values:Array<Float>);
GradientBevel(colors:Array<SwfGradientStop>, blurX:Float, blurY:Float, angle:Float, distance:Float, strength:Float, flags:SwfFilterFlags);
}

typedef SwfGradientStop = {
var color:Int;
var alpha:Float;
var position:Float;
};

typedef SwfFilterFlags = {
	var inner:Bool;
	var knockout:Bool;
	var ontop:Bool;
	var passes:Int;
};

class SwfFilterSpecOps {
	public static function copyList(filters:Array<SwfFilterSpec>):Array<SwfFilterSpec>
		return filters == null ? null : [for (filter in filters) copy(filter)];

	public static function equalsLists(a:Null<Array<SwfFilterSpec>>, b:Null<Array<SwfFilterSpec>>):Bool {
		if (a == b) return true;
		if (a == null || b == null || a.length != b.length) return false;
		for (i in 0...a.length) if (!equals(a[i], b[i])) return false;
		return true;
	}

	static function copy(filter:SwfFilterSpec):SwfFilterSpec {
		return switch (filter) {
			case Blur(x, y, passes): Blur(x, y, passes);
			case Glow(color, alpha, x, y, strength, flags): Glow(color, alpha, x, y, strength, copyFlags(flags));
			case DropShadow(color, alpha, x, y, angle, distance, strength, flags, hideObject):
				DropShadow(color, alpha, x, y, angle, distance, strength, copyFlags(flags), hideObject);
			case Bevel(highlightColor, highlightAlpha, shadowColor, shadowAlpha, x, y, angle, distance, strength, flags):
				Bevel(highlightColor, highlightAlpha, shadowColor, shadowAlpha, x, y, angle, distance, strength, copyFlags(flags));
			case GradientGlow(stops, x, y, angle, distance, strength, flags):
				GradientGlow(copyStops(stops), x, y, angle, distance, strength, copyFlags(flags));
			case ColorMatrix(values): ColorMatrix(values == null ? null : values.copy());
			case GradientBevel(stops, x, y, angle, distance, strength, flags):
				GradientBevel(copyStops(stops), x, y, angle, distance, strength, copyFlags(flags));
		};
	}

	static function equals(a:SwfFilterSpec, b:SwfFilterSpec):Bool {
		return switch [a, b] {
			case [Blur(ax, ay, ap), Blur(bx, by, bp)]: ax == bx && ay == by && ap == bp;
			case [Glow(ac, aa, ax, ay, ast, af), Glow(bc, ba, bx, by, bst, bf)]:
				ac == bc && aa == ba && ax == bx && ay == by && ast == bst && sameFlags(af, bf);
			case [DropShadow(ac, aa, ax, ay, ag, ad, ast, af, ah), DropShadow(bc, ba, bx, by, bg, bd, bst, bf, bh)]:
				ac == bc && aa == ba && ax == bx && ay == by && ag == bg && ad == bd && ast == bst
					&& ah == bh && sameFlags(af, bf);
			case [Bevel(ahc, aha, asc, asa, ax, ay, ag, ad, ast, af), Bevel(bhc, bha, bsc, bsa, bx, by, bg, bd, bst, bf)]:
				ahc == bhc && aha == bha && asc == bsc && asa == bsa && ax == bx && ay == by && ag == bg && ad == bd && ast == bst && sameFlags(af, bf);
			case [GradientGlow(as, ax, ay, ag, ad, ast, af), GradientGlow(bs, bx, by, bg, bd, bst, bf)]:
				sameStops(as, bs) && ax == bx && ay == by && ag == bg && ad == bd && ast == bst && sameFlags(af, bf);
			case [ColorMatrix(av), ColorMatrix(bv)]: sameValues(av, bv);
			case [GradientBevel(as, ax, ay, ag, ad, ast, af), GradientBevel(bs, bx, by, bg, bd, bst, bf)]:
				sameStops(as, bs) && ax == bx && ay == by && ag == bg && ad == bd && ast == bst && sameFlags(af, bf);
			default: false;
		};
	}

	static inline function copyFlags(flags:SwfFilterFlags):SwfFilterFlags
		return {inner: flags.inner, knockout: flags.knockout, ontop: flags.ontop, passes: flags.passes};

	static function copyStops(stops:Array<SwfGradientStop>):Array<SwfGradientStop>
		return stops == null ? null : [for (stop in stops) {color: stop.color, alpha: stop.alpha, position: stop.position}];

	static function sameFlags(a:SwfFilterFlags, b:SwfFilterFlags):Bool
		return a.inner == b.inner && a.knockout == b.knockout && a.ontop == b.ontop && a.passes == b.passes;

	static function sameStops(a:Array<SwfGradientStop>, b:Array<SwfGradientStop>):Bool {
		if (a == b) return true;
		if (a == null || b == null || a.length != b.length) return false;
		for (i in 0...a.length) if (a[i].color != b[i].color || a[i].alpha != b[i].alpha || a[i].position != b[i].position) return false;
		return true;
	}

	static function sameValues(a:Array<Float>, b:Array<Float>):Bool {
		if (a == b) return true;
		if (a == null || b == null || a.length != b.length) return false;
		for (i in 0...a.length) if (a[i] != b[i]) return false;
		return true;
	}
}
