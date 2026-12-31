package swf.avm2;

import format.abc.Data;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
import haxe.ds.ObjectMap;
import haxe.io.Bytes;
import swf.SwfLoader;
import swf.SwfModel.SwfMovie;

/** Pre-classified ABC name entry eliminating runtime string sentinels. */
enum ResolvedNameKind {
	RQName(localName:String, packageName:String, qualifiedName:String);
	RMulti(localName:String, packages:Array<String>);
	RRuntimeName(localName:String);
	RLate(packages:Array<String>);
	RRuntimeLate;
	RTypeApply(baseName:String, paramTypeName:String, fullTypeName:String);
}

/**
 * Flat 32-bit integer opcode constants for `Avm2DecodedBody.tape:Array<Int>`.
 * Fixed stride = 4 Ints per instruction: `[op, argA, argB, argC]` (16 bytes contiguous C int* on HashLink).
 */
class Avm2Op {
	public static inline var STRIDE:Int = 4;

	public static inline var NOP:Int = 0;
	public static inline var THROW:Int = 1;
	public static inline var GET_SUPER:Int = 2;
	public static inline var SET_SUPER:Int = 3;
	public static inline var KILL_REG:Int = 4;
	public static inline var JUMP:Int = 5;
	public static inline var SWITCH:Int = 6;
	public static inline var PUSH_WITH:Int = 7;
	public static inline var POP_SCOPE:Int = 8;
	public static inline var NEXT_NAME:Int = 9;
	public static inline var HAS_NEXT:Int = 10;
	public static inline var NEXT_VALUE:Int = 11;
	public static inline var HAS_NEXT2:Int = 12;
	public static inline var PUSH_NULL:Int = 13;
	public static inline var PUSH_UNDEFINED:Int = 14;
	public static inline var PUSH_INT:Int = 15;
	public static inline var PUSH_UINT:Int = 16;
	public static inline var PUSH_FLOAT:Int = 17;
	public static inline var PUSH_STRING:Int = 18;
	public static inline var PUSH_TRUE:Int = 19;
	public static inline var PUSH_FALSE:Int = 20;
	public static inline var PUSH_NAN:Int = 21;
	public static inline var PUSH_NAMESPACE:Int = 22;
	public static inline var POP:Int = 23;
	public static inline var DUP:Int = 24;
	public static inline var SWAP:Int = 25;
	public static inline var PUSH_SCOPE:Int = 26;
	public static inline var NEW_FUNCTION:Int = 27;
	public static inline var CALL_STACK:Int = 28;
	public static inline var CONSTRUCT:Int = 29;
	public static inline var CALL_METHOD:Int = 30;
	public static inline var CALL_STATIC:Int = 31;
	public static inline var CALL_SUPER:Int = 32;
	public static inline var CALL_PROP:Int = 33;
	public static inline var RET_VOID:Int = 34;
	public static inline var RET_VALUE:Int = 35;
	public static inline var CONSTRUCT_SUPER:Int = 36;
	public static inline var CONSTRUCT_PROP:Int = 37;
	public static inline var APPLY_TYPE:Int = 38;
	public static inline var NEW_OBJECT:Int = 39;
	public static inline var NEW_ARRAY:Int = 40;
	public static inline var NEW_ACTIVATION:Int = 41;
	public static inline var NEW_CLASS:Int = 42;
	public static inline var GET_DESCENDANTS:Int = 43;
	public static inline var NEW_CATCH:Int = 44;
	public static inline var FIND_PROP:Int = 45;
	public static inline var FIND_DEF:Int = 46;
	public static inline var GET_LEX:Int = 47;
	public static inline var SET_PROP:Int = 48;
	public static inline var GET_PROP:Int = 49;
	public static inline var DELETE_PROP:Int = 50;
	public static inline var GET_LOCAL:Int = 51;
	public static inline var SET_LOCAL:Int = 52;
	public static inline var GET_THIS:Int = 53;
	public static inline var SET_THIS:Int = 54;
	public static inline var GET_GLOBAL_SCOPE:Int = 55;
	public static inline var GET_SCOPE_OBJ:Int = 56;
	public static inline var GET_SLOT:Int = 57;
	public static inline var SET_SLOT:Int = 58;
	public static inline var GET_GLOBAL_SLOT:Int = 59;
	public static inline var SET_GLOBAL_SLOT:Int = 60;
	public static inline var CONVERT_STRING:Int = 61;
	public static inline var COERCE_STRING:Int = 62;
	public static inline var CONVERT_INT:Int = 63;
	public static inline var CONVERT_UINT:Int = 64;
	public static inline var CONVERT_DOUBLE:Int = 65;
	public static inline var CONVERT_BOOL:Int = 66;
	public static inline var CONVERT_OBJECT:Int = 67;
	public static inline var COERCE_ANY:Int = 68;
	public static inline var COERCE_OBJECT:Int = 69;
	public static inline var COERCE_TYPE:Int = 70;
	public static inline var AS_TYPE:Int = 71;
	public static inline var IS_TYPE:Int = 72;
	public static inline var INCR_LOCAL:Int = 73;
	public static inline var DECR_LOCAL:Int = 74;
	public static inline var TYPE_OF:Int = 75;
	public static inline var INSTANCE_OF:Int = 76;

	// Unboxed arithmetic, bitwise & comparison opcodes
	public static inline var OP_NEG:Int = 77;
	public static inline var OP_INCR:Int = 78;
	public static inline var OP_DECR:Int = 79;
	public static inline var OP_NOT:Int = 80;
	public static inline var OP_BITNOT:Int = 81;
	public static inline var OP_ADD:Int = 82;
	public static inline var OP_SUB:Int = 83;
	public static inline var OP_MUL:Int = 84;
	public static inline var OP_DIV:Int = 85;
	public static inline var OP_MOD:Int = 86;
	public static inline var OP_SHL:Int = 87;
	public static inline var OP_SHR:Int = 88;
	public static inline var OP_USHR:Int = 89;
	public static inline var OP_AND:Int = 90;
	public static inline var OP_OR:Int = 91;
	public static inline var OP_XOR:Int = 92;
	public static inline var OP_EQ:Int = 93;
	public static inline var OP_PHYSEQ:Int = 94;
	public static inline var OP_LT:Int = 95;
	public static inline var OP_LTE:Int = 96;
	public static inline var OP_GT:Int = 97;
	public static inline var OP_GTE:Int = 98;
	public static inline var OP_IS:Int = 99;
	public static inline var OP_AS:Int = 100;
	public static inline var OP_IN:Int = 101;
	public static inline var OP_IINCR:Int = 102;
	public static inline var OP_IDECR:Int = 103;
	public static inline var OP_INEG:Int = 104;
	public static inline var OP_IADD:Int = 105;
	public static inline var OP_ISUB:Int = 106;
	public static inline var OP_IMUL:Int = 107;
	public static inline var OP_SIGN1:Int = 108;
	public static inline var OP_SIGN8:Int = 109;
	public static inline var OP_SIGN16:Int = 110;
	public static inline var UNSUPPORTED:Int = 111;

	// Complete AVM2 closure, E4X-escape, unary & Domain Memory (Alchemy MOPS) opcodes
	public static inline var GET_OUTER_SCOPE:Int = 112;
	public static inline var ESC_XELEM:Int = 113;
	public static inline var ESC_XATTR:Int = 114;
	public static inline var CHECK_FILTER:Int = 115;
	public static inline var OP_UNPLUS:Int = 116;
	public static inline var MOPS_LI8:Int = 117;
	public static inline var MOPS_LI16:Int = 118;
	public static inline var MOPS_LI32:Int = 119;
	public static inline var MOPS_LF32:Int = 120;
	public static inline var MOPS_LF64:Int = 121;
	public static inline var MOPS_SI8:Int = 122;
	public static inline var MOPS_SI16:Int = 123;
	public static inline var MOPS_SI32:Int = 124;
	public static inline var MOPS_SF32:Int = 125;
	public static inline var MOPS_SF64:Int = 126;

	// Lazy peephole superinstructions (used only in Avm2DecodedBody.fastTape)
	public static inline var FUSED_SET_PROP_FCONST:Int = 127;
	public static inline var FUSED_SET_PROP_ICONST:Int = 128;
	public static inline var FUSED_SET_PROP_LOCAL:Int = 129;
	public static inline var FUSED_GET_PROP_TO_LOCAL:Int = 130;
	public static inline var FUSED_GET_ELEM_TO_LOCAL:Int = 131;
	public static inline var FUSED_CALL_LOCAL_1:Int = 132;
	public static inline var FUSED_CALL_LOCAL_2:Int = 133;
	public static inline var FUSED_IF_LOCAL_LT_ICONST:Int = 134;
	public static inline var FUSED_IF_LOCAL_LT_LOCAL:Int = 135;
	public static inline var FUSED_GET_ACT_SLOT:Int = 136;
	public static inline var FUSED_IINCR_ACT_SLOT:Int = 137;
	public static inline var FUSED_IF_ACT_LT_ICONST:Int = 138;
	public static inline var FUSED_CALL_ACT_1:Int = 139;
	public static inline var FUSED_CALL_ACT_2:Int = 140;
	public static inline var FUSED_SET_PROP_ACT_FCONST:Int = 141;
	public static inline var FUSED_SET_PROP_ACT_ICONST:Int = 142;
	public static inline var FUSED_GET_PROP_ACT_TO_ACT:Int = 143;
	public static inline var FUSED_GET_ELEM_ACT_TO_ACT:Int = 144;
	public static inline var FUSED_IINCR_IF_ACT_LT_ICONST:Int = 145;
	public static inline var FUSED_INCR_IF_LOCAL_LT_ICONST:Int = 146;
	public static inline var FUSED_INCR_IF_LOCAL_LT_LOCAL:Int = 147;
	public static inline var FUSED_IF_ACT_LT_ACT:Int = 148;
	public static inline var FUSED_IINCR_IF_ACT_LT_ACT:Int = 149;
	public static inline var FUSED_GET_ELEM_BITAND_TO_LOCAL:Int = 150;
	public static inline var FUSED_LEX_SET_PROP_LOCAL:Int = 151;

	// Jump style integer codes (eliminates JumpStyle enum matching in hot loop)
	public static inline var J_ALWAYS:Int = 0;
	public static inline var J_TRUE:Int = 1;
	public static inline var J_FALSE:Int = 2;
	public static inline var J_EQ:Int = 3;
	public static inline var J_NEQ:Int = 4;
	public static inline var J_LT:Int = 5;
	public static inline var J_LTE:Int = 6;
	public static inline var J_GT:Int = 7;
	public static inline var J_GTE:Int = 8;
	public static inline var J_PHYSEQ:Int = 9;
	public static inline var J_PHYSNEQ:Int = 10;
	public static inline var J_NOTLT:Int = 11;
	public static inline var J_NOTLTE:Int = 12;
	public static inline var J_NOTGT:Int = 13;
	public static inline var J_NOTGTE:Int = 14;

	public static function legacyName(op:Int, flagC:Int):String {
		return switch (op) {
			case THROW: "OThrow";
			case JUMP: "OJump";
			case SWITCH: "OSwitch";
			case CALL_PROP: (flagC & 2) != 0 ? "OCallPropLex" : ((flagC & 1) != 0 ? "OCallProperty" : "OCallPropVoid");
			case CALL_SUPER: (flagC & 1) != 0 ? "OCallSuper" : "OCallSuperVoid";
			case CONSTRUCT_SUPER: "OConstructSuper";
			case CONSTRUCT_PROP: "OConstructProperty";
			case CONSTRUCT: "OConstruct";
			case CALL_STACK: "OCallStack";
			case GET_PROP: "OGetProp";
			case SET_PROP: flagC != 0 ? "OInitProp" : "OSetProp";
			case GET_LEX: "OGetLex";
			case GET_OUTER_SCOPE: "OGetOuterScope";
			case FIND_PROP: flagC != 0 ? "OFindPropStrict" : "OFindProp";
			default: 'Op#$op';
		};
	}
}

typedef Avm2TryHandler = {
	final startPc:Int;
	final endPc:Int;
	final targetPc:Int;
	final catchTypeName:String;
	final varName:Null<String>;
};

class Avm2DecodedBody {
	static var nextGlobalBodyId:Int = 0;
	public final globalBodyId:Int;
	public final unitIndex:Int;
	public final methodIndex:Int;
	public final debugName:String;
	public final maxStack:Int;
	public final numRegs:Int;
	public final opCount:Int;
	/** Contiguous 4-Int stride instruction tape (`ArrayBytes_Int` on HashLink). */
	public final tape:Array<Int>;
	public final offsets:Array<Int>;
	/** Unboxed `ArrayBytes_Float` side pool for double & uint constants. */
	public final floatConsts:Array<Float>;
	public final stringConsts:Array<String>;
	public final namePool:Array<ResolvedNameKind>;
	public final nameLocals:Array<String>;
	public final nameStaticFlags:Array<Int>;
	public final namePackages:Array<Null<Array<String>>>;
	public final switchTables:Array<Array<Int>>;
	public final handlers:Array<Avm2TryHandler>;
	public final activationSlots:Map<Int, String>;
	public final activationSlotTypes:Map<Int, Int> = new Map();
	public var actIntSlotMask:Int = 0;
	public var activationJitState:Int = 0;
	public final icCount:Int;

	// Pre-decoded AS3 method signature metadata (optional params, ...rest, arguments, typed params)
	public var returnTypeName:String = "*";
	public var returnTypeCode:Int = 0;
	public final paramCount:Int;
	public final paramTypeCodes:Array<Int>;
	public final paramTypeNames:Array<String>;
	public final optStartParam:Int;
	public final optTags:Array<Int>;
	public final optNums:Array<Float>;
	public final optObjs:Array<Dynamic>;
	public final needsRest:Bool;
	public final needsArguments:Bool;
	public final hasComplexSig:Bool;
	public final isAllAnyOrObjSig:Bool;

	public var jitSlotIndex:Int = -2;
	public var mixedHeat:Int = 0;
	#if hl
	public var lazyWholePlan:Null<Dynamic> = null;
	#end
	public var fastTape:Null<Array<Int>> = null;
	public final paramTargetClasses:Array<Null<AbcClassInfo>> = [];
	public var paramClassesResolved:Bool = false;

	public function new(unitIndex:Int, methodIndex:Int, debugName:String, maxStack:Int, numRegs:Int, opCount:Int, tape:Array<Int>, offsets:Array<Int>,
			floatConsts:Array<Float>, stringConsts:Array<String>, namePool:Array<ResolvedNameKind>, nameLocals:Array<String>, nameStaticFlags:Array<Int>, namePackages:Array<Null<Array<String>>>,
			switchTables:Array<Array<Int>>, handlers:Array<Avm2TryHandler>, activationSlots:Map<Int, String>, icCount:Int,
			paramCount:Int, paramTypeCodes:Array<Int>, paramTypeNames:Array<String>, optStartParam:Int,
			optTags:Array<Int>, optNums:Array<Float>, optObjs:Array<Dynamic>, needsRest:Bool, needsArguments:Bool, hasComplexSig:Bool) {
		this.globalBodyId = nextGlobalBodyId++;
		this.unitIndex = unitIndex;
		this.methodIndex = methodIndex;
		this.debugName = debugName;
		this.maxStack = maxStack;
		this.numRegs = numRegs;
		this.opCount = opCount;
		this.tape = tape;
		this.offsets = offsets;
		this.floatConsts = floatConsts;
		this.stringConsts = stringConsts;
		this.namePool = namePool;
		this.nameLocals = nameLocals;
		this.nameStaticFlags = nameStaticFlags;
		this.namePackages = namePackages;
		this.switchTables = switchTables;
		this.handlers = handlers;
		this.activationSlots = activationSlots;
		this.icCount = icCount;
		this.paramCount = paramCount;
		this.paramTypeCodes = paramTypeCodes;
		this.paramTypeNames = paramTypeNames;
		this.optStartParam = optStartParam;
		this.optTags = optTags;
		this.optNums = optNums;
		this.optObjs = optObjs;
		this.needsRest = needsRest;
		this.needsArguments = needsArguments;
		this.hasComplexSig = hasComplexSig;
		var allAnyObj = !needsRest && !needsArguments && optStartParam >= paramCount;
		if (allAnyObj) {
			for (tc in paramTypeCodes)
				if (tc != SwfAvm2Value.TYPE_ANY && tc != SwfAvm2Value.TYPE_OBJECT) { allAnyObj = false; break; }
		}
		this.isAllAnyOrObjSig = allAnyObj;
	}
}

typedef AbcSlotTrait = {
	final name:String;
	final slotId:Int;
	final typeName:String;
	final typeCode:Int;
	final defaultValue:Dynamic;
	final isConst:Bool;
	@:optional final isPublic:Null<Bool>;
};

typedef AbcMethodTrait = {
	final name:String;
	final unitIndex:Int;
	final methodIndex:Int;
	final kind:MethodKind;
	@:optional final declaringClass:Null<AbcClassInfo>;
	@:optional final isPublic:Null<Bool>;
};

/** Flattened class descriptor (Ruffle-style VTable) with pre-unboxed slot tables. */
class AbcClassInfo {
	static var nextClassUid:Int = 1;

	public final classUid:Int;
	public final vtableId:Int;
	public var vtableReleased:Bool = false;
	public final unitIndex:Int;
	public final classIndex:Int;
	public final qualifiedName:String;
	public final localName:String;
	public final superName:Null<String>;
	/** Used only when no ABC superclass is linked. Does not capture a VM instance. */
	public final nativeSuper:Null<SwfAvm2NativeBindings.NativeSuper>;
	public final interfaceNames:Array<String>;
	public final allInterfaces:Map<String, Bool> = new Map();
	public final isSealed:Bool;
	public final isInterface:Bool;
	public var isFinal:Bool = false;
	public final iinitMethodIndex:Int;
	public final cinitMethodIndex:Int;

	public var superClass:Null<AbcClassInfo> = null;
	public var rawInstanceFields:Null<Array<Field>> = null;
	public final methods:Map<String, AbcMethodTrait> = new Map();
	public final frameMethods:Map<Int, AbcMethodTrait> = new Map();
	public var hasFrameMethods:Bool = false;
	public final methodByDispId:Map<Int, AbcMethodTrait> = new Map();
	public final getters:Map<String, AbcMethodTrait> = new Map();
	public final setters:Map<String, AbcMethodTrait> = new Map();
	public final slotsByName:Map<String, AbcSlotTrait> = new Map();
	public final slotsById:Map<Int, AbcSlotTrait> = new Map();

	public final staticMethods:Map<String, AbcMethodTrait> = new Map();
	public final staticGetters:Map<String, AbcMethodTrait> = new Map();
	public final staticSetters:Map<String, AbcMethodTrait> = new Map();
	public final staticSlotsByName:Map<String, AbcSlotTrait> = new Map();
	public final staticSlotsById:Map<Int, AbcSlotTrait> = new Map();

	/** Pre-unboxed slot layout tables for O(1) zero-boxing SwfAvm2Object initialization & access. */
	public var jitCompiled:Bool = false;
	public var jitRetryPending:Bool = false;
	public var mixedCompiled:Bool = false;
	public var jitModule:Null<SwfClassJitBundle> = null;
	public var auxJitModule:Null<SwfClassJitBundle> = null;
	#if hl
	public var mixedJitModule:Null<swf.avm2.jit.SwfMixedJit> = null;
	public var lazyWholePlans:Null<Map<Int, swf.avm2.jit.SwfMixedJit.MixedPlan>> = null;
	public var lazyWholeTried:Null<Map<Int, Bool>> = null;
	public var lazyWholeBundles:Null<Array<SwfClassJitBundle>> = null;
	#end
	var _totalTraitMethodCount:Int = -1;
	public function totalTraitMethodCount():Int {
		if (_totalTraitMethodCount >= 0) return _totalTraitMethodCount;
		var cnt = 0;
		for (_ in methods) cnt++;
		for (_ in getters) cnt++;
		for (_ in setters) cnt++;
		for (_ in staticMethods) cnt++;
		for (_ in staticGetters) cnt++;
		for (_ in staticSetters) cnt++;
		_totalTraitMethodCount = cnt;
		return cnt;
	}
	var _objectCapableSlots:Null<Array<AbcSlotTrait>> = null;
	public function getObjectCapableSlots():Array<AbcSlotTrait> {
		if (_objectCapableSlots != null) return _objectCapableSlots;
		var out:Array<AbcSlotTrait> = [];
		for (_ => st in slotsByName) {
			var tc = st.typeCode;
			if (tc == SwfAvm2Value.TYPE_ANY || tc == SwfAvm2Value.TYPE_OBJECT || tc == SwfAvm2Value.TYPE_CUSTOM)
				out.push(st);
		}
		_objectCapableSlots = out;
		return out;
	}
	var _subtypeCache:Null<Map<String, Bool>> = null;
	var _classSubtypeCache:Null<Map<Int, Bool>> = null;
	public var maxSlotId:Int = 0;
	public var hasInstanceGetters:Bool = false;
	public var hasInstanceSetters:Bool = false;
	public final slotLookupNames:Array<String> = [];
	public final slotTypeCodes:Array<Int> = [];
	public final slotTypeNames:Array<String> = [];
	public final slotDefTags:Array<Int> = [];
	public final slotDefNums:Array<Float> = [];
	public final slotDefObjs:Array<Dynamic> = [];

	public var maxStaticSlotId:Int = 0;
	public final staticSlotTypeCodes:Array<Int> = [];
	public final staticSlotTypeNames:Array<String> = [];
	public final staticSlotDefTags:Array<Int> = [];
	public final staticSlotDefNums:Array<Float> = [];
	public final staticSlotDefObjs:Array<Dynamic> = [];

	public function new(vtableId:Int, unitIndex:Int, classIndex:Int, qualifiedName:String, localName:String, superName:Null<String>,
			interfaceNames:Array<String>, isSealed:Bool, isInterface:Bool, iinitMethodIndex:Int, cinitMethodIndex:Int) {
		this.classUid = nextClassUid++;
		this.vtableId = vtableId;
		this.unitIndex = unitIndex;
		this.classIndex = classIndex;
		this.qualifiedName = qualifiedName;
		this.localName = localName;
		this.superName = superName;
		this.nativeSuper = SwfAvm2NativeBindings.resolveSuper(superName);
		this.interfaceNames = interfaceNames;
		this.isSealed = isSealed;
		this.isInterface = isInterface;
		this.iinitMethodIndex = iinitMethodIndex;
		this.cinitMethodIndex = cinitMethodIndex;
		for (iface in interfaceNames)
			registerInterfaceName(iface);
	}

	public function registerInterfaceName(iface:String):Void {
		var norm = StringTools.replace(iface, "::", ".");
		allInterfaces.set(norm, true);
		var dot = norm.lastIndexOf(".");
		if (dot >= 0)
			allInterfaces.set(norm.substr(dot + 1), true);
	}

	public function buildUnboxedSlotLayout():Void {
		hasInstanceGetters = false;
		for (_ in getters) { hasInstanceGetters = true; break; }
		hasInstanceSetters = false;
		for (_ in setters) { hasInstanceSetters = true; break; }
		buildLayoutSide(slotsById, false);
		buildLayoutSide(staticSlotsById, true);
		frameMethods.clear();
		hasFrameMethods = false;
		for (name => mt in methods) {
			if (name.length > 5 && StringTools.startsWith(name, "frame")) {
				var fIdx = Std.parseInt(name.substr(5));
				if (fIdx != null && fIdx >= 1 && ("frame" + fIdx) == name) {
					frameMethods.set(fIdx, mt);
					hasFrameMethods = true;
				}
			}
		}
	}

	function buildLayoutSide(map:Map<Int, AbcSlotTrait>, isStatic:Bool):Void {
		var maxId = 0;
		for (sid in map.keys())
			if (sid > maxId)
				maxId = sid;
		var codes = isStatic ? staticSlotTypeCodes : slotTypeCodes;
		var names = isStatic ? staticSlotTypeNames : slotTypeNames;
		var dTags = isStatic ? staticSlotDefTags : slotDefTags;
		var dNums = isStatic ? staticSlotDefNums : slotDefNums;
		var dObjs = isStatic ? staticSlotDefObjs : slotDefObjs;
		if (isStatic)
			maxStaticSlotId = maxId;
		else
			maxSlotId = maxId;

		var len = maxId + 1;
		codes.resize(len);
		names.resize(len);
		dTags.resize(len);
		dNums.resize(len);
		dObjs.resize(len);
		if (!isStatic) slotLookupNames.resize(len);
		for (i in 0...len) {
			codes[i] = SwfAvm2Value.TYPE_ANY;
			names[i] = "*";
			dTags[i] = SwfAvm2Value.TAG_UNSET;
			dNums[i] = 0.0;
			dObjs[i] = null;
			if (!isStatic) slotLookupNames[i] = null;
		}
		for (sid => st in map) {
			codes[sid] = st.typeCode;
			names[sid] = st.typeName;
			if (!isStatic && slotsByName.get(st.name) == st && !getters.exists(st.name) && !setters.exists(st.name))
				slotLookupNames[sid] = st.name;
			var dv:Dynamic = st.defaultValue;
			if (SwfAvm2Undefined.is(dv)) {
				dTags[sid] = SwfAvm2Value.TAG_UNDEFINED;
			} else if (dv == null) {
				dTags[sid] = SwfAvm2Value.TAG_NULL;
			} else if (Std.isOfType(dv, Bool)) {
				dTags[sid] = SwfAvm2Value.TAG_BOOL;
				dNums[sid] = (cast dv : Bool) ? 1.0 : 0.0;
			} else if (Std.isOfType(dv, Int)) {
				dTags[sid] = SwfAvm2Value.TAG_INT;
				dNums[sid] = ((cast dv : Int) : Float);
			} else if (Std.isOfType(dv, Float)) {
				dTags[sid] = SwfAvm2Value.TAG_FLOAT;
				dNums[sid] = (cast dv : Float);
			} else {
				dTags[sid] = SwfAvm2Value.TAG_OBJ;
				dObjs[sid] = dv;
			}
		}
	}

	public function isSubtypeOfClass(target:AbcClassInfo):Bool {
		if (target == this)
			return true;
		if (_classSubtypeCache != null) {
			var cached = _classSubtypeCache.get(target.classUid);
			if (cached != null)
				return cached;
		} else {
			_classSubtypeCache = new Map();
		}
		var res = isSubtypeOf(target.qualifiedName);
		_classSubtypeCache.set(target.classUid, res);
		return res;
	}

	public function isSubtypeOf(rawTarget:String):Bool {
		if (qualifiedName == rawTarget || localName == rawTarget || rawTarget == "Object" || rawTarget == "*")
			return true;
		var targetName = rawTarget.indexOf("::") >= 0 ? StringTools.replace(rawTarget, "::", ".") : rawTarget;
		if (qualifiedName == targetName || localName == targetName)
			return true;
		if (_subtypeCache != null) {
			var c = _subtypeCache.get(targetName);
			if (c != null)
				return c;
		} else {
			_subtypeCache = new Map();
		}
		var ok = computeIsSubtypeOf(targetName);
		_subtypeCache.set(targetName, ok);
		return ok;
	}

	function computeIsSubtypeOf(targetName:String):Bool {
		if (allInterfaces.exists(targetName))
			return true;
		if (superClass != null && superClass.isSubtypeOf(targetName))
			return true;
		if (superName != null) {
			var normSup = StringTools.replace(superName, "::", ".");
			if (normSup == targetName)
				return true;
			var supDot = normSup.lastIndexOf(".");
			if (supDot >= 0 && normSup.substr(supDot + 1) == targetName)
				return true;
			if (SwfAvm2Builtins.isErrorClassName(normSup) && (targetName == "Error" || targetName == normSup))
				return true;
			if ((normSup == "flash.display.MovieClip" || normSup == "MovieClip")
				&& (targetName == "flash.display.MovieClip" || targetName == "MovieClip" || targetName == "flash.display.Sprite"
					|| targetName == "Sprite" || targetName == "flash.display.DisplayObjectContainer"
					|| targetName == "DisplayObjectContainer" || targetName == "flash.display.InteractiveObject"
					|| targetName == "InteractiveObject" || targetName == "flash.display.DisplayObject"
					|| targetName == "DisplayObject" || targetName == "flash.events.EventDispatcher"
					|| targetName == "EventDispatcher" || targetName == "flash.events.IEventDispatcher"
					|| targetName == "IEventDispatcher"))
				return true;
			if ((normSup == "flash.display.Sprite" || normSup == "Sprite")
				&& (targetName == "flash.display.Sprite" || targetName == "Sprite" || targetName == "flash.display.DisplayObjectContainer"
					|| targetName == "DisplayObjectContainer" || targetName == "flash.display.InteractiveObject"
					|| targetName == "InteractiveObject" || targetName == "flash.display.DisplayObject"
					|| targetName == "DisplayObject" || targetName == "flash.events.EventDispatcher"
					|| targetName == "EventDispatcher" || targetName == "flash.events.IEventDispatcher"
					|| targetName == "IEventDispatcher"))
				return true;
			if (isNativeFlashBaseSubtype(normSup, targetName))
				return true;
		}
		return false;
	}

	public static function isNativeFlashBaseSubtype(normSup:String, targetName:String):Bool {
		var shortSup = normSup.lastIndexOf(".") >= 0 ? normSup.substr(normSup.lastIndexOf(".") + 1) : normSup;
		var shortTgt = targetName.lastIndexOf(".") >= 0 ? targetName.substr(targetName.lastIndexOf(".") + 1) : targetName;
		inline function isEvtDisp():Bool
			return shortTgt == "EventDispatcher" || shortTgt == "IEventDispatcher";
		inline function isDispObj():Bool
			return shortTgt == "DisplayObject" || shortTgt == "IBitmapDrawable" || isEvtDisp();
		inline function isInterObj():Bool
			return shortTgt == "InteractiveObject" || isDispObj();
		inline function isContainer():Bool
			return shortTgt == "DisplayObjectContainer" || isInterObj();
		return switch (shortSup) {
			case "MovieClip": shortTgt == "MovieClip" || shortTgt == "Sprite" || isContainer();
			case "Sprite": shortTgt == "Sprite" || isContainer();
			case "Loader": shortTgt == "Loader" || isContainer();
			case "Stage": shortTgt == "Stage" || isContainer();
			case "DisplayObjectContainer": isContainer();
			case "SimpleButton": shortTgt == "SimpleButton" || isInterObj();
			case "TextField": shortTgt == "TextField" || isInterObj();
			case "InteractiveObject": isInterObj();
			case "Shape": shortTgt == "Shape" || isDispObj();
			case "Bitmap": shortTgt == "Bitmap" || isDispObj();
			case "DisplayObject": isDispObj();
			case "BitmapData": shortTgt == "BitmapData" || shortTgt == "IBitmapDrawable";
			case "Font": shortTgt == "Font";
			case "AVURLLoader": shortTgt == "AVURLLoader" || shortTgt == "URLLoader" || isEvtDisp();
			case "URLStream","AVURLStream": shortTgt == shortSup || shortTgt == "URLStream" || shortTgt == "IDataInput" || isEvtDisp();
			case "TextLine": shortTgt == "TextLine" || isContainer();
			case "GameInput", "GameInputControl", "Accelerometer", "Geolocation", "LocalConnection", "NetConnection", "ShaderJob", "SharedObject",
				"EventDispatcher", "URLLoader", "LoaderInfo", "Timer", "Sound", "SoundChannel", "UncaughtErrorEvents":
				shortTgt == shortSup || isEvtDisp();
			case "Event":
				shortTgt == "Event";
			case "MouseEvent", "TouchEvent", "KeyboardEvent", "TimerEvent", "ProgressEvent", "FocusEvent", "UncaughtErrorEvent":
				shortTgt == shortSup || shortTgt == "Event";
			case "IOErrorEvent", "SecurityErrorEvent":
				shortTgt == shortSup || shortTgt == "ErrorEvent" || shortTgt == "TextEvent" || shortTgt == "Event";
			case "ErrorEvent":
				shortTgt == "ErrorEvent" || shortTgt == "TextEvent" || shortTgt == "Event";
			case "TextEvent", "DataEvent":
				shortTgt == shortSup || shortTgt == "TextEvent" || shortTgt == "Event";
			default: false;
		};
	}
}

typedef AbcUnit = {
	final unitIndex:Int;
	final abc:ABCData;
	final bodies:Map<Int, Function>;
	final decoded:Map<Int, Avm2DecodedBody>;
	final decodedArr:Array<Null<Avm2DecodedBody>>;
	final methodNames:Map<Int, String>;
	final resolvedNames:Map<Int, ResolvedNameKind>;
	final globalSlots:Map<Int, String>;
	#if hl
	var unitMixedJit:Null<swf.avm2.jit.SwfMixedJit>;
	var unitMixedCompiled:Bool;
	var closureJitMap:Null<Map<String, Null<swf.avm2.jit.SwfClosureJit.ClosureJitEntry>>>;
	var activationJitMap:Null<Map<String, Null<swf.avm2.jit.SwfActivationJit.ActivationJitEntry>>>;
	#end
};

typedef AbcScriptDef = {
	final scriptGlobalId:Int;
	final unitIndex:Int;
	final methodIndex:Int;
	final exportedNames:Array<String>;
	final globalMethods:Array<AbcMethodTrait>;
	final globalGetters:Array<AbcMethodTrait>;
	final globalSetters:Array<AbcMethodTrait>;
	final globalVars:Array<{name:String, defaultValue:Dynamic}>;
};

/**
 * Immutable, shareable compiled ABC module across all DoABC tags of one SwfMovie.
 * Decodes bytecode into flat 32-bit integer instruction tapes and unboxed VTable layouts.
 */
class SwfAbcModule {
	/** Set before compiling a shared module. Use a static predicate to avoid retaining a VM. */
	public var deferDisplayMember:Null<String->Bool>;

	static final cache:ObjectMap<SwfMovie, SwfAbcModule> = new ObjectMap();

	/** Fits `< 0x3FFF` (packed 14-bit `SwfAvm2Object.icGuardKey`) and `< 16384` (`MAX_VTABLES` in `avm2_sljit.c`). */
	public static inline var MAX_GLOBAL_VTABLE_ID:Int = 16382;
	static var nextGlobalVTableId:Int = 1;
	static final recycledVTableIds:Array<Int> = [];

	public static function allocGlobalVTableId():Int {
		if (nextGlobalVTableId <= MAX_GLOBAL_VTABLE_ID)
			return nextGlobalVTableId++;
		if (recycledVTableIds.length > 0)
			return recycledVTableIds.pop();
		return 1;
	}

	public static function releaseClassResources(cls:Null<AbcClassInfo>):Void {
		if (cls == null)
			return;
		if (cls.jitModule != null) {
			swf.avm2.jit.SwfSljitNative.disposeBundle(cls.jitModule);
			cls.jitModule = null;
		}
		if (cls.auxJitModule != null) {
			swf.avm2.jit.SwfSljitNative.disposeBundle(cls.auxJitModule);
			cls.auxJitModule = null;
		}
		cls.jitCompiled = false;
		cls.jitRetryPending = false;
		cls.mixedCompiled = false;
		#if hl
		if (cls.mixedJitModule != null) {
			swf.avm2.jit.SwfSljitNative.disposeBundle(cls.mixedJitModule.bundle);
			cls.mixedJitModule = null;
		}
		if (cls.lazyWholeBundles != null) {
			for (lb in cls.lazyWholeBundles)
				swf.avm2.jit.SwfSljitNative.disposeBundle(lb);
			cls.lazyWholeBundles = null;
		}
		cls.lazyWholePlans = null;
		cls.lazyWholeTried = null;
		#end
		if (!cls.vtableReleased && cls.vtableId > 0 && cls.vtableId <= MAX_GLOBAL_VTABLE_ID) {
			cls.vtableReleased = true;
			recycledVTableIds.push(cls.vtableId);
		}
	}

	public final units:Array<Null<AbcUnit>> = [];
	public final classesByName:Map<String, AbcClassInfo> = new Map();
	public final classesByUnit:Array<Array<AbcClassInfo>> = [];
	public final scripts:Array<Null<AbcScriptDef>> = [];
	public final scriptForExport:Map<String, AbcScriptDef> = new Map();
	// Qualified lookups are frequent even for missing members. Keeping a second
	// level per package avoids allocating a string for every namespace probe.
	final packageExports:Map<String, {scripts:Map<String, AbcScriptDef>, count:Int}> = new Map();
	public final parseErrors:Array<String> = [];

	public inline function scriptForPackage(pkg:String, localName:String):Null<AbcScriptDef> {
		var entry = packageExports.get(pkg);
		return entry == null ? null : entry.scripts.get(localName);
	}

	function registerExport(name:String, script:AbcScriptDef):Void {
		if (scriptForExport.exists(name)) return;
		scriptForExport.set(name, script);
		var split = name.lastIndexOf(".");
		if (split <= 0) return;
		var pkg = name.substr(0, split);
		var entry = packageExports.get(pkg);
		if (entry == null) {
			entry = {scripts:new Map(), count:0};
			packageExports.set(pkg, entry);
		}
		entry.scripts.set(name.substr(split + 1), script);
		entry.count++;
	}

	function unregisterExport(name:String, script:AbcScriptDef):Void {
		if (scriptForExport.get(name) != script) return;
		scriptForExport.remove(name);
		var split = name.lastIndexOf(".");
		if (split <= 0) return;
		var pkg = name.substr(0, split);
		var entry = packageExports.get(pkg);
		if (entry != null && entry.scripts.remove(name.substr(split + 1)) && --entry.count == 0)
			packageExports.remove(pkg);
	}

	var _prewarmed:Bool = false;

	/** Pre-decode all ABC method bodies and compile eligible JIT bundles upfront to eliminate mid-fight lazy spikes. */
	public function prewarmAll(compileJit:Bool = true):Void {
		if (!_prewarmed) {
			for (u in 0...units.length) {
				var unit = units[u];
				if (unit == null)
					continue;
				for (m in unit.bodies.keys())
					getDecodedBody(u, m);
			}
			_prewarmed = true;
		}
		// Decoding alone must not suppress a later JIT prewarm. Each class
		// owns its compilation state and skips already completed bundles.
		if (compileJit) {
			for (unitClasses in classesByUnit)
				if (unitClasses != null)
					for (cls in unitClasses)
						if (cls != null) {
							swf.avm2.jit.SwfAbcToHlJit.compileClass(this, cls);
							#if hl
							swf.avm2.jit.SwfAbcToHlJit.compileClassMixed(this, cls);
							#end
						}
			#if hl
			for (u in 0...units.length)
				if (units[u] != null)
					swf.avm2.jit.SwfAbcToHlJit.compileUnit(this, u);
			#end
		}
	}

	public static function releaseUnitResources(unit:Null<AbcUnit>):Void {
		if (unit == null)
			return;
		#if hl
		for (body in unit.decoded) {
			body.mixedHeat = 0;
			body.lazyWholePlan = null;
		}
		if (unit.unitMixedJit != null) {
			swf.avm2.jit.SwfSljitNative.disposeBundle(unit.unitMixedJit.bundle);
			unit.unitMixedJit = null;
		}
		if (unit.closureJitMap != null) {
			for (_ => entry in unit.closureJitMap)
				if (entry != null)
					swf.avm2.jit.SwfSljitNative.disposeBundle(entry.bundle);
			unit.closureJitMap = null;
		}
		if (unit.activationJitMap != null) {
			for (_ => entry in unit.activationJitMap)
				if (entry != null)
					swf.avm2.jit.SwfSljitNative.disposeBundle(entry.bundle);
			unit.activationJitMap = null;
		}
		unit.unitMixedCompiled = false;
		#end
	}

	public function dispose():Void {
		for (unitClasses in classesByUnit) {
			if (unitClasses != null) {
				for (cls in unitClasses)
					releaseClassResources(cls);
			}
		}
		for (unit in units)
			releaseUnitResources(unit);
	}

	public static function evict(movie:SwfMovie):Void {
		if (movie == null)
			return;
		var existing = cache.get(movie);
		if (existing != null) {
			cache.remove(movie);
			existing.dispose();
		}
	}

	public static function forMovie(movie:SwfMovie):SwfAbcModule {
		if (movie == null)
			return new SwfAbcModule(null);
		var existing = cache.get(movie);
		if (existing != null)
			return existing;
		var created = new SwfAbcModule(movie);
		cache.set(movie, created);
		return created;
	}

	public static function fromSwfBytes(swfBytes:Bytes):SwfAbcModule {
		if (swfBytes.length >= 3 && swfBytes.getString(0, 3) == "ZWS")
			swfBytes = @:privateAccess swf.SwfLoader.normalize(swfBytes);
		var swf = new format.swf.Reader(new haxe.io.BytesInput(swfBytes)).read();
		var abcs:Array<ABCData> = [];
		for (tag in swf.tags) {
			switch (tag) {
				case TActionScript3(data, _):
					abcs.push(new format.abc.Reader(new haxe.io.BytesInput(data)).read());
				default:
			}
		}
		return fromAbcList(abcs);
	}

	public static function fromAbcList(abcs:Array<ABCData>):SwfAbcModule {
		var m = new SwfAbcModule(null);
		for (abc in abcs)
			m.addAbc(abc);
		m.flattenInheritance();
		return m;
	}

	public function new(movie:Null<SwfMovie>) {
		if (movie != null && movie.scripts != null) {
			for (i in 0...movie.scripts.length) {
				var scriptTag = movie.scripts[i];
				if (scriptTag == null || scriptTag.abcBytes == null)
					continue;
				try {
					addAbc(SwfLoader.parseABC(scriptTag));
				} catch (e:Dynamic) {
					parseErrors.push('DoABC[$i]: $e');
				}
			}
			flattenInheritance();
		}
	}

	/** Dynamically append all DoABC tags of a child SWF (loaded via AS3 Loader.load / loadBytes) without mutating existing VTables. */
	public function appendMovie(subMovie:SwfMovie):{startUnit:Int, endUnit:Int, startScript:Int, endScript:Int, newClasses:Array<AbcClassInfo>} {
		var startUnit = units.length;
		var startScript = scripts.length;
		var batchMap:Map<String, AbcClassInfo> = new Map();
		var newClasses:Array<AbcClassInfo> = [];
		if (subMovie != null && subMovie.scripts != null) {
			for (i in 0...subMovie.scripts.length) {
				var scriptTag = subMovie.scripts[i];
				if (scriptTag == null || scriptTag.abcBytes == null)
					continue;
				try {
					addAbc(SwfLoader.parseABC(scriptTag), batchMap, newClasses);
				} catch (e:Dynamic) {
					parseErrors.push('SubDoABC[$i]: $e');
				}
			}
			if (units.length > startUnit)
				flattenInheritanceRange(startUnit, units.length, batchMap);
		}
		return {
			startUnit: startUnit,
			endUnit: units.length,
			startScript: startScript,
			endScript: scripts.length,
			newClasses: newClasses
		};
	}

	/** Release an appended branch SWF's ABC units, scripts, classes, native SLJIT bundles, and recycled VTable IDs. */
	public function detachAppendedRange(startUnit:Int, endUnit:Int, startScript:Int, endScript:Int, addedClasses:Null<Array<AbcClassInfo>>):Void {
		if (addedClasses != null) {
			for (cls in addedClasses) {
				if (cls == null)
					continue;
				if (classesByName.get(cls.qualifiedName) == cls)
					classesByName.remove(cls.qualifiedName);
				if (classesByName.get(cls.localName) == cls)
					classesByName.remove(cls.localName);
				releaseClassResources(cls);
			}
		}
		var uEnd = endUnit < units.length ? endUnit : units.length;
		if (startUnit >= 0 && startUnit < uEnd) {
			for (u in startUnit...uEnd) {
				if (u < classesByUnit.length && classesByUnit[u] != null) {
					for (cls in classesByUnit[u]) {
						if (cls != null) {
							if (classesByName.get(cls.qualifiedName) == cls)
								classesByName.remove(cls.qualifiedName);
							if (classesByName.get(cls.localName) == cls)
								classesByName.remove(cls.localName);
							releaseClassResources(cls);
						}
					}
					classesByUnit[u] = [];
				}
				releaseUnitResources(units[u]);
				units[u] = null;
			}
		}
		var sEnd = endScript < scripts.length ? endScript : scripts.length;
		if (startScript >= 0 && startScript < sEnd) {
			for (s in startScript...sEnd) {
				var def = scripts[s];
				if (def != null) {
					for (exp in def.exportedNames)
						unregisterExport(exp, def);
				}
				scripts[s] = null;
			}
		}
		while (units.length > 0 && units[units.length - 1] == null) {
			units.pop();
			if (classesByUnit.length > units.length)
				classesByUnit.pop();
		}
		while (scripts.length > 0 && scripts[scripts.length - 1] == null) {
			scripts.pop();
		}
	}

	function addAbc(abc:ABCData, ?batchMap:Map<String, AbcClassInfo>, ?addedList:Array<AbcClassInfo>):Void {
		var unitIdx = units.length;
		var unit:AbcUnit = {
			unitIndex: unitIdx,
			abc: abc,
			bodies: new Map(),
			decoded: new Map(),
			decodedArr: [],
			methodNames: new Map(),
			resolvedNames: new Map(),
			globalSlots: new Map()
			#if hl
			, unitMixedJit: null,
			unitMixedCompiled: false,
			closureJitMap: null,
			activationJitMap: null
			#end
		};
		units.push(unit);

		for (body in abc.functions)
			unit.bodies.set(body.type.asInt(), body);

		var unitClasses:Array<AbcClassInfo> = [];
		classesByUnit.push(unitClasses);

		for (ci in 0...abc.classes.length) {
			var c = abc.classes[ci];
			var qname = qualifiedName(abc, c.name, true);
			var lname = qualifiedName(abc, c.name, false);
			var superName = c.superclass == null || c.superclass.asInt() == 0 ? null : qualifiedName(abc, c.superclass, true);
			var ifaces:Array<String> = [];
			if (c.interfaces != null)
				for (iface in c.interfaces)
					ifaces.push(qualifiedName(abc, iface, true));

			var info = new AbcClassInfo(allocGlobalVTableId(), unitIdx, ci, qname, lname, superName, ifaces, c.isSealed, c.isInterface, c.constructor.asInt(),
				c.statics.asInt());
			info.isFinal = c.isFinal == true;

			unit.methodNames.set(info.iinitMethodIndex, '$qname iinit');
			unit.methodNames.set(info.cinitMethodIndex, '$qname cinit');

			info.rawInstanceFields = c.fields;
			populateTraits(unit, abc, '$qname static', c.staticFields, info.staticMethods, info.staticGetters, info.staticSetters, info.staticSlotsByName,
				info.staticSlotsById, null, 1, 1);

			unitClasses.push(info);
			if (addedList != null)
				addedList.push(info);
			if (batchMap != null) {
				batchMap.set(qname, info);
				if (!batchMap.exists(lname))
					batchMap.set(lname, info);
				if (!classesByName.exists(qname))
					classesByName.set(qname, info);
				if (!classesByName.exists(lname))
					classesByName.set(lname, info);
			} else {
				classesByName.set(qname, info);
				if (!classesByName.exists(lname))
					classesByName.set(lname, info);
			}
		}

		for (si in 0...abc.inits.length) {
			var init = abc.inits[si];
			var mIdx = init.method.asInt();
			unit.methodNames.set(mIdx, 'script[$unitIdx:$si]#$mIdx');
			var exports:Array<String> = [];
			var gMethods:Array<AbcMethodTrait> = [];
			var gGetters:Array<AbcMethodTrait> = [];
			var gSetters:Array<AbcMethodTrait> = [];
			var gVars:Array<{name:String, defaultValue:Dynamic}> = [];
			var nextAutoSlot = 1;
			for (f in init.fields) {
				var q = qualifiedName(abc, f.name, true);
				var l = qualifiedName(abc, f.name, false);
				exports.push(q);
				if (l != q)
					exports.push(l);
				var sid = f.slot > 0 ? f.slot : nextAutoSlot;
				if (sid >= nextAutoSlot)
					nextAutoSlot = sid + 1;
				unit.globalSlots.set(sid, q);

				switch (f.kind) {
					case FMethod(meth, kind, _, _):
						var fmIdx = meth.asInt();
						unit.methodNames.set(fmIdx, 'global.$q');
						var mt:AbcMethodTrait = {name: q, unitIndex: unitIdx, methodIndex: fmIdx, kind: kind};
						switch (kind) {
							case KGetter:
								gGetters.push(mt);
								if (l != q) gGetters.push({name: l, unitIndex: unitIdx, methodIndex: fmIdx, kind: kind});
							case KSetter:
								gSetters.push(mt);
								if (l != q) gSetters.push({name: l, unitIndex: unitIdx, methodIndex: fmIdx, kind: kind});
							case KNormal:
								gMethods.push(mt);
								if (l != q) gMethods.push({name: l, unitIndex: unitIdx, methodIndex: fmIdx, kind: kind});
						}
					case FFunction(fn):
						var fmIdx = fn.asInt();
						unit.methodNames.set(fmIdx, 'global.$q');
						gMethods.push({name: q, unitIndex: unitIdx, methodIndex: fmIdx, kind: KNormal});
						if (l != q)
							gMethods.push({name: l, unitIndex: unitIdx, methodIndex: fmIdx, kind: KNormal});
					case FVar(vType, vVal, _):
						var tName = vType == null || vType.asInt() == 0 ? "*" : qualifiedName(abc, vType, true);
						var defV = resolveDefaultValue(abc, vVal, tName);
						gVars.push({name: q, defaultValue: defV});
						if (l != q)
							gVars.push({name: l, defaultValue: defV});
					case FClass(_):
				}
			}
			var def:AbcScriptDef = {
				scriptGlobalId: scripts.length,
				unitIndex: unitIdx,
				methodIndex: mIdx,
				exportedNames: exports,
				globalMethods: gMethods,
				globalGetters: gGetters,
				globalSetters: gSetters,
				globalVars: gVars
			};
			scripts.push(def);
			for (exp in exports)
				registerExport(exp, def);
		}
	}

	static function memberTraitNames(abc:ABCData, ownerLabel:String, index:Null<IName>):{local:String, qualified:String, isPublic:Bool} {
		if (index == null || index.asInt() <= 0)
			return {local: "*", qualified: "*", isPublic: true};
		return switch (abc.get(abc.names, index)) {
			case NName(s, nsIdx):
				var local = s.asInt() == 0 ? "*" : abc.get(abc.strings, s);
				if (nsIdx.asInt() <= 0)
					return {local: local, qualified: local, isPublic: true};
				switch (abc.get(abc.namespaces, nsIdx)) {
					case NPublic(x):
						var uri = x.asInt() == 0 ? "" : abc.get(abc.strings, x);
						return {local: local, qualified: uri != "" ? '$uri.$local' : local, isPublic: uri == ""};
					case NInternal(x):
						var uri = x.asInt() == 0 ? "" : abc.get(abc.strings, x);
						return {local: local, qualified: uri != "" ? '$uri.$local' : local, isPublic: uri == ""};
					case NPrivate(x):
						var uri = x.asInt() == 0 ? ownerLabel : sanitizeNsUri(abc.get(abc.strings, x), nsIdx.asInt(), true);
						return {local: local, qualified: 'priv:$ownerLabel:${nsIdx.asInt()}:$uri.$local', isPublic: false};
					case NProtected(x), NStaticProtected(x):
						var uri = x.asInt() == 0 ? ownerLabel : abc.get(abc.strings, x);
						return {local: local, qualified: 'prot:$uri.$local', isPublic: false};
					case NNamespace(x), NExplicit(x):
						var uri = x.asInt() == 0 ? 'ns#${nsIdx.asInt()}' : abc.get(abc.strings, x);
						return {local: local, qualified: '$uri.$local', isPublic: false};
				}
			default:
				var l = qualifiedName(abc, index, false);
				return {local: l, qualified: qualifiedName(abc, index, true), isPublic: true};
		};
	}

	function populateTraits(unit:AbcUnit, abc:ABCData, ownerLabel:String, fields:Array<Field>, methods:Map<String, AbcMethodTrait>,
			getters:Map<String, AbcMethodTrait>, setters:Map<String, AbcMethodTrait>, slotsByName:Map<String, AbcSlotTrait>,
			slotsById:Map<Int, AbcSlotTrait>, methodByDispId:Null<Map<Int, AbcMethodTrait>>, startAutoSlot:Int = 1, startAutoDisp:Int = 1,
			ownerClass:Null<AbcClassInfo> = null):Void {
		if (fields == null)
			return;
		var autoSlot = startAutoSlot > 0 ? startAutoSlot : 1;
		var autoDisp = startAutoDisp > 0 ? startAutoDisp : 1;
		// Reserve any explicit field.slot > 0 on this class first so auto-assigned (slot == 0) siblings cannot collide with them either.
		var reservedSlots:Map<Int, Bool> = new Map();
		for (f in fields) {
			switch (f.kind) {
				case FVar(_, _, _) if (f.slot > 0 && !slotsById.exists(f.slot)):
					reservedSlots.set(f.slot, true);
				default:
			}
		}
		for (field in fields) {
			var names = memberTraitNames(abc, ownerLabel, field.name);
			var propName = names.local;
			var qualPropName = names.qualified;
			switch (field.kind) {
				case FMethod(method, kind, _, isOverride):
					var mIdx = method.asInt();
					unit.methodNames.set(mIdx, '$ownerLabel.$propName');
					var mt:AbcMethodTrait = {
						name: propName,
						unitIndex: unit.unitIndex,
						methodIndex: mIdx,
						kind: kind,
						declaringClass: ownerClass,
						isPublic: names.isPublic
					};
					var dispId:Int;
					if (field.slot > 0 && (methodByDispId == null || !methodByDispId.exists(field.slot))) {
						dispId = field.slot;
					} else {
						while (methodByDispId != null && methodByDispId.exists(autoDisp))
							autoDisp++;
						dispId = autoDisp;
					}
					if (dispId >= autoDisp)
						autoDisp = dispId + 1;
					if (methodByDispId != null)
						methodByDispId.set(dispId, mt);
					var isProt = StringTools.startsWith(qualPropName, "prot:");
					var canOverrideLocal = names.isPublic || isProt || isOverride == true;
					var protSuffix = '.$propName';
					switch (kind) {
						case KGetter:
							getters.set(qualPropName, mt);
							if (canOverrideLocal || !getters.exists(propName)) getters.set(propName, mt);
							if (isProt) {
								for (ek in [for (k in getters.keys()) k])
									if (StringTools.startsWith(ek, "prot:") && StringTools.endsWith(ek, protSuffix))
										getters.set(ek, mt);
							}
						case KSetter:
							setters.set(qualPropName, mt);
							if (canOverrideLocal || !setters.exists(propName)) setters.set(propName, mt);
							if (isProt) {
								for (ek in [for (k in setters.keys()) k])
									if (StringTools.startsWith(ek, "prot:") && StringTools.endsWith(ek, protSuffix))
										setters.set(ek, mt);
							}
						case KNormal:
							methods.set(qualPropName, mt);
							if (canOverrideLocal || !methods.exists(propName)) methods.set(propName, mt);
							if (isProt) {
								for (ek in [for (k in methods.keys()) k])
									if (StringTools.startsWith(ek, "prot:") && StringTools.endsWith(ek, protSuffix))
										methods.set(ek, mt);
							}
					}
				case FVar(type, val, isConst):
					var sid:Int;
					if (field.slot > 0 && !slotsById.exists(field.slot)) {
						sid = field.slot;
					} else {
						while (slotsById.exists(autoSlot) || reservedSlots.exists(autoSlot))
							autoSlot++;
						sid = autoSlot;
					}
					if (sid >= autoSlot)
						autoSlot = sid + 1;
					var tName = type == null || type.asInt() == 0 ? "*" : qualifiedName(abc, type, true);
					var st:AbcSlotTrait = {
						name: propName,
						slotId: sid,
						typeName: tName,
						typeCode: SwfAvm2Value.classifyTypeName(tName),
						defaultValue: resolveDefaultValue(abc, val, tName),
						isConst: isConst == true,
						isPublic: names.isPublic
					};
					slotsByName.set(qualPropName, st);
					if (names.isPublic || !slotsByName.exists(propName))
						slotsByName.set(propName, st);
					slotsById.set(sid, st);
				case FFunction(fn):
					var mIdx = fn.asInt();
					unit.methodNames.set(mIdx, '$ownerLabel.$propName');
					var fnTrait:AbcMethodTrait = {
						name: propName,
						unitIndex: unit.unitIndex,
						methodIndex: mIdx,
						kind: KNormal,
						declaringClass: ownerClass,
						isPublic: names.isPublic
					};
					methods.set(qualPropName, fnTrait);
					if (names.isPublic || !methods.exists(propName))
						methods.set(propName, fnTrait);
				case FClass(_):
			}
		}
	}

	function resolveDefaultValue(abc:ABCData, val:Null<Value>, typeName:String):Dynamic {
		if (val == null) {
			return switch (typeName) {
				case "int", "uint": 0;
				case "Number": Math.NaN;
				case "Boolean": false;
				case "*": SwfAvm2Undefined.VALUE;
				default: null;
			};
		}
		return switch (val) {
			case VNull: null;
			case VBool(b): b;
			case VString(i): i.asInt() == 0 ? "" : abc.get(abc.strings, i);
			case VInt(i): i.asInt() == 0 ? 0 : abc.get(abc.ints, i);
			case VUInt(i):
				var raw:Int = i.asInt() == 0 ? 0 : abc.get(abc.uints, i);
				raw < 0 ? (raw : Float) + 4294967296.0 : raw;
			case VFloat(f): f.asInt() == 0 ? 0.0 : abc.get(abc.floats, f);
			case VNamespace(_, ns): namespaceString(abc, ns);
		};
	}

	function flattenInheritance():Void {
		flattenInheritanceRange(0, classesByUnit.length, null);
	}

	function flattenInheritanceRange(startUnit:Int, endUnit:Int, batchMap:Null<Map<String, AbcClassInfo>>):Void {
		inline function lookupCls(nm:String):Null<AbcClassInfo> {
			var b = batchMap != null ? batchMap.get(nm) : null;
			return b != null ? b : classesByName.get(nm);
		}
		for (u in startUnit...endUnit)
			for (cls in classesByUnit[u])
				if (cls.superName != null)
					cls.superClass = lookupCls(cls.superName);

		function collectIfaces(cls:AbcClassInfo, seen:Map<Int, Bool>):Void {
			if (cls == null || seen.exists(cls.vtableId))
				return;
			seen.set(cls.vtableId, true);
			if (cls.superClass != null) {
				collectIfaces(cls.superClass, seen);
				for (ik in cls.superClass.allInterfaces.keys())
					cls.allInterfaces.set(ik, true);
			}
			for (ifaceName in cls.interfaceNames) {
				cls.registerInterfaceName(ifaceName);
				var ifaceInfo = lookupCls(ifaceName);
				if (ifaceInfo != null) {
					collectIfaces(ifaceInfo, seen);
					for (ik in ifaceInfo.allInterfaces.keys())
						cls.allInterfaces.set(ik, true);
				}
			}
		}
		for (u in startUnit...endUnit)
			for (cls in classesByUnit[u])
				collectIfaces(cls, new Map());

		var visited:Map<Int, Bool> = new Map();
		function flatten(cls:AbcClassInfo):Void {
			if (cls == null || visited.exists(cls.vtableId) || cls.unitIndex < startUnit)
				return;
			visited.set(cls.vtableId, true);
			var maxParentSlot = 0;
			var maxParentDisp = 0;
			if (cls.superClass != null) {
				if (cls.superClass.unitIndex >= startUnit)
					flatten(cls.superClass);
				var sup = cls.superClass;
				for (k => m in sup.methods)
					cls.methods.set(k, m);
				for (dId => m in sup.methodByDispId) {
					cls.methodByDispId.set(dId, m);
					if (dId > maxParentDisp)
						maxParentDisp = dId;
				}
				for (k => g in sup.getters)
					cls.getters.set(k, g);
				for (k => s in sup.setters)
					cls.setters.set(k, s);
				for (sid => st in sup.slotsById) {
					cls.slotsById.set(sid, st);
					if (sid > maxParentSlot)
						maxParentSlot = sid;
				}
				for (k => st in sup.slotsByName)
					cls.slotsByName.set(k, st);
			}
			var clsUnit = units[cls.unitIndex];
			populateTraits(clsUnit, clsUnit.abc, cls.qualifiedName, cls.rawInstanceFields, cls.methods, cls.getters, cls.setters,
				cls.slotsByName, cls.slotsById, cls.methodByDispId, maxParentSlot + 1, maxParentDisp + 1, cls);
			cls.rawInstanceFields = null;
			cls.buildUnboxedSlotLayout();
		}
		for (u in startUnit...endUnit)
			for (cls in classesByUnit[u])
				flatten(cls);
	}

	public function hasMethodBody(unitIndex:Int, methodIndex:Int):Bool {
		if (unitIndex < 0 || unitIndex >= units.length || units[unitIndex] == null)
			return false;
		return units[unitIndex].bodies.exists(methodIndex);
	}

	public function methodParamCount(unitIndex:Int, methodIndex:Int):Int {
		if (unitIndex < 0 || unitIndex >= units.length || units[unitIndex] == null)
			return 0;
		var abc = units[unitIndex].abc;
		if (methodIndex < 0 || methodIndex >= abc.methodTypes.length)
			return 0;
		return abc.methodTypes[methodIndex].args.length;
	}

	public function methodName(unitIndex:Int, methodIndex:Int):String {
		if (unitIndex < 0 || unitIndex >= units.length || units[unitIndex] == null)
			return Std.string(methodIndex);
		return units[unitIndex].methodNames.get(methodIndex) ?? Std.string(methodIndex);
	}

	public inline function getDecodedBody(unitIndex:Int, methodIndex:Int):Null<Avm2DecodedBody> {
		return (unitIndex >= 0 && unitIndex < units.length && methodIndex >= 0 && units[unitIndex] != null
			&& methodIndex < units[unitIndex].decodedArr.length && units[unitIndex].decodedArr[methodIndex] != null)
			? units[unitIndex].decodedArr[methodIndex]
			: getDecodedBodySlow(unitIndex, methodIndex);
	}

	function getDecodedBodySlow(unitIndex:Int, methodIndex:Int):Null<Avm2DecodedBody> {
		if (unitIndex < 0 || unitIndex >= units.length || methodIndex < 0)
			return null;
		var unit = units[unitIndex];
		return unit != null ? decodeAndCacheBodySlow(unit, methodIndex) : null;
	}

	function decodeAndCacheBodySlow(unit:AbcUnit, methodIndex:Int):Null<Avm2DecodedBody> {
		var existing = unit.decoded.get(methodIndex);
		if (existing != null) {
			if (unit.decodedArr.length <= methodIndex)
				unit.decodedArr.resize(methodIndex + 1);
			unit.decodedArr[methodIndex] = existing;
			return existing;
		}
		var rawBody = unit.bodies.get(methodIndex);
		if (rawBody == null)
			return null;
		var built = decodeBodyToTape(unit, methodIndex, rawBody);
		unit.decoded.set(methodIndex, built);
		if (unit.decodedArr.length <= methodIndex)
			unit.decodedArr.resize(methodIndex + 1);
		unit.decodedArr[methodIndex] = built;
		return built;
	}

	public function resolveNameAt(unitIndex:Int, index:Null<IName>):ResolvedNameKind {
		if (index == null || index.asInt() <= 0 || unitIndex < 0 || unitIndex >= units.length)
			return RQName("*", "", "*");
		var unit = units[unitIndex];
		if (unit == null)
			return RQName("*", "", "*");
		var cached = unit.resolvedNames.get(index.asInt());
		if (cached != null)
			return cached;
		var abc = unit.abc;
		var resolved = switch (abc.get(abc.names, index)) {
			case NName(strIdx, nsIdx):
				var local = strIdx.asInt() == 0 ? "*" : abc.get(abc.strings, strIdx);
				var pkg = namespaceString(abc, nsIdx);
				var qual = pkg != "" ? '$pkg.$local' : local;
				RQName(local, pkg, qual);
			case NMulti(strIdx, nsSetIdx):
				var local = strIdx.asInt() == 0 ? "*" : abc.get(abc.strings, strIdx);
				RMulti(local, namespaceSetPackages(abc, nsSetIdx));
			case NRuntime(strIdx):
				RRuntimeName(strIdx.asInt() == 0 ? "*" : abc.get(abc.strings, strIdx));
			case NMultiLate(nsSetIdx):
				RLate(namespaceSetPackages(abc, nsSetIdx));
			case NRuntimeLate:
				RRuntimeLate;
			case NAttrib(inner):
				switch (resolveRawName(abc, inner)) {
					case RQName(l, p, q): RQName('@$l', p, '@$q');
					case RMulti(l, ps): RMulti('@$l', ps);
					case RRuntimeName(l): RRuntimeName('@$l');
					case other: other;
				};
			case NParams(base, params):
				var baseQual = qualifiedName(abc, base, true);
				var paramQual = (params != null && params.length > 0) ? qualifiedName(abc, params[0], true) : "*";
				RTypeApply(baseQual, paramQual, '$baseQual.<$paramQual>');
		};
		unit.resolvedNames.set(index.asInt(), resolved);
		return resolved;
	}

	function resolveRawName(abc:ABCData, raw:Name):ResolvedNameKind {
		return switch (raw) {
			case NName(s, ns):
				var l = s.asInt() == 0 ? "*" : abc.get(abc.strings, s);
				var p = namespaceString(abc, ns);
				RQName(l, p, p != "" ? '$p.$l' : l);
			case NMulti(s, set):
				RMulti(s.asInt() == 0 ? "*" : abc.get(abc.strings, s), namespaceSetPackages(abc, set));
			case NRuntime(s):
				RRuntimeName(s.asInt() == 0 ? "*" : abc.get(abc.strings, s));
			case NMultiLate(set):
				RLate(namespaceSetPackages(abc, set));
			case NRuntimeLate:
				RRuntimeLate;
			default:
				RQName("*", "", "*");
		};
	}

	static function namespaceSetPackages(abc:ABCData, setIdx:Index<NamespaceSet>):Array<String> {
		var out:Array<String> = [];
		for (ns in abc.get(abc.nssets, setIdx)) {
			var p = namespaceString(abc, ns);
			if (p != "" && !out.contains(p))
				out.push(p);
		}
		return out;
	}

	/** Enumerate actual top-level traits, excluding the short-name lookup aliases. */
	public function visitDefinitions(unitIndex:Int, visit:String->Void):Void {
		var unit = units[unitIndex];
		if (unit == null) return;
		var abc = unit.abc;
		for (script in abc.inits) for (field in script.fields) {
			if (field.name.asInt() <= 0) continue;
			switch (abc.get(abc.names, field.name)) {
				case NName(_, ns):
					if (ns.asInt() > 0 && abc.get(abc.namespaces, ns).match(NPrivate(_))) continue;
					visit(qualifiedName(abc, field.name));
				default:
			}
		}
	}

	public static function qualifiedName(abc:ABCData, index:Null<IName>, qualified:Bool = true):String {
		if (index == null || index.asInt() <= 0)
			return "*";
		return switch (abc.get(abc.names, index)) {
			case NName(s, ns):
				var n = s.asInt() == 0 ? "*" : abc.get(abc.strings, s);
				var p = namespaceString(abc, ns);
				qualified && p != "" ? '$p.$n' : n;
			case NMulti(s, nsSet):
				var n = s.asInt() == 0 ? "*" : abc.get(abc.strings, s);
				if (qualified && nsSet.asInt() > 0) {
					var set = abc.get(abc.nssets, nsSet);
					if (set != null && set.length == 1) {
						var p = StringTools.replace(namespaceString(abc, set[0]), ":", ".");
						if (p != "")
							return '$p.$n';
					}
				}
				n;
			case NRuntime(s):
				s.asInt() == 0 ? "*" : abc.get(abc.strings, s);
			case NParams(base, params):
				var b = qualifiedName(abc, base, qualified);
				var pList = params == null || params.length == 0 ? ["*"] : [for (p in params) qualifiedName(abc, p, true)];
				'$b.<${pList.join(",")}>';
			default:
				"<late>";
		};
	}

	static inline function sanitizeNsUri(raw:String, nsId:Int, isPriv:Bool):String {
		if (raw == null || raw == "")
			return "";
		if (raw.indexOf(String.fromCharCode(0)) >= 0 || (isPriv && raw.charCodeAt(0) < 32))
			return 'priv$$$nsId';
		return raw;
	}

	public static function namespaceString(abc:ABCData, index:Null<Index<Namespace>>):String {
		if (index == null || index.asInt() <= 0)
			return "";
		var nsId = index.asInt();
		return switch (abc.get(abc.namespaces, index)) {
			case NPrivate(x):
				x.asInt() == 0 ? "" : sanitizeNsUri(abc.get(abc.strings, x), nsId, true);
			case NNamespace(x), NPublic(x), NInternal(x), NProtected(x), NExplicit(x), NStaticProtected(x):
				x.asInt() == 0 ? "" : sanitizeNsUri(abc.get(abc.strings, x), nsId, false);
		};
	}

	/**
	 * Decodes AVM2 MethodBody directly into a flat 4-Int stride `Array<Int>` tape (`ArrayBytes_Int` on HashLink).
	 */
	function decodeBodyToTape(unit:AbcUnit, methodIndex:Int, body:Function):Avm2DecodedBody {
		var abc = unit.abc;
		var code:Bytes = body.code;
		var len = code.length;
		var pos = 0;

		inline function readU8():Int
			return code.get(pos++);

		inline function readS8():Int {
			var v = code.get(pos++);
			return v >= 128 ? v - 256 : v;
		}

		inline function readS24():Int {
			var b0 = code.get(pos++);
			var b1 = code.get(pos++);
			var b2 = code.get(pos++);
			var v = b0 | (b1 << 8) | (b2 << 16);
			return (v & 0x800000) != 0 ? (v | -0x1000000) : v;
		}

		function readU30():Int {
			var result = code.get(pos++);
			if ((result & 0x80) == 0)
				return result;
			result = (result & 0x7F) | (code.get(pos++) << 7);
			if ((result & 0x4000) == 0)
				return result;
			result = (result & 0x3FFF) | (code.get(pos++) << 14);
			if ((result & 0x200000) == 0)
				return result;
			result = (result & 0x1FFFFF) | (code.get(pos++) << 21);
			if ((result & 0x10000000) == 0)
				return result;
			return (result & 0x0FFFFFFF) | (code.get(pos++) << 28);
		}

		var tape:Array<Int> = [];
		var offsets:Array<Int> = [];
		var floatConsts:Array<Float> = [];
		var stringConsts:Array<String> = [];
		var namePool:Array<ResolvedNameKind> = [];
		var nameLocals:Array<String> = [];
		var nameStaticFlags:Array<Int> = [];
		var namePackages:Array<Null<Array<String>>> = [];
		var nameByAbcIdx:Map<Int, Int> = new Map();
		var switchTables:Array<Array<Int>> = [];
		var byOffset:Map<Int, Int> = new Map();
		var rawJumps:Array<{pc:Int, style:Int, targetByte:Int}> = [];
		var rawSwitches:Array<{pc:Int, defByte:Int, caseBytes:Array<Int>}> = [];
		var nextIc = 0;

		inline function emit(op:Int, a:Int = 0, b:Int = 0, c:Int = 0):Void {
			tape.push(op);
			tape.push(a);
			tape.push(b);
			tape.push(c);
		}

		function addFloat(f:Float):Int {
			var idx = floatConsts.length;
			floatConsts.push(f);
			return idx;
		}

		function addStr(s:String):Int {
			var existing = stringConsts.indexOf(s);
			if (existing >= 0)
				return existing;
			var idx = stringConsts.length;
			stringConsts.push(s);
			return idx;
		}

		function addName(rawIdx:Int):Int {
			var existing = nameByAbcIdx.get(rawIdx);
			if (existing != null)
				return existing;
			var nk = resolveNameAt(unit.unitIndex, new Index(rawIdx));
			var idx = namePool.length;
			namePool.push(nk);
			switch (nk) {
				case RQName(local, pkg, _):
					nameLocals.push(local);
					nameStaticFlags.push(1);
					namePackages.push(pkg == "" ? null : [pkg]);
				case RMulti(local, pkgs):
					nameLocals.push(local);
					nameStaticFlags.push(1);
					namePackages.push(pkgs);
				case RTypeApply(_, _, fullName):
					nameLocals.push(fullName);
					nameStaticFlags.push(1);
					namePackages.push(null);
				case RRuntimeName(local):
					nameLocals.push(local);
					nameStaticFlags.push(0);
					namePackages.push(null);
				case RLate(pkgs):
					nameLocals.push("");
					nameStaticFlags.push(0);
					namePackages.push(pkgs);
				default:
					nameLocals.push("");
					nameStaticFlags.push(0);
					namePackages.push(null);
			}
			nameByAbcIdx.set(rawIdx, idx);
			return idx;
		}

		inline function addTypeStr(rawIdx:Int):Int
			return addStr(rawIdx == 0 ? "*" : qualifiedName(abc, new Index(rawIdx), true));

		while (pos < len) {
			var opStart = pos;
			var pc = offsets.length;
			byOffset.set(opStart, pc);
			offsets.push(opStart);

			var byte = readU8();
			switch (byte) {
				case 0x01, 0x02, 0x09, 0xF3:
					emit(Avm2Op.NOP);
				case 0x03:
					emit(Avm2Op.THROW);
				case 0x04:
					emit(Avm2Op.GET_SUPER, addName(readU30()), nextIc++);
				case 0x05:
					emit(Avm2Op.SET_SUPER, addName(readU30()), nextIc++);
				case 0x06:
					readU30();
					emit(Avm2Op.NOP);
				case 0x07:
					emit(Avm2Op.POP);
				case 0x08:
					emit(Avm2Op.KILL_REG, readU30());
				case 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A:
					var delta = readS24();
					var afterByte = pos;
					var jStyle = switch (byte) {
						case 0x0C: Avm2Op.J_NOTLT;
						case 0x0D: Avm2Op.J_NOTLTE;
						case 0x0E: Avm2Op.J_NOTGT;
						case 0x0F: Avm2Op.J_NOTGTE;
						case 0x10: Avm2Op.J_ALWAYS;
						case 0x11: Avm2Op.J_TRUE;
						case 0x12: Avm2Op.J_FALSE;
						case 0x13: Avm2Op.J_EQ;
						case 0x14: Avm2Op.J_NEQ;
						case 0x15: Avm2Op.J_LT;
						case 0x16: Avm2Op.J_LTE;
						case 0x17: Avm2Op.J_GT;
						case 0x18: Avm2Op.J_GTE;
						case 0x19: Avm2Op.J_PHYSEQ;
						default: Avm2Op.J_PHYSNEQ;
					};
					rawJumps.push({pc: pc, style: jStyle, targetByte: afterByte + delta});
					emit(Avm2Op.NOP);
				case 0x1B:
					var defDelta = readS24();
					var maxIdx = readU30();
					var cBytes:Array<Int> = [];
					for (_ in 0...maxIdx + 1)
						cBytes.push(opStart + readS24());
					rawSwitches.push({pc: pc, defByte: opStart + defDelta, caseBytes: cBytes});
					emit(Avm2Op.NOP);
				case 0x1C:
					emit(Avm2Op.PUSH_WITH);
				case 0x1D:
					emit(Avm2Op.POP_SCOPE);
				case 0x1E:
					emit(Avm2Op.NEXT_NAME);
				case 0x1F:
					emit(Avm2Op.HAS_NEXT);
				case 0x20:
					emit(Avm2Op.PUSH_NULL);
				case 0x21:
					emit(Avm2Op.PUSH_UNDEFINED);
				case 0x23:
					emit(Avm2Op.NEXT_VALUE);
				case 0x24:
					emit(Avm2Op.PUSH_INT, readS8());
				case 0x25:
					var sv = readU30();
					if ((sv & 0x8000) != 0)
						sv |= -0x10000;
					emit(Avm2Op.PUSH_INT, sv);
				case 0x26:
					emit(Avm2Op.PUSH_TRUE);
				case 0x27:
					emit(Avm2Op.PUSH_FALSE);
				case 0x28:
					emit(Avm2Op.PUSH_NAN);
				case 0x29:
					emit(Avm2Op.POP);
				case 0x2A:
					emit(Avm2Op.DUP);
				case 0x2B:
					emit(Avm2Op.SWAP);
				case 0x2C:
					var sIdx = readU30();
					emit(Avm2Op.PUSH_STRING, addStr(sIdx == 0 ? "" : abc.get(abc.strings, new Index(sIdx))));
				case 0x2D:
					var iIdx = readU30();
					emit(Avm2Op.PUSH_INT, iIdx == 0 ? 0 : abc.get(abc.ints, new Index(iIdx)));
				case 0x2E:
					var uIdx = readU30();
					var rawU:Int = uIdx == 0 ? 0 : abc.get(abc.uints, new Index(uIdx));
					emit(Avm2Op.PUSH_UINT, addFloat(rawU < 0 ? (rawU : Float) + 4294967296.0 : (rawU : Float)));
				case 0x2F:
					var fIdx = readU30();
					emit(Avm2Op.PUSH_FLOAT, addFloat(fIdx == 0 ? 0.0 : abc.get(abc.floats, new Index(fIdx))));
				case 0x30:
					emit(Avm2Op.PUSH_SCOPE);
				case 0x31:
					var nsIdx = readU30();
					emit(Avm2Op.PUSH_NAMESPACE, addStr(namespaceString(abc, new Index(nsIdx))));
				case 0x32:
					var objReg = readU30();
					var idxReg = readU30();
					emit(Avm2Op.HAS_NEXT2, objReg, idxReg);
				case 0x35:
					emit(Avm2Op.MOPS_LI8);
				case 0x36:
					emit(Avm2Op.MOPS_LI16);
				case 0x37:
					emit(Avm2Op.MOPS_LI32);
				case 0x38:
					emit(Avm2Op.MOPS_LF32);
				case 0x39:
					emit(Avm2Op.MOPS_LF64);
				case 0x3A:
					emit(Avm2Op.MOPS_SI8);
				case 0x3B:
					emit(Avm2Op.MOPS_SI16);
				case 0x3C:
					emit(Avm2Op.MOPS_SI32);
				case 0x3D:
					emit(Avm2Op.MOPS_SF32);
				case 0x3E:
					emit(Avm2Op.MOPS_SF64);
				case 0x40:
					emit(Avm2Op.NEW_FUNCTION, unit.unitIndex, readU30());
				case 0x41:
					emit(Avm2Op.CALL_STACK, readU30());
				case 0x42:
					emit(Avm2Op.CONSTRUCT, readU30());
				case 0x43, 0x4B:
					var disp = readU30();
					var na = readU30();
					emit(Avm2Op.CALL_METHOD, disp, na, byte == 0x4B ? 1 : 0);
				case 0x44:
					var mId = readU30();
					var na = readU30();
					emit(Avm2Op.CALL_STATIC, unit.unitIndex, mId, na);
				case 0x45:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CALL_SUPER, n, na, 1 | ((nextIc++) << 1));
				case 0x46, 0x4D:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CALL_PROP, n, na, 1 | ((nextIc++) << 2));
				case 0x47:
					emit(Avm2Op.RET_VOID);
				case 0x48:
					emit(Avm2Op.RET_VALUE);
				case 0x49:
					emit(Avm2Op.CONSTRUCT_SUPER, readU30());
				case 0x4A:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CONSTRUCT_PROP, n, na, nextIc++);
				case 0x4C:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CALL_PROP, n, na, 1 | 2 | ((nextIc++) << 2));
				case 0x4E:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CALL_SUPER, n, na, 0 | ((nextIc++) << 1));
				case 0x4F:
					var n = addName(readU30());
					var na = readU30();
					emit(Avm2Op.CALL_PROP, n, na, 0 | ((nextIc++) << 2));
				case 0x50:
					emit(Avm2Op.OP_SIGN1);
				case 0x51:
					emit(Avm2Op.OP_SIGN8);
				case 0x52:
					emit(Avm2Op.OP_SIGN16);
				case 0x53:
					emit(Avm2Op.APPLY_TYPE, readU30());
				case 0x55:
					emit(Avm2Op.NEW_OBJECT, readU30(), nextIc++);
				case 0x56:
					emit(Avm2Op.NEW_ARRAY, readU30());
				case 0x57:
					emit(Avm2Op.NEW_ACTIVATION);
				case 0x58:
					emit(Avm2Op.NEW_CLASS, unit.unitIndex, readU30());
				case 0x59:
					emit(Avm2Op.GET_DESCENDANTS, addName(readU30()));
				case 0x5A:
					emit(Avm2Op.NEW_CATCH, readU30());
				case 0x5D:
					emit(Avm2Op.FIND_PROP, addName(readU30()), nextIc++, 1);
				case 0x5E:
					emit(Avm2Op.FIND_PROP, addName(readU30()), nextIc++, 0);
				case 0x5F:
					emit(Avm2Op.FIND_DEF, addName(readU30()));
				case 0x60:
					emit(Avm2Op.GET_LEX, addName(readU30()), nextIc++);
				case 0x61:
					emit(Avm2Op.SET_PROP, addName(readU30()), nextIc++, 0);
				case 0x62:
					emit(Avm2Op.GET_LOCAL, readU30());
				case 0x63:
					emit(Avm2Op.SET_LOCAL, readU30());
				case 0x64:
					emit(Avm2Op.GET_GLOBAL_SCOPE);
				case 0x65:
					emit(Avm2Op.GET_SCOPE_OBJ, readU30());
				case 0x66:
					emit(Avm2Op.GET_PROP, addName(readU30()), nextIc++);
				case 0x67:
					emit(Avm2Op.GET_OUTER_SCOPE, readU30());
				case 0x68, 0x69:
					emit(Avm2Op.SET_PROP, addName(readU30()), nextIc++, 1);
				case 0x6A:
					emit(Avm2Op.DELETE_PROP, addName(readU30()));
				case 0x6C:
					emit(Avm2Op.GET_SLOT, readU30());
				case 0x6D:
					emit(Avm2Op.SET_SLOT, readU30());
				case 0x6E:
					emit(Avm2Op.GET_GLOBAL_SLOT, readU30());
				case 0x6F:
					emit(Avm2Op.SET_GLOBAL_SLOT, readU30());
				case 0x70:
					emit(Avm2Op.CONVERT_STRING);
				case 0x71:
					emit(Avm2Op.ESC_XELEM);
				case 0x72:
					emit(Avm2Op.ESC_XATTR);
				case 0x73, 0x83:
					emit(Avm2Op.CONVERT_INT);
				case 0x74, 0x88:
					emit(Avm2Op.CONVERT_UINT);
				case 0x75, 0x84:
					emit(Avm2Op.CONVERT_DOUBLE);
				case 0x76, 0x81:
					emit(Avm2Op.CONVERT_BOOL);
				case 0x77:
					emit(Avm2Op.CONVERT_OBJECT);
				case 0x78:
					emit(Avm2Op.CHECK_FILTER);
				case 0x7A:
					emit(Avm2Op.OP_UNPLUS);
				case 0x80:
					emit(Avm2Op.COERCE_TYPE, addTypeStr(readU30()), nextIc++);
				case 0x82:
					emit(Avm2Op.COERCE_ANY);
				case 0x85:
					emit(Avm2Op.COERCE_STRING);
				case 0x86:
					emit(Avm2Op.AS_TYPE, addTypeStr(readU30()));
				case 0x87:
					emit(Avm2Op.OP_AS);
				case 0x89:
					emit(Avm2Op.COERCE_OBJECT);
				case 0x90:
					emit(Avm2Op.OP_NEG);
				case 0x91:
					emit(Avm2Op.OP_INCR);
				case 0x92:
					emit(Avm2Op.INCR_LOCAL, readU30(), 0);
				case 0x93:
					emit(Avm2Op.OP_DECR);
				case 0x94:
					emit(Avm2Op.DECR_LOCAL, readU30(), 0);
				case 0x95:
					emit(Avm2Op.TYPE_OF);
				case 0x96:
					emit(Avm2Op.OP_NOT);
				case 0x97:
					emit(Avm2Op.OP_BITNOT);
				case 0xA0:
					emit(Avm2Op.OP_ADD);
				case 0xA1:
					emit(Avm2Op.OP_SUB);
				case 0xA2:
					emit(Avm2Op.OP_MUL);
				case 0xA3:
					emit(Avm2Op.OP_DIV);
				case 0xA4:
					emit(Avm2Op.OP_MOD);
				case 0xA5:
					emit(Avm2Op.OP_SHL);
				case 0xA6:
					emit(Avm2Op.OP_SHR);
				case 0xA7:
					emit(Avm2Op.OP_USHR);
				case 0xA8:
					emit(Avm2Op.OP_AND);
				case 0xA9:
					emit(Avm2Op.OP_OR);
				case 0xAA:
					emit(Avm2Op.OP_XOR);
				case 0xAB:
					emit(Avm2Op.OP_EQ);
				case 0xAC:
					emit(Avm2Op.OP_PHYSEQ);
				case 0xAD:
					emit(Avm2Op.OP_LT);
				case 0xAE:
					emit(Avm2Op.OP_LTE);
				case 0xAF:
					emit(Avm2Op.OP_GT);
				case 0xB0:
					emit(Avm2Op.OP_GTE);
				case 0xB1:
					emit(Avm2Op.INSTANCE_OF);
				case 0xB2:
					emit(Avm2Op.IS_TYPE, addTypeStr(readU30()));
				case 0xB3:
					emit(Avm2Op.OP_IS);
				case 0xB4:
					emit(Avm2Op.OP_IN);
				case 0xC0:
					emit(Avm2Op.OP_IINCR);
				case 0xC1:
					emit(Avm2Op.OP_IDECR);
				case 0xC2:
					emit(Avm2Op.INCR_LOCAL, readU30(), 1);
				case 0xC3:
					emit(Avm2Op.DECR_LOCAL, readU30(), 1);
				case 0xC4:
					emit(Avm2Op.OP_INEG);
				case 0xC5:
					emit(Avm2Op.OP_IADD);
				case 0xC6:
					emit(Avm2Op.OP_ISUB);
				case 0xC7:
					emit(Avm2Op.OP_IMUL);
				case 0xD0:
					emit(Avm2Op.GET_THIS);
				case 0xD1:
					emit(Avm2Op.GET_LOCAL, 1);
				case 0xD2:
					emit(Avm2Op.GET_LOCAL, 2);
				case 0xD3:
					emit(Avm2Op.GET_LOCAL, 3);
				case 0xD4:
					emit(Avm2Op.SET_THIS);
				case 0xD5:
					emit(Avm2Op.SET_LOCAL, 1);
				case 0xD6:
					emit(Avm2Op.SET_LOCAL, 2);
				case 0xD7:
					emit(Avm2Op.SET_LOCAL, 3);
				case 0xEF:
					readU8();
					readU30();
					readU8();
					readU30();
					emit(Avm2Op.NOP);
				case 0xF0, 0xF1, 0xF2:
					readU30();
					emit(Avm2Op.NOP);
				default:
					emit(Avm2Op.UNSUPPORTED, addStr('0x${StringTools.hex(byte, 2)} ($byte)'));
			}
		}

		var opCount = offsets.length;
		byOffset.set(len, opCount);

		for (j in rawJumps) {
			var targetPc = byOffset.get(j.targetByte) ?? -1;
			var base = j.pc << 2;
			tape[base] = Avm2Op.JUMP;
			tape[base + 1] = targetPc;
			tape[base + 2] = j.style;
			tape[base + 3] = j.targetByte;
		}
		for (sw in rawSwitches) {
			var defPc = byOffset.get(sw.defByte) ?? -1;
			var cTargets = [for (cb in sw.caseBytes) byOffset.get(cb) ?? -1];
			var tblIdx = switchTables.length;
			switchTables.push(cTargets);
			var base = sw.pc << 2;
			tape[base] = Avm2Op.SWITCH;
			tape[base + 1] = defPc;
			tape[base + 2] = tblIdx;
			tape[base + 3] = 0;
		}

		var handlers:Array<Avm2TryHandler> = [];
		if (body.trys != null) {
			for (tc in body.trys) {
				var sPc = resolveFloorPc(offsets, byOffset, tc.start);
				var ePc = resolveCeilPc(offsets, byOffset, tc.end, opCount);
				var tPc = byOffset.get(tc.handle) ?? resolveFloorPc(offsets, byOffset, tc.handle);
				var cType = tc.type == null || tc.type.asInt() == 0 ? "*" : qualifiedName(abc, tc.type, true);
				var vName = tc.variable == null || tc.variable.asInt() == 0 ? null : qualifiedName(abc, tc.variable, false);
				handlers.push({
					startPc: sPc,
					endPc: ePc,
					targetPc: tPc,
					catchTypeName: cType,
					varName: vName
				});
			}
		}

		var actSlots:Map<Int, String> = new Map();
		var actSlotTypes:Map<Int, Int> = new Map();
		var actIntMask = 0;
		if (body.locals != null) {
			var autoAct = 1;
			for (loc in body.locals) {
				var sid = loc.slot > 0 ? loc.slot : autoAct;
				if (sid >= autoAct)
					autoAct = sid + 1;
				actSlots.set(sid, qualifiedName(abc, loc.name, false));
				switch (loc.kind) {
					case FVar(lType, _, _):
						var rawLt = (lType == null || lType.asInt() == 0) ? "*" : qualifiedName(abc, lType, true);
						var ltName = rawLt.indexOf("::") >= 0 ? StringTools.replace(rawLt, "::", ".") : rawLt;
						var ltc = SwfAvm2Value.classifyTypeName(ltName);
						actSlotTypes.set(sid, ltc);
						if (ltc == SwfAvm2Value.TYPE_INT && sid >= 1 && sid <= 30)
							actIntMask |= (1 << sid);
					default:
				}
			}
		}

		// Decode AS3 MethodType signature metadata (optional params, ...rest, arguments, typed params)
		var paramCount = 0;
		var paramTypeCodes:Array<Int> = [];
		var paramTypeNames:Array<String> = [];
		var optStartParam = 0;
		var optTags:Array<Int> = [];
		var optNums:Array<Float> = [];
		var optObjs:Array<Dynamic> = [];
		var needsRest = false;
		var needsArguments = false;
		var hasTypedParam = false;

		var retTypeName = "*";
		var retTypeCode = SwfAvm2Value.TYPE_ANY;
		if (methodIndex >= 0 && methodIndex < abc.methodTypes.length) {
			var mt = abc.methodTypes[methodIndex];
			var rawRet = (mt.ret == null || mt.ret.asInt() == 0) ? "*" : qualifiedName(abc, mt.ret, true);
			retTypeName = rawRet.indexOf("::") >= 0 ? StringTools.replace(rawRet, "::", ".") : rawRet;
			retTypeCode = retTypeName == "void" ? SwfAvm2Value.TYPE_ANY : SwfAvm2Value.classifyTypeName(retTypeName);
			paramCount = mt.args.length;
			for (argType in mt.args) {
				var rawT = (argType == null || argType.asInt() == 0) ? "*" : qualifiedName(abc, argType, true);
				var tName = rawT.indexOf("::") >= 0 ? StringTools.replace(rawT, "::", ".") : rawT;
				var tc = SwfAvm2Value.classifyTypeName(tName);
				if (tc != SwfAvm2Value.TYPE_ANY)
					hasTypedParam = true;
				paramTypeNames.push(tName);
				paramTypeCodes.push(tc);
			}
			optStartParam = paramCount;
			if (mt.extra != null) {
				needsRest = mt.extra.variableArgs == true;
				needsArguments = mt.extra.argumentsDefined == true;
				if (mt.extra.defaultParameters != null && mt.extra.defaultParameters.length > 0) {
					var defs = mt.extra.defaultParameters;
					optStartParam = paramCount >= defs.length ? (paramCount - defs.length) : 0;
					for (di in 0...defs.length) {
						var pIdx = optStartParam + di;
						var pTypeName = pIdx < paramTypeNames.length ? paramTypeNames[pIdx] : "*";
						var rawDef:Dynamic = resolveOptionalConstant(abc, defs[di]);
						// Coerce optional default to declared parameter type at decode time
						var coercedDef:Dynamic = switch (pIdx < paramTypeCodes.length ? paramTypeCodes[pIdx] : SwfAvm2Value.TYPE_ANY) {
							case SwfAvm2Value.TYPE_INT: SwfAvm2Builtins.toInt32(rawDef);
							case SwfAvm2Value.TYPE_UINT: SwfAvm2Builtins.toUInt(rawDef);
							case SwfAvm2Value.TYPE_NUMBER: SwfAvm2Builtins.toNumber(rawDef);
							case SwfAvm2Value.TYPE_BOOL: SwfAvm2Builtins.truthy(rawDef);
							case SwfAvm2Value.TYPE_STRING:
								(rawDef == null || SwfAvm2Undefined.is(rawDef)) ? null : SwfAvm2Builtins.toString(rawDef);
							default:
								(pTypeName != "*" && SwfAvm2Undefined.is(rawDef)) ? null : rawDef;
						};
						if (SwfAvm2Undefined.is(coercedDef)) {
							optTags.push(SwfAvm2Value.TAG_UNDEFINED);
							optNums.push(0.0);
							optObjs.push(null);
						} else if (coercedDef == null) {
							optTags.push(SwfAvm2Value.TAG_NULL);
							optNums.push(0.0);
							optObjs.push(null);
						} else if (Std.isOfType(coercedDef, Bool)) {
							optTags.push(SwfAvm2Value.TAG_BOOL);
							optNums.push((cast coercedDef : Bool) ? 1.0 : 0.0);
							optObjs.push(null);
						} else if (Std.isOfType(coercedDef, Int)) {
							optTags.push(SwfAvm2Value.TAG_INT);
							optNums.push(((cast coercedDef : Int) : Float));
							optObjs.push(null);
						} else if (Std.isOfType(coercedDef, Float)) {
							optTags.push(SwfAvm2Value.TAG_FLOAT);
							optNums.push(cast coercedDef);
							optObjs.push(null);
						} else {
							optTags.push(SwfAvm2Value.TAG_OBJ);
							optNums.push(0.0);
							optObjs.push(coercedDef);
						}
					}
				}
			}
		}

		var hasComplexSig = needsRest || needsArguments || hasTypedParam || optStartParam < paramCount;
		var dbg = unit.methodNames.get(methodIndex) ?? 'method_${unit.unitIndex}_$methodIndex';
		var decodedBody = new Avm2DecodedBody(unit.unitIndex, methodIndex, dbg, body.maxStack, body.nRegs, opCount, tape, offsets, floatConsts, stringConsts, namePool,
			nameLocals, nameStaticFlags, namePackages, switchTables, handlers, actSlots, nextIc,
			paramCount, paramTypeCodes, paramTypeNames, optStartParam, optTags, optNums, optObjs, needsRest, needsArguments, hasComplexSig);
		for (sid => ltc in actSlotTypes)
			decodedBody.activationSlotTypes.set(sid, ltc);
		decodedBody.returnTypeName = retTypeName;
		decodedBody.returnTypeCode = retTypeCode;
		decodedBody.actIntSlotMask = actIntMask;
		return decodedBody;
	}

	static function resolveOptionalConstant(abc:ABCData, val:Null<Value>):Dynamic {
		if (val == null)
			return SwfAvm2Undefined.VALUE;
		return switch (val) {
			case VNull: null;
			case VBool(b): b;
			case VString(i): i.asInt() == 0 ? "" : abc.get(abc.strings, i);
			case VInt(i): i.asInt() == 0 ? 0 : abc.get(abc.ints, i);
			case VUInt(i):
				var raw:Int = i.asInt() == 0 ? 0 : abc.get(abc.uints, i);
				raw < 0 ? (raw : Float) + 4294967296.0 : raw;
			case VFloat(f): f.asInt() == 0 ? 0.0 : abc.get(abc.floats, f);
			case VNamespace(_, ns): namespaceString(abc, ns);
		};
	}

	static function resolveFloorPc(offsets:Array<Int>, byOffset:Map<Int, Int>, bytePos:Int):Int {
		var exact = byOffset.get(bytePos);
		if (exact != null)
			return exact;
		for (i in 0...offsets.length)
			if (offsets[i] >= bytePos)
				return i;
		return offsets.length;
	}

	static function resolveCeilPc(offsets:Array<Int>, byOffset:Map<Int, Int>, bytePos:Int, maxPc:Int):Int {
		var exact = byOffset.get(bytePos);
		if (exact != null)
			return exact;
		for (i in 0...offsets.length)
			if (offsets[i] >= bytePos)
				return i;
		return maxPc;
	}
}
