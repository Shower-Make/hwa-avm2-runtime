package swf.avm2;

/**
 * Strongly-typed lexical scope entry eliminating anonymous `{value, isWith}` dynamic reflection
 * during closure invocation, mark-sweep GC, and whole-VM rollback snapshot capture.
 */
class SwfAvm2ScopeEntry {
	public final value:Dynamic;
	public final isWith:Bool;

	public inline function new(value:Dynamic, isWith:Bool = false) {
		this.value = value;
		this.isWith = isWith;
	}
}

/**
 * Unboxed value tag constants and slot coercion codes for the zero-boxing AVM2 arena.
 * On HashLink (-hl), Array<Int> compiles to raw C int* and Array<Float> compiles to raw C double*,
 * keeping all boolean, integer, uint, and floating-point values completely unboxed.
 */
class SwfAvm2Value {
	public static inline var TAG_UNSET:Int = 0;
	public static inline var TAG_UNDEFINED:Int = 1;
	public static inline var TAG_NULL:Int = 2;
	public static inline var TAG_BOOL:Int = 3;
	public static inline var TAG_INT:Int = 4;
	public static inline var TAG_FLOAT:Int = 5;
	public static inline var TAG_OBJ:Int = 6;

	public static inline var TYPE_ANY:Int = 0;
	public static inline var TYPE_OBJECT:Int = 1;
	public static inline var TYPE_INT:Int = 2;
	public static inline var TYPE_UINT:Int = 3;
	public static inline var TYPE_NUMBER:Int = 4;
	public static inline var TYPE_BOOL:Int = 5;
	public static inline var TYPE_STRING:Int = 6;
	public static inline var TYPE_CUSTOM:Int = 7;

	public static function classifyTypeName(typeName:String):Int {
		return switch (typeName) {
			case "*", "": TYPE_ANY;
			case "Object": TYPE_OBJECT;
			case "int": TYPE_INT;
			case "uint": TYPE_UINT;
			case "Number": TYPE_NUMBER;
			case "Boolean": TYPE_BOOL;
			case "String": TYPE_STRING;
			default: TYPE_CUSTOM;
		};
	}
}
