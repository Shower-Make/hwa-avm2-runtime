package swf.avm2;

/**
 * Deterministic, rollback-safe implementation of ActionScript 3 `flash.utils.Dictionary`.
 *
 * Unlike `Object` / `SwfAvm2Record` (which coerces keys to `String`), `Dictionary` keys
 * compare by strict identity (`===`), allowing `SwfAvm2Object`, `SwfAvm2Record` (such as
 * bridged fighter/bullet proxies), `SwfAvm2Function`, `SwfAvm2Class`, `Array`, or primitives
 * as distinct keys without string-collision bugs.
 *
 * Entries are maintained in deterministic insertion order (with O(1) index maps for
 * `SwfAvm2Object.objId`, `SwfAvm2Record.hostToken`, and `String` keys) so `for..in` and
 * `for each..in` never depend on raw memory pointers across GGPO rollback/replay.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2Dictionary {
	public final weakKeys:Bool;
	public final keysList:Array<Dynamic> = [];
	public final valsList:Array<Dynamic> = [];

	final objIdIndex:Map<Int, Int> = new Map();
	final recordIndex:Map<Int, Int> = new Map();
	final tokenIndex:Map<String, Int> = new Map();
	final strIndex:Map<String, Int> = new Map();
	final intIndex:Map<Int, Int> = new Map();

	public var dirtyGen:Int = 0;
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(weakKeys:Bool = false) {
		this.weakKeys = weakKeys;
	}

	public inline function size():Int
		return keysList.length;

	static function normalizeNumericKey(key:Dynamic):Dynamic {
		if (Std.isOfType(key, Float) && !Std.isOfType(key, Int)) {
			var f:Float = cast key;
			if (Math.isFinite(f) && Math.floor(f) == f && f >= -2147483648.0 && f <= 2147483647.0)
				return Std.int(f);
		}
		return key;
	}

	function findIndex(key:Dynamic):Int {
		// Object literals are frequent keys. Their identity is independent of
		// numeric normalization, including records carrying a host token.
		var record = Std.downcast(key, SwfAvm2Record);
		if (record != null) {
			var idx = record.hostToken != null ? tokenIndex.get(record.hostToken) : recordIndex.get(record.recordIcId);
			return idx == null ? -1 : idx;
		}
		key = normalizeNumericKey(key);
		if (key == null) {
			for (i in 0...keysList.length)
				if (keysList[i] == null)
					return i;
			return -1;
		}
		if (SwfAvm2Undefined.is(key)) {
			for (i in 0...keysList.length)
				if (SwfAvm2Undefined.is(keysList[i]))
					return i;
			return -1;
		}
		if (Std.isOfType(key, String)) {
			var idx = strIndex.get(cast key);
			return idx == null ? -1 : idx;
		}
		if (Std.isOfType(key, Int)) {
			var idx = intIndex.get(cast key);
			return idx == null ? -1 : idx;
		}
		if (Std.isOfType(key, SwfAvm2Object)) {
			var oid = (cast key : SwfAvm2Object).objId;
			if (oid > 0) {
				var idx = objIdIndex.get(oid);
				return idx == null ? -1 : idx;
			}
		}
		for (i in 0...keysList.length)
			if (sameKey(keysList[i], key))
				return i;
		return -1;
	}

	/** Zero-key-boxing lookup directly from an unboxed arena slot. */
	public function readFromArena(vm:SwfAvm2Runtime, keySlot:Int, dstSlot:Int):Void {
		var kt = vm.vTags[keySlot];
		var idx = -1;
		if (kt == SwfAvm2Value.TAG_OBJ) {
			var ko:Dynamic = vm.vObjs[keySlot];
			var rec = Std.downcast(ko, SwfAvm2Record);
			if (rec != null) {
				var rIdx = rec.hostToken != null ? tokenIndex.get(rec.hostToken) : recordIndex.get(rec.recordIcId);
				idx = rIdx == null ? -1 : rIdx;
			} else {
				var obj = Std.downcast(ko, SwfAvm2Object);
				if (obj != null && obj.objId > 0) {
					var oIdx = objIdIndex.get(obj.objId);
					idx = oIdx == null ? -1 : oIdx;
				} else if (Std.isOfType(ko, String)) {
					var sIdx = strIndex.get(cast ko);
					idx = sIdx == null ? -1 : sIdx;
				} else {
					idx = findIndex(ko);
				}
			}
		} else if (kt == SwfAvm2Value.TAG_INT) {
			var iIdx = intIndex.get(Std.int(vm.vNums[keySlot]));
			idx = iIdx == null ? -1 : iIdx;
		} else {
			idx = findIndex(vm.boxAt(keySlot));
		}
		if (idx < 0) {
			vm.vTags[dstSlot] = SwfAvm2Value.TAG_UNDEFINED;
			vm.vNums[dstSlot] = 0.0;
			vm.vObjs[dstSlot] = null;
		} else {
			vm.writeBoxedAt(dstSlot, valsList[idx]);
		}
	}

	static function sameKey(a:Dynamic, b:Dynamic):Bool {
		if (SwfAvm2Undefined.is(a) || SwfAvm2Undefined.is(b))
			return SwfAvm2Undefined.is(a) && SwfAvm2Undefined.is(b);
		if (a == null || b == null)
			return a == null && b == null;
		if ((Std.isOfType(a, Int) || Std.isOfType(a, Float)) && (Std.isOfType(b, Int) || Std.isOfType(b, Float)))
			return (cast a : Float) == (cast b : Float);
		if (Std.isOfType(a, Bool) && Std.isOfType(b, Bool))
			return (cast a : Bool) == (cast b : Bool);
		if (Std.isOfType(a, String) && Std.isOfType(b, String))
			return (cast a : String) == (cast b : String);
		if (Std.isOfType(a, SwfAvm2Function) && Std.isOfType(b, SwfAvm2Function))
			return (cast a : SwfAvm2Function).equals(cast b);
		return a == b;
	}

	function indexSlot(key:Dynamic, idx:Int):Void {
		if (key == null || SwfAvm2Undefined.is(key))
			return;
		if (Std.isOfType(key, String)) {
			strIndex.set(cast key, idx);
		} else if (Std.isOfType(key, Int)) {
			intIndex.set(cast key, idx);
		} else if (Std.isOfType(key, SwfAvm2Object)) {
			var oid = (cast key : SwfAvm2Object).objId;
			if (oid > 0)
				objIdIndex.set(oid, idx);
		} else if (Std.isOfType(key, SwfAvm2Record)) {
			var tok = (cast key : SwfAvm2Record).hostToken;
			if (tok != null)
				tokenIndex.set(tok, idx);
			else
				recordIndex.set((cast key : SwfAvm2Record).recordIcId, idx);
		}
	}

	function rebuildFastIndices():Void {
		objIdIndex.clear();
		tokenIndex.clear();
		recordIndex.clear();
		strIndex.clear();
		intIndex.clear();
		for (i in 0...keysList.length)
			indexSlot(keysList[i], i);
	}

	public function exists(key:Dynamic):Bool {
		return findIndex(key) >= 0;
	}

	public function get(key:Dynamic):Dynamic {
		var idx = findIndex(key);
		return idx >= 0 ? valsList[idx] : SwfAvm2Undefined.VALUE;
	}

	public function set(key:Dynamic, value:Dynamic):Void {
		var idx = findIndex(key);
		if (idx >= 0) {
			valsList[idx] = value;
			return;
		}
		key = normalizeNumericKey(key);
		var newIdx = keysList.length;
		keysList.push(key);
		valsList.push(value);
		indexSlot(key, newIdx);
	}

	public function remove(key:Dynamic):Bool {
		var idx = findIndex(key);
		if (idx < 0)
			return false;
		keysList.splice(idx, 1);
		valsList.splice(idx, 1);
		rebuildFastIndices();
		return true;
	}

	public function clear():Void {
		keysList.resize(0);
		valsList.resize(0);
		objIdIndex.clear();
		tokenIndex.clear();
		recordIndex.clear();
		strIndex.clear();
		intIndex.clear();
	}

	public inline function keyAt(index:Int):Dynamic
		return index >= 0 && index < keysList.length ? keysList[index] : null;

	public inline function valueAt(index:Int):Dynamic
		return index >= 0 && index < valsList.length ? valsList[index] : SwfAvm2Undefined.VALUE;

	public function builtinMethod(runtime:SwfAvm2Runtime, name:String):Null<SwfAvm2Function> {
		return switch (name) {
			case "hasOwnProperty", "propertyIsEnumerable":
				new SwfAvm2Function(runtime, null, null, args -> args != null && args.length > 0 && exists(args[0]));
			case "toString":
				new SwfAvm2Function(runtime, null, null, _ -> "[object Dictionary]");
			case "valueOf":
				new SwfAvm2Function(runtime, null, null, _ -> this);
			default:
				null;
		};
	}
}
