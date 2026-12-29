package swf.avm2;

import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

/** Arena operations shared by the interpreter and the mixed compiler. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2ArenaOps {
	public static function activation(vm:SwfAvm2Runtime, sp:Int, body:SwfAbcModule.Avm2DecodedBody):Void {
		var act = vm.allocateObject(null, null, 'Activation$$${body.debugName}');
		act.bindNamedSlots(body.activationSlots);
		act.actGuardId = body.globalBodyId + 1;
		act.actIntSlotMask = body.actIntSlotMask;
		vm.vTags[sp] = SwfAvm2Value.TAG_OBJ;
		vm.vNums[sp] = 0.0;
		vm.vObjs[sp] = act;
	}

	public static function closure(vm:SwfAvm2Runtime, sp:Int, unit:Int, method:Int):Void {
		var frame = vm.current;
		var captured = frame.outerScopes.copy();
		for (si in frame.scopeBase...vm.scopeTop)
			captured.push(new SwfAvm2ScopeEntry(vm.sVals[si], vm.sWith[si] != 0));
		vm.vTags[sp] = SwfAvm2Value.TAG_OBJ;
		vm.vNums[sp] = 0.0;
		vm.vObjs[sp] = new SwfAvm2Function(vm, null, method, null, unit, null, null, -1, captured);
	}

	public static function newObject(vm:SwfAvm2Runtime, sp:Int, a:Int):Void {
		var object = new SwfAvm2Record();
		var baseObj = sp - (a << 1);
		for (i in 0...a) {
			var kIdx = baseObj + (i << 1);
			if (vm.vTags[kIdx + 1] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
			object.setShapePropUnboxed(vm.stringAt(kIdx), vm.vTags[kIdx + 1], vm.vNums[kIdx + 1], vm.vObjs[kIdx + 1]);
		}
		sp = baseObj;
		vm.vTags[sp] = SwfAvm2Value.TAG_OBJ;
		vm.vNums[sp] = 0.0;
		vm.vObjs[sp] = object;
	}

	public static function newArray(vm:SwfAvm2Runtime, sp:Int, a:Int):Void {
		var baseArr = sp - a;
		var values:Array<Dynamic>;
		#if hl
		var allInts = true;
		for (i in 0...a) {
			if (vm.vTags[baseArr + i] != SwfAvm2Value.TAG_INT) { allInts = false; break; }
		}
		if (allInts) {
			values = SwfAvm2Array.allocDenseInts(a);
			var aiNew = SwfAvm2Array.asDenseI32(values);
			for (i in 0...a)
				SwfAvm2Array.setFast(aiNew, i, Std.int(vm.vNums[baseArr + i]));
		} else {
			values = [];
			values.resize(a);
			for (i in 0...a)
				values[i] = vm.boxAt(baseArr + i);
		}
		#else
		values = [];
		values.resize(a);
		for (i in 0...a)
			values[i] = vm.boxAt(baseArr + i);
		#end
		sp = baseArr;
		vm.vTags[sp] = SwfAvm2Value.TAG_OBJ;
		vm.vNums[sp] = 0.0;
		vm.vObjs[sp] = values;
	}

	public static function hasNext2(vm:SwfAvm2Runtime, sp:Int, a:Int, b:Int):Void {
		var objR = vm.current.regBase + a;
		var idxR = vm.current.regBase + b;
		var target = a >= 0 && a < vm.current.regCount ? vm.boxAt(objR) : null;
		var totalLen = vm.enumerableCount(target);
		var nextIdx = (b >= 0 && b < vm.current.regCount ? vm.intAt(idxR) : 0) + 1;
		var hasMore = nextIdx <= totalLen;
		if (b >= 0 && b < vm.current.regCount) {
			vm.vTags[idxR] = SwfAvm2Value.TAG_INT;
			vm.vNums[idxR] = hasMore ? (nextIdx : Float) : 0.0;
			vm.vObjs[idxR] = null;
		}
		if (!hasMore && a >= 0 && a < vm.current.regCount) {
			vm.vTags[objR] = SwfAvm2Value.TAG_NULL;
			vm.vNums[objR] = 0.0;
			vm.vObjs[objR] = null;
		}
		vm.vTags[sp] = SwfAvm2Value.TAG_BOOL;
		vm.vNums[sp] = hasMore ? 1.0 : 0.0;
		vm.vObjs[sp] = null;
	}

	public static function hasNext(vm:SwfAvm2Runtime, sp:Int):Void {
		var curIdx = vm.intAt(sp - 1);
		var target = vm.boxAt(sp - 2);
		var totalLen = vm.enumerableCount(target);
		sp--;
		vm.vTags[sp - 1] = SwfAvm2Value.TAG_INT;
		vm.vNums[sp - 1] = curIdx < totalLen ? ((curIdx + 1) : Float) : 0.0;
		vm.vObjs[sp - 1] = null;
	}

	public static function nextName(vm:SwfAvm2Runtime, sp:Int):Void {
		var idx = vm.intAt(sp - 1) - 1;
		var target = vm.boxAt(sp - 2);
		sp--;
		if (Std.isOfType(target, Array) || Std.isOfType(target, SwfAvm2Vector) || Std.isOfType(target, SwfAvm2ByteArray)) {
			vm.vTags[sp - 1] = SwfAvm2Value.TAG_INT;
			vm.vNums[sp - 1] = (idx : Float);
			vm.vObjs[sp - 1] = null;
		} else if (Std.isOfType(target, SwfAvm2Dictionary)) {
			vm.writeBoxedAt(sp - 1, (cast target : SwfAvm2Dictionary).keyAt(idx));
		} else {
			var keys = vm.enumerableKeys(target);
			vm.writeBoxedAt(sp - 1, keys != null && idx >= 0 && idx < keys.length ? keys[idx] : null);
		}
	}

	public static function nextValue(vm:SwfAvm2Runtime, sp:Int):Void {
		var idx = vm.intAt(sp - 1) - 1;
		var target = vm.boxAt(sp - 2);
		sp--;
		if (Std.isOfType(target, Array)) {
			var items:Array<Dynamic> = cast target;
			vm.writeBoxedAt(sp - 1, idx >= 0 && idx < items.length ? items[idx] : SwfAvm2Undefined.VALUE);
		} else if (Std.isOfType(target, SwfAvm2Vector)) {
			var vecN:SwfAvm2Vector = cast target;
			vm.writeBoxedAt(sp - 1, idx >= 0 && idx < vecN.getLength() ? vecN.getAt(idx) : SwfAvm2Undefined.VALUE);
		} else if (Std.isOfType(target, SwfAvm2Dictionary)) {
			vm.writeBoxedAt(sp - 1, (cast target : SwfAvm2Dictionary).valueAt(idx));
		} else if (Std.isOfType(target, SwfAvm2ByteArray)) {
			vm.writeBoxedAt(sp - 1, (cast target : SwfAvm2ByteArray).getAt(idx));
		} else if (Std.isOfType(target, SwfAvm2XmlList)) {
			var xl:SwfAvm2XmlList = cast target;
			vm.writeBoxedAt(sp - 1, idx >= 0 && idx < xl.items.length ? xl.items[idx] : SwfAvm2Undefined.VALUE);
		} else if (Std.isOfType(target, SwfAvm2Xml)) {
			vm.writeBoxedAt(sp - 1, idx == 0 ? target : SwfAvm2Undefined.VALUE);
		} else {
			var keys = vm.enumerableKeys(target);
			vm.current.sp = sp - 1;
			var nv = keys != null && idx >= 0 && idx < keys.length ? vm.getProperty(target, keys[idx]) : SwfAvm2Undefined.VALUE;
			vm.writeBoxedAt(sp - 1, nv);
		}
	}

	public static function applyType(vm:SwfAvm2Runtime, sp:Int, count:Int):Void {
		var element = count > 0 ? vm.runtimeTypeObjectToName(vm.boxAt(sp - count)) : "*";
		var dst = sp - count - 1;
		vm.vTags[dst] = SwfAvm2Value.TAG_OBJ;
		vm.vNums[dst] = 0.0;
		vm.vObjs[dst] = new SwfAvm2VectorType(vm, element);
	}

	static inline function writeBool(vm:SwfAvm2Runtime, dst:Int, value:Bool):Void {
		vm.vTags[dst] = SwfAvm2Value.TAG_BOOL;
		vm.vNums[dst] = value ? 1.0 : 0.0;
		vm.vObjs[dst] = null;
	}

	public static function contains(vm:SwfAvm2Runtime, sp:Int):Void {
		var obj = vm.boxAt(sp - 1);
		var dict = Std.downcast(obj, SwfAvm2Dictionary);
		writeBool(vm, sp - 2, dict != null ? dict.exists(vm.boxAt(sp - 2)) : vm.hasProperty(obj, vm.stringAt(sp - 2)));
	}

	public static function remove(vm:SwfAvm2Runtime, sp:Int, body:SwfAbcModule.Avm2DecodedBody, a:Int):Int {
		var nk = body.namePool[a];
		if (body.nameStaticFlags[a] == 0 && nk.match(RLate(_)) && vm.vTags[sp - 2] == SwfAvm2Value.TAG_OBJ) {
			var dict = Std.downcast(vm.vObjs[sp - 2], SwfAvm2Dictionary);
			if (dict != null) {
				var key = vm.boxAt(sp - 1);
				dict.dirtyGen = vm.bumpDirtyGen();
				writeBool(vm, sp - 2, dict.remove(key));
				return sp - 1;
			}
		}
		var name:String;
		if (body.nameStaticFlags[a] != 0) name = body.nameLocals[a];
		else {
			name = vm.popRuntimeNameFromArena(sp, nk);
			sp = vm.runtimePopAdjustedSp;
		}
		vm.refMutatedSinceGc = true;
		writeBool(vm, sp - 1, vm.deleteProperty(vm.boxAt(sp - 1), name));
		return sp;
	}

	static inline function isIndex(vm:SwfAvm2Runtime, key:Int):Bool {
		var tag = vm.vTags[key];
		var n = vm.vNums[key];
		return tag == SwfAvm2Value.TAG_INT || (tag == SwfAvm2Value.TAG_FLOAT && n >= -2147483648.0
			&& n <= 2147483647.0 && Math.floor(n) == n);
	}

	/** RLate has one runtime key. Dictionary keys preserve identity. On a
	 * miss leave the operand stack untouched for normal name resolution. */
	public static function tryReadLate(vm:SwfAvm2Runtime, sp:Int):Bool {
		var dst = sp - 2;
		if (vm.vTags[dst] != SwfAvm2Value.TAG_OBJ) return false;
		var obj = vm.vObjs[dst];
		var key = sp - 1;
		if (isIndex(vm, key)) {
			var idx = Std.int(vm.vNums[key]);
			var vec = Std.downcast(obj, SwfAvm2Vector);
			if (vec != null) {
				vm.current.sp = dst;
				if (vec.isIntVec) {
					var value = vec.getIntAt(idx);
					vm.vTags[dst] = SwfAvm2Value.TAG_INT;
					vm.vNums[dst] = value;
					vm.vObjs[dst] = null;
				} else if (vec.isScalarNumericVec) {
					var value = vec.getFloatAt(idx);
					vm.vTags[dst] = SwfAvm2Value.TAG_FLOAT;
					vm.vNums[dst] = value;
					vm.vObjs[dst] = null;
				} else vm.writeBoxedAt(dst, vec.getAt(idx));
				return true;
			}
			if (idx >= 0 && Std.isOfType(obj, Array)) {
				var arr:Array<Dynamic> = cast obj;
				if (idx >= arr.length) {
					vm.vTags[dst] = SwfAvm2Value.TAG_UNDEFINED;
					vm.vNums[dst] = 0.0;
					vm.vObjs[dst] = null;
					return true;
				}
				#if hl
				var dense = SwfAvm2Array.asDenseI32(arr);
				if (dense != null) {
					vm.vTags[dst] = SwfAvm2Value.TAG_INT;
					vm.vNums[dst] = SwfAvm2Array.getFast(dense, idx);
					vm.vObjs[dst] = null;
					return true;
				}
				var boxed = SwfAvm2Array.asArrayObj(arr);
				if (boxed != null) {
					vm.writeFastObjElemAt(dst, SwfAvm2Array.getObjElemFast(boxed, idx));
					return true;
				}
				#end
				vm.writeBoxedAt(dst, arr[idx]);
				return true;
			}
			if (idx >= 0 && Std.isOfType(obj, SwfAvm2ByteArray)) {
				vm.writeBoxedAt(dst, (cast obj : SwfAvm2ByteArray).getAt(idx));
				return true;
			}
		}
		var dict = Std.downcast(obj, SwfAvm2Dictionary);
		if (dict != null) {
			dict.readFromArena(vm, key, dst);
			return true;
		}
		return false;
	}

	public static function tryWriteLate(vm:SwfAvm2Runtime, sp:Int):Bool {
		var dst = sp - 3;
		if (vm.vTags[dst] != SwfAvm2Value.TAG_OBJ) return false;
		var obj = vm.vObjs[dst];
		var key = sp - 2;
		var src = sp - 1;
		if (isIndex(vm, key)) {
			var idx = Std.int(vm.vNums[key]);
			var vec = Std.downcast(obj, SwfAvm2Vector);
			if (vec != null) {
				vm.current.sp = dst;
				if (vec.isIntVec) vec.setIntAt(idx, vm.intAt(src));
				else if (vec.isFloatVec) vec.setFloatAt(idx, vm.numAt(src));
				else {
					vm.refMutatedSinceGc = true;
					vec.setAt(idx, vm.boxAt(src));
				}
				return true;
			}
			if (idx >= 0 && idx < 1000000 && Std.isOfType(obj, Array)) {
				var arr:Array<Dynamic> = cast obj;
				#if hl
				var dense = SwfAvm2Array.asDenseI32(arr);
				if (dense != null) {
					if (vm.vTags[src] == SwfAvm2Value.TAG_INT && idx <= dense.length) {
						var value = SwfAvm2Builtins.floatToInt32Fast(vm.vNums[src]);
						if (idx == dense.length) dense.push(value);
						else SwfAvm2Array.setFast(dense, idx, value);
						return true;
					}
					SwfAvm2Array.ensureBoxed(arr);
				}
				#end
				if (vm.vTags[src] == SwfAvm2Value.TAG_OBJ || (idx < arr.length && arr[idx] != null)) vm.refMutatedSinceGc = true;
				var value = vm.boxAt(src);
				while (arr.length <= idx) arr.push(SwfAvm2Undefined.VALUE);
				arr[idx] = value;
				return true;
			}
			if (idx >= 0 && Std.isOfType(obj, SwfAvm2ByteArray)) {
				(cast obj : SwfAvm2ByteArray).setAt(idx, vm.intAt(src));
				return true;
			}
		}
		var dict = Std.downcast(obj, SwfAvm2Dictionary);
		if (dict != null) {
			vm.refMutatedSinceGc = true;
			dict.dirtyGen = vm.bumpDirtyGen();
			dict.set(vm.boxAt(key), vm.boxAt(src));
			return true;
		}
		return false;
	}
}
