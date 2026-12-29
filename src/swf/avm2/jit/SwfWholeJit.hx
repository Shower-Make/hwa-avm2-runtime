package swf.avm2.jit;

#if hl
import hl.Bytes as HlBytes;
import hl.NativeArray;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Array;
import swf.avm2.SwfAvm2Builtins;
import swf.avm2.SwfAvm2CallOps;
import swf.avm2.SwfAvm2Class;
import swf.avm2.SwfAvm2DisplayOps;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2PropertyOps;
import swf.avm2.SwfAvm2PropertyOps.PropertyRef;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Shape;
import swf.avm2.SwfAvm2Undefined;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.jit.SwfAbcToHlJit.JitValKind;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
import swf.avm2.jit.SwfAbcToHlJit.SwfRegMethod;
import swf.avm2.jit.SwfMixedJit.MixedPlan;

private enum abstract LocalRegKind(Int) to Int {
	var LKThis = 0;
	var LKInt = 1;
	var LKBool = 2;
	var LKFloat = 3;
	var LKStr = 4;
	var LKDyn = 5;
}

private enum WStackVal {
	WKThis;
	WKGlobal;
	WKInt(reg:Int);
	WKBool(reg:Int);
	WKFloat(reg:Int);
	WKStr(reg:Int, constText:Null<String>);
	WKMathLex(nameIdx:Int);
	WKCastLex(castName:String, nameIdx:Int);
	WKFindThis(nameIdx:Int, strict:Bool);
	WKDyn(reg:Int);
}

typedef WholeSiteInfo = {
	final siteKind:Int; // 1=PROP_GET, 2=PROP_SET, 3=LATE_GET, 4=LATE_SET, 5=LEX_GET, 6=CALL_PROP, 7=CALL_SUPER, 8=CONSTRUCT_PROP, 9=IS_TYPE, 10=AS_TYPE, 11=COERCE_TYPE
	final pc:Int;
	final refund:Int;
	final namePoolIdx:Int;
	final propName:String;
	final packages:Null<Array<String>>;
	final clipReadCode:Int;
	final clipWriteCode:Int;
	final flags:Int; // bit0=wantRet, bit1=isStrict, bit2=isLexCall, bit3=isStringLen
	final nameObjConstIdx:Int;
};

class WholeMethodCompiled {
	public final plan:MixedPlan;
	public final rm:SwfRegMethod;
	public final cls:Null<AbcClassInfo>;
	public final unitIndex:Int;
	public final abcMethodIndex:Int;
	public final minArgs:Int;
	public final minWholeGas:Int;
	public final receiverIsClip:Bool;
	public final objConsts:Array<Dynamic> = [];
	public final sites:Array<WholeSiteInfo> = [];
	public final paramTypeCodes:Array<Int> = [];
	public final optDefTags:Array<Int> = [];
	public final optDefNums:Array<Float> = [];
	public final optDefObjIdx:Array<Int> = [];
	public var numValRegs:Int = 0;
	public var numLocalValRegs:Int = 0;
	public var uncaughtTraps:Int = 0;
	public var normalExits:Int = 0;
	public var directFieldReads:Int = 0;
	public var objConstBase:Int = 0;
	public var bundlePtr:Null<HlBytes> = null;
	public var methodSlot:Int = -1;
	public var hasLateWrite:Bool = false;
	public final writtenPropNames:Array<String> = [];
	public final boundCallees:Array<WholeMethodCompiled> = [];

	public inline function addWrittenProp(name:String):Void {
		if (name != null && name != "" && !writtenPropNames.contains(name))
			writtenPropNames.push(name);
	}

	public inline function addBoundCallee(sub:WholeMethodCompiled):Void {
		if (sub != null && sub != this && !boundCallees.contains(sub))
			boundCallees.push(sub);
	}

	public function new(plan:MixedPlan, rm:SwfRegMethod, cls:Null<AbcClassInfo>, minArgs:Int, minWholeGas:Int, receiverIsClip:Bool) {
		this.plan = plan;
		this.rm = rm;
		this.cls = cls;
		this.unitIndex = rm.body.unitIndex;
		this.abcMethodIndex = rm.body.methodIndex;
		this.minArgs = minArgs;
		this.minWholeGas = minWholeGas;
		this.receiverIsClip = receiverIsClip;
	}
}

/**
 * HashLink `jit.c`-style Whole-Method Native SLJIT Compiler & Haxe Slow-Path IC Binder.
 *
 * Compiles general AS3 methods (including `MovieClip` subclasses, `dynamic` classes, `String`,
 * `Object`, `*`, `{}` literals, `[]` arrays, `obj[key]`, and polymorphic cross-object calls)
 * into a single native SLJIT machine function with zero `ArenaFrame` allocation and C-side
 * 2-way/4-way Polymorphic Inline Caches.
 */
@:access(swf.avm2.SwfAvm2Runtime)
@:access(swf.avm2.jit.SwfMixedJit)
class SwfWholeJit {
	static inline var SITE_PROP_GET = 1;
	static inline var SITE_PROP_SET = 2;
	static inline var SITE_LATE_GET = 3;
	static inline var SITE_LATE_SET = 4;
	static inline var SITE_LEX_GET = 5;
	static inline var SITE_CALL_PROP = 6;
	static inline var SITE_CALL_SUPER = 7;
	static inline var SITE_CONSTRUCT_PROP = 8;
	static inline var SITE_IS_TYPE = 9;
	static inline var SITE_AS_TYPE = 10;
	static inline var SITE_COERCE_TYPE = 11;

	static inline var WAY_FIXED_SLOT = 1;
	static inline var WAY_DYN_SHAPE = 2;
	static inline var WAY_CLIP_PROP = 3;
	static inline var WAY_REC_INLINE = 4;
	static inline var WAY_REC_EXT = 5;
	static inline var WAY_GEOM_PROP = 6;

	static inline var WSLOW_PROP_GET = 1;
	static inline var WSLOW_PROP_SET = 2;
	static inline var WSLOW_LATE_GET = 3;
	static inline var WSLOW_LATE_SET = 4;
	static inline var WSLOW_LEX_GET = 5;
	static inline var WSLOW_CALL_PROP = 6;
	static inline var WSLOW_COERCE = 7;
	static inline var WSLOW_DYN_OP = 8;
	static inline var WSLOW_NEW_ARR_OR_OBJ = 9;
	static inline var WSLOW_THIS_SLOT = 10;

	static final bundleGroups:Array<Null<Array<WholeMethodCompiled>>> = [null];
	static final recycledBundleUids:Array<Int> = [];

	static function allocBundleUid(list:Array<WholeMethodCompiled>):Int {
		if (recycledBundleUids.length > 0) {
			var uid = recycledBundleUids.pop();
			bundleGroups[uid] = list;
			return uid;
		}
		var uid = bundleGroups.length;
		bundleGroups.push(list);
		return uid;
	}

	public static function releaseBundleUid(uid:Int):Void {
		if (uid > 0 && uid < bundleGroups.length && bundleGroups[uid] != null) {
			bundleGroups[uid] = null;
			recycledBundleUids.push(uid);
		}
	}

	public static function compilePlansForBundle(
		module:SwfAbcModule,
		cls:Null<AbcClassInfo>,
		mixedPlans:Array<MixedPlan>,
		registerOnVtable:Bool = true
	):Null<SwfClassJitBundle> {
		if (!SwfSljitNative.ensureWholeCalibrated())
			return null;

		var compiledList:Array<WholeMethodCompiled> = [];
		var regMethods:Array<SwfRegMethod> = [];
		var allPinnedObjs:Array<Dynamic> = [];

		for (plan in mixedPlans) {
			if (plan == null || plan.initializer || plan.isStatic)
				continue;
			var wc = tryLowerWholeMethod(module, cls, plan);
			if (wc != null) {
				wc.objConstBase = allPinnedObjs.length;
				for (o in wc.objConsts)
					allPinnedObjs.push(o);
				wc.methodSlot = compiledList.length;
				compiledList.push(wc);
				regMethods.push(wc.rm);
			}
		}

		if (compiledList.length == 0)
			return null;

		var bPtr = SwfSljitNative.rawAllocBundle(compiledList.length);
		if (bPtr == null)
			return null;

		var pinnedArr:Null<NativeArray<Dynamic>> = null;
		if (allPinnedObjs.length > 0) {
			pinnedArr = new NativeArray<Dynamic>(allPinnedObjs.length);
			for (i in 0...allPinnedObjs.length)
				pinnedArr[i] = allPinnedObjs[i];
			SwfSljitNative.setBundlePinnedObjs(bPtr, pinnedArr);
		}

		var bUid = allocBundleUid(compiledList);
		var dummyBuf = new HlBytes(16);
		var metaBuf = new HlBytes(21 * 4);

		for (idx in 0...compiledList.length) {
			var wc = compiledList[idx];
			var rm = wc.rm;
			var opCount = rm.code.length >> 2;
			var intConstCnt = rm.intConsts.length;
			var fltConstCnt = rm.floatConsts.length;
			var numCallSites = rm.callArgs.length;
			var numWholeSites = wc.sites.length;
			var pCount = rm.paramKinds.length;

			metaBuf.setI32(0, rm.numIntRegs);
			metaBuf.setI32(4, rm.numFloatRegs);
			metaBuf.setI32(8, rm.numPtrRegs);
			metaBuf.setI32(12, wc.numValRegs);
			metaBuf.setI32(16, pCount);
			metaBuf.setI32(20, wc.minArgs);
			metaBuf.setI32(24, rm.retKind);
			metaBuf.setI32(28, rm.retTag);
			metaBuf.setI32(32, numCallSites);
			metaBuf.setI32(36, intConstCnt);
			metaBuf.setI32(40, fltConstCnt);
			metaBuf.setI32(44, opCount);
			metaBuf.setI32(48, wc.unitIndex);
			metaBuf.setI32(52, wc.abcMethodIndex);
			metaBuf.setI32(56, rm.writesAnySlot ? 1 : 0);
			metaBuf.setI32(60, numWholeSites);
			metaBuf.setI32(64, wc.objConstBase);
			metaBuf.setI32(68, wc.objConsts.length);
			metaBuf.setI32(72, wc.receiverIsClip ? 1 : 0);
			metaBuf.setI32(76, bUid);
			metaBuf.setI32(80, wc.numLocalValRegs);

			var paramInts:Array<Int> = [];
			for (pi in 0...pCount) {
				paramInts.push(rm.paramKinds[pi]);
				paramInts.push(pi < rm.paramExpectedVtables.length ? rm.paramExpectedVtables[pi] : 0);
				paramInts.push(wc.paramTypeCodes[pi]);
				paramInts.push(wc.optDefTags[pi]);
				paramInts.push(wc.optDefObjIdx[pi]);
			}
			var pmPtr = paramInts.length > 0 ? HlBytes.getArray(paramInts) : dummyBuf;
			var onPtr = wc.optDefNums.length > 0 ? HlBytes.getArray(wc.optDefNums) : dummyBuf;

			var siteInts:Array<Int> = [];
			for (s in wc.sites) {
				siteInts.push(s.siteKind);
				siteInts.push(s.pc);
				siteInts.push(s.refund);
				siteInts.push(s.namePoolIdx);
				siteInts.push(s.clipReadCode);
				siteInts.push(s.clipWriteCode);
				siteInts.push(s.flags);
				siteInts.push(s.nameObjConstIdx);
			}
			var smPtr = siteInts.length > 0 ? HlBytes.getArray(siteInts) : dummyBuf;
			var codePtr = rm.code.length > 0 ? HlBytes.getArray(rm.code) : dummyBuf;
			var icPtr = intConstCnt > 0 ? HlBytes.getArray(rm.intConsts) : dummyBuf;
			var fcPtr = fltConstCnt > 0 ? HlBytes.getArray(rm.floatConsts) : dummyBuf;

			var callOffsets:Array<Int> = [];
			var callCounts:Array<Int> = [];
			var callFlat:Array<Int> = [];
			for (cs in 0...numCallSites) {
				var ca = rm.callArgs[cs];
				callOffsets.push(callFlat.length);
				callCounts.push(ca.length);
				for (v in ca)
					callFlat.push(v);
			}
			var coPtr = numCallSites > 0 ? HlBytes.getArray(callOffsets) : dummyBuf;
			var ccPtr = numCallSites > 0 ? HlBytes.getArray(callCounts) : dummyBuf;
			var cfPtr = callFlat.length > 0 ? HlBytes.getArray(callFlat) : dummyBuf;

			if (!SwfSljitNative.rawCompileWholeMethod(
				bPtr, idx, metaBuf, pmPtr, onPtr, smPtr, codePtr, icPtr, fcPtr, coPtr, ccPtr, cfPtr, callFlat.length
			)) {
				releaseBundleUid(bUid);
				SwfSljitNative.freeBundle(bPtr);
				return null;
			}
		}

		var wBundle = new SwfClassJitBundle(regMethods, [], []);
		wBundle.sljitHandle = bPtr;
		wBundle.pinnedObjs = pinnedArr;
		wBundle.wholeBundleUid = bUid;
		wBundle.isSljitNative = true;
		wBundle.isNativeHlJit = true;
		if (registerOnVtable && cls != null && cls.vtableId > 0)
			SwfSljitNative.registerWholeVtableBundle(cls.vtableId, bPtr);

		for (wc in compiledList) {
			wc.bundlePtr = bPtr;
			wc.plan.wholeCompiled = wc;
			wc.plan.wholeGroupMethods = compiledList;
		}
		return wBundle;
	}

	static function tryLowerWholeMethod(module:SwfAbcModule, cls:Null<AbcClassInfo>, plan:MixedPlan):Null<WholeMethodCompiled> {
		var body = plan.method.body;
		var n = body.opCount;
		if (n < 2 || n > SwfMixedJit.MAX_BODY_OPS || body.handlers.length != 0 || plan.guardedCalls != 0)
			return null;
		if (body.needsArguments || body.needsRest || body.paramCount > 28)
			return null;

		var tape = body.tape;
		var targets = [for (_ in 0...n + 1) false];
		targets[0] = true;

		// 1. Pre-scan opcodes: reject closure/activation/with/for..in/MOPS/throw/super-get-set bodies
		for (pc in 0...n) {
			if (plan.heights[pc] < 0)
				continue; // unreachable dead instructions after terminal jump/return
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			switch (op) {
				case Op.THROW, Op.GET_SUPER, Op.SET_SUPER, Op.PUSH_WITH, Op.NEXT_NAME, Op.HAS_NEXT, Op.NEXT_VALUE, Op.HAS_NEXT2,
					Op.NEW_FUNCTION, Op.CALL_STACK, Op.CALL_METHOD, Op.CALL_STATIC, Op.CONSTRUCT_SUPER, Op.APPLY_TYPE,
					Op.NEW_ACTIVATION, Op.NEW_CLASS, Op.GET_DESCENDANTS, Op.NEW_CATCH, Op.FIND_DEF, Op.DELETE_PROP,
					Op.SET_THIS, Op.GET_OUTER_SCOPE, Op.ESC_XELEM, Op.ESC_XATTR, Op.CHECK_FILTER, Op.UNSUPPORTED:
					return null;
				case Op.MOPS_LI8, Op.MOPS_LI16, Op.MOPS_LI32, Op.MOPS_LF32, Op.MOPS_LF64,
					Op.MOPS_SI8, Op.MOPS_SI16, Op.MOPS_SI32, Op.MOPS_SF32, Op.MOPS_SF64:
					return null;
				case Op.PUSH_SCOPE:
					// Allow standard entry prologue `0: GET_THIS, 1: PUSH_SCOPE` with no inner scope manipulation
					if (pc != 1 || tape[0] != Op.GET_THIS || targets[1])
						return null;
				case Op.POP_SCOPE:
					return null;
				case Op.GET_SCOPE_OBJ:
					if (a != 0)
						return null;
				case Op.JUMP:
					if (a < 0 || a >= n) return null;
					targets[a] = true;
					if (b != Op.J_ALWAYS && pc + 1 < n)
						targets[pc + 1] = true;
				case Op.SWITCH:
					if (a < 0 || a >= n || b < 0 || b >= body.switchTables.length) return null;
					targets[a] = true;
					for (t in body.switchTables[b]) {
						if (t < 0 || t >= n) return null;
						targets[t] = true;
					}
				case Op.FIND_PROP, Op.GET_LEX, Op.GET_PROP, Op.SET_PROP, Op.CALL_PROP, Op.CALL_SUPER, Op.CONSTRUCT_PROP:
					if (a < 0 || a >= body.namePool.length) return null;
					var nk = body.namePool[a];
					switch (nk) {
						case RQName(_, _, _), RMulti(_, _):
						case RLate(_) if (op == Op.GET_PROP || op == Op.SET_PROP):
						default:
							return null;
					}
				default:
			}
		}

		var hasEntryScope = n >= 2 && tape[0] == Op.GET_THIS && tape[4] == Op.PUSH_SCOPE && !targets[1];
		var receiverIsClip = cls == null || cls.isSubtypeOf("flash.display.DisplayObject");

		// 2. Classify formal parameters & infer unboxed local register banks (`JInt`, `JBool`, `JFloat`, `JObj(String)`, `JDyn`)
		var numRegs = body.numRegs;
		var paramCount = body.paramCount;
		var regWriteMask = [for (_ in 0...numRegs) 0]; // bit0=Int, bit1=Bool, bit2=Float, bit3=Str, bit4=Other/Killed
		var regKilled = [for (_ in 0...numRegs) false];

		for (pi in 0...paramCount) {
			var r = pi + 1;
			var tc = pi < body.paramTypeCodes.length ? body.paramTypeCodes[pi] : V.TYPE_ANY;
			regWriteMask[r] = switch (tc) {
				case V.TYPE_INT: 1;
				case V.TYPE_BOOL: 2;
				case V.TYPE_NUMBER, V.TYPE_UINT: 4;
				case V.TYPE_STRING: 8;
				default: 16;
			};
		}

		// Conservative single-pass expression result tagger for local write classification
		var prevOp = -1;
		for (pc in 0...n) {
			if (plan.heights[pc] < 0) continue;
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			if (op == Op.KILL_REG && a > 0 && a < numRegs) {
				regKilled[a] = true;
				regWriteMask[a] |= 16;
			} else if (op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) {
				if (a > 0 && a < numRegs)
					regWriteMask[a] |= (b != 0 ? 1 : 4);
			} else if (op == Op.SET_LOCAL && a > 0 && a < numRegs) {
				var wBit = switch (prevOp) {
					case Op.PUSH_INT, Op.CONVERT_INT, Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_IINCR, Op.OP_IDECR,
						Op.OP_INEG, Op.OP_BITNOT, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR,
						Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16: 1;
					case Op.PUSH_TRUE, Op.PUSH_FALSE, Op.CONVERT_BOOL, Op.OP_NOT, Op.IS_TYPE, Op.OP_IS, Op.INSTANCE_OF,
						Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE: 2;
					case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN, Op.CONVERT_DOUBLE, Op.CONVERT_UINT,
						Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD, Op.OP_NEG, Op.OP_INCR, Op.OP_DECR, Op.OP_USHR: 4;
					case Op.PUSH_STRING, Op.COERCE_STRING, Op.CONVERT_STRING, Op.TYPE_OF: 8;
					default: 16;
				};
				regWriteMask[a] |= wBit;
			}
			prevOp = op;
		}

		// Verify non-parameter locals are written in entry block 0 before any read or branch!
		var initInEntryBlock = [for (_ in 0...numRegs) false];
		var readBeforeInit = [for (_ in 0...numRegs) false];
		for (pi in 0...paramCount) initInEntryBlock[pi + 1] = true;
		for (pc in 0...n) {
			if (pc > 0 && targets[pc]) break;
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			if (op == Op.GET_LOCAL || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) {
				if (a > 0 && a < numRegs && !initInEntryBlock[a])
					readBeforeInit[a] = true;
			} else if (op == Op.SET_LOCAL) {
				if (a > 0 && a < numRegs && !readBeforeInit[a])
					initInEntryBlock[a] = true;
			} else if (op == Op.JUMP || op == Op.SWITCH || op == Op.RET_VOID || op == Op.RET_VALUE) {
				break;
			}
		}

		var localKinds:Array<LocalRegKind> = [for (_ in 0...numRegs) LKDyn];
		var localPhysReg:Array<Int> = [for (_ in 0...numRegs) -1];
		localKinds[0] = LKThis;

		var numIntRegs = 0;
		var numFloatRegs = 0;
		var numPtrRegs = 0;
		var numValRegs = 0;

		var paramKinds:Array<Int> = [];
		var paramExpVt:Array<Int> = [];
		var paramTypeCodes:Array<Int> = [];

		for (pi in 0...paramCount) {
			var r = pi + 1;
			var tc = pi < body.paramTypeCodes.length ? body.paramTypeCodes[pi] : V.TYPE_ANY;
			var wm = regWriteMask[r];
			var expVt = 0;
			if (tc == V.TYPE_CUSTOM && pi < body.paramTypeNames.length) {
				var tCls = module.classesByName.get(body.paramTypeNames[pi]);
				// Only fast-guard exact final/leaf class vtable in C; subclasses fall back or use whole slow check
				if (tCls != null && tCls.isFinal)
					expVt = tCls.vtableId;
			}
			paramTypeCodes.push(tc);
			paramExpVt.push(expVt);

			if (!regKilled[r] && tc == V.TYPE_INT && wm == 1) {
				localKinds[r] = LKInt;
				localPhysReg[r] = numIntRegs++;
				paramKinds.push(JitValKind.JInt);
			} else if (!regKilled[r] && tc == V.TYPE_BOOL && wm == 2) {
				localKinds[r] = LKBool;
				localPhysReg[r] = numIntRegs++;
				paramKinds.push(JitValKind.JBool);
			} else if (!regKilled[r] && (tc == V.TYPE_NUMBER || tc == V.TYPE_UINT) && (wm == 4 || wm == 5)) {
				localKinds[r] = LKFloat;
				localPhysReg[r] = numFloatRegs++;
				paramKinds.push(JitValKind.JFloat);
			} else if (!regKilled[r] && tc == V.TYPE_STRING && wm == 8) {
				localKinds[r] = LKStr;
				localPhysReg[r] = numPtrRegs++;
				paramKinds.push(JitValKind.JObj);
			} else {
				localKinds[r] = LKDyn;
				localPhysReg[r] = numValRegs++;
				paramKinds.push(JitValKind.JDyn);
			}
		}

		for (r in (paramCount + 1)...numRegs) {
			var wm = regWriteMask[r];
			if (!regKilled[r] && initInEntryBlock[r] && !readBeforeInit[r]) {
				if (wm == 1) {
					localKinds[r] = LKInt;
					localPhysReg[r] = numIntRegs++;
					continue;
				}
				if (wm == 2) {
					localKinds[r] = LKBool;
					localPhysReg[r] = numIntRegs++;
					continue;
				}
				if (wm == 4 || wm == 5) {
					localKinds[r] = LKFloat;
					localPhysReg[r] = numFloatRegs++;
					continue;
				}
				if (wm == 8) {
					localKinds[r] = LKStr;
					localPhysReg[r] = numPtrRegs++;
					continue;
				}
			}
			localKinds[r] = LKDyn;
			localPhysReg[r] = numValRegs++;
		}

		var numLocalValRegs = numValRegs;
		// Determine method return signature
		var retTypeCode = body.returnTypeCode;
		var retKind:Int = switch (retTypeCode) {
			case V.TYPE_INT: JitValKind.JInt;
			case V.TYPE_BOOL: JitValKind.JBool;
			case V.TYPE_NUMBER, V.TYPE_UINT: JitValKind.JFloat;
			case V.TYPE_STRING: JitValKind.JObj;
			default: (body.returnTypeName == "void" ? JitValKind.JVoid : JitValKind.JDyn);
		};
		var retTag:Int = switch (retKind) {
			case JitValKind.JInt: V.TAG_INT;
			case JitValKind.JBool: V.TAG_BOOL;
			case JitValKind.JFloat: V.TAG_FLOAT;
			case JitValKind.JVoid: V.TAG_NULL;
			default: V.TAG_OBJ;
		};

		var rm = new SwfRegMethod(plan.method.name, body.methodIndex, body, paramKinds, retKind, retTag, false, paramExpVt);
		var minArgs = body.optStartParam >= 0 && body.optStartParam <= paramCount ? body.optStartParam : paramCount;
		var minWholeGas = n * 2 > 256 ? n * 2 : 256;
		var wc = new WholeMethodCompiled(plan, rm, cls, minArgs, minWholeGas, receiverIsClip);
		wc.numLocalValRegs = numLocalValRegs;
		for (tc in paramTypeCodes)
			wc.paramTypeCodes.push(tc);

		function internObjConst(obj:Dynamic):Int {
			for (i in 0...wc.objConsts.length)
				if (wc.objConsts[i] == obj)
					return i;
			wc.objConsts.push(obj);
			return wc.objConsts.length - 1;
		}

		for (pi in 0...paramCount) {
			if (body.optStartParam >= 0 && pi >= body.optStartParam) {
				var oi = pi - body.optStartParam;
				var ot = body.optTags[oi];
				var on = body.optNums[oi];
				var oo:Dynamic = body.optObjs[oi];
				wc.optDefTags.push(ot);
				wc.optDefNums.push(on);
				wc.optDefObjIdx.push(ot == V.TAG_OBJ && oo != null ? internObjConst(oo) : -1);
			} else {
				wc.optDefTags.push(V.TAG_UNDEFINED);
				wc.optDefNums.push(0.0);
				wc.optDefObjIdx.push(-1);
			}
		}

		// Allocate dedicated `this` pointer reg (pReg 0 if needed lazily) & join-point JDyn stack slots
		var thisPtrReg:Int = -1;
		function getThisPtrReg():Int {
			if (thisPtrReg < 0)
				thisPtrReg = numPtrRegs++;
			return thisPtrReg;
		}

		var maxJoinHeight = 0;
		for (pc in 0...n) {
			if (targets[pc] && plan.heights[pc] > maxJoinHeight)
				maxJoinHeight = plan.heights[pc];
		}
		var joinStackVRegs = [for (_ in 0...maxJoinHeight) numValRegs++];

		// Precompute basic-block end PCs so every instruction at `pc` knows exact `refund = blockEnd - 1 - pc`
		var blockEndOf = [for (_ in 0...n) n];
		var curEnd = n;
		var pScan = n - 1;
		while (pScan >= 0) {
			var opS = tape[pScan << 2];
			if (opS == Op.JUMP || opS == Op.SWITCH || opS == Op.RET_VOID || opS == Op.RET_VALUE)
				curEnd = pScan + 1;
			blockEndOf[pScan] = curEnd;
			if (targets[pScan])
				curEnd = pScan;
			pScan--;
		}

		inline function emit(op:Int, d:Int = 0, a:Int = 0, b:Int = 0):Void {
			rm.code.push(op);
			rm.code.push(d);
			rm.code.push(a);
			rm.code.push(b);
		}

		function addIntConst(v:Int):Int {
			var idx = rm.intConsts.indexOf(v);
			if (idx >= 0) return idx;
			rm.intConsts.push(v);
			return rm.intConsts.length - 1;
		}

		function addFloatConst(v:Float):Int {
			if (!Math.isNaN(v)) {
				for (i in 0...rm.floatConsts.length)
					if (rm.floatConsts[i] == v && (v != 0.0 || (1.0 / rm.floatConsts[i]) == (1.0 / v)))
						return i;
			}
			rm.floatConsts.push(v);
			return rm.floatConsts.length - 1;
		}

		function addWholeSite(
			siteKind:Int,
			pc:Int,
			refund:Int,
			nameIdx:Int,
			propName:String,
			pkgs:Null<Array<String>>,
			flags:Int = 0
		):Int {
			var cRead = propName != null ? SwfAvm2DisplayOps.classifyClipReadProp(propName) : 0;
			if (cRead > 9) cRead = 0; // C fast path handles 1..9 directly; others use Haxe slow path
			var cWrite = propName != null ? SwfAvm2DisplayOps.classifyClipWriteProp(propName) : 0;
			if (propName == "length") flags |= 8;
			var nameConstIdx = propName != null ? internObjConst(propName) : -1;
			var idx = wc.sites.length;
			wc.sites.push({
				siteKind: siteKind,
				pc: pc,
				refund: refund,
				namePoolIdx: nameIdx,
				propName: propName != null ? propName : "",
				packages: pkgs,
				clipReadCode: cRead,
				clipWriteCode: cWrite,
				flags: flags,
				nameObjConstIdx: nameConstIdx
			});
			return idx;
		}

		function recordLexCastGuard(nameIdx:Int):Void {
			if (plan.casts.indexOf(nameIdx) < 0)
				plan.casts.push(nameIdx);
		}

		// Statement-boundary scratch reuse for pointer/JDyn virtual registers keeps frames tiny!
		var baseTempP = numPtrRegs;
		var baseTempV = numValRegs;
		var curTempP = baseTempP;
		var curTempV = baseTempV;
		inline function allocI():Int return numIntRegs++;
		inline function allocF():Int return numFloatRegs++;
		inline function allocP():Int {
			var r = curTempP++;
			if (curTempP > numPtrRegs) numPtrRegs = curTempP;
			return r;
		}
		inline function allocV():Int {
			var r = curTempV++;
			if (curTempV > numValRegs) numValRegs = curTempV;
			return r;
		}

		function canLexCastSafely(name:String):Bool {
			if (cls == null) return false;
			var cur = cls;
			while (cur != null) {
				if (cur.slotsByName.exists(name) || cur.methods.exists(name) || cur.getters.exists(name) || cur.setters.exists(name)
					|| cur.staticSlotsByName.exists(name) || cur.staticMethods.exists(name)
					|| cur.staticGetters.exists(name) || cur.staticSetters.exists(name))
					return false;
				cur = cur.superClass;
			}
			return !module.scriptForExport.exists(name);
		}

		function isOwnedByThisOnScope(name:String):Bool {
			if (cls == null) return false;
			if (cls.slotsByName.exists(name) || cls.setters.exists(name) || cls.getters.exists(name) || cls.methods.exists(name))
				return true;
			if (receiverIsClip && (SwfAvm2DisplayOps.classifyClipReadProp(name) != 0 || SwfAvm2DisplayOps.classifyClipWriteProp(name) != 0))
				return true;
			return false;
		}

		function toVReg(sv:WStackVal, pc:Int, refund:Int, ?reuseDst:Int):Int {
			var dst = reuseDst != null ? reuseDst : allocV();
			switch (sv) {
				case WKDyn(vr):
					if (reuseDst != null && dst != vr) emit(R.MOV_V, dst, vr, 0);
					else return reuseDst != null ? dst : vr;
				case WKInt(ir):
					emit(R.BOX_I, dst, ir, V.TAG_INT);
				case WKBool(br):
					emit(R.BOX_I, dst, br, V.TAG_BOOL);
				case WKFloat(fr):
					emit(R.BOX_F, dst, fr, 0);
				case WKStr(pr, _):
					emit(R.BOX_O, dst, pr, 0);
				case WKThis:
					var tp = allocP();
					emit(R.THIS_P, tp, 0, 0);
					emit(R.BOX_O, dst, tp, 0);
				case WKFindThis(nIdx, strict):
					var fName = body.nameLocals[nIdx];
					if (cls != null && cls.isSealed && !receiverIsClip && isOwnedByThisOnScope(fName)) {
						var tp = allocP();
						emit(R.THIS_P, tp, 0, 0);
						emit(R.BOX_O, dst, tp, 0);
					} else {
						var sIdxF = addWholeSite(SITE_LEX_GET, pc, refund, nIdx, fName, body.namePackages[nIdx], 16 | (strict ? 32 : 0));
						emit(R.LEX_GET_V, dst, sIdxF, 0);
					}
				case WKGlobal:
					// Rarely materialized directly; resolved via LEX_GET if needed
					emit(R.CONST_VAL, dst, V.TAG_NULL, 0);
				case WKCastLex(_, nIdx):
					// Materializing FIND_PROP_STRICT across a branch/join (e.g. `Number(time || 0)`) must yield the scope PropertyRef holder, NOT SwfAvm2Class!
					var sIdxC = addWholeSite(SITE_LEX_GET, pc, refund, nIdx, body.nameLocals[nIdx], body.namePackages[nIdx], 16 | 32);
					emit(R.LEX_GET_V, dst, sIdxC, 0);
				case WKMathLex(nIdx):
					var sIdx = addWholeSite(SITE_LEX_GET, pc, refund, nIdx, body.nameLocals[nIdx], body.namePackages[nIdx], 2);
					emit(R.LEX_GET_V, dst, sIdx, 0);
			}
			return dst;
		}

		function toIReg(sv:WStackVal, pc:Int, refund:Int):Int {
			return switch (sv) {
				case WKInt(ir), WKBool(ir): ir;
				case WKFloat(fr):
					var ir = allocI();
					emit(R.F2I, ir, fr, 0);
					ir;
				default:
					var vr = toVReg(sv, pc, refund);
					var ir = allocI();
					emit(R.UNBOX_I, ir, vr, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
					ir;
			};
		}

		function toBoolReg(sv:WStackVal, pc:Int, refund:Int):Int {
			return switch (sv) {
				case WKBool(br): br;
				case WKInt(ir):
					var zero = allocI();
					emit(R.CONST_I, zero, addIntConst(0), 0);
					var br = allocI();
					emit(R.CMP_I, br, ir, (R.CC_NEQ << 24) | zero);
					br;
				default:
					var vr = toVReg(sv, pc, refund);
					var br = allocI();
					emit(R.UNBOX_B, br, vr, 0);
					br;
			};
		}

		function toFReg(sv:WStackVal, pc:Int, refund:Int):Int {
			return switch (sv) {
				case WKFloat(fr): fr;
				case WKInt(ir), WKBool(ir):
					var fr = allocF();
					emit(R.I2F, fr, ir, 0);
					fr;
				default:
					var vr = toVReg(sv, pc, refund);
					var fr = allocF();
					emit(R.UNBOX_F, fr, vr, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
					fr;
			};
		}

		function toStrPReg(sv:WStackVal, pc:Int, refund:Int, convertNullToStr:Bool):Int {
			return switch (sv) {
				case WKStr(pr, _):
					if (!convertNullToStr) return pr;
					var vr = allocV();
					emit(R.BOX_O, vr, pr, 0);
					var outP = allocP();
					emit(R.CONVERT_S, outP, vr, (pc & 0x7FFF) | ((refund & 0x7FFF) << 15));
					outP;
				default:
					var vr = toVReg(sv, pc, refund);
					var outP = allocP();
					emit(convertNullToStr ? R.CONVERT_S : R.COERCE_S, outP, vr, (pc & 0x7FFF) | ((refund & 0x7FFF) << 15));
					outP;
			};
		}

		function packCallArg(sv:WStackVal, pc:Int, refund:Int):Int {
			return switch (sv) {
				case WKInt(ir): (JitValKind.JInt << 16) | (ir & 0xFFFF);
				case WKBool(br): (JitValKind.JBool << 16) | (br & 0xFFFF);
				case WKFloat(fr): (JitValKind.JFloat << 16) | (fr & 0xFFFF);
				case WKStr(pr, _): (JitValKind.JObj << 16) | (pr & 0xFFFF);
				case WKThis:
					var tp = allocP();
					emit(R.THIS_P, tp, 0, 0);
					(JitValKind.JObj << 16) | (tp & 0xFFFF);
				default:
					var vr = toVReg(sv, pc, refund);
					(JitValKind.JDyn << 16) | (vr & 0xFFFF);
			};
		}

		function packRecvForProp(sv:WStackVal, pc:Int, refund:Int, ?propName:String):Int {
			return switch (sv) {
				case WKThis:
					2 << 16; // isVRecv = 2 -> ctx->thisObj directly!
				case WKFindThis(_, _) if (propName != null && isOwnedByThisOnScope(propName)):
					2 << 16;
				case WKStr(pr, _):
					pr & 0xFFFF; // isVRecv = 0
				default:
					var vr = toVReg(sv, pc, refund);
					(1 << 16) | (vr & 0xFFFF); // isVRecv = 1
			};
		}

		var irOffsetOfPc = [for (_ in 0...n + 1) -1];
		var branchFixups:Array<{irIdx:Int, fieldIdx:Int, maskUpper:Int, abcTarget:Int}> = [];
		var stack:Array<WStackVal> = [];
		var canFallThrough = true;

		function flushStackForJoin(targetPc:Int, pc:Int, refund:Int):Void {
			var h = targetPc < n ? plan.heights[targetPc] : 0;
			if (h > 0) {
				for (i in 0...h) {
					toVReg(stack[i], pc, refund, joinStackVRegs[i]);
					stack[i] = WKDyn(joinStackVRegs[i]);
				}
			}
		}

		for (pc in 0...n) {
			if (plan.heights[pc] < 0)
				continue;

			if (targets[pc]) {
				var jh = plan.heights[pc];
				if (jh > 0 && canFallThrough && stack.length == jh) {
					for (i in 0...jh)
						toVReg(stack[i], pc, 0, joinStackVRegs[i]);
				}
				stack.resize(0);
				for (i in 0...jh)
					stack.push(WKDyn(joinStackVRegs[i]));
				canFallThrough = true;

				irOffsetOfPc[pc] = rm.code.length >> 2;
				var bLen = blockEndOf[pc] - pc;
				emit(R.LABEL, 0, bLen, 0);
			}

			if (stack.length == 0) {
				curTempP = baseTempP;
				curTempV = baseTempV;
			}
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			var c = tape[base + 3];
			var refund = blockEndOf[pc] - 1 - pc;

			if (hasEntryScope && (pc == 0 || pc == 1)) {
				// `0: GET_THIS, 1: PUSH_SCOPE` prologue: gas already included in block 0's ROP_LABEL!
				continue;
			}

			switch (op) {
				case Op.NOP, Op.COERCE_ANY:
					// no-op
				case Op.POP:
					stack.pop();
				case Op.DUP:
					var top = stack[stack.length - 1];
					switch (top) {
						case WKInt(_), WKBool(_), WKFloat(_), WKStr(_, _), WKThis, WKDyn(_):
							stack.push(top);
						default:
							var vr = toVReg(stack.pop(), pc, refund);
							stack.push(WKDyn(vr));
							stack.push(WKDyn(vr));
					}
				case Op.SWAP:
					var v1 = stack.pop();
					var v2 = stack.pop();
					stack.push(v1);
					stack.push(v2);

				case Op.GET_THIS, Op.GET_SCOPE_OBJ:
					stack.push(WKThis);

				case Op.GET_GLOBAL_SCOPE:
					return null; // rare direct global scope object manipulation

				case Op.PUSH_NULL:
					var vr = allocV();
					emit(R.CONST_VAL, vr, V.TAG_NULL, 0);
					stack.push(WKDyn(vr));

				case Op.PUSH_UNDEFINED:
					var vr = allocV();
					emit(R.CONST_VAL, vr, V.TAG_UNDEFINED, 0);
					stack.push(WKDyn(vr));

				case Op.PUSH_TRUE, Op.PUSH_FALSE:
					var br = allocI();
					emit(R.CONST_I, br, addIntConst(op == Op.PUSH_TRUE ? 1 : 0), 0);
					stack.push(WKBool(br));

				case Op.PUSH_INT:
					var ir = allocI();
					emit(R.CONST_I, ir, addIntConst(a), 0);
					stack.push(WKInt(ir));

				case Op.PUSH_UINT, Op.PUSH_FLOAT:
					var fr = allocF();
					emit(R.CONST_F, fr, addFloatConst(body.floatConsts[a]), 0);
					stack.push(WKFloat(fr));

				case Op.PUSH_NAN:
					var fr = allocF();
					emit(R.CONST_F, fr, addFloatConst(Math.NaN), 0);
					stack.push(WKFloat(fr));

				case Op.PUSH_STRING:
					var str = body.stringConsts[a];
					var pr = allocP();
					emit(R.CONST_OBJ, pr, internObjConst(str), 0);
					stack.push(WKStr(pr, str));

				case Op.GET_LOCAL:
					if (a == 0) {
						stack.push(WKThis);
					} else {
						var pr = localPhysReg[a];
						switch (localKinds[a]) {
							case LKInt:
								var tmp = allocI();
								emit(R.MOV_I, tmp, pr, 0);
								stack.push(WKInt(tmp));
							case LKBool:
								var tmp = allocI();
								emit(R.MOV_I, tmp, pr, 0);
								stack.push(WKBool(tmp));
							case LKFloat:
								var tmp = allocF();
								emit(R.MOV_F, tmp, pr, 0);
								stack.push(WKFloat(tmp));
							case LKStr:
								var tmp = allocP();
								emit(R.MOV_P, tmp, pr, 0);
								stack.push(WKStr(tmp, null));
							default:
								var tmp = allocV();
								emit(R.MOV_V, tmp, pr, 0);
								stack.push(WKDyn(tmp));
						}
					}

				case Op.SET_LOCAL:
					var sv = stack.pop();
					if (a > 0) {
						var pr = localPhysReg[a];
						switch (localKinds[a]) {
							case LKInt:
								var ir = toIReg(sv, pc, refund);
								emit(R.MOV_I, pr, ir, 0);
							case LKBool:
								var br = toBoolReg(sv, pc, refund);
								emit(R.MOV_I, pr, br, 0);
							case LKFloat:
								var fr = toFReg(sv, pc, refund);
								emit(R.MOV_F, pr, fr, 0);
							case LKStr:
								var sr = toStrPReg(sv, pc, refund, false);
								emit(R.MOV_P, pr, sr, 0);
							default:
								toVReg(sv, pc, refund, pr);
						}
					}

				case Op.KILL_REG:
					if (a > 0 && localKinds[a] == LKDyn) {
						emit(R.CONST_VAL, localPhysReg[a], V.TAG_UNDEFINED, 0);
					}

				case Op.INCR_LOCAL, Op.DECR_LOCAL:
					var isInc = op == Op.INCR_LOCAL;
					var pr = localPhysReg[a];
					if (b != 0) { // int incr/decr
						if (localKinds[a] == LKInt) {
							emit(isInc ? R.INCR_I : R.DECR_I, pr, 0, 0);
						} else {
							var ir = toIReg(WKDyn(pr), pc, refund);
							emit(isInc ? R.INCR_I : R.DECR_I, ir, 0, 0);
							emit(R.BOX_I, pr, ir, V.TAG_INT);
						}
					} else { // float incr/decr
						var oneF = allocF();
						emit(R.CONST_F, oneF, addFloatConst(1.0), 0);
						if (localKinds[a] == LKFloat) {
							emit(isInc ? R.ADD_F : R.SUB_F, pr, pr, oneF);
						} else {
							var fr = toFReg(WKDyn(pr), pc, refund);
							emit(isInc ? R.ADD_F : R.SUB_F, fr, fr, oneF);
							emit(R.BOX_F, pr, fr, 0);
						}
					}

				case Op.CONVERT_INT:
					var ir = toIReg(stack.pop(), pc, refund);
					stack.push(WKInt(ir));

				case Op.CONVERT_DOUBLE, Op.OP_UNPLUS:
					var fr = toFReg(stack.pop(), pc, refund);
					stack.push(WKFloat(fr));

				case Op.CONVERT_UINT:
					var vr = toVReg(stack.pop(), pc, refund);
					var fr = allocF();
					emit(R.UNBOX_U, fr, vr, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
					stack.push(WKFloat(fr));

				case Op.CONVERT_BOOL:
					var br = toBoolReg(stack.pop(), pc, refund);
					stack.push(WKBool(br));

				case Op.OP_NOT:
					var br = toBoolReg(stack.pop(), pc, refund);
					var outB = allocI();
					emit(R.NOT_B, outB, br, 0);
					stack.push(WKBool(outB));

				case Op.COERCE_STRING:
					var pr = toStrPReg(stack.pop(), pc, refund, false);
					stack.push(WKStr(pr, null));

				case Op.CONVERT_STRING:
					var pr = toStrPReg(stack.pop(), pc, refund, true);
					stack.push(WKStr(pr, null));

				case Op.COERCE_OBJECT:
					var vr = toVReg(stack.pop(), pc, refund);
					var outV = allocV();
					emit(R.COERCE_O, outV, vr, 0);
					stack.push(WKDyn(outV));

				case Op.TYPE_OF:
					var vr = toVReg(stack.pop(), pc, refund);
					var pr = allocP();
					emit(R.TYPEOF_S, pr, vr, 0);
					stack.push(WKStr(pr, null));

				case Op.IS_TYPE, Op.AS_TYPE, Op.COERCE_TYPE:
					var tName = body.stringConsts[a];
					if (op == Op.COERCE_TYPE && tName == "Object") {
						var vr = toVReg(stack.pop(), pc, refund);
						var outV = allocV();
						emit(R.COERCE_O, outV, vr, 0);
						stack.push(WKDyn(outV));
					} else if (op == Op.COERCE_TYPE && tName == "String") {
						var pr = toStrPReg(stack.pop(), pc, refund, false);
						stack.push(WKStr(pr, null));
					} else {
						var vr = toVReg(stack.pop(), pc, refund);
						var sKind = op == Op.IS_TYPE ? SITE_IS_TYPE : (op == Op.AS_TYPE ? SITE_AS_TYPE : SITE_COERCE_TYPE);
						var sIdx = addWholeSite(sKind, pc, refund, -1, tName, null, 0);
						if (op == Op.IS_TYPE) {
							var outB = allocI();
							emit(R.IS_TYPE, outB, vr, sIdx);
							stack.push(WKBool(outB));
						} else {
							var outV = allocV();
							emit(op == Op.AS_TYPE ? R.AS_TYPE : R.COERCE_TYPE, outV, vr, sIdx);
							stack.push(WKDyn(outV));
						}
					}

				case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR:
					var rhs = stack.pop();
					var lhs = stack.pop();
					// Preserve AS3 evaluation order: coerce both to int32
					var lI = toIReg(lhs, pc, refund);
					var rI = toIReg(rhs, pc, refund);
					var dI = allocI();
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
					emit(rop, dI, lI, rI);
					if (op == Op.OP_USHR) {
						var dF = allocF();
						emit(R.U2F, dF, dI, 0);
						stack.push(WKFloat(dF));
					} else {
						stack.push(WKInt(dI));
					}

				case Op.OP_IINCR, Op.OP_IDECR, Op.OP_INEG, Op.OP_BITNOT, Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
					var sI = toIReg(stack.pop(), pc, refund);
					var dI = allocI();
					switch (op) {
						case Op.OP_IINCR:
							emit(R.MOV_I, dI, sI, 0);
							emit(R.INCR_I, dI, 0, 0);
						case Op.OP_IDECR:
							emit(R.MOV_I, dI, sI, 0);
							emit(R.DECR_I, dI, 0, 0);
						case Op.OP_INEG: emit(R.NEG_I, dI, sI, 0);
						case Op.OP_BITNOT: emit(R.BITNOT_I, dI, sI, 0);
						case Op.OP_SIGN1: emit(R.SIGN1_I, dI, sI, 0);
						case Op.OP_SIGN8: emit(R.SIGN8_I, dI, sI, 0);
						default: emit(R.SIGN16_I, dI, sI, 0);
					}
					stack.push(WKInt(dI));

				case Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
					var rhs = stack.pop();
					var lhs = stack.pop();
					var lF = toFReg(lhs, pc, refund);
					var rF = toFReg(rhs, pc, refund);
					var dF = allocF();
					var fop = switch (op) {
						case Op.OP_SUB: R.SUB_F;
						case Op.OP_MUL: R.MUL_F;
						case Op.OP_DIV: R.DIV_F;
						default: R.MOD_F;
					};
					emit(fop, dF, lF, rF);
					stack.push(WKFloat(dF));

				case Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
					var sF = toFReg(stack.pop(), pc, refund);
					var dF = allocF();
					if (op == Op.OP_NEG) {
						emit(R.NEG_F, dF, sF, 0);
					} else {
						var one = allocF();
						emit(R.CONST_F, one, addFloatConst(1.0), 0);
						emit(op == Op.OP_INCR ? R.ADD_F : R.SUB_F, dF, sF, one);
					}
					stack.push(WKFloat(dF));

				case Op.OP_ADD:
					var rhs = stack.pop();
					var lhs = stack.pop();
					switch ([lhs, rhs]) {
						case [WKInt(li), WKInt(ri)]:
							// Note: AS3 OP_ADD on two ints can overflow 2^31-1 into Number, so promote via F64!
							var lf = allocF();
							var rf = allocF();
							var df = allocF();
							emit(R.I2F, lf, li, 0);
							emit(R.I2F, rf, ri, 0);
							emit(R.ADD_F, df, lf, rf);
							stack.push(WKFloat(df));
						case [WKFloat(_), WKFloat(_)] | [WKFloat(_), WKInt(_)] | [WKInt(_), WKFloat(_)]:
							var lf = toFReg(lhs, pc, refund);
							var rf = toFReg(rhs, pc, refund);
							var df = allocF();
							emit(R.ADD_F, df, lf, rf);
							stack.push(WKFloat(df));
						default:
							var lv = toVReg(lhs, pc, refund);
							var rv = toVReg(rhs, pc, refund);
							var dv = allocV();
							if (rv >= 1024 || pc >= 2048 || refund >= 2048) return null;
							emit(R.DYN_ADD, dv, lv, (rv & 0x3FF) | ((pc & 0x7FF) << 10) | ((refund & 0x7FF) << 21));
							stack.push(WKDyn(dv));
					}

				case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
					var rhs = stack.pop();
					var lhs = stack.pop();
					var dB = allocI();
					if (op == Op.OP_EQ || op == Op.OP_PHYSEQ) {
						switch ([lhs, rhs]) {
							case [WKInt(li), WKInt(ri)] | [WKBool(li), WKBool(ri)]:
								emit(R.CMP_I, dB, li, (R.CC_EQ << 24) | ri);
							case [WKFloat(_), WKFloat(_)] | [WKFloat(_), WKInt(_)] | [WKInt(_), WKFloat(_)]:
								var lf = toFReg(lhs, pc, refund);
								var rf = toFReg(rhs, pc, refund);
								emit(R.CMP_F, dB, lf, (R.CC_EQ << 24) | rf);
							case [WKStr(lp, _), WKStr(rp, _)]:
								emit(R.STR_EQ, dB, lp, rp);
							default:
								var lv = toVReg(lhs, pc, refund);
								var rv = toVReg(rhs, pc, refund);
								if (rv >= 1024 || pc >= 1024 || refund >= 1024) return null;
								var strictBit = op == Op.OP_PHYSEQ ? 1 : 0;
								emit(R.DYN_EQ, dB, lv, (rv & 0x3FF) | (strictBit << 10) | ((pc & 0x3FF) << 12) | ((refund & 0x3FF) << 22));
						}
					} else {
						var cc = switch (op) {
							case Op.OP_LT: R.CC_LT;
							case Op.OP_LTE: R.CC_LTE;
							case Op.OP_GT: R.CC_GT;
							default: R.CC_GTE;
						};
						switch ([lhs, rhs]) {
							case [WKInt(li), WKInt(ri)]:
								emit(R.CMP_I, dB, li, (cc << 24) | ri);
							case [WKFloat(_), WKFloat(_)] | [WKFloat(_), WKInt(_)] | [WKInt(_), WKFloat(_)]:
								var lf = toFReg(lhs, pc, refund);
								var rf = toFReg(rhs, pc, refund);
								emit(R.CMP_F, dB, lf, (cc << 24) | rf);
							default:
								var lv = toVReg(lhs, pc, refund);
								var rv = toVReg(rhs, pc, refund);
								if (rv >= 1024 || pc >= 512 || refund >= 512) return null;
								emit(R.DYN_CMP, dB, lv, (rv & 0x3FF) | (cc << 10) | ((pc & 0x1FF) << 14) | ((refund & 0x1FF) << 23));
						}
					}
					stack.push(WKBool(dB));

				case Op.FIND_PROP:
					var propName = body.nameLocals[a];
					var strict = b != 0;
					if ((propName == "int" || propName == "Number" || propName == "uint" || propName == "Boolean")
						&& canLexCastSafely(propName)) {
						stack.push(WKCastLex(propName, a));
					} else if (isOwnedByThisOnScope(propName)) {
						stack.push(WKFindThis(a, strict));
					} else {
						// Could target global / static / imported package function -> keep lexical call or reject non-this global write
						var nextOp = pc + 1 < n ? tape[(pc + 1) << 2] : -1;
						// Check if consumed by a CALL_PROP / CONSTRUCT_PROP (lexical call)
						stack.push(WKFindThis(a, strict));
					}

				case Op.GET_LEX:
					var lexName = body.nameLocals[a];
					if (lexName == "Math" && canLexCastSafely("Math")) {
						stack.push(WKMathLex(a));
					} else if (cls != null && cls.slotsByName.exists(lexName)) {
						wc.directFieldReads++;
						var st = cls.slotsByName.get(lexName);
						if (st.typeCode == V.TYPE_INT) {
							var ir = allocI();
							emit(R.GET_SLOT_I, ir, st.slotId, 0);
							stack.push(WKInt(ir));
						} else if (st.typeCode == V.TYPE_NUMBER || st.typeCode == V.TYPE_UINT) {
							var fr = allocF();
							emit(R.GET_SLOT_F, fr, st.slotId, 0);
							stack.push(WKFloat(fr));
						} else if (st.typeCode == V.TYPE_BOOL) {
							var br = allocI();
							emit(R.GET_SLOT_I, br, st.slotId, 0);
							stack.push(WKBool(br));
						} else {
							var vr = allocV();
							emit(R.GET_SLOT_V, vr, st.slotId, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
							stack.push(WKDyn(vr));
						}
					} else {
						var sIdx = addWholeSite(SITE_LEX_GET, pc, refund, a, lexName, body.namePackages[a], 2);
						var vr = allocV();
						emit(R.LEX_GET_V, vr, sIdx, 0);
						stack.push(WKDyn(vr));
					}

				case Op.GET_PROP:
					var nk = body.namePool[a];
					if (nk.match(RLate(_))) {
						var keyVal = stack.pop();
						var recvVal = stack.pop();
						var rV = toVReg(recvVal, pc, refund);
						var kV = toVReg(keyVal, pc, refund);
						var sIdx = addWholeSite(SITE_LATE_GET, pc, refund, a, "", body.namePackages[a], 0);
						var dV = allocV();
						emit(R.LATE_GET_V, dV, ((rV & 0xFFFF) << 16) | (kV & 0xFFFF), sIdx);
						stack.push(WKDyn(dV));
					} else {
						var propName = body.nameLocals[a];
						var recvVal = stack.pop();
						var isThisRecv = switch (recvVal) {
							case WKThis: true;
							case WKFindThis(_, _): isOwnedByThisOnScope(propName);
							default: false;
						};
						if (!isThisRecv) {
							switch (recvVal) {
								case WKFindThis(fIdx, fStrict) if (body.nameLocals[fIdx] == propName):
									var sIdxFL = addWholeSite(SITE_LEX_GET, pc, refund, a, propName, body.namePackages[a], fStrict ? 0 : 2);
									var dVFL = allocV();
									emit(R.LEX_GET_V, dVFL, sIdxFL, 0);
									stack.push(WKDyn(dVFL));
									continue;
								case WKCastLex(_, fIdx) if (body.nameLocals[fIdx] == propName):
									var sIdxCL = addWholeSite(SITE_LEX_GET, pc, refund, a, propName, body.namePackages[a], 0);
									var dVCL = allocV();
									emit(R.LEX_GET_V, dVCL, sIdxCL, 0);
									stack.push(WKDyn(dVCL));
									continue;
								default:
							}
						}
						if (isThisRecv && cls != null && cls.slotsByName.exists(propName)) {
							wc.directFieldReads++;
							var st = cls.slotsByName.get(propName);
							if (st.typeCode == V.TYPE_INT) {
								var ir = allocI();
								emit(R.GET_SLOT_I, ir, st.slotId, 0);
								stack.push(WKInt(ir));
							} else if (st.typeCode == V.TYPE_NUMBER || st.typeCode == V.TYPE_UINT) {
								var fr = allocF();
								emit(R.GET_SLOT_F, fr, st.slotId, 0);
								stack.push(WKFloat(fr));
							} else if (st.typeCode == V.TYPE_BOOL) {
								var br = allocI();
								emit(R.GET_SLOT_I, br, st.slotId, 0);
								stack.push(WKBool(br));
							} else {
								var vr = allocV();
								emit(R.GET_SLOT_V, vr, st.slotId, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
								stack.push(WKDyn(vr));
							}
						} else {
							var packedRecv = packRecvForProp(recvVal, pc, refund, propName);
							var sIdx = addWholeSite(SITE_PROP_GET, pc, refund, a, propName, body.namePackages[a], 0);
							// Specialize known numeric MovieClip transform properties directly to JFloat!
							if (isThisRecv && receiverIsClip && cls != null && !cls.getters.exists(propName)
								&& (propName == "x" || propName == "y" || propName == "scaleX" || propName == "scaleY" || propName == "rotation" || propName == "alpha")) {
								var dF = allocF();
								emit(R.PROP_GET_F, dF, packedRecv, sIdx);
								stack.push(WKFloat(dF));
							} else if (isThisRecv && receiverIsClip && cls != null && !cls.getters.exists(propName)
								&& (propName == "currentFrame" || propName == "totalFrames")) {
								var dI = allocI();
								emit(R.PROP_GET_I, dI, packedRecv, sIdx);
								stack.push(WKInt(dI));
							} else if (propName == "length" && recvVal.match(WKStr(_, _))) {
								var dI = allocI();
								emit(R.PROP_GET_I, dI, packedRecv, sIdx);
								stack.push(WKInt(dI));
							} else {
								var dV = allocV();
								emit(R.PROP_GET_V, dV, packedRecv, sIdx);
								stack.push(WKDyn(dV));
							}
						}
					}

				case Op.SET_PROP:
					var nk = body.namePool[a];
					if (nk.match(RLate(_))) {
						wc.hasLateWrite = true;
						var valS = stack.pop();
						var keyS = stack.pop();
						var recvS = stack.pop();
						var rV = toVReg(recvS, pc, refund);
						var kV = toVReg(keyS, pc, refund);
						var vV = toVReg(valS, pc, refund);
						var sIdx = addWholeSite(SITE_LATE_SET, pc, refund, a, "", body.namePackages[a], 0);
						emit(R.LATE_SET_V, vV, ((rV & 0xFFFF) << 16) | (kV & 0xFFFF), sIdx);
					} else {
						var propName = body.nameLocals[a];
						wc.addWrittenProp(propName);
						var valS = stack.pop();
						var recvS = stack.pop();
						// If receiver came from FIND_PROP of a non-owned global/static name, fall back to MixedInvocation
						switch (recvS) {
							case WKFindThis(_, _) if (!isOwnedByThisOnScope(propName) && (cls == null || cls.isSealed)):
								return null;
							default:
						}
						var isThisRecv = switch (recvS) {
							case WKThis: true;
							case WKFindThis(_, _): isOwnedByThisOnScope(propName);
							default: false;
						};
						if (isThisRecv && cls != null && cls.slotsByName.exists(propName)) {
							wc.directFieldReads++;
							var st = cls.slotsByName.get(propName);
							rm.recordWrittenSlot(st.slotId);
							var vV = toVReg(valS, pc, refund);
							if (pc >= 8192 || refund >= 16384) return null;
							var packedMeta = (pc & 0x1FFF) | ((refund & 0x3FFF) << 13) | ((st.typeCode & 0xF) << 28);
							emit(R.SET_SLOT_V, st.slotId, vV, packedMeta);
						} else {
							if (isThisRecv) rm.writesAnySlot = true;
							var packedRecv = packRecvForProp(recvS, pc, refund, propName);
							var sIdx = addWholeSite(SITE_PROP_SET, pc, refund, a, propName, body.namePackages[a], 0);
							switch (valS) {
								case WKFloat(fr):
									emit(R.PROP_SET_F, fr, packedRecv, sIdx);
								case WKInt(ir):
									emit(R.PROP_SET_I, ir, packedRecv, sIdx);
								case WKBool(br):
									emit(R.PROP_SET_I, br, packedRecv, sIdx | (1 << 16));
								default:
									var vV = toVReg(valS, pc, refund);
									emit(R.PROP_SET_V, vV, packedRecv, sIdx);
							}
						}
					}

				case Op.NEW_OBJECT:
					if (a < 0 || a > 16) return null;
					var vals:Array<WStackVal> = [];
					var constKeys:Array<String> = [];
					var allConstKeys = true;
					vals.resize(a);
					constKeys.resize(a);
					var ki = a - 1;
					while (ki >= 0) {
						vals[ki] = stack.pop();
						var kVal = stack.pop();
						switch (kVal) {
							case WKStr(_, ct) if (ct != null):
								constKeys[ki] = ct;
							default:
								allConstKeys = false;
						}
						ki--;
					}
					var shapeConstIdx = -1;
					if (allConstKeys) {
						var sh = SwfAvm2Shape.ROOT;
						for (i in 0...a) {
							if (sh.has(constKeys[i])) {
								sh = null;
								break;
							}
							sh = sh.transition(constKeys[i]);
							if (sh.isDictMode()) {
								sh = null;
								break;
							}
						}
						if (sh != null)
							shapeConstIdx = internObjConst(sh);
					}
					if (shapeConstIdx < 0)
						return null; // duplicate or dynamic keys use standard MixedInvocation
					var flatArgs:Array<Int> = [];
					for (i in 0...a)
						flatArgs.push(packCallArg(vals[i], pc, refund));
					var csIdx = rm.callArgs.length;
					rm.callArgs.push(flatArgs);
					var dstV = allocV();
					emit(R.NEW_REC, dstV, shapeConstIdx, csIdx);
					stack.push(WKDyn(dstV));

				case Op.NEW_ARRAY:
					if (a < 0 || a > 28) return null;
					var arrArgs:Array<WStackVal> = [];
					arrArgs.resize(a);
					var ai = a - 1;
					while (ai >= 0) {
						arrArgs[ai] = stack.pop();
						ai--;
					}
					var flatA:Array<Int> = [for (x in arrArgs) packCallArg(x, pc, refund)];
					var csA = rm.callArgs.length;
					rm.callArgs.push(flatA);
					var dstArrV = allocV();
					emit(R.NEW_ARR, dstArrV, csA, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
					stack.push(WKDyn(dstArrV));

				case Op.CALL_PROP, Op.CALL_SUPER, Op.CONSTRUCT_PROP:
					var argc = b;
					if (argc < 0 || argc > 28) return null;
					var keepRes = op == Op.CONSTRUCT_PROP ? true : ((c & 1) != 0);
					var isLexFlag = op == Op.CALL_PROP && ((c & 2) != 0);
					var mName = body.nameLocals[a];

					var cArgsVals:Array<WStackVal> = [];
					cArgsVals.resize(argc);
					var ci = argc - 1;
					while (ci >= 0) {
						cArgsVals[ci] = stack.pop();
						ci--;
					}
					var recvVal = stack.pop();

					// 1. Lexical `int(x)`, `Number(x)`, `uint(x)`, `Boolean(x)` casts (guarded by `plan.casts`!)
					switch (recvVal) {
						case WKCastLex(cName, nIdx) if (op == Op.CALL_PROP && argc == 1):
							recordLexCastGuard(nIdx);
							var arg0 = cArgsVals[0];
							if (cName == "int") {
								var ir = toIReg(arg0, pc, refund);
								if (keepRes) stack.push(WKInt(ir));
							} else if (cName == "Number") {
								var fr = toFReg(arg0, pc, refund);
								if (keepRes) stack.push(WKFloat(fr));
							} else if (cName == "uint") {
								var vr = toVReg(arg0, pc, refund);
								var fr = allocF();
								emit(R.UNBOX_U, fr, vr, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
								if (keepRes) stack.push(WKFloat(fr));
							} else {
								var br = toBoolReg(arg0, pc, refund);
								if (keepRes) stack.push(WKBool(br));
							}
							continue;

						// 2. Native `Math.*` intrinsics (guarded by `plan.casts`!)
						case WKMathLex(mIdx) if (op == Op.CALL_PROP && (argc == 1 || argc == 2)):
							var inlineMathDone = false;
							if (argc == 1) {
								var uCode = switch (mName) {
									case "abs": 100;
									case "sqrt": 1;
									case "sin": 2;
									case "cos": 3;
									case "tan": 4;
									case "floor": 7;
									case "ceil": 8;
									case "exp": 9;
									case "log": 10;
									default: 0;
								};
								if (uCode != 0) {
									recordLexCastGuard(mIdx);
									var f0 = toFReg(cArgsVals[0], pc, refund);
									var dF = allocF();
									if (uCode == 100) emit(R.MATH_ABS_F, dF, f0, 0);
									else emit(R.MATH_UNARY_F, dF, f0, uCode);
									if (keepRes) stack.push(WKFloat(dF));
									inlineMathDone = true;
								}
							} else if (argc == 2) {
								var bCode = switch (mName) {
									case "min": 101;
									case "max": 102;
									case "atan2": 5;
									case "pow": 6;
									default: 0;
								};
								if (bCode != 0) {
									recordLexCastGuard(mIdx);
									var f0 = toFReg(cArgsVals[0], pc, refund);
									var f1 = toFReg(cArgsVals[1], pc, refund);
									var dF = allocF();
									if (bCode == 101) emit(R.MATH_MIN_F, dF, f0, f1);
									else if (bCode == 102) emit(R.MATH_MAX_F, dF, f0, f1);
									else emit(R.MATH_BINARY_F, dF, f0, (bCode << 24) | f1);
									if (keepRes) stack.push(WKFloat(dF));
									inlineMathDone = true;
								}
							}
							if (inlineMathDone)
								continue;
						default:
					}

					// 3. General Polymorphic / Cross-Object / Super / Construct Call (`ROP_CALL_DYN`)
					var isLexRecv = (op != Op.CALL_SUPER) && (isLexFlag || switch (recvVal) {
						case WKFindThis(fIdx, _), WKCastLex(_, fIdx): body.nameLocals[fIdx] == mName;
						default: false;
					});
					var flatCallArgs:Array<Int> = [for (av in cArgsVals) packCallArg(av, pc, refund)];
					var callArgIdx = rm.callArgs.length;
					rm.callArgs.push(flatCallArgs);

					var sKind = op == Op.CALL_SUPER ? SITE_CALL_SUPER : (op == Op.CONSTRUCT_PROP ? SITE_CONSTRUCT_PROP : SITE_CALL_PROP);
					var sFlags = (keepRes ? 1 : 0) | (isLexRecv ? 4 : 0);
					var metaSiteIdx = addWholeSite(sKind, pc, refund, a, mName, body.namePackages[a], sFlags);

					var packedRecv = isLexRecv ? 0 : packRecvForProp(recvVal, pc, refund, mName);
					var recvReg = packedRecv & 0xFFFF;
					var isVRecv = (packedRecv >> 16) & 3;

					var dstReg = keepRes ? allocV() : -1;
					var dstKind = keepRes ? JitValKind.JDyn : JitValKind.JVoid;
					emit(
						R.CALL_DYN,
						dstReg,
						(recvReg & 0xFFFF) | (isVRecv << 16) | (dstKind << 18),
						(callArgIdx & 0xFFFF) | ((metaSiteIdx & 0xFFFF) << 16)
					);
					if (keepRes)
						stack.push(WKDyn(dstReg));

				case Op.SWITCH:
					var sI = toIReg(stack.pop(), pc, refund);
					var cases = body.switchTables[b];
					for (ci in 0...cases.length) {
						var cTarget = cases[ci];
						flushStackForJoin(cTarget, pc, refund);
						var cReg = allocI();
						emit(R.CONST_I, cReg, addIntConst(ci), 0);
						var irIdx = rm.code.length >> 2;
						emit(R.JCC_I, sI, cReg, R.CC_EQ << 24);
						branchFixups.push({irIdx: irIdx, fieldIdx: 3, maskUpper: R.CC_EQ << 24, abcTarget: cTarget});
					}
					flushStackForJoin(a, pc, refund);
					var defIdx = rm.code.length >> 2;
					emit(R.JMP, 0, 0, 0);
					branchFixups.push({irIdx: defIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
					canFallThrough = false;
					stack.resize(0);

				case Op.JUMP:
					if (b == Op.J_ALWAYS) {
						flushStackForJoin(a, pc, refund);
						var jIdx = rm.code.length >> 2;
						emit(R.JMP, 0, 0, 0);
						branchFixups.push({irIdx: jIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
						canFallThrough = false;
						stack.resize(0);
					} else if (b == Op.J_TRUE || b == Op.J_FALSE) {
						var condVal = stack.pop();
						flushStackForJoin(a, pc, refund);
						var br = toBoolReg(condVal, pc, refund);
						var jIdx = rm.code.length >> 2;
						emit(b == Op.J_TRUE ? R.JNZ_I : R.JZ_I, br, 0, 0);
						branchFixups.push({irIdx: jIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
					} else {
						var rhs = stack.pop();
						var lhs = stack.pop();
						flushStackForJoin(a, pc, refund);
						if (b == Op.J_EQ || b == Op.J_NEQ || b == Op.J_PHYSEQ || b == Op.J_PHYSNEQ) {
							var isNe = (b == Op.J_NEQ || b == Op.J_PHYSNEQ);
							var isStrict = (b == Op.J_PHYSEQ || b == Op.J_PHYSNEQ);
							var cc = isNe ? R.CC_NEQ : R.CC_EQ;
							switch ([lhs, rhs]) {
								case [WKInt(li), WKInt(ri)] | [WKBool(li), WKBool(ri)]:
									var jIdx = rm.code.length >> 2;
									emit(R.JCC_I, li, ri, cc << 24);
									branchFixups.push({irIdx: jIdx, fieldIdx: 3, maskUpper: cc << 24, abcTarget: a});
								case [WKFloat(_), WKFloat(_)] | [WKFloat(_), WKInt(_)] | [WKInt(_), WKFloat(_)]:
									var lf = toFReg(lhs, pc, refund);
									var rf = toFReg(rhs, pc, refund);
									var jIdx = rm.code.length >> 2;
									emit(R.JCC_F, lf, rf, cc << 24);
									branchFixups.push({irIdx: jIdx, fieldIdx: 3, maskUpper: cc << 24, abcTarget: a});
								case [WKStr(lp, _), WKStr(rp, _)]:
									var eqB = allocI();
									emit(R.STR_EQ, eqB, lp, rp | ((isNe ? 1 : 0) << 24));
									var jIdx = rm.code.length >> 2;
									emit(R.JNZ_I, eqB, 0, 0);
									branchFixups.push({irIdx: jIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
								default:
									var lv = toVReg(lhs, pc, refund);
									var rv = toVReg(rhs, pc, refund);
									if (rv >= 1024 || pc >= 1024 || refund >= 1024) return null;
									var eqB = allocI();
									emit(R.DYN_EQ, eqB, lv, (rv & 0x3FF) | ((isStrict ? 1 : 0) << 10) | ((isNe ? 1 : 0) << 11) | ((pc & 0x3FF) << 12) | ((refund & 0x3FF) << 22));
									var jIdx = rm.code.length >> 2;
									emit(R.JNZ_I, eqB, 0, 0);
									branchFixups.push({irIdx: jIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
							}
						} else {
							var cc = switch (b) {
								case Op.J_LT: R.CC_LT;
								case Op.J_LTE: R.CC_LTE;
								case Op.J_GT: R.CC_GT;
								case Op.J_GTE: R.CC_GTE;
								case Op.J_NOTLT: R.CC_NOTLT;
								case Op.J_NOTLTE: R.CC_NOTLTE;
								case Op.J_NOTGT: R.CC_NOTGT;
								default: R.CC_NOTGTE;
							};
							switch ([lhs, rhs]) {
								case [WKInt(li), WKInt(ri)]:
									var jIdx = rm.code.length >> 2;
									emit(R.JCC_I, li, ri, cc << 24);
									branchFixups.push({irIdx: jIdx, fieldIdx: 3, maskUpper: cc << 24, abcTarget: a});
								case [WKFloat(_), WKFloat(_)] | [WKFloat(_), WKInt(_)] | [WKInt(_), WKFloat(_)]:
									var lf = toFReg(lhs, pc, refund);
									var rf = toFReg(rhs, pc, refund);
									var jIdx = rm.code.length >> 2;
									emit(R.JCC_F, lf, rf, cc << 24);
									branchFixups.push({irIdx: jIdx, fieldIdx: 3, maskUpper: cc << 24, abcTarget: a});
								default:
									var lv = toVReg(lhs, pc, refund);
									var rv = toVReg(rhs, pc, refund);
									if (rv >= 1024 || pc >= 512 || refund >= 512) return null;
									var cmpB = allocI();
									emit(R.DYN_CMP, cmpB, lv, (rv & 0x3FF) | (cc << 10) | ((pc & 0x1FF) << 14) | ((refund & 0x1FF) << 23));
									var jIdx = rm.code.length >> 2;
									emit(R.JNZ_I, cmpB, 0, 0);
									branchFixups.push({irIdx: jIdx, fieldIdx: 2, maskUpper: 0, abcTarget: a});
							}
						}
					}

				case Op.RET_VOID:
					if (retKind == JitValKind.JInt || retKind == JitValKind.JBool) {
						var zI = allocI();
						emit(R.CONST_I, zI, addIntConst(0), 0);
						emit(R.RET_I, zI, 0, 0);
					} else if (retKind == JitValKind.JFloat) {
						var zF = allocF();
						emit(R.CONST_F, zF, addFloatConst(retTypeCode == V.TYPE_NUMBER ? Math.NaN : 0.0), 0);
						emit(R.RET_F, zF, 0, 0);
					} else if (retKind == JitValKind.JObj) {
						var zP = allocP();
						emit(R.CONST_NULL, zP, 0, 0);
						emit(R.RET_O, zP, 0, 0);
					} else if (retKind == JitValKind.JDyn) {
						var zV = allocV();
						emit(R.CONST_VAL, zV, V.TAG_NULL, 0);
						emit(R.RET_V, zV, 0, 0);
					} else {
						emit(R.RET_VOID, 0, 0, 0);
					}
					canFallThrough = false;
					stack.resize(0);

				case Op.RET_VALUE:
					var rvVal = stack.pop();
					switch (retKind) {
						case JitValKind.JInt:
							var ir = toIReg(rvVal, pc, refund);
							emit(R.RET_I, ir, 0, 0);
						case JitValKind.JBool:
							var br = toBoolReg(rvVal, pc, refund);
							emit(R.RET_I, br, 0, 0);
						case JitValKind.JFloat:
							if (retTypeCode == V.TYPE_UINT) {
								var vr = toVReg(rvVal, pc, refund);
								var fr = allocF();
								emit(R.UNBOX_U, fr, vr, (pc & 0xFFFF) | ((refund & 0xFFFF) << 16));
								emit(R.RET_F, fr, 0, 0);
							} else {
								var fr = toFReg(rvVal, pc, refund);
								emit(R.RET_F, fr, 0, 0);
							}
						case JitValKind.JObj: // String return
							var pr = toStrPReg(rvVal, pc, refund, false);
							emit(R.RET_O, pr, 0, 0);
						case JitValKind.JVoid:
							emit(R.RET_VOID, 0, 0, 0);
						default: // JDyn (`*`, `Object`, or custom class; ABC bytecode already emits explicit coerce before returnvalue)
							var vr = toVReg(rvVal, pc, refund);
							emit(R.RET_V, vr, 0, 0);
					}
					canFallThrough = false;
					stack.resize(0);

				default:
					return null;
			}
		}

		// Patch all IR jump target indices
		for (fx in branchFixups) {
			var irTgt = irOffsetOfPc[fx.abcTarget];
			if (irTgt < 0 || irTgt > 0x00FFFFFF)
				return null;
			rm.code[fx.irIdx * 4 + fx.fieldIdx] = fx.maskUpper | irTgt;
		}

		rm.numIntRegs = numIntRegs;
		rm.numFloatRegs = numFloatRegs;
		rm.numPtrRegs = numPtrRegs;
		wc.numValRegs = numValRegs;
		optimizeWholeRegIr(wc);
		return wc;
	}

	static inline function singleSiteBitIndex(m:Int, bitOther:Int):Int {
		if ((m & bitOther) != 0 || m == 0 || (m & (m - 1)) != 0)
			return -1;
		var idx = 0;
		var tmp = m;
		while ((tmp & 1) == 0) {
			tmp >>>= 1;
			idx++;
		}
		return idx;
	}

	static function rewriteCodeWithMap(oldCode:Array<Int>, emitAt:(Int, Array<Int>)->Void):Array<Int> {
		var oldOps = oldCode.length >> 2;
		var newCode:Array<Int> = [];
		var newIrOfOld:Array<Int> = [];
		newIrOfOld.resize(oldOps + 1);
		for (pc in 0...oldOps) {
			newIrOfOld[pc] = newCode.length >> 2;
			emitAt(pc, newCode);
		}
		newIrOfOld[oldOps] = newCode.length >> 2;
		var newOps = newCode.length >> 2;
		for (pc in 0...newOps) {
			var op = newCode[pc * 4];
			if (op == R.JMP || op == R.JNZ_I || op == R.JZ_I) {
				var t = newCode[pc * 4 + 2];
				if (t >= 0 && t <= oldOps)
					newCode[pc * 4 + 2] = newIrOfOld[t];
			} else if (op == R.JCC_I || op == R.JCC_F || op == R.JCC_P) {
				var bc = newCode[pc * 4 + 3];
				var t = bc & 0x00FFFFFF;
				if (t >= 0 && t <= oldOps)
					newCode[pc * 4 + 3] = (bc & 0xFF000000) | (newIrOfOld[t] & 0x00FFFFFF);
			}
		}
		return newCode;
	}

	/**
	 * General-purpose post-lowering Register IR Optimizer:
	 *  1. Static `Nullable<String>` pointer inference (`knownStrP`).
	 *  2. CFG May-Alias + Transitive Liveness Escape Analysis:
	 *     - Tier 1: Full Register Scalar Replacement (PEA) for non-escaping `{}` records & nested records.
	 *     - Tier 2: Rollback- & Incremental-GC-safe Frame-Scoped `SwfAvm2Record` Pool reuse for
	 *       non-escaping records accessed dynamically (`obj[key]`) or merged across branches.
	 *  3. Intra-basic-block Box-Unbox, `String.length` (`ROP_PROP_GET_I`), and numeric `ROP_DYN_ADD` specialization.
	 */
	static function optimizeWholeRegIr(wc:WholeMethodCompiled):Void {
		var rm = wc.rm;
		var code = rm.code;
		var opCount = code.length >> 2;
		if (opCount <= 0 || opCount > 2048)
			return;

		// 1. Static Nullable<String> pointer register inference
		var knownStrP:Array<Bool> = [for (_ in 0...rm.numPtrRegs) true];
		if (rm.numPtrRegs > 0) {
			var changedP = true;
			while (changedP) {
				changedP = false;
				for (pc in 0...opCount) {
					var op = code[pc * 4];
					var dst = code[pc * 4 + 1];
					var a = code[pc * 4 + 2];
					switch (op) {
						case R.THIS_P, R.UNBOX_O, R.GET_SLOT_O, R.GET_OBJ_SLOT_O:
							if (dst >= 0 && dst < knownStrP.length && knownStrP[dst]) {
								knownStrP[dst] = false;
								changedP = true;
							}
						case R.CONST_OBJ:
							if (dst >= 0 && dst < knownStrP.length && knownStrP[dst]) {
								if (a < 0 || a >= wc.objConsts.length || !Std.isOfType(wc.objConsts[a], String)) {
									knownStrP[dst] = false;
									changedP = true;
								}
							}
						case R.MOV_P:
							if (dst >= 0 && dst < knownStrP.length && knownStrP[dst]) {
								if (a < 0 || a >= knownStrP.length || !knownStrP[a]) {
									knownStrP[dst] = false;
									changedP = true;
								}
							}
						default:
					}
				}
			}
		}

		// 2. CFG Escape Analysis -> Tier 1 Scalar Replacement & Tier 2 Frame-Scoped Record Pool
		var allocIdAtPc:Array<Int> = [for (_ in 0...opCount) -1];
		var siteIrPc:Array<Int> = [];
		var siteShapes:Array<SwfAvm2Shape> = [];
		var siteCallIdxs:Array<Int> = [];
		for (pc in 0...opCount) {
			if (code[pc * 4] == R.NEW_REC && siteIrPc.length < 30) {
				var shIdx = code[pc * 4 + 2];
				var csIdx = code[pc * 4 + 3];
				if (shIdx >= 0 && shIdx < wc.objConsts.length && Std.isOfType(wc.objConsts[shIdx], SwfAvm2Shape)
					&& csIdx >= 0 && csIdx < rm.callArgs.length) {
					var sh:SwfAvm2Shape = cast wc.objConsts[shIdx];
					if (sh != null && !sh.isDictMode() && sh.propCount == rm.callArgs[csIdx].length) {
						var id = siteIrPc.length;
						allocIdAtPc[pc] = id;
						siteIrPc.push(pc);
						siteShapes.push(sh);
						siteCallIdxs.push(csIdx);
					}
				}
			}
		}

		var numSites = siteIrPc.length;
		var nV = wc.numValRegs;
		if (numSites > 0 && nV > 0 && nV <= 256) {
			var BIT_OTHER:Int = 1 << 30;
			var ALL_SITES:Int = (1 << numSites) - 1;
			var inMask:Array<Int> = [for (_ in 0...(opCount + 1) * nV) 0];
			for (v in 0...wc.numLocalValRegs)
				inMask[v] = BIT_OTHER;

			var siteSlotMasks:Array<Array<Int>> = [for (id in 0...numSites) [for (_ in 0...siteShapes[id].propCount) 0]];
			var cannotScalarMask:Int = 0;
			var heapEscapedMask:Int = 0;
			var cur:Array<Int> = [for (_ in 0...nV) 0];

			inline function mergeToSucc(succPc:Int):Bool {
				if (succPc < 0 || succPc > opCount) return false;
				var base = succPc * nV;
				var diff = false;
				for (v in 0...nV) {
					var m = inMask[base + v] | cur[v];
					if (m != inMask[base + v]) {
						inMask[base + v] = m;
						diff = true;
					}
				}
				return diff;
			}

			var changed = true;
			while (changed) {
				changed = false;
				var prevEsc = heapEscapedMask;
				var prevNoSc = cannotScalarMask;
				for (pc in 0...opCount) {
					var base = pc * nV;
					for (v in 0...nV) cur[v] = inMask[base + v];
					var op = code[pc * 4];
					var dst = code[pc * 4 + 1];
					var a = code[pc * 4 + 2];
					var bc = code[pc * 4 + 3];
					switch (op) {
						case R.NEW_REC:
							var id = allocIdAtPc[pc];
							if (id >= 0) {
								var args = rm.callArgs[bc];
								var sm = siteSlotMasks[id];
								for (s in 0...args.length) {
									var enc = args[s];
									var ak = (enc >> 16) & 0xFF;
									var ar = enc & 0xFFFF;
									var am = (ak == JitValKind.JDyn || ak == 0) ? cur[ar] : BIT_OTHER;
									if ((sm[s] | am) != sm[s]) {
										sm[s] |= am;
										changed = true;
									}
								}
								cur[dst] = 1 << id;
							} else {
								if (bc >= 0 && bc < rm.callArgs.length) {
									for (enc in rm.callArgs[bc]) {
										var ak = (enc >> 16) & 0xFF;
										if (ak == JitValKind.JDyn || ak == 0)
											heapEscapedMask |= (cur[enc & 0xFFFF] & ALL_SITES);
									}
								}
								cur[dst] = BIT_OTHER;
							}
						case R.MOV_V, R.COERCE_O:
							cur[dst] = cur[a];
						case R.PROP_GET_V, R.PROP_GET_F, R.PROP_GET_I:
							if (((a >> 16) & 3) == 1) {
								var m = cur[a & 0xFFFF];
								var sid = singleSiteBitIndex(m, BIT_OTHER);
								var site = wc.sites[bc & 0xFFFF];
								if (sid >= 0 && site.siteKind == SITE_PROP_GET) {
									var slot = siteShapes[sid].propNames.indexOf(site.propName);
									if (slot >= 0) {
										if (op == R.PROP_GET_V) cur[dst] = siteSlotMasks[sid][slot];
									} else {
										cannotScalarMask |= (1 << sid);
										heapEscapedMask |= (1 << sid);
										if (op == R.PROP_GET_V) cur[dst] = BIT_OTHER;
									}
								} else {
									cannotScalarMask |= (m & ALL_SITES);
									if ((m & BIT_OTHER) != 0 || site.siteKind != SITE_PROP_GET || m == 0) {
										heapEscapedMask |= (m & ALL_SITES);
										if (op == R.PROP_GET_V) cur[dst] = BIT_OTHER;
									} else {
										var outM = 0;
										for (k in 0...numSites) {
											if ((m & (1 << k)) != 0) {
												var slk = siteShapes[k].propNames.indexOf(site.propName);
												if (slk >= 0) outM |= siteSlotMasks[k][slk];
												else { heapEscapedMask |= (1 << k); outM |= BIT_OTHER; }
											}
										}
										if (op == R.PROP_GET_V) cur[dst] = outM;
									}
								}
							} else if (op == R.PROP_GET_V) {
								cur[dst] = BIT_OTHER;
							}
						case R.PROP_SET_V, R.PROP_SET_F, R.PROP_SET_I:
							var valM = op == R.PROP_SET_V ? cur[dst] : BIT_OTHER;
							if (((a >> 16) & 3) == 1) {
								var m = cur[a & 0xFFFF];
								var sid = singleSiteBitIndex(m, BIT_OTHER);
								var site = wc.sites[bc & 0xFFFF];
								if (sid >= 0 && site.siteKind == SITE_PROP_SET) {
									var slot = siteShapes[sid].propNames.indexOf(site.propName);
									if (slot >= 0) {
										if ((siteSlotMasks[sid][slot] | valM) != siteSlotMasks[sid][slot]) {
											siteSlotMasks[sid][slot] |= valM;
											changed = true;
										}
									} else {
										cannotScalarMask |= (1 << sid);
										heapEscapedMask |= (1 << sid) | (valM & ALL_SITES);
									}
								} else {
									cannotScalarMask |= (m & ALL_SITES);
									heapEscapedMask |= (m & ALL_SITES) | (valM & ALL_SITES);
								}
							} else {
								heapEscapedMask |= (valM & ALL_SITES);
							}
						case R.LATE_GET_V:
							var rV = (a >> 16) & 0xFFFF;
							var kV = a & 0xFFFF;
							heapEscapedMask |= (cur[kV] & ALL_SITES);
							var m = cur[rV];
							cannotScalarMask |= (m & ALL_SITES);
							if ((m & BIT_OTHER) != 0 || m == 0) {
								heapEscapedMask |= (m & ALL_SITES);
							} else {
								for (k in 0...numSites) {
									if ((m & (1 << k)) != 0) {
										for (sm in siteSlotMasks[k])
											heapEscapedMask |= (sm & ALL_SITES);
									}
								}
							}
							cur[dst] = BIT_OTHER;
						case R.LATE_SET_V:
							var rV = (a >> 16) & 0xFFFF;
							var kV = a & 0xFFFF;
							heapEscapedMask |= (cur[dst] & ALL_SITES) | (cur[rV] & ALL_SITES) | (cur[kV] & ALL_SITES);
							cannotScalarMask |= (cur[rV] & ALL_SITES);
						case R.RET_V:
							heapEscapedMask |= (cur[dst] & ALL_SITES);
						case R.UNBOX_I, R.UNBOX_F, R.UNBOX_U, R.UNBOX_B, R.UNBOX_O,
							R.COERCE_S, R.CONVERT_S, R.SET_SLOT_V, R.TYPEOF_S, R.IS_TYPE:
							heapEscapedMask |= (cur[a] & ALL_SITES);
						case R.AS_TYPE, R.COERCE_TYPE:
							heapEscapedMask |= (cur[a] & ALL_SITES);
							cur[dst] = BIT_OTHER;
						case R.DYN_ADD:
							heapEscapedMask |= (cur[a] & ALL_SITES) | (cur[bc & 0x3FF] & ALL_SITES);
							cur[dst] = BIT_OTHER;
						case R.DYN_EQ, R.DYN_CMP:
							heapEscapedMask |= (cur[a] & ALL_SITES) | (cur[bc & 0x3FF] & ALL_SITES);
						case R.NEW_ARR:
							if (a >= 0 && a < rm.callArgs.length) {
								for (enc in rm.callArgs[a]) {
									var ak = (enc >> 16) & 0xFF;
									if (ak == JitValKind.JDyn || ak == 0)
										heapEscapedMask |= (cur[enc & 0xFFFF] & ALL_SITES);
								}
							}
							cur[dst] = BIT_OTHER;
						case R.CALL_DYN:
							if (((a >> 16) & 3) == 1)
								heapEscapedMask |= (cur[a & 0xFFFF] & ALL_SITES);
							var csC = bc & 0xFFFF;
							if (csC >= 0 && csC < rm.callArgs.length) {
								for (enc in rm.callArgs[csC]) {
									var ak = (enc >> 16) & 0xFF;
									if (ak == JitValKind.JDyn || ak == 0)
										heapEscapedMask |= (cur[enc & 0xFFFF] & ALL_SITES);
								}
							}
							if (dst >= 0 && dst < nV) cur[dst] = BIT_OTHER;
						case R.CONST_VAL, R.BOX_I, R.BOX_F, R.BOX_O, R.GET_SLOT_V, R.LEX_GET_V:
							cur[dst] = BIT_OTHER;
						default:
					}

					if (op == R.JMP) {
						if (mergeToSucc(a)) changed = true;
					} else if (op == R.JNZ_I || op == R.JZ_I) {
						if (mergeToSucc(a)) changed = true;
						if (mergeToSucc(pc + 1)) changed = true;
					} else if (op == R.JCC_I || op == R.JCC_F || op == R.JCC_P) {
						if (mergeToSucc(bc & 0x00FFFFFF)) changed = true;
						if (mergeToSucc(pc + 1)) changed = true;
					} else if (op != R.RET_VOID && op != R.RET_I && op != R.RET_F && op != R.RET_O && op != R.RET_V) {
						if (mergeToSucc(pc + 1)) changed = true;
					}
				}
				if (heapEscapedMask != prevEsc || cannotScalarMask != prevNoSc)
					changed = true;
			}

			if (heapEscapedMask != ALL_SITES) {
				// Backward vReg liveness to detect self-overlapping loop instances & call-spanning lifetimes
				var liveIn:Array<Bool> = [for (_ in 0...(opCount + 1) * nV) false];
				var tmpLive:Array<Bool> = [for (_ in 0...nV) false];
				var liveChanged = true;
				while (liveChanged) {
					liveChanged = false;
					var pc = opCount - 1;
					while (pc >= 0) {
						for (v in 0...nV) tmpLive[v] = false;
						var op = code[pc * 4];
						var dst = code[pc * 4 + 1];
						var a = code[pc * 4 + 2];
						var bc = code[pc * 4 + 3];
						inline function addSuccLive(succPc:Int):Void {
							if (succPc >= 0 && succPc <= opCount) {
								var sb = succPc * nV;
								for (v in 0...nV) if (liveIn[sb + v]) tmpLive[v] = true;
							}
						}
						if (op == R.JMP) {
							addSuccLive(a);
						} else if (op == R.JNZ_I || op == R.JZ_I) {
							addSuccLive(a);
							addSuccLive(pc + 1);
						} else if (op == R.JCC_I || op == R.JCC_F || op == R.JCC_P) {
							addSuccLive(bc & 0x00FFFFFF);
							addSuccLive(pc + 1);
						} else if (op != R.RET_VOID && op != R.RET_I && op != R.RET_F && op != R.RET_O && op != R.RET_V) {
							addSuccLive(pc + 1);
						}

						// Kill defV, add useV
						switch (op) {
							case R.NEW_REC:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								if (bc >= 0 && bc < rm.callArgs.length)
									for (enc in rm.callArgs[bc])
										if (((enc >> 16) & 0xFF) == JitValKind.JDyn || ((enc >> 16) & 0xFF) == 0)
											tmpLive[enc & 0xFFFF] = true;
							case R.NEW_ARR:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								if (a >= 0 && a < rm.callArgs.length)
									for (enc in rm.callArgs[a])
										if (((enc >> 16) & 0xFF) == JitValKind.JDyn || ((enc >> 16) & 0xFF) == 0)
											tmpLive[enc & 0xFFFF] = true;
							case R.MOV_V, R.COERCE_O, R.AS_TYPE, R.COERCE_TYPE:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								if (a >= 0 && a < nV) tmpLive[a] = true;
							case R.CONST_VAL, R.BOX_I, R.BOX_F, R.BOX_O, R.GET_SLOT_V, R.LEX_GET_V:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
							case R.PROP_GET_V:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								if (((a >> 16) & 3) == 1) tmpLive[a & 0xFFFF] = true;
							case R.PROP_GET_F, R.PROP_GET_I:
								if (((a >> 16) & 3) == 1) tmpLive[a & 0xFFFF] = true;
							case R.PROP_SET_V, R.PROP_SET_F, R.PROP_SET_I:
								if (((a >> 16) & 3) == 1) tmpLive[a & 0xFFFF] = true;
								if (op == R.PROP_SET_V && dst >= 0 && dst < nV) tmpLive[dst] = true;
							case R.LATE_GET_V:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								tmpLive[(a >> 16) & 0xFFFF] = true;
								tmpLive[a & 0xFFFF] = true;
							case R.LATE_SET_V:
								if (dst >= 0 && dst < nV) tmpLive[dst] = true;
								tmpLive[(a >> 16) & 0xFFFF] = true;
								tmpLive[a & 0xFFFF] = true;
							case R.DYN_ADD:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								tmpLive[a] = true;
								tmpLive[bc & 0x3FF] = true;
							case R.DYN_EQ, R.DYN_CMP:
								tmpLive[a] = true;
								tmpLive[bc & 0x3FF] = true;
							case R.UNBOX_I, R.UNBOX_F, R.UNBOX_U, R.UNBOX_B, R.UNBOX_O,
								R.COERCE_S, R.CONVERT_S, R.SET_SLOT_V, R.TYPEOF_S, R.IS_TYPE:
								if (a >= 0 && a < nV) tmpLive[a] = true;
							case R.RET_V:
								if (dst >= 0 && dst < nV) tmpLive[dst] = true;
							case R.CALL_DYN:
								if (dst >= 0 && dst < nV) tmpLive[dst] = false;
								if (((a >> 16) & 3) == 1) tmpLive[a & 0xFFFF] = true;
								var csL = bc & 0xFFFF;
								if (csL >= 0 && csL < rm.callArgs.length)
									for (enc in rm.callArgs[csL])
										if (((enc >> 16) & 0xFF) == JitValKind.JDyn || ((enc >> 16) & 0xFF) == 0)
											tmpLive[enc & 0xFFFF] = true;
							default:
						}

						var lb = pc * nV;
						for (v in 0...nV) {
							if (tmpLive[v] && !liveIn[lb + v]) {
								liveIn[lb + v] = true;
								liveChanged = true;
							}
						}
						pc--;
					}
				}

				function expandLiveSites(seed:Int):Int {
					var res = seed & ALL_SITES;
					var prev = -1;
					while (res != prev) {
						prev = res;
						for (k in 0...numSites) {
							if ((res & (1 << k)) != 0) {
								for (sm in siteSlotMasks[k])
									res |= (sm & ALL_SITES);
							}
						}
					}
					return res;
				}

				for (id in 0...numSites) {
					var pc = siteIrPc[id];
					var base = pc * nV;
					var liveSeed = 0;
					for (v in 0...nV)
						if (liveIn[base + v])
							liveSeed |= (inMask[base + v] & ALL_SITES);
					if ((expandLiveSites(liveSeed) & (1 << id)) != 0)
						heapEscapedMask |= (1 << id);
				}

				var liveAcrossCallMask = 0;
				for (pc in 0...opCount) {
					if (code[pc * 4] == R.CALL_DYN && pc + 1 <= opCount) {
						var outBase = (pc + 1) * nV;
						var inBase = (pc + 1 < opCount) ? ((pc + 1) * nV) : (pc * nV);
						var seed = 0;
						for (v in 0...nV)
							if (liveIn[outBase + v])
								seed |= (inMask[inBase + v] & ALL_SITES);
						liveAcrossCallMask |= expandLiveSites(seed);
					}
				}

				// Transitive closure of heapEscapedMask and cannotScalarMask
				var closChanged = true;
				while (closChanged) {
					closChanged = false;
					var prevE = heapEscapedMask;
					var prevC = cannotScalarMask;
					heapEscapedMask |= (cannotScalarMask & liveAcrossCallMask);
					cannotScalarMask |= heapEscapedMask;
					for (k in 0...numSites) {
						if ((heapEscapedMask & (1 << k)) != 0) {
							for (sm in siteSlotMasks[k]) {
								heapEscapedMask |= (sm & ALL_SITES);
								cannotScalarMask |= (sm & ALL_SITES);
							}
						} else if ((cannotScalarMask & (1 << k)) != 0) {
							for (sm in siteSlotMasks[k])
								cannotScalarMask |= (sm & ALL_SITES);
						} else {
							// k is currently Tier 1: any slot holding non-singleton site mask forces child sites out of Tier 1
							for (sm in siteSlotMasks[k]) {
								if ((sm & ALL_SITES) != 0 && singleSiteBitIndex(sm, BIT_OTHER) < 0)
									cannotScalarMask |= (sm & ALL_SITES);
							}
						}
					}
					if (heapEscapedMask != prevE || cannotScalarMask != prevC)
						closChanged = true;
				}

				var tier1Mask = ALL_SITES & ~cannotScalarMask;
				var tier2Mask = (ALL_SITES & ~heapEscapedMask) & cannotScalarMask;

				// Assign Tier 2 frame-scoped pool slots (up to 8 per method)
				if (tier2Mask != 0) {
					var nextPoolSlot = 0;
					for (id in 0...numSites) {
						if ((tier2Mask & (1 << id)) != 0 && siteShapes[id].propCount <= 4 && nextPoolSlot < 8) {
							var pcNR = siteIrPc[id];
							var shIdx = code[pcNR * 4 + 2] & 0xFFFF;
							code[pcNR * 4 + 2] = shIdx | ((nextPoolSlot + 1) << 16);
							nextPoolSlot++;
						}
					}
				}

				// Execute Tier 1 Full Register Scalar Replacement!
				if (tier1Mask != 0) {
					// Classify each slot of each Tier-1 site:
					// repKind: 0=VirtNested, 1=Int, 2=Bool, 3=Float, 4=ObjPtr, 5=ValDyn
					var slotRepKind:Array<Array<Int>> = [for (_ in 0...numSites) []];
					var slotRepReg:Array<Array<Int>> = [for (_ in 0...numSites) []];
					var slotHasPropSet:Array<Array<Bool>> = [for (id in 0...numSites) [for (_ in 0...siteShapes[id].propCount) false]];
					var slotSetOnlyInt:Array<Array<Bool>> = [for (id in 0...numSites) [for (_ in 0...siteShapes[id].propCount) true]];
					var slotSetOnlyBool:Array<Array<Bool>> = [for (id in 0...numSites) [for (_ in 0...siteShapes[id].propCount) true]];
					var slotSetOnlyFlt:Array<Array<Bool>> = [for (id in 0...numSites) [for (_ in 0...siteShapes[id].propCount) true]];

					for (pc in 0...opCount) {
						var op = code[pc * 4];
						if (op == R.PROP_SET_V || op == R.PROP_SET_F || op == R.PROP_SET_I) {
							var a = code[pc * 4 + 2];
							var bc = code[pc * 4 + 3];
							if (((a >> 16) & 3) == 1) {
								var m = inMask[pc * nV + (a & 0xFFFF)];
								var sid = singleSiteBitIndex(m, BIT_OTHER);
								if (sid >= 0 && (tier1Mask & (1 << sid)) != 0) {
									var sl = siteShapes[sid].propNames.indexOf(wc.sites[bc & 0xFFFF].propName);
									if (sl >= 0) {
										slotHasPropSet[sid][sl] = true;
										if (op == R.PROP_SET_I && (bc >> 16) == 0) {
											slotSetOnlyBool[sid][sl] = false;
											slotSetOnlyFlt[sid][sl] = false;
										} else if (op == R.PROP_SET_I && (bc >> 16) != 0) {
											slotSetOnlyInt[sid][sl] = false;
											slotSetOnlyFlt[sid][sl] = false;
										} else if (op == R.PROP_SET_F) {
											slotSetOnlyInt[sid][sl] = false;
											slotSetOnlyBool[sid][sl] = false;
										} else {
											slotSetOnlyInt[sid][sl] = false;
											slotSetOnlyBool[sid][sl] = false;
											slotSetOnlyFlt[sid][sl] = false;
										}
									}
								}
							}
						}
					}

					for (id in 0...numSites) {
						if ((tier1Mask & (1 << id)) == 0) continue;
						var args = rm.callArgs[siteCallIdxs[id]];
						var rkList = slotRepKind[id];
						var rrList = slotRepReg[id];
						for (s in 0...args.length) {
							var enc = args[s];
							var ak = (enc >> 16) & 0xFF;
							var ar = enc & 0xFFFF;
							var childSid = singleSiteBitIndex(siteSlotMasks[id][s], BIT_OTHER);
							if (!slotHasPropSet[id][s] && (ak == JitValKind.JDyn || ak == 0) && childSid >= 0 && (tier1Mask & (1 << childSid)) != 0) {
								rkList.push(0);
								rrList.push(childSid);
							} else if (ak == JitValKind.JInt && slotSetOnlyInt[id][s]) {
								rkList.push(1);
								rrList.push(rm.numIntRegs++);
							} else if (ak == JitValKind.JBool && slotSetOnlyBool[id][s]) {
								rkList.push(2);
								rrList.push(rm.numIntRegs++);
							} else if (ak == JitValKind.JFloat && slotSetOnlyFlt[id][s]) {
								rkList.push(3);
								rrList.push(rm.numFloatRegs++);
							} else if (ak == JitValKind.JObj && !slotHasPropSet[id][s]) {
								var newP = rm.numPtrRegs++;
								knownStrP.push(ar >= 0 && ar < knownStrP.length && knownStrP[ar]);
								rkList.push(4);
								rrList.push(newP);
							} else {
								rkList.push(5);
								rrList.push(wc.numValRegs++);
							}
						}
					}

					var savedInitArgs:Array<Array<Int>> = [for (id in 0...numSites) (tier1Mask & (1 << id)) != 0 ? rm.callArgs[siteCallIdxs[id]].copy() : []];
					for (id in 0...numSites) {
						if ((tier1Mask & (1 << id)) != 0)
							rm.callArgs[siteCallIdxs[id]] = [];
					}

					inline function pushOp(out:Array<Int>, op:Int, d:Int, a:Int, bc:Int):Void {
						out.push(op); out.push(d); out.push(a); out.push(bc);
					}

					code = rewriteCodeWithMap(code, function(pc:Int, out:Array<Int>):Void {
						var op = code[pc * 4];
						var dst = code[pc * 4 + 1];
						var a = code[pc * 4 + 2];
						var bc = code[pc * 4 + 3];
						if (op == R.NEW_REC) {
							var id = allocIdAtPc[pc];
							if (id >= 0 && (tier1Mask & (1 << id)) != 0) {
								var initA = savedInitArgs[id];
								var rkList = slotRepKind[id];
								var rrList = slotRepReg[id];
								for (s in 0...initA.length) {
									var enc = initA[s];
									var ak = (enc >> 16) & 0xFF;
									var ar = enc & 0xFFFF;
									var rk = rkList[s];
									var rr = rrList[s];
									switch (rk) {
										case 0: // Pure nested virtual link
										case 1, 2:
											pushOp(out, R.MOV_I, rr, ar, 0);
										case 3:
											pushOp(out, R.MOV_F, rr, ar, 0);
										case 4:
											pushOp(out, R.MOV_P, rr, ar, 0);
										default:
											if (ak == JitValKind.JInt) pushOp(out, R.BOX_I, rr, ar, V.TAG_INT);
											else if (ak == JitValKind.JBool) pushOp(out, R.BOX_I, rr, ar, V.TAG_BOOL);
											else if (ak == JitValKind.JFloat) pushOp(out, R.BOX_F, rr, ar, 0);
											else if (ak == JitValKind.JObj) pushOp(out, R.BOX_O, rr, ar, 0);
											else pushOp(out, R.MOV_V, rr, ar, 0);
									}
								}
								return;
							}
						} else if (op == R.MOV_V || op == R.COERCE_O) {
							var m = inMask[pc * nV + a];
							if (m != 0 && (m & ~tier1Mask) == 0) {
								return; // Dead virtual-record copy
							}
						} else if (op == R.PROP_GET_V || op == R.PROP_GET_F || op == R.PROP_GET_I) {
							if (((a >> 16) & 3) == 1) {
								var sid = singleSiteBitIndex(inMask[pc * nV + (a & 0xFFFF)], BIT_OTHER);
								if (sid >= 0 && (tier1Mask & (1 << sid)) != 0) {
									var site = wc.sites[bc & 0xFFFF];
									var sl = siteShapes[sid].propNames.indexOf(site.propName);
									var rk = slotRepKind[sid][sl];
									var rr = slotRepReg[sid][sl];
									wc.directFieldReads++;
									if (rk == 0) {
										return; // Pure nested virtual link
									} else if (op == R.PROP_GET_V) {
										if (rk == 1) pushOp(out, R.BOX_I, dst, rr, V.TAG_INT);
										else if (rk == 2) pushOp(out, R.BOX_I, dst, rr, V.TAG_BOOL);
										else if (rk == 3) pushOp(out, R.BOX_F, dst, rr, 0);
										else if (rk == 4) pushOp(out, R.BOX_O, dst, rr, 0);
										else pushOp(out, R.MOV_V, dst, rr, 0);
										return;
									} else if (op == R.PROP_GET_I) {
										if (rk == 1 || rk == 2) pushOp(out, R.MOV_I, dst, rr, 0);
										else if (rk == 3) pushOp(out, R.F2I, dst, rr, 0);
										else pushOp(out, R.UNBOX_I, dst, rr, (site.pc & 0xFFFF) | ((site.refund & 0xFFFF) << 16));
										return;
									} else {
										if (rk == 3) pushOp(out, R.MOV_F, dst, rr, 0);
										else if (rk == 1 || rk == 2) pushOp(out, R.I2F, dst, rr, 0);
										else pushOp(out, R.UNBOX_F, dst, rr, (site.pc & 0xFFFF) | ((site.refund & 0xFFFF) << 16));
										return;
									}
								}
							}
						} else if (op == R.PROP_SET_V || op == R.PROP_SET_F || op == R.PROP_SET_I) {
							if (((a >> 16) & 3) == 1) {
								var sid = singleSiteBitIndex(inMask[pc * nV + (a & 0xFFFF)], BIT_OTHER);
								if (sid >= 0 && (tier1Mask & (1 << sid)) != 0) {
									var site = wc.sites[bc & 0xFFFF];
									var sl = siteShapes[sid].propNames.indexOf(site.propName);
									var rk = slotRepKind[sid][sl];
									var rr = slotRepReg[sid][sl];
									wc.directFieldReads++;
									if (op == R.PROP_SET_I) {
										if (rk == 1 || rk == 2) pushOp(out, R.MOV_I, rr, dst, 0);
										else pushOp(out, R.BOX_I, rr, dst, ((bc >> 16) != 0) ? V.TAG_BOOL : V.TAG_INT);
									} else if (op == R.PROP_SET_F) {
										if (rk == 3) pushOp(out, R.MOV_F, rr, dst, 0);
										else pushOp(out, R.BOX_F, rr, dst, 0);
									} else {
										pushOp(out, R.MOV_V, rr, dst, 0);
									}
									return;
								}
							}
						}
						pushOp(out, op, dst, a, bc);
					});
					rm.code.resize(code.length);
					for (ci in 0...code.length) rm.code[ci] = code[ci];
					opCount = code.length >> 2;
				}
			}
		}

		// 3. Intra-Basic-Block Box-Unbox, Known-String `.length`, & Numeric `ROP_DYN_ADD` Specialization
		nV = wc.numValRegs;
		if (nV <= 0 || opCount <= 0)
			return;
		var isTarget:Array<Bool> = [for (_ in 0...opCount + 1) false];
		isTarget[0] = true;
		for (pc in 0...opCount) {
			var op = code[pc * 4];
			if (op == R.JMP || op == R.JNZ_I || op == R.JZ_I) {
				var t = code[pc * 4 + 2];
				if (t >= 0 && t <= opCount) isTarget[t] = true;
			} else if (op == R.JCC_I || op == R.JCC_F || op == R.JCC_P) {
				var t = code[pc * 4 + 3] & 0x00FFFFFF;
				if (t >= 0 && t <= opCount) isTarget[t] = true;
			}
		}

		// kvKind: 0=None, 1=Int(iReg), 2=Float(fReg), 3=Obj(pReg)
		var kvKind:Array<Int> = [for (_ in 0...nV) 0];
		var kvReg:Array<Int> = [for (_ in 0...nV) -1];
		inline function resetKV():Void {
			for (i in 0...nV) kvKind[i] = 0;
		}
		inline function killUnderlying(kind:Int, reg:Int):Void {
			for (i in 0...nV)
				if (kvKind[i] == kind && kvReg[i] == reg)
					kvKind[i] = 0;
		}
		inline function pushOp3(out:Array<Int>, op:Int, d:Int, a:Int, bc:Int):Void {
			out.push(op); out.push(d); out.push(a); out.push(bc);
		}

		var didSpecialize = false;
		for (pc in 0...opCount) {
			var op = code[pc * 4];
			if (op == R.DYN_ADD || op == R.UNBOX_I || op == R.UNBOX_F || op == R.PROP_GET_V || op == R.COERCE_S) {
				didSpecialize = true;
				break;
			}
		}
		if (!didSpecialize)
			return;

		var code3 = rewriteCodeWithMap(code, function(pc:Int, out:Array<Int>):Void {
			if (isTarget[pc]) resetKV();
			var op = code[pc * 4];
			var dst = code[pc * 4 + 1];
			var a = code[pc * 4 + 2];
			var bc = code[pc * 4 + 3];
			switch (op) {
				case R.BOX_I:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) {
						if (bc == V.TAG_INT) { kvKind[dst] = 1; kvReg[dst] = a; }
						else kvKind[dst] = 0;
					}
				case R.BOX_F:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) { kvKind[dst] = 2; kvReg[dst] = a; }
				case R.BOX_O:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) { kvKind[dst] = 3; kvReg[dst] = a; }
				case R.MOV_V:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) {
						if (a >= 0 && a < nV) { kvKind[dst] = kvKind[a]; kvReg[dst] = kvReg[a]; }
						else kvKind[dst] = 0;
					}
				case R.COERCE_O:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) {
						if (a >= 0 && a < nV && kvKind[a] == 3) { kvKind[dst] = 3; kvReg[dst] = kvReg[a]; }
						else kvKind[dst] = 0;
					}
				case R.PROP_GET_V:
					var sIdx = bc & 0xFFFF;
					var site = wc.sites[sIdx];
					var strP = -1;
					if ((site.flags & 8) != 0) {
						var isVR = (a >> 16) & 3;
						var rReg = a & 0xFFFF;
						if (isVR == 0 && rReg >= 0 && rReg < knownStrP.length && knownStrP[rReg]) {
							strP = rReg;
						} else if (isVR == 1 && rReg >= 0 && rReg < nV && kvKind[rReg] == 3) {
							var candP = kvReg[rReg];
							if (candP >= 0 && candP < knownStrP.length && knownStrP[candP])
								strP = candP;
						}
					}
					if (strP >= 0) {
						var lenI = rm.numIntRegs++;
						pushOp3(out, R.PROP_GET_I, lenI, strP & 0xFFFF, sIdx);
						pushOp3(out, R.BOX_I, dst, lenI, V.TAG_INT);
						if (dst >= 0 && dst < nV) { kvKind[dst] = 1; kvReg[dst] = lenI; }
					} else {
						pushOp3(out, op, dst, a, bc);
						if (dst >= 0 && dst < nV) kvKind[dst] = 0;
					}
				case R.DYN_ADD:
					var rhsV = bc & 0x3FF;
					var lk = (a >= 0 && a < nV) ? kvKind[a] : 0;
					var rk = (rhsV >= 0 && rhsV < nV) ? kvKind[rhsV] : 0;
					if ((lk == 1 || lk == 2) && (rk == 1 || rk == 2)) {
						var fL = lk == 2 ? kvReg[a] : {
							var tf = rm.numFloatRegs++;
							pushOp3(out, R.I2F, tf, kvReg[a], 0);
							tf;
						};
						var fR = rk == 2 ? kvReg[rhsV] : {
							var tf = rm.numFloatRegs++;
							pushOp3(out, R.I2F, tf, kvReg[rhsV], 0);
							tf;
						};
						var fSum = rm.numFloatRegs++;
						pushOp3(out, R.ADD_F, fSum, fL, fR);
						pushOp3(out, R.BOX_F, dst, fSum, 0);
						if (dst >= 0 && dst < nV) { kvKind[dst] = 2; kvReg[dst] = fSum; }
					} else {
						pushOp3(out, op, dst, a, bc);
						if (dst >= 0 && dst < nV) kvKind[dst] = 0;
					}
				case R.UNBOX_I:
					killUnderlying(1, dst);
					var sk = (a >= 0 && a < nV) ? kvKind[a] : 0;
					if (sk == 1) {
						pushOp3(out, R.MOV_I, dst, kvReg[a], 0);
					} else if (sk == 2) {
						pushOp3(out, R.F2I, dst, kvReg[a], 0);
					} else {
						pushOp3(out, op, dst, a, bc);
					}
				case R.UNBOX_F:
					killUnderlying(2, dst);
					var skF = (a >= 0 && a < nV) ? kvKind[a] : 0;
					if (skF == 2) {
						pushOp3(out, R.MOV_F, dst, kvReg[a], 0);
					} else if (skF == 1) {
						pushOp3(out, R.I2F, dst, kvReg[a], 0);
					} else {
						pushOp3(out, op, dst, a, bc);
					}
				case R.COERCE_S:
					killUnderlying(3, dst);
					if (a >= 0 && a < nV && kvKind[a] == 3) {
						var sp = kvReg[a];
						if (sp >= 0 && sp < knownStrP.length && knownStrP[sp]) {
							pushOp3(out, R.MOV_P, dst, sp, 0);
							return;
						}
					}
					pushOp3(out, op, dst, a, bc);
				case R.CONST_VAL, R.GET_SLOT_V, R.LEX_GET_V, R.LATE_GET_V, R.NEW_REC, R.NEW_ARR, R.AS_TYPE, R.COERCE_TYPE:
					pushOp3(out, op, dst, a, bc);
					if (dst >= 0 && dst < nV) kvKind[dst] = 0;
				case R.CALL_DYN:
					pushOp3(out, op, dst, a, bc);
					resetKV();
				case R.CONST_I, R.MOV_I, R.ADD_I, R.SUB_I, R.MUL_I, R.AND_I, R.OR_I, R.XOR_I,
					R.SHL_I, R.SHR_I, R.USHR_I, R.NEG_I, R.BITNOT_I, R.NOT_B, R.INCR_I, R.DECR_I,
					R.SIGN1_I, R.SIGN8_I, R.SIGN16_I, R.F2I, R.CMP_I, R.CMP_F, R.GET_SLOT_I, R.PROP_GET_I,
					R.UNBOX_B, R.DYN_EQ, R.DYN_CMP, R.STR_EQ, R.IS_TYPE:
					killUnderlying(1, dst);
					pushOp3(out, op, dst, a, bc);
				case R.CONST_F, R.MOV_F, R.I2F, R.U2F, R.ADD_F, R.SUB_F, R.MUL_F, R.DIV_F, R.MOD_F,
					R.NEG_F, R.MATH_ABS_F, R.MATH_MIN_F, R.MATH_MAX_F, R.MATH_UNARY_F, R.MATH_BINARY_F,
					R.GET_SLOT_F, R.PROP_GET_F, R.UNBOX_U:
					killUnderlying(2, dst);
					pushOp3(out, op, dst, a, bc);
				case R.CONST_NULL, R.MOV_P, R.CONST_OBJ, R.THIS_P, R.CONVERT_S, R.TYPEOF_S, R.UNBOX_O:
					killUnderlying(3, dst);
					pushOp3(out, op, dst, a, bc);
				default:
					pushOp3(out, op, dst, a, bc);
			}
		});
		rm.code.resize(code3.length);
		for (ci in 0...code3.length) rm.code[ci] = code3[ci];
	}

	/* =========================================================================
	 * Direct Pre-Frame Whole-Method Entry & Slow-Path IC Binder
	 * ========================================================================= */

	public static function tryInvokeDirect(
		vm:SwfAvm2Runtime,
		receiver:SwfAvm2Object,
		plan:MixedPlan,
		argBase:Int,
		nargs:Int,
		depthIdx:Int,
		dstIdx:Int = -1
	):Bool {
		if (!SwfMixedJit.enableRegions)
			return false;
		var wc = plan.wholeCompiled;
		if (wc == null || wc.bundlePtr == null)
			return false;
		if (vm.remaining < wc.minWholeGas || nargs < wc.minArgs || nargs > wc.rm.paramKinds.length)
			return false;
		if (receiver.isStaticContainer || receiver.disposed || receiver.hasMapProps || receiver.hasInstanceAccessors || receiver.nameSlots != null)
			return false;

		// Verify lexical cast/Math non-shadowing guard (fast 1-int check in steady state!)
		if (plan.casts.length != 0 && !canWholeCast(vm, receiver, plan))
			return false;

		if (receiver.classInfo != null && receiver.slotTags.length <= receiver.classInfo.maxSlotId)
			receiver.initSlotDefaults();
		if (vm.arenaCap < argBase + nargs + 8)
			vm.ensureArenaCapacity(argBase + nargs + 8);
		var hdrPtr = receiver.jitHdr != null ? receiver.jitHdr : receiver.ensureJitHeader();
		var wDepth = vm.wholeActiveDepth;
		if (wDepth >= 6)
			return false;

		vm.ensureWholeBuffers();
		var state = vm.wholeVmStates[wDepth];
		var shadowMeta = vm.wholeShadowMetas[wDepth];
		var gcObjs = vm.wholeGcObjs;
		var sIoOff = 24576 + (wDepth * 128);

		var hasHost = vm.host != null;
		var hMode = 0;
		if (hasHost) {
			hMode = computeHostMode(vm, wc);
			gcObjs[sIoOff + 63] = vm.host.library;
		}

		var startGas = vm.remaining;
		state.setI32(0, startGas);
		state.setI32(4, depthIdx);
		state.setI32(28, hMode);
		state.setI32(32, vm.dirtyCounter);
		state.setI32(100, vm.globalGen);

		var prevGroup = vm.wholeActiveGroups[wDepth];
		vm.wholeActiveGroups[wDepth] = plan.wholeGroupMethods;
		vm.wholeEntryFrames[wDepth] = vm.current;
		vm.wholeEntryArgEnds[wDepth] = argBase + nargs;
		vm.wholeLastSyncedGas[wDepth] = startGas;
		vm.wholeActiveDepth = wDepth + 1;

		var rc = SwfSljitNative.rawInvokeWhole(
			wc.bundlePtr,
			wc.methodSlot,
			receiver,
			hdrPtr,
			state,
			shadowMeta,
			gcObjs,
			vm.vTagsBytes,
			vm.vNumsBytes,
			vm.vObjsNative,
			argBase,
			nargs,
			dstIdx,
			vm.wholeBoundSlowFn
		);

		vm.wholeActiveDepth = wDepth;
		vm.wholeActiveGroups[wDepth] = prevGroup;
		vm.wholeEntryFrames[wDepth] = null;
		if (hasHost)
			gcObjs[sIoOff + 63] = null;

		if (rc < 0) {
			if (tryWarmCustomParamGuards(vm, wc, argBase, nargs)) {
				vm.wholeActiveGroups[wDepth] = plan.wholeGroupMethods;
				vm.wholeEntryFrames[wDepth] = vm.current;
				vm.wholeEntryArgEnds[wDepth] = argBase + nargs;
				vm.wholeLastSyncedGas[wDepth] = startGas;
				vm.wholeActiveDepth = wDepth + 1;
				gObjsSetHostLib(gcObjs, sIoOff, vm);
				rc = SwfSljitNative.rawInvokeWhole(
					wc.bundlePtr, wc.methodSlot, receiver, hdrPtr, state, shadowMeta, gcObjs,
					vm.vTagsBytes, vm.vNumsBytes, vm.vObjsNative, argBase, nargs, dstIdx, vm.getWholeSlowCallback()
				);
				vm.wholeActiveDepth = wDepth;
				vm.wholeActiveGroups[wDepth] = prevGroup;
				vm.wholeEntryFrames[wDepth] = null;
				gcObjs[sIoOff + 63] = null;
			}
			if (rc < 0)
				return false;
		}

		#if avm2_jit_stats
		plan.entries++;
		plan.fieldHits += state.getI32(44) + wc.directFieldReads;
		vm.jitPicEntries += state.getI32(104);
		#end

		// Sync remaining gas, dirtyCounter, and refMutatedSinceGc
		var endGas = state.getI32(0);
		if (endGas < -1) endGas = -1;
		var lastSynced = vm.wholeLastSyncedGas[wDepth];
		if (lastSynced != endGas)
			vm.totalInstructionsExecuted += (lastSynced - endGas);
		vm.remaining = endGas;
		var outDirty = state.getI32(32);
		if (outDirty > vm.dirtyCounter)
			vm.dirtyCounter = outDirty;
		if (state.getI32(40) != 0)
			vm.refMutatedSinceGc = true;

		if ((rc & 0x100) != 0) {
			var trapCode = rc & 0xFF;
			if (trapCode == 6 && vm.host != null && wc.normalExits == 0 && ++wc.uncaughtTraps >= 4) {
				plan.wholeCompiled = null;
				wc.rm.body.lazyWholePlan = null;
				wc.rm.body.mixedHeat = -0x3FFFFFFF;
			}
			gcObjs[sIoOff] = null;
			raiseWholeTrapWithTrace(vm, wDepth, state, shadowMeta, gcObjs, sIoOff, trapCode, depthIdx);
			return true;
		}
		wc.normalExits++;

		if (dstIdx < 0) {
			var outTag = state.getI32(24);
			vm.retTag = outTag;
			vm.retNum = state.getI32(24) == V.TAG_NULL || outTag == V.TAG_UNDEFINED ? 0.0 : state.getF64(16);
			vm.retObj = outTag == V.TAG_OBJ ? gcObjs[sIoOff] : null;
		}
		gcObjs[sIoOff] = null;
		return true;
	}

	static inline function gObjsSetHostLib(gcObjs:NativeArray<Dynamic>, sIoOff:Int, vm:SwfAvm2Runtime):Void {
		gcObjs[sIoOff + 63] = vm.host != null ? vm.host.library : null;
	}

	static function hasWatchedWriteInTree(vm:SwfAvm2Runtime, wc:WholeMethodCompiled, depth:Int):Bool {
		if (wc.hasLateWrite)
			return true;
		var host = vm.host;
		for (pn in wc.writtenPropNames) {
			if (host.isWatchedSlotProperty(pn))
				return true;
		}
		if (depth < 4) {
			for (sub in wc.boundCallees) {
				if (hasWatchedWriteInTree(vm, sub, depth + 1))
					return true;
			}
		} else if (wc.boundCallees.length > 0) {
			return true;
		}
		return false;
	}

	static inline function computeHostMode(vm:SwfAvm2Runtime, wc:WholeMethodCompiled):Int {
		if (vm.host == null)
			return 0;
		if (!vm.hostIsFiltered)
			return 1;
		return hasWatchedWriteInTree(vm, wc, 0) ? 2 : 3;
	}

	static function tryWarmCustomParamGuards(vm:SwfAvm2Runtime, wc:WholeMethodCompiled, argBase:Int, nargs:Int):Bool {
		if (wc.bundlePtr == null) return false;
		var body = wc.rm.body;
		var warmedAny = false;
		var lim = nargs < wc.paramTypeCodes.length ? nargs : wc.paramTypeCodes.length;
		for (i in 0...lim) {
			if (wc.paramTypeCodes[i] == V.TYPE_CUSTOM && vm.vTags[argBase + i] == V.TAG_OBJ) {
				var raw:Dynamic = vm.vObjs[argBase + i];
				if (raw != null && Std.isOfType(raw, SwfAvm2Object)) {
					var ao:SwfAvm2Object = cast raw;
					var agk = ao.icGuardKey > 0 ? ao.icGuardKey : ao.clipGuardKey;
					if (agk > 0 && vm.matchesTypeName(ao, body.paramTypeNames[i])) {
						SwfSljitNative.bindWholeParamGuard(wc.bundlePtr, wc.methodSlot, i, agk);
						warmedAny = true;
					}
				}
			}
		}
		return warmedAny;
	}

	static function canWholeCast(vm:SwfAvm2Runtime, recv:SwfAvm2Object, plan:MixedPlan):Bool {
		if (vm.uiContext != null || vm.global.hasInstanceAccessors)
			return false;
		var gk = recv.icGuardKey > 0 ? recv.icGuardKey : recv.clipGuardKey;
		if (gk > 0 && plan.wholeCastVerifiedVmId == vm.runtimeUid && plan.wholeCastVerifiedGen == vm.globalGen
			&& plan.wholeCastVerifiedGuardKey == gk && recv.uiPeer == null) {
			if (recv.clip == null || (recv.clip == plan.wholeCastVerifiedClip && recv.clip.currentFrame == plan.wholeCastVerifiedClipFrame))
				return true;
		}
		var body = plan.method.body;
		var baseCls = plan.wholeCompiled != null ? plan.wholeCompiled.cls : null;
		for (a in plan.casts) {
			var name = body.nameLocals[a];
			if (recv.has(name) || vm.global.has(name) || vm.module.scriptForExport.exists(name))
				return false;
			var rCls = recv.classInfo;
			while (rCls != null && rCls != baseCls) {
				if (rCls.staticSlotsByName.exists(name) || rCls.staticMethods.exists(name)
					|| rCls.staticGetters.exists(name) || rCls.staticSetters.exists(name))
					return false;
				rCls = rCls.superClass;
			}
			var pkgs = body.namePackages[a];
			if (pkgs != null) for (pkg in pkgs)
				if (pkg != "" && vm.module.scriptForExport.exists(pkg + "." + name)) return false;
			if (name != "Math") {
				var cObj = vm.classObjects.get(name);
				if (cObj != null && (cObj.classInfo != null || cObj.classIndex != null || cObj.className != name))
					return false;
			}
		}
		if (gk > 0 && recv.uiPeer == null) {
			plan.wholeCastVerifiedVmId = vm.runtimeUid;
			plan.wholeCastVerifiedGen = vm.globalGen;
			plan.wholeCastVerifiedGuardKey = gk;
			plan.wholeCastVerifiedClip = recv.clip;
			plan.wholeCastVerifiedClipFrame = recv.clip != null ? recv.clip.currentFrame : -1;
		}
		return true;
	}

	static function raiseWholeTrapWithTrace(
		vm:SwfAvm2Runtime,
		wDepth:Int,
		state:HlBytes,
		shadowMeta:HlBytes,
		gcObjs:NativeArray<Dynamic>,
		sIoOff:Int,
		trapCode:Int,
		entryDepthIdx:Int
	):Void {
		var err:Dynamic = null;
		if (trapCode == 6) {
			err = vm.wholePendingErrors[wDepth];
			vm.wholePendingErrors[wDepth] = null;
		} else if (trapCode == 1) {
			err = new swf.avm2.SwfAvm2Runtime.Avm2VmTrap("instruction limit exceeded");
		} else if (trapCode == 2) {
			err = new swf.avm2.SwfAvm2Runtime.Avm2VmTrap("call depth limit exceeded");
		} else if (trapCode == 4) {
			err = new swf.avm2.SwfAvm2Runtime.Avm2ThrownBox(vm.makeError("TypeError", "Cannot access a property or method of a null object reference.", 1009));
		} else if (trapCode == 5) {
			err = new swf.avm2.SwfAvm2Runtime.Avm2ThrownBox(vm.makeError("RangeError", "The Vector index is out of range.", 1125));
		}

		// Format active shadow frames identically to `unwindFramesTo` / `executeArenaMethod` catch block!
		var fc = state.getI32(76);
		if (fc <= 0) fc = 1;
		var entryPrev = vm.wholeEntryFrames[wDepth];
		var topDepth = entryDepthIdx + fc;
		var box = Std.downcast(err, swf.avm2.SwfAvm2Runtime.Avm2ThrownBox);

		var i = fc - 1;
		while (i >= 0) {
			var uIdx = shadowMeta.getI32(i * 12);
			var mIdx = shadowMeta.getI32(i * 12 + 4);
			var pc = (i == fc - 1 && trapCode != 6) ? state.getI32(12) : shadowMeta.getI32(i * 12 + 8);
			var fDepth = entryDepthIdx + i + 1;
			if (box != null && (fDepth <= 4 || fDepth >= SwfAvm2Runtime.DEPTH_LIMIT)) {
				var loc = formatShadowLocation(vm, uIdx, mIdx, pc);
				box.tracePrefix = '$loc ' + box.tracePrefix;
			}
			gcObjs[sIoOff + 36 + i] = null;
			i--;
		}

		if (Std.isOfType(err, swf.avm2.SwfAvm2Runtime.Avm2VmTrap)) {
			if (entryPrev != null)
				throw err;
			var rootLoc = formatShadowLocation(vm, shadowMeta.getI32(0), shadowMeta.getI32(4), fc == 1 ? state.getI32(12) : shadowMeta.getI32(8));
			throw '$rootLoc ${(cast err : swf.avm2.SwfAvm2Runtime.Avm2VmTrap).message}';
		}
		if (box != null)
			throw box;
		if (topDepth > 4 && topDepth < SwfAvm2Runtime.DEPTH_LIMIT)
			throw err;
		var rLoc = formatShadowLocation(vm, shadowMeta.getI32(0), shadowMeta.getI32(4), fc == 1 ? state.getI32(12) : shadowMeta.getI32(8));
		throw '$rLoc $err';
	}

	static function formatShadowLocation(vm:SwfAvm2Runtime, unitIndex:Int, methodIndex:Int, pc:Int):String {
		var method = vm.module.methodName(unitIndex, methodIndex);
		var fBody = vm.module.getDecodedBody(unitIndex, methodIndex);
		if (fBody != null && pc >= 0 && pc < fBody.opCount) {
			var off = fBody.offsets[pc];
			var op = fBody.tape[pc << 2];
			var opFlag = fBody.tape[(pc << 2) + 3];
			var opStr = op < 0 ? "decode" : Op.legacyName(op, opFlag);
			return '$method offset=$off op=$opStr';
		}
		return '$method offset=0 op=decode';
	}

	/* =========================================================================
	 * Haxe Slow-Path Bridge & C Inline-Cache Populator (`wholeSlowCallback`)
	 * ========================================================================= */

	public static function slowCallback(vm:SwfAvm2Runtime, op:Int, methodId:Int, siteIdx:Int, extra:Int):Int {
		var wDepth = vm.wholeActiveDepth - 1;
		if (wDepth < 0) return 4;
		var state = vm.wholeVmStates[wDepth];
		var shadowMeta = vm.wholeShadowMetas[wDepth];
		var gcObjs = vm.wholeGcObjs;
		var sIoOff = 24576 + (wDepth * 128);
		var bUid = methodId >>> 12;
		var mSlot = methodId & 0xFFF;
		var group = (bUid > 0 && bUid < bundleGroups.length) ? bundleGroups[bUid] : vm.wholeActiveGroups[wDepth];
		var wc = (group != null && mSlot >= 0 && mSlot < group.length) ? group[mSlot] : null;
		if (wc == null) return 4;

		#if avm2_jit_stats wc.plan.callbacks++; #end

		// 1. Sync gas from C -> VM before running any Haxe / nested AVM2 execution!
		var curGas = state.getI32(0);
		var lastSynced = vm.wholeLastSyncedGas[wDepth];
		if (lastSynced > curGas)
			vm.totalInstructionsExecuted += (lastSynced - curGas);
		vm.remaining = curGas;
		vm.wholeLastSyncedGas[wDepth] = curGas;

		var outDirty = state.getI32(32);
		if (outDirty > vm.dirtyCounter)
			vm.dirtyCounter = outDirty;
		if (state.getI32(40) != 0)
			vm.refMutatedSinceGc = true;

		// 2. Snapshot input arguments immediately into local Haxe variables (re-entrancy safe!)
		var inTag1 = state.getI32(48);
		var inTag2 = state.getI32(52);
		var inNum1 = state.getF64(56);
		var inNum2 = state.getF64(64);
		var inObj1:Dynamic = gcObjs[sIoOff + 1];
		var inObj2:Dynamic = gcObjs[sIoOff + 2];
		gcObjs[sIoOff + 1] = null;
		gcObjs[sIoOff + 2] = null;

		var fc = state.getI32(76);
		if (fc <= 0) fc = 1;

		// 3. Materialize lightweight shadow ArenaFrame chain onto `vm.current` for exact scope/unit/depth context!
		var savedPrev = vm.wholeEntryFrames[wDepth];
		var baseDepth = savedPrev == null ? 0 : savedPrev.depth;
		var baseSp = savedPrev == null ? vm.wholeEntryArgEnds[wDepth] : (savedPrev.sp > vm.wholeEntryArgEnds[wDepth] ? savedPrev.sp : vm.wholeEntryArgEnds[wDepth]);
		vm.ensureArenaCapacity(baseSp + 64);

		var prevF = savedPrev;
		var savedScopeTop = vm.scopeTop;
		for (i in 0...fc) {
			var f = vm.framePool[baseDepth + i];
			var fRecv:SwfAvm2Object = cast gcObjs[sIoOff + 36 + i];
			var fUnit = shadowMeta.getI32(i * 12);
			var fMeth = shadowMeta.getI32(i * 12 + 4);
			var fPc = shadowMeta.getI32(i * 12 + 8);
			f.reset(fRecv, prevF, fUnit, fMeth, baseSp, 1, baseSp + 1, vm.scopeTop, null, fRecv != null ? fRecv.classInfo : null);
			f.curPc = fPc;
			f.sp = baseSp + 1;
			prevF = f;
		}
		vm.current = prevF;
		var activeRecv = prevF.receiver;

		var outTag = V.TAG_UNDEFINED;
		var outNum = 0.0;
		var outObj:Dynamic = null;

		try {
			switch (op) {
				case WSLOW_PROP_GET: {
					var site = wc.sites[siteIdx];
					var handledRec = false;
					if (inTag1 == V.TAG_OBJ && Std.isOfType(inObj1, SwfAvm2Record)) {
						var rec:SwfAvm2Record = cast inObj1;
						if (rec.canUseShapeFastPath()) {
							var rSlot = rec.shape.getSlot(site.propName);
							if (rSlot >= 0) {
								outTag = rec.getShapeTag(rSlot);
								outNum = rec.getShapeNum(rSlot);
								outObj = outTag == V.TAG_OBJ ? rec.getShapeObj(rSlot) : null;
								handledRec = true;
							}
						}
					}
					if (!handledRec) {
						var boxedTarget = SwfAvm2Runtime.boxFromValues(inTag1, inNum1, inObj1);
						var val = vm.getPropertyWithPackages(boxedTarget, site.propName, site.packages);
						unboxDynamic(val, vm, baseSp);
						outTag = vm.vTags[baseSp];
						outNum = vm.vNums[baseSp];
						outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
					}
					tryBindPropReadIc(vm, wc, siteIdx, site, inTag1, inObj1, null);
				}

				case WSLOW_PROP_SET: {
					var site = wc.sites[siteIdx];
					if (inTag1 == V.TAG_OBJ && Std.isOfType(inObj1, SwfAvm2Record) && (cast inObj1 : SwfAvm2Record).canUseShapeFastPath() && site.propName != "__proto__") {
						var rec:SwfAvm2Record = cast inObj1;
						if (inTag2 == V.TAG_OBJ) vm.refMutatedSinceGc = true;
						rec.setShapePropUnboxed(site.propName, inTag2, inNum2, inTag2 == V.TAG_OBJ ? inObj2 : null);
						rec.dirtyGen = ++vm.dirtyCounter;
					} else {
						var boxedTarget = SwfAvm2Runtime.boxFromValues(inTag1, inNum1, inObj1);
						var boxedVal = SwfAvm2Runtime.boxFromValues(inTag2, inNum2, inObj2);
						vm.setProperty(boxedTarget, site.propName, boxedVal);
					}
					tryBindPropWriteIc(vm, wc, siteIdx, site, inTag1, inObj1, null);
				}

				case WSLOW_LATE_GET: {
					var site = wc.sites[siteIdx];
					vm.vTags[baseSp] = inTag1; vm.vNums[baseSp] = inNum1; vm.vObjs[baseSp] = inTag1 == V.TAG_OBJ ? inObj1 : null;
					vm.vTags[baseSp + 1] = inTag2; vm.vNums[baseSp + 1] = inNum2; vm.vObjs[baseSp + 1] = inTag2 == V.TAG_OBJ ? inObj2 : null;
					if (!SwfAvm2ArenaOps.tryReadLate(vm, baseSp + 2)) {
						var kStr = vm.stringAt(baseSp + 1);
						var val = vm.getPropertyWithPackages(vm.boxAt(baseSp), kStr, site.packages);
						vm.writeBoxedAt(baseSp, val);
					}
					if (inTag2 == V.TAG_OBJ && Std.isOfType(inObj2, String))
						tryBindPropReadIc(vm, wc, siteIdx, site, inTag1, inObj1, cast inObj2);
					outTag = vm.vTags[baseSp];
					outNum = vm.vNums[baseSp];
					outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
				}

				case WSLOW_LATE_SET: {
					var site = wc.sites[siteIdx];
					var inTag3 = state.getI32(80);
					var inNum3 = state.getF64(88);
					var inObj3:Dynamic = gcObjs[sIoOff + 3];
					gcObjs[sIoOff + 3] = null;
					vm.vTags[baseSp] = inTag1; vm.vNums[baseSp] = inNum1; vm.vObjs[baseSp] = inTag1 == V.TAG_OBJ ? inObj1 : null;
					vm.vTags[baseSp + 1] = inTag2; vm.vNums[baseSp + 1] = inNum2; vm.vObjs[baseSp + 1] = inTag2 == V.TAG_OBJ ? inObj2 : null;
					vm.vTags[baseSp + 2] = inTag3; vm.vNums[baseSp + 2] = inNum3; vm.vObjs[baseSp + 2] = inTag3 == V.TAG_OBJ ? inObj3 : null;
					if (!SwfAvm2ArenaOps.tryWriteLate(vm, baseSp + 3)) {
						var kStr = vm.stringAt(baseSp + 1);
						vm.setProperty(vm.boxAt(baseSp), kStr, vm.boxAt(baseSp + 2));
					}
					if (inTag2 == V.TAG_OBJ && Std.isOfType(inObj2, String))
						tryBindPropWriteIc(vm, wc, siteIdx, site, inTag1, inObj1, cast inObj2);
				}

				case WSLOW_LEX_GET: {
					var site = wc.sites[siteIdx];
					var pushedScope = false;
					if (activeRecv != null) {
						vm.ensureScopeCapacity(vm.scopeTop + 2);
						vm.sVals[vm.scopeTop] = activeRecv;
						vm.sWith[vm.scopeTop++] = 0;
						pushedScope = true;
					}
					var val:Dynamic;
					if ((site.flags & 16) != 0) {
						var holder = vm.findScopeHolder(prevF, site.propName, site.packages, (site.flags & 32) != 0);
						if (pushedScope) {
							vm.scopeTop--;
							vm.sVals[vm.scopeTop] = null;
							pushedScope = false;
						}
						val = vm.scopeReference(holder, site.propName, site.packages);
					} else {
						var nk = wc.rm.body.namePool[site.namePoolIdx];
						val = vm.resolveLex(prevF, nk, extra != 0);
						if (pushedScope) {
							vm.scopeTop--;
							vm.sVals[vm.scopeTop] = null;
							pushedScope = false;
						}
						if (activeRecv != null && activeRecv != vm.global)
							tryBindLexReadIc(vm, wc, siteIdx, site, activeRecv);
					}
					unboxDynamic(val, vm, baseSp);
					outTag = vm.vTags[baseSp];
					outNum = vm.vNums[baseSp];
					outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
				}

				case WSLOW_CALL_PROP: {
					var site = wc.sites[siteIdx];
					var argc = state.getI32(72);
					var aTagsPtr = state; // bytes 128..255
					var aNumsPtr = state; // bytes 256..480
					vm.ensureArenaCapacity(baseSp + argc + 8);
					for (i in 0...argc) {
						var at = aTagsPtr.getI32(128 + (i << 2));
						var an = aNumsPtr.getF64(256 + (i << 3));
						var ao:Dynamic = gcObjs[sIoOff + 3 + i];
						gcObjs[sIoOff + 3 + i] = null;
						vm.vTags[baseSp + 1 + i] = at;
						vm.vNums[baseSp + 1 + i] = an;
						vm.vObjs[baseSp + 1 + i] = at == V.TAG_OBJ ? ao : null;
					}
					vm.vTags[baseSp] = inTag1;
					vm.vNums[baseSp] = inNum1;
					vm.vObjs[baseSp] = inTag1 == V.TAG_OBJ ? inObj1 : null;
					prevF.sp = baseSp + 1 + argc;

					var wantRet = (site.flags & 1) != 0;
					var isLex = (site.flags & 4) != 0;

					if (extra == SITE_CALL_SUPER) {
						var sRecv = SwfAvm2Runtime.asObject(vm.boxAt(baseSp)) ?? activeRecv;
						var parent = wc.cls != null ? wc.cls.superClass : null;
						var handledSuper = false;
						while (parent != null) {
							var mTrait = parent.methods.get(site.propName);
							if (mTrait != null) {
								vm.executeArenaMethod(sRecv, mTrait.unitIndex, mTrait.methodIndex, baseSp + 1, argc, null, parent, true);
								if (wantRet) {
									outTag = vm.retTag;
									outNum = vm.retNum;
									outObj = outTag == V.TAG_OBJ ? vm.retObj : null;
								}
								handledSuper = true;
								break;
							}
							parent = parent.superClass;
						}
						if (!handledSuper) {
							var nat = vm.nativeMethod(sRecv, site.propName);
							var vRes = nat == null ? null : vm.invokeValue(nat, vm.popBoxedArgs(baseSp + 1, argc));
							if (wantRet) {
								unboxDynamic(vRes, vm, baseSp);
								outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
							}
						}
					} else if (extra == SITE_CONSTRUCT_PROP) {
						var nkC = wc.rm.body.namePool[site.namePoolIdx];
						var holderBox:Dynamic;
						if (isLex) {
							var pushedC = false;
							if (activeRecv != null) {
								vm.ensureScopeCapacity(vm.scopeTop + 2);
								vm.sVals[vm.scopeTop] = activeRecv;
								vm.sWith[vm.scopeTop++] = 0;
								pushedC = true;
							}
							var hC = vm.findScopeHolder(prevF, site.propName, site.packages, true);
							if (pushedC) {
								vm.scopeTop--;
								vm.sVals[vm.scopeTop] = null;
							}
							holderBox = vm.scopeReference(hC, site.propName, site.packages);
						} else {
							holderBox = vm.boxAt(baseSp);
						}
						var cArgs = vm.popBoxedArgs(baseSp + 1, argc);
						var ctor = vm.propertyConstructor(holderBox, nkC, site.propName, site.packages);
						var inst = vm.constructValue(ctor, cArgs);
						unboxDynamic(inst, vm, baseSp);
						outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
					} else {
						execAndBindCallProp(vm, wc, siteIdx, site, baseSp, argc, wantRet, isLex, activeRecv);
						if (wantRet) {
							outTag = vm.vTags[baseSp];
							outNum = vm.vNums[baseSp];
							outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
						}
					}
				}

				case WSLOW_COERCE: {
					vm.vTags[baseSp] = inTag1; vm.vNums[baseSp] = inNum1; vm.vObjs[baseSp] = inTag1 == V.TAG_OBJ ? inObj1 : null;
					switch (extra) {
						case 1: // TO_INT32
							outTag = V.TAG_INT;
							outNum = (vm.intAt(baseSp) : Float);
						case 2: // TO_UINT32
							outTag = V.TAG_FLOAT;
							outNum = SwfAvm2Builtins.toUInt(vm.boxAt(baseSp));
						case 3: // TO_NUMBER
							outTag = V.TAG_FLOAT;
							outNum = vm.numAt(baseSp);
						case 4: // COERCE_S
							if (inTag1 == V.TAG_NULL || inTag1 == V.TAG_UNDEFINED || inTag1 == V.TAG_UNSET) {
								outTag = V.TAG_NULL;
							} else {
								outTag = V.TAG_OBJ;
								outObj = vm.stringAt(baseSp);
							}
						case 5: // CONVERT_S
							outTag = V.TAG_OBJ;
							outObj = vm.stringAt(baseSp);
						case 6: // IS_TYPE
							var site = wc.sites[siteIdx];
							outTag = V.TAG_BOOL;
							outNum = vm.matchesTypeName(vm.boxAt(baseSp), site.propName) ? 1.0 : 0.0;
						case 7: // AS_TYPE
							var site = wc.sites[siteIdx];
							var boxed = vm.boxAt(baseSp);
							if (vm.matchesTypeName(boxed, site.propName)) {
								unboxDynamic(boxed, vm, baseSp);
								outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
							} else {
								outTag = V.TAG_NULL;
							}
						case 8: // COERCE_TYPE
							var site = wc.sites[siteIdx];
							var coerced = vm.coerceToTypeName(vm.boxAt(baseSp), site.propName);
							unboxDynamic(coerced, vm, baseSp);
							outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
						default:
					}
				}

				case WSLOW_DYN_OP: {
					vm.vTags[baseSp] = inTag1; vm.vNums[baseSp] = inNum1; vm.vObjs[baseSp] = inTag1 == V.TAG_OBJ ? inObj1 : null;
					vm.vTags[baseSp + 1] = inTag2; vm.vNums[baseSp + 1] = inNum2; vm.vObjs[baseSp + 1] = inTag2 == V.TAG_OBJ ? inObj2 : null;
					switch (extra) {
						case 1: // ADD
							var res = vm.addDynamicObjects(vm.boxAt(baseSp), vm.boxAt(baseSp + 1));
							unboxDynamic(res, vm, baseSp);
							outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
						case 2: // LOOSE_EQ
							outTag = V.TAG_BOOL;
							outNum = SwfAvm2Runtime.looseEquals(vm.boxAt(baseSp), vm.boxAt(baseSp + 1)) ? 1.0 : 0.0;
						default: // CMP_LT (3), CMP_LTE (4), CMP_GT (5), CMP_GTE (6)
							var la = vm.toPrimitiveValue(vm.boxAt(baseSp));
							var rb = vm.toPrimitiveValue(vm.boxAt(baseSp + 1));
							var cmpRes:Float;
							if (Std.isOfType(la, String) && Std.isOfType(rb, String)) {
								var c = Reflect.compare((cast la : String), (cast rb : String));
								cmpRes = switch (extra) {
									case 3: c < 0 ? 1.0 : 0.0;
									case 4: c <= 0 ? 1.0 : 0.0;
									case 5: c > 0 ? 1.0 : 0.0;
									default: c >= 0 ? 1.0 : 0.0;
								};
							} else {
								var fnA = SwfAvm2Builtins.toNumber(la);
								var fnB = SwfAvm2Builtins.toNumber(rb);
								if (Math.isNaN(fnA) || Math.isNaN(fnB)) {
									cmpRes = -1.0;
								} else {
									cmpRes = switch (extra) {
										case 3: fnA < fnB ? 1.0 : 0.0;
										case 4: fnA <= fnB ? 1.0 : 0.0;
										case 5: fnA > fnB ? 1.0 : 0.0;
										default: fnA >= fnB ? 1.0 : 0.0;
									};
								}
							}
							outTag = V.TAG_FLOAT;
							outNum = cmpRes;
					}
				}

				case WSLOW_NEW_ARR_OR_OBJ: {
					var argc = state.getI32(72);
					if (extra == 0) {
						var allInts = true;
						for (i in 0...argc) {
							if (state.getI32(128 + (i << 2)) != V.TAG_INT) {
								allInts = false;
								break;
							}
						}
						var arr:Array<Dynamic>;
						if (allInts) {
							arr = SwfAvm2Array.allocDenseInts(argc);
							var dense = SwfAvm2Array.asDenseI32(arr);
							if (dense != null) {
								for (i in 0...argc) {
									SwfAvm2Array.setFast(dense, i, Std.int(state.getF64(256 + (i << 3))));
									gcObjs[sIoOff + 3 + i] = null;
								}
							}
						} else {
							arr = [];
							arr.resize(argc);
							for (i in 0...argc) {
								var at = state.getI32(128 + (i << 2));
								var an = state.getF64(256 + (i << 3));
								var ao:Dynamic = gcObjs[sIoOff + 3 + i];
								gcObjs[sIoOff + 3 + i] = null;
								if (at == V.TAG_OBJ) vm.refMutatedSinceGc = true;
								arr[i] = SwfAvm2Runtime.boxFromValues(at, an, ao);
							}
						}
						outTag = V.TAG_OBJ;
						outObj = arr;
					} else {
						var sh:SwfAvm2Shape = cast wc.objConsts[siteIdx];
						var rec = new SwfAvm2Record();
						rec.shape = sh;
						rec.ensureShapeCapacity(argc);
						for (i in 0...argc) {
							var at = state.getI32(128 + (i << 2));
							var an = state.getF64(256 + (i << 3));
							var ao:Dynamic = gcObjs[sIoOff + 3 + i];
							gcObjs[sIoOff + 3 + i] = null;
							if (at == V.TAG_OBJ) vm.refMutatedSinceGc = true;
							rec.setShapeSlotUnboxed(i, at, an, ao);
						}
						outTag = V.TAG_OBJ;
						outObj = rec;
					}
				}

				case WSLOW_THIS_SLOT: {
					var slotId = siteIdx;
					if (extra == 0) {
						var stTrait = activeRecv != null && activeRecv.classInfo != null ? activeRecv.classInfo.slotsById.get(slotId) : null;
						var val:Dynamic = stTrait != null ? vm.getProperty(activeRecv, stTrait.name) : (activeRecv != null ? activeRecv.getSlot(slotId) : SwfAvm2Undefined.VALUE);
						unboxDynamic(val, vm, baseSp);
						outTag = vm.vTags[baseSp]; outNum = vm.vNums[baseSp]; outObj = outTag == V.TAG_OBJ ? vm.vObjs[baseSp] : null;
					} else if (activeRecv != null) {
						activeRecv.setSlotUnboxed(slotId, inTag1, inNum1, inObj1);
						if (vm.host != null && activeRecv.classInfo != null) {
							var stTrait = activeRecv.classInfo.slotsById.get(slotId);
							if (stTrait != null && (activeRecv.clip == vm.host.library || vm.host.isWatchedSlotProperty(stTrait.name)))
								vm.host.propertySet(activeRecv, stTrait.name, activeRecv.getSlot(slotId));
						}
					}
				}

				default:
			}
		} catch (e:Dynamic) {
			for (si in savedScopeTop...vm.scopeTop) {
				vm.sVals[si] = null;
				vm.sWith[si] = 0;
			}
			vm.scopeTop = savedScopeTop;
			// Unwind any inner interpreter sub-frames created below `prevF`, then restore `savedPrev`
			if (vm.current != prevF)
				vm.unwindFramesTo(prevF, savedScopeTop, e);
			vm.current = savedPrev;

			vm.wholePendingErrors[wDepth] = e;
			vm.wholeLastSyncedGas[wDepth] = vm.remaining;
			state.setI32(0, vm.remaining);
			state.setI32(32, vm.dirtyCounter);
		state.setI32(36, wDepth);
		state.setI32(96, vm.runtimeUid);
		state.setI32(100, vm.globalGen);
			state.setI32(40, vm.refMutatedSinceGc ? 1 : 0);
			return 6;
		}

		for (si in savedScopeTop...vm.scopeTop) {
			vm.sVals[si] = null;
			vm.sWith[si] = 0;
		}
		vm.scopeTop = savedScopeTop;
		vm.current = savedPrev;

		// Write outputs back to `state` & `sIo` AFTER any nested re-entrant calls have completed!
		state.setI32(0, vm.remaining);
		vm.wholeLastSyncedGas[wDepth] = vm.remaining;
		state.setI32(28, computeHostMode(vm, wc));
		state.setI32(32, vm.dirtyCounter);
		state.setI32(36, wDepth);
		state.setI32(96, vm.runtimeUid);
		state.setI32(100, vm.globalGen);
		state.setI32(40, vm.refMutatedSinceGc ? 1 : 0);
		state.setI32(48, outTag);
		state.setF64(56, outNum);
		gcObjs[sIoOff] = outTag == V.TAG_OBJ ? outObj : null;
		return 0;
	}

	static inline function unboxDynamic(val:Dynamic, vm:SwfAvm2Runtime, dst:Int):Void {
		vm.writeBoxedAt(dst, val);
	}

	static function tryBindPropReadIc(
		vm:SwfAvm2Runtime,
		wc:WholeMethodCompiled,
		siteIdx:Int,
		site:WholeSiteInfo,
		rTag:Int,
		rObj:Dynamic,
		lateKey:Null<String>
	):Void {
		if (rTag != V.TAG_OBJ || rObj == null || wc.bundlePtr == null) return;
		var propName = lateKey != null ? lateKey : site.propName;
		if (Std.isOfType(rObj, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast rObj;
			var gk = obj.icGuardKey > 0 ? obj.icGuardKey : obj.clipGuardKey;
			if (gk <= 0 || obj.isStaticContainer) return;
			var cls = obj.classInfo;
			if (cls != null && cls.getters.exists(propName)) return;
			if (cls != null && cls.slotsByName.exists(propName)) {
				var st = cls.slotsByName.get(propName);
				var flags = obj.clip != null ? 1 : 0; // bit0 = check null child fallback on clip
				SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_FIXED_SLOT, st.typeCode, 0, st.slotId, flags, lateKey);
				return;
			}
			if (cls != null && cls.methods.exists(propName)) return; // reading bound method closure
			if (obj.shape.shapeId > 0) {
				var dSlot = obj.shape.getSlot(propName);
				if (dSlot >= 0 && (obj.clip == null || (SwfAvm2DisplayOps.classifyClipReadProp(propName) == 0 && !obj.clip.hasNamedDisplay(propName)))) {
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_DYN_SHAPE, 0, 0, dSlot, 0, lateKey);
					return;
				}
			}
			if (lateKey == null && obj.clip != null && site.clipReadCode >= 1 && site.clipReadCode <= 9) {
				SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_CLIP_PROP, 0, 0, site.clipReadCode, 0, null);
				return;
			}
		} else if (Std.isOfType(rObj, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast rObj;
			if (rec.canUseShapeFastPath() && rec.shape.shapeId > 0) {
				var rSlot = rec.shape.getSlot(propName);
				if (rSlot >= 0) {
					var wayKind = rSlot < 4 ? WAY_REC_INLINE : WAY_REC_EXT;
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, 0x60000000 | rec.shape.shapeId, wayKind, 0, 0, rSlot, 0, lateKey);
					return;
				}
			}
			if (lateKey == null && (rec.geomKind == SwfAvm2Record.GEOM_POINT || rec.geomKind == SwfAvm2Record.GEOM_RECT)) {
				var gCode = switch (propName) {
					case "x": 1;
					case "y": 2;
					case "width" if (rec.geomKind == SwfAvm2Record.GEOM_RECT): 3;
					case "height" if (rec.geomKind == SwfAvm2Record.GEOM_RECT): 4;
					default: 0;
				};
				if (gCode != 0)
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, 0x68000000 | rec.geomKind, WAY_GEOM_PROP, 0, 0, gCode, 0, null);
			}
		}
	}

	static function tryBindLexReadIc(
		vm:SwfAvm2Runtime,
		wc:WholeMethodCompiled,
		siteIdx:Int,
		site:WholeSiteInfo,
		recv:SwfAvm2Object
	):Void {
		var gk = recv.icGuardKey > 0 ? recv.icGuardKey : recv.clipGuardKey;
		if (gk <= 0 || recv.isStaticContainer || wc.bundlePtr == null) return;
		var propName = site.propName;
		var cls = recv.classInfo;
		if (cls != null && cls.getters.exists(propName)) return;
		if (cls != null && cls.slotsByName.exists(propName)) {
			var st = cls.slotsByName.get(propName);
			var flags = recv.clip != null ? 1 : 0;
			SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_FIXED_SLOT, st.typeCode, 0, st.slotId, flags, null);
			return;
		}
		if (cls != null && (cls.methods.exists(propName) || cls.staticSlotsByName.exists(propName) || cls.staticGetters.exists(propName) || cls.staticMethods.exists(propName)))
			return;
		if (recv.clip != null && site.clipReadCode >= 1 && site.clipReadCode <= 9) {
			SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_CLIP_PROP, 0, 0, site.clipReadCode, 0, null);
		}
	}

	static function tryBindPropWriteIc(
		vm:SwfAvm2Runtime,
		wc:WholeMethodCompiled,
		siteIdx:Int,
		site:WholeSiteInfo,
		rTag:Int,
		rObj:Dynamic,
		lateKey:Null<String>
	):Void {
		if (rTag != V.TAG_OBJ || rObj == null || wc.bundlePtr == null) return;
		var propName = lateKey != null ? lateKey : site.propName;
		var unwatched = vm.host == null || !vm.host.isWatchedSlotProperty(propName);
		var hostFlag = unwatched ? 2 : 0; // bit1 = allowWithHost

		if (Std.isOfType(rObj, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast rObj;
			var gk = obj.icGuardKey > 0 ? obj.icGuardKey : obj.clipGuardKey;
			if (gk <= 0 || obj.isStaticContainer) return;
			if (vm.host != null && (obj.clip == vm.host.library || (obj.clip != null && !vm.hostIsFiltered) || !unwatched))
				return;

			var cls = obj.classInfo;
			if (cls != null && cls.setters.exists(propName)) return;
			if (cls != null && cls.slotsByName.exists(propName)) {
				var st = cls.slotsByName.get(propName);
				var expVt = 0;
				if (st.typeCode == V.TYPE_CUSTOM && st.typeName != null) {
					var tCls = vm.module.classesByName.get(st.typeName);
					if (tCls != null && tCls.isFinal) expVt = tCls.vtableId;
				}
				SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_FIXED_SLOT, st.typeCode, expVt, st.slotId, 0, lateKey);
				return;
			}
			if (cls != null && (cls.getters.exists(propName) || cls.methods.exists(propName))) return;
			if (lateKey == null && obj.clip != null && site.clipWriteCode >= 1 && site.clipWriteCode <= 7) {
				SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_CLIP_PROP, 0, 0, site.clipWriteCode, 0, null);
				return;
			}
			if ((obj.clip != null || obj.uiPeer == null) && obj.shape.shapeId > 0
				&& (obj.clip == null || (SwfAvm2DisplayOps.classifyClipWriteProp(propName) == 0 && propName != "blendMode" && propName != "filters"))) {
				var dSlot = obj.shape.getSlot(propName);
				if (dSlot >= 0) {
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, WAY_DYN_SHAPE, 0, 0, dSlot, 0, lateKey);
					return;
				}
			}
		} else if (Std.isOfType(rObj, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast rObj;
			if (rec.canUseShapeFastPath() && rec.shape.shapeId > 0) {
				var rSlot = rec.shape.getSlot(propName);
				if (rSlot >= 0 && rSlot < 4) {
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, 0x60000000 | rec.shape.shapeId, WAY_REC_INLINE, 0, 0, rSlot, 2, lateKey);
					return;
				}
			}
			if (lateKey == null && (rec.geomKind == SwfAvm2Record.GEOM_POINT || rec.geomKind == SwfAvm2Record.GEOM_RECT)) {
				var gCode = switch (propName) {
					case "x": 1;
					case "y": 2;
					case "width" if (rec.geomKind == SwfAvm2Record.GEOM_RECT): 3;
					case "height" if (rec.geomKind == SwfAvm2Record.GEOM_RECT): 4;
					default: 0;
				};
				if (gCode != 0)
					SwfSljitNative.bindWholePropWay(wc.bundlePtr, wc.methodSlot, siteIdx, 0x68000000 | rec.geomKind, WAY_GEOM_PROP, 0, 0, gCode, 2, null);
			}
		}
	}

	static function execAndBindCallProp(
		vm:SwfAvm2Runtime,
		wc:WholeMethodCompiled,
		siteIdx:Int,
		site:WholeSiteInfo,
		dst:Int,
		argc:Int,
		wantRet:Bool,
		isLex:Bool,
		activeRecv:SwfAvm2Object
	):Void {
		var name = site.propName;
		var qualKey:Null<String> = (site.namePoolIdx >= 0 && site.namePoolIdx < wc.rm.body.namePool.length)
			? switch (wc.rm.body.namePool[site.namePoolIdx]) { case RQName(_, pkg, q) if (pkg != ""): q; default: null; } : null;
		if (isLex) {
			if (activeRecv != null && activeRecv != vm.global && !activeRecv.isStaticContainer && !activeRecv.hasInstanceAccessors && activeRecv.nameSlots == null) {
				var cls = activeRecv.classInfo;
				var mKey = (qualKey != null && cls != null && cls.methods.exists(qualKey)) ? qualKey : name;
				var hasDynOverride = activeRecv.hasDynProp(name);
				if (!hasDynOverride && cls != null && !cls.getters.exists(mKey) && !cls.getters.exists(name) && cls.methods.exists(mKey)
					&& !(activeRecv.clip != null && @:privateAccess activeRecv.isDeferredHostMethod(name))) {
					var trait = cls.methods.get(mKey);
					tryBindTargetMethodToCallIc(vm, wc, siteIdx, activeRecv, cls, trait.unitIndex, trait.methodIndex);
					vm.executeArenaMethod(activeRecv, trait.unitIndex, trait.methodIndex, dst + 1, argc, null, null, true);
					if (wantRet) {
						vm.vTags[dst] = vm.retTag; vm.vNums[dst] = vm.retNum; vm.vObjs[dst] = vm.retTag == V.TAG_OBJ ? vm.retObj : null;
					}
					return;
				}
			}
			var nk = wc.rm.body.namePool[site.namePoolIdx];
			var pushedL = false;
			if (activeRecv != null) {
				vm.ensureScopeCapacity(vm.scopeTop + 2);
				vm.sVals[vm.scopeTop] = activeRecv;
				vm.sWith[vm.scopeTop++] = 0;
				pushedL = true;
			}
			var lexFn = vm.resolveLex(vm.current, nk, true);
			if (pushedL) {
				vm.scopeTop--;
				vm.sVals[vm.scopeTop] = null;
			}
			var args = vm.popBoxedArgs(dst + 1, argc);
			var res = vm.invokeValue(lexFn, args);
			if (wantRet) vm.writeBoxedAt(dst, res);
			return;
		}

		if (vm.vTags[dst] == V.TAG_OBJ) {
			var raw:Dynamic = vm.vObjs[dst];
			if (Std.isOfType(raw, SwfAvm2Object)) {
				var obj:SwfAvm2Object = cast raw;
				if (!obj.disposed && !obj.isStaticContainer && !obj.hasInstanceAccessors && obj.nameSlots == null) {
					var cls = obj.classInfo;
					var mKey = (qualKey != null && cls != null && cls.methods.exists(qualKey)) ? qualKey : name;
					if (!obj.hasDynProp(name) && cls != null && !cls.getters.exists(mKey) && !cls.getters.exists(name) && cls.methods.exists(mKey)
						&& !(obj.clip != null && @:privateAccess obj.isDeferredHostMethod(name))) {
						var trait = cls.methods.get(mKey);
						tryBindTargetMethodToCallIc(vm, wc, siteIdx, obj, cls, trait.unitIndex, trait.methodIndex);
						vm.executeArenaMethod(obj, trait.unitIndex, trait.methodIndex, dst + 1, argc, null, null, true);
						if (wantRet) {
							vm.vTags[dst] = vm.retTag; vm.vNums[dst] = vm.retNum; vm.vObjs[dst] = vm.retTag == V.TAG_OBJ ? vm.retObj : null;
						}
						return;
					}
				}
			}
		}

		var receiver = vm.boxAt(dst);
		if (argc == 1 && (name == "int" || name == "Number" || name == "uint" || name == "Boolean")
			&& vm.tryGlobalCast(receiver, name, dst, wantRet))
			return;
		var propVal = vm.getPropertyWithPackages(receiver, name, site.packages);
		if (argc == 1 && Std.isOfType(propVal, SwfAvm2Class)) {
			var type:SwfAvm2Class = cast propVal;
			if (type.runtime == vm && type.classInfo == null && (type.className == "int" || type.className == "Number"
				|| type.className == "Boolean" || type.className == "uint")
				&& vm.tryExecClassCastFromArena(type, dst + 1, dst, wantRet))
				return;
		}
		var fn = Std.downcast(propVal, SwfAvm2Function);
		if (fn != null && fn.runtime == vm && fn.owner != null && fn.methodIndex != null && @:privateAccess fn.nativeCall == null) {
			vm.executeArenaMethod(fn.owner, fn.unitIndex, fn.methodIndex, dst + 1, argc, fn.capturedScopes, null, true);
			if (wantRet) {
				vm.vTags[dst] = vm.retTag; vm.vNums[dst] = vm.retNum; vm.vObjs[dst] = vm.retTag == V.TAG_OBJ ? vm.retObj : null;
			}
			return;
		}
		var result = vm.callResolvedProperty(receiver, name, propVal, vm.popBoxedArgs(dst + 1, argc));
		if (wantRet)
			vm.writeBoxedAt(dst, result);
	}

	static function tryBindTargetMethodToCallIc(
		vm:SwfAvm2Runtime,
		wc:WholeMethodCompiled,
		siteIdx:Int,
		targetObj:SwfAvm2Object,
		targetCls:AbcClassInfo,
		tUnit:Int,
		tMethod:Int
	):Void {
		if (!vm.jitEnabled || wc.bundlePtr == null) return;
		var gk = targetObj.icGuardKey > 0 ? targetObj.icGuardKey : targetObj.clipGuardKey;
		if (gk <= 0) return;
		var tBody = vm.module.getDecodedBody(tUnit, tMethod);
		if (tBody == null) return;

		// 1. Prefer pure Typed SLJIT leaf bundle when receiver is pure sealed non-clip (`icGuardKey == vtableId`)
		if (targetObj.clip == null && targetObj.icGuardKey == targetCls.vtableId) {
			if (!targetCls.jitCompiled && (vm.host == null || (!targetCls.isSubtypeOf("flash.display.DisplayObject") && targetCls.totalTraitMethodCount() <= 16)))
				SwfAbcToHlJit.compileClass(vm.module, targetCls);
			var tJit = targetCls.jitModule;
			if (tJit != null && tJit.isSljitNative && tJit.sljitHandle != null && !tJit.usesDomainMemory) {
				var jid = tJit.getJitSlot(tBody.globalBodyId);
				if (jid >= 0) {
					var rm = tJit.methods[jid];
					if (!rm.hasVecOps && !rm.hasHostOps && (vm.host == null || !rm.writesAnySlot || vm.host.library != null)) {
						if (rm.writesAnySlot) {
							for (st in targetCls.slotsByName)
								wc.addWrittenProp(st.name);
						}
						SwfSljitNative.bindWholeCallWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, tJit.sljitHandle, jid, 0, 0, 0);
						return;
					}
				}
			}
		}

		// 2. Bind Whole-Method Native SLJIT target (`isWhole = 1`) — works on MovieClip, dynamic class, AND sealed class!
		if (SwfAbcToHlJit.enableMixedJit && SwfMixedJit.enableRegions) {
			if (!targetCls.mixedCompiled && vm.host == null && targetObj.clip == null && targetCls.totalTraitMethodCount() <= 64)
				SwfAbcToHlJit.compileClassMixed(vm.module, targetCls);
			var tPlan:Null<MixedPlan> = null;
			var mJit = targetCls.mixedJitModule;
			if (mJit != null) {
				var mSlot = mJit.bundle.getJitSlot(tBody.globalBodyId);
				if (mSlot >= 0) tPlan = mJit.plans[mSlot];
			}
			if (tPlan == null) {
				if (tBody.lazyWholePlan != null)
					tPlan = cast tBody.lazyWholePlan;
				else if (vm.host == null || ++tBody.mixedHeat >= 24)
					tPlan = SwfMixedJit.getOrCompileLazyWhole(vm.module, targetCls, tBody);
			}
			if (tPlan != null) {
				var twc = tPlan.wholeCompiled;
				if (twc != null && twc.bundlePtr != null) {
					if (tPlan.casts.length == 0) {
						wc.addBoundCallee(twc);
						SwfSljitNative.bindWholeCallWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, twc.bundlePtr, twc.methodSlot, 1, 0, 0);
					} else if (canWholeCast(vm, targetObj, tPlan)) {
						wc.addBoundCallee(twc);
						SwfSljitNative.bindWholeCallWay(wc.bundlePtr, wc.methodSlot, siteIdx, gk, twc.bundlePtr, twc.methodSlot, 1, vm.runtimeUid, vm.globalGen);
					}
				}
			}
		}
	}
}
#end
