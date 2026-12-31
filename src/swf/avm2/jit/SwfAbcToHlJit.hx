package swf.avm2.jit;

import format.abc.Data.ABCData;
import format.hl.Data;
import haxe.io.Bytes;
#if hl
import hl.Bytes as HlBytes;
import hl.BytesAccess as HlBytesAccess;
#end
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.AbcMethodTrait;
import swf.avm2.SwfAbcModule.AbcSlotTrait;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;
import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Array;
import swf.avm2.SwfAvm2ByteArray;
import swf.avm2.SwfAvm2Value;
import swf.avm2.SwfAvm2Vector;

/** Value classification inside the runtime JIT & 3-address Register-IR pipeline. */
enum abstract JitValKind(Int) to Int {
	var JUnset = 0;
	var JVoid = 1;
	var JInt = 2;
	var JFloat = 3;
	var JBool = 4;
	var JThis = 5;
	var JVecInt = 6;
	var JVecFloat = 7;
	var JMath = 8;
	var JThisPropRef = 9;
	var JStrConst = 10;
	var JArrayInt = 11;
	var JObj = 12;
	var JDyn = 13;
}

/** Host-callback operation codes invoked across the `.hl` JIT / SLJIT / RegIR boundary. */
class JitHostOp {
	public static inline var GET_THIS_NUM:Int = 1;
	public static inline var SET_THIS_NUM:Int = 2;
	public static inline var CALL_THIS:Int = 3;
	public static inline var CALL_SUBPROP:Int = 4;
	public static inline var MATH_RANDOM:Int = 5;
	public static inline var MATH_ROUND:Int = 6;
	public static inline var ARR_GROW_VEC0:Int = 20;
	public static inline var ARR_GROW_VEC1:Int = 21;
}

typedef JitVecBinding = {
	final isParam:Bool;
	final index:Int;
	final elemKind:Int;
};

typedef JitHostCallDesc = {
	final kind:Int; // JitHostOp.CALL_THIS or CALL_SUBPROP
	final propName:String;
	final methodName:String;
	final nargs:Int;
	final argIsStr0:Bool;
	final argIsStr1:Bool;
	final str0:Null<String>;
	final str1:Null<String>;
	final wantRet:Bool;
};

/** Flat 4-Int 3-address Register-IR opcodes (shared by `.hl` native machine-code JIT and Pure-Haxe `RegIR`). */
class RegOp {
	public static inline var NOP:Int = 0;
	public static inline var CONST_I:Int = 1; // dstI = intConsts[a]
	public static inline var CONST_F:Int = 2; // dstF = floatConsts[a]
	public static inline var MOV_I:Int = 3; // dstI = regI[a]
	public static inline var MOV_F:Int = 4; // dstF = regF[a]
	public static inline var I2F:Int = 5; // dstF = (regI[a] : Float)
	public static inline var U2F:Int = 6; // dstF = unsigned(regI[a])
	public static inline var F2I:Int = 7; // dstI = toInt32(regF[a])

	public static inline var ADD_I:Int = 8;
	public static inline var SUB_I:Int = 9;
	public static inline var MUL_I:Int = 10;
	public static inline var NEG_I:Int = 11;
	public static inline var INCR_I:Int = 12;
	public static inline var DECR_I:Int = 13;
	public static inline var SHL_I:Int = 14;
	public static inline var SHR_I:Int = 15;
	public static inline var USHR_I:Int = 16;
	public static inline var AND_I:Int = 17;
	public static inline var OR_I:Int = 18;
	public static inline var XOR_I:Int = 19;
	public static inline var BITNOT_I:Int = 20;
	public static inline var NOT_B:Int = 21; // dstI = regI[a] == 0 ? 1 : 0

	public static inline var ADD_F:Int = 22;
	public static inline var SUB_F:Int = 23;
	public static inline var MUL_F:Int = 24;
	public static inline var DIV_F:Int = 25;
	public static inline var MOD_F:Int = 26;
	public static inline var NEG_F:Int = 27;

	public static inline var CMP_I:Int = 28; // dstI = cmp(regI[a], regI[b], cond=c)
	public static inline var CMP_F:Int = 29; // dstI = cmp(regF[a], regF[b], cond=c)

	public static inline var GET_SLOT_I:Int = 30; // dstI = Std.int(slotNums[a])
	public static inline var GET_SLOT_F:Int = 31; // dstF = slotNums[a]
	public static inline var SET_SLOT_I:Int = 32; // slotNums[dst] = (regI[a] : Float); slotTags[dst] = bc
	public static inline var SET_SLOT_F:Int = 33; // slotNums[dst] = regF[a]; slotTags[dst] = TAG_FLOAT

	public static inline var LABEL:Int = 34;
	public static inline var JMP:Int = 35; // pc = a (IR instruction index)
	public static inline var JCC_I:Int = 36; // if cmp(regI[dst], regI[a], cond=c) pc = b
	public static inline var JCC_F:Int = 37; // if cmp(regF[dst], regF[a], cond=c) pc = b
	public static inline var JNZ_I:Int = 38; // if (regI[dst] != 0) pc = a
	public static inline var JZ_I:Int = 39; // if (regI[dst] == 0) pc = a

	public static inline var CALL_SELF:Int = 40; // dst = call targetJitId=a, callSiteIdx=bc
	public static inline var RET_VOID:Int = 41;
	public static inline var RET_I:Int = 42; // return regI[dst]
	public static inline var RET_F:Int = 43; // return regF[dst]
	public static inline var GAS_CHARGE:Int = 44; // Basic block gas charge `a` ops (no OLabel split)

	// Sign-extension opcodes (0x50..0x52)
	public static inline var SIGN1_I:Int = 45;
	public static inline var SIGN8_I:Int = 46;
	public static inline var SIGN16_I:Int = 47;

	// Direct Raw-Memory Alchemy Domain Memory MOPS (0x35..0x3E)
	public static inline var MOPS_LI8:Int = 48; // dstI = domMem.ui8[regI[a]]
	public static inline var MOPS_LI16:Int = 49; // dstI = domMem.ui16[regI[a]]
	public static inline var MOPS_LI32:Int = 50; // dstI = domMem.i32[regI[a]]
	public static inline var MOPS_LF32:Int = 51; // dstF = domMem.f32[regI[a]]
	public static inline var MOPS_LF64:Int = 52; // dstF = domMem.f64[regI[a]]
	public static inline var MOPS_SI8:Int = 53; // domMem.ui8[regI[dst]] = regI[a]
	public static inline var MOPS_SI16:Int = 54; // domMem.ui16[regI[dst]] = regI[a]
	public static inline var MOPS_SI32:Int = 55; // domMem.i32[regI[dst]] = regI[a]
	public static inline var MOPS_SF32:Int = 56; // domMem.f32[regI[dst]] = regF[a]
	public static inline var MOPS_SF64:Int = 57; // domMem.f64[regI[dst]] = regF[a]

	// Direct Raw-Memory Unboxed Vector.<int> & Vector.<Number> Operations
	public static inline var VEC_LEN:Int = 58; // dstI = vecLen[a]
	public static inline var VEC_GET_I:Int = 59; // dstI = vec[bc][regI[a]]
	public static inline var VEC_GET_F:Int = 60; // dstF = vec[bc][regI[a]]
	public static inline var VEC_SET_I:Int = 61; // vec[bc][regI[dst]] = regI[a]
	public static inline var VEC_SET_F:Int = 62; // vec[bc][regI[dst]] = regF[a]

	// Inline & Native Math Intrinsics
	public static inline var MATH_ABS_F:Int = 63;
	public static inline var MATH_MIN_F:Int = 64;
	public static inline var MATH_MAX_F:Int = 65;
	public static inline var MATH_UNARY_F:Int = 66; // dstF = fn(regF[a]), fnId = bc (1=sqrt,2=sin,3=cos,4=tan,7=floor,8=ceil,9=exp,10=log)
	public static inline var MATH_BINARY_F:Int = 67; // dstF = fn(regF[a], regF[bc & 0xFFFFFF]), fnId = bc >>> 24 (5=atan2,6=pow)

	// Host-to-Plugin Runtime Helper Trampoline (Display / Controller / PRNG / Untyped `this` props)
	public static inline var HOST_OP_F:Int = 68; // dstF = hostCall(hop = a & 0xFF, descIdx = a >>> 8, regF[bc & 0xFFFF], regF[(bc >>> 16) & 0xFFFF])
	public static inline var ARR_GET_I:Int = 69; // dstI = denseArr[bc][regI[a]] (OOB -> 0)
	public static inline var ARR_SET_I:Int = 70; // denseArr[bc][regI[dst]] = regI[a] (OOB -> hostCall grow)

	// 64-bit Object-Pointer Register & Cross-Object / Polymorphic Dispatch Ops (match avm2_sljit.c 71..85)
	public static inline var CONST_NULL:Int = 71;
	public static inline var MOV_P:Int = 72;
	public static inline var THIS_P:Int = 73;
	public static inline var GET_SLOT_O:Int = 74;
	public static inline var SET_SLOT_O:Int = 75;
	public static inline var GET_OBJ_SLOT_I:Int = 76;
	public static inline var GET_OBJ_SLOT_F:Int = 77;
	public static inline var GET_OBJ_SLOT_O:Int = 78;
	public static inline var SET_OBJ_SLOT_I:Int = 79;
	public static inline var SET_OBJ_SLOT_F:Int = 80;
	public static inline var SET_OBJ_SLOT_O:Int = 81;
	public static inline var CMP_P:Int = 82;
	public static inline var JCC_P:Int = 83;
	public static inline var CALL_OBJ:Int = 84;
	public static inline var RET_O:Int = 85;
	public static inline var CALL_CLOSURE:Int = 86;

	// HL-Style Whole-Method Unified Dynamic & Property / Dispatch RegOps (91..127)
	public static inline var CONST_VAL:Int = 91;
	public static inline var CONST_OBJ:Int = 92;
	public static inline var MOV_V:Int = 93;
	public static inline var BOX_I:Int = 94;
	public static inline var BOX_F:Int = 95;
	public static inline var BOX_O:Int = 96;
	public static inline var UNBOX_I:Int = 97;
	public static inline var UNBOX_U:Int = 98;
	public static inline var UNBOX_F:Int = 99;
	public static inline var UNBOX_B:Int = 100;
	public static inline var UNBOX_O:Int = 101;
	public static inline var COERCE_S:Int = 102;
	public static inline var CONVERT_S:Int = 103;
	public static inline var COERCE_O:Int = 104;
	public static inline var GET_SLOT_V:Int = 105;
	public static inline var SET_SLOT_V:Int = 106;
	public static inline var PROP_GET_V:Int = 107;
	public static inline var PROP_GET_F:Int = 108;
	public static inline var PROP_GET_I:Int = 109;
	public static inline var PROP_SET_V:Int = 110;
	public static inline var PROP_SET_F:Int = 111;
	public static inline var PROP_SET_I:Int = 112;
	public static inline var LATE_GET_V:Int = 113;
	public static inline var LATE_SET_V:Int = 114;
	public static inline var LEX_GET_V:Int = 115;
	public static inline var NEW_REC:Int = 116;
	public static inline var NEW_ARR:Int = 117;
	public static inline var DYN_ADD:Int = 118;
	public static inline var DYN_EQ:Int = 119;
	public static inline var DYN_CMP:Int = 120;
	public static inline var STR_EQ:Int = 121;
	public static inline var TYPEOF_S:Int = 122;
	public static inline var IS_TYPE:Int = 123;
	public static inline var AS_TYPE:Int = 124;
	public static inline var COERCE_TYPE:Int = 125;
	public static inline var CALL_DYN:Int = 126;
	public static inline var RET_V:Int = 127;
	public static inline var MOD_I:Int = 128;
	public static inline var LATE_GET_IF:Int = 129;
	public static inline var LATE_GET_II:Int = 130;
	public static inline var LATE_SET_IF:Int = 131;
	public static inline var LATE_SET_II:Int = 132;
	public static inline var CHECK_NONNULL_P:Int = 133;


	// Comparison condition codes
	public static inline var CC_EQ:Int = 0;
	public static inline var CC_NEQ:Int = 1;
	public static inline var CC_LT:Int = 2;
	public static inline var CC_LTE:Int = 3;
	public static inline var CC_GT:Int = 4;
	public static inline var CC_GTE:Int = 5;
	public static inline var CC_NOTLT:Int = 6;
	public static inline var CC_NOTLTE:Int = 7;
	public static inline var CC_NOTGT:Int = 8;
	public static inline var CC_NOTGTE:Int = 9;
}

class SwfRegMethod {
	public final name:String;
	public final methodIndex:Int;
	public final body:Avm2DecodedBody;
	public final paramKinds:Array<Int>;
	public final paramExpectedVtables:Array<Int>;
	public final paramStaticMarks:Array<Int>;
	public final scalarParamCount:Int;
	public final retKind:Int;
	public final retTag:Int;
	public final retObjMark:Int;
	public final isSyntheticSuper:Bool;
	public final methodNameId:Int;
	public var numIntRegs:Int = 0;
	public var numFloatRegs:Int = 0;
	public var numPtrRegs:Int = 0;
	public var numLocalIntRegs:Int = -1;
	public var numLocalFloatRegs:Int = -1;
	public var numLocalPtrRegs:Int = -1;
	public var preForwardCode:Null<Array<Int>> = null;
	public var preForwardNumIntRegs:Int = -1;
	public var preForwardNumFloatRegs:Int = -1;
	/** Flat 4-Int instruction stream `[op, dst, a, b_or_c]`. */
	public final code:Array<Int> = [];
	public final intConsts:Array<Int> = [];
	public final floatConsts:Array<Float> = [];
	public final callArgs:Array<Array<Int>> = [];
	public final callObjLeafTargets:Array<Null<{sameClsName:Null<String>, extRm:Null<SwfRegMethod>}>> = [];
	public final vecBindings:Array<JitVecBinding> = [];
	public final writtenSlotIds:Array<Int> = [];
	public var writesAnySlot:Bool = false;
	public var usesDomainMemory:Bool = false;
	public var hasVecOps:Bool = false;
	public var hasVecWrite:Bool = false;
	public var hasHostOps:Bool = false;
	public var hasInlinedLeaf:Bool = false;
	public var usesObjRegs:Bool = false;
	public var isStaticEntry:Bool = false;
	public var canBindObjectHost:Bool = false;
	public var entries:Int = 0;

	public function new(name:String, methodIndex:Int, body:Avm2DecodedBody, paramKinds:Array<Int>, retKind:Int, retTag:Int,
			isSyntheticSuper:Bool = false, ?paramExpectedVtables:Array<Int>, ?paramStaticMarks:Array<Int>, retObjMark:Int = 0) {
		this.name = name;
		this.methodIndex = methodIndex;
		this.body = body;
		this.paramKinds = paramKinds;
		this.paramExpectedVtables = paramExpectedVtables != null ? paramExpectedVtables : [for (_ in 0...paramKinds.length) 0];
		this.paramStaticMarks = paramStaticMarks != null ? paramStaticMarks : [for (_ in 0...paramKinds.length) 0];
		var spc = 0;
		var hasObj = (retKind == JObj);
		for (pk in paramKinds) {
			if (pk == JInt || pk == JFloat || pk == JBool)
				spc++;
			else if (pk == JObj)
				hasObj = true;
		}
		this.scalarParamCount = spc;
		this.retKind = retKind;
		this.retTag = retTag;
		this.retObjMark = retObjMark;
		this.isSyntheticSuper = isSyntheticSuper;
		this.methodNameId = isSyntheticSuper ? 0 : SwfAbcToHlJit.internMethodName(name);
		this.usesObjRegs = hasObj;
	}

	public function recordWrittenSlot(slotId:Int):Void {
		writesAnySlot = true;
		if (writtenSlotIds.indexOf(slotId) < 0)
			writtenSlotIds.push(slotId);
	}
}

class SwfClassJitBundle {
	public var isNativeHlJit:Bool = false;
	public var isSljitNative:Bool = false;
	#if hl
	public var sljitHandle:Null<HlBytes> = null;
	public var pinnedObjs:Null<hl.NativeArray<Dynamic>> = null;
	#end
	public var wholeCompanion:Null<SwfClassJitBundle> = null;
	public var wholeBundleUid:Int = 0;
	public final methods:Array<SwfRegMethod>;
	public final writesAnySlot:Array<Bool>;
	public final usesDomainMemory:Bool;
	public final usesObjRegs:Bool;
	public final propNames:Array<String>;
	public final hostCalls:Array<JitHostCallDesc>;
	final minBodyId:Int;
	final bodyToJitSlot:Array<Int>;

	#if hl
	public var nativeDispatch:Null<(Int, HlBytes, HlBytes, HlBytes, HlBytes, Int, HlBytes, HlBytes, HlBytes, (Int, Int, Float, Float) -> Float) -> Int> = null;
	#end

	public function new(methods:Array<SwfRegMethod>, propNames:Array<String>, hostCalls:Array<JitHostCallDesc>) {
		this.methods = methods;
		this.propNames = propNames;
		this.hostCalls = hostCalls;
		this.writesAnySlot = [for (m in methods) m.writesAnySlot];
		var udm = false;
		var uobj = false;
		var minId = 0x3FFFFFFF;
		var maxId = -1;
		for (m in methods) {
			if (m.usesDomainMemory)
				udm = true;
			if (m.usesObjRegs || m.numPtrRegs > 0 || m.retKind == JObj)
				uobj = true;
			if (!m.isSyntheticSuper) {
				var gid = m.body.globalBodyId;
				if (gid < minId) minId = gid;
				if (gid > maxId) maxId = gid;
			}
		}
		this.usesDomainMemory = udm;
		this.usesObjRegs = uobj;
		if (maxId >= minId) {
			this.minBodyId = minId;
			var span = maxId - minId + 1;
			var mapArr = new Array<Int>();
			mapArr.resize(span);
			for (i in 0...span)
				mapArr[i] = -1;
			for (idx in 0...methods.length) {
				var m = methods[idx];
				if (!m.isSyntheticSuper)
					mapArr[m.body.globalBodyId - minId] = idx;
			}
			this.bodyToJitSlot = mapArr;
		} else {
			this.minBodyId = 0;
			this.bodyToJitSlot = [];
		}
	}

	public inline function getJitSlot(globalBodyId:Int):Int {
		var off = globalBodyId - minBodyId;
		return (off >= 0 && off < bodyToJitSlot.length) ? bodyToJitSlot[off] : -1;
	}
}

private typedef JitCandidate = {
	final trait:AbcMethodTrait;
	final body:Avm2DecodedBody;
	final paramKinds:Array<Int>;
	final paramExpectedVtables:Array<Int>;
	final paramStaticMarks:Array<Int>;
	final retKind:Int;
	final retTag:Int;
	final retObjMark:Int;
	final isSyntheticSuper:Bool;
};

/**
 * Pure-Haxe Runtime Tiered JIT & 3-Address Register-IR Compiler for raw `.swf` ABC modules.
 *
 * Upgraded capabilities:
 * - Supports `MovieClip` / `Sprite` / `DisplayObject` subclasses and multi-level custom inheritance (`CALL_SUPER` devirtualization),
 *   per-bundle `globalBodyId -> jitSlot` mapping, and post-call watched-slot sync.
 * - Non-recursive leaf `CALL_SELF` inlining before loop rotation.
 * - Direct x86_64/ARM64 raw-memory instructions for Alchemy Domain Memory (`li8..sf64`, `sxi1..sxi16`) and
 *   unboxed `Vector.<int>` / `Vector.<Number>` indexing & `.length` with exact `RangeError`/`TypeError` traps.
 * - Native `Math.*` intrinsics + Host-to-Plugin Runtime Helper Trampoline (`hostCall`) for mixed simulation + bridge methods.
 */
class SwfAbcToHlJit {
	static var nextPluginSeq:Int = 1;
	static inline var OBJ_MARK_VERIFIED_LEAF:Int = 0x40000000;
	static final _methodNameIds:Map<String, Int> = new Map();
	static var _nextMethodNameId:Int = 1;
	static final _compilingVtables:Map<Int, Bool> = new Map();

	public static function internMethodName(name:String):Int {
		var id = _methodNameIds.get(name);
		if (id != null)
			return id;
		var nid = _nextMethodNameId++;
		if (_nextMethodNameId > 0xFFFE)
			_nextMethodNameId = 0xFFFE;
		_methodNameIds.set(name, nid);
		return nid;
	}

	static function findClassByVtable(module:SwfAbcModule, vt:Int):Null<AbcClassInfo> {
		if (vt <= 0 || module == null)
			return null;
		for (uList in module.classesByUnit)
			for (c in uList)
				if (c.vtableId == vt)
					return c;
		return null;
	}

	static function isLeafSealedNonDisplay(module:SwfAbcModule, target:Null<AbcClassInfo>):Bool {
		if (target == null || target.isInterface || !target.isSealed || target.isSubtypeOf("flash.display.MovieClip"))
			return false;
		for (uList in module.classesByUnit) {
			for (c in uList) {
				if (c != target && (c.superClass == target || c.isSubtypeOfClass(target)))
					return false;
			}
		}
		return true;
	}

	static function classifyObjectTypeMark(module:SwfAbcModule, rawName:String):Int {
		if (rawName == null || rawName == "" || rawName == "*")
			return -1;
		var norm = rawName.indexOf("::") >= 0 ? StringTools.replace(rawName, "::", ".") : rawName;
		if (norm == "Object" || StringTools.startsWith(norm, "flash.events."))
			return 0;
		if (module != null) {
			var c = module.classesByName.get(norm);
			if (c == null) {
				var asTag = norm.indexOf(".as$");
				if (asTag >= 0) {
					var dot = norm.lastIndexOf(".");
					var colon = norm.lastIndexOf(":");
					var sep = dot > colon ? dot : colon;
					if (sep > asTag) {
						var shortName = norm.substr(sep + 1);
						var found:Null<AbcClassInfo> = null;
						var count = 0;
						for (uList in module.classesByUnit) {
							if (uList == null) continue;
							for (cand in uList) {
								if (cand.qualifiedName == shortName || StringTools.endsWith(cand.qualifiedName, "." + shortName)) {
									found = cand;
									count++;
								}
							}
						}
						if (count == 1)
							c = found;
					}
				}
			}
			if (c != null) {
				var leafBit = isLeafSealedNonDisplay(module, c) ? OBJ_MARK_VERIFIED_LEAF : 0;
				return (c.vtableId & 0xFFFF) | leafBit;
			}
		}
		return -1;
	}

	static function isObjMarkCompatible(module:SwfAbcModule, srcMark:Int, dstRequiredVt:Int):Bool {
		if (dstRequiredVt <= 0)
			return true; // target expects Object (or null)
		if (srcMark == -2)
			return true; // literal PUSH_NULL is compatible with any object/interface type
		var srcVt = srcMark & 0xFFFF;
		if (srcVt <= 0)
			return false;
		if (srcVt == dstRequiredVt)
			return true;
		var srcCls = findClassByVtable(module, srcVt);
		var dstCls = findClassByVtable(module, dstRequiredVt);
		return srcCls != null && dstCls != null && srcCls.isSubtypeOfClass(dstCls);
	}

	public static var enableNativeHlJit:Bool = true;
	public static var enableSljit:Bool = true;
	/**
	 * The complete JIT is part of the runtime contract.  Build files no longer
	 * select this capability with a compile-time define.  Tests may still
	 * change the value at runtime when they need an interpreter differential.
	 */
	public static var enableMixedJit:Bool = true;
	public static var onCandidate:Null<(Avm2DecodedBody, String, Int) -> Void>;
	static inline function report(body:Avm2DecodedBody, stage:String, op:Int = -1):Void {
		if (onCandidate != null)
			onCandidate(body, stage, op);
	}
	public static var nativeJitModulesLoaded:Int = 0;
	public static var sljitModulesLoaded:Int = 0;
	public static var regIrClassesCompiled:Int = 0;

	static final REG_POOL_CAP:Int = 65536;
	static var regPoolI:Null<Array<Int>> = null;
	static var regPoolF:Null<Array<Float>> = null;
	static var regTopI:Int = 0;
	static var regTopF:Int = 0;

	static inline var NAT_RESOLVE:Int = 0;
	static inline var NAT_SQRT:Int = 1;
	static inline var NAT_SIN:Int = 2;
	static inline var NAT_COS:Int = 3;
	static inline var NAT_TAN:Int = 4;
	static inline var NAT_ATAN2:Int = 5;
	static inline var NAT_POW:Int = 6;
	static inline var NAT_FFLOOR:Int = 7;
	static inline var NAT_FCEIL:Int = 8;
	static inline var NAT_EXP:Int = 9;
	static inline var NAT_LOG:Int = 10;
	static inline var NAT_COUNT:Int = 11;

	#if (hl && !hlc)
	@:hlNative("std", "sys_load_plugin")
	static function sysLoadPlugin(pathUtf16:HlBytes):Bool {
		return false;
	}
	#end

	static inline function isDeferredEntryName(module:SwfAbcModule, isDisplayCls:Bool, name:String):Bool {
		return isDisplayCls && module.deferDisplayMember != null && module.deferDisplayMember(name);
	}

	static function isReservedDisplayProperty(name:String):Bool {
		return switch (name) {
			case "x", "y", "z", "width", "height", "scaleX", "scaleY", "scaleZ", "rotation", "rotationX", "rotationY", "rotationZ",
				"alpha", "visible", "blendMode", "filters", "parent", "root", "stage", "name", "mouseX", "mouseY",
				"numChildren", "currentFrame", "totalFrames", "framesLoaded", "currentLabel", "currentFrameLabel", "currentLabels",
				"isPlaying", "enabled", "trackAsMenu", "transform", "graphics", "loaderInfo", "mask", "opaqueBackground",
				"scrollRect", "cacheAsBitmap", "buttonMode", "mouseEnabled", "mouseChildren", "tabEnabled", "tabIndex", "doubleClickEnabled":
				true;
			default:
				false;
		};
	}

	static function isSupportedDisplayNumericProp(name:String):Bool {
		return switch (name) {
			case "x", "y", "scaleX", "scaleY", "rotation", "alpha", "currentFrame", "totalFrames", "framesLoaded", "numChildren": true;
			default: false;
		};
	}

	static function isWritableDisplayNumericProp(name:String):Bool {
		return switch (name) {
			case "x", "y", "scaleX", "scaleY", "rotation", "alpha": true;
			default: false;
		};
	}

	#if hl
	public static function compileUnit(module:SwfAbcModule, unitIndex:Int):Void {
		if (!enableNativeHlJit || !enableSljit || !enableMixedJit)
			return;
		if (unitIndex < 0 || unitIndex >= module.units.length)
			return;
		var unit = module.units[unitIndex];
		if (unit == null || unit.unitMixedCompiled)
			return;
		unit.unitMixedCompiled = true;
		unit.unitMixedJit = SwfMixedJit.compileUnit(module, unitIndex);
	}
	#end

	public static function compileClass(module:SwfAbcModule, cls:AbcClassInfo):Void {
		if (cls.jitCompiled || _compilingVtables.exists(cls.vtableId))
			return;
		if (cls.isInterface) {
			cls.jitCompiled = true;
			return;
		}
		_compilingVtables.set(cls.vtableId, true);
		var retrying = cls.jitRetryPending;
		cls.jitRetryPending = false;
		try {
			compileClassInner(module, cls);
			#if hl
			if (enableNativeHlJit && enableSljit && (retrying || !cls.jitRetryPending))
				compileAuxiliary(module, cls);
			#end
		} catch (error:Dynamic) {
			_compilingVtables.remove(cls.vtableId);
			throw error;
		}
		_compilingVtables.remove(cls.vtableId);
		// Allow one lazy retry after a failed native-only prewarm.
		cls.jitCompiled = retrying || !cls.jitRetryPending;
		if (retrying)
			cls.jitRetryPending = false;
	}

	#if hl
	public static function compileClassMixed(module:SwfAbcModule, cls:AbcClassInfo):Void {
		if (cls.mixedCompiled || cls.isInterface || _compilingVtables.exists(cls.vtableId))
			return;
		if (!enableNativeHlJit || !enableSljit || !enableMixedJit)
			return;
		if (!cls.jitCompiled)
			compileClass(module, cls);
		if (cls.mixedCompiled || cls.jitRetryPending)
			return;
		cls.mixedCompiled = true;
		cls.mixedJitModule = SwfMixedJit.compile(module, cls);
	}
	#end

	#if hl
	// Accessors and class methods are never published on the instance vtable.
	// Static entries may only use independent arithmetic.
	static function compileAuxiliary(module:SwfAbcModule, cls:AbcClassInfo):Void {
		if (cls.unitIndex < 0 || cls.unitIndex >= module.units.length) return;
		var unit = module.units[cls.unitIndex];
		if (unit == null)
			return;
		var methods:Array<SwfRegMethod> = [];
		var seen = new Map<Int,Bool>();
		for (name => mt in cls.staticMethods) {
			if (mt.unitIndex != cls.unitIndex || name.indexOf(":") >= 0 || name.indexOf(".") >= 0
				|| cls.staticGetters.exists(name) || cls.staticSetters.exists(name))
				continue;
			var body = module.getDecodedBody(cls.unitIndex, mt.methodIndex);
			if (body == null || body.handlers.length != 0 || body.opCount <= 0 || seen.exists(body.globalBodyId))
				continue;
			seen.set(body.globalBodyId, true);
			var sig = parseJitSignature(module, unit.abc, mt.methodIndex, body);
			if (sig == null || sig.retKind == JObj || sig.retKind == JVoid || !isAllScalarParams(sig.paramKinds))
				continue;
			var pure = true;
			for (pc in 0...body.opCount) {
				var off = pc << 2;
				var a = body.tape[off + 1];
				switch (body.tape[off]) {
					case Avm2Op.GET_SLOT, Avm2Op.SET_SLOT, Avm2Op.SET_PROP, Avm2Op.CALL_SUPER, Avm2Op.FIND_PROP,
						Avm2Op.PUSH_STRING, Avm2Op.PUSH_NULL, Avm2Op.COERCE_TYPE, Avm2Op.COERCE_OBJECT:
						pure = false;
					case Avm2Op.GET_THIS:
						pure = pc == 0 && body.opCount > 1 && body.tape[4] == Avm2Op.PUSH_SCOPE;
					case Avm2Op.GET_LOCAL:
						pure = a > 0;
					case Avm2Op.GET_LEX:
						pure = body.nameLocals[a] == "Math" && !hasClassStaticMember(cls, "Math") && !module.classesByName.exists("Math");
					case Avm2Op.CALL_PROP:
						pure = isMathIntrinsic(body.nameLocals[a], body.tape[off + 2]);
					case Avm2Op.GET_PROP:
						pure = isMathConstant(body.nameLocals[a]);
					default:
				}
				if (!pure) break;
			}
			// These pure static methods have no instance receiver.
			if (!pure || !isBodyEligible(module, cls, cls, false, body, sig.paramKinds, new Map(), false))
				continue;
			var rm = new SwfRegMethod(name, mt.methodIndex, body, sig.paramKinds, sig.retKind, sig.retTag);
			rm.isStaticEntry = true;
			if (!buildRegIr(module, cls, cls, false, rm, new Map(), [], new Map(), [], [])
				|| rm.hasHostOps || rm.usesObjRegs || rm.hasVecOps || rm.usesDomainMemory || rm.writesAnySlot)
				continue;
			rotateBottomTestedLoops(rm);
			promoteLoopObjectSlots(rm);
			coalesceSingleUseTemps(rm);
			methods.push(rm);
		}
		var display = cls.isSubtypeOf("flash.display.DisplayObject");
		for (setter in [false, true]) {
			var traits = setter ? cls.setters : cls.getters;
			for (name => mt in traits) {
				if (mt.unitIndex != cls.unitIndex || isDeferredEntryName(module, display, name)) continue;
				var body = module.getDecodedBody(cls.unitIndex, mt.methodIndex);
				if (body == null || seen.exists(body.globalBodyId) || body.handlers.length > 0) continue;
				seen.set(body.globalBodyId, true);
				var slot = accessorSlot(cls, body, setter);
				if (slot == null || slot.isConst && setter || !isSlotScalar(module, slot, display)) continue;
				var sig = parseJitSignature(module, unit.abc, mt.methodIndex, body);
				if (sig == null || sig.paramKinds.length != (setter ? 1 : 0)) continue;
				if (setter) {
					if (sig.retKind != JVoid || body.paramTypeCodes[0] != slot.typeCode) continue;
				} else {
					var ret = unit.abc.methodTypes[mt.methodIndex].ret;
					if (ret == null || ret.asInt() == 0 || SwfAbcModule.qualifiedName(unit.abc, ret, true) != slot.typeName) continue;
				}
				var rm = new SwfRegMethod((setter ? "set " : "get ") + name, mt.methodIndex, body, sig.paramKinds, sig.retKind, sig.retTag);
				if (buildRegIr(module, cls, cls, display, rm, new Map(), [], new Map(), [], [])
					&& !rm.hasHostOps && !rm.usesObjRegs && rm.writesAnySlot == setter)
					methods.push(rm);
			}
		}
		if (methods.length == 0) return;
		var bundle = new SwfClassJitBundle(methods, [], []);
		if (SwfSljitNative.tryCompileBundle(bundle)) {
			cls.auxJitModule = bundle;
			sljitModulesLoaded++;
			nativeJitModulesLoaded++;
		}
	}

	static function accessorSlot(cls:AbcClassInfo, body:Avm2DecodedBody, setter:Bool):Null<AbcSlotTrait> {
		var t = body.tape;
		var pc = body.opCount >= 2 && t[0] == Avm2Op.GET_THIS && t[4] == Avm2Op.PUSH_SCOPE ? 2 : 0;
		if (body.opCount != pc + (setter ? 4 : 3) || t[pc << 2] != Avm2Op.GET_THIS) return null;
		pc++;
		if (setter) {
			if (t[pc << 2] != Avm2Op.GET_LOCAL || t[(pc << 2) + 1] != 1) return null;
			pc++;
		}
		var off = pc << 2;
		if (t[off + 4] != (setter ? Avm2Op.RET_VOID : Avm2Op.RET_VALUE)) return null;
		var a = t[off + 1];
		if (t[off] == (setter ? Avm2Op.SET_SLOT : Avm2Op.GET_SLOT)) return cls.slotsById.get(a);
		if (t[off] != (setter ? Avm2Op.SET_PROP : Avm2Op.GET_PROP) || a < 0 || a >= body.nameLocals.length
			|| body.nameStaticFlags[a] == 0) return null;
		var name = body.nameLocals[a];
		if (cls.getters.exists(name) || cls.setters.exists(name)) return null;
		return cls.slotsByName.get(name);
	}
	#end

	static function compileClassInner(module:SwfAbcModule, cls:AbcClassInfo):Void {

		var unitIdx = cls.unitIndex;
		if (unitIdx < 0 || unitIdx >= module.units.length || module.units[unitIdx] == null)
			return;
		var abc = module.units[unitIdx].abc;
		var isDisplayCls = cls.isSubtypeOf("flash.display.DisplayObject");

		// Step 1: Collect candidate methods on this class (including inherited methods in the same ABC unit)
		var candidates = new Map<String, JitCandidate>();
		for (mName => mt in cls.methods) {
			if (mName.indexOf(":") >= 0 || mName.indexOf(".") >= 0)
				continue;
			if (isDeferredEntryName(module, isDisplayCls, mName))
				continue;
			if (mt.unitIndex != unitIdx)
				continue;
			if (cls.getters.exists(mName) || cls.setters.exists(mName))
				continue;
			var body = module.getDecodedBody(unitIdx, mt.methodIndex);
			if (body == null || body.handlers.length > 0 || body.opCount <= 0)
				continue;
			var sig = parseJitSignature(module, abc, mt.methodIndex, body);
			if (sig == null) {
				report(body, "signature");
				continue;
			}
			candidates.set(mName, {
				trait: mt,
				body: body,
				paramKinds: sig.paramKinds,
				paramExpectedVtables: sig.paramExpectedVtables,
				paramStaticMarks: sig.paramStaticMarks,
				retKind: sig.retKind,
				retTag: sig.retTag,
				retObjMark: sig.retObjMark,
				isSyntheticSuper: false
			});
		}

		if (!candidates.iterator().hasNext())
			return;

		// Step 1b: Discover reachable `super.method(...)` targets and add synthetic super candidates
		var addedSuper = true;
		while (addedSuper) {
			addedSuper = false;
			var extras:Array<{key:String, cand:JitCandidate}> = [];
			for (_ => cand in candidates) {
				var tape = cand.body.tape;
				var opCount = cand.body.opCount;
				var nameLocals = cand.body.nameLocals;
				var nameStaticFlags = cand.body.nameStaticFlags;
				var declCls = cand.trait.declaringClass != null ? cand.trait.declaringClass : cls;
				for (pc in 0...opCount) {
					var base = pc << 2;
					if (tape[base] == Avm2Op.CALL_SUPER) {
						var a = tape[base + 1];
						if (a >= 0 && a < nameLocals.length && nameStaticFlags[a] != 0) {
							var nm = nameLocals[a];
							var supTrait = resolveSuperMethodTrait(declCls, nm);
							if (supTrait != null && supTrait.unitIndex == unitIdx) {
								var supKey = superCandKey(declCls, nm);
								if (!candidates.exists(supKey)) {
									var sBody = module.getDecodedBody(unitIdx, supTrait.methodIndex);
									if (sBody != null && sBody.handlers.length == 0 && sBody.opCount > 0) {
										var sSig = parseJitSignature(module, abc, supTrait.methodIndex, sBody);
										if (sSig != null) {
											extras.push({
												key: supKey,
												cand: {
													trait: supTrait,
													body: sBody,
													paramKinds: sSig.paramKinds,
													paramExpectedVtables: sSig.paramExpectedVtables,
													paramStaticMarks: sSig.paramStaticMarks,
													retKind: sSig.retKind,
													retTag: sSig.retTag,
													retObjMark: sSig.retObjMark,
													isSyntheticSuper: true
												}
											});
										}
									}
								}
							}
						}
					}
				}
			}
			for (ex in extras) {
				if (!candidates.exists(ex.key)) {
					candidates.set(ex.key, ex.cand);
					addedSuper = true;
				}
			}
		}

		// Step 2 & Step 3: Fixed-point pruning + 3-Address Typed Register-IR lowering
		// If an individual method fails detailed stack-merge verification in Step 3, prune only that method and re-prune callers.
		var regMethods:Array<SwfRegMethod> = [];
		var propNames:Array<String> = [];
		var hostCalls:Array<JitHostCallDesc> = [];
		// Slot layout is constant across every eligibility pass for this class.
		var hasObjectSlots = enableSljit && hasAnyObjSlot(module, cls, isDisplayCls);
		var retryCompile = true;
		while (retryCompile) {
			retryCompile = false;
			var changed = true;
			while (changed) {
				changed = false;
				var toRemove:Array<String> = [];
				for (mName => cand in candidates) {
					var declCls = cand.trait.declaringClass != null ? cand.trait.declaringClass : cls;
					if (!isBodyEligible(module, cls, declCls, isDisplayCls, cand.body, cand.paramKinds, candidates, hasObjectSlots)) {
						toRemove.push(mName);
					}
				}
				for (rem in toRemove) {
					candidates.remove(rem);
					changed = true;
				}
			}

			var hasRealMethod = false;
			for (_ => c in candidates) {
				if (!c.isSyntheticSuper) {
					hasRealMethod = true;
					break;
				}
			}
			if (!hasRealMethod)
				return;

			var orderedNames:Array<String> = [for (k in candidates.keys()) k];
			orderedNames.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));

			var nameToJitId = new Map<String, Int>();
			regMethods = [];
			for (idx in 0...orderedNames.length) {
				var nm = orderedNames[idx];
				var c = candidates.get(nm);
				nameToJitId.set(nm, idx);
				regMethods.push(new SwfRegMethod(nm, c.trait.methodIndex, c.body, c.paramKinds, c.retKind, c.retTag,
					c.isSyntheticSuper, c.paramExpectedVtables, c.paramStaticMarks, c.retObjMark));
			}

			propNames = [];
			hostCalls = [];
			// Keep IDs and signatures stable while collecting independent failures.
			// Calls to removed candidates may resolve to a host call on the next pass.
			var rejected:Array<String> = [];
			for (idx in 0...regMethods.length) {
				var rm = regMethods[idx];
				var cand = candidates.get(rm.name);
				var declCls = cand.trait.declaringClass != null ? cand.trait.declaringClass : cls;
				if (rejected.length > 0) {
					var depends = false;
					for (name in rm.body.nameLocals) {
						if (name != null && (candidates.exists(name) || candidates.exists(superCandKey(declCls, name)))) {
							depends = true;
							break;
						}
					}
					if (depends) continue;
				}
				if (!buildRegIr(module, cls, declCls, isDisplayCls, rm, nameToJitId, regMethods, candidates, propNames, hostCalls)) {
					if (!rm.isSyntheticSuper)
						report(rm.body, "lowering");
					rejected.push(rm.name);
				}
			}
			for (name in rejected) candidates.remove(name);
			retryCompile = rejected.length > 0;
			if (!retryCompile) {
				for (rm in regMethods) {
					var irN0 = rm.code.length >> 2;
					var mismatch = false;
					for (pc0 in 0...irN0) {
						if (rm.code[pc0 << 2] == RegOp.CALL_SELF) {
							var cal0 = regMethods[rm.code[(pc0 << 2) + 2]];
							if (cal0.hasVecOps && !sameVecBindings(rm.vecBindings, cal0.vecBindings)) {
								mismatch = true;
								break;
							}
						}
					}
					if (mismatch) {
						if (!rm.isSyntheticSuper)
							report(rm.body, "vector-bindings");
						candidates.remove(rm.name);
						retryCompile = true;
						break;
					}
				}
			}
		}

		// Step 3b: Forward acyclic leaf slots across branches & inline small non-recursive leaf calls before loop rotation
		forwardAcyclicLeafSlots(regMethods);
		inlineLeafSelfCalls(regMethods);

		// Step 3c: Rotate bottom-tested loops for HashLink 2.0 forward SSA register allocation & propagate slot-write flags
		for (rm in regMethods) {
			rotateBottomTestedLoops(rm);
			promoteLoopObjectSlots(rm);
			coalesceSingleUseTemps(rm);
		}

		var propChanged = true;
		while (propChanged) {
			propChanged = false;
			for (rm in regMethods) {
				var irN = rm.code.length >> 2;
				for (pcIr in 0...irN) {
					if (rm.code[pcIr << 2] == RegOp.CALL_SELF) {
						var callee = regMethods[rm.code[(pcIr << 2) + 2]];
						if (callee.hasHostOps && !rm.hasHostOps) {
							rm.hasHostOps = true;
							propChanged = true;
						}
						if (callee.writesAnySlot && !rm.writesAnySlot) {
							rm.writesAnySlot = true;
							propChanged = true;
						}
						for (sid in callee.writtenSlotIds) {
							if (rm.writtenSlotIds.indexOf(sid) < 0) {
								rm.recordWrittenSlot(sid);
								propChanged = true;
							}
						}
						if (callee.usesDomainMemory && !rm.usesDomainMemory) {
							rm.usesDomainMemory = true;
							propChanged = true;
						}
					}
				}
			}
		}

		#if hl
		for (rm in regMethods)
			rm.canBindObjectHost = canBindObjectHost(rm, hostCalls);
		#end
		var bundle = new SwfClassJitBundle(regMethods, propNames, hostCalls);

		// Step 4: Attempt Cross-Platform SLJIT Native Machine-Code JIT (x86_64 & ARM64 HL/C & HL), then `.hl` plugin, then RegIR
		#if hl
		if (enableNativeHlJit && enableSljit && SwfSljitNative.tryCompileBundle(bundle, cls.vtableId)) {
			sljitModulesLoaded++;
			nativeJitModulesLoaded++;
			for (idx in 0...regMethods.length)
				if (!regMethods[idx].isSyntheticSuper)
					regMethods[idx].body.jitSlotIndex = idx;
			cls.jitModule = bundle;
			return;
		}
		if (enableNativeHlJit && enableSljit && bundle.usesObjRegs)
			cls.jitRetryPending = true;
		for (rm in regMethods)
			if (!rm.isSyntheticSuper)
				report(rm.body, "backend");
		#end
		if (!bundle.usesObjRegs) {
			#if (hl && !hlc)
			if (enableNativeHlJit && tryLoadNativeHlJit(cls, bundle)) {
				bundle.isNativeHlJit = true;
				nativeJitModulesLoaded++;
			} else
			#end
			{
				regIrClassesCompiled++;
			}
			for (idx in 0...regMethods.length)
				if (!regMethods[idx].isSyntheticSuper)
					regMethods[idx].body.jitSlotIndex = idx;
			cls.jitModule = bundle;
		}
	}

	// Object argument(s) stay rooted in the bound arena frame. Only allow
	// direct writes on this followed by zero-argument void host calls.
	static function canBindObjectHost(rm:SwfRegMethod, calls:Array<JitHostCallDesc>):Bool {
		if (!rm.usesObjRegs || !rm.hasHostOps || rm.retKind != JVoid || rm.hasVecOps || rm.usesDomainMemory
			|| rm.isSyntheticSuper || rm.paramKinds.indexOf(JObj) < 0)
			return false;
		var called = false;
		var wrote = false;
		for (i in 0...(rm.code.length >> 2)) {
			var base = i << 2;
			switch (rm.code[base]) {
				case RegOp.LABEL, RegOp.RET_VOID, RegOp.CONST_F, RegOp.MOV_P:
				case RegOp.SET_SLOT_O:
					if (called) return false;
					wrote = true;
				case RegOp.HOST_OP_F:
					var key = rm.code[base + 2];
					if (!wrote || (key & 255) != JitHostOp.CALL_THIS) return false;
					var desc = calls[key >>> 8];
					if (desc == null || desc.nargs != 0 || desc.wantRet) return false;
					called = true;
				default: return false;
			}
		}
		return called;
	}

	static inline function superCandKey(declCls:AbcClassInfo, methodName:String):String {
		return '__super$${declCls.vtableId}$$' + methodName;
	}

	static function resolveSuperMethodTrait(declCls:Null<AbcClassInfo>, methodName:String):Null<AbcMethodTrait> {
		var sup = declCls != null ? declCls.superClass : null;
		while (sup != null) {
			var mt = sup.methods.get(methodName);
			if (mt != null)
				return mt;
			sup = sup.superClass;
		}
		return null;
	}

	static function parseJitSignature(module:SwfAbcModule, abc:ABCData, methodIndex:Int,
			body:Avm2DecodedBody):Null<{
				paramKinds:Array<Int>,
				paramExpectedVtables:Array<Int>,
				paramStaticMarks:Array<Int>,
				retKind:Int,
				retTag:Int,
				retObjMark:Int
			}> {
		if (methodIndex < 0 || methodIndex >= abc.methodTypes.length)
			return null;
		var mt = abc.methodTypes[methodIndex];
		if (mt.extra != null && (mt.extra.variableArgs || mt.extra.argumentsDefined))
			return null;
		var pKinds:Array<Int> = [];
		var pExpVts:Array<Int> = [];
		var pMarks:Array<Int> = [];
		var vecParamCount = 0;
		for (arg in mt.args) {
			var tName = arg == null || arg.asInt() == 0 ? "*" : SwfAbcModule.qualifiedName(abc, arg, true);
			var pk = classifyParamOrReturnType(tName);
			var expVt = 0;
			var objMark = 0;
			if (pk == JUnset && enableSljit) {
				var om = classifyObjectTypeMark(module, tName);
				if (om >= 0) {
					pk = JObj;
					objMark = om;
					if ((om & OBJ_MARK_VERIFIED_LEAF) != 0)
						expVt = om & 0xFFFF;
				}
			}
			if (pk == JUnset || pk == JVoid)
				return null;
			if (pk == JVecInt || pk == JVecFloat || pk == JArrayInt) {
				vecParamCount++;
				if (vecParamCount > 2)
					return null;
			}
			pKinds.push(pk);
			pExpVts.push(expVt);
			pMarks.push(objMark);
		}
		var rName = (mt.ret == null || mt.ret.asInt() == 0) ? "*" : SwfAbcModule.qualifiedName(abc, mt.ret, true);
		var rk = classifyScalarType(rName);
		var rObjMark = 0;
		if (rk == JUnset && enableSljit) {
			var rom = classifyObjectTypeMark(module, rName);
			if (rom >= 0) {
				rk = JObj;
				rObjMark = rom;
			}
		}
		if (rk == JUnset) {
			rk = inferUntypedReturnKind(body);
			if (rk == JUnset)
				return null;
		}
		var rTag = switch (rk) {
			case JVoid: SwfAvm2Value.TAG_UNDEFINED;
			case JBool: SwfAvm2Value.TAG_BOOL;
			case JInt: SwfAvm2Value.TAG_INT;
			case JFloat: SwfAvm2Value.TAG_FLOAT;
			case JObj: SwfAvm2Value.TAG_OBJ;
			default: SwfAvm2Value.TAG_UNDEFINED;
		};
		return {
			paramKinds: pKinds,
			paramExpectedVtables: pExpVts,
			paramStaticMarks: pMarks,
			retKind: rk,
			retTag: rTag,
			retObjMark: rObjMark
		};
	}

	static function classifyScalarType(tName:String):Int {
		return switch (tName) {
			case "void", "Void": JVoid;
			case "int": JInt;
			case "Boolean", "Bool": JBool;
			case "Number", "uint", "Float": JFloat;
			default: JUnset;
		};
	}

	static function classifyParamOrReturnType(tName:String):Int {
		var sk = classifyScalarType(tName);
		if (sk != JUnset)
			return sk;
		if (tName == "Array")
			return JArrayInt;
		var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(tName);
		if (vecElem == "int")
			return JVecInt;
		if (vecElem == "Number")
			return JVecFloat;
		return JUnset;
	}

	static function classifyVectorSlot(slot:Null<AbcSlotTrait>):Int {
		if (slot == null || slot.slotId <= 0)
			return JUnset;
		if (slot.typeName == "Array")
			return JArrayInt;
		var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(slot.typeName);
		if (vecElem == "int")
			return JVecInt;
		if (vecElem == "Number")
			return JVecFloat;
		return JUnset;
	}

	static function inferUntypedReturnKind(body:Avm2DecodedBody):Int {
		var tape = body.tape;
		for (pc in 0...body.opCount) {
			if (tape[pc << 2] == Avm2Op.RET_VALUE)
				return JUnset;
		}
		return JVoid;
	}

	static function isSlotScalar(module:SwfAbcModule, slot:Null<AbcSlotTrait>, isDisplayCls:Bool):Bool {
		if (slot == null || slot.slotId <= 0)
			return false;
		if (isDisplayCls && isReservedDisplayProperty(slot.name))
			return false;
		if (isDeferredEntryName(module, isDisplayCls, slot.name))
			return false;
		return slot.typeCode == SwfAvm2Value.TYPE_INT
			|| slot.typeCode == SwfAvm2Value.TYPE_UINT
			|| slot.typeCode == SwfAvm2Value.TYPE_NUMBER
			|| slot.typeCode == SwfAvm2Value.TYPE_BOOL;
	}

	static function isSlotObjectMark(module:SwfAbcModule, slot:Null<AbcSlotTrait>, isDisplayCls:Bool):Int {
		if (!enableSljit || slot == null || slot.slotId <= 0)
			return -1;
		if (isDisplayCls && isReservedDisplayProperty(slot.name))
			return -1;
		if (isDeferredEntryName(module, isDisplayCls, slot.name))
			return -1;
		if (classifyVectorSlot(slot) != JUnset)
			return -1;
		return classifyObjectTypeMark(module, slot.typeName);
	}

	static function isAllScalarParams(paramKinds:Array<Int>):Bool {
		for (pk in paramKinds)
			if (pk != JInt && pk != JFloat && pk != JBool)
				return false;
		return true;
	}

	static function isAllJitCallParams(paramKinds:Array<Int>):Bool {
		for (pk in paramKinds)
			if (pk != JInt && pk != JFloat && pk != JBool && pk != JObj)
				return false;
		return true;
	}

	static function resolveCrossObjCallSig(module:SwfAbcModule, callerCls:AbcClassInfo,
			candidates:Null<Map<String, JitCandidate>>, recvStaticVt:Int, methodName:String,
			nargs:Int):Null<{paramKinds:Array<Int>, paramStaticMarks:Array<Int>, retKind:Int, retObjMark:Int}> {
		if (!enableSljit || recvStaticVt <= 0)
			return null;
		var recvCls = findClassByVtable(module, recvStaticVt);
		if (recvCls == null || isDeferredEntryName(module, recvCls.isSubtypeOf("flash.display.DisplayObject"), methodName))
			return null;
		var foundAny = false;
		var refParamKinds:Null<Array<Int>> = null;
		var refParamMarks:Null<Array<Int>> = null;
		var refRetKind:Int = JUnset;
		var refRetMark:Int = 0;

		for (uList in module.classesByUnit) {
			for (impl in uList) {
				if (impl.isInterface || !impl.isSubtypeOfClass(recvCls))
					continue;
				if (!impl.isSealed || impl.isSubtypeOf("flash.display.DisplayObject"))
					return null;
				if (impl.getters.exists(methodName) || impl.setters.exists(methodName) || !impl.methods.exists(methodName))
					return null;
				var pKinds:Null<Array<Int>> = null;
				var pMarks:Null<Array<Int>> = null;
				var rKind:Int = JUnset;
				var rMark:Int = 0;

				if (impl == callerCls) {
					if (candidates == null || !candidates.exists(methodName))
						return null;
					var cand = candidates.get(methodName);
					pKinds = cand.paramKinds;
					pMarks = cand.paramStaticMarks;
					rKind = cand.retKind;
					rMark = cand.retObjMark;
				} else {
					if (!impl.jitCompiled) {
						if (_compilingVtables.exists(impl.vtableId))
							return null;
						compileClass(module, impl);
					}
					var bnd = impl.jitModule;
					if (bnd == null || !bnd.isSljitNative)
						return null;
					for (m in bnd.methods) {
						if (!m.isSyntheticSuper && m.name == methodName) {
							pKinds = m.paramKinds;
							pMarks = m.paramStaticMarks;
							rKind = m.retKind;
							rMark = m.retObjMark;
							break;
						}
					}
				}
				if (pKinds == null || pKinds.length != nargs || !isAllJitCallParams(pKinds))
					return null;
				if (!foundAny) {
					foundAny = true;
					refParamKinds = pKinds;
					refParamMarks = pMarks;
					refRetKind = rKind;
					refRetMark = rMark;
				} else {
					if (rKind != refRetKind)
						return null;
					if (rMark != refRetMark)
						refRetMark = 0;
					for (pi in 0...nargs) {
						if (pKinds[pi] != refParamKinds[pi])
							return null;
					}
				}
			}
		}
		if (!foundAny)
			return null;
		return {
			paramKinds: refParamKinds,
			paramStaticMarks: refParamMarks,
			retKind: refRetKind,
			retObjMark: refRetMark
		};
	}

	static function getMathUnaryCode(name:String):Int {
		return switch (name) {
			case "sqrt": NAT_SQRT;
			case "sin": NAT_SIN;
			case "cos": NAT_COS;
			case "tan": NAT_TAN;
			case "floor": NAT_FFLOOR;
			case "ceil": NAT_FCEIL;
			case "exp": NAT_EXP;
			case "log": NAT_LOG;
			default: -1;
		};
	}

	static function isMathIntrinsic(name:String, nargs:Int):Bool {
		if (nargs == 0)
			return name == "random";
		if (nargs == 1)
			return name == "abs" || name == "round" || getMathUnaryCode(name) > 0;
		if (nargs == 2)
			return name == "min" || name == "max" || name == "atan2" || name == "pow";
		return false;
	}

	static function isMathConstant(name:String):Bool {
		return switch (name) {
			case "PI", "E", "LN10", "LN2", "LOG10E", "LOG2E", "SQRT1_2", "SQRT2": true;
			default: false;
		};
	}

	static function mathConstantVal(name:String):Float {
		return switch (name) {
			case "PI": Math.PI;
			case "E": Math.exp(1.0);
			case "LN10": Math.log(10.0);
			case "LN2": Math.log(2.0);
			case "LOG10E": 1.0 / Math.log(10.0);
			case "LOG2E": 1.0 / Math.log(2.0);
			case "SQRT1_2": Math.sqrt(0.5);
			case "SQRT2": Math.sqrt(2.0);
			default: 0.0;
		};
	}

	static function hasClassStaticMember(cls:AbcClassInfo, name:String):Bool {
		var cur:Null<AbcClassInfo> = cls;
		while (cur != null) {
			if (cur.staticSlotsByName.exists(name) || cur.staticGetters.exists(name)
				|| cur.staticSetters.exists(name) || cur.staticMethods.exists(name))
				return true;
			cur = cur.superClass;
		}
		return false;
	}

	static function isLexicalGlobalOrExport(module:SwfAbcModule, name:String, nk:ResolvedNameKind, pkgs:Null<Array<String>>):Bool {
		switch (nk) {
			case RQName(_, pkg, _) if (pkg != ""):
				return true;
			default:
		}
		switch (name) {
			case "trace", "int", "uint", "Number", "String", "Boolean", "Object", "Array", "Function", "Class",
				"Error", "RangeError", "ReferenceError", "TypeError", "ArgumentError",
				"isNaN", "isFinite", "parseInt", "parseFloat",
				"getTimer", "getDefinitionByName", "getQualifiedClassName", "getQualifiedSuperclassName",
				"setTimeout", "clearTimeout", "setInterval", "clearInterval", "navigateToURL":
				return true;
			default:
		}
		if (module.classesByName.exists(name) || module.scriptForExport.exists(name))
			return true;
		if (pkgs != null) {
			for (pkg in pkgs) {
				if (pkg == "")
					continue;
				var q = '$pkg.$name';
				if (module.classesByName.exists(q) || module.scriptForExport.exists(q))
					return true;
			}
		}
		return false;
	}

	static inline function rejectOp(body:Avm2DecodedBody, op:Int):Bool {
		report(body, "opcode", op);
		return false;
	}

	static function isBodyEligible(module:SwfAbcModule, cls:AbcClassInfo, declCls:AbcClassInfo, isDisplayCls:Bool, body:Avm2DecodedBody, paramKinds:Array<Int>,
			candidates:Map<String, JitCandidate>, hasObjectSlots:Bool):Bool {
		var tape = body.tape;
		var opCount = body.opCount;
		var nameLocals = body.nameLocals;
		var nameStaticFlags = body.nameStaticFlags;
		var namePool = body.namePool;
		var namePackages = body.namePackages;
		var usesHostBridge = false;
		var computeScore = 0;

		for (pc in 0...opCount) {
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];

			switch (op) {
				case Avm2Op.NOP, Avm2Op.COERCE_ANY, Avm2Op.POP_SCOPE, Avm2Op.POP, Avm2Op.DUP, Avm2Op.SWAP,
					Avm2Op.GET_THIS, Avm2Op.PUSH_INT, Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT,
					Avm2Op.PUSH_TRUE, Avm2Op.PUSH_FALSE, Avm2Op.PUSH_NAN,
					Avm2Op.GET_LOCAL, Avm2Op.SET_LOCAL, Avm2Op.KILL_REG,
					Avm2Op.PUSH_SCOPE, Avm2Op.RET_VOID, Avm2Op.RET_VALUE:
				case Avm2Op.PUSH_NULL, Avm2Op.COERCE_OBJECT, Avm2Op.COERCE_TYPE:
					if (!enableSljit)
						return rejectOp(body, op);
				case Avm2Op.INCR_LOCAL, Avm2Op.DECR_LOCAL, Avm2Op.OP_IINCR, Avm2Op.OP_IDECR,
					Avm2Op.CONVERT_INT, Avm2Op.CONVERT_UINT, Avm2Op.CONVERT_DOUBLE, Avm2Op.CONVERT_BOOL,
					Avm2Op.OP_NEG, Avm2Op.OP_INEG, Avm2Op.OP_INCR, Avm2Op.OP_DECR, Avm2Op.OP_NOT, Avm2Op.OP_BITNOT,
					Avm2Op.OP_SIGN1, Avm2Op.OP_SIGN8, Avm2Op.OP_SIGN16, Avm2Op.OP_UNPLUS,
					Avm2Op.OP_ADD, Avm2Op.OP_IADD, Avm2Op.OP_SUB, Avm2Op.OP_ISUB, Avm2Op.OP_MUL, Avm2Op.OP_IMUL,
					Avm2Op.OP_DIV, Avm2Op.OP_MOD, Avm2Op.OP_SHL, Avm2Op.OP_SHR, Avm2Op.OP_USHR,
					Avm2Op.OP_AND, Avm2Op.OP_OR, Avm2Op.OP_XOR,
					Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ, Avm2Op.OP_LT, Avm2Op.OP_LTE, Avm2Op.OP_GT, Avm2Op.OP_GTE,
					Avm2Op.MOPS_LI8, Avm2Op.MOPS_LI16, Avm2Op.MOPS_LI32, Avm2Op.MOPS_LF32, Avm2Op.MOPS_LF64,
					Avm2Op.MOPS_SI8, Avm2Op.MOPS_SI16, Avm2Op.MOPS_SI32, Avm2Op.MOPS_SF32, Avm2Op.MOPS_SF64:
					computeScore++;
				case Avm2Op.JUMP:
					if (a <= pc)
						computeScore += 2;
				case Avm2Op.PUSH_STRING:
					// String constants are already represented as immutable pool entries in
					// RegIR. Count them as useful work so small bridge helpers such as
					// trace/URL dispatch do not get rejected before buildRegIr can verify
					// their call shape.
					usesHostBridge = true;
					computeScore++;
				case Avm2Op.FIND_PROP:
					if (a < 0 || a >= nameLocals.length || nameStaticFlags[a] == 0)
						return rejectOp(body, op);
					var nm = nameLocals[a];
					var slot = cls.slotsByName.get(nm);
					if (nm == "Math" || candidates.exists(nm) || isSlotScalar(module, slot, isDisplayCls)
						|| isSlotObjectMark(module, slot, isDisplayCls) >= 0 || classifyVectorSlot(slot) != JUnset) {
						// Direct fast path
					} else if (!cls.getters.exists(nm) && !cls.setters.exists(nm) && !isDeferredEntryName(module, isDisplayCls, nm)
						&& (slot != null || cls.methods.exists(nm)
							|| (!hasClassStaticMember(cls, nm)
								&& !isLexicalGlobalOrExport(module, nm, namePool[a], namePackages[a])
								&& (!cls.isSealed || isDisplayCls)))) {
						usesHostBridge = true;
					} else {
						return rejectOp(body, op);
					}
				case Avm2Op.GET_LEX:
					if (a < 0 || a >= nameLocals.length || nameStaticFlags[a] == 0)
						return rejectOp(body, op);
					var nm = nameLocals[a];
					var slot = cls.slotsByName.get(nm);
					if (nm == "Math" || isSlotScalar(module, slot, isDisplayCls)
						|| isSlotObjectMark(module, slot, isDisplayCls) >= 0 || classifyVectorSlot(slot) != JUnset) {
						// Fast unboxed / intrinsic path
					} else if (!cls.getters.exists(nm) && !isDeferredEntryName(module, isDisplayCls, nm)
						&& ((isDisplayCls && isSupportedDisplayNumericProp(nm))
							|| (slot != null && (slot.typeCode == SwfAvm2Value.TYPE_ANY
								|| slot.typeCode == SwfAvm2Value.TYPE_OBJECT || slot.typeCode == SwfAvm2Value.TYPE_CUSTOM))
							|| (slot == null && !cls.isSealed && !cls.methods.exists(nm)
								&& !hasClassStaticMember(cls, nm)
								&& !isLexicalGlobalOrExport(module, nm, namePool[a], namePackages[a])))) {
						usesHostBridge = true;
					} else {
						return rejectOp(body, op);
					}
				case Avm2Op.GET_PROP:
					if (a < 0 || a >= namePool.length)
						return rejectOp(body, op);
					if (nameStaticFlags[a] == 0) {
						if (!namePool[a].match(RLate(_)))
							return rejectOp(body, op);
						computeScore++;
					} else {
						var nm = nameLocals[a];
						var slot = cls.slotsByName.get(nm);
						if (nm == "length" || isMathConstant(nm) || isSlotScalar(module, slot, isDisplayCls)
							|| isSlotObjectMark(module, slot, isDisplayCls) >= 0 || classifyVectorSlot(slot) != JUnset) {
							// Fast path on `this`
						} else if (enableSljit && (paramKinds.indexOf(JObj) >= 0 || hasObjectSlots) && !isDeferredEntryName(module, isDisplayCls, nm)) {
							// Potentially peer object slot read; verified precisely in buildRegIr
						} else if (!cls.getters.exists(nm) && !isDeferredEntryName(module, isDisplayCls, nm)) {
							usesHostBridge = true;
						} else {
							return rejectOp(body, op);
						}
					}
				case Avm2Op.SET_PROP:
					if (a < 0 || a >= namePool.length)
						return rejectOp(body, op);
					if (nameStaticFlags[a] == 0) {
						if (!namePool[a].match(RLate(_)))
							return rejectOp(body, op);
						computeScore++;
					} else {
						var nm = nameLocals[a];
						var slot = cls.slotsByName.get(nm);
						if (isSlotScalar(module, slot, isDisplayCls) || (slot != null && !slot.isConst && isSlotObjectMark(module, slot, isDisplayCls) >= 0)) {
							// Fast slot write on `this`
						} else if (enableSljit && (paramKinds.indexOf(JObj) >= 0 || hasObjectSlots) && !isDeferredEntryName(module, isDisplayCls, nm)) {
							// Potentially peer object slot write; verified precisely in buildRegIr
						} else if (!cls.setters.exists(nm) && !isDeferredEntryName(module, isDisplayCls, nm)
							&& ((isDisplayCls && isWritableDisplayNumericProp(nm)) || (slot != null && slot.typeCode == SwfAvm2Value.TYPE_ANY)
								|| (slot == null && !cls.isSealed))) {
							usesHostBridge = true;
						} else {
							return rejectOp(body, op);
						}
					}
				case Avm2Op.GET_SLOT:
					var sl = cls.slotsById.get(a);
					if (!isSlotScalar(module, sl, isDisplayCls) && isSlotObjectMark(module, sl, isDisplayCls) < 0 && classifyVectorSlot(sl) == JUnset)
						return rejectOp(body, op);
				case Avm2Op.SET_SLOT:
					var wsl = cls.slotsById.get(a);
					if (!isSlotScalar(module, wsl, isDisplayCls) && (wsl == null || wsl.isConst || isSlotObjectMark(module, wsl, isDisplayCls) < 0))
						return rejectOp(body, op);
				case Avm2Op.CALL_PROP:
					if (a < 0 || a >= nameLocals.length || nameStaticFlags[a] == 0)
						return rejectOp(body, op);
					var nm = nameLocals[a];
					var target = candidates.get(nm);
					if (target != null && target.paramKinds.length == b && isAllJitCallParams(target.paramKinds)) {
						// Direct CALL_SELF (or CALL_OBJ on same class)
					} else if (isMathIntrinsic(nm, b)) {
						computeScore++;
					} else if (enableSljit && !isDeferredEntryName(module, isDisplayCls, nm) && (paramKinds.indexOf(JObj) >= 0 || hasObjectSlots)) {
						// Potentially cross-object / interface ROP_CALL_OBJ; verified precisely in buildRegIr
					} else if (b <= 2 && !isDeferredEntryName(module, isDisplayCls, nm)) {
						usesHostBridge = true;
					} else {
						return rejectOp(body, op);
					}
				case Avm2Op.CALL_SUPER:
					if (a < 0 || a >= nameLocals.length || nameStaticFlags[a] == 0)
						return rejectOp(body, op);
					var nm = nameLocals[a];
					var supKey = superCandKey(declCls, nm);
					var supTarget = candidates.get(supKey);
					if (supTarget == null || supTarget.paramKinds.length != b || !isAllJitCallParams(supTarget.paramKinds))
						return rejectOp(body, op);
				default:
					return rejectOp(body, op);
			}
		}
		// Host bridge calls are lowered and checked again by buildRegIr. A lower
		// score admits short, string-heavy helpers while still avoiding empty
		// bridge wrappers that would spend more time crossing the trampoline than
		// doing useful work.
		if (usesHostBridge && computeScore < 3) {
			report(body, "score");
			return false;
		}
		return true;
	}

	static function hasAnyObjSlot(module:SwfAbcModule, cls:AbcClassInfo, isDisplayCls:Bool):Bool {
		for (_ => sl in cls.slotsById)
			if (isSlotObjectMark(module, sl, isDisplayCls) > 0)
				return true;
		return false;
	}

	static inline function isPtrWrite(rop:Int):Bool {
		return rop == RegOp.CONST_NULL || rop == RegOp.THIS_P || rop == RegOp.GET_SLOT_O || rop == RegOp.GET_OBJ_SLOT_O;
	}

	static inline function isIntAluWrite(rop:Int):Bool {
		return rop == RegOp.CONST_I || rop == RegOp.F2I || rop == RegOp.ADD_I || rop == RegOp.SUB_I || rop == RegOp.MUL_I || rop == RegOp.MOD_I
			|| rop == RegOp.NEG_I || rop == RegOp.SHL_I || rop == RegOp.SHR_I || rop == RegOp.USHR_I
			|| rop == RegOp.AND_I || rop == RegOp.OR_I || rop == RegOp.XOR_I || rop == RegOp.BITNOT_I
			|| rop == RegOp.NOT_B || rop == RegOp.CMP_I || rop == RegOp.CMP_F || rop == RegOp.CMP_P || rop == RegOp.GET_SLOT_I
			|| rop == RegOp.GET_OBJ_SLOT_I
			|| rop == RegOp.SIGN1_I || rop == RegOp.SIGN8_I || rop == RegOp.SIGN16_I
			|| rop == RegOp.MOPS_LI8 || rop == RegOp.MOPS_LI16 || rop == RegOp.MOPS_LI32
			|| rop == RegOp.VEC_LEN || rop == RegOp.VEC_GET_I || rop == RegOp.ARR_GET_I;
	}

	static inline function isFloatAluWrite(rop:Int):Bool {
		return rop == RegOp.CONST_F || rop == RegOp.I2F || rop == RegOp.U2F
			|| rop == RegOp.ADD_F || rop == RegOp.SUB_F || rop == RegOp.MUL_F
			|| rop == RegOp.DIV_F || rop == RegOp.MOD_F || rop == RegOp.NEG_F || rop == RegOp.GET_SLOT_F || rop == RegOp.GET_OBJ_SLOT_F
			|| rop == RegOp.MOPS_LF32 || rop == RegOp.MOPS_LF64 || rop == RegOp.VEC_GET_F
			|| rop == RegOp.MATH_ABS_F || rop == RegOp.MATH_MIN_F || rop == RegOp.MATH_MAX_F
			|| rop == RegOp.MATH_UNARY_F || rop == RegOp.MATH_BINARY_F;
	}

	static function invertCondCode(cc:Int):Int {
		return switch (cc) {
			case RegOp.CC_EQ: RegOp.CC_NEQ;
			case RegOp.CC_NEQ: RegOp.CC_EQ;
			case RegOp.CC_LT: RegOp.CC_NOTLT;
			case RegOp.CC_LTE: RegOp.CC_NOTLTE;
			case RegOp.CC_GT: RegOp.CC_NOTGT;
			case RegOp.CC_GTE: RegOp.CC_NOTGTE;
			case RegOp.CC_NOTLT: RegOp.CC_LT;
			case RegOp.CC_NOTLTE: RegOp.CC_LTE;
			case RegOp.CC_NOTGT: RegOp.CC_GT;
			default: RegOp.CC_GTE;
		};
	}

	/**
	 * Inlines small non-recursive pure leaf `CALL_SELF` targets directly into non-recursive callers,
	 * eliminating per-iteration call-depth memory traffic and register spills in hot OOP/MovieClip loops.
	 */
	static function isInlineableScalarLeaf(m:Null<SwfRegMethod>, allowMops:Bool):Bool {
		if (m == null || m.isSyntheticSuper)
			return false;
		var code = m.preForwardCode != null ? m.preForwardCode : m.code;
		var n = code.length >> 2;
		if (n <= 0 || n > 80 || m.hasVecOps || m.usesObjRegs || m.hasHostOps || m.retKind == JObj || !isAllScalarParams(m.paramKinds))
			return false;
		if (!allowMops && m.usesDomainMemory)
			return false;
		for (pc in 0...n) {
			var b = pc << 2;
			var op = code[b];
			var a = code[b + 2];
			var bc = code[b + 3];
			switch (op) {
				case RegOp.NOP, RegOp.GAS_CHARGE, RegOp.CONST_I, RegOp.CONST_F,
					RegOp.MOV_I, RegOp.NEG_I, RegOp.BITNOT_I, RegOp.NOT_B, RegOp.SIGN1_I, RegOp.SIGN8_I, RegOp.SIGN16_I,
					RegOp.INCR_I, RegOp.DECR_I,
					RegOp.MOV_F, RegOp.NEG_F, RegOp.MATH_ABS_F, RegOp.MATH_UNARY_F,
					RegOp.I2F, RegOp.U2F, RegOp.F2I,
					RegOp.ADD_I, RegOp.SUB_I, RegOp.MUL_I, RegOp.MOD_I, RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I,
					RegOp.AND_I, RegOp.OR_I, RegOp.XOR_I,
					RegOp.ADD_F, RegOp.SUB_F, RegOp.MUL_F, RegOp.DIV_F, RegOp.MOD_F, RegOp.MATH_MIN_F, RegOp.MATH_MAX_F,
					RegOp.MATH_BINARY_F, RegOp.CMP_I, RegOp.CMP_F,
					RegOp.GET_SLOT_I, RegOp.GET_SLOT_F, RegOp.SET_SLOT_I, RegOp.SET_SLOT_F,
					RegOp.RET_I, RegOp.RET_F, RegOp.RET_VOID:
				case RegOp.MOPS_LI8, RegOp.MOPS_LI16, RegOp.MOPS_LI32, RegOp.MOPS_LF32, RegOp.MOPS_LF64,
					RegOp.MOPS_SI8, RegOp.MOPS_SI16, RegOp.MOPS_SI32, RegOp.MOPS_SF32, RegOp.MOPS_SF64:
					if (!allowMops) return false;
				case RegOp.LABEL:
					if (bc != 0) return false;
				case RegOp.JMP, RegOp.JNZ_I, RegOp.JZ_I:
					if (a <= pc || a > n) return false; // Acyclic forward jumps only
				case RegOp.JCC_I, RegOp.JCC_F:
					var jt = bc & 0x00FFFFFF;
					if (jt <= pc || jt > n) return false;
				default:
					return false;
			}
		}
		return true;
	}

	/**
	 * Write-through scalar register forwarding across acyclic `if/else` diamonds in pure leaf methods:
	 * Preloads multi-read `this` scalar slots once after entry gas check and forwards writes in registers
	 * while keeping write-through `SET_SLOT_I/F` memory stores intact (100% gas-trap & alias-safe, zero store-forwarding stalls).
	 */
	static function forwardAcyclicLeafSlots(methods:Array<SwfRegMethod>):Void {
		for (rm in methods) {
			if (!isInlineableScalarLeaf(rm, false))
				continue;
			var code = rm.code;
			var n = code.length >> 2;
			if (n < 4 || code[0] != RegOp.LABEL)
				continue;

			var slotOrder:Array<Int> = [];
			var slotInfo = new Map<Int, {slotId:Int, isFloat:Bool, reads:Int, writes:Int, bad:Bool, vReg:Int}>();
			inline function touch(slotId:Int, isFloat:Bool, isWrite:Bool, wtag:Int):Void {
				var info = slotInfo.get(slotId);
				if (info == null) {
					info = {slotId: slotId, isFloat: isFloat, reads: 0, writes: 0, bad: false, vReg: -1};
					slotInfo.set(slotId, info);
					slotOrder.push(slotId);
				} else if (info.isFloat != isFloat) {
					info.bad = true;
				}
				if (!isFloat && isWrite && wtag != SwfAvm2Value.TAG_INT)
					info.bad = true;
				if (isWrite) info.writes++; else info.reads++;
			}

			for (pc in 0...n) {
				var b = pc << 2;
				switch (code[b]) {
					case RegOp.GET_SLOT_I: touch(code[b + 2], false, false, 0);
					case RegOp.GET_SLOT_F: touch(code[b + 2], true, false, 0);
					case RegOp.SET_SLOT_I: touch(code[b + 1], false, true, code[b + 3]);
					case RegOp.SET_SLOT_F: touch(code[b + 1], true, true, SwfAvm2Value.TAG_FLOAT);
					default:
				}
			}

			var origNumI = rm.numIntRegs;
			var origNumF = rm.numFloatRegs;
			var active:Array<{slotId:Int, isFloat:Bool, reads:Int, writes:Int, bad:Bool, vReg:Int}> = [];
			for (sid in slotOrder) {
				var st = slotInfo.get(sid);
				if (!st.bad && st.reads >= 2) {
					st.vReg = st.isFloat ? rm.numFloatRegs++ : rm.numIntRegs++;
					active.push(st);
				}
			}
			if (active.length == 0 || (n + active.length * 2) > 80) {
				rm.numIntRegs = origNumI;
				rm.numFloatRegs = origNumF;
				continue;
			}

			var newCode:Array<Int> = [];
			var oldToNew:Array<Int> = [for (_ in 0...(n + 1)) 0];
			var jPatches:Array<{newPc:Int, fieldOff:Int, oldTgt:Int}> = [];

			for (pc in 0...n) {
				oldToNew[pc] = newCode.length >> 2;
				var b = pc << 2;
				var op = code[b];
				var dst = code[b + 1];
				var a = code[b + 2];
				var bc = code[b + 3];

				if (pc == 0) {
					newCode.push(op); newCode.push(dst); newCode.push(a); newCode.push(bc);
					for (st in active) {
						newCode.push(st.isFloat ? RegOp.GET_SLOT_F : RegOp.GET_SLOT_I);
						newCode.push(st.vReg);
						newCode.push(st.slotId);
						newCode.push(0);
					}
					continue;
				}

				if (op == RegOp.GET_SLOT_I || op == RegOp.GET_SLOT_F) {
					var stG = slotInfo.get(a);
					if (stG != null && stG.vReg >= 0) {
						newCode.push(stG.isFloat ? RegOp.MOV_F : RegOp.MOV_I);
						newCode.push(dst); newCode.push(stG.vReg); newCode.push(0);
						continue;
					}
				} else if (op == RegOp.SET_SLOT_I || op == RegOp.SET_SLOT_F) {
					var stS = slotInfo.get(dst);
					if (stS != null && stS.vReg >= 0) {
						newCode.push(stS.isFloat ? RegOp.MOV_F : RegOp.MOV_I);
						newCode.push(stS.vReg); newCode.push(a); newCode.push(0);
						newCode.push(op); newCode.push(dst); newCode.push(stS.vReg); newCode.push(bc);
						continue;
					}
				}

				var curPc = newCode.length >> 2;
				newCode.push(op); newCode.push(dst); newCode.push(a); newCode.push(bc);
				if (op == RegOp.JMP || op == RegOp.JNZ_I || op == RegOp.JZ_I)
					jPatches.push({newPc: curPc, fieldOff: 2, oldTgt: a});
				else if (op == RegOp.JCC_I || op == RegOp.JCC_F)
					jPatches.push({newPc: curPc, fieldOff: 3, oldTgt: bc & 0x00FFFFFF});
			}
			oldToNew[n] = newCode.length >> 2;

			for (jp in jPatches) {
				var mTgt = oldToNew[jp.oldTgt];
				var idx = (jp.newPc << 2) + jp.fieldOff;
				if (jp.fieldOff == 3)
					newCode[idx] = (newCode[idx] & 0xFF000000) | (mTgt & 0x00FFFFFF);
				else
					newCode[idx] = mTgt;
			}
			if (rm.preForwardCode == null) {
				rm.preForwardCode = code.copy();
				rm.preForwardNumIntRegs = origNumI;
				rm.preForwardNumFloatRegs = origNumF;
			}
			rm.code.resize(0);
			for (v in newCode) rm.code.push(v);
		}
	}

	static function inlineLeafSelfCalls(methods:Array<SwfRegMethod>):Void {
		var mCount = methods.length;
		if (mCount == 0)
			return;

		var nameToIdx = new Map<String, Int>();
		for (i in 0...mCount) {
			if (!methods[i].isSyntheticSuper)
				nameToIdx.set(methods[i].name, i);
		}

		var isPureSelfLeaf:Array<Bool> = [for (i in 0...mCount) isInlineableScalarLeaf(methods[i], true)];
		var isPureCrossLeaf:Array<Bool> = [for (i in 0...mCount) isInlineableScalarLeaf(methods[i], false)];
		var adj:Array<Array<Int>> = [for (_ in 0...mCount) []];

		for (i in 0...mCount) {
			var m = methods[i];
			var code = m.code;
			var n = code.length >> 2;
			for (pc in 0...n) {
				var op = code[pc << 2];
				if (op == RegOp.CALL_SELF) {
					var cal = code[(pc << 2) + 2];
					if (adj[i].indexOf(cal) < 0)
						adj[i].push(cal);
				} else if (op == RegOp.CALL_OBJ) {
					var sIdx = code[(pc << 2) + 3] & 0xFFFF;
					var lt = sIdx < m.callObjLeafTargets.length ? m.callObjLeafTargets[sIdx] : null;
					if (lt != null && lt.sameClsName != null && nameToIdx.exists(lt.sameClsName)) {
						var cal2 = nameToIdx.get(lt.sameClsName);
						if (adj[i].indexOf(cal2) < 0)
							adj[i].push(cal2);
					}
				}
			}
		}

		function canReachSelf(start:Int):Bool {
			var visited:Array<Bool> = [for (_ in 0...mCount) false];
			var stack:Array<Int> = [for (nx in adj[start]) nx];
			while (stack.length > 0) {
				var cur = stack.pop();
				if (cur == start)
					return true;
				if (visited[cur])
					continue;
				visited[cur] = true;
				for (nx in adj[cur])
					stack.push(nx);
			}
			return false;
		}

		function resolveObjLeafCallee(caller:SwfRegMethod, bc:Int):Null<SwfRegMethod> {
			if (!enableSljit)
				return null;
			var sIdx = bc & 0xFFFF;
			if (sIdx < 0 || sIdx >= caller.callObjLeafTargets.length)
				return null;
			var lt = caller.callObjLeafTargets[sIdx];
			if (lt == null)
				return null;
			if (lt.sameClsName != null) {
				if (!nameToIdx.exists(lt.sameClsName))
					return null;
				var idx = nameToIdx.get(lt.sameClsName);
				return isPureCrossLeaf[idx] ? methods[idx] : null;
			}
			if (lt.extRm != null && isInlineableScalarLeaf(lt.extRm, false))
				return lt.extRm;
			return null;
		}

		for (callerIdx in 0...mCount) {
			var caller = methods[callerIdx];
			if (isPureSelfLeaf[callerIdx] || canReachSelf(callerIdx))
				continue;

			var code = caller.code;
			var n = code.length >> 2;
			var inlineSites = 0;
			var maxLeafI = 0;
			var maxLeafF = 0;
			for (pc in 0...n) {
				var op0 = code[pc << 2];
				if (op0 == RegOp.CALL_SELF) {
					var calId = code[(pc << 2) + 2];
					if (isPureSelfLeaf[calId]) {
						inlineSites++;
						var cm = methods[calId];
						var cmNI = cm.preForwardCode != null ? cm.preForwardNumIntRegs : cm.numIntRegs;
						var cmNF = cm.preForwardCode != null ? cm.preForwardNumFloatRegs : cm.numFloatRegs;
						if (cmNI > maxLeafI) maxLeafI = cmNI;
						if (cmNF > maxLeafF) maxLeafF = cmNF;
					}
				} else if (op0 == RegOp.CALL_OBJ) {
					var cmObj = resolveObjLeafCallee(caller, code[(pc << 2) + 3]);
					if (cmObj != null) {
						inlineSites++;
						var cmObjNI = cmObj.preForwardCode != null ? cmObj.preForwardNumIntRegs : cmObj.numIntRegs;
						var cmObjNF = cmObj.preForwardCode != null ? cmObj.preForwardNumFloatRegs : cmObj.numFloatRegs;
						if (cmObjNI > maxLeafI) maxLeafI = cmObjNI;
						if (cmObjNF > maxLeafF) maxLeafF = cmObjNF;
					}
				}
			}
			if (inlineSites == 0 || inlineSites > 12)
				continue;

			var newCode:Array<Int> = [];
			var oldToNewStart:Array<Int> = [for (_ in 0...(n + 1)) 0];
			var externalJumpPatches:Array<{newIrPc:Int, fieldOff:Int, oldTargetPc:Int}> = [];

			inline function mapCallerIntConst(v:Int):Int {
				var idx = caller.intConsts.indexOf(v);
				if (idx < 0) {
					idx = caller.intConsts.length;
					caller.intConsts.push(v);
				}
				return idx;
			}
			inline function mapCallerFloatConst(v:Float):Int {
				var found = -1;
				for (fi in 0...caller.floatConsts.length) {
					if (caller.floatConsts[fi] == v && !(Math.isNaN(v) != Math.isNaN(caller.floatConsts[fi]))) {
						found = fi;
						break;
					}
				}
				if (found < 0) {
					found = caller.floatConsts.length;
					caller.floatConsts.push(v);
				}
				return found;
			}

			var baseI = caller.numIntRegs;
			var baseF = caller.numFloatRegs;
			caller.numIntRegs += maxLeafI;
			caller.numFloatRegs += maxLeafF;
			var zeroIIdx = mapCallerIntConst(0);
			var zeroFIdx = mapCallerFloatConst(0.0);

			for (pc in 0...n) {
				oldToNewStart[pc] = newCode.length >> 2;
				var b = pc << 2;
				var op = code[b];
				var dst = code[b + 1];
				var a = code[b + 2];
				var bc = code[b + 3];

				var isCrossObj = false;
				var recvPtrReg = -1;
				var callee:Null<SwfRegMethod> = null;
				var cArgs:Null<Array<Int>> = null;
				if (op == RegOp.CALL_SELF && isPureSelfLeaf[a]) {
					callee = methods[a];
					cArgs = caller.callArgs[bc];
				} else if (op == RegOp.CALL_OBJ) {
					callee = resolveObjLeafCallee(caller, bc);
					if (callee != null) {
						isCrossObj = true;
						recvPtrReg = a;
						cArgs = caller.callArgs[bc & 0xFFFF];
					}
				}

				if (callee != null && cArgs != null) {
					caller.hasInlinedLeaf = true;
					if (!isCrossObj) {
						if (callee.writesAnySlot)
							caller.writesAnySlot = true;
						for (sid in callee.writtenSlotIds)
							caller.recordWrittenSlot(sid);
						if (callee.usesDomainMemory)
							caller.usesDomainMemory = true;
					} else {
						caller.usesObjRegs = true;
						newCode.push(RegOp.CHECK_NONNULL_P); newCode.push(recvPtrReg); newCode.push(0); newCode.push(0);
					}

					// Bind scalar arguments & zero only non-parameter AVM2 local registers!
					var pI = 0;
					var pF = 0;
					for (pi in 0...callee.paramKinds.length) {
						if (callee.paramKinds[pi] == JFloat) {
							newCode.push(RegOp.MOV_F); newCode.push(baseF + (pF++)); newCode.push(cArgs[pi]); newCode.push(0);
						} else {
							newCode.push(RegOp.MOV_I); newCode.push(baseI + (pI++)); newCode.push(cArgs[pi]); newCode.push(0);
						}
					}
					var calRawNI = callee.preForwardCode != null ? callee.preForwardNumIntRegs : callee.numIntRegs;
					var calRawNF = callee.preForwardCode != null ? callee.preForwardNumFloatRegs : callee.numFloatRegs;
					var limLocI = callee.numLocalIntRegs >= 0 ? callee.numLocalIntRegs : calRawNI;
					var limLocF = callee.numLocalFloatRegs >= 0 ? callee.numLocalFloatRegs : calRawNF;
					for (ir in pI...limLocI) {
						newCode.push(RegOp.CONST_I); newCode.push(baseI + ir); newCode.push(zeroIIdx); newCode.push(0);
					}
					for (fr in pF...limLocF) {
						newCode.push(RegOp.CONST_F); newCode.push(baseF + fr); newCode.push(zeroFIdx); newCode.push(0);
					}

					var calCode = callee.preForwardCode != null ? callee.preForwardCode : callee.code;
					var rawCalN = calCode.length >> 2;
					var calN = rawCalN;
					var maxCalTgt = 0;
					var calHasJumps = false;
					for (cpc in 0...rawCalN) {
						var cb0 = cpc << 2;
						var cop0 = calCode[cb0];
						if (cop0 == RegOp.JMP || cop0 == RegOp.JNZ_I || cop0 == RegOp.JZ_I) {
							calHasJumps = true;
							var t0 = calCode[cb0 + 2];
							if (t0 > maxCalTgt) maxCalTgt = t0;
						} else if (cop0 == RegOp.JCC_I || cop0 == RegOp.JCC_F) {
							calHasJumps = true;
							var t1 = calCode[cb0 + 3] & 0x00FFFFFF;
							if (t1 > maxCalTgt) maxCalTgt = t1;
						} else if ((cop0 == RegOp.RET_I || cop0 == RegOp.RET_F || cop0 == RegOp.RET_VOID) && cpc >= maxCalTgt) {
							calN = cpc + 1;
							break;
						}
					}
					var calPcMap:Array<Int> = [for (_ in 0...(rawCalN + 1)) 0];
					var calJumps:Array<{newIrPc:Int, fieldOff:Int, calTgt:Int}> = [];
					var retJumps:Array<Int> = [];

					for (cpc in 0...calN) {
						calPcMap[cpc] = newCode.length >> 2;
						var cb = cpc << 2;
						var cop = calCode[cb];
						var cdst = calCode[cb + 1];
						var ca = calCode[cb + 2];
						var cbc = calCode[cb + 3];

						switch (cop) {
							case RegOp.LABEL:
								if (cpc == 0 || !calHasJumps) {
									if (ca > 0) {
										newCode.push(RegOp.GAS_CHARGE); newCode.push(0); newCode.push(ca); newCode.push(0);
									}
								} else {
									newCode.push(RegOp.LABEL); newCode.push(0); newCode.push(ca); newCode.push(0);
								}
							case RegOp.GAS_CHARGE:
								newCode.push(RegOp.GAS_CHARGE); newCode.push(0); newCode.push(ca); newCode.push(0);
							case RegOp.CONST_I:
								newCode.push(RegOp.CONST_I); newCode.push(baseI + cdst);
								newCode.push(mapCallerIntConst(callee.intConsts[ca])); newCode.push(0);
							case RegOp.CONST_F:
								newCode.push(RegOp.CONST_F); newCode.push(baseF + cdst);
								newCode.push(mapCallerFloatConst(callee.floatConsts[ca])); newCode.push(0);
							case RegOp.MOV_I, RegOp.NEG_I, RegOp.BITNOT_I, RegOp.NOT_B, RegOp.SIGN1_I, RegOp.SIGN8_I, RegOp.SIGN16_I,
								RegOp.MOPS_LI8, RegOp.MOPS_LI16, RegOp.MOPS_LI32:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseI + ca); newCode.push(0);
							case RegOp.INCR_I, RegOp.DECR_I:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(0); newCode.push(0);
							case RegOp.MOV_F, RegOp.NEG_F, RegOp.MATH_ABS_F:
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseF + ca); newCode.push(0);
							case RegOp.MATH_UNARY_F:
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseF + ca); newCode.push(cbc);
							case RegOp.I2F, RegOp.U2F:
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseI + ca); newCode.push(0);
							case RegOp.F2I:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseF + ca); newCode.push(0);
							case RegOp.MOPS_LF32, RegOp.MOPS_LF64:
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseI + ca); newCode.push(0);
							case RegOp.MOPS_SI8, RegOp.MOPS_SI16, RegOp.MOPS_SI32:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseI + ca); newCode.push(0);
							case RegOp.MOPS_SF32, RegOp.MOPS_SF64:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseF + ca); newCode.push(0);
							case RegOp.ADD_I, RegOp.SUB_I, RegOp.MUL_I, RegOp.MOD_I, RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I,
								RegOp.AND_I, RegOp.OR_I, RegOp.XOR_I:
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseI + ca); newCode.push(baseI + cbc);
							case RegOp.ADD_F, RegOp.SUB_F, RegOp.MUL_F, RegOp.DIV_F, RegOp.MOD_F, RegOp.MATH_MIN_F, RegOp.MATH_MAX_F:
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseF + ca); newCode.push(baseF + cbc);
							case RegOp.MATH_BINARY_F:
								var fnHi = cbc & 0xFF000000;
								var rhsLo = (cbc & 0x00FFFFFF) + baseF;
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseF + ca); newCode.push(fnHi | rhsLo);
							case RegOp.CMP_I:
								var ccHi = cbc & 0xFF000000;
								var rhsI = (cbc & 0x00FFFFFF) + baseI;
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseI + ca); newCode.push(ccHi | rhsI);
							case RegOp.CMP_F:
								var ccHiF = cbc & 0xFF000000;
								var rhsF = (cbc & 0x00FFFFFF) + baseF;
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseF + ca); newCode.push(ccHiF | rhsF);
							case RegOp.GET_SLOT_I:
								if (isCrossObj) {
									newCode.push(RegOp.GET_OBJ_SLOT_I); newCode.push(baseI + cdst); newCode.push(recvPtrReg); newCode.push(ca & 0xFFFF);
								} else {
									newCode.push(cop); newCode.push(baseI + cdst); newCode.push(ca); newCode.push(0);
								}
							case RegOp.GET_SLOT_F:
								if (isCrossObj) {
									newCode.push(RegOp.GET_OBJ_SLOT_F); newCode.push(baseF + cdst); newCode.push(recvPtrReg); newCode.push(ca & 0xFFFF);
								} else {
									newCode.push(cop); newCode.push(baseF + cdst); newCode.push(ca); newCode.push(0);
								}
							case RegOp.SET_SLOT_I:
								if (isCrossObj) {
									newCode.push(RegOp.SET_OBJ_SLOT_I); newCode.push(recvPtrReg); newCode.push(baseI + ca); newCode.push((cdst & 0xFFFF) | ((cbc & 0xFF) << 16));
								} else {
									newCode.push(cop); newCode.push(cdst); newCode.push(baseI + ca); newCode.push(cbc);
								}
							case RegOp.SET_SLOT_F:
								if (isCrossObj) {
									newCode.push(RegOp.SET_OBJ_SLOT_F); newCode.push(recvPtrReg); newCode.push(baseF + ca); newCode.push(cdst & 0xFFFF);
								} else {
									newCode.push(cop); newCode.push(cdst); newCode.push(baseF + ca); newCode.push(cbc);
								}
							case RegOp.JMP:
								var jpc = newCode.length >> 2;
								newCode.push(RegOp.JMP); newCode.push(0); newCode.push(0); newCode.push(0);
								calJumps.push({newIrPc: jpc, fieldOff: 2, calTgt: ca});
							case RegOp.JNZ_I, RegOp.JZ_I:
								var jpc2 = newCode.length >> 2;
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(0); newCode.push(0);
								calJumps.push({newIrPc: jpc2, fieldOff: 2, calTgt: ca});
							case RegOp.JCC_I:
								var jpc3 = newCode.length >> 2;
								newCode.push(cop); newCode.push(baseI + cdst); newCode.push(baseI + ca); newCode.push(cbc & 0xFF000000);
								calJumps.push({newIrPc: jpc3, fieldOff: 3, calTgt: cbc & 0x00FFFFFF});
							case RegOp.JCC_F:
								var jpc4 = newCode.length >> 2;
								newCode.push(cop); newCode.push(baseF + cdst); newCode.push(baseF + ca); newCode.push(cbc & 0xFF000000);
								calJumps.push({newIrPc: jpc4, fieldOff: 3, calTgt: cbc & 0x00FFFFFF});
							case RegOp.RET_I:
								if (dst >= 0) {
									newCode.push(RegOp.MOV_I); newCode.push(dst); newCode.push(baseI + cdst); newCode.push(0);
								}
								if (calHasJumps && cpc < calN - 1) {
									retJumps.push(newCode.length >> 2);
									newCode.push(RegOp.JMP); newCode.push(0); newCode.push(0); newCode.push(0);
								} else {
									break;
								}
							case RegOp.RET_F:
								if (dst >= 0) {
									newCode.push(RegOp.MOV_F); newCode.push(dst); newCode.push(baseF + cdst); newCode.push(0);
								}
								if (calHasJumps && cpc < calN - 1) {
									retJumps.push(newCode.length >> 2);
									newCode.push(RegOp.JMP); newCode.push(0); newCode.push(0); newCode.push(0);
								} else {
									break;
								}
							case RegOp.RET_VOID:
								if (calHasJumps && cpc < calN - 1) {
									retJumps.push(newCode.length >> 2);
									newCode.push(RegOp.JMP); newCode.push(0); newCode.push(0); newCode.push(0);
								} else {
									break;
								}
							case RegOp.NOP:
							default:
						}
					}
					var afterCalleeIr = newCode.length >> 2;
					calPcMap[calN] = afterCalleeIr;
					if (retJumps.length > 0) {
						afterCalleeIr = newCode.length >> 2;
						newCode.push(RegOp.LABEL); newCode.push(0); newCode.push(0); newCode.push(0);
						for (rj in retJumps)
							newCode[(rj << 2) + 2] = afterCalleeIr;
					}
					for (cj in calJumps) {
						var mappedTgt = calPcMap[cj.calTgt];
						var pIdx = (cj.newIrPc << 2) + cj.fieldOff;
						if (cj.fieldOff == 3)
							newCode[pIdx] = (newCode[pIdx] & 0xFF000000) | (mappedTgt & 0x00FFFFFF);
						else
							newCode[pIdx] = mappedTgt;
					}
				} else {
					var curIr = newCode.length >> 2;
					newCode.push(op); newCode.push(dst); newCode.push(a); newCode.push(bc);
					if (op == RegOp.JMP || op == RegOp.JNZ_I || op == RegOp.JZ_I) {
						externalJumpPatches.push({newIrPc: curIr, fieldOff: 2, oldTargetPc: a});
					} else if (op == RegOp.JCC_I || op == RegOp.JCC_F || op == RegOp.JCC_P) {
						externalJumpPatches.push({newIrPc: curIr, fieldOff: 3, oldTargetPc: bc & 0x00FFFFFF});
					}
				}
			}
			oldToNewStart[n] = newCode.length >> 2;

			for (ep in externalJumpPatches) {
				var mapped = oldToNewStart[ep.oldTargetPc];
				var pIdx2 = (ep.newIrPc << 2) + ep.fieldOff;
				if (ep.fieldOff == 3)
					newCode[pIdx2] = (newCode[pIdx2] & 0xFF000000) | (mapped & 0x00FFFFFF);
				else
					newCode[pIdx2] = mapped;
			}

			caller.code.resize(0);
			for (v in newCode)
				caller.code.push(v);
		}
	}

	/**
	 * Rewrites AVM2 bottom-tested loops (`JMP cond; body: LABEL..; cond: LABEL..JCC body; exit: LABEL..`)
	 * into top-entered structured natural loops (`header: LABEL + cond + !JCC exit + body + JMP header; exit: LABEL..`)
	 * required by HashLink 2.0's forward SSA loop register allocator.
	 */
	static function rotateBottomTestedLoops(rm:SwfRegMethod):Void {
		var changed = true;
		var guard = 0;
		while (changed && guard++ < 32) {
			changed = false;
			var code = rm.code;
			var n = code.length >> 2;
			for (jmpPc in 0...n) {
				if (code[jmpPc << 2] != RegOp.JMP)
					continue;
				var condPc = code[(jmpPc << 2) + 2];
				var bodyPc = jmpPc + 1;
				if (condPc <= bodyPc || condPc >= n)
					continue;
				if (code[bodyPc << 2] != RegOp.LABEL || code[condPc << 2] != RegOp.LABEL)
					continue;

				var backPc = -1;
				for (k in (condPc + 1)...n) {
					var kop = code[k << 2];
					if (kop == RegOp.LABEL)
						break;
					if (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P || kop == RegOp.JNZ_I || kop == RegOp.JZ_I) {
						var backTgt = (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P)
							? (code[(k << 2) + 3] & 0x00FFFFFF)
							: code[(k << 2) + 2];
						if (backTgt == bodyPc)
							backPc = k;
						break;
					}
				}
				if (backPc < 0 || backPc + 1 >= n)
					continue;
				var exitPc = backPc + 1;

				var cleanRegion = true;
				for (k in 0...n) {
					if (k == jmpPc || k == backPc)
						continue;
					var kop = code[k << 2];
					var ktgt = -1;
					if (kop == RegOp.JMP || kop == RegOp.JNZ_I || kop == RegOp.JZ_I)
						ktgt = code[(k << 2) + 2];
					else if (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P)
						ktgt = code[(k << 2) + 3] & 0x00FFFFFF;
					if (k >= bodyPc && k < condPc) {
						if (ktgt >= 0 && (ktgt <= bodyPc || ktgt > condPc)) {
							cleanRegion = false;
							break;
						}
					} else if (ktgt >= bodyPc && ktgt <= backPc) {
						cleanRegion = false;
						break;
					}
				}
				if (!cleanRegion)
					continue;

				var newCode:Array<Int> = [];
				var pcMap:Array<Int> = [for (_ in 0...n) -1];

				for (k in 0...jmpPc) {
					pcMap[k] = newCode.length >> 2;
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}

				var headerNewPc = newCode.length >> 2;
				pcMap[jmpPc] = headerNewPc;
				for (k in condPc...backPc) {
					pcMap[k] = newCode.length >> 2;
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}

				var exitBranchNewPc = newCode.length >> 2;
				pcMap[backPc] = exitBranchNewPc;
				var bop = code[backPc << 2];
				var bdst = code[(backPc << 2) + 1];
				var ba = code[(backPc << 2) + 2];
				var bbc = code[(backPc << 2) + 3];
				if (bop == RegOp.JNZ_I) {
					newCode.push(RegOp.JZ_I); newCode.push(bdst); newCode.push(exitPc); newCode.push(0);
				} else if (bop == RegOp.JZ_I) {
					newCode.push(RegOp.JNZ_I); newCode.push(bdst); newCode.push(exitPc); newCode.push(0);
				} else {
					var invCc = invertCondCode((bbc >>> 24) & 0xFF);
					newCode.push(bop); newCode.push(bdst); newCode.push(ba); newCode.push((invCc << 24) | exitPc);
				}

				for (k in bodyPc...condPc) {
					pcMap[k] = newCode.length >> 2;
					if (k == bodyPc && code[k << 2] == RegOp.LABEL) {
						newCode.push(RegOp.GAS_CHARGE);
						newCode.push(0);
						newCode.push(code[(k << 2) + 2]);
						newCode.push(0);
					} else {
						for (w in 0...4) newCode.push(code[(k << 2) + w]);
					}
				}

				newCode.push(RegOp.JMP); newCode.push(0); newCode.push(headerNewPc); newCode.push(0);

				var exitNewPc = newCode.length >> 2;
				for (k in exitPc...n) {
					pcMap[k] = newCode.length >> 2;
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}

				var backEdgeNewPc = exitNewPc - 1;
				var newN = newCode.length >> 2;
				for (k in 0...newN) {
					if (k == backEdgeNewPc)
						continue;
					var kop = newCode[k << 2];
					if (kop == RegOp.JMP || kop == RegOp.JNZ_I || kop == RegOp.JZ_I) {
						var oldT = newCode[(k << 2) + 2];
						newCode[(k << 2) + 2] = pcMap[oldT];
					} else if (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P) {
						var oldT2 = newCode[(k << 2) + 3] & 0x00FFFFFF;
						var ccPart = newCode[(k << 2) + 3] & 0xFF000000;
						newCode[(k << 2) + 3] = ccPart | (pcMap[oldT2] & 0x00FFFFFF);
					}
				}

				rm.code.resize(0);
				for (v in newCode)
					rm.code.push(v);
				changed = true;
				break;
			}
		}
	}

	static function isPureCondHeaderOp(op:Int):Bool {
		return switch (op) {
			case RegOp.NOP, RegOp.CONST_I, RegOp.CONST_F, RegOp.MOV_I, RegOp.MOV_F,
				RegOp.I2F, RegOp.U2F, RegOp.F2I,
				RegOp.ADD_I, RegOp.SUB_I, RegOp.MUL_I, RegOp.MOD_I, RegOp.NEG_I, RegOp.INCR_I, RegOp.DECR_I,
				RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I, RegOp.AND_I, RegOp.OR_I, RegOp.XOR_I,
				RegOp.BITNOT_I, RegOp.NOT_B, RegOp.SIGN1_I, RegOp.SIGN8_I, RegOp.SIGN16_I,
				RegOp.ADD_F, RegOp.SUB_F, RegOp.MUL_F, RegOp.DIV_F, RegOp.NEG_F, RegOp.MATH_ABS_F,
				RegOp.CMP_I, RegOp.CMP_F, RegOp.CMP_P,
				RegOp.GET_SLOT_I, RegOp.GET_SLOT_F:
				true;
			default:
				false;
		};
	}

	/**
	 * Loop-Invariant Object & Self Scalar Slot Promotion:
	 * Promotes `this` scalar slots (`GET_SLOT_I/F`, `SET_SLOT_I/F`) or single non-aliasing
	 * loop-invariant peer object scalar slots (`GET_OBJ_SLOT_I/F`, `SET_OBJ_SLOT_I/F`) into
	 * virtual scalar registers across natural rotated loops, with:
	 *  - 0-iteration peeled header check (preserving `p == null` non-throw & untouched dirtyFlag on 0-iter loops)
	 *  - Guarded preheader preload (preserving exact `#1009` null-check ordering on iteration 0)
	 *  - Normal post-loop writeback AND cold gas-trap writeback (`LABEL bc = coldFlushPc` -> `LABEL bc = -1`)
	 */
	static function promoteLoopObjectSlots(rm:SwfRegMethod):Void {
		if (!enableSljit)
			return;
		var promotedHeaders = new Map<Int, Bool>();
		var changed = true;
		var passGuard = 0;
		while (changed && passGuard++ < 8) {
			changed = false;
			var code = rm.code;
			var n = code.length >> 2;
			for (headerPc in 0...n) {
				if (code[headerPc << 2] != RegOp.LABEL || code[(headerPc << 2) + 3] != 0 || promotedHeaders.exists(headerPc))
					continue;
				var exitBranchPc = -1;
				var condOk = true;
				for (k in (headerPc + 1)...n) {
					var kop = code[k << 2];
					if (kop == RegOp.JZ_I || kop == RegOp.JNZ_I || kop == RegOp.JCC_I || kop == RegOp.JCC_F) {
						exitBranchPc = k;
						break;
					}
					if (!isPureCondHeaderOp(kop)) {
						condOk = false;
						break;
					}
				}
				if (!condOk || exitBranchPc < 0)
					continue;
				var eop = code[exitBranchPc << 2];
				var exitPc = (eop == RegOp.JCC_I || eop == RegOp.JCC_F)
					? (code[(exitBranchPc << 2) + 3] & 0x00FFFFFF)
					: code[(exitBranchPc << 2) + 2];
				if (exitPc <= exitBranchPc + 2 || exitPc >= n)
					continue;
				var backEdgePc = exitPc - 1;
				if (code[backEdgePc << 2] != RegOp.JMP || code[(backEdgePc << 2) + 2] != headerPc)
					continue;

				// Verify clean single-entry, single-exit loop with no calls/host-ops/returns/pointer-slot-mutations inside
				var loopClean = true;
				var hasMidTrap = false;
				var writtenPtrRegs = new Map<Int, Bool>();
				for (k in 0...n) {
					var kop = code[k << 2];
					var ka = code[(k << 2) + 2];
					var kbc = code[(k << 2) + 3];
					var ktgt = -1;
					if (kop == RegOp.JMP || kop == RegOp.JNZ_I || kop == RegOp.JZ_I) ktgt = ka;
					else if (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P) ktgt = kbc & 0x00FFFFFF;
					if (kop == RegOp.LABEL && kbc > 0) ktgt = kbc;
					if (k < headerPc || k > backEdgePc) {
						if (ktgt > headerPc && ktgt <= backEdgePc) {
							loopClean = false;
							break;
						}
					} else if (k != exitBranchPc && k != backEdgePc) {
						if (ktgt >= 0 && (ktgt < headerPc || ktgt > backEdgePc)) {
							loopClean = false;
							break;
						}
					}
				}
				if (!loopClean)
					continue;

				var hasThisScalar = false;
				var objPeerReg = -2;
				var objPeerReg2 = -2;
				var tooManyPeers = false;
				inline function recordPeer(pr:Int):Void {
					if (objPeerReg == -2 || objPeerReg == pr) objPeerReg = pr;
					else if (objPeerReg2 == -2 || objPeerReg2 == pr) objPeerReg2 = pr;
					else tooManyPeers = true;
				}
				for (k in headerPc...exitPc) {
					var kop = code[k << 2];
					var kdst = code[(k << 2) + 1];
					var ka = code[(k << 2) + 2];
					var kbc = code[(k << 2) + 3];
					switch (kop) {
						case RegOp.CALL_SELF, RegOp.CALL_OBJ, RegOp.CALL_CLOSURE,
							RegOp.HOST_OP_F, RegOp.RET_VOID, RegOp.RET_I, RegOp.RET_F, RegOp.RET_O,
							RegOp.GET_SLOT_O, RegOp.SET_SLOT_O, RegOp.GET_OBJ_SLOT_O, RegOp.SET_OBJ_SLOT_O:
							loopClean = false;
						case RegOp.LABEL:
							if (kbc != 0) loopClean = false;
						case RegOp.CONST_NULL, RegOp.MOV_P, RegOp.THIS_P:
							writtenPtrRegs.set(kdst, true);
						case RegOp.VEC_LEN, RegOp.VEC_GET_I, RegOp.VEC_GET_F, RegOp.VEC_SET_I, RegOp.VEC_SET_F,
							RegOp.ARR_GET_I, RegOp.ARR_SET_I,
							RegOp.MOPS_LI8, RegOp.MOPS_LI16, RegOp.MOPS_LI32, RegOp.MOPS_LF32, RegOp.MOPS_LF64,
							RegOp.MOPS_SI8, RegOp.MOPS_SI16, RegOp.MOPS_SI32, RegOp.MOPS_SF32, RegOp.MOPS_SF64:
							hasMidTrap = true;
						case RegOp.GET_SLOT_I, RegOp.GET_SLOT_F, RegOp.SET_SLOT_I, RegOp.SET_SLOT_F:
							hasThisScalar = true;
						case RegOp.GET_OBJ_SLOT_I, RegOp.GET_OBJ_SLOT_F:
							recordPeer(ka);
						case RegOp.SET_OBJ_SLOT_I, RegOp.SET_OBJ_SLOT_F, RegOp.CHECK_NONNULL_P:
							recordPeer(kdst);
						default:
					}
					if (!loopClean) break;
				}
				if (!loopClean || tooManyPeers)
					continue;

				// Check single-peer or runtime alias/non-null-guarded 2-peer promotion
				var allowObjPromo = false;
				var allowObjPromo2 = false;
				if (objPeerReg >= 0 && objPeerReg2 == -2 && !writtenPtrRegs.exists(objPeerReg) && !hasThisScalar) {
					for (k in (exitBranchPc + 1)...backEdgePc) {
						var kop = code[k << 2];
						if (kop == RegOp.JMP || kop == RegOp.JZ_I || kop == RegOp.JNZ_I || kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P)
							break;
						if (kop == RegOp.LABEL && code[(k << 2) + 2] > 0)
							break;
						if ((kop == RegOp.GET_OBJ_SLOT_I || kop == RegOp.GET_OBJ_SLOT_F) && code[(k << 2) + 2] == objPeerReg) {
							allowObjPromo = true;
							break;
						}
						if ((kop == RegOp.SET_OBJ_SLOT_I || kop == RegOp.SET_OBJ_SLOT_F || kop == RegOp.CHECK_NONNULL_P) && code[(k << 2) + 1] == objPeerReg) {
							allowObjPromo = true;
							break;
						}
					}
				} else if (objPeerReg >= 0 && objPeerReg2 >= 0 && !writtenPtrRegs.exists(objPeerReg) && !writtenPtrRegs.exists(objPeerReg2)
					&& !hasThisScalar && !hasMidTrap && (exitPc - headerPc) <= 200) {
					allowObjPromo = true;
					allowObjPromo2 = true;
				}
				var allowThisPromo = hasThisScalar && (objPeerReg == -2);
				if (!allowObjPromo && !allowThisPromo)
					continue;

				inline function objSlotKey(pReg:Int, slotId:Int):Int {
					return ((pReg == objPeerReg2 ? 0x20000 : 0x10000) | (slotId & 0xFFFF));
				}

				// Collect candidate slots in deterministic encounter order
				var slotKeys:Array<Int> = [];
				var slotMap = new Map<Int, {isObj:Bool, pReg:Int, slotId:Int, isFloat:Bool, wtag:Int, reads:Int, writes:Int, conflict:Bool, vReg:Int}>();
				function touchSlot(isObj:Bool, pReg:Int, slotId:Int, isFloat:Bool, isWrite:Bool, wtag:Int):Void {
					var key = isObj ? objSlotKey(pReg, slotId) : (slotId & 0xFFFF);
					var entry = slotMap.get(key);
					if (entry == null) {
						entry = {isObj: isObj, pReg: pReg, slotId: slotId, isFloat: isFloat, wtag: wtag, reads: 0, writes: 0, conflict: false, vReg: -1};
						slotMap.set(key, entry);
						slotKeys.push(key);
					} else {
						if (entry.isFloat != isFloat) entry.conflict = true;
						if (isWrite && entry.writes > 0 && entry.wtag != wtag) entry.conflict = true;
						if (isWrite && entry.writes == 0) entry.wtag = wtag;
					}
					if (isWrite) entry.writes++; else entry.reads++;
				}

				for (k in headerPc...exitPc) {
					var kop = code[k << 2];
					var kdst = code[(k << 2) + 1];
					var ka = code[(k << 2) + 2];
					var kbc = code[(k << 2) + 3];
					switch (kop) {
						case RegOp.GET_SLOT_I if (allowThisPromo): touchSlot(false, -1, ka, false, false, 0);
						case RegOp.GET_SLOT_F if (allowThisPromo): touchSlot(false, -1, ka, true, false, 0);
						case RegOp.SET_SLOT_I if (allowThisPromo): touchSlot(false, -1, kdst, false, true, kbc);
						case RegOp.SET_SLOT_F if (allowThisPromo): touchSlot(false, -1, kdst, true, true, SwfAvm2Value.TAG_FLOAT);
						case RegOp.GET_OBJ_SLOT_I if (allowObjPromo): touchSlot(true, ka, kbc & 0xFFFF, false, false, 0);
						case RegOp.GET_OBJ_SLOT_F if (allowObjPromo): touchSlot(true, ka, kbc & 0xFFFF, true, false, 0);
						case RegOp.SET_OBJ_SLOT_I if (allowObjPromo): touchSlot(true, kdst, kbc & 0xFFFF, false, true, (kbc >>> 16) & 0xFF);
						case RegOp.SET_OBJ_SLOT_F if (allowObjPromo): touchSlot(true, kdst, kbc & 0xFFFF, true, true, SwfAvm2Value.TAG_FLOAT);
						default:
					}
				}

				var promoted:Array<{isObj:Bool, pReg:Int, slotId:Int, isFloat:Bool, wtag:Int, reads:Int, writes:Int, conflict:Bool, vReg:Int}> = [];
				var promMap = new Map<Int, {isObj:Bool, pReg:Int, slotId:Int, isFloat:Bool, wtag:Int, reads:Int, writes:Int, conflict:Bool, vReg:Int}>();
				var anyWrites = false;
				var nPromI = 0;
				var nPromF = 0;
				var maxPromF = allowObjPromo2 ? 11 : 8;
				for (key in slotKeys) {
					var st = slotMap.get(key);
					if (st.conflict) continue;
					if (st.writes > 0 && hasMidTrap) continue;
					if (st.isFloat) {
						if (nPromF >= maxPromF) continue;
						st.vReg = rm.numFloatRegs++;
						nPromF++;
					} else {
						if (nPromI >= 8) continue;
						st.vReg = rm.numIntRegs++;
						nPromI++;
					}
					if (st.writes > 0) anyWrites = true;
					promoted.push(st);
					promMap.set(key, st);
				}
				if (promoted.length == 0)
					continue;

				// Build rewritten RegIR with peeled iter-0 header check, guarded preheader, promoted loop, normal flush, and cold gas flush
				var newCode:Array<Int> = [];
				var pcMap:Array<Int> = [for (_ in 0...(n + 1)) -1];
				var coldGasPatchIdxs:Array<Int> = [];
				inline function push4(o:Int, d:Int, a0:Int, b0:Int):Void {
					newCode.push(o); newCode.push(d); newCode.push(a0); newCode.push(b0);
				}
				function emitSlotFlushes():Void {
					for (st in promoted) {
						if (st.writes <= 0) continue;
						if (st.isObj) {
							if (st.isFloat) push4(RegOp.SET_OBJ_SLOT_F, st.pReg, st.vReg, st.slotId & 0xFFFF);
							else push4(RegOp.SET_OBJ_SLOT_I, st.pReg, st.vReg, (st.slotId & 0xFFFF) | ((st.wtag & 0xFF) << 16));
						} else {
							if (st.isFloat) push4(RegOp.SET_SLOT_F, st.slotId, st.vReg, SwfAvm2Value.TAG_FLOAT);
							else push4(RegOp.SET_SLOT_I, st.slotId, st.vReg, st.wtag);
						}
					}
				}

				// 0. Prefix [0 .. headerPc - 1]
				for (k in 0...headerPc) {
					pcMap[k] = newCode.length >> 2;
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}

				// 1. Iteration-0 peeled header check (jumps straight to realExitNewPc on 0 iterations)
				var firstCheckNewPc = newCode.length >> 2;
				pcMap[headerPc] = firstCheckNewPc;
				for (k in headerPc...exitBranchPc) {
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}
				var firstExitBrNewPc = newCode.length >> 2;
				for (w in 0...4) newCode.push(code[(exitBranchPc << 2) + w]);

				// 2. Guarded preheader: check non-null & non-aliased for 2-peer loops, then preload promoted slots
				var fbNull0Br = -1;
				var fbNull1Br = -1;
				var fbAliasBr = -1;
				if (allowObjPromo2) {
					rm.usesObjRegs = true;
					var nullP = rm.numPtrRegs++;
					push4(RegOp.CONST_NULL, nullP, 0, 0);
					fbNull0Br = newCode.length >> 2;
					push4(RegOp.JCC_P, objPeerReg, nullP, RegOp.CC_EQ << 24);
					fbNull1Br = newCode.length >> 2;
					push4(RegOp.JCC_P, objPeerReg2, nullP, RegOp.CC_EQ << 24);
					fbAliasBr = newCode.length >> 2;
					push4(RegOp.JCC_P, objPeerReg, objPeerReg2, RegOp.CC_EQ << 24);
				}
				for (st in promoted) {
					if (st.isObj) {
						if (st.isFloat) push4(RegOp.GET_OBJ_SLOT_F, st.vReg, st.pReg, st.slotId & 0xFFFF);
						else push4(RegOp.GET_OBJ_SLOT_I, st.vReg, st.pReg, st.slotId & 0xFFFF);
					} else {
						if (st.isFloat) push4(RegOp.GET_SLOT_F, st.vReg, st.slotId, 0);
						else push4(RegOp.GET_SLOT_I, st.vReg, st.slotId, 0);
					}
				}
				var enterBodyJmpNewPc = newCode.length >> 2;
				push4(RegOp.JMP, 0, 0, 0);

				// 3. Promoted loop header (iterations 1 .. n-1)
				var loopHeaderNewPc = newCode.length >> 2;
				promotedHeaders.set(loopHeaderNewPc, true);
				var condGas = code[(headerPc << 2) + 2];
				if (anyWrites && condGas > 0) coldGasPatchIdxs.push(newCode.length + 3);
				push4(RegOp.LABEL, 0, condGas, 0);
				for (k in (headerPc + 1)...exitBranchPc) {
					pcMap[k] = newCode.length >> 2;
					var kop = code[k << 2];
					var kdst = code[(k << 2) + 1];
					var ka = code[(k << 2) + 2];
					if (kop == RegOp.GET_SLOT_I || kop == RegOp.GET_SLOT_F) {
						var ps0 = promMap.get(ka & 0xFFFF);
						if (ps0 != null) {
							push4(ps0.isFloat ? RegOp.MOV_F : RegOp.MOV_I, kdst, ps0.vReg, 0);
							continue;
						}
					}
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}
				var loopExitBrNewPc = newCode.length >> 2;
				pcMap[exitBranchPc] = loopExitBrNewPc;
				for (w in 0...4) newCode.push(code[(exitBranchPc << 2) + w]);

				// 4. Promoted loop body [exitBranchPc + 1 .. backEdgePc - 1] + back-edge JMP
				var bodyStartNewPc = newCode.length >> 2;
				newCode[(enterBodyJmpNewPc << 2) + 2] = bodyStartNewPc;
				for (k in (exitBranchPc + 1)...backEdgePc) {
					pcMap[k] = newCode.length >> 2;
					var kop = code[k << 2];
					var kdst = code[(k << 2) + 1];
					var ka = code[(k << 2) + 2];
					var kbc = code[(k << 2) + 3];
					if (kop == RegOp.LABEL && ka > 0 && anyWrites) {
						coldGasPatchIdxs.push(newCode.length + 3);
						push4(RegOp.LABEL, 0, ka, 0);
						continue;
					}
					if (kop == RegOp.GET_SLOT_I || kop == RegOp.GET_SLOT_F) {
						var ps1 = promMap.get(ka & 0xFFFF);
						if (ps1 != null) {
							push4(ps1.isFloat ? RegOp.MOV_F : RegOp.MOV_I, kdst, ps1.vReg, 0);
							continue;
						}
					} else if (kop == RegOp.SET_SLOT_I || kop == RegOp.SET_SLOT_F) {
						var ps2 = promMap.get(kdst & 0xFFFF);
						if (ps2 != null) {
							push4(ps2.isFloat ? RegOp.MOV_F : RegOp.MOV_I, ps2.vReg, ka, 0);
							continue;
						}
					} else if (kop == RegOp.GET_OBJ_SLOT_I || kop == RegOp.GET_OBJ_SLOT_F) {
						var ps3 = promMap.get(objSlotKey(ka, kbc));
						if (ps3 != null) {
							push4(ps3.isFloat ? RegOp.MOV_F : RegOp.MOV_I, kdst, ps3.vReg, 0);
							continue;
						}
					} else if (kop == RegOp.SET_OBJ_SLOT_I || kop == RegOp.SET_OBJ_SLOT_F) {
						var ps4 = promMap.get(objSlotKey(kdst, kbc));
						if (ps4 != null) {
							push4(ps4.isFloat ? RegOp.MOV_F : RegOp.MOV_I, ps4.vReg, ka, 0);
							continue;
						}
					} else if (kop == RegOp.CHECK_NONNULL_P && allowObjPromo && (kdst == objPeerReg || kdst == objPeerReg2)) {
						push4(RegOp.NOP, 0, 0, 0);
						continue;
					}
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}
				var backEdgeNewPc = newCode.length >> 2;
				pcMap[backEdgePc] = backEdgeNewPc;
				push4(RegOp.JMP, 0, loopHeaderNewPc, 0);

				// 5. Normal post-loop writeback block (when loop executed >= 1 iteration)
				var normalFlushNewPc = -1;
				if (anyWrites) {
					normalFlushNewPc = newCode.length >> 2;
					push4(RegOp.LABEL, 0, 0, 0);
					emitSlotFlushes();
				}

				// 6. Real exit block [exitPc .. n - 1]
				var realExitNewPc = newCode.length >> 2;
				if (code[exitPc << 2] != RegOp.LABEL) {
					push4(RegOp.LABEL, 0, 0, 0);
				}
				for (k in exitPc...n) {
					pcMap[k] = (k == exitPc) ? realExitNewPc : (newCode.length >> 2);
					for (w in 0...4) newCode.push(code[(k << 2) + w]);
				}
				pcMap[n] = newCode.length >> 2;

				// 7. Cold gas-trap writeback epilogue
				if (anyWrites) {
					var coldFlushNewPc = newCode.length >> 2;
					push4(RegOp.LABEL, 0, 0, 0);
					emitSlotFlushes();
					push4(RegOp.LABEL, 0, 0, -1);
					for (patchIdx in coldGasPatchIdxs)
						newCode[patchIdx] = coldFlushNewPc;
				}

				// 8. Patch exit branches and remap all other jumps
				inline function setBranchTarget(brNewPc:Int, tgtNewPc:Int):Void {
					var bop = newCode[brNewPc << 2];
					if (bop == RegOp.JMP || bop == RegOp.JNZ_I || bop == RegOp.JZ_I)
						newCode[(brNewPc << 2) + 2] = tgtNewPc;
					else
						newCode[(brNewPc << 2) + 3] = (newCode[(brNewPc << 2) + 3] & 0xFF000000) | (tgtNewPc & 0x00FFFFFF);
				}
				setBranchTarget(firstExitBrNewPc, realExitNewPc);
				setBranchTarget(loopExitBrNewPc, anyWrites ? normalFlushNewPc : realExitNewPc);

				var totalNew = newCode.length >> 2;
				for (k in 0...totalNew) {
					if (k == firstExitBrNewPc || k == enterBodyJmpNewPc || k == loopExitBrNewPc || k == backEdgeNewPc
						|| k == fbNull0Br || k == fbNull1Br || k == fbAliasBr)
						continue;
					var kop = newCode[k << 2];
					var inPromLoop = (k >= loopHeaderNewPc && k <= backEdgeNewPc);
					if (kop == RegOp.JMP || kop == RegOp.JNZ_I || kop == RegOp.JZ_I) {
						var oldT = newCode[(k << 2) + 2];
						if (oldT >= 0 && oldT <= n && pcMap[oldT] >= 0)
							newCode[(k << 2) + 2] = (inPromLoop && oldT == headerPc) ? loopHeaderNewPc : pcMap[oldT];
					} else if (kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P) {
						var oldT2 = newCode[(k << 2) + 3] & 0x00FFFFFF;
						if (oldT2 >= 0 && oldT2 <= n && pcMap[oldT2] >= 0) {
							var mapped2 = (inPromLoop && oldT2 == headerPc) ? loopHeaderNewPc : pcMap[oldT2];
							newCode[(k << 2) + 3] = (newCode[(k << 2) + 3] & 0xFF000000) | (mapped2 & 0x00FFFFFF);
						}
					} else if (kop == RegOp.LABEL) {
						var oldBc = newCode[(k << 2) + 3];
						if (oldBc > 0 && coldGasPatchIdxs.indexOf((k << 2) + 3) < 0 && oldBc <= n && pcMap[oldBc] >= 0) {
							newCode[(k << 2) + 3] = pcMap[oldBc];
						}
					}
				}

				// 9. Cold unpromoted fallback loop for 2-peer alias/null edge case (`p0 == null || p1 == null || p0 == p1`)
				if (allowObjPromo2) {
					var fbPcMap:Array<Int> = [for (_ in 0...(n + 1)) -1];
					var fbHeaderNewPc = newCode.length >> 2;
					promotedHeaders.set(fbHeaderNewPc, true);
					fbPcMap[headerPc] = fbHeaderNewPc;
					for (k in headerPc...exitBranchPc) {
						fbPcMap[k] = newCode.length >> 2;
						for (w in 0...4) newCode.push(code[(k << 2) + w]);
					}
					var fbExitBrNewPc = newCode.length >> 2;
					fbPcMap[exitBranchPc] = fbExitBrNewPc;
					for (w in 0...4) newCode.push(code[(exitBranchPc << 2) + w]);
					setBranchTarget(fbExitBrNewPc, realExitNewPc);

					var fbBodyEntryLabelPc = newCode.length >> 2;
					push4(RegOp.LABEL, 0, 0, 0);
					for (k in (exitBranchPc + 1)...backEdgePc) {
						fbPcMap[k] = newCode.length >> 2;
						for (w in 0...4) newCode.push(code[(k << 2) + w]);
					}
					var fbBackJmpNewPc = newCode.length >> 2;
					push4(RegOp.JMP, 0, fbHeaderNewPc, 0);
					fbPcMap[exitPc] = realExitNewPc;

					var endWithFb = newCode.length >> 2;
					for (k in fbHeaderNewPc...endWithFb) {
						if (k == fbExitBrNewPc || k == fbBackJmpNewPc) continue;
						var kopF = newCode[k << 2];
						if (kopF == RegOp.JMP || kopF == RegOp.JNZ_I || kopF == RegOp.JZ_I) {
							var ot = newCode[(k << 2) + 2];
							if (ot >= 0 && ot <= n && fbPcMap[ot] >= 0) newCode[(k << 2) + 2] = fbPcMap[ot];
						} else if (kopF == RegOp.JCC_I || kopF == RegOp.JCC_F || kopF == RegOp.JCC_P) {
							var ot2 = newCode[(k << 2) + 3] & 0x00FFFFFF;
							if (ot2 >= 0 && ot2 <= n && fbPcMap[ot2] >= 0)
								newCode[(k << 2) + 3] = (newCode[(k << 2) + 3] & 0xFF000000) | (fbPcMap[ot2] & 0x00FFFFFF);
						}
					}
					setBranchTarget(fbNull0Br, fbBodyEntryLabelPc);
					setBranchTarget(fbNull1Br, fbBodyEntryLabelPc);
					setBranchTarget(fbAliasBr, fbBodyEntryLabelPc);
				}

				rm.code.resize(0);
				for (v in newCode)
					rm.code.push(v);
				changed = true;
				break;
			}
		}
	}

	/**
	 * Provably sound intra-block single-def / single-use temporary register coalescing:
	 * Eliminates intermediate `MOV_I`/`MOV_F` generated around promoted slot loads/stores so
	 * arithmetic reads/writes pinned slot registers directly without temp memory traffic.
	 */
	static inline function writesIntDst(rop:Int):Bool {
		return isIntAluWrite(rop) || rop == RegOp.MOV_I || rop == RegOp.INCR_I || rop == RegOp.DECR_I;
	}
	static inline function writesFloatDst(rop:Int):Bool {
		return isFloatAluWrite(rop) || rop == RegOp.MOV_F || rop == RegOp.HOST_OP_F;
	}
	static function coalesceSingleUseTemps(rm:SwfRegMethod):Void {
		var code = rm.code;
		var n = code.length >> 2;
		if (n < 3) return;
		var hasCall = false;
		var isTgt:Array<Bool> = [for (_ in 0...(n + 1)) false];
		for (pc in 0...n) {
			var op = code[pc << 2];
			var a = code[(pc << 2) + 2];
			var bc = code[(pc << 2) + 3];
			if (op == RegOp.LABEL) {
				isTgt[pc] = true;
				if (bc > 0 && bc <= n) isTgt[bc] = true;
			} else if (op == RegOp.JMP || op == RegOp.JNZ_I || op == RegOp.JZ_I) {
				if (a >= 0 && a <= n) isTgt[a] = true;
			} else if (op == RegOp.JCC_I || op == RegOp.JCC_F || op == RegOp.JCC_P) {
				var t = bc & 0x00FFFFFF;
				if (t >= 0 && t <= n) isTgt[t] = true;
			} else if (op == RegOp.CALL_SELF || op == RegOp.CALL_OBJ || op == RegOp.CALL_CLOSURE) {
				hasCall = true;
			}
		}
		if (hasCall) return;

		var paramFloorI = rm.paramKinds.length + 1;
		var paramFloorF = rm.paramKinds.length + 1;

		for (_ in 0...3) {
			var nI = rm.numIntRegs;
			var nF = rm.numFloatRegs;
			var defsI = [for (_ in 0...nI) 0];
			var usesI = [for (_ in 0...nI) 0];
			var defsF = [for (_ in 0...nF) 0];
			var usesF = [for (_ in 0...nF) 0];

			for (pc in 0...n) {
				var op = code[pc << 2];
				var dst = code[(pc << 2) + 1];
				var a = code[(pc << 2) + 2];
				var bc = code[(pc << 2) + 3];
				switch (op) {
					case RegOp.CONST_I, RegOp.GET_SLOT_I, RegOp.GET_OBJ_SLOT_I, RegOp.VEC_LEN:
						defsI[dst]++;
					case RegOp.MOV_I, RegOp.NEG_I, RegOp.BITNOT_I, RegOp.NOT_B,
						RegOp.SIGN1_I, RegOp.SIGN8_I, RegOp.SIGN16_I,
						RegOp.MOPS_LI8, RegOp.MOPS_LI16, RegOp.MOPS_LI32, RegOp.VEC_GET_I, RegOp.ARR_GET_I:
						usesI[a]++; defsI[dst]++;
					case RegOp.INCR_I, RegOp.DECR_I:
						usesI[dst]++; defsI[dst]++;
					case RegOp.JNZ_I, RegOp.JZ_I, RegOp.RET_I:
						usesI[dst]++;
					case RegOp.ADD_I, RegOp.SUB_I, RegOp.MUL_I, RegOp.MOD_I, RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I,
						RegOp.AND_I, RegOp.OR_I, RegOp.XOR_I:
						usesI[a]++; usesI[bc]++; defsI[dst]++;
					case RegOp.CMP_I:
						usesI[a]++; usesI[bc & 0x00FFFFFF]; defsI[dst]++;
					case RegOp.JCC_I, RegOp.MOPS_SI8, RegOp.MOPS_SI16, RegOp.MOPS_SI32, RegOp.VEC_SET_I, RegOp.ARR_SET_I:
						usesI[dst]++; usesI[a]++;
					case RegOp.SET_SLOT_I, RegOp.SET_OBJ_SLOT_I:
						usesI[a]++;
					case RegOp.I2F, RegOp.U2F, RegOp.MOPS_LF32, RegOp.MOPS_LF64, RegOp.VEC_GET_F:
						usesI[a]++; defsF[dst]++;
					case RegOp.F2I:
						usesF[a]++; defsI[dst]++;
					case RegOp.MOPS_SF32, RegOp.MOPS_SF64, RegOp.VEC_SET_F:
						usesI[dst]++; usesF[a]++;
					case RegOp.CONST_F, RegOp.GET_SLOT_F, RegOp.GET_OBJ_SLOT_F:
						defsF[dst]++;
					case RegOp.MOV_F, RegOp.NEG_F, RegOp.MATH_ABS_F, RegOp.MATH_UNARY_F:
						usesF[a]++; defsF[dst]++;
					case RegOp.ADD_F, RegOp.SUB_F, RegOp.MUL_F, RegOp.DIV_F, RegOp.MOD_F, RegOp.MATH_MIN_F, RegOp.MATH_MAX_F:
						usesF[a]++; usesF[bc]++; defsF[dst]++;
					case RegOp.MATH_BINARY_F:
						usesF[a]++; usesF[bc & 0x00FFFFFF]; defsF[dst]++;
					case RegOp.CMP_F:
						usesF[a]++; usesF[bc & 0x00FFFFFF]; defsI[dst]++;
					case RegOp.JCC_F:
						usesF[dst]++; usesF[a]++;
					case RegOp.SET_SLOT_F, RegOp.SET_OBJ_SLOT_F:
						usesF[a]++;
					case RegOp.RET_F:
						usesF[dst]++;
					case RegOp.CMP_P:
						defsI[dst]++;
					case RegOp.HOST_OP_F:
						usesF[bc & 0xFFFF]++; usesF[(bc >>> 16) & 0xFFFF]++; defsF[dst]++;
					default:
				}
			}

			var didChange = false;
			// Pass A: Forward copy propagation for `MOV_I/F tmp, src` where `defs[tmp]==1 && uses[tmp]==1`
			for (pc in 0...(n - 1)) {
				var op = code[pc << 2];
				if (op == RegOp.MOV_I) {
					var tmp = code[(pc << 2) + 1];
					var src = code[(pc << 2) + 2];
					if (tmp >= paramFloorI && defsI[tmp] == 1 && usesI[tmp] == 1) {
						for (k in (pc + 1)...n) {
							if (isTgt[k]) break;
							var kop = code[k << 2];
							if (kop == RegOp.JMP || kop == RegOp.JNZ_I || kop == RegOp.JZ_I || kop == RegOp.JCC_I || kop == RegOp.JCC_F || kop == RegOp.JCC_P) {
								if ((kop == RegOp.JNZ_I || kop == RegOp.JZ_I || kop == RegOp.JCC_I) && code[(k << 2) + 1] == tmp) {
									code[(k << 2) + 1] = src; code[pc << 2] = RegOp.NOP; didChange = true;
								} else if (kop == RegOp.JCC_I && code[(k << 2) + 2] == tmp) {
									code[(k << 2) + 2] = src; code[pc << 2] = RegOp.NOP; didChange = true;
								}
								break;
							}
							var replaced = false;
							switch (kop) {
								case RegOp.MOV_I, RegOp.NEG_I, RegOp.BITNOT_I, RegOp.NOT_B, RegOp.SIGN1_I, RegOp.SIGN8_I, RegOp.SIGN16_I,
									RegOp.I2F, RegOp.U2F, RegOp.SET_SLOT_I, RegOp.SET_OBJ_SLOT_I:
									if (code[(k << 2) + 2] == tmp) { code[(k << 2) + 2] = src; replaced = true; }
								case RegOp.ADD_I, RegOp.SUB_I, RegOp.MUL_I, RegOp.MOD_I, RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I,
									RegOp.AND_I, RegOp.OR_I, RegOp.XOR_I:
									if (code[(k << 2) + 2] == tmp) { code[(k << 2) + 2] = src; replaced = true; }
									if (code[(k << 2) + 3] == tmp) { code[(k << 2) + 3] = src; replaced = true; }
								case RegOp.CMP_I:
									if (code[(k << 2) + 2] == tmp) { code[(k << 2) + 2] = src; replaced = true; }
									if ((code[(k << 2) + 3] & 0x00FFFFFF) == tmp) {
										code[(k << 2) + 3] = (code[(k << 2) + 3] & 0xFF000000) | (src & 0x00FFFFFF);
										replaced = true;
									}
								case RegOp.RET_I:
									if (code[(k << 2) + 1] == tmp) { code[(k << 2) + 1] = src; replaced = true; }
								default:
							}
							if (replaced) {
								code[pc << 2] = RegOp.NOP;
								didChange = true;
								break;
							}
							// Stop if `src` is overwritten before `tmp` is read
							if (writesIntDst(kop) && code[(k << 2) + 1] == src)
								break;
						}
					}
				} else if (op == RegOp.MOV_F) {
					var tmpF = code[(pc << 2) + 1];
					var srcF = code[(pc << 2) + 2];
					if (tmpF >= paramFloorF && defsF[tmpF] == 1 && usesF[tmpF] == 1) {
						for (k in (pc + 1)...n) {
							if (isTgt[k]) break;
							var kopF = code[k << 2];
							if (kopF == RegOp.JMP || kopF == RegOp.JNZ_I || kopF == RegOp.JZ_I || kopF == RegOp.JCC_I || kopF == RegOp.JCC_F || kopF == RegOp.JCC_P) {
								if (kopF == RegOp.JCC_F && code[(k << 2) + 1] == tmpF) {
									code[(k << 2) + 1] = srcF; code[pc << 2] = RegOp.NOP; didChange = true;
								} else if (kopF == RegOp.JCC_F && code[(k << 2) + 2] == tmpF) {
									code[(k << 2) + 2] = srcF; code[pc << 2] = RegOp.NOP; didChange = true;
								}
								break;
							}
							var replacedF = false;
							switch (kopF) {
								case RegOp.MOV_F, RegOp.NEG_F, RegOp.MATH_ABS_F, RegOp.MATH_UNARY_F, RegOp.F2I, RegOp.SET_SLOT_F, RegOp.SET_OBJ_SLOT_F:
									if (code[(k << 2) + 2] == tmpF) { code[(k << 2) + 2] = srcF; replacedF = true; }
								case RegOp.ADD_F, RegOp.SUB_F, RegOp.MUL_F, RegOp.DIV_F, RegOp.MOD_F, RegOp.MATH_MIN_F, RegOp.MATH_MAX_F:
									if (code[(k << 2) + 2] == tmpF) { code[(k << 2) + 2] = srcF; replacedF = true; }
									if (code[(k << 2) + 3] == tmpF) { code[(k << 2) + 3] = srcF; replacedF = true; }
								case RegOp.CMP_F:
									if (code[(k << 2) + 2] == tmpF) { code[(k << 2) + 2] = srcF; replacedF = true; }
									if ((code[(k << 2) + 3] & 0x00FFFFFF) == tmpF) {
										code[(k << 2) + 3] = (code[(k << 2) + 3] & 0xFF000000) | (srcF & 0x00FFFFFF);
										replacedF = true;
									}
								case RegOp.RET_F:
									if (code[(k << 2) + 1] == tmpF) { code[(k << 2) + 1] = srcF; replacedF = true; }
								default:
							}
							if (replacedF) {
								code[pc << 2] = RegOp.NOP;
								didChange = true;
								break;
							}
							if (writesFloatDst(kopF) && code[(k << 2) + 1] == srcF)
								break;
						}
					}
				}
			}

			// Pass B: Backward destination forwarding `ALU tmp, ...; MOV dst, tmp` where `defs[tmp]==1 && uses[tmp]==1`
			for (pc in 0...(n - 1)) {
				var op = code[pc << 2];
				var nextPc = pc + 1;
				while (nextPc < n && !isTgt[nextPc] && code[nextPc << 2] == RegOp.NOP) nextPc++;
				if (nextPc >= n || isTgt[nextPc]) continue;
				var nextOp = code[nextPc << 2];
				if (nextOp == RegOp.MOV_I && writesIntDst(op) && op != RegOp.INCR_I && op != RegOp.DECR_I) {
					var tmp = code[(pc << 2) + 1];
					if (tmp >= paramFloorI && code[(nextPc << 2) + 2] == tmp && defsI[tmp] == 1 && usesI[tmp] == 1) {
						code[(pc << 2) + 1] = code[(nextPc << 2) + 1];
						code[nextPc << 2] = RegOp.NOP;
						didChange = true;
					}
				} else if (nextOp == RegOp.MOV_F && writesFloatDst(op)) {
					var tmpF = code[(pc << 2) + 1];
					if (tmpF >= paramFloorF && code[(nextPc << 2) + 2] == tmpF && defsF[tmpF] == 1 && usesF[tmpF] == 1) {
						code[(pc << 2) + 1] = code[(nextPc << 2) + 1];
						code[nextPc << 2] = RegOp.NOP;
						didChange = true;
					}
				}
			}
			if (!didChange) break;
		}
	}

	static function buildRegIr(module:SwfAbcModule, cls:AbcClassInfo, declCls:AbcClassInfo, isDisplayCls:Bool, rm:SwfRegMethod,
			nameToJitId:Map<String, Int>, allMethods:Array<SwfRegMethod>, candidates:Map<String, JitCandidate>,
			propNames:Array<String>, hostCalls:Array<JitHostCallDesc>):Bool {
		var body = rm.body;
		var tape = body.tape;
		var opCount = body.opCount;
		var floatPool = body.floatConsts;
		var strPool = body.stringConsts;
		var nameLocals = body.nameLocals;
		var nameStaticFlags = body.nameStaticFlags;
		var nParams = rm.paramKinds.length;
		var numLocals = body.numRegs > (nParams + 1) ? body.numRegs : (nParams + 1);
		var selfObjMark = (cls.vtableId & 0xFFFF) | (isLeafSealedNonDisplay(module, cls) ? OBJ_MARK_VERIFIED_LEAF : 0);

		// Number arithmetic must keep the intermediate double. An int32 sum or
		// difference is exact in a double, so its low bits can be used directly
		// when the next consumer explicitly truncates. Products can exceed 2^53.
		function truncatesSum(pc:Int):Bool {
			if (++pc >= opCount) return false;
			var next = tape[pc << 2];
			if (next == Avm2Op.CONVERT_INT || next == Avm2Op.CONVERT_UINT || next == Avm2Op.OP_BITNOT)
				return true;
			if (next == Avm2Op.PUSH_INT || next == Avm2Op.GET_LOCAL) {
				if (++pc >= opCount) return false;
				next = tape[pc << 2];
			}
			return switch (next) {
				case Avm2Op.OP_AND, Avm2Op.OP_OR, Avm2Op.OP_XOR, Avm2Op.OP_SHL, Avm2Op.OP_SHR,
					Avm2Op.OP_USHR, Avm2Op.OP_IADD, Avm2Op.OP_ISUB, Avm2Op.OP_IMUL: true;
				default: false;
			}
		}

		function registerVecBinding(isParam:Bool, index:Int, elemKind:Int):Int {
			for (vi in 0...rm.vecBindings.length) {
				var vb = rm.vecBindings[vi];
				if (vb.isParam == isParam && vb.index == index)
					return vi;
			}
			if (rm.vecBindings.length >= 2)
				return -1;
			var id = rm.vecBindings.length;
			rm.vecBindings.push({isParam: isParam, index: index, elemKind: elemKind});
			rm.hasVecOps = true;
			return id;
		}

		function internPropName(nm:String):Int {
			var idx = propNames.indexOf(nm);
			if (idx < 0) {
				idx = propNames.length;
				propNames.push(nm);
			}
			return idx;
		}

		function internHostCall(desc:JitHostCallDesc):Int {
			for (i in 0...hostCalls.length) {
				var h = hostCalls[i];
				if (h.kind == desc.kind && h.propName == desc.propName && h.methodName == desc.methodName
					&& h.nargs == desc.nargs && h.argIsStr0 == desc.argIsStr0 && h.argIsStr1 == desc.argIsStr1
					&& h.str0 == desc.str0 && h.str1 == desc.str1 && h.wantRet == desc.wantRet)
					return i;
			}
			var idx = hostCalls.length;
			hostCalls.push(desc);
			return idx;
		}

		// 2-Pass abstract stack scan to infer unboxed register kinds, vector bindings & static object marks for AVM2 locals
		var localKinds:Array<Int> = [for (_ in 0...numLocals) JUnset];
		var localVecBind:Array<Int> = [for (_ in 0...numLocals) -1];
		var localObjMarks:Array<Int> = [for (_ in 0...numLocals) 0];
		localKinds[0] = JThis;
		for (i in 0...nParams) {
			var pk = rm.paramKinds[i];
			if (pk == JVecInt || pk == JVecFloat || pk == JArrayInt) {
				var vbId = registerVecBinding(true, i, pk == JArrayInt ? JArrayInt : (pk == JVecInt ? JInt : JFloat));
				if (vbId < 0)
					return false;
				localKinds[i + 1] = pk;
				localVecBind[i + 1] = vbId;
			} else if (pk == JObj) {
				localKinds[i + 1] = JObj;
				localObjMarks[i + 1] = rm.paramStaticMarks[i];
				rm.usesObjRegs = true;
			} else {
				localKinds[i + 1] = pk == JBool ? JInt : pk;
			}
		}

		var inferenceFailed = false;
		for (_ in 0...2) {
			var st:Array<{k:Int, m:Int}> = [];
			inline function popKM():{k:Int, m:Int}
				return st.length > 0 ? st.pop() : {k: JFloat, m: -1};
			inline function pushKM(k:Int, m:Int = -1):Void
				st.push({k: k, m: m});
			inline function mergeObjMarks(m1:Int, m2:Int):Int {
				if (m1 == -2) return m2 == -2 ? 0 : m2;
				if (m2 == -2) return m1;
				if (m1 == m2) return m1;
				if ((m1 & 0xFFFF) == (m2 & 0xFFFF)) return m1 & m2;
				return 0;
			}
			inline function mergeLocal(r:Int, km:{k:Int, m:Int}):Void {
				if (r <= nParams || r >= numLocals || km.k == JUnset || km.k == JMath || km.k == JThisPropRef || km.k == JStrConst)
					return;
				if (km.k == JVecInt || km.k == JVecFloat || km.k == JArrayInt) {
					var curV = localKinds[r];
					if (curV == JUnset || (curV == km.k && localVecBind[r] == km.m)) {
						localKinds[r] = km.k;
						localVecBind[r] = km.m;
					} else {
						inferenceFailed = true;
					}
					return;
				}
				if (km.k == JObj || km.k == JThis) {
					rm.usesObjRegs = true;
					var inMark = km.k == JThis ? selfObjMark : km.m;
					var curO = localKinds[r];
					if (curO == JUnset) {
						localKinds[r] = JObj;
						localObjMarks[r] = inMark == -2 ? 0 : inMark;
					} else if (curO == JObj) {
						localObjMarks[r] = mergeObjMarks(localObjMarks[r], inMark);
					} else {
						inferenceFailed = true;
					}
					return;
				}
				var nk = (km.k == JBool) ? JInt : km.k;
				var cur = localKinds[r];
				if (cur == JVecInt || cur == JVecFloat || cur == JArrayInt || cur == JObj) {
					inferenceFailed = true;
					return;
				}
				if (cur == JUnset || cur == nk)
					localKinds[r] = nk;
				else
					localKinds[r] = JFloat;
			}

			for (pc in 0...opCount) {
				var base = pc << 2;
				var op = tape[base];
				var a = tape[base + 1];
				var b = tape[base + 2];
				var c = tape[base + 3];

				switch (op) {
					case Avm2Op.GET_THIS:
						pushKM(JThis, selfObjMark);
					case Avm2Op.PUSH_NULL:
						rm.usesObjRegs = true;
						pushKM(JObj, -2);
					case Avm2Op.COERCE_OBJECT:
						var coTop = popKM();
						if (coTop.k == JThis || coTop.k == JObj) {
							rm.usesObjRegs = true;
							pushKM(coTop.k, coTop.m);
						} else {
							inferenceFailed = true;
						}
					case Avm2Op.COERCE_TYPE:
						var ctTop = popKM();
						var ctMark = classifyObjectTypeMark(module, strPool[a]);
						if (ctMark >= 0 && (ctTop.k == JThis || ctTop.k == JObj)) {
							rm.usesObjRegs = true;
							pushKM(ctTop.k == JThis ? JThis : JObj, ctTop.k == JThis ? selfObjMark : (ctTop.m == -2 ? ctMark : ctTop.m));
						} else {
							inferenceFailed = true;
						}
					case Avm2Op.FIND_PROP:
						var fnm = nameLocals[a];
						pushKM(fnm == "Math" ? JMath : JThis, selfObjMark);
					case Avm2Op.GET_LOCAL:
						if (a == 0) pushKM(JThis, selfObjMark);
						else if (a > 0 && a < numLocals && localKinds[a] != JUnset) {
							var lk0 = localKinds[a];
							pushKM(lk0, lk0 == JObj ? localObjMarks[a] : localVecBind[a]);
						} else pushKM(JInt);
					case Avm2Op.SET_LOCAL:
						mergeLocal(a, popKM());
					case Avm2Op.KILL_REG:
					case Avm2Op.PUSH_INT, Avm2Op.PUSH_TRUE, Avm2Op.PUSH_FALSE:
						pushKM(JInt);
					case Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT, Avm2Op.PUSH_NAN:
						pushKM(JFloat);
					case Avm2Op.PUSH_STRING:
						pushKM(JStrConst, a);
					case Avm2Op.POP, Avm2Op.PUSH_SCOPE, Avm2Op.RET_VALUE:
						popKM();
					case Avm2Op.DUP:
						var top = popKM();
						st.push(top);
						st.push(top);
					case Avm2Op.SWAP:
						var v2 = popKM();
						var v1 = popKM();
						st.push(v2);
						st.push(v1);
					case Avm2Op.INCR_LOCAL, Avm2Op.DECR_LOCAL:
						mergeLocal(a, {k: (b != 0 || localKinds[a] == JInt) ? JInt : JFloat, m: -1});
					case Avm2Op.OP_IINCR, Avm2Op.OP_IDECR,
						Avm2Op.CONVERT_INT, Avm2Op.CONVERT_BOOL, Avm2Op.OP_INEG, Avm2Op.OP_BITNOT, Avm2Op.OP_NOT,
						Avm2Op.OP_SIGN1, Avm2Op.OP_SIGN8, Avm2Op.OP_SIGN16,
						Avm2Op.MOPS_LI8, Avm2Op.MOPS_LI16, Avm2Op.MOPS_LI32:
						popKM();
						pushKM(JInt);
					case Avm2Op.MOPS_LF32, Avm2Op.MOPS_LF64, Avm2Op.OP_UNPLUS:
						popKM();
						pushKM(JFloat);
					case Avm2Op.MOPS_SI8, Avm2Op.MOPS_SI16, Avm2Op.MOPS_SI32, Avm2Op.MOPS_SF32, Avm2Op.MOPS_SF64:
						popKM();
						popKM();
					case Avm2Op.CONVERT_DOUBLE, Avm2Op.CONVERT_UINT, Avm2Op.OP_NEG, Avm2Op.OP_INCR, Avm2Op.OP_DECR:
						popKM();
						pushKM(JFloat);
					case Avm2Op.OP_USHR:
						popKM();
						popKM();
						pushKM(truncatesSum(pc) ? JInt : JFloat);
					case Avm2Op.OP_IADD, Avm2Op.OP_ISUB, Avm2Op.OP_IMUL, Avm2Op.OP_SHL, Avm2Op.OP_SHR,
						Avm2Op.OP_AND, Avm2Op.OP_OR, Avm2Op.OP_XOR,
						Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ, Avm2Op.OP_LT, Avm2Op.OP_LTE, Avm2Op.OP_GT, Avm2Op.OP_GTE:
						popKM();
						popKM();
						pushKM(JInt);
					case Avm2Op.OP_ADD, Avm2Op.OP_SUB:
						var rk = popKM();
						var lk = popKM();
						pushKM((lk.k == JInt && rk.k == JInt && truncatesSum(pc)) ? JInt : JFloat);
					case Avm2Op.OP_MUL, Avm2Op.OP_DIV, Avm2Op.OP_MOD:
						popKM();
						popKM();
						pushKM(JFloat);
					case Avm2Op.GET_LEX:
						var lnm = nameLocals[a];
						if (lnm == "Math") {
							pushKM(JMath);
						} else {
							var sl = cls.slotsByName.get(lnm);
							var vk = classifyVectorSlot(sl);
							var omL = isSlotObjectMark(module, sl, isDisplayCls);
							if (vk != JUnset) {
								var vb = registerVecBinding(false, sl.slotId, vk == JArrayInt ? JArrayInt : (vk == JVecInt ? JInt : JFloat));
								if (vb < 0) return false;
								pushKM(vk, vb);
							} else if (isSlotScalar(module, sl, isDisplayCls)) {
								pushKM((sl.typeCode == SwfAvm2Value.TYPE_INT || sl.typeCode == SwfAvm2Value.TYPE_BOOL) ? JInt : JFloat);
							} else if (omL >= 0) {
								rm.usesObjRegs = true;
								pushKM(JObj, omL);
							} else if ((isDisplayCls && isSupportedDisplayNumericProp(lnm)) || (sl != null && sl.typeCode == SwfAvm2Value.TYPE_ANY)) {
								pushKM(JFloat);
							} else {
								pushKM(JThisPropRef, internPropName(lnm));
							}
						}
					case Avm2Op.GET_PROP:
						if (nameStaticFlags[a] == 0) {
							popKM(); // idx
							var recvV = popKM();
							pushKM((recvV.k == JVecInt || recvV.k == JArrayInt) ? JInt : JFloat);
						} else {
							var pnm = nameLocals[a];
							var recvP = popKM();
							if (recvP.k == JVecInt || recvP.k == JVecFloat) {
								pushKM(JInt); // .length
							} else if (recvP.k == JMath) {
								pushKM(JFloat);
							} else if (recvP.k == JObj) {
								if ((recvP.m & OBJ_MARK_VERIFIED_LEAF) != 0) {
									var pCls0 = findClassByVtable(module, recvP.m & 0xFFFF);
									var pDisp0 = pCls0 != null && pCls0.isSubtypeOf("flash.display.DisplayObject");
									var pSl0 = (pCls0 != null && !pCls0.getters.exists(pnm) && (!pDisp0 || !isReservedDisplayProperty(pnm))) ? pCls0.slotsByName.get(pnm) : null;
									if (isSlotScalar(module, pSl0, pDisp0)) {
										pushKM((pSl0.typeCode == SwfAvm2Value.TYPE_INT || pSl0.typeCode == SwfAvm2Value.TYPE_BOOL) ? JInt : JFloat);
									} else {
										var pom0 = isSlotObjectMark(module, pSl0, false);
										if (pom0 >= 0) {
											rm.usesObjRegs = true;
											pushKM(JObj, pom0);
										} else {
											inferenceFailed = true;
										}
									}
								} else {
									inferenceFailed = true;
								}
							} else {
								var sl2 = cls.slotsByName.get(pnm);
								var vk2 = classifyVectorSlot(sl2);
								var om2 = isSlotObjectMark(module, sl2, isDisplayCls);
								if (vk2 != JUnset) {
									var vb2 = registerVecBinding(false, sl2.slotId, vk2 == JArrayInt ? JArrayInt : (vk2 == JVecInt ? JInt : JFloat));
									if (vb2 < 0) return false;
									pushKM(vk2, vb2);
								} else if (isSlotScalar(module, sl2, isDisplayCls)) {
									pushKM((sl2.typeCode == SwfAvm2Value.TYPE_INT || sl2.typeCode == SwfAvm2Value.TYPE_BOOL) ? JInt : JFloat);
								} else if (om2 >= 0) {
									rm.usesObjRegs = true;
									pushKM(JObj, om2);
								} else if ((isDisplayCls && isSupportedDisplayNumericProp(pnm)) || (sl2 != null && sl2.typeCode == SwfAvm2Value.TYPE_ANY)) {
									pushKM(JFloat);
								} else {
									pushKM(JThisPropRef, internPropName(pnm));
								}
							}
						}
					case Avm2Op.GET_SLOT:
						var sRecv0 = popKM();
						var sl3 = cls.slotsById.get(a);
						if (sRecv0.k != JThis) {
							inferenceFailed = true;
						} else {
							var vk3 = classifyVectorSlot(sl3);
							var om3 = isSlotObjectMark(module, sl3, isDisplayCls);
							if (vk3 != JUnset) {
								var vb3 = registerVecBinding(false, sl3.slotId, vk3 == JArrayInt ? JArrayInt : (vk3 == JVecInt ? JInt : JFloat));
								if (vb3 < 0) return false;
								pushKM(vk3, vb3);
							} else if (om3 >= 0) {
								rm.usesObjRegs = true;
								pushKM(JObj, om3);
							} else {
								pushKM(sl3 != null && (sl3.typeCode == SwfAvm2Value.TYPE_INT || sl3.typeCode == SwfAvm2Value.TYPE_BOOL) ? JInt : JFloat);
							}
						}
					case Avm2Op.SET_PROP:
						if (nameStaticFlags[a] == 0) {
							popKM();
							popKM();
							popKM();
						} else {
							popKM();
							popKM();
						}
					case Avm2Op.SET_SLOT:
						popKM();
						popKM();
					case Avm2Op.CALL_PROP:
						for (_ in 0...b)
							popKM();
						var crecv = popKM();
						var cnm = nameLocals[a];
						if (crecv.k == JMath) {
							if ((c & 1) != 0) pushKM(JFloat);
						} else if (crecv.k == JThis && nameToJitId.exists(cnm)) {
							var tid = nameToJitId.get(cnm);
							if ((c & 1) != 0) {
								var tm0 = allMethods[tid];
								if (tm0.retKind == JObj) {
									rm.usesObjRegs = true;
									pushKM(JObj, tm0.retObjMark);
								} else {
									pushKM(tm0.retKind == JFloat ? JFloat : JInt);
								}
							}
						} else if (crecv.k == JObj) {
							var objSig0 = resolveCrossObjCallSig(module, cls, candidates, crecv.m & 0xFFFF, cnm, b);
							if (objSig0 == null) {
								inferenceFailed = true;
							} else {
								rm.usesObjRegs = true;
								if ((c & 1) != 0) {
									if (objSig0.retKind == JObj)
										pushKM(JObj, objSig0.retObjMark);
									else
										pushKM(objSig0.retKind == JFloat ? JFloat : JInt);
								}
							}
						} else {
							if ((c & 1) != 0) pushKM(JFloat);
						}
					case Avm2Op.CALL_SUPER:
						for (_ in 0...b)
							popKM();
						popKM();
						var supId = nameToJitId.get(superCandKey(declCls, nameLocals[a]));
						if ((c & 1) != 0) {
							var sm0 = allMethods[supId];
							if (sm0.retKind == JObj) {
								rm.usesObjRegs = true;
								pushKM(JObj, sm0.retObjMark);
							} else {
								pushKM(sm0.retKind == JFloat ? JFloat : JInt);
							}
						}
					case Avm2Op.JUMP:
						if (b == Avm2Op.J_TRUE || b == Avm2Op.J_FALSE) {
							popKM();
						} else if (b != Avm2Op.J_ALWAYS) {
							popKM();
							popKM();
						}
					default:
				}
			}
		}
		if (inferenceFailed)
			return false;

		for (r in 1...numLocals)
			if (localKinds[r] == JUnset)
				localKinds[r] = JInt;

		// Allocate dedicated Int, Float, and Object-Pointer register files
		var nextIntReg = 0;
		var nextFloatReg = 0;
		var nextPtrReg = 0;
		inline function allocI():Int
			return nextIntReg++;
		inline function allocF():Int
			return nextFloatReg++;
		inline function allocP():Int {
			rm.usesObjRegs = true;
			return nextPtrReg++;
		}

		var localRegIdx:Array<Int> = [for (_ in 0...numLocals) -1];
		for (r in 1...numLocals) {
			var lk = localKinds[r];
			if (lk == JVecInt || lk == JVecFloat || lk == JArrayInt)
				localRegIdx[r] = -1;
			else if (lk == JObj)
				localRegIdx[r] = allocP();
			else
				localRegIdx[r] = lk == JFloat ? allocF() : allocI();
		}
		rm.numLocalIntRegs = nextIntReg;
		rm.numLocalFloatRegs = nextFloatReg;
		rm.numLocalPtrRegs = nextPtrReg;

		var maxSt = (body.maxStack > 0 ? body.maxStack : 2) + 4;
		var stackSlotI:Array<Int> = [for (_ in 0...maxSt) allocI()];
		var stackSlotF:Array<Int> = [for (_ in 0...maxSt) allocF()];
		var stackSlotP:Array<Int> = [for (_ in 0...maxSt) -1];
		var convTmpI1 = allocI();
		var convTmpI2 = allocI();
		var convTmpF1 = allocF();
		var convTmpF2 = allocF();
		var convTmpP1 = -1;
		var convTmpP2 = -1;
		inline function getStackSlotP(d:Int):Int {
			if (stackSlotP[d] < 0)
				stackSlotP[d] = allocP();
			return stackSlotP[d];
		}
		inline function getConvTmpP1():Int {
			if (convTmpP1 < 0)
				convTmpP1 = allocP();
			return convTmpP1;
		}
		inline function getConvTmpP2():Int {
			if (convTmpP2 < 0)
				convTmpP2 = allocP();
			return convTmpP2;
		}

		// Identify basic-block leaders & op gas counts
		var isLeader:Array<Bool> = [for (_ in 0...(opCount + 1)) false];
		isLeader[0] = true;
		isLeader[opCount] = true;
		for (pc in 0...opCount) {
			var base = pc << 2;
			var op = tape[base];
			if (op == Avm2Op.JUMP) {
				var target = tape[base + 1];
				if (target >= 0 && target <= opCount)
					isLeader[target] = true;
				if (pc + 1 <= opCount)
					isLeader[pc + 1] = true;
			} else if (op == Avm2Op.RET_VOID || op == Avm2Op.RET_VALUE) {
				if (pc + 1 <= opCount)
					isLeader[pc + 1] = true;
			}
		}

		var blockEndForLeader = new Map<Int, Int>();
		var curLeader = 0;
		for (pc in 1...(opCount + 1)) {
			if (isLeader[pc]) {
				blockEndForLeader.set(curLeader, pc);
				curLeader = pc;
			}
		}

		inline function emit4(op:Int, dst:Int, a:Int, b:Int):Int {
			var irPc = rm.code.length >> 2;
			rm.code.push(op);
			rm.code.push(dst);
			rm.code.push(a);
			rm.code.push(b);
			return irPc;
		}
		function addIntConst(v:Int):Int {
			var idx = rm.intConsts.indexOf(v);
			if (idx < 0) {
				idx = rm.intConsts.length;
				rm.intConsts.push(v);
			}
			return idx;
		}
		function addFloatConst(v:Float):Int {
			for (i in 0...rm.floatConsts.length) {
				if (rm.floatConsts[i] == v && !(Math.isNaN(v) != Math.isNaN(rm.floatConsts[i])))
					return i;
			}
			var idx = rm.floatConsts.length;
			rm.floatConsts.push(v);
			return idx;
		}

		var avmLeaderToIrPc = new Map<Int, Int>();
		var jumpFixups:Array<{irPc:Int, fieldOffset:Int, targetAvmPc:Int}> = [];

		var blockEntryStacks = new Map<Int, Array<{k:Int, m:Int}>>();
		blockEntryStacks.set(0, []);

		var evalStack:Array<{kind:Int, reg:Int, meta:Int}> = [];

		inline function topSlotI():Int
			return stackSlotI[evalStack.length];
		inline function topSlotF():Int
			return stackSlotF[evalStack.length];
		inline function topSlotP():Int
			return getStackSlotP(evalStack.length);
		inline function pushVal(k:Int, reg:Int, meta:Int = -1):Void {
			evalStack.push({kind: k, reg: reg, meta: meta});
		}
		function popVal():{kind:Int, reg:Int, meta:Int} {
			if (evalStack.length == 0) {
				emit4(RegOp.CONST_I, convTmpI1, addIntConst(0), 0);
				return {kind: JInt, reg: convTmpI1, meta: -1};
			}
			return evalStack.pop();
		}
		inline function isSymbolicKind(k:Int):Bool {
			return k == JThis || k == JMath || k == JThisPropRef || k == JVecInt || k == JVecFloat || k == JArrayInt || k == JStrConst;
		}
		inline function isNonScalarKind(k:Int):Bool {
			return k == JObj || isSymbolicKind(k);
		}
		function toIntReg(v:{kind:Int, reg:Int, meta:Int}, ?tmpSlot:Int):Int {
			if (isNonScalarKind(v.kind))
				return -1;
			if (v.kind == JInt || v.kind == JBool)
				return v.reg;
			var dst = tmpSlot != null ? tmpSlot : convTmpI1;
			emit4(RegOp.F2I, dst, v.reg, 0);
			return dst;
		}
		function toFloatReg(v:{kind:Int, reg:Int, meta:Int}, ?tmpSlot:Int):Int {
			if (isNonScalarKind(v.kind))
				return -1;
			if (v.kind == JFloat)
				return v.reg;
			var dst = tmpSlot != null ? tmpSlot : convTmpF1;
			emit4(RegOp.I2F, dst, v.reg, 0);
			return dst;
		}
		function toPtrReg(v:{kind:Int, reg:Int, meta:Int}, ?tmpSlot:Int):{reg:Int, mark:Int} {
			if (v.kind == JObj)
				return {reg: v.reg, mark: v.meta};
			if (v.kind == JThis) {
				var dstP = tmpSlot != null ? tmpSlot : getConvTmpP1();
				emit4(RegOp.THIS_P, dstP, 0, 0);
				return {reg: dstP, mark: selfObjMark};
			}
			return {reg: -1, mark: -1};
		}
		function flushEvalStackToCanonical():Array<{k:Int, m:Int}> {
			var kinds:Array<{k:Int, m:Int}> = [];
			for (d in 0...evalStack.length) {
				var it = evalStack[d];
				if (isSymbolicKind(it.kind)) {
					kinds.push({k: it.kind, m: it.meta});
					continue;
				}
				if (it.kind == JObj) {
					var canonP = getStackSlotP(d);
					if (it.reg != canonP)
						emit4(RegOp.MOV_P, canonP, it.reg, 0);
					evalStack[d] = {kind: JObj, reg: canonP, meta: it.meta};
					kinds.push({k: JObj, m: it.meta});
				} else if (it.kind == JFloat) {
					var canonF = stackSlotF[d];
					if (it.reg != canonF)
						emit4(RegOp.MOV_F, canonF, it.reg, 0);
					evalStack[d] = {kind: JFloat, reg: canonF, meta: -1};
					kinds.push({k: JFloat, m: -1});
				} else {
					var canonI = stackSlotI[d];
					if (it.reg != canonI)
						emit4(RegOp.MOV_I, canonI, it.reg, 0);
					evalStack[d] = {kind: it.kind, reg: canonI, meta: -1};
					kinds.push({k: it.kind, m: -1});
				}
			}
			return kinds;
		}

		function checkEntryStackMerge(targetAvm:Int, outKinds:Array<{k:Int, m:Int}>):Bool {
			if (!blockEntryStacks.exists(targetAvm)) {
				blockEntryStacks.set(targetAvm, outKinds);
				return true;
			}
			var prev = blockEntryStacks.get(targetAvm);
			if (prev.length != outKinds.length)
				return false;
			for (i in 0...prev.length) {
				// Symbolic operands (such as two different properties) have
				// no register to merge. Their identities must also agree.
				if (prev[i].k != outKinds[i].k || prev[i].m != outKinds[i].m)
					return false;
			}
			return true;
		}

		for (pc in 0...opCount) {
			if (isLeader[pc]) {
				// The unconditional edge already saved its outgoing stack.
				// Carrying it into the alternate arm creates a phantom value
				// at a ternary join. Only merge real fallthrough edges.
				var prev = (pc - 1) << 2;
				if (pc > 0 && tape[prev] != Avm2Op.RET_VOID && tape[prev] != Avm2Op.RET_VALUE
					&& !(tape[prev] == Avm2Op.JUMP && tape[prev + 2] == Avm2Op.J_ALWAYS)) {
					var fallKinds = flushEvalStackToCanonical();
					if (!checkEntryStackMerge(pc, fallKinds))
						return false;
				}
				evalStack = [];
				var entryKinds = blockEntryStacks.get(pc);
				if (entryKinds == null) {
					// A back edge discovered later must match this entry.
					blockEntryStacks.set(pc, []);
				} else {
					for (d in 0...entryKinds.length) {
						var ek = entryKinds[d].k;
						var em = entryKinds[d].m;
						evalStack.push({
							kind: ek,
							reg: ek == JFloat ? stackSlotF[d] : (ek == JObj ? getStackSlotP(d) : (isSymbolicKind(ek) ? -1 : stackSlotI[d])),
							meta: em
						});
					}
				}
				var endPc = blockEndForLeader.get(pc);
				var gasOps = endPc - pc;
				var lblIr = emit4(RegOp.LABEL, 0, gasOps, 0);
				avmLeaderToIrPc.set(pc, lblIr);
			}

			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			var c = tape[base + 3];

			switch (op) {
				case Avm2Op.NOP, Avm2Op.COERCE_ANY, Avm2Op.POP_SCOPE, Avm2Op.KILL_REG:
				case Avm2Op.GET_THIS:
					pushVal(JThis, -1, selfObjMark);
				case Avm2Op.PUSH_NULL:
					var rn = topSlotP();
					emit4(RegOp.CONST_NULL, rn, 0, 0);
					pushVal(JObj, rn, -2);
				case Avm2Op.COERCE_OBJECT:
					var coV = popVal();
					if (coV.kind != JObj && coV.kind != JThis)
						return false;
					pushVal(coV.kind, coV.reg, coV.meta);
				case Avm2Op.COERCE_TYPE:
					var ctV = popVal();
					var targetMark = classifyObjectTypeMark(module, strPool[a]);
					if (targetMark < 0 || (ctV.kind != JObj && ctV.kind != JThis))
						return false;
					var srcM = ctV.kind == JThis ? selfObjMark : ctV.meta;
					if (!isObjMarkCompatible(module, srcM, targetMark & 0xFFFF))
						return false;
					pushVal(ctV.kind, ctV.reg, srcM == -2 ? targetMark : srcM);
				case Avm2Op.FIND_PROP:
					var fnm2 = nameLocals[a];
					pushVal(fnm2 == "Math" ? JMath : JThis, -1, selfObjMark);
				case Avm2Op.PUSH_SCOPE, Avm2Op.POP:
					popVal();
				case Avm2Op.DUP:
					var top = popVal();
					pushVal(top.kind, top.reg, top.meta);
					if (isSymbolicKind(top.kind)) {
						pushVal(top.kind, -1, top.meta);
					} else if (top.kind == JObj) {
						var cpP = topSlotP();
						emit4(RegOp.MOV_P, cpP, top.reg, 0);
						pushVal(JObj, cpP, top.meta);
					} else if (top.kind == JFloat) {
						var cpF = topSlotF();
						emit4(RegOp.MOV_F, cpF, top.reg, 0);
						pushVal(JFloat, cpF);
					} else {
						var cpI = topSlotI();
						emit4(RegOp.MOV_I, cpI, top.reg, 0);
						pushVal(top.kind, cpI);
					}
				case Avm2Op.SWAP:
					var v2 = popVal();
					var v1 = popVal();
					var dBase = evalStack.length;
					if (v1.kind == v2.kind && !isSymbolicKind(v1.kind)) {
						if (v1.kind == JObj) {
							var tp = getConvTmpP1();
							var sp0 = getStackSlotP(dBase);
							var sp1 = getStackSlotP(dBase + 1);
							emit4(RegOp.MOV_P, tp, v1.reg, 0);
							emit4(RegOp.MOV_P, sp0, v2.reg, 0);
							emit4(RegOp.MOV_P, sp1, tp, 0);
							pushVal(JObj, sp0, v2.meta);
							pushVal(JObj, sp1, v1.meta);
						} else if (v1.kind == JFloat) {
							emit4(RegOp.MOV_F, convTmpF1, v1.reg, 0);
							emit4(RegOp.MOV_F, stackSlotF[dBase], v2.reg, 0);
							emit4(RegOp.MOV_F, stackSlotF[dBase + 1], convTmpF1, 0);
							pushVal(JFloat, stackSlotF[dBase]);
							pushVal(JFloat, stackSlotF[dBase + 1]);
						} else {
							emit4(RegOp.MOV_I, convTmpI1, v1.reg, 0);
							emit4(RegOp.MOV_I, stackSlotI[dBase], v2.reg, 0);
							emit4(RegOp.MOV_I, stackSlotI[dBase + 1], convTmpI1, 0);
							pushVal(v2.kind, stackSlotI[dBase]);
							pushVal(v1.kind, stackSlotI[dBase + 1]);
						}
					} else {
						pushVal(v2.kind, v2.reg, v2.meta);
						pushVal(v1.kind, v1.reg, v1.meta);
					}
				case Avm2Op.GET_LOCAL:
					if (a == 0) {
						pushVal(JThis, -1, selfObjMark);
					} else if (localKinds[a] == JVecInt || localKinds[a] == JVecFloat || localKinds[a] == JArrayInt) {
						if (localVecBind[a] < 0)
							return false;
						pushVal(localKinds[a], -1, localVecBind[a]);
					} else if (localKinds[a] == JObj) {
						pushVal(JObj, localRegIdx[a], localObjMarks[a]);
					} else {
						pushVal(localKinds[a], localRegIdx[a]);
					}
				case Avm2Op.SET_LOCAL:
					var sv = popVal();
					if (a > 0 && a < numLocals) {
						var lk2 = localKinds[a];
						if (lk2 == JVecInt || lk2 == JVecFloat || lk2 == JArrayInt) {
							if (sv.kind != lk2 || sv.meta != localVecBind[a])
								return false;
						} else if (lk2 == JObj) {
							var spInfo = toPtrReg(sv);
							if (spInfo.reg < 0)
								return false;
							if (!isObjMarkCompatible(module, spInfo.mark, localObjMarks[a] & 0xFFFF))
								return false;
							var lrP = localRegIdx[a];
							for (d in 0...evalStack.length) {
								if (evalStack[d].kind == JObj && evalStack[d].reg == lrP) {
									var bakP = getStackSlotP(d);
									emit4(RegOp.MOV_P, bakP, lrP, 0);
									evalStack[d] = {kind: JObj, reg: bakP, meta: evalStack[d].meta};
								}
							}
							var lastBaseP = rm.code.length - 4;
							if (spInfo.reg != lrP && lastBaseP >= 0 && isPtrWrite(rm.code[lastBaseP]) && rm.code[lastBaseP + 1] == spInfo.reg) {
								rm.code[lastBaseP + 1] = lrP;
							} else if (spInfo.reg != lrP) {
								emit4(RegOp.MOV_P, lrP, spInfo.reg, 0);
							}
						} else {
							if (isNonScalarKind(sv.kind))
								return false;
							var lr2 = localRegIdx[a];
							for (d in 0...evalStack.length) {
								if (evalStack[d].kind == lk2 && evalStack[d].reg == lr2) {
									if (lk2 == JFloat) {
										emit4(RegOp.MOV_F, stackSlotF[d], lr2, 0);
										evalStack[d] = {kind: JFloat, reg: stackSlotF[d], meta: -1};
									} else {
										emit4(RegOp.MOV_I, stackSlotI[d], lr2, 0);
										evalStack[d] = {kind: lk2, reg: stackSlotI[d], meta: -1};
									}
								}
							}
							if (lk2 == JFloat) {
								var sf = toFloatReg(sv);
								if (sf < 0) return false;
								var lastBase = rm.code.length - 4;
								if (sf != lr2 && lastBase >= 0 && isFloatAluWrite(rm.code[lastBase]) && rm.code[lastBase + 1] == sf) {
									rm.code[lastBase + 1] = lr2;
								} else if (sf != lr2) {
									emit4(RegOp.MOV_F, lr2, sf, 0);
								}
							} else {
								var si = toIntReg(sv);
								if (si < 0) return false;
								var lastBaseI = rm.code.length - 4;
								if (si != lr2 && lastBaseI >= 0 && isIntAluWrite(rm.code[lastBaseI]) && rm.code[lastBaseI + 1] == si) {
									rm.code[lastBaseI + 1] = lr2;
								} else if (si != lr2) {
									emit4(RegOp.MOV_I, lr2, si, 0);
								}
							}
						}
					}
				case Avm2Op.PUSH_INT:
					var ri = topSlotI();
					emit4(RegOp.CONST_I, ri, addIntConst(a), 0);
					pushVal(JInt, ri);
				case Avm2Op.PUSH_TRUE:
					var rt = topSlotI();
					emit4(RegOp.CONST_I, rt, addIntConst(1), 0);
					pushVal(JBool, rt);
				case Avm2Op.PUSH_FALSE:
					var rf = topSlotI();
					emit4(RegOp.CONST_I, rf, addIntConst(0), 0);
					pushVal(JBool, rf);
				case Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT:
					var rfl = topSlotF();
					emit4(RegOp.CONST_F, rfl, addFloatConst(floatPool[a]), 0);
					pushVal(JFloat, rfl);
				case Avm2Op.PUSH_NAN:
					var rnan = topSlotF();
					emit4(RegOp.CONST_F, rnan, addFloatConst(Math.NaN), 0);
					pushVal(JFloat, rnan);
				case Avm2Op.PUSH_STRING:
					pushVal(JStrConst, -1, a);
				case Avm2Op.OP_IINCR:
					var incSi = toIntReg(popVal());
					if (incSi < 0) return false;
					var c1I = convTmpI2;
					var outIncI = topSlotI();
					emit4(RegOp.CONST_I, c1I, addIntConst(1), 0);
					emit4(RegOp.ADD_I, outIncI, incSi, c1I);
					pushVal(JInt, outIncI);
				case Avm2Op.OP_IDECR:
					var decSi = toIntReg(popVal());
					if (decSi < 0) return false;
					var c1I2 = convTmpI2;
					var outDecI = topSlotI();
					emit4(RegOp.CONST_I, c1I2, addIntConst(1), 0);
					emit4(RegOp.SUB_I, outDecI, decSi, c1I2);
					pushVal(JInt, outDecI);
				case Avm2Op.INCR_LOCAL:
					if (a <= 0 || a >= numLocals) return false;
					var lrInc = localRegIdx[a];
					var lkInc = localKinds[a];
					if (lrInc < 0 || lkInc == JObj) return false;
					for (d in 0...evalStack.length) {
						if (evalStack[d].kind == lkInc && evalStack[d].reg == lrInc) {
							if (lkInc == JFloat) {
								emit4(RegOp.MOV_F, stackSlotF[d], lrInc, 0);
								evalStack[d] = {kind: JFloat, reg: stackSlotF[d], meta: -1};
							} else {
								emit4(RegOp.MOV_I, stackSlotI[d], lrInc, 0);
								evalStack[d] = {kind: lkInc, reg: stackSlotI[d], meta: -1};
							}
						}
					}
					if (lkInc == JFloat) {
						if (b != 0) {
							emit4(RegOp.F2I, convTmpI1, lrInc, 0);
							emit4(RegOp.INCR_I, convTmpI1, 0, 0);
							emit4(RegOp.I2F, lrInc, convTmpI1, 0);
						} else {
							var oneF = convTmpF2;
							emit4(RegOp.CONST_F, oneF, addFloatConst(1.0), 0);
							emit4(RegOp.ADD_F, lrInc, lrInc, oneF);
						}
					} else {
						emit4(RegOp.INCR_I, lrInc, 0, 0);
					}
				case Avm2Op.DECR_LOCAL:
					if (a <= 0 || a >= numLocals) return false;
					var lrDec = localRegIdx[a];
					var lkDec = localKinds[a];
					if (lrDec < 0 || lkDec == JObj) return false;
					for (d in 0...evalStack.length) {
						if (evalStack[d].kind == lkDec && evalStack[d].reg == lrDec) {
							if (lkDec == JFloat) {
								emit4(RegOp.MOV_F, stackSlotF[d], lrDec, 0);
								evalStack[d] = {kind: JFloat, reg: stackSlotF[d], meta: -1};
							} else {
								emit4(RegOp.MOV_I, stackSlotI[d], lrDec, 0);
								evalStack[d] = {kind: lkDec, reg: stackSlotI[d], meta: -1};
							}
						}
					}
					if (lkDec == JFloat) {
						if (b != 0) {
							emit4(RegOp.F2I, convTmpI1, lrDec, 0);
							emit4(RegOp.DECR_I, convTmpI1, 0, 0);
							emit4(RegOp.I2F, lrDec, convTmpI1, 0);
						} else {
							var oneF2 = convTmpF2;
							emit4(RegOp.CONST_F, oneF2, addFloatConst(1.0), 0);
							emit4(RegOp.SUB_F, lrDec, lrDec, oneF2);
						}
					} else {
						emit4(RegOp.DECR_I, lrDec, 0, 0);
					}
				case Avm2Op.CONVERT_INT:
					var cvI = popVal();
					var ci = toIntReg(cvI, topSlotI());
					if (ci < 0) return false;
					pushVal(JInt, ci);
				case Avm2Op.CONVERT_DOUBLE, Avm2Op.OP_UNPLUS:
					var cvF = popVal();
					var cf = toFloatReg(cvF, topSlotF());
					if (cf < 0) return false;
					pushVal(JFloat, cf);
				case Avm2Op.CONVERT_UINT:
					var cu = toIntReg(popVal());
					if (cu < 0) return false;
					var cuf = topSlotF();
					emit4(RegOp.U2F, cuf, cu, 0);
					pushVal(JFloat, cuf);
				case Avm2Op.CONVERT_BOOL:
					var cb = popVal();
					if (cb.kind == JObj && ((cb.meta & 0xFFFF) > 0 || cb.meta == -2)) {
						var znP = getConvTmpP2();
						var rOutP = topSlotI();
						emit4(RegOp.CONST_NULL, znP, 0, 0);
						emit4(RegOp.CMP_P, rOutP, cb.reg, znP | (RegOp.CC_NEQ << 24));
						pushVal(JBool, rOutP);
					} else {
						if (isNonScalarKind(cb.kind)) return false;
						var rOutB = topSlotI();
						if (cb.kind == JFloat) {
							var zf = convTmpF2;
							emit4(RegOp.CONST_F, zf, addFloatConst(0.0), 0);
							emit4(RegOp.CMP_F, rOutB, cb.reg, zf | (RegOp.CC_NEQ << 24));
						} else {
							var zi = convTmpI2;
							emit4(RegOp.CONST_I, zi, addIntConst(0), 0);
							emit4(RegOp.CMP_I, rOutB, cb.reg, zi | (RegOp.CC_NEQ << 24));
						}
						pushVal(JBool, rOutB);
					}
				case Avm2Op.OP_SIGN1, Avm2Op.OP_SIGN8, Avm2Op.OP_SIGN16:
					var sxi = toIntReg(popVal());
					if (sxi < 0) return false;
					var sxd = topSlotI();
					var sxOp = op == Avm2Op.OP_SIGN1 ? RegOp.SIGN1_I : (op == Avm2Op.OP_SIGN8 ? RegOp.SIGN8_I : RegOp.SIGN16_I);
					emit4(sxOp, sxd, sxi, 0);
					pushVal(JInt, sxd);
				case Avm2Op.MOPS_LI8, Avm2Op.MOPS_LI16, Avm2Op.MOPS_LI32:
					rm.usesDomainMemory = true;
					var mAddrI = toIntReg(popVal());
					if (mAddrI < 0) return false;
					var mDstI = topSlotI();
					var mOpI = op == Avm2Op.MOPS_LI8 ? RegOp.MOPS_LI8 : (op == Avm2Op.MOPS_LI16 ? RegOp.MOPS_LI16 : RegOp.MOPS_LI32);
					emit4(mOpI, mDstI, mAddrI, 0);
					pushVal(JInt, mDstI);
				case Avm2Op.MOPS_LF32, Avm2Op.MOPS_LF64:
					rm.usesDomainMemory = true;
					var mAddrF = toIntReg(popVal());
					if (mAddrF < 0) return false;
					var mDstF = topSlotF();
					emit4(op == Avm2Op.MOPS_LF32 ? RegOp.MOPS_LF32 : RegOp.MOPS_LF64, mDstF, mAddrF, 0);
					pushVal(JFloat, mDstF);
				case Avm2Op.MOPS_SI8, Avm2Op.MOPS_SI16, Avm2Op.MOPS_SI32:
					rm.usesDomainMemory = true;
					var sAddrI = toIntReg(popVal(), convTmpI2);
					var sValI = toIntReg(popVal(), convTmpI1);
					if (sAddrI < 0 || sValI < 0) return false;
					var sOpI = op == Avm2Op.MOPS_SI8 ? RegOp.MOPS_SI8 : (op == Avm2Op.MOPS_SI16 ? RegOp.MOPS_SI16 : RegOp.MOPS_SI32);
					emit4(sOpI, sAddrI, sValI, 0);
				case Avm2Op.MOPS_SF32, Avm2Op.MOPS_SF64:
					rm.usesDomainMemory = true;
					var sAddrF = toIntReg(popVal(), convTmpI2);
					var sValF = toFloatReg(popVal(), convTmpF1);
					if (sAddrF < 0 || sValF < 0) return false;
					emit4(op == Avm2Op.MOPS_SF32 ? RegOp.MOPS_SF32 : RegOp.MOPS_SF64, sAddrF, sValF, 0);
				case Avm2Op.OP_INEG:
					var ni = toIntReg(popVal());
					if (ni < 0) return false;
					var nd = topSlotI();
					emit4(RegOp.NEG_I, nd, ni, 0);
					pushVal(JInt, nd);
				case Avm2Op.OP_NEG:
					var nv = popVal();
					if (isNonScalarKind(nv.kind)) return false;
					var ndf = topSlotF();
					emit4(RegOp.NEG_F, ndf, toFloatReg(nv), 0);
					pushVal(JFloat, ndf);
				case Avm2Op.OP_INCR:
					var incF = toFloatReg(popVal());
					if (incF < 0) return false;
					var c1F = convTmpF2;
					var outInc = topSlotF();
					emit4(RegOp.CONST_F, c1F, addFloatConst(1.0), 0);
					emit4(RegOp.ADD_F, outInc, incF, c1F);
					pushVal(JFloat, outInc);
				case Avm2Op.OP_DECR:
					var decF = toFloatReg(popVal());
					if (decF < 0) return false;
					var c1F2 = convTmpF2;
					var outDec = topSlotF();
					emit4(RegOp.CONST_F, c1F2, addFloatConst(1.0), 0);
					emit4(RegOp.SUB_F, outDec, decF, c1F2);
					pushVal(JFloat, outDec);
				case Avm2Op.OP_BITNOT:
					var bi = toIntReg(popVal());
					if (bi < 0) return false;
					var bd = topSlotI();
					emit4(RegOp.BITNOT_I, bd, bi, 0);
					pushVal(JInt, bd);
				case Avm2Op.OP_NOT:
					var nb = popVal();
					if (nb.kind == JObj && ((nb.meta & 0xFFFF) > 0 || nb.meta == -2)) {
						var znP2 = getConvTmpP2();
						var ndbP = topSlotI();
						emit4(RegOp.CONST_NULL, znP2, 0, 0);
						emit4(RegOp.CMP_P, ndbP, nb.reg, znP2 | (RegOp.CC_EQ << 24));
						pushVal(JBool, ndbP);
					} else {
						if (isNonScalarKind(nb.kind)) return false;
						var ndb = topSlotI();
						if (nb.kind == JFloat) {
							var zf2 = convTmpF2;
							emit4(RegOp.CONST_F, zf2, addFloatConst(0.0), 0);
							emit4(RegOp.CMP_F, ndb, nb.reg, zf2 | (RegOp.CC_EQ << 24));
						} else {
							emit4(RegOp.NOT_B, ndb, nb.reg, 0);
						}
						pushVal(JBool, ndb);
					}
				case Avm2Op.OP_USHR:
					var rhsU = toIntReg(popVal(), convTmpI2);
					var lhsU = toIntReg(popVal(), convTmpI1);
					if (lhsU < 0 || rhsU < 0) return false;
					if (truncatesSum(pc)) {
						var dstU = topSlotI();
						emit4(RegOp.USHR_I, dstU, lhsU, rhsU);
						pushVal(JInt, dstU);
					} else {
						emit4(RegOp.USHR_I, convTmpI1, lhsU, rhsU);
						var dstUF = topSlotF();
						emit4(RegOp.U2F, dstUF, convTmpI1, 0);
						pushVal(JFloat, dstUF);
					}
				case Avm2Op.OP_IADD, Avm2Op.OP_ISUB, Avm2Op.OP_IMUL,
					Avm2Op.OP_SHL, Avm2Op.OP_SHR,
					Avm2Op.OP_AND, Avm2Op.OP_OR, Avm2Op.OP_XOR:
					var rhsI = toIntReg(popVal(), convTmpI2);
					var lhsI = toIntReg(popVal(), convTmpI1);
					if (lhsI < 0 || rhsI < 0) return false;
					var dstI = topSlotI();
					var rop = switch (op) {
						case Avm2Op.OP_IADD: RegOp.ADD_I;
						case Avm2Op.OP_ISUB: RegOp.SUB_I;
						case Avm2Op.OP_IMUL: RegOp.MUL_I;
						case Avm2Op.OP_SHL: RegOp.SHL_I;
						case Avm2Op.OP_SHR: RegOp.SHR_I;
						case Avm2Op.OP_AND: RegOp.AND_I;
						case Avm2Op.OP_OR: RegOp.OR_I;
						default: RegOp.XOR_I;
					};
					emit4(rop, dstI, lhsI, rhsI);
					pushVal(JInt, dstI);
				case Avm2Op.OP_ADD, Avm2Op.OP_SUB, Avm2Op.OP_MUL:
					var rv = popVal();
					var lv = popVal();
					if (isNonScalarKind(lv.kind) || isNonScalarKind(rv.kind))
						return false;
					if (op != Avm2Op.OP_MUL && lv.kind == JInt && rv.kind == JInt && truncatesSum(pc)) {
						var di = topSlotI();
						var iop = op == Avm2Op.OP_ADD ? RegOp.ADD_I : RegOp.SUB_I;
						emit4(iop, di, lv.reg, rv.reg);
						pushVal(JInt, di);
					} else {
						var lf = toFloatReg(lv, convTmpF1);
						var rf2 = toFloatReg(rv, convTmpF2);
						var df = topSlotF();
						var fop = op == Avm2Op.OP_ADD ? RegOp.ADD_F : (op == Avm2Op.OP_SUB ? RegOp.SUB_F : RegOp.MUL_F);
						emit4(fop, df, lf, rf2);
						pushVal(JFloat, df);
					}
				case Avm2Op.OP_DIV, Avm2Op.OP_MOD:
					var rvD = popVal();
					var lvD = popVal();
					if (op == Avm2Op.OP_MOD && lvD.kind == JInt && rvD.kind == JInt && pc + 1 < opCount) {
						var nextModOp = tape[(pc + 1) << 2];
						if (nextModOp == Avm2Op.CONVERT_INT || nextModOp == Avm2Op.CONVERT_UINT || nextModOp == Avm2Op.OP_BITNOT) {
							var dModI = topSlotI();
							emit4(RegOp.MOD_I, dModI, lvD.reg, rvD.reg);
							pushVal(JInt, dModI);
							continue;
						}
					}
					var rvf = toFloatReg(rvD, convTmpF2);
					var lvf = toFloatReg(lvD, convTmpF1);
					if (lvf < 0 || rvf < 0) return false;
					var df2 = topSlotF();
					emit4(op == Avm2Op.OP_DIV ? RegOp.DIV_F : RegOp.MOD_F, df2, lvf, rvf);
					pushVal(JFloat, df2);
				case Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ, Avm2Op.OP_LT, Avm2Op.OP_LTE, Avm2Op.OP_GT, Avm2Op.OP_GTE:
					var rc = popVal();
					var lc = popVal();
					if ((op == Avm2Op.OP_EQ || op == Avm2Op.OP_PHYSEQ)
						&& (lc.kind == JObj || lc.kind == JThis) && (rc.kind == JObj || rc.kind == JThis)) {
						var lpInfo = toPtrReg(lc, getConvTmpP1());
						var rpInfo = toPtrReg(rc, getConvTmpP2());
						if (lpInfo.reg < 0 || rpInfo.reg < 0) return false;
						var cmpDstP = topSlotI();
						emit4(RegOp.CMP_P, cmpDstP, lpInfo.reg, rpInfo.reg | (RegOp.CC_EQ << 24));
						pushVal(JBool, cmpDstP);
					} else {
						if (isNonScalarKind(lc.kind) || isNonScalarKind(rc.kind))
							return false;
						var cc = switch (op) {
							case Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ: RegOp.CC_EQ;
							case Avm2Op.OP_LT: RegOp.CC_LT;
							case Avm2Op.OP_LTE: RegOp.CC_LTE;
							case Avm2Op.OP_GT: RegOp.CC_GT;
							default: RegOp.CC_GTE;
						};
						var cmpDst = topSlotI();
						if ((lc.kind == JInt || lc.kind == JBool) && (rc.kind == JInt || rc.kind == JBool)) {
							emit4(RegOp.CMP_I, cmpDst, lc.reg, rc.reg | (cc << 24));
						} else {
							var lcf = toFloatReg(lc, convTmpF1);
							var rcf = toFloatReg(rc, convTmpF2);
							emit4(RegOp.CMP_F, cmpDst, lcf, rcf | (cc << 24));
						}
						pushVal(JBool, cmpDst);
					}
				case Avm2Op.GET_LEX:
					var lName = nameLocals[a];
					if (lName == "Math") {
						pushVal(JMath, -1);
					} else {
						var slotL = cls.slotsByName.get(lName);
						var vkL = classifyVectorSlot(slotL);
						var omLex = isSlotObjectMark(module, slotL, isDisplayCls);
						if (vkL != JUnset) {
							var vbL = registerVecBinding(false, slotL.slotId, vkL == JArrayInt ? JArrayInt : (vkL == JVecInt ? JInt : JFloat));
							if (vbL < 0) return false;
							pushVal(vkL, -1, vbL);
						} else if (isSlotScalar(module, slotL, isDisplayCls)) {
							if (slotL.typeCode == SwfAvm2Value.TYPE_INT || slotL.typeCode == SwfAvm2Value.TYPE_BOOL) {
								var sri = topSlotI();
								emit4(RegOp.GET_SLOT_I, sri, slotL.slotId, 0);
								pushVal(slotL.typeCode == SwfAvm2Value.TYPE_BOOL ? JBool : JInt, sri);
							} else {
								var srf = topSlotF();
								emit4(RegOp.GET_SLOT_F, srf, slotL.slotId, 0);
								pushVal(JFloat, srf);
							}
						} else if (omLex >= 0) {
							var srp = topSlotP();
							emit4(RegOp.GET_SLOT_O, srp, slotL.slotId, 0);
							pushVal(JObj, srp, omLex);
						} else if ((isDisplayCls && isSupportedDisplayNumericProp(lName)) || (slotL != null && slotL.typeCode == SwfAvm2Value.TYPE_ANY)) {
							rm.hasHostOps = true;
							var zF = convTmpF2;
							emit4(RegOp.CONST_F, zF, addFloatConst(0.0), 0);
							var hDst = topSlotF();
							var pId = internPropName(lName);
							emit4(RegOp.HOST_OP_F, hDst, JitHostOp.GET_THIS_NUM | (pId << 8), zF | (zF << 16));
							pushVal(JFloat, hDst);
						} else if (!cls.getters.exists(lName)) {
							pushVal(JThisPropRef, -1, internPropName(lName));
						} else {
							return false;
						}
					}
				case Avm2Op.GET_PROP:
					if (nameStaticFlags[a] == 0) {
						var idxV = popVal();
						var vecV = popVal();
						if (vecV.kind != JVecInt && vecV.kind != JVecFloat && vecV.kind != JArrayInt)
							return false;
						var idxReg = toIntReg(idxV, convTmpI1);
						if (idxReg < 0 || vecV.meta < 0)
							return false;
						if (vecV.kind == JArrayInt) {
							var adI = topSlotI();
							emit4(RegOp.ARR_GET_I, adI, idxReg, vecV.meta);
							pushVal(JInt, adI);
						} else if (vecV.kind == JVecInt) {
							var vdI = topSlotI();
							emit4(RegOp.VEC_GET_I, vdI, idxReg, vecV.meta);
							pushVal(JInt, vdI);
						} else {
							var vdF = topSlotF();
							emit4(RegOp.VEC_GET_F, vdF, idxReg, vecV.meta);
							pushVal(JFloat, vdF);
						}
					} else {
						var pName = nameLocals[a];
						var recvG = popVal();
						if (recvG.kind == JVecInt || recvG.kind == JVecFloat) {
							if (pName != "length" || recvG.meta < 0)
								return false;
							var lenDst = topSlotI();
							emit4(RegOp.VEC_LEN, lenDst, recvG.meta, 0);
							pushVal(JInt, lenDst);
						} else if (recvG.kind == JMath) {
							if (!isMathConstant(pName))
								return false;
							var mcDst = topSlotF();
							emit4(RegOp.CONST_F, mcDst, addFloatConst(mathConstantVal(pName)), 0);
							pushVal(JFloat, mcDst);
						} else if (recvG.kind == JObj) {
							if ((recvG.meta & OBJ_MARK_VERIFIED_LEAF) == 0)
								return false;
							var peerCls = findClassByVtable(module, recvG.meta & 0xFFFF);
							var peerIsDisp = peerCls != null && peerCls.isSubtypeOf("flash.display.DisplayObject");
							if (peerCls == null || peerCls.getters.exists(pName) || (peerIsDisp && isReservedDisplayProperty(pName)))
								return false;
							var peerSlot = peerCls.slotsByName.get(pName);
							if (isSlotScalar(module, peerSlot, peerIsDisp)) {
								if (peerSlot.typeCode == SwfAvm2Value.TYPE_INT || peerSlot.typeCode == SwfAvm2Value.TYPE_BOOL) {
									var psI = topSlotI();
									emit4(RegOp.GET_OBJ_SLOT_I, psI, recvG.reg, peerSlot.slotId);
									pushVal(peerSlot.typeCode == SwfAvm2Value.TYPE_BOOL ? JBool : JInt, psI);
								} else {
									var psF = topSlotF();
									emit4(RegOp.GET_OBJ_SLOT_F, psF, recvG.reg, peerSlot.slotId);
									pushVal(JFloat, psF);
								}
							} else {
								var pom = isSlotObjectMark(module, peerSlot, false);
								if (pom < 0)
									return false;
								var psP = topSlotP();
								emit4(RegOp.GET_OBJ_SLOT_O, psP, recvG.reg, peerSlot.slotId);
								pushVal(JObj, psP, pom);
							}
						} else if (recvG.kind == JThis) {
							var slotP = cls.slotsByName.get(pName);
							var vkP = classifyVectorSlot(slotP);
							var omP = isSlotObjectMark(module, slotP, isDisplayCls);
							if (vkP != JUnset) {
								var vbP = registerVecBinding(false, slotP.slotId, vkP == JArrayInt ? JArrayInt : (vkP == JVecInt ? JInt : JFloat));
								if (vbP < 0) return false;
								pushVal(vkP, -1, vbP);
							} else if (isSlotScalar(module, slotP, isDisplayCls)) {
								if (slotP.typeCode == SwfAvm2Value.TYPE_INT || slotP.typeCode == SwfAvm2Value.TYPE_BOOL) {
									var sri2 = topSlotI();
									emit4(RegOp.GET_SLOT_I, sri2, slotP.slotId, 0);
									pushVal(slotP.typeCode == SwfAvm2Value.TYPE_BOOL ? JBool : JInt, sri2);
								} else {
									var srf2 = topSlotF();
									emit4(RegOp.GET_SLOT_F, srf2, slotP.slotId, 0);
									pushVal(JFloat, srf2);
								}
							} else if (omP >= 0) {
								var srp2 = topSlotP();
								emit4(RegOp.GET_SLOT_O, srp2, slotP.slotId, 0);
								pushVal(JObj, srp2, omP);
							} else if ((isDisplayCls && isSupportedDisplayNumericProp(pName)) || (slotP != null && slotP.typeCode == SwfAvm2Value.TYPE_ANY)) {
								rm.hasHostOps = true;
								var zF2 = convTmpF2;
								emit4(RegOp.CONST_F, zF2, addFloatConst(0.0), 0);
								var hDst2 = topSlotF();
								var pId2 = internPropName(pName);
								emit4(RegOp.HOST_OP_F, hDst2, JitHostOp.GET_THIS_NUM | (pId2 << 8), zF2 | (zF2 << 16));
								pushVal(JFloat, hDst2);
							} else if (!cls.getters.exists(pName)) {
								pushVal(JThisPropRef, -1, internPropName(pName));
							} else {
								return false;
							}
						} else {
							return false;
						}
					}
				case Avm2Op.GET_SLOT:
					var recvS = popVal();
					if (recvS.kind != JThis)
						return false;
					var slotS = cls.slotsById.get(a);
					if (slotS == null)
						return false;
					var vkS = classifyVectorSlot(slotS);
					var omS = isSlotObjectMark(module, slotS, isDisplayCls);
					if (vkS != JUnset) {
						var vbS = registerVecBinding(false, slotS.slotId, vkS == JArrayInt ? JArrayInt : (vkS == JVecInt ? JInt : JFloat));
						if (vbS < 0) return false;
						pushVal(vkS, -1, vbS);
					} else if (omS >= 0) {
						var srp3 = topSlotP();
						emit4(RegOp.GET_SLOT_O, srp3, slotS.slotId, 0);
						pushVal(JObj, srp3, omS);
					} else if (slotS.typeCode == SwfAvm2Value.TYPE_INT || slotS.typeCode == SwfAvm2Value.TYPE_BOOL) {
						var sri3 = topSlotI();
						emit4(RegOp.GET_SLOT_I, sri3, slotS.slotId, 0);
						pushVal(slotS.typeCode == SwfAvm2Value.TYPE_BOOL ? JBool : JInt, sri3);
					} else {
						var srf3 = topSlotF();
						emit4(RegOp.GET_SLOT_F, srf3, slotS.slotId, 0);
						pushVal(JFloat, srf3);
					}
				case Avm2Op.SET_PROP:
					if (nameStaticFlags[a] == 0) {
						var valW = popVal();
						var idxW = popVal();
						var vecW = popVal();
						if (vecW.kind != JVecInt && vecW.kind != JVecFloat && vecW.kind != JArrayInt)
							return false;
						var idxRegW = toIntReg(idxW, convTmpI1);
						if (idxRegW < 0 || vecW.meta < 0)
							return false;
						rm.hasVecWrite = true;
						if (vecW.kind == JArrayInt) {
							var valArrI = toIntReg(valW, convTmpI2);
							if (valArrI < 0) return false;
							emit4(RegOp.ARR_SET_I, idxRegW, valArrI, vecW.meta);
						} else if (vecW.kind == JVecInt) {
							var valRegI = toIntReg(valW, convTmpI2);
							if (valRegI < 0) return false;
							emit4(RegOp.VEC_SET_I, idxRegW, valRegI, vecW.meta);
						} else {
							var valRegF = toFloatReg(valW, convTmpF1);
							if (valRegF < 0) return false;
							emit4(RegOp.VEC_SET_F, idxRegW, valRegF, vecW.meta);
						}
					} else {
						var sval = popVal();
						var wrecv = popVal();
						var wName = nameLocals[a];
						if (wrecv.kind == JObj) {
							if ((wrecv.meta & OBJ_MARK_VERIFIED_LEAF) == 0)
								return false;
							var wpCls = findClassByVtable(module, wrecv.meta & 0xFFFF);
							var wpIsDisp = wpCls != null && wpCls.isSubtypeOf("flash.display.DisplayObject");
							if (wpCls == null || wpCls.setters.exists(wName) || (wpIsDisp && isReservedDisplayProperty(wName)))
								return false;
							var wpSlot = wpCls.slotsByName.get(wName);
							if (wpSlot == null || wpSlot.isConst)
								return false;
							if (isSlotScalar(module, wpSlot, wpIsDisp)) {
								if (wpSlot.typeCode == SwfAvm2Value.TYPE_INT || wpSlot.typeCode == SwfAvm2Value.TYPE_BOOL) {
									var psvi = toIntReg(sval);
									if (psvi < 0) return false;
									var pwtag = wpSlot.typeCode == SwfAvm2Value.TYPE_BOOL ? SwfAvm2Value.TAG_BOOL : SwfAvm2Value.TAG_INT;
									emit4(RegOp.SET_OBJ_SLOT_I, wrecv.reg, psvi, (wpSlot.slotId & 0xFFFF) | (pwtag << 16));
								} else {
									var psvf = toFloatReg(sval);
									if (psvf < 0) return false;
									emit4(RegOp.SET_OBJ_SLOT_F, wrecv.reg, psvf, wpSlot.slotId & 0xFFFF);
								}
							} else {
								var wpom = isSlotObjectMark(module, wpSlot, false);
								if (wpom < 0) return false;
								var psvp = toPtrReg(sval, getConvTmpP1());
								if (psvp.reg < 0 || !isObjMarkCompatible(module, psvp.mark, wpom & 0xFFFF))
									return false;
								emit4(RegOp.SET_OBJ_SLOT_O, wrecv.reg, psvp.reg, wpSlot.slotId & 0xFFFF);
							}
						} else if (wrecv.kind == JThis) {
							var wslot = cls.slotsByName.get(wName);
							var wom = (wslot != null && !wslot.isConst) ? isSlotObjectMark(module, wslot, isDisplayCls) : -1;
							if (isSlotScalar(module, wslot, isDisplayCls)) {
								if (isNonScalarKind(sval.kind)) return false;
								rm.recordWrittenSlot(wslot.slotId);
								if (wslot.typeCode == SwfAvm2Value.TYPE_INT || wslot.typeCode == SwfAvm2Value.TYPE_BOOL) {
									var svi = toIntReg(sval);
									if (svi < 0) return false;
									var wtag = wslot.typeCode == SwfAvm2Value.TYPE_BOOL ? SwfAvm2Value.TAG_BOOL : SwfAvm2Value.TAG_INT;
									emit4(RegOp.SET_SLOT_I, wslot.slotId, svi, wtag);
								} else {
									var svf = toFloatReg(sval);
									if (svf < 0) return false;
									emit4(RegOp.SET_SLOT_F, wslot.slotId, svf, SwfAvm2Value.TAG_FLOAT);
								}
							} else if (wom >= 0) {
								var svp0 = toPtrReg(sval, getConvTmpP1());
								if (svp0.reg < 0 || !isObjMarkCompatible(module, svp0.mark, wom & 0xFFFF))
									return false;
								rm.recordWrittenSlot(wslot.slotId);
								emit4(RegOp.SET_SLOT_O, wslot.slotId, svp0.reg, 0);
							} else if (!isNonScalarKind(sval.kind) && ((isDisplayCls && isWritableDisplayNumericProp(wName))
								|| (wslot != null && wslot.typeCode == SwfAvm2Value.TYPE_ANY)
								|| (wslot == null && !cls.isSealed && !cls.setters.exists(wName)))) {
								rm.hasHostOps = true;
								rm.writesAnySlot = true;
								var svfH = toFloatReg(sval, convTmpF1);
								var zFH = convTmpF2;
								emit4(RegOp.CONST_F, zFH, addFloatConst(0.0), 0);
								var wpId = internPropName(wName);
								emit4(RegOp.HOST_OP_F, convTmpF1, JitHostOp.SET_THIS_NUM | (wpId << 8), svfH | (zFH << 16));
							} else {
								return false;
							}
						} else {
							return false;
						}
					}
				case Avm2Op.SET_SLOT:
					var svalS = popVal();
					var wrecvS = popVal();
					if (wrecvS.kind != JThis)
						return false;
					var wslotS = cls.slotsById.get(a);
					if (wslotS == null || wslotS.isConst)
						return false;
					var womS = isSlotObjectMark(module, wslotS, isDisplayCls);
					if (isSlotScalar(module, wslotS, isDisplayCls)) {
						if (isNonScalarKind(svalS.kind)) return false;
						rm.recordWrittenSlot(wslotS.slotId);
						if (wslotS.typeCode == SwfAvm2Value.TYPE_INT || wslotS.typeCode == SwfAvm2Value.TYPE_BOOL) {
							var sviS = toIntReg(svalS);
							if (sviS < 0) return false;
							var wtagS = wslotS.typeCode == SwfAvm2Value.TYPE_BOOL ? SwfAvm2Value.TAG_BOOL : SwfAvm2Value.TAG_INT;
							emit4(RegOp.SET_SLOT_I, wslotS.slotId, sviS, wtagS);
						} else {
							var svfS = toFloatReg(svalS);
							if (svfS < 0) return false;
							emit4(RegOp.SET_SLOT_F, wslotS.slotId, svfS, SwfAvm2Value.TAG_FLOAT);
						}
					} else if (womS >= 0) {
						var svpS = toPtrReg(svalS, getConvTmpP1());
						if (svpS.reg < 0 || !isObjMarkCompatible(module, svpS.mark, womS & 0xFFFF))
							return false;
						rm.recordWrittenSlot(wslotS.slotId);
						emit4(RegOp.SET_SLOT_O, wslotS.slotId, svpS.reg, 0);
					} else {
						return false;
					}
				case Avm2Op.CALL_PROP, Avm2Op.CALL_SUPER:
					var rawArgs:Array<{kind:Int, reg:Int, meta:Int}> = [];
					for (_ in 0...b)
						rawArgs.push(popVal());
					rawArgs.reverse();
					var callRecv = popVal();
					var callName = nameLocals[a];
					var wantVal = (c & 1) != 0;

					var selfTargetKey:Null<String> = null;
					if (op == Avm2Op.CALL_SUPER) {
						if (callRecv.kind != JThis) return false;
						selfTargetKey = superCandKey(declCls, callName);
					} else if (callRecv.kind == JThis && nameToJitId.exists(callName)) {
						selfTargetKey = callName;
					}

					if (selfTargetKey != null && nameToJitId.exists(selfTargetKey)) {
						var targetId = nameToJitId.get(selfTargetKey);
						var targetMeth = allMethods[targetId];
						if (targetMeth.paramKinds.length != b || !isAllJitCallParams(targetMeth.paramKinds))
							return false;
						var coercedRegs:Array<Int> = [];
						for (pi in 0...b) {
							var pk = targetMeth.paramKinds[pi];
							if (pk == JObj) {
								var pArg = toPtrReg(rawArgs[pi], getStackSlotP(evalStack.length + pi));
								if (pArg.reg < 0 || !isObjMarkCompatible(module, pArg.mark, targetMeth.paramStaticMarks[pi] & 0xFFFF))
									return false;
								coercedRegs.push(pArg.reg);
							} else {
								if (isNonScalarKind(rawArgs[pi].kind))
									return false;
								var ar = pk == JFloat ? toFloatReg(rawArgs[pi], stackSlotF[evalStack.length + pi])
									: toIntReg(rawArgs[pi], stackSlotI[evalStack.length + pi]);
								if (ar < 0) return false;
								coercedRegs.push(ar);
							}
						}
						var callSiteIdx = rm.callArgs.length;
						rm.callArgs.push(coercedRegs);
						rm.callObjLeafTargets.push(null);
						var callDst = -1;
						if (wantVal) {
							if (targetMeth.retKind == JObj) {
								callDst = topSlotP();
								pushVal(JObj, callDst, targetMeth.retObjMark);
							} else if (targetMeth.retKind == JFloat) {
								callDst = topSlotF();
								pushVal(JFloat, callDst);
							} else {
								callDst = topSlotI();
								pushVal(targetMeth.retKind == JBool ? JBool : JInt, callDst);
							}
						} else if (!targetMeth.usesObjRegs && targetMeth.retKind != JObj) {
							callDst = targetMeth.retKind == JFloat ? topSlotF() : topSlotI();
						}
						emit4(RegOp.CALL_SELF, callDst, targetId, callSiteIdx);
					} else if (op == Avm2Op.CALL_PROP && callRecv.kind == JObj) {
						var objSig = resolveCrossObjCallSig(module, cls, candidates, callRecv.meta & 0xFFFF, callName, b);
						if (objSig == null)
							return false;
						var coercedObjArgs:Array<Int> = [];
						for (pi in 0...b) {
							var pkO = objSig.paramKinds[pi];
							if (pkO == JObj) {
								var pArgO = toPtrReg(rawArgs[pi], getStackSlotP(evalStack.length + pi));
								if (pArgO.reg < 0 || !isObjMarkCompatible(module, pArgO.mark, objSig.paramStaticMarks[pi] & 0xFFFF))
									return false;
								coercedObjArgs.push(pArgO.reg);
							} else {
								if (isNonScalarKind(rawArgs[pi].kind))
									return false;
								var arO = pkO == JFloat ? toFloatReg(rawArgs[pi], stackSlotF[evalStack.length + pi])
									: toIntReg(rawArgs[pi], stackSlotI[evalStack.length + pi]);
								if (arO < 0) return false;
								coercedObjArgs.push(arO);
							}
						}
						var objSiteIdx = rm.callArgs.length;
						rm.callArgs.push(coercedObjArgs);
						var leafTgt:Null<{sameClsName:Null<String>, extRm:Null<SwfRegMethod>}> = null;
						if ((callRecv.meta & OBJ_MARK_VERIFIED_LEAF) != 0) {
							var recvVt = callRecv.meta & 0xFFFF;
							if (recvVt == cls.vtableId) {
								leafTgt = {sameClsName: callName, extRm: null};
							} else {
								var rCls = findClassByVtable(module, recvVt);
								if (rCls != null && rCls.jitModule != null && rCls.jitModule.isSljitNative) {
									for (cm in rCls.jitModule.methods) {
										if (!cm.isSyntheticSuper && cm.name == callName) {
											leafTgt = {sameClsName: null, extRm: cm};
											break;
										}
									}
								}
							}
						}
						rm.callObjLeafTargets.push(leafTgt);
						var objCallDst = -1;
						if (wantVal) {
							if (objSig.retKind == JObj) {
								objCallDst = topSlotP();
								pushVal(JObj, objCallDst, objSig.retObjMark);
							} else if (objSig.retKind == JFloat) {
								objCallDst = topSlotF();
								pushVal(JFloat, objCallDst);
							} else if (objSig.retKind != JVoid) {
								objCallDst = topSlotI();
								pushVal(objSig.retKind == JBool ? JBool : JInt, objCallDst);
							} else {
								return false;
							}
						}
						var tNameId = internMethodName(callName);
						emit4(RegOp.CALL_OBJ, objCallDst, callRecv.reg, ((tNameId & 0xFFFF) << 16) | (objSiteIdx & 0xFFFF));
					} else if (op == Avm2Op.CALL_PROP && callRecv.kind == JMath && isMathIntrinsic(callName, b)) {
						for (ma in rawArgs)
							if (isNonScalarKind(ma.kind))
								return false;
						var mDst = topSlotF();
						if (callName == "random" && b == 0) {
							rm.hasHostOps = true;
							var zFR = convTmpF2;
							emit4(RegOp.CONST_F, zFR, addFloatConst(0.0), 0);
							emit4(RegOp.HOST_OP_F, mDst, JitHostOp.MATH_RANDOM, zFR | (zFR << 16));
						} else if (callName == "round" && b == 1) {
							rm.hasHostOps = true;
							var rx = toFloatReg(rawArgs[0], convTmpF1);
							var zFR2 = convTmpF2;
							emit4(RegOp.CONST_F, zFR2, addFloatConst(0.0), 0);
							emit4(RegOp.HOST_OP_F, mDst, JitHostOp.MATH_ROUND, rx | (zFR2 << 16));
						} else if (callName == "abs" && b == 1) {
							var ax = toFloatReg(rawArgs[0], convTmpF1);
							emit4(RegOp.MATH_ABS_F, mDst, ax, 0);
						} else if ((callName == "min" || callName == "max") && b == 2) {
							var mx1 = toFloatReg(rawArgs[0], convTmpF1);
							var mx2 = toFloatReg(rawArgs[1], convTmpF2);
							emit4(callName == "min" ? RegOp.MATH_MIN_F : RegOp.MATH_MAX_F, mDst, mx1, mx2);
						} else if (b == 1) {
							var uCode = getMathUnaryCode(callName);
							if (uCode < 0) return false;
							var ux = toFloatReg(rawArgs[0], convTmpF1);
							emit4(RegOp.MATH_UNARY_F, mDst, ux, uCode);
						} else if (b == 2) {
							var bCode = callName == "atan2" ? NAT_ATAN2 : (callName == "pow" ? NAT_POW : -1);
							if (bCode < 0) return false;
							var bx1 = toFloatReg(rawArgs[0], convTmpF1);
							var bx2 = toFloatReg(rawArgs[1], convTmpF2);
							emit4(RegOp.MATH_BINARY_F, mDst, bx1, bx2 | (bCode << 24));
						} else {
							return false;
						}
						if (wantVal)
							pushVal(JFloat, mDst);
					} else if (op == Avm2Op.CALL_PROP && b <= 2 && (callRecv.kind == JThis || callRecv.kind == JThisPropRef)) {
						var argIsStr0 = b >= 1 && rawArgs[0].kind == JStrConst;
						var argIsStr1 = b >= 2 && rawArgs[1].kind == JStrConst;
						for (ai in 0...b) {
							var ak = rawArgs[ai].kind;
							if (ak != JStrConst && isNonScalarKind(ak))
								return false;
						}
						rm.hasHostOps = true;
						rm.writesAnySlot = true;
						var zArg = convTmpF2;
						emit4(RegOp.CONST_F, zArg, addFloatConst(0.0), 0);
						var fArg0 = (b >= 1 && !argIsStr0) ? toFloatReg(rawArgs[0], convTmpF1) : zArg;
						var fArg1 = (b >= 2 && !argIsStr1) ? toFloatReg(rawArgs[1], topSlotF()) : zArg;
						var hopKind = callRecv.kind == JThis ? JitHostOp.CALL_THIS : JitHostOp.CALL_SUBPROP;
						var pSubName = callRecv.kind == JThisPropRef ? propNames[callRecv.meta] : "";
						var descIdx = internHostCall({
							kind: hopKind,
							propName: pSubName,
							methodName: callName,
							nargs: b,
							argIsStr0: argIsStr0,
							argIsStr1: argIsStr1,
							str0: argIsStr0 ? strPool[rawArgs[0].meta] : null,
							str1: argIsStr1 ? strPool[rawArgs[1].meta] : null,
							wantRet: wantVal
						});
						var hcDst = topSlotF();
						emit4(RegOp.HOST_OP_F, hcDst, hopKind | (descIdx << 8), fArg0 | (fArg1 << 16));
						if (wantVal)
							pushVal(JFloat, hcDst);
					} else {
						return false;
					}
				case Avm2Op.JUMP:
					var jstyle = b;
					var targetAvm = a;
					if (jstyle == Avm2Op.J_ALWAYS) {
						var outKinds = flushEvalStackToCanonical();
						if (!checkEntryStackMerge(targetAvm, outKinds))
							return false;
						var jpc = emit4(RegOp.JMP, 0, 0, 0);
						jumpFixups.push({irPc: jpc, fieldOffset: 2, targetAvmPc: targetAvm});
					} else if (jstyle == Avm2Op.J_TRUE || jstyle == Avm2Op.J_FALSE) {
						var condV = popVal();
						if (condV.kind == JObj && ((condV.meta & 0xFFFF) > 0 || condV.meta == -2)) {
							var znJ = getConvTmpP2();
							emit4(RegOp.CONST_NULL, znJ, 0, 0);
							var outKindsP = flushEvalStackToCanonical();
							if (!checkEntryStackMerge(targetAvm, outKindsP))
								return false;
							var pcc = jstyle == Avm2Op.J_TRUE ? RegOp.CC_NEQ : RegOp.CC_EQ;
							var jpcP = emit4(RegOp.JCC_P, condV.reg, znJ, pcc << 24);
							jumpFixups.push({irPc: jpcP, fieldOffset: 3, targetAvmPc: targetAvm});
						} else {
							if (isNonScalarKind(condV.kind)) return false;
							var condI = condV.kind == JFloat ? {
								var zf3 = convTmpF2;
								var tmpB = convTmpI1;
								emit4(RegOp.CONST_F, zf3, addFloatConst(0.0), 0);
								emit4(RegOp.CMP_F, tmpB, condV.reg, zf3 | (RegOp.CC_NEQ << 24));
								tmpB;
							} : condV.reg;
							var outKinds2 = flushEvalStackToCanonical();
							if (!checkEntryStackMerge(targetAvm, outKinds2))
								return false;
							var jpc2 = emit4(jstyle == Avm2Op.J_TRUE ? RegOp.JNZ_I : RegOp.JZ_I, condI, 0, 0);
							jumpFixups.push({irPc: jpc2, fieldOffset: 2, targetAvmPc: targetAvm});
						}
					} else {
						var jr = popVal();
						var jl = popVal();
						if ((jstyle == Avm2Op.J_EQ || jstyle == Avm2Op.J_NEQ || jstyle == Avm2Op.J_PHYSEQ || jstyle == Avm2Op.J_PHYSNEQ)
							&& (jl.kind == JObj || jl.kind == JThis) && (jr.kind == JObj || jr.kind == JThis)) {
							var jlp = toPtrReg(jl, getConvTmpP1());
							var jrp = toPtrReg(jr, getConvTmpP2());
							if (jlp.reg < 0 || jrp.reg < 0) return false;
							var outKinds3P = flushEvalStackToCanonical();
							if (!checkEntryStackMerge(targetAvm, outKinds3P))
								return false;
							var jccP = (jstyle == Avm2Op.J_EQ || jstyle == Avm2Op.J_PHYSEQ) ? RegOp.CC_EQ : RegOp.CC_NEQ;
							var jpc3P = emit4(RegOp.JCC_P, jlp.reg, jrp.reg, jccP << 24);
							jumpFixups.push({irPc: jpc3P, fieldOffset: 3, targetAvmPc: targetAvm});
						} else {
							if (isNonScalarKind(jl.kind) || isNonScalarKind(jr.kind))
								return false;
							var jcc = switch (jstyle) {
								case Avm2Op.J_EQ, Avm2Op.J_PHYSEQ: RegOp.CC_EQ;
								case Avm2Op.J_NEQ, Avm2Op.J_PHYSNEQ: RegOp.CC_NEQ;
								case Avm2Op.J_LT: RegOp.CC_LT;
								case Avm2Op.J_LTE: RegOp.CC_LTE;
								case Avm2Op.J_GT: RegOp.CC_GT;
								case Avm2Op.J_GTE: RegOp.CC_GTE;
								case Avm2Op.J_NOTLT: RegOp.CC_NOTLT;
								case Avm2Op.J_NOTLTE: RegOp.CC_NOTLTE;
								case Avm2Op.J_NOTGT: RegOp.CC_NOTGT;
								default: RegOp.CC_NOTGTE;
							};
							var outKinds3 = flushEvalStackToCanonical();
							if (!checkEntryStackMerge(targetAvm, outKinds3))
								return false;
							if ((jl.kind == JInt || jl.kind == JBool) && (jr.kind == JInt || jr.kind == JBool)) {
								var jpc3 = emit4(RegOp.JCC_I, jl.reg, jr.reg, jcc << 24);
								jumpFixups.push({irPc: jpc3, fieldOffset: 3, targetAvmPc: targetAvm});
							} else {
								var jlf = toFloatReg(jl, convTmpF1);
								var jrf = toFloatReg(jr, convTmpF2);
								var jpc4 = emit4(RegOp.JCC_F, jlf, jrf, jcc << 24);
								jumpFixups.push({irPc: jpc4, fieldOffset: 3, targetAvmPc: targetAvm});
							}
						}
					}
				case Avm2Op.RET_VOID:
					if (rm.retKind == JObj) {
						var defP = topSlotP();
						emit4(RegOp.CONST_NULL, defP, 0, 0);
						emit4(RegOp.RET_O, defP, 0, 0);
					} else if (rm.retKind == JFloat) {
						var defF = topSlotF();
						emit4(RegOp.CONST_F, defF, addFloatConst(0.0), 0);
						emit4(RegOp.RET_F, defF, 0, 0);
					} else if (rm.retKind == JInt || rm.retKind == JBool) {
						var defI = topSlotI();
						emit4(RegOp.CONST_I, defI, addIntConst(0), 0);
						emit4(RegOp.RET_I, defI, 0, 0);
					} else {
						emit4(RegOp.RET_VOID, 0, 0, 0);
					}
				case Avm2Op.RET_VALUE:
					var retV = popVal();
					if (rm.retKind == JVoid) {
						emit4(RegOp.RET_VOID, 0, 0, 0);
					} else if (rm.retKind == JObj) {
						var rpOut = toPtrReg(retV, getConvTmpP1());
						if (rpOut.reg < 0 || !isObjMarkCompatible(module, rpOut.mark, rm.retObjMark & 0xFFFF))
							return false;
						emit4(RegOp.RET_O, rpOut.reg, 0, 0);
					} else if (isNonScalarKind(retV.kind)) {
						return false;
					} else if (rm.retKind == JFloat) {
						emit4(RegOp.RET_F, toFloatReg(retV), 0, 0);
					} else {
						emit4(RegOp.RET_I, toIntReg(retV), 0, 0);
					}
				default:
					return false;
			}
		}

		var endIr = emit4(RegOp.LABEL, 0, 0, 0);
		avmLeaderToIrPc.set(opCount, endIr);
		if (rm.retKind == JObj) {
			var dpEnd = topSlotP();
			emit4(RegOp.CONST_NULL, dpEnd, 0, 0);
			emit4(RegOp.RET_O, dpEnd, 0, 0);
		} else if (rm.retKind == JFloat) {
			var dfEnd = topSlotF();
			emit4(RegOp.CONST_F, dfEnd, addFloatConst(0.0), 0);
			emit4(RegOp.RET_F, dfEnd, 0, 0);
		} else if (rm.retKind == JInt || rm.retKind == JBool) {
			var diEnd = topSlotI();
			emit4(RegOp.CONST_I, diEnd, addIntConst(0), 0);
			emit4(RegOp.RET_I, diEnd, 0, 0);
		} else {
			emit4(RegOp.RET_VOID, 0, 0, 0);
		}

		for (fx in jumpFixups) {
			var tgtIr = avmLeaderToIrPc.get(fx.targetAvmPc);
			if (tgtIr == null)
				return false;
			var idx = (fx.irPc << 2) + fx.fieldOffset;
			if (fx.fieldOffset == 3) {
				rm.code[idx] = (rm.code[idx] & 0xFF000000) | (tgtIr & 0x00FFFFFF);
			} else {
				rm.code[idx] = tgtIr;
			}
		}

		rm.numIntRegs = nextIntReg;
		rm.numFloatRegs = nextFloatReg;
		rm.numPtrRegs = nextPtrReg;
		return true;
	}

	#if (hl && !hlc)
	/**
	 * Backend 1: Translates the class's `SwfRegMethod`s into an in-memory `HLB` v4 `.hl` module
	 * and loads it directly into HashLink's native `x86_64` / `ARM64` JIT via `std@sys_load_plugin`.
	 */
	static function tryLoadNativeHlJit(cls:AbcClassInfo, bundle:SwfClassJitBundle):Bool {
		try {
			var methods = bundle.methods;
			var tVoid = HVoid;
			var tI32 = HI32;
			var tF32 = HF32;
			var tF64 = HF64;
			var tBytes = HBytes;
			var tDyn = HDyn;
			var tType = HType;
			var tMailboxClass = HObj({
				name: "swf.avm2.jit.$SwfHlJitMailbox",
				tsuper: null,
				fields: [{name: "exportedEntry", t: tDyn}],
				proto: [],
				bindings: [],
				globalValue: null
			});
			var tMailboxInst = HObj({
				name: "swf.avm2.jit.SwfHlJitMailbox",
				tsuper: null,
				fields: [],
				proto: [],
				bindings: [],
				globalValue: 0
			});
			var tNatResolve = HFun({args: [tType, tType], ret: tDyn});
			var tMath1 = HFun({args: [tF64], ret: tF64});
			var tMath2 = HFun({args: [tF64, tF64], ret: tF64});
			var tHostFun = HFun({args: [tI32, tI32, tF64, tF64], ret: tF64});
			var tDispatch = HFun({
				args: [tI32, tBytes, tBytes, tBytes, tBytes, tI32, tBytes, tBytes, tBytes, tHostFun],
				ret: tI32
			});
			var tEntry = HFun({args: [], ret: tVoid});

			var types:Array<HLType> = [
				tVoid, tI32, tF32, tF64, tBytes, tDyn, tType,
				tMailboxClass, tMailboxInst,
				tNatResolve, tMath1, tMath2, tHostFun, tDispatch, tEntry
			];

			function registerFunType(ft:HLType):HLType {
				switch (ft) {
					case HFun(f):
						for (ex in types) {
							switch (ex) {
								case HFun(ef) if (ef.ret == f.ret && ef.args.length == f.args.length):
									var same = true;
									for (k in 0...f.args.length)
										if (ef.args[k] != f.args[k]) {
											same = false;
											break;
										}
									if (same)
										return ex;
								default:
							}
						}
					default:
				}
				types.push(ft);
				return ft;
			}

			var ints:Array<Int> = [];
			var floats:Array<Float> = [];
			function intIdx(v:Int):Int {
				var i = ints.indexOf(v);
				if (i < 0) {
					i = ints.length;
					ints.push(v);
				}
				return i;
			}
			function floatIdx(v:Float):Int {
				for (i in 0...floats.length) {
					if (floats[i] == v && !(Math.isNaN(v) != Math.isNaN(floats[i])))
						return i;
				}
				var idx = floats.length;
				floats.push(v);
				return idx;
			}

			var mCount = methods.length;
			var methFunTypes:Array<HLType> = [];
			for (m in methods) {
				// r0=slotTags, r1=slotNums, r2=vmState, r3=domMem, r4=vec0, r5=vec1, r6=hostCall
				var fArgs:Array<HLType> = [tBytes, tBytes, tBytes, tBytes, tBytes, tBytes, tHostFun];
				for (pk in m.paramKinds) {
					if (pk == JFloat)
						fArgs.push(tF64);
					else if (pk == JInt || pk == JBool)
						fArgs.push(tI32);
				}
				var fRet = m.retKind == JFloat ? tF64 : tI32;
				methFunTypes.push(registerFunType(HFun({args: fArgs, ret: fRet})));
			}

			var hlFunctions:Array<HLFunction> = [];
			var c0 = intIdx(0);
			var c1 = intIdx(1);
			var c2 = intIdx(2);
			var c3 = intIdx(3);
			var c4 = intIdx(4);
			var c5 = intIdx(5);
			var c8 = intIdx(8);
			var c12 = intIdx(12);
			var c16 = intIdx(16);
			var c24 = intIdx(24);
			var c28 = intIdx(28);
			var c31 = intIdx(31);
			var c32 = intIdx(32);
			var c64 = intIdx(64);
			var cMinus1 = intIdx(-1);
			var cf0 = floatIdx(0.0);

			// Emit each method `m` (findex = NAT_COUNT + mIdx)
			for (mIdx in 0...mCount) {
				var m = methods[mIdx];
				var regs:Array<HLType> = [tBytes, tBytes, tBytes, tBytes, tBytes, tBytes, tHostFun]; // r0..r6
				for (pk in m.paramKinds) {
					if (pk == JFloat)
						regs.push(tF64);
					else if (pk == JInt || pk == JBool)
						regs.push(tI32);
				}

				var rGas = regs.length; regs.push(tI32);
				var rTmpI = regs.length; regs.push(tI32);
				var rTmpI2 = regs.length; regs.push(tI32);
				var rZeroI = regs.length; regs.push(tI32);
				var rOff0 = regs.length; regs.push(tI32);
				var rOff4 = regs.length; regs.push(tI32);
				var rOff8 = regs.length; regs.push(tI32);
				var rDomLen = regs.length; regs.push(tI32);
				var rVec0Len = regs.length; regs.push(tI32);
				var rVec1Len = regs.length; regs.push(tI32);
				var rTmpF = regs.length; regs.push(tF64);
				var rTmpF32 = regs.length; regs.push(tF32);

				var baseIntReg = regs.length;
				for (_ in 0...m.numIntRegs)
					regs.push(tI32);
				var baseFloatReg = regs.length;
				for (_ in 0...m.numFloatRegs)
					regs.push(tF64);

				inline function hlI(irReg:Int):Int
					return baseIntReg + irReg;
				inline function hlF(irReg:Int):Int
					return baseFloatReg + irReg;

				var ops:Array<Opcode> = [];
				ops.push(OInt(rOff0, c0));
				ops.push(OInt(rOff4, c4));
				ops.push(OInt(rOff8, c8));
				ops.push(OInt(rZeroI, c0));
				ops.push(OGetMem(rGas, 2, rOff0));
				if (m.usesDomainMemory) {
					ops.push(OInt(rTmpI, c12));
					ops.push(OGetMem(rDomLen, 2, rTmpI));
				}
				if (m.hasVecOps) {
					ops.push(OInt(rTmpI, c24));
					ops.push(OGetMem(rVec0Len, 2, rTmpI));
					ops.push(OInt(rTmpI, c28));
					ops.push(OGetMem(rVec1Len, 2, rTmpI));
				}
				for (ir in 0...m.numIntRegs)
					ops.push(OInt(hlI(ir), c0));
				for (fr in 0...m.numFloatRegs)
					ops.push(OFloat(hlF(fr), cf0));

				var nextPInt = 0;
				var nextPFloat = 0;
				var nextHlParam = 7;
				for (pi in 0...m.paramKinds.length) {
					var pk = m.paramKinds[pi];
					if (pk == JFloat) {
						ops.push(OMov(hlF(nextPFloat++), nextHlParam++));
					} else if (pk == JInt || pk == JBool) {
						ops.push(OMov(hlI(nextPInt++), nextHlParam++));
					}
				}

				var irLen = m.code.length >> 2;
				var isBackEdgeHeader = new Array<Bool>();
				isBackEdgeHeader.resize(irLen + 1);
				for (scanPc in 0...irLen) {
					var sb = scanPc << 2;
					var sop = m.code[sb];
					if (sop == RegOp.JMP || sop == RegOp.JNZ_I || sop == RegOp.JZ_I) {
						var stgt = m.code[sb + 2];
						if (stgt >= 0 && stgt <= scanPc)
							isBackEdgeHeader[stgt] = true;
					} else if (sop == RegOp.JCC_I || sop == RegOp.JCC_F) {
						var stgt2 = m.code[sb + 3] & 0x00FFFFFF;
						if (stgt2 >= 0 && stgt2 <= scanPc)
							isBackEdgeHeader[stgt2] = true;
					}
				}

				var irToHlPc = new Array<Int>();
				var hlJumpPatches:Array<{hlOpIdx:Int, targetIrPc:Int, kind:Int}> = [];
				var gasTrapPatches:Array<Int> = [];
				var depthTrapPatches:Array<Int> = [];
				var propTrapPatches:Array<Int> = [];
				var mopsTrapPatches:Array<Int> = [];
				var nullTrapPatches:Array<Int> = [];
				var vecRangeTrapPatches:Array<Int> = [];

				inline function emitMopsBoundsCheck(addrHlReg:Int, width:Int):Void {
					mopsTrapPatches.push(ops.length);
					ops.push(OJSLt(addrHlReg, rZeroI, 0));
					ops.push(OInt(rTmpI, intIdx(width)));
					ops.push(OSub(rTmpI2, rDomLen, rTmpI));
					mopsTrapPatches.push(ops.length);
					ops.push(OJSGt(addrHlReg, rTmpI2, 0));
				}

				inline function emitVecBoundsCheck(idxHlReg:Int, vecBind:Int):Int {
					var rVLen = vecBind == 0 ? rVec0Len : rVec1Len;
					nullTrapPatches.push(ops.length);
					ops.push(OJSLt(rVLen, rZeroI, 0));
					vecRangeTrapPatches.push(ops.length);
					ops.push(OJSLt(idxHlReg, rZeroI, 0));
					vecRangeTrapPatches.push(ops.length);
					ops.push(OJSGte(idxHlReg, rVLen, 0));
					return vecBind == 0 ? 4 : 5; // r4=vec0, r5=vec1
				}

				for (irPc in 0...irLen) {
					irToHlPc[irPc] = ops.length;
					var b = irPc << 2;
					var rop = m.code[b];
					var dst = m.code[b + 1];
					var a = m.code[b + 2];
					var bc = m.code[b + 3];

					switch (rop) {
						case RegOp.NOP:
						case RegOp.LABEL:
							ops.push(OLabel);
							if (bc == -1) {
								gasTrapPatches.push(ops.length);
								ops.push(OJAlways(0));
							} else if (a > 0) {
								ops.push(OInt(rTmpI, intIdx(a)));
								ops.push(OSub(rGas, rGas, rTmpI));
								if (bc > 0) {
									hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: bc, kind: RegOp.CC_LT});
									ops.push(OJSLt(rGas, rZeroI, 0));
								} else {
									gasTrapPatches.push(ops.length);
									ops.push(OJSLt(rGas, rZeroI, 0));
								}
							}
						case RegOp.GAS_CHARGE:
							if (a > 0) {
								ops.push(OInt(rTmpI, intIdx(a)));
								ops.push(OSub(rGas, rGas, rTmpI));
							}
						case RegOp.CONST_I:
							ops.push(OInt(hlI(dst), intIdx(m.intConsts[a])));
						case RegOp.CONST_F:
							ops.push(OFloat(hlF(dst), floatIdx(m.floatConsts[a])));
						case RegOp.MOV_I:
							if (dst != a)
								ops.push(OMov(hlI(dst), hlI(a)));
						case RegOp.MOV_F:
							if (dst != a)
								ops.push(OMov(hlF(dst), hlF(a)));
						case RegOp.I2F:
							ops.push(OToSFloat(hlF(dst), hlI(a)));
						case RegOp.U2F:
							ops.push(OToUFloat(hlF(dst), hlI(a)));
						case RegOp.F2I:
							ops.push(OToInt(hlI(dst), hlF(a)));
						case RegOp.ADD_I:
							ops.push(OAdd(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.SUB_I:
							ops.push(OSub(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.MUL_I:
							ops.push(OMul(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.MOD_I:
							ops.push(OInt(hlI(dst), intIdx(0)));
							ops.push(OJEq(hlI(bc), rZeroI, 3));
							ops.push(OInt(rTmpI, intIdx(-1)));
							ops.push(OJEq(hlI(bc), rTmpI, 1));
							ops.push(OSMod(hlI(dst), hlI(a), hlI(bc)));
							ops.push(OLabel);
						case RegOp.NEG_I:
							ops.push(ONeg(hlI(dst), hlI(a)));
						case RegOp.INCR_I:
							ops.push(OIncr(hlI(dst)));
						case RegOp.DECR_I:
							ops.push(ODecr(hlI(dst)));
						case RegOp.SHL_I, RegOp.SHR_I, RegOp.USHR_I:
							var isPrevConst = irPc > 0 && m.code[(irPc - 1) << 2] == RegOp.CONST_I && m.code[((irPc - 1) << 2) + 1] == bc;
							var shiftReg = rTmpI;
							if (isPrevConst) {
								var rawC = m.intConsts[m.code[((irPc - 1) << 2) + 2]];
								if ((rawC & ~31) == 0) {
									shiftReg = hlI(bc);
								} else {
									ops.push(OInt(rTmpI, intIdx(rawC & 31)));
								}
							} else {
								ops.push(OInt(rTmpI, c31));
								ops.push(OAnd(rTmpI, hlI(bc), rTmpI));
							}
							if (rop == RegOp.SHL_I)
								ops.push(OShl(hlI(dst), hlI(a), shiftReg));
							else if (rop == RegOp.SHR_I)
								ops.push(OSShr(hlI(dst), hlI(a), shiftReg));
							else
								ops.push(OUShr(hlI(dst), hlI(a), shiftReg));
						case RegOp.AND_I:
							ops.push(OAnd(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.OR_I:
							ops.push(OOr(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.XOR_I:
							ops.push(OXor(hlI(dst), hlI(a), hlI(bc)));
						case RegOp.BITNOT_I:
							ops.push(OInt(rTmpI, cMinus1));
							ops.push(OXor(hlI(dst), hlI(a), rTmpI));
						case RegOp.NOT_B:
							ops.push(OInt(hlI(dst), c1));
							ops.push(OJEq(hlI(a), rZeroI, 1));
							ops.push(OInt(hlI(dst), c0));
							ops.push(OLabel);
						case RegOp.SIGN1_I:
							ops.push(OInt(rTmpI, c31));
							ops.push(OShl(hlI(dst), hlI(a), rTmpI));
							ops.push(OSShr(hlI(dst), hlI(dst), rTmpI));
						case RegOp.SIGN8_I:
							ops.push(OInt(rTmpI, c24));
							ops.push(OShl(hlI(dst), hlI(a), rTmpI));
							ops.push(OSShr(hlI(dst), hlI(dst), rTmpI));
						case RegOp.SIGN16_I:
							ops.push(OInt(rTmpI, c16));
							ops.push(OShl(hlI(dst), hlI(a), rTmpI));
							ops.push(OSShr(hlI(dst), hlI(dst), rTmpI));
						case RegOp.MOPS_LI8:
							emitMopsBoundsCheck(hlI(a), 1);
							ops.push(OGetUI8(hlI(dst), 3, hlI(a)));
						case RegOp.MOPS_LI16:
							emitMopsBoundsCheck(hlI(a), 2);
							ops.push(OGetUI16(hlI(dst), 3, hlI(a)));
						case RegOp.MOPS_LI32:
							emitMopsBoundsCheck(hlI(a), 4);
							ops.push(OGetMem(hlI(dst), 3, hlI(a)));
						case RegOp.MOPS_LF32:
							emitMopsBoundsCheck(hlI(a), 4);
							ops.push(OGetMem(rTmpF32, 3, hlI(a)));
							ops.push(OToSFloat(hlF(dst), rTmpF32));
						case RegOp.MOPS_LF64:
							emitMopsBoundsCheck(hlI(a), 8);
							ops.push(OGetMem(hlF(dst), 3, hlI(a)));
						case RegOp.MOPS_SI8:
							emitMopsBoundsCheck(hlI(dst), 1);
							ops.push(OSetUI8(3, hlI(dst), hlI(a)));
						case RegOp.MOPS_SI16:
							emitMopsBoundsCheck(hlI(dst), 2);
							ops.push(OSetUI16(3, hlI(dst), hlI(a)));
						case RegOp.MOPS_SI32:
							emitMopsBoundsCheck(hlI(dst), 4);
							ops.push(OSetMem(3, hlI(dst), hlI(a)));
						case RegOp.MOPS_SF32:
							emitMopsBoundsCheck(hlI(dst), 4);
							ops.push(OToSFloat(rTmpF32, hlF(a)));
							ops.push(OSetMem(3, hlI(dst), rTmpF32));
						case RegOp.MOPS_SF64:
							emitMopsBoundsCheck(hlI(dst), 8);
							ops.push(OSetMem(3, hlI(dst), hlF(a)));
						case RegOp.VEC_LEN:
							var rVL = a == 0 ? rVec0Len : rVec1Len;
							nullTrapPatches.push(ops.length);
							ops.push(OJSLt(rVL, rZeroI, 0));
							ops.push(OMov(hlI(dst), rVL));
						case RegOp.VEC_GET_I:
							var vRegI = emitVecBoundsCheck(hlI(a), bc);
							ops.push(OInt(rTmpI2, c2));
							ops.push(OShl(rTmpI, hlI(a), rTmpI2));
							ops.push(OGetMem(hlI(dst), vRegI, rTmpI));
						case RegOp.VEC_GET_F:
							var vRegF = emitVecBoundsCheck(hlI(a), bc);
							ops.push(OInt(rTmpI2, c3));
							ops.push(OShl(rTmpI, hlI(a), rTmpI2));
							ops.push(OGetMem(hlF(dst), vRegF, rTmpI));
						case RegOp.VEC_SET_I:
							var vRegWI = emitVecBoundsCheck(hlI(dst), bc);
							ops.push(OInt(rTmpI2, c2));
							ops.push(OShl(rTmpI, hlI(dst), rTmpI2));
							ops.push(OSetMem(vRegWI, rTmpI, hlI(a)));
						case RegOp.VEC_SET_F:
							var vRegWF = emitVecBoundsCheck(hlI(dst), bc);
							ops.push(OInt(rTmpI2, c3));
							ops.push(OShl(rTmpI, hlI(dst), rTmpI2));
							ops.push(OSetMem(vRegWF, rTmpI, hlF(a)));
						case RegOp.ADD_F:
							ops.push(OAdd(hlF(dst), hlF(a), hlF(bc)));
						case RegOp.SUB_F:
							ops.push(OSub(hlF(dst), hlF(a), hlF(bc)));
						case RegOp.MUL_F:
							ops.push(OMul(hlF(dst), hlF(a), hlF(bc)));
						case RegOp.DIV_F:
							ops.push(OSDiv(hlF(dst), hlF(a), hlF(bc)));
						case RegOp.MOD_F:
							ops.push(OSMod(hlF(dst), hlF(a), hlF(bc)));
						case RegOp.NEG_F:
							ops.push(ONeg(hlF(dst), hlF(a)));
						case RegOp.MATH_ABS_F:
							ops.push(OFloat(rTmpF, cf0));
							ops.push(OMov(hlF(dst), hlF(a)));
							ops.push(OJNotLt(hlF(a), rTmpF, 1));
							ops.push(ONeg(hlF(dst), hlF(a)));
							ops.push(OLabel);
						case RegOp.MATH_MIN_F:
							ops.push(OMov(hlF(dst), hlF(a)));
							ops.push(OJNotEq(hlF(a), hlF(a), 2));
							ops.push(OJSLt(hlF(a), hlF(bc), 1));
							ops.push(OMov(hlF(dst), hlF(bc)));
							ops.push(OLabel);
						case RegOp.MATH_MAX_F:
							ops.push(OMov(hlF(dst), hlF(a)));
							ops.push(OJNotEq(hlF(a), hlF(a), 2));
							ops.push(OJSGt(hlF(a), hlF(bc), 1));
							ops.push(OMov(hlF(dst), hlF(bc)));
							ops.push(OLabel);
						case RegOp.MATH_UNARY_F:
							ops.push(OCall1(hlF(dst), bc, hlF(a)));
						case RegOp.MATH_BINARY_F:
							var natFn = (bc >>> 24) & 0xFF;
							var rhsFReg = bc & 0x00FFFFFF;
							ops.push(OCall2(hlF(dst), natFn, hlF(a), hlF(rhsFReg)));
						case RegOp.HOST_OP_F:
							var hopCode = a & 0xFF;
							var descId = a >>> 8;
							var arg0F = hlF(bc & 0xFFFF);
							var arg1F = hlF((bc >>> 16) & 0xFFFF);
							ops.push(OSetMem(2, rOff0, rGas));
							ops.push(OInt(rTmpI, intIdx(hopCode)));
							ops.push(OInt(rTmpI2, intIdx(descId)));
							ops.push(OCallClosure(hlF(dst), 6, [rTmpI, rTmpI2, arg0F, arg1F]));
							ops.push(OGetMem(rTmpI2, 2, rOff8));
							propTrapPatches.push(ops.length);
							ops.push(OJNotEq(rTmpI2, rZeroI, 0));
							ops.push(OGetMem(rGas, 2, rOff0));
						case RegOp.CMP_I:
							var rhsR = bc & 0x00FFFFFF;
							var cc = (bc >>> 24) & 0xFF;
							ops.push(OInt(hlI(dst), c1));
							ops.push(makeIntCondJump(cc, hlI(a), hlI(rhsR), 1));
							ops.push(OInt(hlI(dst), c0));
							ops.push(OLabel);
						case RegOp.CMP_F:
							var rhsRF = bc & 0x00FFFFFF;
							var ccF = (bc >>> 24) & 0xFF;
							ops.push(OInt(hlI(dst), c1));
							ops.push(makeFloatCondJump(ccF, hlF(a), hlF(rhsRF), 1));
							ops.push(OInt(hlI(dst), c0));
							ops.push(OLabel);
						case RegOp.GET_SLOT_I:
							ops.push(OInt(rTmpI, intIdx(a << 3)));
							ops.push(OGetMem(rTmpF, 1, rTmpI));
							ops.push(OToInt(hlI(dst), rTmpF));
						case RegOp.GET_SLOT_F:
							ops.push(OInt(rTmpI, intIdx(a << 3)));
							ops.push(OGetMem(hlF(dst), 1, rTmpI));
						case RegOp.SET_SLOT_I:
							ops.push(OToSFloat(rTmpF, hlI(a)));
							ops.push(OInt(rTmpI, intIdx(dst << 3)));
							ops.push(OSetMem(1, rTmpI, rTmpF));
							ops.push(OInt(rTmpI, intIdx(dst << 2)));
							ops.push(OInt(rTmpI2, intIdx(bc)));
							ops.push(OSetMem(0, rTmpI, rTmpI2));
						case RegOp.SET_SLOT_F:
							ops.push(OInt(rTmpI, intIdx(dst << 3)));
							ops.push(OSetMem(1, rTmpI, hlF(a)));
							ops.push(OInt(rTmpI, intIdx(dst << 2)));
							ops.push(OInt(rTmpI2, intIdx(SwfAvm2Value.TAG_FLOAT)));
							ops.push(OSetMem(0, rTmpI, rTmpI2));
						case RegOp.JMP:
							if (a > irPc && isBackEdgeHeader[irPc + 1] == true) {
								hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: a, kind: RegOp.CC_EQ});
								ops.push(OJEq(rZeroI, rZeroI, 0));
							} else {
								hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: a, kind: 0});
								ops.push(OJAlways(0));
							}
						case RegOp.JNZ_I:
							hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: a, kind: RegOp.CC_NEQ});
							ops.push(OJNotEq(hlI(dst), rZeroI, 0));
						case RegOp.JZ_I:
							hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: a, kind: RegOp.CC_EQ});
							ops.push(OJEq(hlI(dst), rZeroI, 0));
						case RegOp.JCC_I:
							var tgtIrI = bc & 0x00FFFFFF;
							var ccJI = (bc >>> 24) & 0xFF;
							hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: tgtIrI, kind: ccJI});
							ops.push(makeIntCondJump(ccJI, hlI(dst), hlI(a), 0));
						case RegOp.JCC_F:
							var tgtIrF = bc & 0x00FFFFFF;
							var ccJF = (bc >>> 24) & 0xFF;
							hlJumpPatches.push({hlOpIdx: ops.length, targetIrPc: tgtIrF, kind: ccJF});
							ops.push(makeFloatCondJump(ccJF, hlF(dst), hlF(a), 0));
						case RegOp.CALL_SELF:
							var calleeId = a;
							var calleeMeth = methods[calleeId];
							var irArgs = m.callArgs[bc];
							ops.push(OSetMem(2, rOff0, rGas));
							ops.push(OGetMem(rTmpI, 2, rOff4));
							ops.push(OIncr(rTmpI));
							ops.push(OInt(rTmpI2, c64));
							depthTrapPatches.push(ops.length);
							ops.push(OJSGt(rTmpI, rTmpI2, 0));
							ops.push(OSetMem(2, rOff4, rTmpI));

							var hlCallArgs:Array<Int> = [0, 1, 2, 3, 4, 5, 6];
							for (ai in 0...irArgs.length) {
								hlCallArgs.push(calleeMeth.paramKinds[ai] == JFloat ? hlF(irArgs[ai]) : hlI(irArgs[ai]));
							}
							var hlCalleeDst = calleeMeth.retKind == JFloat ? hlF(dst) : hlI(dst);
							emitHlCall(ops, hlCalleeDst, NAT_COUNT + calleeId, hlCallArgs);

							ops.push(OGetMem(rTmpI, 2, rOff4));
							ops.push(ODecr(rTmpI));
							ops.push(OSetMem(2, rOff4, rTmpI));
							ops.push(OGetMem(rTmpI2, 2, rOff8));
							propTrapPatches.push(ops.length);
							ops.push(OJNotEq(rTmpI2, rZeroI, 0));
							ops.push(OGetMem(rGas, 2, rOff0));
						case RegOp.RET_VOID:
							ops.push(OSetMem(2, rOff0, rGas));
							ops.push(ORet(rZeroI));
						case RegOp.RET_I:
							ops.push(OSetMem(2, rOff0, rGas));
							ops.push(ORet(hlI(dst)));
						case RegOp.RET_F:
							ops.push(OSetMem(2, rOff0, rGas));
							ops.push(ORet(hlF(dst)));
						default:
							return false;
					}
				}

				inline function emitRetZero():Void {
					if (m.retKind == JFloat) {
						ops.push(OFloat(rTmpF, cf0));
						ops.push(ORet(rTmpF));
					} else {
						ops.push(ORet(rZeroI));
					}
				}

				var gasTrapHlPc = ops.length;
				ops.push(OLabel);
				ops.push(OSetMem(2, rOff0, rGas));
				ops.push(OInt(rTmpI, c1));
				ops.push(OSetMem(2, rOff8, rTmpI));
				emitRetZero();

				var depthTrapHlPc = ops.length;
				ops.push(OLabel);
				ops.push(OInt(rTmpI, c2));
				ops.push(OSetMem(2, rOff8, rTmpI));
				emitRetZero();

				var mopsTrapHlPc = ops.length;
				if (mopsTrapPatches.length > 0) {
					ops.push(OLabel);
					ops.push(OSetMem(2, rOff0, rGas));
					ops.push(OInt(rTmpI, c3));
					ops.push(OSetMem(2, rOff8, rTmpI));
					emitRetZero();
				}

				var nullTrapHlPc = ops.length;
				if (nullTrapPatches.length > 0) {
					ops.push(OLabel);
					ops.push(OSetMem(2, rOff0, rGas));
					ops.push(OInt(rTmpI, c4));
					ops.push(OSetMem(2, rOff8, rTmpI));
					emitRetZero();
				}

				var vecRangeTrapHlPc = ops.length;
				if (vecRangeTrapPatches.length > 0) {
					ops.push(OLabel);
					ops.push(OSetMem(2, rOff0, rGas));
					ops.push(OInt(rTmpI, c5));
					ops.push(OSetMem(2, rOff8, rTmpI));
					emitRetZero();
				}

				var propTrapHlPc = ops.length;
				ops.push(OLabel);
				emitRetZero();

				for (jp in hlJumpPatches) {
					var targetHl = irToHlPc[jp.targetIrPc];
					var rel = targetHl - (jp.hlOpIdx + 1);
					ops[jp.hlOpIdx] = patchJumpOffset(ops[jp.hlOpIdx], rel);
				}
				for (idx in gasTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], gasTrapHlPc - (idx + 1));
				for (idx in depthTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], depthTrapHlPc - (idx + 1));
				for (idx in mopsTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], mopsTrapHlPc - (idx + 1));
				for (idx in nullTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], nullTrapHlPc - (idx + 1));
				for (idx in vecRangeTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], vecRangeTrapHlPc - (idx + 1));
				for (idx in propTrapPatches)
					ops[idx] = patchJumpOffset(ops[idx], propTrapHlPc - (idx + 1));

				hlFunctions.push({
					t: methFunTypes[mIdx],
					findex: NAT_COUNT + mIdx,
					regs: regs,
					ops: ops,
					debug: null,
					assigns: []
				});
			}

			// Emit uniform fast nativeDispatcher (findex = NAT_COUNT + mCount):
			// r0=methodId, r1=slotTags, r2=slotNums, r3=vmState, r4=arenaNums, r5=argBase, r6=domMem, r7=vec0, r8=vec1, r9=hostCall
			var dRegs:Array<HLType> = [tI32, tBytes, tBytes, tBytes, tBytes, tI32, tBytes, tBytes, tBytes, tHostFun];
			var drTmpI = dRegs.length; dRegs.push(tI32);
			var drTmpI2 = dRegs.length; dRegs.push(tI32);
			var drShift3 = dRegs.length; dRegs.push(tI32);
			var drOff16 = dRegs.length; dRegs.push(tI32);
			var drTmpF = dRegs.length; dRegs.push(tF64);

			var maxParams = 0;
			for (m in methods)
				if (m.paramKinds.length > maxParams)
					maxParams = m.paramKinds.length;
			var dArgI:Array<Int> = [for (_ in 0...maxParams) {var r = dRegs.length; dRegs.push(tI32); r;}];
			var dArgF:Array<Int> = [for (_ in 0...maxParams) {var r = dRegs.length; dRegs.push(tF64); r;}];

			var dOps:Array<Opcode> = [
				OInt(drShift3, c3),
				OInt(drOff16, c16)
			];

			for (mIdx in 0...mCount) {
				var m = methods[mIdx];
				if (m.isSyntheticSuper)
					continue;
				dOps.push(OInt(drTmpI, intIdx(mIdx)));
				var skipPatchIdx = dOps.length;
				dOps.push(OJNotEq(0, drTmpI, 0));

				var callArgs:Array<Int> = [1, 2, 3, 6, 7, 8, 9];
				for (pi in 0...m.paramKinds.length) {
					var pk = m.paramKinds[pi];
					if (pk != JFloat && pk != JInt && pk != JBool)
						continue;
					dOps.push(OInt(drTmpI, intIdx(pi)));
					dOps.push(OAdd(drTmpI, 5, drTmpI));
					dOps.push(OShl(drTmpI, drTmpI, drShift3));
					dOps.push(OGetMem(dArgF[pi], 4, drTmpI));
					if (pk == JFloat) {
						callArgs.push(dArgF[pi]);
					} else {
						dOps.push(OToInt(dArgI[pi], dArgF[pi]));
						callArgs.push(dArgI[pi]);
					}
				}

				if (m.retKind == JFloat) {
					emitHlCall(dOps, drTmpF, NAT_COUNT + mIdx, callArgs);
					dOps.push(OSetMem(3, drOff16, drTmpF));
				} else {
					emitHlCall(dOps, drTmpI2, NAT_COUNT + mIdx, callArgs);
					dOps.push(OToSFloat(drTmpF, drTmpI2));
					dOps.push(OSetMem(3, drOff16, drTmpF));
				}
				dOps.push(OInt(drTmpI, intIdx(m.retTag)));
				dOps.push(ORet(drTmpI));

				var nextCasePc = dOps.length;
				dOps.push(OLabel);
				dOps[skipPatchIdx] = patchJumpOffset(dOps[skipPatchIdx], nextCasePc - (skipPatchIdx + 1));
			}
			dOps.push(OInt(drTmpI, intIdx(SwfAvm2Value.TAG_UNDEFINED)));
			dOps.push(ORet(drTmpI));

			var dispatchFindex = NAT_COUNT + mCount;
			hlFunctions.push({
				t: tDispatch,
				findex: dispatchFindex,
				regs: dRegs,
				ops: dOps,
				debug: null,
				assigns: []
			});

			// Emit module entryPoint (findex = NAT_COUNT + mCount + 1) -> deposits closure(nativeDispatcher) into SwfHlJitMailbox.exportedEntry
			var entryFindex = NAT_COUNT + mCount + 1;
			var strings = [
				"", "std", "sys_resolve_type", "swf.avm2.jit.SwfHlJitMailbox", "swf.avm2.jit.$SwfHlJitMailbox", "exportedEntry",
				"math_sqrt", "math_sin", "math_cos", "math_tan", "math_atan2", "math_pow", "math_ffloor", "math_fceil", "math_exp", "math_log"
			];
			var eOps:Array<Opcode> = [
				OType(0, 8), // SwfHlJitMailbox (index 8 in types!)
				OType(1, 7), // $SwfHlJitMailbox (index 7 in types!)
				OCall2(2, 0, 0, 1), // sys_resolve_type
				OJNull(2, 2),
				OStaticClosure(3, dispatchFindex),
				ODynSet(2, 5, 3),
				OLabel,
				ORet(4)
			];
			hlFunctions.push({
				t: tEntry,
				findex: entryFindex,
				regs: [tType, tType, tDyn, tDispatch, tVoid],
				ops: eOps,
				debug: null,
				assigns: []
			});

			var nativesList = [
				{lib: "std", name: "sys_resolve_type", t: tNatResolve, findex: NAT_RESOLVE},
				{lib: "std", name: "math_sqrt", t: tMath1, findex: NAT_SQRT},
				{lib: "std", name: "math_sin", t: tMath1, findex: NAT_SIN},
				{lib: "std", name: "math_cos", t: tMath1, findex: NAT_COS},
				{lib: "std", name: "math_tan", t: tMath1, findex: NAT_TAN},
				{lib: "std", name: "math_atan2", t: tMath2, findex: NAT_ATAN2},
				{lib: "std", name: "math_pow", t: tMath2, findex: NAT_POW},
				{lib: "std", name: "math_ffloor", t: tMath1, findex: NAT_FFLOOR},
				{lib: "std", name: "math_fceil", t: tMath1, findex: NAT_FCEIL},
				{lib: "std", name: "math_exp", t: tMath1, findex: NAT_EXP},
				{lib: "std", name: "math_log", t: tMath1, findex: NAT_LOG}
			];

			var hlBytes = SwfHlBytecodeWriter.write({
				version: 4,
				flags: haxe.EnumFlags.ofInt(0),
				ints: ints,
				floats: floats,
				strings: strings,
				bytes: null,
				bytesPos: null,
				debugFiles: null,
				types: types,
				globals: [tMailboxClass],
				natives: nativesList,
				functions: hlFunctions,
				constants: [],
				entryPoint: entryFindex
			});

			var tmpDir = Sys.getEnv("TMPDIR");
			if (tmpDir == null || tmpDir == "")
				tmpDir = Sys.getEnv("TEMP");
			if (tmpDir == null || tmpDir == "")
				tmpDir = Sys.getEnv("TMP");
			if (tmpDir == null || tmpDir == "")
				tmpDir = "/tmp";

			var seq = nextPluginSeq++;
			var tmpPath = '$tmpDir/hwa_avm2_jit_${seq}.hl';
			sys.io.File.saveBytes(tmpPath, hlBytes);

			SwfHlJitMailbox.exportedEntry = null;
			var ok = sysLoadPlugin(@:privateAccess tmpPath.bytes);
			try {
				if (sys.FileSystem.exists(tmpPath))
					sys.FileSystem.deleteFile(tmpPath);
			} catch (_:Dynamic) {}

			if (ok && SwfHlJitMailbox.exportedEntry != null) {
				bundle.nativeDispatch = SwfHlJitMailbox.exportedEntry;
				SwfHlJitMailbox.exportedEntry = null;
				return true;
			}
		} catch (_:Dynamic) {}
		return false;
	}

	static function makeIntCondJump(cc:Int, ra:Int, rb:Int, offset:Int):Opcode {
		return switch (cc) {
			case RegOp.CC_EQ: OJEq(ra, rb, offset);
			case RegOp.CC_NEQ: OJNotEq(ra, rb, offset);
			case RegOp.CC_LT: OJSLt(ra, rb, offset);
			case RegOp.CC_LTE: OJSLte(ra, rb, offset);
			case RegOp.CC_GT: OJSGt(ra, rb, offset);
			case RegOp.CC_GTE: OJSGte(ra, rb, offset);
			case RegOp.CC_NOTLT: OJSGte(ra, rb, offset);
			case RegOp.CC_NOTLTE: OJSGt(ra, rb, offset);
			case RegOp.CC_NOTGT: OJSLte(ra, rb, offset);
			default: OJSLt(ra, rb, offset);
		};
	}

	static function makeFloatCondJump(cc:Int, ra:Int, rb:Int, offset:Int):Opcode {
		return switch (cc) {
			case RegOp.CC_EQ: OJEq(ra, rb, offset);
			case RegOp.CC_NEQ: OJNotEq(ra, rb, offset);
			case RegOp.CC_LT: OJSLt(ra, rb, offset);
			case RegOp.CC_LTE: OJSLte(ra, rb, offset);
			case RegOp.CC_GT: OJSGt(ra, rb, offset);
			case RegOp.CC_GTE: OJSGte(ra, rb, offset);
			case RegOp.CC_NOTLT: OJNotLt(ra, rb, offset);
			case RegOp.CC_NOTLTE: OJNotGte(rb, ra, offset);
			case RegOp.CC_NOTGT: OJNotLt(rb, ra, offset);
			default: OJNotGte(ra, rb, offset);
		};
	}

	static function patchJumpOffset(op:Opcode, rel:Int):Opcode {
		return switch (op) {
			case OJAlways(_): OJAlways(rel);
			case OJTrue(r, _): OJTrue(r, rel);
			case OJFalse(r, _): OJFalse(r, rel);
			case OJNull(r, _): OJNull(r, rel);
			case OJNotNull(r, _): OJNotNull(r, rel);
			case OJEq(a, b, _): OJEq(a, b, rel);
			case OJNotEq(a, b, _): OJNotEq(a, b, rel);
			case OJSLt(a, b, _): OJSLt(a, b, rel);
			case OJSLte(a, b, _): OJSLte(a, b, rel);
			case OJSGt(a, b, _): OJSGt(a, b, rel);
			case OJSGte(a, b, _): OJSGte(a, b, rel);
			case OJNotLt(a, b, _): OJNotLt(a, b, rel);
			case OJNotGte(a, b, _): OJNotGte(a, b, rel);
			default: op;
		};
	}

	static function emitHlCall(ops:Array<Opcode>, dst:Int, findex:Int, args:Array<Int>):Void {
		switch (args.length) {
			case 0: ops.push(OCall0(dst, findex));
			case 1: ops.push(OCall1(dst, findex, args[0]));
			case 2: ops.push(OCall2(dst, findex, args[0], args[1]));
			case 3: ops.push(OCall3(dst, findex, args[0], args[1], args[2]));
			case 4: ops.push(OCall4(dst, findex, args[0], args[1], args[2], args[3]));
			default: ops.push(OCallN(dst, findex, args));
		}
	}
	#end

	/**
	 * Backend 2: Pure-Haxe 3-Address Register-IR Executor (`HL/C -O3` & non-JIT targets).
	 */
	static function sameVecBindings(a:Array<JitVecBinding>, b:Array<JitVecBinding>):Bool {
		if (a.length < b.length)
			return false;
		for (i in 0...b.length) {
			var va = a[i];
			var vb = b[i];
			if (va.isParam || vb.isParam || va.index != vb.index || va.elemKind != vb.elemKind)
				return false;
		}
		return true;
	}

	static function ensureRegCapacity(needI:Int, needF:Int):Void {
		if (regPoolI == null) {
			var initI = REG_POOL_CAP > needI ? REG_POOL_CAP : (needI + 4096);
			var initF = REG_POOL_CAP > needF ? REG_POOL_CAP : (needF + 4096);
			var pi = new Array<Int>();
			var pf = new Array<Float>();
			pi.resize(initI);
			pf.resize(initF);
			for (i in 0...initI) pi[i] = 0;
			for (i in 0...initF) pf[i] = 0.0;
			regPoolI = pi;
			regPoolF = pf;
			return;
		}
		if (needI > regPoolI.length) {
			var oldLenI = regPoolI.length;
			var nextLenI = oldLenI << 1;
			while (nextLenI < needI) nextLenI = nextLenI << 1;
			regPoolI.resize(nextLenI);
			for (i in oldLenI...nextLenI) regPoolI[i] = 0;
		}
		if (needF > regPoolF.length) {
			var oldLenF = regPoolF.length;
			var nextLenF = oldLenF << 1;
			while (nextLenF < needF) nextLenF = nextLenF << 1;
			regPoolF.resize(nextLenF);
			for (i in oldLenF...nextLenF) regPoolF[i] = 0.0;
		}
	}

	public static function executeRegDispatch(bundle:SwfClassJitBundle, methodId:Int, slotTags:Array<Int>, slotNums:Array<Float>,
			arenaNums:Array<Float>, argBase:Int, gasRef:Array<Int>, ?domMem:SwfAvm2ByteArray,
			?vec0:SwfAvm2Vector, ?vec1:SwfAvm2Vector, ?hostCall:(Int, Int, Float, Float) -> Float,
			?arr0:Array<Dynamic>, ?arr1:Array<Dynamic>):Float {
		var m = bundle.methods[methodId];
		var iBase = regTopI;
		var fBase = regTopF;
		ensureRegCapacity(iBase + m.numIntRegs + 16, fBase + m.numFloatRegs + 16);
		regTopI = iBase + m.numIntRegs;
		regTopF = fBase + m.numFloatRegs;
		var pi = regPoolI;
		var pf = regPoolF;
		for (i in 0...m.numIntRegs)
			pi[iBase + i] = 0;
		for (i in 0...m.numFloatRegs)
			pf[fBase + i] = 0.0;

		var pI = 0;
		var pF = 0;
		for (k in 0...m.paramKinds.length) {
			var pk = m.paramKinds[k];
			if (pk == JFloat)
				pf[fBase + (pF++)] = arenaNums[argBase + k];
			else if (pk == JBool)
				pi[iBase + (pI++)] = arenaNums[argBase + k] != 0.0 ? 1 : 0;
			else if (pk == JInt)
				pi[iBase + (pI++)] = SwfAvm2Builtins.floatToInt32Fast(arenaNums[argBase + k]);
		}
		var res = 0.0;
		try {
			res = runRegLoop(bundle, m, iBase, fBase, slotTags, slotNums, gasRef, domMem, vec0, vec1, hostCall, arr0, arr1);
		} catch (e:Dynamic) {
			regTopI = iBase;
			regTopF = fBase;
			throw e;
		}
		regTopI = iBase;
		regTopF = fBase;
		return res;
	}

	static function runRegLoop(bundle:SwfClassJitBundle, m:SwfRegMethod, iBase:Int, fBase:Int,
			slotTags:Array<Int>, slotNums:Array<Float>, gasRef:Array<Int>, domMem:Null<SwfAvm2ByteArray>,
			vec0:Null<SwfAvm2Vector>, vec1:Null<SwfAvm2Vector>, hostCall:Null<(Int, Int, Float, Float) -> Float>,
			arr0:Null<Array<Dynamic>> = null, arr1:Null<Array<Dynamic>> = null):Float {
		#if hl
		var codeRaw:HlBytesAccess<Int> = HlBytes.getArray(m.code);
		var icRaw:HlBytesAccess<Int> = HlBytes.getArray(m.intConsts);
		var fcRaw:HlBytesAccess<Float> = HlBytes.getArray(m.floatConsts);
		var ri:HlBytesAccess<Int> = HlBytes.getArray(regPoolI);
		var rf:HlBytesAccess<Float> = HlBytes.getArray(regPoolF);
		var sTags:HlBytesAccess<Int> = HlBytes.getArray(slotTags);
		var sNums:HlBytesAccess<Float> = HlBytes.getArray(slotNums);
		#else
		var codeRaw = m.code;
		var icRaw = m.intConsts;
		var fcRaw = m.floatConsts;
		var ri = regPoolI;
		var rf = regPoolF;
		var sTags = slotTags;
		var sNums = slotNums;
		#end

		var domData:Null<Bytes> = domMem != null ? domMem.data : null;
		var domLen:Int = domMem != null ? domMem.byteLength : 0;
		#if hl
		var ai0 = arr0 != null ? SwfAvm2Array.asDenseI32(arr0) : null;
		var ai1 = arr1 != null ? SwfAvm2Array.asDenseI32(arr1) : null;
		#end
		var v0Len:Int = vec0 != null ? vec0.getLength() : (#if hl ai0 != null ? ai0.length : #end (arr0 != null ? arr0.length : -1));
		var v1Len:Int = vec1 != null ? vec1.getLength() : (#if hl ai1 != null ? ai1.length : #end (arr1 != null ? arr1.length : -1));

		var gas = gasRef[0];
		var pc = 0;

		while (true) {
			var b = pc << 2;
			var op = codeRaw[b];
			var dst = codeRaw[b + 1];
			var a = codeRaw[b + 2];
			var bc = codeRaw[b + 3];
			pc++;

			switch (op) {
				case RegOp.NOP:
				case RegOp.LABEL:
					if (bc == -1) {
						gasRef[0] = gas;
						gasRef[2] = 1;
						return 0.0;
					}
					gas -= a;
					if (gas < 0) {
						if (bc > 0) {
							pc = bc;
						} else {
							gasRef[0] = gas;
							gasRef[2] = 1;
							return 0.0;
						}
					}
				case RegOp.GAS_CHARGE:
					gas -= a;
				case RegOp.CONST_I:
					ri[iBase + dst] = icRaw[a];
				case RegOp.CONST_F:
					rf[fBase + dst] = fcRaw[a];
				case RegOp.MOV_I:
					ri[iBase + dst] = ri[iBase + a];
				case RegOp.MOV_F:
					rf[fBase + dst] = rf[fBase + a];
				case RegOp.I2F:
					rf[fBase + dst] = (ri[iBase + a] : Float);
				case RegOp.U2F:
					var uv = ri[iBase + a];
					rf[fBase + dst] = uv < 0 ? (uv : Float) + 4294967296.0 : (uv : Float);
				case RegOp.F2I:
					ri[iBase + dst] = SwfAvm2Builtins.floatToInt32Fast(rf[fBase + a]);
				case RegOp.ADD_I:
					ri[iBase + dst] = ri[iBase + a] + ri[iBase + bc];
				case RegOp.SUB_I:
					ri[iBase + dst] = ri[iBase + a] - ri[iBase + bc];
				case RegOp.MUL_I:
					ri[iBase + dst] = ri[iBase + a] * ri[iBase + bc];
				case RegOp.MOD_I:
					var modB = ri[iBase + bc];
					ri[iBase + dst] = (modB == 0 || modB == -1) ? 0 : (ri[iBase + a] % modB);
				case RegOp.NEG_I:
					ri[iBase + dst] = -ri[iBase + a];
				case RegOp.INCR_I:
					ri[iBase + dst] = ri[iBase + dst] + 1;
				case RegOp.DECR_I:
					ri[iBase + dst] = ri[iBase + dst] - 1;
				case RegOp.SHL_I:
					ri[iBase + dst] = regSafeShl(ri[iBase + a], ri[iBase + bc]);
				case RegOp.SHR_I:
					ri[iBase + dst] = regSafeShr(ri[iBase + a], ri[iBase + bc]);
				case RegOp.USHR_I:
					ri[iBase + dst] = regSafeUshr(ri[iBase + a], ri[iBase + bc]);
				case RegOp.AND_I:
					ri[iBase + dst] = ri[iBase + a] & ri[iBase + bc];
				case RegOp.OR_I:
					ri[iBase + dst] = ri[iBase + a] | ri[iBase + bc];
				case RegOp.XOR_I:
					ri[iBase + dst] = ri[iBase + a] ^ ri[iBase + bc];
				case RegOp.BITNOT_I:
					ri[iBase + dst] = ~ri[iBase + a];
				case RegOp.NOT_B:
					ri[iBase + dst] = ri[iBase + a] == 0 ? 1 : 0;
				case RegOp.SIGN1_I:
					ri[iBase + dst] = (ri[iBase + a] & 1) != 0 ? -1 : 0;
				case RegOp.SIGN8_I:
					var s8 = ri[iBase + a] & 0xFF;
					ri[iBase + dst] = s8 >= 128 ? s8 - 256 : s8;
				case RegOp.SIGN16_I:
					var s16 = ri[iBase + a] & 0xFFFF;
					ri[iBase + dst] = s16 >= 32768 ? s16 - 65536 : s16;
				case RegOp.MOPS_LI8:
					var ma8 = ri[iBase + a];
					if (domData == null || ma8 < 0 || domLen < 1 || ma8 > domLen - 1) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					ri[iBase + dst] = domData.get(ma8);
				case RegOp.MOPS_LI16:
					var ma16 = ri[iBase + a];
					if (domData == null || ma16 < 0 || domLen < 2 || ma16 > domLen - 2) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					ri[iBase + dst] = domData.getUInt16(ma16);
				case RegOp.MOPS_LI32:
					var ma32 = ri[iBase + a];
					if (domData == null || ma32 < 0 || domLen < 4 || ma32 > domLen - 4) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					ri[iBase + dst] = domData.getInt32(ma32);
				case RegOp.MOPS_LF32:
					var maf32 = ri[iBase + a];
					if (domData == null || maf32 < 0 || domLen < 4 || maf32 > domLen - 4) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					rf[fBase + dst] = domData.getFloat(maf32);
				case RegOp.MOPS_LF64:
					var maf64 = ri[iBase + a];
					if (domData == null || maf64 < 0 || domLen < 8 || maf64 > domLen - 8) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					rf[fBase + dst] = domData.getDouble(maf64);
				case RegOp.MOPS_SI8:
					var sa8 = ri[iBase + dst];
					if (domData == null || sa8 < 0 || domLen < 1 || sa8 > domLen - 1) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					domData.set(sa8, ri[iBase + a] & 0xFF);
				case RegOp.MOPS_SI16:
					var sa16 = ri[iBase + dst];
					if (domData == null || sa16 < 0 || domLen < 2 || sa16 > domLen - 2) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					domData.setUInt16(sa16, ri[iBase + a] & 0xFFFF);
				case RegOp.MOPS_SI32:
					var sa32 = ri[iBase + dst];
					if (domData == null || sa32 < 0 || domLen < 4 || sa32 > domLen - 4) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					domData.setInt32(sa32, ri[iBase + a]);
				case RegOp.MOPS_SF32:
					var saf32 = ri[iBase + dst];
					if (domData == null || saf32 < 0 || domLen < 4 || saf32 > domLen - 4) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					domData.setFloat(saf32, rf[fBase + a]);
				case RegOp.MOPS_SF64:
					var saf64 = ri[iBase + dst];
					if (domData == null || saf64 < 0 || domLen < 8 || saf64 > domLen - 8) { gasRef[0] = gas; gasRef[2] = 3; return 0.0; }
					domData.setDouble(saf64, rf[fBase + a]);
				case RegOp.VEC_LEN:
					var vLen = a == 0 ? v0Len : v1Len;
					if (vLen < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					ri[iBase + dst] = vLen;
				case RegOp.VEC_GET_I:
					var vIdx = ri[iBase + a];
					var vl = bc == 0 ? v0Len : v1Len;
					if (vl < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					if (vIdx < 0 || vIdx >= vl) { gasRef[0] = gas; gasRef[2] = 5; return 0.0; }
					ri[iBase + dst] = (bc == 0 ? vec0 : vec1).intItems[vIdx];
				case RegOp.VEC_GET_F:
					var vIdxF = ri[iBase + a];
					var vlF = bc == 0 ? v0Len : v1Len;
					if (vlF < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					if (vIdxF < 0 || vIdxF >= vlF) { gasRef[0] = gas; gasRef[2] = 5; return 0.0; }
					rf[fBase + dst] = (bc == 0 ? vec0 : vec1).floatItems[vIdxF];
				case RegOp.VEC_SET_I:
					var wIdx = ri[iBase + dst];
					var wvl = bc == 0 ? v0Len : v1Len;
					if (wvl < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					if (wIdx < 0 || wIdx >= wvl) { gasRef[0] = gas; gasRef[2] = 5; return 0.0; }
					(bc == 0 ? vec0 : vec1).intItems[wIdx] = ri[iBase + a];
				case RegOp.VEC_SET_F:
					var wIdxF = ri[iBase + dst];
					var wvlF = bc == 0 ? v0Len : v1Len;
					if (wvlF < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					if (wIdxF < 0 || wIdxF >= wvlF) { gasRef[0] = gas; gasRef[2] = 5; return 0.0; }
					(bc == 0 ? vec0 : vec1).floatItems[wIdxF] = rf[fBase + a];
				case RegOp.ARR_GET_I:
					var aIdx = ri[iBase + a];
					var avl = bc == 0 ? v0Len : v1Len;
					if (avl < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					if (aIdx < 0 || aIdx >= avl) {
						ri[iBase + dst] = 0;
					} else {
						#if hl
						var tAi = bc == 0 ? ai0 : ai1;
						ri[iBase + dst] = tAi != null ? SwfAvm2Array.getFast(tAi, aIdx) : Std.int((bc == 0 ? arr0 : arr1)[aIdx]);
						#else
						ri[iBase + dst] = Std.int((bc == 0 ? arr0 : arr1)[aIdx]);
						#end
					}
				case RegOp.ARR_SET_I:
					var awIdx = ri[iBase + dst];
					var awvl = bc == 0 ? v0Len : v1Len;
					if (awvl < 0) { gasRef[0] = gas; gasRef[2] = 4; return 0.0; }
					var awVal = ri[iBase + a];
					#if hl
					var wAi = bc == 0 ? ai0 : ai1;
					if (wAi != null && awIdx >= 0 && awIdx < awvl) {
						SwfAvm2Array.setFast(wAi, awIdx, awVal);
					} else if (wAi != null && awIdx == awvl) {
						wAi.push(awVal);
						if (bc == 0) v0Len = wAi.length; else v1Len = wAi.length;
					} else if (hostCall != null) {
						gasRef[0] = gas;
						hostCall(20 + bc, 0, awIdx, awVal);
						if (gasRef[2] != 0) return 0.0;
						gas = gasRef[0];
						ai0 = arr0 != null ? SwfAvm2Array.asDenseI32(arr0) : null;
						ai1 = arr1 != null ? SwfAvm2Array.asDenseI32(arr1) : null;
						v0Len = vec0 != null ? vec0.getLength() : (ai0 != null ? ai0.length : (arr0 != null ? arr0.length : -1));
						v1Len = vec1 != null ? vec1.getLength() : (ai1 != null ? ai1.length : (arr1 != null ? arr1.length : -1));
					}
					#else
					if (awIdx >= 0 && awIdx < 1000000) {
						var tArr = bc == 0 ? arr0 : arr1;
						if (tArr != null) {
							while (tArr.length <= awIdx) tArr.push(SwfAvm2Undefined.VALUE);
							tArr[awIdx] = awVal;
							if (bc == 0) v0Len = tArr.length; else v1Len = tArr.length;
						}
					}
					#end
				case RegOp.ADD_F:
					rf[fBase + dst] = rf[fBase + a] + rf[fBase + bc];
				case RegOp.SUB_F:
					rf[fBase + dst] = rf[fBase + a] - rf[fBase + bc];
				case RegOp.MUL_F:
					rf[fBase + dst] = rf[fBase + a] * rf[fBase + bc];
				case RegOp.DIV_F:
					rf[fBase + dst] = rf[fBase + a] / rf[fBase + bc];
				case RegOp.MOD_F:
					rf[fBase + dst] = rf[fBase + a] % rf[fBase + bc];
				case RegOp.NEG_F:
					rf[fBase + dst] = -rf[fBase + a];
				case RegOp.MATH_ABS_F:
					rf[fBase + dst] = Math.abs(rf[fBase + a]);
				case RegOp.MATH_MIN_F:
					rf[fBase + dst] = Math.min(rf[fBase + a], rf[fBase + bc]);
				case RegOp.MATH_MAX_F:
					rf[fBase + dst] = Math.max(rf[fBase + a], rf[fBase + bc]);
				case RegOp.MATH_UNARY_F:
					var ux = rf[fBase + a];
					rf[fBase + dst] = switch (bc) {
						case NAT_SQRT: Math.sqrt(ux);
						case NAT_SIN: Math.sin(ux);
						case NAT_COS: Math.cos(ux);
						case NAT_TAN: Math.tan(ux);
						case NAT_FFLOOR: Math.ffloor(ux);
						case NAT_FCEIL: Math.fceil(ux);
						case NAT_EXP: Math.exp(ux);
						case NAT_LOG: Math.log(ux);
						default: 0.0;
					};
				case RegOp.MATH_BINARY_F:
					var bx1 = rf[fBase + a];
					var bx2 = rf[fBase + (bc & 0x00FFFFFF)];
					rf[fBase + dst] = ((bc >>> 24) & 0xFF) == NAT_ATAN2 ? Math.atan2(bx1, bx2) : Math.pow(bx1, bx2);
				case RegOp.HOST_OP_F:
					gasRef[0] = gas;
					var hRes = hostCall != null
						? hostCall(a & 0xFF, a >>> 8, rf[fBase + (bc & 0xFFFF)], rf[fBase + ((bc >>> 16) & 0xFFFF)])
						: 0.0;
					#if hl
					ri = HlBytes.getArray(regPoolI);
					rf = HlBytes.getArray(regPoolF);
					sTags = HlBytes.getArray(slotTags);
					sNums = HlBytes.getArray(slotNums);
					#else
					ri = regPoolI;
					rf = regPoolF;
					#end
					if (domMem != null && domMem.runtime != null && domMem.runtime.domainMemory != null)
						domMem = domMem.runtime.domainMemory;
					domData = domMem != null ? domMem.data : null;
					domLen = domMem != null ? domMem.byteLength : 0;
					#if hl
					ai0 = arr0 != null ? SwfAvm2Array.asDenseI32(arr0) : null;
					ai1 = arr1 != null ? SwfAvm2Array.asDenseI32(arr1) : null;
					#end
					v0Len = vec0 != null ? vec0.getLength() : (#if hl ai0 != null ? ai0.length : #end (arr0 != null ? arr0.length : -1));
					v1Len = vec1 != null ? vec1.getLength() : (#if hl ai1 != null ? ai1.length : #end (arr1 != null ? arr1.length : -1));
					if (gasRef[2] != 0)
						return 0.0;
					gas = gasRef[0];
					rf[fBase + dst] = hRes;
				case RegOp.CMP_I:
					ri[iBase + dst] = evalCmpI(ri[iBase + a], ri[iBase + (bc & 0x00FFFFFF)], (bc >>> 24) & 0xFF) ? 1 : 0;
				case RegOp.CMP_F:
					ri[iBase + dst] = evalCmpF(rf[fBase + a], rf[fBase + (bc & 0x00FFFFFF)], (bc >>> 24) & 0xFF) ? 1 : 0;
				case RegOp.GET_SLOT_I:
					ri[iBase + dst] = SwfAvm2Builtins.floatToInt32Fast(sNums[a]);
				case RegOp.GET_SLOT_F:
					rf[fBase + dst] = sNums[a];
				case RegOp.SET_SLOT_I:
					sNums[dst] = (ri[iBase + a] : Float);
					sTags[dst] = bc;
				case RegOp.SET_SLOT_F:
					sNums[dst] = rf[fBase + a];
					sTags[dst] = SwfAvm2Value.TAG_FLOAT;
				case RegOp.JMP:
					pc = a;
				case RegOp.JNZ_I:
					if (ri[iBase + dst] != 0)
						pc = a;
				case RegOp.JZ_I:
					if (ri[iBase + dst] == 0)
						pc = a;
				case RegOp.JCC_I:
					if (evalCmpI(ri[iBase + dst], ri[iBase + a], (bc >>> 24) & 0xFF))
						pc = bc & 0x00FFFFFF;
				case RegOp.JCC_F:
					if (evalCmpF(rf[fBase + dst], rf[fBase + a], (bc >>> 24) & 0xFF))
						pc = bc & 0x00FFFFFF;
				case RegOp.CALL_SELF:
					gasRef[0] = gas;
					var nextDepth = gasRef[1] + 1;
					if (nextDepth > 64) {
						gasRef[2] = 2;
						return 0.0;
					}
					var cm = bundle.methods[a];
					var nextIBase = regTopI;
					var nextFBase = regTopF;
					ensureRegCapacity(nextIBase + cm.numIntRegs + 16, nextFBase + cm.numFloatRegs + 16);
					regTopI = nextIBase + cm.numIntRegs;
					regTopF = nextFBase + cm.numFloatRegs;
					#if hl
					ri = HlBytes.getArray(regPoolI);
					rf = HlBytes.getArray(regPoolF);
					#else
					ri = regPoolI;
					rf = regPoolF;
					#end
					gasRef[1] = nextDepth;
					for (k in 0...cm.numIntRegs)
						ri[nextIBase + k] = 0;
					for (k in 0...cm.numFloatRegs)
						rf[nextFBase + k] = 0.0;
					var cArgs = m.callArgs[bc];
					var cpI = 0;
					var cpF = 0;
					for (pi in 0...cm.paramKinds.length) {
						if (cm.paramKinds[pi] == JFloat)
							rf[nextFBase + (cpF++)] = rf[fBase + cArgs[pi]];
						else
							ri[nextIBase + (cpI++)] = ri[iBase + cArgs[pi]];
					}
					var cRet = 0.0;
					try {
						cRet = runRegLoop(bundle, cm, nextIBase, nextFBase, slotTags, slotNums, gasRef, domMem, vec0, vec1, hostCall, arr0, arr1);
					} catch (e:Dynamic) {
						regTopI = nextIBase;
						regTopF = nextFBase;
						throw e;
					}
					regTopI = nextIBase;
					regTopF = nextFBase;
					gasRef[1] = nextDepth - 1;
					#if hl
					ri = HlBytes.getArray(regPoolI);
					rf = HlBytes.getArray(regPoolF);
					sTags = HlBytes.getArray(slotTags);
					sNums = HlBytes.getArray(slotNums);
					#else
					ri = regPoolI;
					rf = regPoolF;
					#end
					if (domMem != null && domMem.runtime != null && domMem.runtime.domainMemory != null)
						domMem = domMem.runtime.domainMemory;
					domData = domMem != null ? domMem.data : null;
					domLen = domMem != null ? domMem.byteLength : 0;
					#if hl
					ai0 = arr0 != null ? SwfAvm2Array.asDenseI32(arr0) : null;
					ai1 = arr1 != null ? SwfAvm2Array.asDenseI32(arr1) : null;
					#end
					v0Len = vec0 != null ? vec0.getLength() : (#if hl ai0 != null ? ai0.length : #end (arr0 != null ? arr0.length : -1));
					v1Len = vec1 != null ? vec1.getLength() : (#if hl ai1 != null ? ai1.length : #end (arr1 != null ? arr1.length : -1));
					if (gasRef[2] != 0)
						return 0.0;
					gas = gasRef[0];
					if (cm.retKind == JFloat)
						rf[fBase + dst] = cRet;
					else
						ri[iBase + dst] = SwfAvm2Builtins.floatToInt32Fast(cRet);
				case RegOp.RET_VOID:
					gasRef[0] = gas;
					return 0.0;
				case RegOp.RET_I:
					gasRef[0] = gas;
					return (ri[iBase + dst] : Float);
				case RegOp.RET_F:
					gasRef[0] = gas;
					return rf[fBase + dst];
				default:
					gasRef[0] = gas;
					return 0.0;
			}
		}
	}

	static var _noInlineRegFence:Bool = false;
	static function regSafeShl(a:Int, b:Int):Int { if (_noInlineRegFence) return 0; return a << (b & 31); }
	static function regSafeShr(a:Int, b:Int):Int { if (_noInlineRegFence) return 0; return a >> (b & 31); }
	static function regSafeUshr(a:Int, b:Int):Int { if (_noInlineRegFence) return 0; return a >>> (b & 31); }

	static inline function evalCmpI(a:Int, b:Int, cc:Int):Bool {
		return switch (cc) {
			case RegOp.CC_EQ: a == b;
			case RegOp.CC_NEQ: a != b;
			case RegOp.CC_LT: a < b;
			case RegOp.CC_LTE: a <= b;
			case RegOp.CC_GT: a > b;
			case RegOp.CC_GTE: a >= b;
			case RegOp.CC_NOTLT: !(a < b);
			case RegOp.CC_NOTLTE: !(a <= b);
			case RegOp.CC_NOTGT: !(a > b);
			default: !(a >= b);
		};
	}

	static inline function evalCmpF(a:Float, b:Float, cc:Int):Bool {
		return switch (cc) {
			case RegOp.CC_EQ: a == b;
			case RegOp.CC_NEQ: a != b;
			case RegOp.CC_LT: a < b;
			case RegOp.CC_LTE: a <= b;
			case RegOp.CC_GT: a > b;
			case RegOp.CC_GTE: a >= b;
			case RegOp.CC_NOTLT: !(a < b);
			case RegOp.CC_NOTLTE: !(a <= b);
			case RegOp.CC_NOTGT: !(a > b);
			default: !(a >= b);
		};
	}
}
