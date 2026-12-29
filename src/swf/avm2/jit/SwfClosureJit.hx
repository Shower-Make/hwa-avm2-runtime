package swf.avm2.jit;

#if hl
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Undefined;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.jit.SwfAbcToHlJit.JitValKind;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
import swf.avm2.jit.SwfAbcToHlJit.SwfRegMethod;

typedef ClosureJitEntry = {
	final bundle:SwfClassJitBundle;
	final actNumMask:Int;
	final outerNumMask:Int;
	final hasOuter:Bool;
	final fastMode:Int;
	final retKind:Int;
	final retTag:Int;
};

private typedef LexSlotBinding = {
	final isOuter:Bool;
	final slotId:Int;
	final traitTypeCode:Int;
};

/**
 * Compiles AS3 lexical closures (`NEW_FUNCTION` with captured `Activation` and/or sealed `this`
 * scopes) directly to native SLJIT machine code and executes them in C (`invoke_closure_fast`
 * or `ROP_CALL_CLOSURE` direct SLJIT-to-SLJIT jump) without pushing an `ArenaFrame`, touching
 * `scopeTop`, boxing `Array<Dynamic>`, or entering an interpreter loop.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfClosureJit {
	public static final MISS_SENTINEL:Dynamic = {};
	static inline var TAG_SCOPE_BASE:Int = 1000;
	static inline var MAX_CLOSURE_OPS:Int = 256;

	public static inline function tryInvokeArena(vm:SwfAvm2Runtime, fn:SwfAvm2Function, body:Avm2DecodedBody, argBase:Int, nargs:Int, dstIdx:Int):Bool {
		return (vm.jitEnabled && fn._closureJitState >= 0 && body != null && nargs == body.paramCount && vm.remaining >= 64)
			? invokeArenaBody(vm, fn, body, argBase, nargs, dstIdx)
			: false;
	}

	static function invokeArenaBody(vm:SwfAvm2Runtime, fn:SwfAvm2Function, body:Avm2DecodedBody, argBase:Int, nargs:Int, dstIdx:Int):Bool {
		if (fn._closureJitState == 0 && !prepare(vm, fn, body, argBase, nargs))
			return false;
		var bPtr = fn._closureBundle;
		if (bPtr == null)
			return false;
		var actObj = fn._closureActObj;
		var actHdr:hl.Bytes = null;
		if (actObj != null) {
			if (actObj.disposed || actObj.hasRawMapEntries() || actObj.shape.propCount != 0 || actObj.hasInstanceAccessors)
				return false;
			actHdr = actObj.jitHdr != null ? actObj.jitHdr : actObj.ensureJitHeader();
		}
		var outerObj = fn._closureOuterObj;
		var outerHdr:hl.Bytes = null;
		if (outerObj != null) {
			if (outerObj.disposed || outerObj.hasDynamicProps || outerObj.hasInstanceAccessors || outerObj.clip != null)
				return false;
			outerHdr = outerObj.jitHdr != null ? outerObj.jitHdr : outerObj.ensureJitHeader();
		}
		var startGas = vm.remaining;
		var depth = vm.current == null ? 0 : vm.current.depth;
		if (depth >= SwfAvm2Runtime.DEPTH_LIMIT)
			throw new SwfAvm2Runtime.Avm2VmTrap("call depth limit exceeded");
		var state = vm.jitVmState;
		state.setI32(0, startGas);
		state.setI32(4, depth);
		state.setI32(8, 0);
		var rc = SwfSljitNative.rawInvokeClosureFast(
			bPtr, 0, actHdr, fn._closureActNumMask,
			outerObj, outerHdr, fn._closureOuterNumMask,
			state, vm.vTagsBytes, vm.vNumsBytes,
			argBase, nargs, dstIdx
		);
		if (rc < 0)
			return false;
		var endGas = state.getI32(0);
		if (startGas > endGas)
			vm.totalInstructionsExecuted += (startGas - endGas);
		vm.remaining = endGas;
		if ((rc & 0x10) != 0 && actObj != null)
			actObj.dirtyGen = ++vm.dirtyCounter;
		if ((rc & 0x20) != 0 && outerObj != null) {
			if (outerHdr != null) outerHdr.setI32(4, 0);
			outerObj.dirtyGen = ++vm.dirtyCounter;
		}
		if ((rc & 0x100) != 0)
			vm.raiseJitTrap(rc & 0xFF, depth);
		var outTag = rc & 0xF;
		vm.retTag = outTag;
		vm.retNum = outTag == V.TAG_NULL ? 0.0 : state.getF64(16);
		vm.retObj = null;
		if (dstIdx >= 0)
			vm.vObjs[dstIdx] = null;
		return true;
	}

	public static function tryCallBoxed(vm:SwfAvm2Runtime, fn:SwfAvm2Function, args:Null<Array<Dynamic>>):Dynamic {
		if (fn._closureJitState < 0 || fn.methodIndex == null)
			return MISS_SENTINEL;
		var body = fn._cachedBody;
		if (body == null)
			fn._cachedBody = body = vm.module.getDecodedBody(fn.unitIndex, fn.methodIndex);
		if (body == null) {
			fn._closureJitState = -1;
			return MISS_SENTINEL;
		}
		var argc = args == null ? 0 : args.length;
		if (argc != body.paramCount || argc > 8)
			return MISS_SENTINEL;
		if (vm.current == null)
			vm.remaining = vm.instructionLimit;
		if (vm.remaining < 64)
			return MISS_SENTINEL;
		var argStart = vm.current == null ? 0 : vm.current.sp;
		if (argStart + argc + 8 >= vm.arenaCap)
			vm.ensureArenaCapacity(argStart + argc + 16);
		for (i in 0...argc)
			vm.writeBoxedAt(argStart + i, args[i]);
		if (!tryInvokeArena(vm, fn, body, argStart, argc, -1))
			return MISS_SENTINEL;
		var result:Dynamic = vm.retTag == V.TAG_UNDEFINED ? null : SwfAvm2Runtime.boxFromValues(vm.retTag, vm.retNum, null);
		if (vm.current == null) {
			vm.retTag = V.TAG_NULL;
			vm.retNum = 0.0;
			vm.retObj = null;
		}
		return result;
	}

	static function prepare(vm:SwfAvm2Runtime, fn:SwfAvm2Function, body:Avm2DecodedBody, argBase:Int, nargs:Int):Bool {
		var paramKinds:Array<Int> = [];
		var paramTags:Array<Int> = [];
		for (i in 0...nargs) {
			var tc = body.paramTypeCodes[i];
			var st = vm.vTags[argBase + i];
			switch (tc) {
				case V.TYPE_INT:
					paramKinds.push(JitValKind.JInt);
					paramTags.push(V.TAG_INT);
				case V.TYPE_NUMBER, V.TYPE_UINT:
					paramKinds.push(JitValKind.JFloat);
					paramTags.push(V.TAG_FLOAT);
				case V.TYPE_BOOL:
					paramKinds.push(JitValKind.JBool);
					paramTags.push(V.TAG_BOOL);
				case V.TYPE_ANY, V.TYPE_OBJECT:
					if (st == V.TAG_INT) {
						paramKinds.push(JitValKind.JInt);
						paramTags.push(V.TAG_INT);
					} else if (st == V.TAG_FLOAT) {
						paramKinds.push(JitValKind.JFloat);
						paramTags.push(V.TAG_FLOAT);
					} else if (st == V.TAG_BOOL) {
						paramKinds.push(JitValKind.JBool);
						paramTags.push(V.TAG_BOOL);
					} else {
						return false;
					}
				default:
					fn._closureJitState = -1;
					return false;
			}
		}
		return prepareWithParamKinds(vm, fn, body, paramKinds, paramTags) != null;
	}

	public static function prepareWithParamKinds(
		vm:SwfAvm2Runtime,
		fn:SwfAvm2Function,
		body:Avm2DecodedBody,
		paramKinds:Array<Int>,
		paramTags:Array<Int>
	):Null<ClosureJitEntry> {
		if (body.opCount < 2 || body.opCount > MAX_CLOSURE_OPS || body.handlers.length != 0
			|| body.needsRest || body.needsArguments || body.paramCount > 8 || body.numRegs > 30
			|| fn.capturedScopes == null || fn.capturedScopes.length == 0
			|| paramKinds.length != body.paramCount) {
			fn._closureJitState = -1;
			return null;
		}
		var unit = fn.unitIndex >= 0 && fn.unitIndex < vm.module.units.length ? vm.module.units[fn.unitIndex] : null;
		if (unit == null) {
			fn._closureJitState = -1;
			return null;
		}
		for (se in fn.capturedScopes) {
			if (se == null || se.isWith || !Std.isOfType(se.value, SwfAvm2Object)) {
				fn._closureJitState = -1;
				return null;
			}
		}

		// Scan body for referenced lexical names & verify opcode eligibility
		var t = body.tape;
		var n = body.opCount;
		var lexByNameIdx = new Map<Int, LexSlotBinding>();
		var actObj:Null<SwfAvm2Object> = null;
		var outerObj:Null<SwfAvm2Object> = null;

		function resolveName(nameIdx:Int, isWrite:Bool):Null<LexSlotBinding> {
			if (nameIdx < 0 || nameIdx >= body.nameLocals.length || body.nameStaticFlags[nameIdx] == 0)
				return null;
			var existing = lexByNameIdx.get(nameIdx);
			if (existing != null)
				return existing;
			var nm = body.nameLocals[nameIdx];
			var si = fn.capturedScopes.length - 1;
			while (si >= 0) {
				var obj:SwfAvm2Object = cast fn.capturedScopes[si].value;
				if (obj == vm.global)
					return null;
				if (obj.nameSlots != null) {
					if (obj.disposed || obj.hasRawMapEntries() || obj.shape.propCount != 0 || obj.hasInstanceAccessors)
						return null;
					var sid = obj.nameSlots.get(nm);
					if (sid != null) {
						if (sid < 1 || sid > 30)
							return null;
						var curTag = sid < obj.slotTags.length ? obj.slotTags[sid] : V.TAG_UNSET;
						if (curTag != V.TAG_INT && curTag != V.TAG_FLOAT)
							return null;
						if (actObj == null) actObj = obj;
						else if (actObj != obj) return null;
						var actTc = ((obj.actIntSlotMask & (1 << sid)) != 0 && curTag == V.TAG_INT) ? V.TYPE_INT : V.TYPE_ANY;
						var b:LexSlotBinding = {isOuter: false, slotId: sid, traitTypeCode: actTc};
						lexByNameIdx.set(nameIdx, b);
						return b;
					}
				} else if (obj.classInfo != null) {
					var cls = obj.classInfo;
					if (obj.disposed || !cls.isSealed || obj.isStaticContainer || obj.clip != null
						|| obj.hasDynamicProps || obj.hasInstanceAccessors || obj.uiPeer != null)
						return null;
					if (cls.getters.exists(nm) || cls.setters.exists(nm) || cls.methods.exists(nm) || vm.nativeMethod(obj, nm) != null)
						return null;
					var trait = cls.slotsByName.get(nm);
					if (trait != null) {
						var sid = trait.slotId;
						if (sid < 1 || sid > 30)
							return null;
						var tc = trait.typeCode;
						if (tc != V.TYPE_INT && tc != V.TYPE_NUMBER && !(!isWrite && tc == V.TYPE_UINT))
							return null;
						if (isWrite && trait.isConst)
							return null;
						var curTag = sid < obj.slotTags.length ? obj.slotTags[sid] : V.TAG_UNSET;
						if (curTag != V.TAG_INT && curTag != V.TAG_FLOAT)
							return null;
						if (outerObj == null) outerObj = obj;
						else if (outerObj != obj) return null;
						var b:LexSlotBinding = {isOuter: true, slotId: sid, traitTypeCode: tc};
						lexByNameIdx.set(nameIdx, b);
						return b;
					}
				} else {
					return null;
				}
				si--;
			}
			return null;
		}

		for (pc in 0...n) {
			var idx = pc << 2;
			var op = t[idx];
			var a = t[idx + 1];
			switch (op) {
				case Op.GET_LEX:
					if (resolveName(a, false) == null) { fn._closureJitState = -1; return null; }
				case Op.FIND_PROP, Op.SET_PROP:
					if (resolveName(a, true) == null) { fn._closureJitState = -1; return null; }
				case Op.NOP, Op.COERCE_ANY, Op.DUP, Op.POP, Op.SWAP,
					Op.GET_LOCAL, Op.SET_LOCAL, Op.INCR_LOCAL, Op.DECR_LOCAL, Op.KILL_REG,
					Op.PUSH_INT, Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN, Op.PUSH_TRUE, Op.PUSH_FALSE,
					Op.OP_ADD, Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD,
					Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL,
					Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR, Op.OP_BITNOT,
					Op.OP_NEG, Op.OP_INEG, Op.OP_INCR, Op.OP_DECR, Op.OP_IINCR, Op.OP_IDECR,
					Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16,
					Op.CONVERT_INT, Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.CONVERT_BOOL, Op.OP_NOT,
					Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE,
					Op.JUMP, Op.RET_VALUE, Op.RET_VOID:
				default:
					fn._closureJitState = -1;
					return null;
			}
		}

		// Build signature key for unit-level SLJIT bundle deduplication across closure instances & VMs
		var outerVt = outerObj != null ? outerObj.classInfo.vtableId : 0;
		var keyBuf = new StringBuf();
		keyBuf.add(body.globalBodyId);
		keyBuf.addChar("|".code);
		keyBuf.add(outerVt);
		for (pk in paramKinds) {
			keyBuf.addChar(",".code);
			keyBuf.add(pk);
		}
		for (pc in 0...n) {
			var op = t[pc << 2];
			if (op == Op.GET_LEX || op == Op.SET_PROP || op == Op.FIND_PROP) {
				var ni = t[(pc << 2) + 1];
				var b = lexByNameIdx.get(ni);
				keyBuf.addChar(";".code);
				keyBuf.add(ni);
				keyBuf.addChar(":".code);
				keyBuf.add(b.isOuter ? 1 : 0);
				keyBuf.addChar(":".code);
				keyBuf.add(b.slotId);
				keyBuf.addChar(":".code);
				keyBuf.add(b.traitTypeCode);
			}
		}
		var cacheKey = keyBuf.toString();
		if (unit.closureJitMap == null)
			unit.closureJitMap = new Map();
		if (unit.closureJitMap.exists(cacheKey)) {
			var cached = unit.closureJitMap.get(cacheKey);
			if (cached == null) {
				fn._closureJitState = -1;
				return null;
			}
			bindToFunction(fn, cached, actObj, outerObj);
			return cached;
		}

		var compiled = compileBody(body, paramKinds, paramTags, lexByNameIdx, outerVt);
		unit.closureJitMap.set(cacheKey, compiled);
		if (compiled == null) {
			fn._closureJitState = -1;
			return null;
		}
		bindToFunction(fn, compiled, actObj, outerObj);
		return compiled;
	}

	static function bindToFunction(fn:SwfAvm2Function, entry:ClosureJitEntry, actObj:Null<SwfAvm2Object>, outerObj:Null<SwfAvm2Object>):Void {
		var actHdr = actObj != null ? actObj.ensureJitHeader() : null;
		var boundOuter = entry.hasOuter ? outerObj : null;
		var outerHdr = boundOuter != null ? boundOuter.ensureJitHeader() : null;
		fn._closureBundle = entry.bundle.sljitHandle;
		fn._closureActObj = actObj;
		fn._closureOuterObj = boundOuter;
		fn._closureActNumMask = entry.actNumMask;
		fn._closureOuterNumMask = entry.outerNumMask;
		if (fn._closureFastHdr == null)
			fn._closureFastHdr = new hl.Bytes(64);
		SwfSljitNative.ensureClosureCalibrated(fn, fn._closureFastHdr);
		SwfSljitNative.fillClosureHeader(
			fn._closureFastHdr,
			entry.bundle.sljitHandle,
			actHdr,
			boundOuter,
			outerHdr,
			entry.actNumMask,
			entry.outerNumMask,
			entry.fastMode
		);
		fn._closureJitState = 1;
	}

	/**
	 * Returns true iff the value on top of stack after `pc` is strictly consumed within the same
	 * straight-line basic block (after at most 4 chained int32 +/- operations) by an AS3 `ToInt32`
	 * truncating operator (`CONVERT_INT`, `OP_AND`, `OP_OR`, `OP_XOR`, `OP_SHL`, `OP_SHR`).
	 * Since `|sum of <= 5 int32s| <= 5 * 2^31 < 2^53`, float64 has zero rounding before `ToInt32`,
	 * making 32-bit two's complement `ADD_I` / `SUB_I` mathematically bit-exact.
	 */
	public static function resultTruncatedToInt32(
		t:Array<Int>,
		targets:Array<Bool>,
		localTags:Array<Int>,
		lexMap:Map<Int, LexSlotBinding>,
		startPc:Int,
		n:Int
	):Bool {
		var rel = 0;
		var adds = 1;
		var q = startPc;
		while (q < n && !targets[q]) {
			var qIdx = q << 2;
			var qOp = t[qIdx], qA = t[qIdx + 1];
			switch (qOp) {
				case Op.NOP, Op.COERCE_ANY:
				case Op.PUSH_INT:
					rel++;
					if (rel > 3) return false;
				case Op.GET_LOCAL:
					if (qA < 1 || qA >= localTags.length || localTags[qA] != V.TAG_INT) return false;
					rel++;
					if (rel > 3) return false;
				case Op.GET_LEX:
					var lb = lexMap.get(qA);
					if (lb == null || lb.traitTypeCode != V.TYPE_INT) return false;
					rel++;
					if (rel > 3) return false;
				case Op.CONVERT_INT:
					return rel == 0;
				case Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR:
					return rel == 0 || rel == 1;
				case Op.OP_ADD, Op.OP_SUB:
					if (rel != 1 || adds >= 4) return false;
					rel = 0;
					adds++;
				default:
					return false;
			}
			q++;
		}
		return false;
	}

	static function compileBody(
		body:Avm2DecodedBody,
		userParamKinds:Array<Int>,
		userParamTags:Array<Int>,
		lexMap:Map<Int, LexSlotBinding>,
		outerVt:Int
	):Null<ClosureJitEntry> {
		var t = body.tape;
		var n = body.opCount;
		var hasOuter = outerVt > 0;
		var actNumMask = 0;
		var outerNumMask = 0;
		for (_ => b in lexMap) {
			if (b.isOuter) outerNumMask |= (1 << b.slotId);
			else actNumMask |= (1 << b.slotId);
		}

		// 1. CFG reachability, stack height verification & jump targets
		var heights = [for (_ in 0...n) -1];
		var targets = [for (_ in 0...n) false];
		var reachable = [for (_ in 0...n) false];
		var todo = [0];
		heights[0] = 0;
		while (todo.length > 0) {
			var pc = todo.pop();
			reachable[pc] = true;
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var pops = 0, pushes = 0, isRet = false, jumpTo = -1, isUncondJump = false;
			switch (op) {
				case Op.NOP, Op.KILL_REG, Op.INCR_LOCAL, Op.DECR_LOCAL:
				case Op.COERCE_ANY, Op.CONVERT_INT, Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.CONVERT_BOOL, Op.OP_NOT,
					Op.OP_NEG, Op.OP_INEG, Op.OP_BITNOT, Op.OP_INCR, Op.OP_DECR, Op.OP_IINCR, Op.OP_IDECR,
					Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
					pops = 1; pushes = 1;
				case Op.DUP: pops = 1; pushes = 2;
				case Op.POP: pops = 1; pushes = 0;
				case Op.SWAP: pops = 2; pushes = 2;
				case Op.GET_LOCAL:
					if (a < 1 || a >= body.numRegs) return null;
					pushes = 1;
				case Op.SET_LOCAL:
					if (a < 1 || a >= body.numRegs) return null;
					pops = 1;
				case Op.PUSH_INT, Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN, Op.PUSH_TRUE, Op.PUSH_FALSE,
					Op.GET_LEX, Op.FIND_PROP:
					pushes = 1;
				case Op.SET_PROP:
					pops = 2;
				case Op.OP_ADD, Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD,
					Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL,
					Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR,
					Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
					pops = 2; pushes = 1;
				case Op.JUMP:
					if (a < 0 || a >= n || b < Op.J_ALWAYS || b > Op.J_NOTGTE) return null;
					pops = b == Op.J_ALWAYS ? 0 : (b <= Op.J_FALSE ? 1 : 2);
					jumpTo = a;
					isUncondJump = (b == Op.J_ALWAYS);
					targets[a] = true;
				case Op.RET_VALUE:
					pops = 1; isRet = true;
				case Op.RET_VOID:
					isRet = true;
				default:
					return null;
			}
			var h = heights[pc] - pops;
			if (h < 0 || h + pushes > body.maxStack + 2) return null;
			h += pushes;
			if (isRet && h != 0) return null;
			var nexts:Array<Int> = [];
			if (!isRet && !isUncondJump) nexts.push(pc + 1);
			if (jumpTo >= 0) nexts.push(jumpTo);
			for (to in nexts) {
				if (to < 0 || to >= n) return null;
				if (heights[to] < 0) {
					heights[to] = h;
					todo.push(to);
				} else if (heights[to] != h) {
					return null;
				}
			}
		}
		for (pc in 0...n)
			if (targets[pc] && heights[pc] != 0)
				return null;

		// 2. Definite-assignment & scalar type inference for local registers 1..numRegs-1
		var paramMask = 0;
		var localTags = [for (_ in 0...body.numRegs) 0];
		localTags[0] = -1;
		for (i in 0...userParamTags.length) {
			localTags[1 + i] = userParamTags[i];
			paramMask |= (1 << (1 + i));
		}
		var assigned = [for (_ in 0...n) -1];
		assigned[0] = paramMask;
		var dTodo = [0];
		while (dTodo.length > 0) {
			var pc = dTodo.pop();
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var out = assigned[pc];
			switch (op) {
				case Op.SET_LOCAL, Op.INCR_LOCAL, Op.DECR_LOCAL: out |= (1 << a);
				case Op.KILL_REG: out &= ~(1 << a);
				default:
			}
			var nexts:Array<Int> = [];
			if (op == Op.JUMP) {
				nexts.push(a);
				if (b != Op.J_ALWAYS) nexts.push(pc + 1);
			} else if (op != Op.RET_VALUE && op != Op.RET_VOID) {
				nexts.push(pc + 1);
			}
			for (to in nexts) {
				var merged = assigned[to] & out;
				if (assigned[to] != merged) {
					assigned[to] = merged;
					dTodo.push(to);
				}
			}
		}
		for (pc in 0...n) if (reachable[pc]) {
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			if ((op == Op.GET_LOCAL || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) && (assigned[pc] & (1 << a)) == 0)
				return null;
			if (op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) {
				var k = b == 0 ? V.TAG_FLOAT : V.TAG_INT;
				if (localTags[a] == 0) localTags[a] = k;
				else if (localTags[a] != k) localTags[a] = V.TAG_FLOAT;
			}
		}

		// Quick abstract simulation per straight-line basic block to infer SET_LOCAL types & return type
		var simStack:Array<Int> = [];
		var hasRetVoid = false;
		var hasRetVal = false;
		var allRetInt = true;
		var allRetBool = true;
		var usesAnyFloat = false;
		for (pass in 0...2) {
			simStack.resize(0);
			usesAnyFloat = false;
			for (pc in 0...n) {
				if (!reachable[pc]) continue;
				if (targets[pc]) simStack.resize(0);
				var idx = pc << 2;
				var op = t[idx], a = t[idx + 1], b = t[idx + 2];
				switch (op) {
					case Op.NOP, Op.COERCE_ANY, Op.KILL_REG:
					case Op.INCR_LOCAL, Op.DECR_LOCAL:
						if (localTags[a] == V.TAG_FLOAT || b == 0) usesAnyFloat = true;
					case Op.DUP: simStack.push(simStack[simStack.length - 1]);
					case Op.POP: simStack.pop();
					case Op.SWAP:
						var top = simStack.length - 1;
						var tmp = simStack[top]; simStack[top] = simStack[top - 1]; simStack[top - 1] = tmp;
					case Op.PUSH_INT: simStack.push(V.TAG_INT);
					case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN:
						usesAnyFloat = true;
						simStack.push(V.TAG_FLOAT);
					case Op.PUSH_TRUE, Op.PUSH_FALSE: simStack.push(V.TAG_BOOL);
					case Op.GET_LOCAL:
						var lt = localTags[a];
						var outT = lt <= 0 ? V.TAG_FLOAT : lt;
						if (outT == V.TAG_FLOAT) usesAnyFloat = true;
						simStack.push(outT);
					case Op.SET_LOCAL:
						var vt = simStack.pop();
						if (vt >= TAG_SCOPE_BASE) return null;
						if (a > userParamTags.length) {
							if (localTags[a] == 0) localTags[a] = vt;
							else if (localTags[a] != vt) {
								if ((localTags[a] == V.TAG_INT || localTags[a] == V.TAG_FLOAT)
									&& (vt == V.TAG_INT || vt == V.TAG_FLOAT)) {
									localTags[a] = V.TAG_FLOAT;
									usesAnyFloat = true;
								} else return null;
							}
						} else if (localTags[a] != vt) {
							if (!(localTags[a] == V.TAG_FLOAT && vt == V.TAG_INT))
								return null;
							usesAnyFloat = true;
						}
					case Op.FIND_PROP:
						simStack.push(TAG_SCOPE_BASE + a);
					case Op.GET_LEX:
						var lb = lexMap.get(a);
						var gt = lb.traitTypeCode == V.TYPE_INT ? V.TAG_INT : V.TAG_FLOAT;
						if (gt == V.TAG_FLOAT) usesAnyFloat = true;
						simStack.push(gt);
					case Op.SET_PROP:
						var vt = simStack.pop();
						var sc = simStack.pop();
						if (sc != TAG_SCOPE_BASE + a || vt >= TAG_SCOPE_BASE) return null;
						var slb = lexMap.get(a);
						if (slb.traitTypeCode == V.TYPE_INT) {
							if (vt == V.TAG_FLOAT) usesAnyFloat = true;
						} else if (vt != V.TAG_INT && vt != V.TAG_BOOL) {
							usesAnyFloat = true;
						}
					case Op.CONVERT_INT, Op.OP_INEG, Op.OP_BITNOT, Op.OP_IINCR, Op.OP_IDECR,
						Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
						if (simStack.pop() >= TAG_SCOPE_BASE) return null;
						simStack.push(V.TAG_INT);
					case Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
						if (simStack.pop() >= TAG_SCOPE_BASE) return null;
						usesAnyFloat = true;
						simStack.push(V.TAG_FLOAT);
					case Op.CONVERT_BOOL, Op.OP_NOT:
						var pvt = simStack.pop();
						if (pvt >= TAG_SCOPE_BASE) return null;
						if (pvt == V.TAG_FLOAT) usesAnyFloat = true;
						simStack.push(V.TAG_BOOL);
					case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR:
						if (simStack.pop() >= TAG_SCOPE_BASE || simStack.pop() >= TAG_SCOPE_BASE) return null;
						simStack.push(V.TAG_INT);
					case Op.OP_ADD, Op.OP_SUB:
						var rT = simStack.pop();
						var lT = simStack.pop();
						if (rT >= TAG_SCOPE_BASE || lT >= TAG_SCOPE_BASE) return null;
						if (lT == V.TAG_INT && rT == V.TAG_INT && resultTruncatedToInt32(t, targets, localTags, lexMap, pc + 1, n)) {
							simStack.push(V.TAG_INT);
						} else {
							usesAnyFloat = true;
							simStack.push(V.TAG_FLOAT);
						}
					case Op.OP_USHR, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
						if (simStack.pop() >= TAG_SCOPE_BASE || simStack.pop() >= TAG_SCOPE_BASE) return null;
						usesAnyFloat = true;
						simStack.push(V.TAG_FLOAT);
					case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
						var crT = simStack.pop(), clT = simStack.pop();
						if (crT >= TAG_SCOPE_BASE || clT >= TAG_SCOPE_BASE) return null;
						if (clT != V.TAG_INT || crT != V.TAG_INT) usesAnyFloat = true;
						simStack.push(V.TAG_BOOL);
					case Op.JUMP:
						var pops = b == Op.J_ALWAYS ? 0 : (b <= Op.J_FALSE ? 1 : 2);
						for (_ in 0...pops) {
							var jt = simStack.pop();
							if (jt >= TAG_SCOPE_BASE) return null;
							if (jt == V.TAG_FLOAT) usesAnyFloat = true;
						}
						if (simStack.length != 0) return null;
					case Op.RET_VALUE:
						var rt = simStack.pop();
						if (rt >= TAG_SCOPE_BASE || simStack.length != 0) return null;
						if (rt == V.TAG_FLOAT) usesAnyFloat = true;
						if (pass == 1) {
							if (hasRetVal && ((rt == V.TAG_BOOL) != allRetBool)) return null;
							hasRetVal = true;
							if (rt != V.TAG_INT) allRetInt = false;
							if (rt != V.TAG_BOOL) allRetBool = false;
						}
					case Op.RET_VOID:
						if (simStack.length != 0) return null;
						if (pass == 1) hasRetVoid = true;
					default:
						return null;
				}
			}
		}
		if (hasRetVoid && hasRetVal) return null;

		var retKind = !hasRetVal ? JitValKind.JVoid : (allRetInt ? JitValKind.JInt : (allRetBool ? JitValKind.JBool : JitValKind.JFloat));
		var retTag = !hasRetVal ? V.TAG_NULL : (allRetInt ? V.TAG_INT : (allRetBool ? V.TAG_BOOL : V.TAG_FLOAT));

		var fullParamKinds = userParamKinds.copy();
		var expectedVtables = [for (_ in 0...userParamKinds.length) 0];
		if (hasOuter) {
			fullParamKinds.push(JitValKind.JObj);
			expectedVtables.push(outerVt);
		}

		var rm = new SwfRegMethod(body.debugName, body.methodIndex, body, fullParamKinds, retKind, retTag, false, expectedVtables);
		rm.numPtrRegs = hasOuter ? 1 : 0;
		if (hasOuter)
			rm.usesObjRegs = true;

		// 3. Allocate RegIR registers: params first (matching invoke_closure_fast & helper_call_closure!), then locals, then operand stack
		var regSlot = [for (_ in 0...body.numRegs) -1];
		var nextI = 0;
		var nextF = 0;
		var allIntOrBoolParams = true;
		for (i in 0...userParamKinds.length) {
			var pk = userParamKinds[i];
			if (pk == JitValKind.JFloat) {
				regSlot[1 + i] = nextF++;
				usesAnyFloat = true;
				allIntOrBoolParams = false;
			} else {
				regSlot[1 + i] = nextI++;
			}
		}
		for (r in (1 + userParamKinds.length)...body.numRegs) {
			if (localTags[r] == 0) localTags[r] = V.TAG_INT;
			if (localTags[r] == V.TAG_FLOAT) {
				regSlot[r] = nextF++;
				usesAnyFloat = true;
			} else {
				regSlot[r] = nextI++;
			}
		}
		var scratchI0 = nextI++;
		var scratchI1 = nextI++;
		var scratchF0 = usesAnyFloat ? nextF++ : 0;
		var stackBaseI = nextI;
		var stackBaseF = nextF;
		var maxS = body.maxStack + 4;
		rm.numIntRegs = stackBaseI + maxS;
		rm.numFloatRegs = usesAnyFloat ? (stackBaseF + maxS) : 0;

		inline function emit(op:Int, d:Int = 0, a:Int = 0, bc:Int = 0):Void {
			rm.code.push(op); rm.code.push(d); rm.code.push(a); rm.code.push(bc);
		}
		inline function addIntConst(v:Int):Int {
			var idx = rm.intConsts.length;
			rm.intConsts.push(v);
			return idx;
		}
		inline function addFltConst(v:Float):Int {
			var idx = rm.floatConsts.length;
			rm.floatConsts.push(v);
			return idx;
		}
		inline function sI(depth:Int):Int return stackBaseI + depth;
		inline function sF(depth:Int):Int return stackBaseF + depth;

		// Identify basic block lengths for exact ROP_LABEL gas charging
		var blockEnd = [for (_ in 0...n) 0];
		var bStart = 0;
		for (pc in 0...n) {
			if (pc > bStart && targets[pc]) {
				blockEnd[bStart] = pc;
				bStart = pc;
			}
			var op = t[pc << 2];
			if (op == Op.JUMP || op == Op.RET_VALUE || op == Op.RET_VOID) {
				blockEnd[bStart] = pc + 1;
				bStart = pc + 1;
			}
		}
		if (bStart < n) blockEnd[bStart] = n;

		var pcOffsets = [for (_ in 0...n) -1];
		var fixups:Array<Int> = [];
		var stTags:Array<Int> = [];

		function toIntAt(depth:Int):Int {
			var tg = stTags[depth];
			if (tg == V.TAG_FLOAT) {
				emit(R.F2I, sI(depth), sF(depth));
				stTags[depth] = V.TAG_INT;
			} else if (tg == V.TAG_BOOL) {
				stTags[depth] = V.TAG_INT;
			}
			return sI(depth);
		}

		function toFltAt(depth:Int):Int {
			var tg = stTags[depth];
			if (tg == V.TAG_INT || tg == V.TAG_BOOL) {
				emit(R.I2F, sF(depth), sI(depth));
				stTags[depth] = V.TAG_FLOAT;
			}
			return sF(depth);
		}

		function toTruthIntAt(depth:Int):Int {
			var tg = stTags[depth];
			if (tg == V.TAG_FLOAT) {
				var zIdx = addFltConst(0.0);
				emit(R.CONST_F, scratchF0, zIdx);
				emit(R.CMP_F, scratchI0, sF(depth), scratchF0 | (R.CC_LT << 24));
				emit(R.CMP_F, scratchI1, sF(depth), scratchF0 | (R.CC_GT << 24));
				emit(R.OR_I, sI(depth), scratchI0, scratchI1);
				stTags[depth] = V.TAG_BOOL;
			}
			return sI(depth);
		}

		for (pc in 0...n) {
			if (!reachable[pc]) {
				if (blockEnd[pc] > pc && pc + 1 < n && blockEnd[pc + 1] == 0)
					blockEnd[pc + 1] = blockEnd[pc];
				continue;
			}
			if (targets[pc]) stTags.resize(0);
			pcOffsets[pc] = rm.code.length >> 2;
			if (blockEnd[pc] > pc) {
				var charge = 0;
				for (q in pc...blockEnd[pc]) if (reachable[q]) charge++;
				emit(R.LABEL, 0, charge);
			}
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var top = stTags.length;
			switch (op) {
				case Op.NOP, Op.COERCE_ANY:
				case Op.KILL_REG:
					if (a >= 1 && a < body.numRegs) {
						if (localTags[a] == V.TAG_FLOAT) emit(R.CONST_F, regSlot[a], addFltConst(0.0));
						else emit(R.CONST_I, regSlot[a], addIntConst(0));
					}
				case Op.DUP:
					var tg = stTags[top - 1];
					if (tg >= TAG_SCOPE_BASE) return null;
					if (tg == V.TAG_FLOAT) emit(R.MOV_F, sF(top), sF(top - 1));
					else emit(R.MOV_I, sI(top), sI(top - 1));
					stTags.push(tg);
				case Op.POP:
					stTags.pop();
				case Op.SWAP:
					var t1 = stTags[top - 2], t2 = stTags[top - 1];
					if (t1 >= TAG_SCOPE_BASE || t2 >= TAG_SCOPE_BASE) return null;
					if (t1 == V.TAG_FLOAT && t2 == V.TAG_FLOAT) {
						emit(R.MOV_F, scratchF0, sF(top - 2));
						emit(R.MOV_F, sF(top - 2), sF(top - 1));
						emit(R.MOV_F, sF(top - 1), scratchF0);
					} else if (t1 != V.TAG_FLOAT && t2 != V.TAG_FLOAT) {
						emit(R.MOV_I, scratchI0, sI(top - 2));
						emit(R.MOV_I, sI(top - 2), sI(top - 1));
						emit(R.MOV_I, sI(top - 1), scratchI0);
					} else if (t1 == V.TAG_FLOAT) {
						emit(R.MOV_F, sF(top - 1), sF(top - 2));
						emit(R.MOV_I, sI(top - 2), sI(top - 1));
					} else {
						emit(R.MOV_I, sI(top - 1), sI(top - 2));
						emit(R.MOV_F, sF(top - 2), sF(top - 1));
					}
					stTags[top - 2] = t2;
					stTags[top - 1] = t1;
				case Op.PUSH_INT:
					emit(R.CONST_I, sI(top), addIntConst(a));
					stTags.push(V.TAG_INT);
				case Op.PUSH_FLOAT, Op.PUSH_UINT:
					emit(R.CONST_F, sF(top), addFltConst(body.floatConsts[a]));
					stTags.push(V.TAG_FLOAT);
				case Op.PUSH_NAN:
					emit(R.CONST_F, sF(top), addFltConst(Math.NaN));
					stTags.push(V.TAG_FLOAT);
				case Op.PUSH_TRUE, Op.PUSH_FALSE:
					emit(R.CONST_I, sI(top), addIntConst(op == Op.PUSH_TRUE ? 1 : 0));
					stTags.push(V.TAG_BOOL);
				case Op.GET_LOCAL:
					var lt = localTags[a];
					if (lt == V.TAG_FLOAT) emit(R.MOV_F, sF(top), regSlot[a]);
					else emit(R.MOV_I, sI(top), regSlot[a]);
					stTags.push(lt);
				case Op.SET_LOCAL:
					var vt = stTags.pop();
					var d = top - 1;
					if (localTags[a] == V.TAG_FLOAT) {
						if (vt != V.TAG_FLOAT) emit(R.I2F, regSlot[a], sI(d));
						else emit(R.MOV_F, regSlot[a], sF(d));
					} else {
						emit(R.MOV_I, regSlot[a], sI(d));
					}
				case Op.INCR_LOCAL, Op.DECR_LOCAL:
					if (localTags[a] == V.TAG_INT && b != 0) {
						emit(op == Op.INCR_LOCAL ? R.INCR_I : R.DECR_I, regSlot[a]);
					} else {
						if (localTags[a] != V.TAG_FLOAT) return null;
						emit(R.CONST_F, scratchF0, addFltConst(op == Op.INCR_LOCAL ? 1.0 : -1.0));
						emit(R.ADD_F, regSlot[a], regSlot[a], scratchF0);
					}
				case Op.FIND_PROP:
					stTags.push(TAG_SCOPE_BASE + a);
				case Op.GET_LEX:
					var lb = lexMap.get(a);
					if (lb.isOuter) {
						if (lb.traitTypeCode == V.TYPE_INT) {
							emit(R.GET_OBJ_SLOT_I, sI(top), 0, lb.slotId);
							stTags.push(V.TAG_INT);
						} else {
							emit(R.GET_OBJ_SLOT_F, sF(top), 0, lb.slotId);
							stTags.push(V.TAG_FLOAT);
						}
					} else {
						if (lb.traitTypeCode == V.TYPE_INT) {
							emit(R.GET_SLOT_I, sI(top), lb.slotId);
							stTags.push(V.TAG_INT);
						} else {
							emit(R.GET_SLOT_F, sF(top), lb.slotId);
							stTags.push(V.TAG_FLOAT);
						}
					}
				case Op.SET_PROP:
					var dVal = top - 1;
					var vt = stTags[dVal];
					var lb = lexMap.get(a);
					if (lb.isOuter) {
						if (lb.traitTypeCode == V.TYPE_INT) {
							var ir = toIntAt(dVal);
							emit(R.SET_OBJ_SLOT_I, 0, ir, lb.slotId | (V.TAG_INT << 16));
						} else {
							var fr = toFltAt(dVal);
							emit(R.SET_OBJ_SLOT_F, 0, fr, lb.slotId);
						}
					} else {
						rm.writesAnySlot = true;
						if (lb.traitTypeCode == V.TYPE_INT) {
							var ir = toIntAt(dVal);
							emit(R.SET_SLOT_I, lb.slotId, ir, V.TAG_INT);
						} else if (vt == V.TAG_INT || vt == V.TAG_BOOL) {
							emit(R.SET_SLOT_I, lb.slotId, sI(dVal), vt);
						} else {
							var fr = toFltAt(dVal);
							emit(R.SET_SLOT_F, lb.slotId, fr, V.TAG_FLOAT);
						}
					}
					stTags.pop();
					stTags.pop();
				case Op.CONVERT_INT:
					toIntAt(top - 1);
				case Op.CONVERT_DOUBLE:
					toFltAt(top - 1);
				case Op.CONVERT_UINT:
					var ir = toIntAt(top - 1);
					emit(R.U2F, sF(top - 1), ir);
					stTags[top - 1] = V.TAG_FLOAT;
				case Op.CONVERT_BOOL, Op.OP_NOT:
					var tr = toTruthIntAt(top - 1);
					emit(R.CONST_I, scratchI0, addIntConst(0));
					emit(R.CMP_I, tr, tr, scratchI0 | ((op == Op.OP_NOT ? R.CC_EQ : R.CC_NEQ) << 24));
					stTags[top - 1] = V.TAG_BOOL;
				case Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
					var ir = toIntAt(top - 1);
					emit(op == Op.OP_SIGN1 ? R.SIGN1_I : (op == Op.OP_SIGN8 ? R.SIGN8_I : R.SIGN16_I), ir, ir);
				case Op.OP_INEG, Op.OP_BITNOT, Op.OP_IINCR, Op.OP_IDECR:
					var ir = toIntAt(top - 1);
					emit(op == Op.OP_INEG ? R.NEG_I : (op == Op.OP_BITNOT ? R.BITNOT_I : (op == Op.OP_IINCR ? R.INCR_I : R.DECR_I)), ir, ir);
				case Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
					var fr = toFltAt(top - 1);
					if (op == Op.OP_NEG) emit(R.NEG_F, fr, fr);
					else {
						emit(R.CONST_F, scratchF0, addFltConst(op == Op.OP_INCR ? 1.0 : -1.0));
						emit(R.ADD_F, fr, fr, scratchF0);
					}
				case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR:
					var l = toIntAt(top - 2);
					var r = toIntAt(top - 1);
					var rop = switch (op) {
						case Op.OP_IADD: R.ADD_I;
						case Op.OP_ISUB: R.SUB_I;
						case Op.OP_IMUL: R.MUL_I;
						case Op.OP_AND: R.AND_I;
						case Op.OP_OR: R.OR_I;
						case Op.OP_XOR: R.XOR_I;
						case Op.OP_SHL: R.SHL_I;
						case Op.OP_SHR: R.SHR_I;
						default: R.USHR_I;
					};
					emit(rop, l, l, r);
					stTags.pop();
					if (op == Op.OP_USHR) {
						emit(R.U2F, sF(top - 2), l);
						stTags[top - 2] = V.TAG_FLOAT;
					} else {
						stTags[top - 2] = V.TAG_INT;
					}
				case Op.OP_ADD, Op.OP_SUB:
					if (stTags[top - 2] == V.TAG_INT && stTags[top - 1] == V.TAG_INT
						&& resultTruncatedToInt32(t, targets, localTags, lexMap, pc + 1, n)) {
						var li = sI(top - 2);
						var ri = sI(top - 1);
						emit(op == Op.OP_ADD ? R.ADD_I : R.SUB_I, li, li, ri);
						stTags.pop();
						stTags[top - 2] = V.TAG_INT;
					} else {
						var lf = toFltAt(top - 2);
						var rf = toFltAt(top - 1);
						emit(op == Op.OP_ADD ? R.ADD_F : R.SUB_F, lf, lf, rf);
						stTags.pop();
						stTags[top - 2] = V.TAG_FLOAT;
					}
				case Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
					var l = toFltAt(top - 2);
					var r = toFltAt(top - 1);
					var rop = switch (op) {
						case Op.OP_MUL: R.MUL_F;
						case Op.OP_DIV: R.DIV_F;
						default: R.MOD_F;
					};
					emit(rop, l, l, r);
					stTags.pop();
					stTags[top - 2] = V.TAG_FLOAT;
				case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
					var cond = switch (op) {
						case Op.OP_LT: R.CC_LT;
						case Op.OP_LTE: R.CC_LTE;
						case Op.OP_GT: R.CC_GT;
						case Op.OP_GTE: R.CC_GTE;
						default: R.CC_EQ;
					};
					var bothInt = stTags[top - 2] == V.TAG_INT && stTags[top - 1] == V.TAG_INT;
					if (bothInt) {
						emit(R.CMP_I, sI(top - 2), sI(top - 2), sI(top - 1) | (cond << 24));
					} else {
						var lf = toFltAt(top - 2);
						var rf = toFltAt(top - 1);
						emit(R.CMP_F, sI(top - 2), lf, rf | (cond << 24));
					}
					stTags.pop();
					stTags[top - 2] = V.TAG_BOOL;
				case Op.JUMP:
					if (b == Op.J_ALWAYS) {
						fixups.push(rm.code.length + 2);
						emit(R.JMP, 0, a);
					} else if (b == Op.J_TRUE || b == Op.J_FALSE) {
						var cr = toTruthIntAt(top - 1);
						stTags.pop();
						fixups.push(rm.code.length + 2);
						emit(b == Op.J_TRUE ? R.JNZ_I : R.JZ_I, cr, a);
					} else {
						var cc = switch (b) {
							case Op.J_EQ, Op.J_PHYSEQ: R.CC_EQ;
							case Op.J_NEQ, Op.J_PHYSNEQ: R.CC_NEQ;
							case Op.J_LT: R.CC_LT;
							case Op.J_LTE: R.CC_LTE;
							case Op.J_GT: R.CC_GT;
							case Op.J_GTE: R.CC_GTE;
							case Op.J_NOTLT: R.CC_NOTLT;
							case Op.J_NOTLTE: R.CC_NOTLTE;
							case Op.J_NOTGT: R.CC_NOTGT;
							default: R.CC_NOTGTE;
						};
						var bothInt = stTags[top - 2] == V.TAG_INT && stTags[top - 1] == V.TAG_INT;
						if (bothInt) {
							var li = sI(top - 2), ri = sI(top - 1);
							stTags.pop(); stTags.pop();
							fixups.push(rm.code.length + 3);
							emit(R.JCC_I, li, ri, a | (cc << 24));
						} else {
							var lf = toFltAt(top - 2), rf = toFltAt(top - 1);
							stTags.pop(); stTags.pop();
							fixups.push(rm.code.length + 3);
							emit(R.JCC_F, lf, rf, a | (cc << 24));
						}
					}
				case Op.RET_VALUE:
					var rt = stTags[0];
					if (retKind == JitValKind.JInt || retKind == JitValKind.JBool) {
						if (rt == V.TAG_FLOAT) return null;
						emit(R.RET_I, sI(0));
					} else {
						var fr = toFltAt(0);
						emit(R.RET_F, fr);
					}
					stTags.pop();
				case Op.RET_VOID:
					emit(R.RET_VOID);
				default:
					return null;
			}
		}

		for (fIdx in fixups) {
			var abcTarget = rm.code[fIdx] & 0xFFFFFF;
			var regTarget = pcOffsets[abcTarget];
			if (regTarget < 0) return null;
			rm.code[fIdx] = regTarget | (rm.code[fIdx] & 0xFF000000);
		}

		var bundle = new SwfClassJitBundle([rm], [], []);
		if (!SwfSljitNative.tryCompileBundle(bundle))
			return null;
		return {
			bundle: bundle,
			actNumMask: actNumMask,
			outerNumMask: outerNumMask,
			hasOuter: hasOuter,
			fastMode: (!hasOuter && allIntOrBoolParams) ? 1 : 0,
			retKind: retKind,
			retTag: retTag
		};
	}
}
#end
