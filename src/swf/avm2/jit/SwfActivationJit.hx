package swf.avm2.jit;

#if hl
import hl.NativeArray;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAvm2Class;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.jit.SwfAbcToHlJit.JitValKind;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
import swf.avm2.jit.SwfAbcToHlJit.SwfRegMethod;
import swf.avm2.jit.SwfClosureJit.ClosureJitEntry;

typedef ActivationClosureSpec = {
	final fnIdx:Int;
	final fnSlot:Int;
	final unitIndex:Int;
	final methodIndex:Int;
	final innerBody:Avm2DecodedBody;
	final paramKinds:Array<Int>;
	final paramTags:Array<Int>;
	final retKind:Int;
	final retTag:Int;
};

typedef ActivationJitEntry = {
	final bundle:SwfClassJitBundle;
	final specs:Array<ActivationClosureSpec>;
	final escapedActMask:Int;
	final actIntSlotMask:Int;
	final outerNumMask:Int;
	final hasOuter:Bool;
	final usesGlobalCasts:Bool;
	final hasInlinedClosure:Bool;
};

private typedef OuterSlotBinding = {
	final slotId:Int;
	final traitTypeCode:Int;
};

/**
 * Compiles outer `NEW_ACTIVATION` methods containing `NEW_FUNCTION` + `CALL_STACK` hot loops
 * directly to native SLJIT machine code (`invoke_activation_fast` + `ROP_CALL_CLOSURE`).
 *
 * Non-escaping `Activation` scalar slots (never referenced by any inner closure) are promoted
 * to hardware-pinned SLJIT virtual registers; escaping `Activation` slots stay live in
 * `actHdr->slotNums`; default global scalar casts (`int(...)`, `Number(...)`, `uint(...)`,
 * `Boolean(...)`) are peephole-folded with O(1) `globalGen` guards; and inner lexical closures
 * jump directly in C (`SLJIT -> helper_call_closure -> SLJIT`) with zero Haxe transitions.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfActivationJit {
	static inline var MAX_ACT_OPS:Int = 512;
	static inline var MAX_INNER_FNS:Int = 4;

	static inline var TAG_SENTINEL_BASE:Int = 2000;
	static inline var TAG_ACT_REF:Int = 2001;
	static inline var TAG_CALL_RECV:Int = 2002;
	static inline var TAG_CAST_INT:Int = 2010;
	static inline var TAG_CAST_NUMBER:Int = 2011;
	static inline var TAG_CAST_UINT:Int = 2012;
	static inline var TAG_CAST_BOOL:Int = 2013;
	static inline var TAG_FN_BASE:Int = 2100;

	public static inline function tryInvokeArena(
		vm:SwfAvm2Runtime,
		receiver:SwfAvm2Object,
		unitIndex:Int,
		methodIndex:Int,
		body:Avm2DecodedBody,
		argBase:Int,
		nargs:Int
	):Bool {
		return (vm.jitEnabled && body.activationJitState >= 0 && nargs == body.paramCount && vm.remaining >= 256)
			? invokeArenaBody(vm, receiver, unitIndex, methodIndex, body, argBase, nargs)
			: false;
	}

	static function checkDefaultGlobalCasts(vm:SwfAvm2Runtime, unitIndex:Int):Bool {
		var g = vm.global;
		if (g == null || g.disposed || g.hasInstanceAccessors)
			return false;
		if (vm.uiContext != null && vm.uiContext.unitDomains.exists(unitIndex))
			return false;
		for (nm in ["int", "Number", "uint", "Boolean"]) {
			if (g.has(nm) || vm.module.scriptForExport.exists(nm))
				return false;
			if (vm.classObjects.exists(nm)) {
				var cls = vm.classObjects.get(nm);
				if (cls.classInfo != null || cls.className != nm || cls.runtime != vm)
					return false;
			}
		}
		return true;
	}

	static function invokeArenaBody(
		vm:SwfAvm2Runtime,
		receiver:SwfAvm2Object,
		unitIndex:Int,
		methodIndex:Int,
		body:Avm2DecodedBody,
		argBase:Int,
		nargs:Int
	):Bool {
		var unit = unitIndex >= 0 && unitIndex < vm.module.units.length ? vm.module.units[unitIndex] : null;
		if (unit == null) {
			body.activationJitState = -1;
			return false;
		}
		var entry = prepare(vm, unit, receiver, body, argBase, nargs);
		if (entry == null)
			return false;
		if (entry.usesGlobalCasts && !checkDefaultGlobalCasts(vm, unitIndex))
			return false;

		var outerObj:Null<SwfAvm2Object> = entry.hasOuter ? receiver : null;
		var outerHdr:hl.Bytes = null;
		if (outerObj != null) {
			if (outerObj.disposed || outerObj.hasDynamicProps || outerObj.hasInstanceAccessors || outerObj.clip != null)
				return false;
			outerHdr = outerObj.jitHdr != null ? outerObj.jitHdr : outerObj.ensureJitHeader();
		}

		var depth = vm.current == null ? 0 : vm.current.depth;
		if (depth >= SwfAvm2Runtime.DEPTH_LIMIT - (entry.hasInlinedClosure ? 1 : 0))
			throw new SwfAvm2Runtime.Avm2VmTrap("call depth limit exceeded");

		// Materialize non-escaping Activation & pre-bind inner SLJIT closures
		var actObj = vm.allocateObject(null, null, 'Activation$$${body.debugName}');
		actObj.bindNamedSlots(body.activationSlots);
		actObj.actGuardId = body.globalBodyId + 1;
		actObj.actIntSlotMask = entry.actIntSlotMask;

		// Pre-tag escaped scalar slots so inner closure compilation & slot checks succeed upfront
		var emask = entry.escapedActMask;
		for (sid in 1...31) {
			if ((emask & (1 << sid)) != 0 && sid < actObj.slotTags.length) {
				actObj.slotTags[sid] = ((entry.actIntSlotMask & (1 << sid)) != 0) ? V.TAG_INT : V.TAG_FLOAT;
				actObj.slotNums[sid] = 0.0;
			}
		}
		var actHdr = actObj.ensureJitHeader();

		var scopes:Array<SwfAvm2ScopeEntry> = [
			new SwfAvm2ScopeEntry(vm.global, false),
			new SwfAvm2ScopeEntry(receiver, false),
			new SwfAvm2ScopeEntry(actObj, false)
		];
		var fnCount = entry.specs.length;
		var fnNative = new NativeArray<Dynamic>(fnCount);
		for (i in 0...fnCount) {
			var sp = entry.specs[i];
			var fnObj = new SwfAvm2Function(vm, null, sp.methodIndex, null, sp.unitIndex, null, null, sp.paramKinds.length, scopes);
			fnObj._cachedBody = sp.innerBody;
			if (SwfClosureJit.prepareWithParamKinds(vm, fnObj, sp.innerBody, sp.paramKinds, sp.paramTags) == null)
				return false;
			fnNative[i] = fnObj;
		}

		var startGas = vm.remaining;
		var state = vm.jitVmState;
		state.setI32(0, startGas);
		state.setI32(4, depth);
		state.setI32(8, 0);

		var rc = SwfSljitNative.rawInvokeActivationFast(
			entry.bundle.sljitHandle,
			0,
			actHdr,
			entry.escapedActMask,
			outerObj,
			outerHdr,
			entry.outerNumMask,
			fnNative,
			fnCount,
			state,
			vm.vTagsBytes,
			vm.vNumsBytes,
			argBase,
			nargs
		);
		if (rc < 0)
			return false;

		var endGas = state.getI32(0);
		if (startGas > endGas)
			vm.totalInstructionsExecuted += (startGas - endGas);
		vm.remaining = endGas;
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
		return true;
	}

	static function quickEligible(body:Avm2DecodedBody):Bool {
		if (body.opCount < 16 || body.opCount > MAX_ACT_OPS || body.handlers.length != 0
			|| body.needsRest || body.needsArguments || body.paramCount > 8 || body.numRegs > 30)
			return false;
		var t = body.tape;
		var actPrologueEnd = -1;
		var scanLim = body.opCount - 3 < 12 ? body.opCount - 3 : 12;
		for (i in 0...scanLim) {
			var b = i << 2;
			if (t[b] == Op.NEW_ACTIVATION && t[b + 4] == Op.DUP && t[b + 8] == Op.SET_LOCAL && t[b + 12] == Op.PUSH_SCOPE) {
				actPrologueEnd = i + 4;
				break;
			}
		}
		if (actPrologueEnd < 0)
			return false;
		var hasNewFn = false;
		var hasCallStack = false;
		for (pc in actPrologueEnd...body.opCount) {
			var op = t[pc << 2];
			if (op == Op.NEW_FUNCTION) hasNewFn = true;
			else if (op == Op.CALL_STACK) hasCallStack = true;
		}
		return hasNewFn && hasCallStack;
	}

	static function classifyCastName(body:Avm2DecodedBody, nameIdx:Int):Int {
		if (nameIdx < 0 || nameIdx >= body.nameLocals.length || body.nameStaticFlags[nameIdx] == 0)
			return -1;
		return switch (body.nameLocals[nameIdx]) {
			case "int": TAG_CAST_INT;
			case "Number": TAG_CAST_NUMBER;
			case "uint": TAG_CAST_UINT;
			case "Boolean": TAG_CAST_BOOL;
			default: -1;
		};
	}

	static function prepare(
		vm:SwfAvm2Runtime,
		unit:SwfAbcModule.AbcUnit,
		receiver:SwfAvm2Object,
		body:Avm2DecodedBody,
		argBase:Int,
		nargs:Int
	):Null<ActivationJitEntry> {
		if (body.activationJitState == 0 && !quickEligible(body)) {
			body.activationJitState = -1;
			return null;
		}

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
						return null;
					}
				default:
					body.activationJitState = -1;
					return null;
			}
		}

		var outerVt = (receiver != null && receiver.classInfo != null && receiver.classInfo.isSealed
			&& !receiver.isStaticContainer && receiver.clip == null && !receiver.hasDynamicProps
			&& !receiver.hasInstanceAccessors && receiver.uiPeer == null) ? receiver.classInfo.vtableId : 0;

		var keyBuf = new StringBuf();
		keyBuf.add(body.globalBodyId);
		keyBuf.addChar("|".code);
		keyBuf.add(outerVt);
		for (pk in paramKinds) {
			keyBuf.addChar(",".code);
			keyBuf.add(pk);
		}
		var cacheKey = keyBuf.toString();
		if (unit.activationJitMap == null)
			unit.activationJitMap = new Map();
		if (unit.activationJitMap.exists(cacheKey)) {
			var cached = unit.activationJitMap.get(cacheKey);
			if (cached == null)
				body.activationJitState = -1;
			return cached;
		}

		var compiled = compileActivationBody(vm, receiver, outerVt, body, paramKinds, paramTags);
		unit.activationJitMap.set(cacheKey, compiled);
		body.activationJitState = compiled != null ? 1 : -1;
		return compiled;
	}

	static function compileActivationBody(
		vm:SwfAvm2Runtime,
		receiver:SwfAvm2Object,
		outerVt:Int,
		body:Avm2DecodedBody,
		userParamKinds:Array<Int>,
		userParamTags:Array<Int>
	):Null<ActivationJitEntry> {
		var t = body.tape;
		var n = body.opCount;
		var rAct = t[17]; // [4] SET_LOCAL rAct -> tape[4*4 + 1]
		if (rAct < 1 || rAct >= body.numRegs)
			return null;

		var actIntSlotMask = 0;
		for (sid => tc in body.activationSlotTypes) {
			if (sid >= 1 && sid <= 30 && tc == V.TYPE_INT)
				actIntSlotMask |= (1 << sid);
		}
		var nameToActSlot = new Map<String, Int>();
		for (sid => nm in body.activationSlots) {
			if (sid < 1 || sid > 30)
				return null;
			nameToActSlot.set(nm, sid);
		}

		// Identify jump targets first so we ensure NEW_FUNCTION slots are initialized once before any join/loop
		var targets = [for (_ in 0...n) false];
		for (pc in 6...n) {
			var idx = pc << 2;
			if (t[idx] == Op.JUMP) {
				var tgt = t[idx + 1];
				if (tgt < 6 || tgt >= n)
					return null;
				targets[tgt] = true;
			}
		}

		// Locate invariant NEW_FUNCTION bindings:
		// [pc-1] GET_SCOPE_OBJ 1 | GET_LOCAL rAct
		// [pc]   NEW_FUNCTION(u, innerM)
		// [opt]  COERCE_TYPE "Function" | COERCE_ANY
		// [end]  SET_SLOT fnSlot
		var fnBySlot = new Map<Int, Int>(); // fnSlot -> fnIdx
		var fnDefineStart = new Map<Int, Int>(); // startPc -> nextPcAfterSetSlot
		var rawFnDefs:Array<{fnIdx:Int, fnSlot:Int, unitIdx:Int, methodIdx:Int, innerBody:Avm2DecodedBody}> = [];
		var seenJoinOrJump = false;
		var scanPc = 6;
		while (scanPc < n) {
			if (targets[scanPc])
				seenJoinOrJump = true;
			var idx = scanPc << 2;
			var op = t[idx];
			if (op == Op.JUMP)
				seenJoinOrJump = true;
			if (op == Op.NEW_FUNCTION) {
				if (seenJoinOrJump || scanPc < 7 || rawFnDefs.length >= MAX_INNER_FNS)
					return null;
				var prevIdx = (scanPc - 1) << 2;
				var prevOp = t[prevIdx], prevA = t[prevIdx + 1];
				var isActPush = (prevOp == Op.GET_SCOPE_OBJ && prevA == 1) || (prevOp == Op.GET_LOCAL && prevA == rAct);
				if (!isActPush || targets[scanPc])
					return null;
				var afterPc = scanPc + 1;
				if (afterPc >= n || targets[afterPc])
					return null;
				var afterOp = t[afterPc << 2];
				if (afterOp == Op.COERCE_ANY) {
					afterPc++;
				} else if (afterOp == Op.COERCE_TYPE) {
					var cni = t[(afterPc << 2) + 1];
					if (cni < 0 || cni >= body.stringConsts.length || (body.stringConsts[cni] != "Function" && body.stringConsts[cni] != "Object"))
						return null;
					afterPc++;
				}
				if (afterPc >= n || targets[afterPc] || t[afterPc << 2] != Op.SET_SLOT)
					return null;
				var fnSlot = t[(afterPc << 2) + 1];
				if (fnSlot < 1 || fnSlot > 30 || fnBySlot.exists(fnSlot))
					return null;
				var uIdx = t[idx + 1], mIdx = t[idx + 2];
				var innerBody = vm.module.getDecodedBody(uIdx, mIdx);
				if (innerBody == null)
					return null;
				var fnIdx = rawFnDefs.length;
				fnBySlot.set(fnSlot, fnIdx);
				fnDefineStart.set(scanPc - 1, afterPc + 1);
				rawFnDefs.push({fnIdx: fnIdx, fnSlot: fnSlot, unitIdx: uIdx, methodIdx: mIdx, innerBody: innerBody});
			}
			scanPc++;
		}
		if (rawFnDefs.length == 0)
			return null;

		// Ensure no other SET_SLOT writes to any fnSlot, and compute escapedActMask from inner bodies
		for (pc in 6...n) {
			var idx = pc << 2;
			if (t[idx] == Op.SET_SLOT) {
				var s = t[idx + 1];
				if (fnBySlot.exists(s)) {
					var allowed = false;
					for (stPc => endPc in fnDefineStart)
						if (pc == endPc - 1) { allowed = true; break; }
					if (!allowed)
						return null;
				}
			}
		}

		var escapedActMask = 0;
		for (fd in rawFnDefs) {
			var ib = fd.innerBody;
			var it = ib.tape;
			for (ipc in 0...ib.opCount) {
				var iop = it[ipc << 2];
				if (iop == Op.GET_LEX || iop == Op.FIND_PROP || iop == Op.SET_PROP) {
					var ni = it[(ipc << 2) + 1];
					if (ni < 0 || ni >= ib.nameLocals.length || ib.nameStaticFlags[ni] == 0)
						return null;
					var nm = ib.nameLocals[ni];
					var asid = nameToActSlot.get(nm);
					if (asid != null) {
						if (fnBySlot.exists(asid))
							return null; // recursive closure slot reference handled by interpreter/ClosureJit
						escapedActMask |= (1 << asid);
					}
				}
			}
		}

		// Resolve outer `this` sealed scalar slots if outer body uses GET_LEX
		var outerLexMap = new Map<Int, OuterSlotBinding>();
		var outerNumMask = 0;
		var usesOuterInOuter = false;
		function resolveOuterLex(nameIdx:Int):Null<OuterSlotBinding> {
			if (outerVt <= 0 || nameIdx < 0 || nameIdx >= body.nameLocals.length || body.nameStaticFlags[nameIdx] == 0)
				return null;
			var ex = outerLexMap.get(nameIdx);
			if (ex != null)
				return ex;
			var nm = body.nameLocals[nameIdx];
			if (nameToActSlot.exists(nm))
				return null;
			var cls = receiver.classInfo;
			if (cls.getters.exists(nm) || cls.setters.exists(nm) || cls.methods.exists(nm) || vm.nativeMethod(receiver, nm) != null)
				return null;
			var trait = cls.slotsByName.get(nm);
			if (trait == null || trait.slotId < 1 || trait.slotId > 30)
				return null;
			if (trait.typeCode != V.TYPE_INT && trait.typeCode != V.TYPE_NUMBER && trait.typeCode != V.TYPE_UINT)
				return null;
			var curTag = trait.slotId < receiver.slotTags.length ? receiver.slotTags[trait.slotId] : V.TAG_UNSET;
			if (curTag != V.TAG_INT && curTag != V.TAG_FLOAT)
				return null;
			outerNumMask |= (1 << trait.slotId);
			usesOuterInOuter = true;
			var b:OuterSlotBinding = {slotId: trait.slotId, traitTypeCode: trait.typeCode};
			outerLexMap.set(nameIdx, b);
			return b;
		}

		// Quick opcode whitelist check on [6..n-1]
		var usesGlobalCasts = false;
		var skipUntil = -1;
		for (pc in 6...n) {
			if (pc < skipUntil) continue;
			if (fnDefineStart.exists(pc)) {
				skipUntil = fnDefineStart.get(pc);
				continue;
			}
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			switch (op) {
				case Op.GET_SCOPE_OBJ:
					if (a != 1) return null;
				case Op.GET_GLOBAL_SCOPE, Op.PUSH_NULL:
				case Op.GET_SLOT, Op.SET_SLOT:
					if (a < 1 || a > 30) return null;
				case Op.FIND_PROP:
					if (classifyCastName(body, a) < 0) return null;
					usesGlobalCasts = true;
				case Op.CALL_PROP:
					if (b != 1 || (t[idx + 3] & 1) == 0 || classifyCastName(body, a) < 0) return null;
					usesGlobalCasts = true;
				case Op.CALL_STACK:
					if (a < 0 || a > 8) return null;
				case Op.GET_LEX:
					if (resolveOuterLex(a) == null) return null;
				case Op.GET_LOCAL, Op.SET_LOCAL, Op.INCR_LOCAL, Op.DECR_LOCAL, Op.KILL_REG:
					if (a < 1 || a >= body.numRegs) return null;
					if (a == rAct && op != Op.GET_LOCAL) return null;
				case Op.NOP, Op.COERCE_ANY, Op.DUP, Op.POP, Op.SWAP,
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
					return null;
			}
		}

		// Pre-compile trial inner closures using a temporary Activation layout to obtain exact inner retKind/retTag & outerNumMask!
		var probeAct = vm.allocateObject(null, null, 'ActivationProbe$$${body.debugName}');
		probeAct.bindNamedSlots(body.activationSlots);
		probeAct.actGuardId = body.globalBodyId + 1;
		probeAct.actIntSlotMask = actIntSlotMask;
		for (sid in 1...31) {
			if ((escapedActMask & (1 << sid)) != 0 && sid < probeAct.slotTags.length) {
				probeAct.slotTags[sid] = ((actIntSlotMask & (1 << sid)) != 0) ? V.TAG_INT : V.TAG_FLOAT;
				probeAct.slotNums[sid] = 0.0;
			}
		}
		var probeScopes:Array<SwfAvm2ScopeEntry> = [
			new SwfAvm2ScopeEntry(vm.global, false),
			new SwfAvm2ScopeEntry(receiver, false),
			new SwfAvm2ScopeEntry(probeAct, false)
		];

		// Infer inner closure paramKinds (from declared signature, defaulting TYPE_ANY to JInt if untyped, verified during abstract stack pass!)
		var specs:Array<ActivationClosureSpec> = [];
		var innerEntries:Array<ClosureJitEntry> = [];
		for (fd in rawFnDefs) {
			var ib = fd.innerBody;
			var pKinds:Array<Int> = [];
			var pTags:Array<Int> = [];
			for (pi in 0...ib.paramCount) {
				switch (ib.paramTypeCodes[pi]) {
					case V.TYPE_INT, V.TYPE_ANY, V.TYPE_OBJECT:
						pKinds.push(JitValKind.JInt);
						pTags.push(V.TAG_INT);
					case V.TYPE_NUMBER, V.TYPE_UINT:
						pKinds.push(JitValKind.JFloat);
						pTags.push(V.TAG_FLOAT);
					case V.TYPE_BOOL:
						pKinds.push(JitValKind.JBool);
						pTags.push(V.TAG_BOOL);
					default:
						return null;
				}
			}
			var probeFn = new SwfAvm2Function(vm, null, fd.methodIdx, null, fd.unitIdx, null, null, ib.paramCount, probeScopes);
			var ce = SwfClosureJit.prepareWithParamKinds(vm, probeFn, ib, pKinds, pTags);
			if (ce == null)
				return null;
			if (ce.hasOuter) {
				if (outerVt <= 0) return null;
				outerNumMask |= ce.outerNumMask;
			}
			innerEntries.push(ce);
			specs.push({
				fnIdx: fd.fnIdx,
				fnSlot: fd.fnSlot,
				unitIndex: fd.unitIdx,
				methodIndex: fd.methodIdx,
				innerBody: ib,
				paramKinds: pKinds,
				paramTags: pTags,
				retKind: ce.retKind,
				retTag: ce.retTag
			});
		}

		// CFG reachability & zero-stack-at-join check on outer body starting at pc=0 (prologue is 6 ops leaving stack height 0)
		var heights = [for (_ in 0...n) -1];
		var reachable = [for (_ in 0...n) false];
		for (p in 0...6) {
			reachable[p] = true;
			heights[p] = 0;
		}
		var todo = [6];
		heights[6] = 0;
		while (todo.length > 0) {
			var pc = todo.pop();
			reachable[pc] = true;
			if (fnDefineStart.exists(pc)) {
				var endDef = fnDefineStart.get(pc);
				for (q in pc...endDef) {
					reachable[q] = true;
					heights[q] = heights[pc];
				}
				if (endDef >= n) return null;
				if (heights[endDef] < 0) {
					heights[endDef] = heights[pc];
					todo.push(endDef);
				} else if (heights[endDef] != heights[pc]) {
					return null;
				}
				continue;
			}
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var pops = 0, pushes = 0, isRet = false, jumpTo = -1, isUncond = false;
			switch (op) {
				case Op.NOP, Op.KILL_REG, Op.INCR_LOCAL, Op.DECR_LOCAL:
				case Op.COERCE_ANY, Op.CONVERT_INT, Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.CONVERT_BOOL, Op.OP_NOT,
					Op.OP_NEG, Op.OP_INEG, Op.OP_BITNOT, Op.OP_INCR, Op.OP_DECR, Op.OP_IINCR, Op.OP_IDECR,
					Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16, Op.GET_SLOT:
					pops = 1; pushes = 1;
				case Op.DUP: pops = 1; pushes = 2;
				case Op.POP: pops = 1; pushes = 0;
				case Op.SWAP: pops = 2; pushes = 2;
				case Op.GET_LOCAL, Op.GET_SCOPE_OBJ, Op.GET_GLOBAL_SCOPE, Op.PUSH_NULL,
					Op.PUSH_INT, Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN, Op.PUSH_TRUE, Op.PUSH_FALSE,
					Op.FIND_PROP, Op.GET_LEX:
					pushes = 1;
				case Op.SET_LOCAL:
					pops = 1;
				case Op.SET_SLOT:
					pops = 2;
				case Op.CALL_PROP:
					pops = 2; pushes = 1;
				case Op.CALL_STACK:
					pops = a + 2; pushes = 1;
				case Op.OP_ADD, Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD,
					Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL,
					Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR,
					Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
					pops = 2; pushes = 1;
				case Op.JUMP:
					pops = b == Op.J_ALWAYS ? 0 : (b <= Op.J_FALSE ? 1 : 2);
					jumpTo = a;
					isUncond = (b == Op.J_ALWAYS);
				case Op.RET_VALUE:
					pops = 1; isRet = true;
				case Op.RET_VOID:
					isRet = true;
				default:
					return null;
			}
			var h = heights[pc] - pops;
			if (h < 0 || h + pushes > body.maxStack + 4) return null;
			h += pushes;
			if (isRet && h != 0) return null;
			var nexts:Array<Int> = [];
			if (!isRet && !isUncond) nexts.push(pc + 1);
			if (jumpTo >= 0) nexts.push(jumpTo);
			for (to in nexts) {
				if (to < 6 || to >= n) return null;
				if (heights[to] < 0) {
					heights[to] = h;
					todo.push(to);
				} else if (heights[to] != h) {
					return null;
				}
			}
		}
		for (pc in 6...n)
			if (targets[pc] && heights[pc] != 0)
				return null;

		// Infer types of local regs & non-escaped Activation slots over 2 abstract passes
		var localTags = [for (_ in 0...body.numRegs) 0];
		localTags[0] = -1;
		localTags[rAct] = TAG_ACT_REF;
		for (i in 0...userParamTags.length)
			localTags[1 + i] = userParamTags[i];

		var actSlotTags = [for (_ in 0...32) 0];
		for (sid => tc in body.activationSlotTypes) {
			if (sid >= 1 && sid <= 30 && !fnBySlot.exists(sid)) {
				actSlotTags[sid] = switch (tc) {
					case V.TYPE_INT: V.TAG_INT;
					case V.TYPE_BOOL: V.TAG_BOOL;
					default: V.TAG_FLOAT;
				};
			}
		}
		for (sid => _ in body.activationSlots) {
			if (sid >= 1 && sid <= 30 && !fnBySlot.exists(sid) && actSlotTags[sid] == 0) {
				actSlotTags[sid] = ((actIntSlotMask & (1 << sid)) != 0) ? V.TAG_INT : 0;
			}
		}

		// Definite-assignment check for non-param locals & non-escaped Activation slots
		var assignedLoc = 0;
		for (i in 0...userParamTags.length)
			assignedLoc |= (1 << (1 + i));
		assignedLoc |= (1 << rAct);
		var assignedAct = 0;
		var dLoc = [for (_ in 0...n) -1];
		var dAct = [for (_ in 0...n) -1];
		dLoc[6] = assignedLoc;
		dAct[6] = assignedAct;
		var dTodo = [6];
		while (dTodo.length > 0) {
			var pc = dTodo.pop();
			var outL = dLoc[pc];
			var outA = dAct[pc];
			var nexts:Array<Int> = [];
			if (fnDefineStart.exists(pc)) {
				var endD = fnDefineStart.get(pc);
				var defSlot = t[((endD - 1) << 2) + 1];
				outA |= (1 << defSlot);
				nexts.push(endD);
			} else {
				var idx = pc << 2;
				var op = t[idx], a = t[idx + 1], b = t[idx + 2];
				switch (op) {
					case Op.SET_LOCAL, Op.INCR_LOCAL, Op.DECR_LOCAL: outL |= (1 << a);
					case Op.KILL_REG: outL &= ~(1 << a);
					case Op.SET_SLOT: outA |= (1 << a);
					default:
				}
				if (op == Op.JUMP) {
					nexts.push(a);
					if (b != Op.J_ALWAYS) nexts.push(pc + 1);
				} else if (op != Op.RET_VALUE && op != Op.RET_VOID) {
					nexts.push(pc + 1);
				}
			}
			for (to in nexts) {
				var mL = dLoc[to] & outL;
				var mA = dAct[to] & outA;
				if (dLoc[to] != mL || dAct[to] != mA) {
					dLoc[to] = mL;
					dAct[to] = mA;
					dTodo.push(to);
				}
			}
		}
		var chkPc = 6;
		while (chkPc < n) {
			if (fnDefineStart.exists(chkPc)) {
				chkPc = fnDefineStart.get(chkPc);
				continue;
			}
			if (reachable[chkPc]) {
				var idx = chkPc << 2;
				var op = t[idx], a = t[idx + 1];
				if ((op == Op.GET_LOCAL || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) && (dLoc[chkPc] & (1 << a)) == 0)
					return null;
				if (op == Op.GET_SLOT && (dAct[chkPc] & (1 << a)) == 0)
					return null;
			}
			chkPc++;
		}

		// Helper for straight-line int32 truncation check inside outer body (supports GET_SCOPE_OBJ 1 + GET_SLOT intSlot too!)
		function outerTruncatedToInt32(startPc:Int):Bool {
			var rel = 0;
			var adds = 1;
			var q = startPc;
			while (q < n && !targets[q] && !fnDefineStart.exists(q)) {
				var qIdx = q << 2;
				var qOp = t[qIdx], qA = t[qIdx + 1];
				switch (qOp) {
					case Op.NOP, Op.COERCE_ANY:
					case Op.PUSH_INT:
						rel++;
						if (rel > 3) return false;
					case Op.GET_LOCAL:
						if (qA == rAct) {
							if (q + 1 >= n || targets[q + 1] || t[(q + 1) << 2] != Op.GET_SLOT) return false;
							var gs = t[((q + 1) << 2) + 1];
							if (fnBySlot.exists(gs) || actSlotTags[gs] != V.TAG_INT) return false;
							rel++;
							if (rel > 3) return false;
							q++;
						} else {
							if (qA < 1 || qA >= localTags.length || localTags[qA] != V.TAG_INT) return false;
							rel++;
							if (rel > 3) return false;
						}
					case Op.GET_SCOPE_OBJ:
						if (qA != 1 || q + 1 >= n || targets[q + 1] || t[(q + 1) << 2] != Op.GET_SLOT) return false;
						var gs2 = t[((q + 1) << 2) + 1];
						if (fnBySlot.exists(gs2) || actSlotTags[gs2] != V.TAG_INT) return false;
						rel++;
						if (rel > 3) return false;
						q++;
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

		var simStack:Array<Int> = [];
		var hasRetVoid = false;
		var hasRetVal = false;
		var allRetInt = true;
		var allRetBool = true;
		for (pass in 0...2) {
			simStack.resize(0);
			var pc = 6;
			while (pc < n) {
				if (!reachable[pc]) { pc++; continue; }
				if (targets[pc]) simStack.resize(0);
				if (fnDefineStart.exists(pc)) {
					pc = fnDefineStart.get(pc);
					continue;
				}
				var idx = pc << 2;
				var op = t[idx], a = t[idx + 1], b = t[idx + 2];
				switch (op) {
					case Op.NOP, Op.COERCE_ANY, Op.KILL_REG:
					case Op.INCR_LOCAL, Op.DECR_LOCAL:
						var ik = b == 0 ? V.TAG_FLOAT : V.TAG_INT;
						if (localTags[a] == 0) localTags[a] = ik;
						else if (localTags[a] != ik) localTags[a] = V.TAG_FLOAT;
					case Op.DUP:
						var dt = simStack[simStack.length - 1];
						if (dt >= TAG_SENTINEL_BASE) return null;
						simStack.push(dt);
					case Op.POP:
						simStack.pop();
					case Op.SWAP:
						var top = simStack.length - 1;
						var s1 = simStack[top - 1], s2 = simStack[top];
						if ((s1 >= TAG_SENTINEL_BASE && s1 != TAG_ACT_REF) || (s2 >= TAG_SENTINEL_BASE && s2 != TAG_ACT_REF))
							return null;
						if (s1 == TAG_ACT_REF && s2 == TAG_ACT_REF) return null;
						simStack[top - 1] = s2;
						simStack[top] = s1;
					case Op.PUSH_INT: simStack.push(V.TAG_INT);
					case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN: simStack.push(V.TAG_FLOAT);
					case Op.PUSH_TRUE, Op.PUSH_FALSE: simStack.push(V.TAG_BOOL);
					case Op.GET_SCOPE_OBJ: simStack.push(TAG_ACT_REF);
					case Op.GET_GLOBAL_SCOPE, Op.PUSH_NULL: simStack.push(TAG_CALL_RECV);
					case Op.GET_LOCAL:
						if (a == rAct) simStack.push(TAG_ACT_REF);
						else {
							var lt = localTags[a];
							simStack.push(lt <= 0 ? V.TAG_FLOAT : lt);
						}
					case Op.SET_LOCAL:
						var vt = simStack.pop();
						if (vt >= TAG_SENTINEL_BASE) return null;
						if (a > userParamTags.length) {
							if (localTags[a] == 0) localTags[a] = vt;
							else if (localTags[a] != vt) {
								if ((localTags[a] == V.TAG_INT || localTags[a] == V.TAG_FLOAT)
									&& (vt == V.TAG_INT || vt == V.TAG_FLOAT))
									localTags[a] = V.TAG_FLOAT;
								else return null;
							}
						} else if (localTags[a] != vt && !(localTags[a] == V.TAG_FLOAT && vt == V.TAG_INT)) {
							return null;
						}
					case Op.GET_SLOT:
						if (simStack.pop() != TAG_ACT_REF) return null;
						if (fnBySlot.exists(a)) {
							simStack.push(TAG_FN_BASE + fnBySlot.get(a));
						} else {
							var st = actSlotTags[a];
							simStack.push(st <= 0 ? V.TAG_FLOAT : st);
						}
					case Op.SET_SLOT:
						var vt = simStack.pop();
						var ar = simStack.pop();
						if (ar != TAG_ACT_REF || vt >= TAG_SENTINEL_BASE) return null;
						if ((escapedActMask & (1 << a)) != 0) {
							if ((actIntSlotMask & (1 << a)) != 0) actSlotTags[a] = V.TAG_INT;
							else if (actSlotTags[a] == 0) actSlotTags[a] = vt == V.TAG_BOOL ? V.TAG_INT : vt;
							else if (actSlotTags[a] != vt) actSlotTags[a] = V.TAG_FLOAT;
						} else {
							if (actSlotTags[a] == 0) actSlotTags[a] = vt;
							else if (actSlotTags[a] != vt) {
								if ((actSlotTags[a] == V.TAG_INT || actSlotTags[a] == V.TAG_FLOAT)
									&& (vt == V.TAG_INT || vt == V.TAG_FLOAT))
									actSlotTags[a] = V.TAG_FLOAT;
								else return null;
							}
						}
					case Op.FIND_PROP:
						simStack.push(classifyCastName(body, a));
					case Op.CALL_PROP:
						var cvt = simStack.pop();
						var cTag = simStack.pop();
						if (cvt >= TAG_SENTINEL_BASE || cTag != classifyCastName(body, a)) return null;
						simStack.push(switch (cTag) {
							case TAG_CAST_INT: V.TAG_INT;
							case TAG_CAST_BOOL: V.TAG_BOOL;
							default: V.TAG_FLOAT;
						});
					case Op.CALL_STACK:
						for (ai in 0...a) {
							var at = simStack.pop();
							if (at >= TAG_SENTINEL_BASE) return null;
						}
						var recvT = simStack.pop();
						var fnT = simStack.pop();
						if (recvT != TAG_CALL_RECV || fnT < TAG_FN_BASE || fnT >= TAG_FN_BASE + specs.length)
							return null;
						var sp = specs[fnT - TAG_FN_BASE];
						if (a != sp.paramKinds.length) return null;
						simStack.push(sp.retTag == V.TAG_NULL ? V.TAG_INT : sp.retTag);
					case Op.GET_LEX:
						var ob = outerLexMap.get(a);
						simStack.push(ob.traitTypeCode == V.TYPE_INT ? V.TAG_INT : V.TAG_FLOAT);
					case Op.CONVERT_INT, Op.OP_INEG, Op.OP_BITNOT, Op.OP_IINCR, Op.OP_IDECR,
						Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
						if (simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_INT);
					case Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
						if (simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_FLOAT);
					case Op.CONVERT_BOOL, Op.OP_NOT:
						if (simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_BOOL);
					case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR:
						if (simStack.pop() >= TAG_SENTINEL_BASE || simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_INT);
					case Op.OP_ADD, Op.OP_SUB:
						var rT = simStack.pop(), lT = simStack.pop();
						if (rT >= TAG_SENTINEL_BASE || lT >= TAG_SENTINEL_BASE) return null;
						if (lT == V.TAG_INT && rT == V.TAG_INT && outerTruncatedToInt32(pc + 1))
							simStack.push(V.TAG_INT);
						else
							simStack.push(V.TAG_FLOAT);
					case Op.OP_USHR, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
						if (simStack.pop() >= TAG_SENTINEL_BASE || simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_FLOAT);
					case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
						if (simStack.pop() >= TAG_SENTINEL_BASE || simStack.pop() >= TAG_SENTINEL_BASE) return null;
						simStack.push(V.TAG_BOOL);
					case Op.JUMP:
						var pops = b == Op.J_ALWAYS ? 0 : (b <= Op.J_FALSE ? 1 : 2);
						for (_ in 0...pops) if (simStack.pop() >= TAG_SENTINEL_BASE) return null;
						if (simStack.length != 0) return null;
					case Op.RET_VALUE:
						var rt = simStack.pop();
						if (rt >= TAG_SENTINEL_BASE || simStack.length != 0) return null;
						if (pass == 1) {
							hasRetVal = true;
							if (rt != V.TAG_INT) allRetInt = false;
							if (rt != V.TAG_BOOL) allRetBool = false;
							if (rt == V.TAG_BOOL && !allRetBool) return null;
						}
					case Op.RET_VOID:
						if (simStack.length != 0) return null;
						if (pass == 1) hasRetVoid = true;
					default:
						return null;
				}
				pc++;
			}
		}
		if (hasRetVoid && hasRetVal) return null;

		var retKind = !hasRetVal ? JitValKind.JVoid : (allRetInt ? JitValKind.JInt : (allRetBool ? JitValKind.JBool : JitValKind.JFloat));
		var retTag = !hasRetVal ? V.TAG_NULL : (allRetInt ? V.TAG_INT : (allRetBool ? V.TAG_BOOL : V.TAG_FLOAT));

		var hasOuter = usesOuterInOuter || outerNumMask != 0;
		var fullParamKinds = userParamKinds.copy();
		var expectedVtables = [for (_ in 0...userParamKinds.length) 0];
		for (_ in 0...specs.length) {
			fullParamKinds.push(JitValKind.JObj);
			expectedVtables.push(0);
		}
		if (hasOuter) {
			fullParamKinds.push(JitValKind.JObj);
			expectedVtables.push(outerVt);
		}
		var outerPtrReg = specs.length;

		var rm = new SwfRegMethod(body.debugName, body.methodIndex, body, fullParamKinds, retKind, retTag, false, expectedVtables);
		rm.numPtrRegs = specs.length + (hasOuter ? 1 : 0);
		rm.usesObjRegs = true;

		// Allocate virtual registers:
		// 1. userParams (1..userParamKinds.length)
		// 2. other local registers
		// 3. promoted non-escaping Activation scalar slots!
		// 4. scratch & operand stack
		var regSlot = [for (_ in 0...body.numRegs) -1];
		var nextI = 0;
		var nextF = 0;
		for (i in 0...userParamKinds.length) {
			if (userParamKinds[i] == JitValKind.JFloat) regSlot[1 + i] = nextF++;
			else regSlot[1 + i] = nextI++;
		}
		for (r in (1 + userParamKinds.length)...body.numRegs) {
			if (r == rAct) continue;
			if (localTags[r] == 0) localTags[r] = V.TAG_INT;
			if (localTags[r] == V.TAG_FLOAT) regSlot[r] = nextF++;
			else regSlot[r] = nextI++;
		}
		var actRegSlot = [for (_ in 0...32) -1];
		for (sid => _ in body.activationSlots) {
			if (sid >= 1 && sid <= 30 && !fnBySlot.exists(sid) && (escapedActMask & (1 << sid)) == 0) {
				if (actSlotTags[sid] == 0) actSlotTags[sid] = V.TAG_INT;
				if (actSlotTags[sid] == V.TAG_FLOAT) actRegSlot[sid] = nextF++;
				else actRegSlot[sid] = nextI++;
			}
		}
		var scratchI0 = nextI++;
		var scratchI1 = nextI++;
		var scratchF0 = nextF++;
		var stackBaseI = nextI;
		var stackBaseF = nextF;
		var maxS = body.maxStack + 6;
		rm.numIntRegs = stackBaseI + maxS;
		rm.numFloatRegs = stackBaseF + maxS;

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

		// Basic blocks for exact ROP_LABEL gas charging (including 6 prologue ops on entry block!)
		var blockEnd = [for (_ in 0...n) 0];
		var bStart = 6;
		for (pc in 6...n) {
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

		var inlinedFlags:Array<Bool> = [];
		var hasInlinedClosure = false;
		var maxInlLocalsI = 0;
		var maxInlLocalsF = 0;
		var maxInlStack = 0;
		for (si in 0...specs.length) {
			var ib = specs[si].innerBody;
			var it = ib.tape;
			var okInl = ib.opCount >= 2 && ib.opCount <= 28 && ib.handlers.length == 0;
			if (okInl) {
				for (ipc in 0...ib.opCount) {
					var iop = it[ipc << 2];
					if (iop == Op.JUMP || (ipc < ib.opCount - 1 && (iop == Op.RET_VALUE || iop == Op.RET_VOID))) {
						okInl = false;
						break;
					}
				}
			}
			inlinedFlags.push(okInl);
			if (okInl) {
				hasInlinedClosure = true;
				if (ib.numRegs > maxInlLocalsI) maxInlLocalsI = ib.numRegs;
				if (ib.numRegs > maxInlLocalsF) maxInlLocalsF = ib.numRegs;
				if (ib.maxStack + 4 > maxInlStack) maxInlStack = ib.maxStack + 4;
			}
		}
		var inlLocBaseI = rm.numIntRegs;
		var inlStkBaseI = inlLocBaseI + maxInlLocalsI;
		var inlLocBaseF = rm.numFloatRegs;
		var inlStkBaseF = inlLocBaseF + maxInlLocalsF;
		if (hasInlinedClosure) {
			rm.numIntRegs = inlStkBaseI + maxInlStack;
			rm.numFloatRegs = inlStkBaseF + maxInlStack;
		}

		var emitPc = 6;
		while (emitPc < n) {
			if (!reachable[emitPc]) {
				if (blockEnd[emitPc] > emitPc && emitPc + 1 < n && blockEnd[emitPc + 1] == 0)
					blockEnd[emitPc + 1] = blockEnd[emitPc];
				emitPc++;
				continue;
			}
			if (targets[emitPc]) stTags.resize(0);
			pcOffsets[emitPc] = rm.code.length >> 2;
			if (blockEnd[emitPc] > emitPc) {
				var charge = emitPc == 6 ? 6 : 0;
				for (q in emitPc...blockEnd[emitPc]) if (reachable[q]) charge++;
				emit(R.LABEL, 0, charge);
			}
			if (fnDefineStart.exists(emitPc)) {
				emitPc = fnDefineStart.get(emitPc);
				continue;
			}

			var idx = emitPc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var top = stTags.length;
			switch (op) {
				case Op.NOP, Op.COERCE_ANY:
				case Op.KILL_REG:
					if (a != rAct && a >= 1 && a < body.numRegs) {
						if (localTags[a] == V.TAG_FLOAT) emit(R.CONST_F, regSlot[a], addFltConst(0.0));
						else emit(R.CONST_I, regSlot[a], addIntConst(0));
					}
				case Op.DUP:
					var tg = stTags[top - 1];
					if (tg == V.TAG_FLOAT) emit(R.MOV_F, sF(top), sF(top - 1));
					else emit(R.MOV_I, sI(top), sI(top - 1));
					stTags.push(tg);
				case Op.POP:
					stTags.pop();
				case Op.SWAP:
					var t1 = stTags[top - 2], t2 = stTags[top - 1];
					if (t2 == TAG_ACT_REF) {
						// Move scalar at (top - 2) up to (top - 1); TAG_ACT_REF moves down to (top - 2)
						if (t1 == V.TAG_FLOAT) emit(R.MOV_F, sF(top - 1), sF(top - 2));
						else emit(R.MOV_I, sI(top - 1), sI(top - 2));
					} else if (t1 == TAG_ACT_REF) {
						if (t2 == V.TAG_FLOAT) emit(R.MOV_F, sF(top - 2), sF(top - 1));
						else emit(R.MOV_I, sI(top - 2), sI(top - 1));
					} else if (t1 == V.TAG_FLOAT && t2 == V.TAG_FLOAT) {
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
				case Op.GET_SCOPE_OBJ:
					stTags.push(TAG_ACT_REF);
				case Op.GET_GLOBAL_SCOPE, Op.PUSH_NULL:
					stTags.push(TAG_CALL_RECV);
				case Op.GET_LOCAL:
					if (a == rAct) {
						stTags.push(TAG_ACT_REF);
					} else {
						var lt = localTags[a];
						if (lt == V.TAG_FLOAT) emit(R.MOV_F, sF(top), regSlot[a]);
						else emit(R.MOV_I, sI(top), regSlot[a]);
						stTags.push(lt);
					}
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
						emit(R.CONST_F, scratchF0, addFltConst(op == Op.INCR_LOCAL ? 1.0 : -1.0));
						emit(R.ADD_F, regSlot[a], regSlot[a], scratchF0);
					}
				case Op.GET_SLOT:
					stTags.pop(); // pops TAG_ACT_REF
					var outD = top - 1;
					if (fnBySlot.exists(a)) {
						stTags.push(TAG_FN_BASE + fnBySlot.get(a));
					} else if ((escapedActMask & (1 << a)) == 0) {
						var ast = actSlotTags[a];
						if (ast == V.TAG_FLOAT) emit(R.MOV_F, sF(outD), actRegSlot[a]);
						else emit(R.MOV_I, sI(outD), actRegSlot[a]);
						stTags.push(ast);
					} else {
						if ((actIntSlotMask & (1 << a)) != 0 || actSlotTags[a] == V.TAG_INT) {
							emit(R.GET_SLOT_I, sI(outD), a);
							stTags.push(V.TAG_INT);
						} else {
							emit(R.GET_SLOT_F, sF(outD), a);
							stTags.push(V.TAG_FLOAT);
						}
					}
				case Op.SET_SLOT:
					var dVal = top - 1;
					var vt = stTags[dVal];
					if ((escapedActMask & (1 << a)) == 0) {
						if (actSlotTags[a] == V.TAG_FLOAT) {
							if (vt != V.TAG_FLOAT) emit(R.I2F, actRegSlot[a], sI(dVal));
							else emit(R.MOV_F, actRegSlot[a], sF(dVal));
						} else {
							var ir = toIntAt(dVal);
							emit(R.MOV_I, actRegSlot[a], ir);
						}
					} else {
						rm.writesAnySlot = true;
						if ((actIntSlotMask & (1 << a)) != 0 || actSlotTags[a] == V.TAG_INT) {
							var ir = toIntAt(dVal);
							emit(R.SET_SLOT_I, a, ir, V.TAG_INT);
						} else if (vt == V.TAG_INT || vt == V.TAG_BOOL) {
							emit(R.SET_SLOT_I, a, sI(dVal), vt);
						} else {
							var fr = toFltAt(dVal);
							emit(R.SET_SLOT_F, a, fr, V.TAG_FLOAT);
						}
					}
					stTags.pop();
					stTags.pop();
				case Op.FIND_PROP:
					stTags.push(classifyCastName(body, a));
				case Op.CALL_PROP:
					var valD = top - 1;
					var outD = top - 2;
					var castKind = stTags[outD];
					switch (castKind) {
						case TAG_CAST_INT:
							var ir = toIntAt(valD);
							emit(R.MOV_I, sI(outD), ir);
							stTags.pop();
							stTags[outD] = V.TAG_INT;
						case TAG_CAST_NUMBER:
							var fr = toFltAt(valD);
							emit(R.MOV_F, sF(outD), fr);
							stTags.pop();
							stTags[outD] = V.TAG_FLOAT;
						case TAG_CAST_UINT:
							var ir = toIntAt(valD);
							emit(R.U2F, sF(outD), ir);
							stTags.pop();
							stTags[outD] = V.TAG_FLOAT;
						default: // TAG_CAST_BOOL
							var tr = toTruthIntAt(valD);
							emit(R.CONST_I, scratchI0, addIntConst(0));
							emit(R.CMP_I, sI(outD), tr, scratchI0 | (R.CC_NEQ << 24));
							stTags.pop();
							stTags[outD] = V.TAG_BOOL;
					}
				case Op.CALL_STACK:
					var fnStackPos = top - a - 2;
					var fnIdx = stTags[fnStackPos] - TAG_FN_BASE;
					var sp = specs[fnIdx];
					if (inlinedFlags[fnIdx]) {
						var ib = sp.innerBody;
						var it = ib.tape;
						var iLocTags = [for (_ in 0...ib.numRegs) 0];
						for (ai in 0...a) {
							var argD = top - a + ai;
							var wantKind = sp.paramKinds[ai];
							if (wantKind == JitValKind.JFloat) {
								var fr = toFltAt(argD);
								emit(R.MOV_F, inlLocBaseF + 1 + ai, fr);
								iLocTags[1 + ai] = V.TAG_FLOAT;
							} else if (wantKind == JitValKind.JBool) {
								var br = toTruthIntAt(argD);
								emit(R.MOV_I, inlLocBaseI + 1 + ai, br);
								iLocTags[1 + ai] = V.TAG_BOOL;
							} else {
								var ir = toIntAt(argD);
								emit(R.MOV_I, inlLocBaseI + 1 + ai, ir);
								iLocTags[1 + ai] = V.TAG_INT;
							}
						}
						for (_ in 0...(a + 2))
							stTags.pop();
						emit(R.LABEL, 0, ib.opCount);
						var ist:Array<Int> = [];
						inline function isI(d:Int):Int return inlStkBaseI + d;
						inline function isF(d:Int):Int return inlStkBaseF + d;
						function iToInt(d:Int):Int {
							if (ist[d] == V.TAG_FLOAT) { emit(R.F2I, isI(d), isF(d)); ist[d] = V.TAG_INT; }
							else if (ist[d] == V.TAG_BOOL) ist[d] = V.TAG_INT;
							return isI(d);
						}
						function iToFlt(d:Int):Int {
							if (ist[d] != V.TAG_FLOAT) { emit(R.I2F, isF(d), isI(d)); ist[d] = V.TAG_FLOAT; }
							return isF(d);
						}
						var iTargets = [for (_ in 0...ib.opCount) false];
						for (ipc in 0...ib.opCount) {
							var iIdx = ipc << 2;
							var iop = it[iIdx], ia = it[iIdx + 1], ibArg = it[iIdx + 2];
							var itop = ist.length;
							switch (iop) {
								case Op.NOP, Op.COERCE_ANY:
								case Op.KILL_REG:
									if (ia >= 1 && ia < ib.numRegs) {
										if (iLocTags[ia] == V.TAG_FLOAT) emit(R.CONST_F, inlLocBaseF + ia, addFltConst(0.0));
										else emit(R.CONST_I, inlLocBaseI + ia, addIntConst(0));
									}
								case Op.DUP:
									var dtg = ist[itop - 1];
									if (dtg == V.TAG_FLOAT) emit(R.MOV_F, isF(itop), isF(itop - 1));
									else emit(R.MOV_I, isI(itop), isI(itop - 1));
									ist.push(dtg);
								case Op.POP: ist.pop();
								case Op.PUSH_INT: emit(R.CONST_I, isI(itop), addIntConst(ia)); ist.push(V.TAG_INT);
								case Op.PUSH_FLOAT, Op.PUSH_UINT: emit(R.CONST_F, isF(itop), addFltConst(ib.floatConsts[ia])); ist.push(V.TAG_FLOAT);
								case Op.PUSH_NAN: emit(R.CONST_F, isF(itop), addFltConst(Math.NaN)); ist.push(V.TAG_FLOAT);
								case Op.PUSH_TRUE, Op.PUSH_FALSE: emit(R.CONST_I, isI(itop), addIntConst(iop == Op.PUSH_TRUE ? 1 : 0)); ist.push(V.TAG_BOOL);
								case Op.GET_LOCAL:
									var ilt = iLocTags[ia];
									if (ilt == V.TAG_FLOAT) emit(R.MOV_F, isF(itop), inlLocBaseF + ia);
									else emit(R.MOV_I, isI(itop), inlLocBaseI + ia);
									ist.push(ilt);
								case Op.SET_LOCAL:
									var ivt = ist.pop();
									if (ivt == V.TAG_FLOAT) { emit(R.MOV_F, inlLocBaseF + ia, isF(itop - 1)); iLocTags[ia] = V.TAG_FLOAT; }
									else { emit(R.MOV_I, inlLocBaseI + ia, isI(itop - 1)); iLocTags[ia] = ivt; }
								case Op.INCR_LOCAL, Op.DECR_LOCAL:
									if (iLocTags[ia] == V.TAG_INT && ibArg != 0) emit(iop == Op.INCR_LOCAL ? R.INCR_I : R.DECR_I, inlLocBaseI + ia);
									else { emit(R.CONST_F, scratchF0, addFltConst(iop == Op.INCR_LOCAL ? 1.0 : -1.0)); emit(R.ADD_F, inlLocBaseF + ia, inlLocBaseF + ia, scratchF0); }
								case Op.FIND_PROP:
									ist.push(TAG_SENTINEL_BASE + 500 + ia);
								case Op.GET_LEX:
									var inm = ib.nameLocals[ia];
									var asid = nameToActSlot.get(inm);
									if (asid != null) {
										if ((actIntSlotMask & (1 << asid)) != 0 || actSlotTags[asid] == V.TAG_INT) {
											emit(R.GET_SLOT_I, isI(itop), asid);
											ist.push(V.TAG_INT);
										} else {
											emit(R.GET_SLOT_F, isF(itop), asid);
											ist.push(V.TAG_FLOAT);
										}
									} else {
										var ctr = receiver.classInfo.slotsByName.get(inm);
										if (ctr.typeCode == V.TYPE_INT) { emit(R.GET_OBJ_SLOT_I, isI(itop), outerPtrReg, ctr.slotId); ist.push(V.TAG_INT); }
										else { emit(R.GET_OBJ_SLOT_F, isF(itop), outerPtrReg, ctr.slotId); ist.push(V.TAG_FLOAT); }
									}
								case Op.SET_PROP:
									var inm2 = ib.nameLocals[ia];
									var asid2 = nameToActSlot.get(inm2);
									var dv2 = itop - 1;
									if (asid2 != null) {
										rm.writesAnySlot = true;
										if ((actIntSlotMask & (1 << asid2)) != 0 || actSlotTags[asid2] == V.TAG_INT) {
											var iir = iToInt(dv2);
											emit(R.SET_SLOT_I, asid2, iir, V.TAG_INT);
										} else if (ist[dv2] == V.TAG_INT || ist[dv2] == V.TAG_BOOL) {
											emit(R.SET_SLOT_I, asid2, isI(dv2), ist[dv2]);
										} else {
											var ifr = iToFlt(dv2);
											emit(R.SET_SLOT_F, asid2, ifr, V.TAG_FLOAT);
										}
									} else {
										var ctr2 = receiver.classInfo.slotsByName.get(inm2);
										if (ctr2.typeCode == V.TYPE_INT) { var iir2 = iToInt(dv2); emit(R.SET_OBJ_SLOT_I, outerPtrReg, iir2, ctr2.slotId | (V.TAG_INT << 16)); }
										else { var ifr2 = iToFlt(dv2); emit(R.SET_OBJ_SLOT_F, outerPtrReg, ifr2, ctr2.slotId); }
									}
									ist.pop(); ist.pop();
								case Op.CONVERT_INT: iToInt(itop - 1);
								case Op.CONVERT_DOUBLE: iToFlt(itop - 1);
								case Op.CONVERT_UINT: var uir = iToInt(itop - 1); emit(R.U2F, isF(itop - 1), uir); ist[itop - 1] = V.TAG_FLOAT;
								case Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
									var sir = iToInt(itop - 1);
									emit(iop == Op.OP_SIGN1 ? R.SIGN1_I : (iop == Op.OP_SIGN8 ? R.SIGN8_I : R.SIGN16_I), sir, sir);
								case Op.OP_INEG, Op.OP_BITNOT, Op.OP_IINCR, Op.OP_IDECR:
									var uir2 = iToInt(itop - 1);
									emit(iop == Op.OP_INEG ? R.NEG_I : (iop == Op.OP_BITNOT ? R.BITNOT_I : (iop == Op.OP_IINCR ? R.INCR_I : R.DECR_I)), uir2, uir2);
								case Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
									var ufr = iToFlt(itop - 1);
									if (iop == Op.OP_NEG) emit(R.NEG_F, ufr, ufr);
									else { emit(R.CONST_F, scratchF0, addFltConst(iop == Op.OP_INCR ? 1.0 : -1.0)); emit(R.ADD_F, ufr, ufr, scratchF0); }
								case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR:
									var ili = iToInt(itop - 2), iri = iToInt(itop - 1);
									var irop = switch (iop) {
										case Op.OP_IADD: R.ADD_I; case Op.OP_ISUB: R.SUB_I; case Op.OP_IMUL: R.MUL_I;
										case Op.OP_AND: R.AND_I; case Op.OP_OR: R.OR_I; case Op.OP_XOR: R.XOR_I;
										case Op.OP_SHL: R.SHL_I; case Op.OP_SHR: R.SHR_I; default: R.USHR_I;
									};
									emit(irop, ili, ili, iri);
									ist.pop();
									if (iop == Op.OP_USHR) { emit(R.U2F, isF(itop - 2), ili); ist[itop - 2] = V.TAG_FLOAT; }
									else ist[itop - 2] = V.TAG_INT;
								case Op.OP_ADD, Op.OP_SUB:
									var canI = ist[itop - 2] == V.TAG_INT && ist[itop - 1] == V.TAG_INT;
									if (canI) {
										// Check if remaining ops in single-block ib truncate to int32
										var q2 = ipc + 1, rel2 = 0, adds2 = 1, truncOk = false;
										while (q2 < ib.opCount) {
											var qo = it[q2 << 2], qa = it[(q2 << 2) + 1];
											if (qo == Op.NOP || qo == Op.COERCE_ANY) {}
											else if (qo == Op.PUSH_INT) { rel2++; if (rel2 > 3) break; }
											else if (qo == Op.GET_LOCAL && qa >= 1 && qa < iLocTags.length && iLocTags[qa] == V.TAG_INT) { rel2++; if (rel2 > 3) break; }
											else if (qo == Op.GET_LEX) {
												var qnm = ib.nameLocals[qa];
												var qas = nameToActSlot.get(qnm);
												var isIntLex = qas != null ? ((actIntSlotMask & (1 << qas)) != 0 || actSlotTags[qas] == V.TAG_INT)
													: (receiver.classInfo.slotsByName.get(qnm).typeCode == V.TYPE_INT);
												if (!isIntLex) break;
												rel2++; if (rel2 > 3) break;
											} else if (qo == Op.CONVERT_INT) { truncOk = (rel2 == 0); break; }
											else if (qo == Op.OP_AND || qo == Op.OP_OR || qo == Op.OP_XOR || qo == Op.OP_SHL || qo == Op.OP_SHR) { truncOk = (rel2 == 0 || rel2 == 1); break; }
											else if (qo == Op.OP_ADD || qo == Op.OP_SUB) { if (rel2 != 1 || adds2 >= 4) break; rel2 = 0; adds2++; }
											else break;
											q2++;
										}
										canI = truncOk;
									}
									if (canI) {
										emit(iop == Op.OP_ADD ? R.ADD_I : R.SUB_I, isI(itop - 2), isI(itop - 2), isI(itop - 1));
										ist.pop();
										ist[itop - 2] = V.TAG_INT;
									} else {
										var ilf = iToFlt(itop - 2), irf = iToFlt(itop - 1);
										emit(iop == Op.OP_ADD ? R.ADD_F : R.SUB_F, ilf, ilf, irf);
										ist.pop();
										ist[itop - 2] = V.TAG_FLOAT;
									}
								case Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
									var mlf = iToFlt(itop - 2), mrf = iToFlt(itop - 1);
									emit(iop == Op.OP_MUL ? R.MUL_F : (iop == Op.OP_DIV ? R.DIV_F : R.MOD_F), mlf, mlf, mrf);
									ist.pop();
									ist[itop - 2] = V.TAG_FLOAT;
								case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
									var icc = switch (iop) {
										case Op.OP_LT: R.CC_LT; case Op.OP_LTE: R.CC_LTE;
										case Op.OP_GT: R.CC_GT; case Op.OP_GTE: R.CC_GTE; default: R.CC_EQ;
									};
									if (ist[itop - 2] == V.TAG_INT && ist[itop - 1] == V.TAG_INT) {
										emit(R.CMP_I, isI(itop - 2), isI(itop - 2), isI(itop - 1) | (icc << 24));
									} else {
										var clf = iToFlt(itop - 2), crf = iToFlt(itop - 1);
										emit(R.CMP_F, isI(itop - 2), clf, crf | (icc << 24));
									}
									ist.pop();
									ist[itop - 2] = V.TAG_BOOL;
								case Op.RET_VALUE:
									if (sp.retKind == JitValKind.JFloat) {
										var rfr = iToFlt(0);
										emit(R.MOV_F, sF(fnStackPos), rfr);
										stTags.push(V.TAG_FLOAT);
									} else {
										var rir = iToInt(0);
										emit(R.MOV_I, sI(fnStackPos), rir);
										stTags.push(sp.retTag);
									}
									ist.pop();
								case Op.RET_VOID:
									emit(R.CONST_I, sI(fnStackPos), addIntConst(0));
									stTags.push(V.TAG_INT);
								default:
									return null;
							}
						}
					} else {
						var siteArgs:Array<Int> = [];
						for (ai in 0...a) {
							var argD = top - a + ai;
							var wantKind = sp.paramKinds[ai];
							if (wantKind == JitValKind.JFloat) {
								var fr = toFltAt(argD);
								siteArgs.push((JitValKind.JFloat << 16) | fr);
							} else if (wantKind == JitValKind.JBool) {
								var br = toTruthIntAt(argD);
								siteArgs.push((JitValKind.JInt << 16) | br);
							} else {
								var ir = toIntAt(argD);
								siteArgs.push((JitValKind.JInt << 16) | ir);
							}
						}
						var siteIdx = rm.callArgs.length;
						rm.callArgs.push(siteArgs);
						for (_ in 0...(a + 2))
							stTags.pop();
						if (sp.retKind == JitValKind.JFloat) {
							emit(R.CALL_CLOSURE, sF(fnStackPos), fnIdx, (JitValKind.JFloat << 16) | siteIdx);
							stTags.push(V.TAG_FLOAT);
						} else if (sp.retKind == JitValKind.JInt || sp.retKind == JitValKind.JBool) {
							emit(R.CALL_CLOSURE, sI(fnStackPos), fnIdx, (JitValKind.JInt << 16) | siteIdx);
							stTags.push(sp.retTag);
						} else {
							emit(R.CALL_CLOSURE, -1, fnIdx, siteIdx);
							emit(R.CONST_I, sI(fnStackPos), addIntConst(0));
							stTags.push(V.TAG_INT);
						}
					}
				case Op.GET_LEX:
					var ob = outerLexMap.get(a);
					if (ob.traitTypeCode == V.TYPE_INT) {
						emit(R.GET_OBJ_SLOT_I, sI(top), outerPtrReg, ob.slotId);
						stTags.push(V.TAG_INT);
					} else {
						emit(R.GET_OBJ_SLOT_F, sF(top), outerPtrReg, ob.slotId);
						stTags.push(V.TAG_FLOAT);
					}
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
					if (stTags[top - 2] == V.TAG_INT && stTags[top - 1] == V.TAG_INT && outerTruncatedToInt32(emitPc + 1)) {
						var li = sI(top - 2), ri = sI(top - 1);
						emit(op == Op.OP_ADD ? R.ADD_I : R.SUB_I, li, li, ri);
						stTags.pop();
						stTags[top - 2] = V.TAG_INT;
					} else {
						var lf = toFltAt(top - 2), rf = toFltAt(top - 1);
						emit(op == Op.OP_ADD ? R.ADD_F : R.SUB_F, lf, lf, rf);
						stTags.pop();
						stTags[top - 2] = V.TAG_FLOAT;
					}
				case Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
					var l = toFltAt(top - 2), r = toFltAt(top - 1);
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
						var lf = toFltAt(top - 2), rf = toFltAt(top - 1);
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
			emitPc++;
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
			specs: specs,
			escapedActMask: escapedActMask,
			actIntSlotMask: actIntSlotMask,
			outerNumMask: outerNumMask,
			hasOuter: hasOuter,
			usesGlobalCasts: usesGlobalCasts,
			hasInlinedClosure: hasInlinedClosure
		};
	}
}
#end
