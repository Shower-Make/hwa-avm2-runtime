package swf.avm2;

/**
 * Sentinel singleton distinguishing ActionScript 3 `undefined` from `null`
 * without boxing primitive numbers/booleans on the Haxe stack.
 *
 * `VALUE` is typed as `Dynamic` so Haxe ternary expressions (`cond ? dynVal : SwfAvm2Undefined.VALUE`)
 * never unify `(Dynamic, SwfAvm2Undefined)` to `SwfAvm2Undefined` and emit invalid casts on HashLink / HL-C.
 */
class SwfAvm2Undefined {
	static final INSTANCE = new SwfAvm2Undefined();
	public static final VALUE:Dynamic = INSTANCE;

	function new() {}

	public static inline function is(v:Dynamic):Bool
		return v != null && Std.isOfType(v, SwfAvm2Undefined);

	public function toString():String
		return "undefined";
}
