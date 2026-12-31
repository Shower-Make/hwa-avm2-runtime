package swf.avm2;

/**
 * Deterministic, rollback-safe implementation of ActionScript 3 `flash.utils.Dictionary`
 * with unboxed parallel value storage and a flat power-of-2 open-addressing hash table
 * directly readable and updatable from native C (`avm2_whole.h`) with zero boxing.
 *
 * Unlike `Object` / `SwfAvm2Record` (which coerces keys to `String`), `Dictionary` keys
 * compare by strict identity (`===`), allowing `SwfAvm2Object`, `SwfAvm2Record` (such as
 * bridged fighter/bullet proxies), `SwfAvm2Function`, `SwfAvm2Class`, `Array`, or primitives
 * as distinct keys without string-collision bugs.
 *
 * Entries are maintained in deterministic insertion order so `for..in`, `for each..in`,
 * AMF3 serialization, and GGPO rollback snapshots never depend on raw memory pointers.
 */
@:access(swf.avm2.SwfAvm2Runtime)
@:keep
class SwfAvm2Dictionary {
	public static inline var CKIND_OBJ:Int = 1;
	public static inline var CKIND_REC:Int = 2;
	public static inline var CKIND_INT:Int = 3;
	public static inline var CKIND_STR:Int = 4;

	public final weakKeys:Bool;
	public final keysList:Array<Dynamic> = [];

	/** Unboxed parallel value storage (`ArrayBytes_Int`, `ArrayBytes_Float`, `ArrayObj`/`ArrayDyn`). */
	public final valTags:Array<Int> = [];
	public final valNums:Array<Float> = [];
	public final valObjs:Array<Dynamic> = [];

	/** Flat power-of-2 open-addressing index shared 1:1 with `avm2_whole.h` (`cSlots[p] = idx + 1`, `0` = empty). */
	public var cCap:Int = 0;
	public var cMask:Int = 0;
	public final cSlots:Array<Int> = [];
	public final cKinds:Array<Int> = [];
	public final cHashes:Array<Int> = [];

	var tokenIndex:Null<Map<String, Int>> = null;

	public var dirtyGen:Int = 0;
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(weakKeys:Bool = false) {
		this.weakKeys = weakKeys;
	}

	public inline function size():Int
		return keysList.length;

	static function fnv1aString(s:String):Int {
		var h:Int = 0x811C9DC5;
		var n = s.length;
		for (i in 0...n) {
			h = (h ^ StringTools.fastCodeAt(s, i)) * 0x01000193;
		}
		return h;
	}

	static inline function mixSlot(kind:Int, id:Int):Int {
		var h:Int = id ^ (kind * 0x9E3779B9);
		h = h ^ (h >>> 16);
		h = h * 0x85EBCA6B;
		h = h ^ (h >>> 13);
		return h;
	}

	static function normalizeNumericKey(key:Dynamic):Dynamic {
		if (Std.isOfType(key, Float) && !Std.isOfType(key, Int)) {
			var f:Float = cast key;
			if (Math.isFinite(f) && Math.floor(f) == f && f >= -2147483648.0 && f <= 2147483647.0)
				return Std.int(f);
		}
		return key;
	}

	inline function probeFastId(kind:Int, id:Int):Int {
		if (cCap <= 0)
			return -1;
		var mask = cMask;
		var pos = mixSlot(kind, id) & mask;
		var found = -1;
		for (_ in 0...cCap) {
			var s = cSlots[pos];
			if (s == 0)
				break;
			if (cKinds[pos] == kind && cHashes[pos] == id) {
				found = s - 1;
				break;
			}
			pos = (pos + 1) & mask;
		}
		return found;
	}

	function probeFastString(str:String, hash:Int):Int {
		if (cCap <= 0)
			return -1;
		var mask = cMask;
		var pos = mixSlot(CKIND_STR, hash) & mask;
		for (_ in 0...cCap) {
			var s = cSlots[pos];
			if (s == 0)
				return -1;
			if (cKinds[pos] == CKIND_STR && cHashes[pos] == hash) {
				var idx = s - 1;
				if ((cast keysList[idx] : String) == str)
					return idx;
			}
			pos = (pos + 1) & mask;
		}
		return -1;
	}

	function ensureTableCapacity(needEntries:Int):Void {
		if (cCap > 0 && needEntries * 2 <= cCap)
			return;
		var newCap = cCap <= 0 ? 16 : (cCap << 1);
		while (needEntries * 2 > newCap)
			newCap <<= 1;
		cCap = newCap;
		cMask = newCap - 1;
		cSlots.resize(newCap);
		cKinds.resize(newCap);
		cHashes.resize(newCap);
		for (i in 0...newCap) {
			cSlots[i] = 0;
			cKinds[i] = 0;
			cHashes[i] = 0;
		}
		for (i in 0...keysList.length)
			insertFastTableOnly(keysList[i], i);
	}

	function insertFastSlot(kind:Int, hash:Int, idx:Int):Void {
		ensureTableCapacity(keysList.length);
		var mask = cMask;
		var pos = mixSlot(kind, hash) & mask;
		for (_ in 0...cCap) {
			if (cSlots[pos] == 0) {
				cSlots[pos] = idx + 1;
				cKinds[pos] = kind;
				cHashes[pos] = hash;
				return;
			}
			pos = (pos + 1) & mask;
		}
	}

	function insertFastTableOnly(key:Dynamic, idx:Int):Void {
		if (key == null || SwfAvm2Undefined.is(key))
			return;
		var kind = 0;
		var hash = 0;
		if (Std.isOfType(key, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast key;
			if (rec.hostToken == null && rec.recordIcId > 0) {
				kind = CKIND_REC;
				hash = rec.recordIcId;
			}
		} else if (Std.isOfType(key, SwfAvm2Object)) {
			var oid = (cast key : SwfAvm2Object).objId;
			if (oid > 0) {
				kind = CKIND_OBJ;
				hash = oid;
			}
		} else if (Std.isOfType(key, Int)) {
			kind = CKIND_INT;
			hash = (cast key : Int);
		} else if (Std.isOfType(key, String)) {
			kind = CKIND_STR;
			hash = fnv1aString(cast key);
		}
		if (kind == 0)
			return;
		var mask = cMask;
		var pos = mixSlot(kind, hash) & mask;
		for (_ in 0...cCap) {
			if (cSlots[pos] == 0) {
				cSlots[pos] = idx + 1;
				cKinds[pos] = kind;
				cHashes[pos] = hash;
				return;
			}
			pos = (pos + 1) & mask;
		}
	}

	function indexSlot(key:Dynamic, idx:Int):Void {
		if (key == null || SwfAvm2Undefined.is(key))
			return;
		if (Std.isOfType(key, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast key;
			var tok = rec.hostToken;
			if (tok != null) {
				if (tokenIndex == null)
					tokenIndex = new Map();
				tokenIndex.set(tok, idx);
			} else if (rec.recordIcId > 0) {
				insertFastSlot(CKIND_REC, rec.recordIcId, idx);
			}
			return;
		}
		if (Std.isOfType(key, SwfAvm2Object)) {
			var oid = (cast key : SwfAvm2Object).objId;
			if (oid > 0)
				insertFastSlot(CKIND_OBJ, oid, idx);
			return;
		}
		if (Std.isOfType(key, Int)) {
			insertFastSlot(CKIND_INT, cast key, idx);
			return;
		}
		if (Std.isOfType(key, String)) {
			insertFastSlot(CKIND_STR, fnv1aString(cast key), idx);
			return;
		}
	}

	function rebuildFastIndices():Void {
		if (tokenIndex != null)
			tokenIndex.clear();
		if (cCap > 0) {
			for (i in 0...cCap) {
				cSlots[i] = 0;
				cKinds[i] = 0;
				cHashes[i] = 0;
			}
		}
		if (keysList.length > 0) {
			if (cCap < 16)
				ensureTableCapacity(keysList.length);
			else {
				for (i in 0...keysList.length) {
					var k = keysList[i];
					if (Std.isOfType(k, SwfAvm2Record) && (cast k : SwfAvm2Record).hostToken != null) {
						if (tokenIndex == null)
							tokenIndex = new Map();
						tokenIndex.set((cast k : SwfAvm2Record).hostToken, i);
					} else {
						insertFastTableOnly(k, i);
					}
				}
			}
		}
	}

	function findIndex(key:Dynamic):Int {
		var record = Std.downcast(key, SwfAvm2Record);
		if (record != null) {
			if (record.hostToken != null) {
				if (tokenIndex == null)
					return -1;
				var idx = tokenIndex.get(record.hostToken);
				return idx == null ? -1 : idx;
			}
			return record.recordIcId > 0 ? probeFastId(CKIND_REC, record.recordIcId) : -1;
		}
		var obj = Std.downcast(key, SwfAvm2Object);
		if (obj != null && obj.objId > 0)
			return probeFastId(CKIND_OBJ, obj.objId);
		if (Std.isOfType(key, String)) {
			var s:String = cast key;
			return probeFastString(s, fnv1aString(s));
		}
		key = normalizeNumericKey(key);
		if (Std.isOfType(key, Int))
			return probeFastId(CKIND_INT, cast key);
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
		for (i in 0...keysList.length)
			if (sameKey(keysList[i], key))
				return i;
		return -1;
	}

	inline function writeBoxedValToSlot(idx:Int, v:Dynamic):Void {
		if (v == null) {
			valTags[idx] = SwfAvm2Value.TAG_NULL;
			valNums[idx] = 0.0;
			valObjs[idx] = null;
		} else if (Std.isOfType(v, Int)) {
			valTags[idx] = SwfAvm2Value.TAG_INT;
			valNums[idx] = ((cast v : Int) : Float);
			valObjs[idx] = null;
		} else if (Std.isOfType(v, Float)) {
			valTags[idx] = SwfAvm2Value.TAG_FLOAT;
			valNums[idx] = (cast v : Float);
			valObjs[idx] = null;
		} else if (Std.isOfType(v, Bool)) {
			valTags[idx] = SwfAvm2Value.TAG_BOOL;
			valNums[idx] = (cast v : Bool) ? 1.0 : 0.0;
			valObjs[idx] = null;
		} else if (SwfAvm2Undefined.is(v)) {
			valTags[idx] = SwfAvm2Value.TAG_UNDEFINED;
			valNums[idx] = 0.0;
			valObjs[idx] = null;
		} else {
			valTags[idx] = SwfAvm2Value.TAG_OBJ;
			valNums[idx] = 0.0;
			valObjs[idx] = v;
		}
	}

	inline function boxValFromSlot(idx:Int):Dynamic {
		return switch (valTags[idx]) {
			case SwfAvm2Value.TAG_UNDEFINED: SwfAvm2Undefined.VALUE;
			case SwfAvm2Value.TAG_NULL: null;
			case SwfAvm2Value.TAG_BOOL: valNums[idx] != 0.0;
			case SwfAvm2Value.TAG_INT: Std.int(valNums[idx]);
			case SwfAvm2Value.TAG_FLOAT: valNums[idx];
			case SwfAvm2Value.TAG_OBJ: valObjs[idx];
			default: SwfAvm2Undefined.VALUE;
		};
	}

	function findArenaKeyIndex(vm:SwfAvm2Runtime, keySlot:Int):Int {
		var kt = vm.vTags[keySlot];
		if (kt == SwfAvm2Value.TAG_OBJ) {
			var ko:Dynamic = vm.vObjs[keySlot];
			var rec = Std.downcast(ko, SwfAvm2Record);
			if (rec != null) {
				if (rec.hostToken != null) {
					if (tokenIndex == null)
						return -1;
					var rIdx = tokenIndex.get(rec.hostToken);
					return rIdx == null ? -1 : rIdx;
				}
				return rec.recordIcId > 0 ? probeFastId(CKIND_REC, rec.recordIcId) : -1;
			}
			var obj = Std.downcast(ko, SwfAvm2Object);
			if (obj != null && obj.objId > 0)
				return probeFastId(CKIND_OBJ, obj.objId);
			if (Std.isOfType(ko, String)) {
				var s:String = cast ko;
				return probeFastString(s, fnv1aString(s));
			}
			return findIndex(ko);
		}
		if (kt == SwfAvm2Value.TAG_INT)
			return probeFastId(CKIND_INT, Std.int(vm.vNums[keySlot]));
		if (kt == SwfAvm2Value.TAG_FLOAT) {
			var fn = vm.vNums[keySlot];
			if (Math.isFinite(fn) && Math.floor(fn) == fn && fn >= -2147483648.0 && fn <= 2147483647.0)
				return probeFastId(CKIND_INT, Std.int(fn));
		}
		return findIndex(vm.boxAt(keySlot));
	}

	/** Zero-boxing lookup directly from an unboxed arena slot into an unboxed destination slot. */
	public function readFromArena(vm:SwfAvm2Runtime, keySlot:Int, dstSlot:Int):Void {
		var idx = findArenaKeyIndex(vm, keySlot);
		if (idx < 0) {
			vm.vTags[dstSlot] = SwfAvm2Value.TAG_UNDEFINED;
			vm.vNums[dstSlot] = 0.0;
			vm.vObjs[dstSlot] = null;
		} else {
			var vt = valTags[idx];
			vm.vTags[dstSlot] = vt;
			vm.vNums[dstSlot] = valNums[idx];
			vm.vObjs[dstSlot] = vt == SwfAvm2Value.TAG_OBJ ? valObjs[idx] : null;
		}
	}

	/** Zero-value-boxing update/insert directly from unboxed arena key & value slots. */
	public function writeFromArena(vm:SwfAvm2Runtime, keySlot:Int, valSlot:Int):Void {
		var vt = vm.vTags[valSlot];
		var vn = vm.vNums[valSlot];
		var vo:Dynamic = vt == SwfAvm2Value.TAG_OBJ ? vm.vObjs[valSlot] : null;
		var idx = findArenaKeyIndex(vm, keySlot);
		if (idx >= 0) {
			if (vt == SwfAvm2Value.TAG_OBJ || valTags[idx] == SwfAvm2Value.TAG_OBJ)
				vm.refMutatedSinceGc = true;
			valTags[idx] = vt;
			valNums[idx] = vn;
			valObjs[idx] = vo;
			return;
		}
		vm.refMutatedSinceGc = true;
		var key = normalizeNumericKey(vm.boxAt(keySlot));
		var newIdx = keysList.length;
		keysList.push(key);
		valTags.push(vt);
		valNums.push(vn);
		valObjs.push(vo);
		indexSlot(key, newIdx);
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

	public function exists(key:Dynamic):Bool {
		return findIndex(key) >= 0;
	}

	public function get(key:Dynamic):Dynamic {
		var idx = findIndex(key);
		return idx >= 0 ? boxValFromSlot(idx) : SwfAvm2Undefined.VALUE;
	}

	public function set(key:Dynamic, value:Dynamic):Void {
		var idx = findIndex(key);
		if (idx >= 0) {
			writeBoxedValToSlot(idx, value);
			return;
		}
		key = normalizeNumericKey(key);
		var newIdx = keysList.length;
		keysList.push(key);
		valTags.push(SwfAvm2Value.TAG_UNDEFINED);
		valNums.push(0.0);
		valObjs.push(null);
		writeBoxedValToSlot(newIdx, value);
		indexSlot(key, newIdx);
	}

	public function remove(key:Dynamic):Bool {
		var idx = findIndex(key);
		if (idx < 0)
			return false;
		keysList.splice(idx, 1);
		valTags.splice(idx, 1);
		valNums.splice(idx, 1);
		valObjs.splice(idx, 1);
		rebuildFastIndices();
		return true;
	}

	public function clear():Void {
		keysList.resize(0);
		valTags.resize(0);
		valNums.resize(0);
		valObjs.resize(0);
		if (tokenIndex != null)
			tokenIndex.clear();
		if (cCap > 0) {
			for (i in 0...cCap) {
				cSlots[i] = 0;
				cKinds[i] = 0;
				cHashes[i] = 0;
			}
		}
	}

	public inline function keyAt(index:Int):Dynamic
		return index >= 0 && index < keysList.length ? keysList[index] : null;

	public inline function valueAt(index:Int):Dynamic
		return index >= 0 && index < valTags.length ? boxValFromSlot(index) : SwfAvm2Undefined.VALUE;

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
