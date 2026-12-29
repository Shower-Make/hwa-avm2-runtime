package swf.avm2;

#if hl
import hl.Bytes as HlBytes;
import hl.types.ArrayBase;
import hl.types.ArrayBytes.ArrayI32;
import hl.types.ArrayDyn;
import hl.types.ArrayObj;
#end

/**
 * Dual-mode unboxed dense `int32` / boxed `Dynamic` backing manager for AS3 `Array` on HashLink.
 *
 * Keeps 100% compatibility with `Std.isOfType(arr, Array)` across all bridges and builtins by using
 * HashLink's native `ArrayDyn` wrapper over an unboxed `ArrayI32` buffer while dense integers
 * are stored, seamlessly promoting in-place to `ArrayObj<Dynamic>` the moment any non-`Int` or sparse hole
 * is written.
 */
class SwfAvm2Array {
	#if hl
	static var _tArrayI32:hl.Type = null;
	static var _tArrayObj:hl.Type = null;

	public static inline function typeArrayI32():hl.Type {
		var t = _tArrayI32;
		if (t == null) {
			t = hl.Type.getDynamic(ArrayBase.allocI32(new HlBytes(4), 0));
			_tArrayI32 = t;
		}
		return t;
	}

	public static inline function typeArrayObj():hl.Type {
		var t = _tArrayObj;
		if (t == null) {
			t = hl.Type.getDynamic(new ArrayObj<Dynamic>());
			_tArrayObj = t;
		}
		return t;
	}
	#end

	public static inline function allocEmpty():Array<Dynamic> {
		#if hl
		var bytes = new HlBytes(16);
		var ai:ArrayI32 = ArrayBase.allocI32(bytes, 0);
		return cast ArrayDyn.alloc(ai, false);
		#else
		return [];
		#end
	}

	public static inline function allocDenseInts(len:Int):Array<Dynamic> {
		#if hl
		var bytes = new HlBytes(len <= 0 ? 4 : (len << 2));
		if (len > 0)
			bytes.fill(0, len << 2, 0);
		var ai:ArrayI32 = ArrayBase.allocI32(bytes, len);
		return cast ArrayDyn.alloc(ai, false);
		#else
		var a:Array<Dynamic> = [];
		a.resize(len);
		return a;
		#end
	}

	#if hl
	public static inline function asDenseI32(arr:Array<Dynamic>):Null<ArrayI32> {
		if (arr == null)
			return null;
		var ad:ArrayDyn = cast arr;
		var base:ArrayBase = @:privateAccess ad.array;
		return hl.Type.getDynamic(base) == typeArrayI32() ? (cast base : ArrayI32) : null;
	}

	/**
	 * Direct zero-virtual-call `ArrayObj<Dynamic>` raw element fetch for hot object array loops (`spList[i]`).
	 * Returns `SwfAvm2Undefined.VALUE` if out-of-bounds, or `null` if backing is not `ArrayObj` (caller checks `asDenseI32`).
	 */
	public static inline function asArrayObj(arr:Array<Dynamic>):Null<ArrayObj<Dynamic>> {
		if (arr == null)
			return null;
		var ad:ArrayDyn = cast arr;
		var base:ArrayBase = @:privateAccess ad.array;
		return hl.Type.getDynamic(base) == typeArrayObj() ? (cast base : ArrayObj<Dynamic>) : null;
	}

	public static inline function getObjElemFast(ao:ArrayObj<Dynamic>, idx:Int):Dynamic {
		return idx < (@:privateAccess ao.length) ? (@:privateAccess ao.array)[idx] : SwfAvm2Undefined.VALUE;
	}

	public static inline function rawBytes(ai:ArrayI32):HlBytes {
		return (@:privateAccess ai.bytes : HlBytes);
	}

	public static inline function getFast(ai:ArrayI32, idx:Int):Int {
		return (@:privateAccess ai.bytes)[idx];
	}

	public static inline function setFast(ai:ArrayI32, idx:Int, val:Int):Void {
		(@:privateAccess ai.bytes)[idx] = val;
	}
	#end

	public static function ensureBoxed(arr:Array<Dynamic>):Void {
		#if hl
		if (arr == null)
			return;
		var ad:ArrayDyn = cast arr;
		var base:ArrayBase = @:privateAccess ad.array;
		if (hl.Type.getDynamic(base) == typeArrayObj())
			return;
		var len = base.length;
		var na = new hl.NativeArray<Dynamic>(len);
		if (hl.Type.getDynamic(base) == typeArrayI32()) {
			var ai:ArrayI32 = cast base;
			var b = @:privateAccess ai.bytes;
			for (i in 0...len)
				na[i] = (b[i] : Dynamic);
		} else {
			for (i in 0...len)
				na[i] = base.getDyn(i);
		}
		@:privateAccess ad.array = ArrayObj.alloc(na);
		@:privateAccess ad.allowReinterpret = true;
		#end
	}
}
