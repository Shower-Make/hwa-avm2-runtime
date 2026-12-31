package;

import format.abc.Data;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2ByteArray;
import swf.avm2.SwfAvm2Dictionary;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2UiPeer;
import haxe.Serializer;
import haxe.Timer;
import haxe.Unserializer;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Vector.SwfAvm2Vector;
import swf.avm2.SwfAvm2Snapshot.Avm2VmSnapshot;
import swf.avm2.SwfAvm2Value;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.jit.SwfMixedJit;

/**
 * Comprehensive Differential (Interpreter vs Whole-Method Native SLJIT) & Whole-VM Rollback Suite
 * verifying all P0 + P1 + P2 Whole-Method SLJIT architectural upgrades:
 *  - P0: >1,150-op large methods with DYN_ADD / DYN_EQ / DYN_CMP / J_EQ / J_LT past pc >= 1100,
 *        static methods + static typed slots + C-to-C lexical static dispatch, and deep wDepth > 6
 *        re-entrant native execution stack.
 *  - P1: GET_SLOT / SET_SLOT, HAS_NEXT2 / NEXT_NAME / NEXT_VALUE (for..in / for each),
 *        OP_IS / OP_AS / INSTANCE_OF / OP_IN / DELETE_PROP, CALL_STACK / CONSTRUCT / APPLY_TYPE,
 *        DomainMemory MOPS (li8/li16/li32/lf32/lf64 + si8/si16/si32/sf32/sf64), and THROW.
 *  - P2: Multi-level <iinit> constructor inheritance (CONSTRUCT_SUPER + GET_SUPER / SET_SUPER),
 *        variadic ...rest & arguments methods, inner scopes (PUSH_SCOPE / POP_SCOPE / NEW_ACTIVATION /
 *        NEW_FUNCTION), and zero-hot-overhead try/catch OSR resumption preserving live local mutations
 *        across both explicit THROW and null-reference TypeError #1009 traps.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2WholeJitExpansionTest {
	static var checks:Int = 0;

	static function check(cond:Bool, label:String):Void {
		if (!cond)
			throw 'WHOLE-JIT EXPANSION CHECK FAILED: $label';
		checks++;
	}

	static function median(values:Array<Float>):Float {
		var copy = values.copy();
		copy.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return copy[copy.length >> 1];
	}

	static function checkEq(actual:Dynamic, expected:Dynamic, label:String):Void {
		if (actual != expected)
			throw 'WHOLE-JIT EXPANSION ASSERT FAILED [$label]: expected=$expected, actual=$actual';
		checks++;
	}

	static function writeU30(b:BytesBuffer, v:Int):Void {
		var u = v;
		while (true) {
			var byte = u & 0x7F;
			u >>>= 7;
			if (u == 0) {
				b.addByte(byte);
				break;
			}
			b.addByte(byte | 0x80);
		}
	}

	static function writeS24(b:BytesBuffer, offset:Int):Void {
		b.addByte(offset & 0xFF);
		b.addByte((offset >> 8) & 0xFF);
		b.addByte((offset >> 16) & 0xFF);
	}

	static function buildModule():SwfAbcModule {
		var abc = new ABCData();
		abc.ints = [0, 1, 2, 3, 5, 7, 10, 42, 77, 100, 1000, 0x12345678];
		abc.uints = [];
		abc.floats = [1.5, 3.25, 42.5];
		abc.strings = [""];
		abc.namespaces = [NPublic(new Index(1)), NNamespace(new Index(1))];
		abc.nssets = [[new Index(1)]];
		abc.names = [NMultiLate(new Index(1))]; // index 1 = MultinameL public
		abc.methodTypes = [];
		abc.metadatas = [];
		abc.classes = [];
		abc.inits = [];
		abc.functions = [];

		function addStr(s:String):Index<String> {
			var idx = abc.strings.indexOf(s);
			if (idx >= 0)
				return new Index(idx + 1);
			abc.strings.push(s);
			return new Index(abc.strings.length);
		}

		var vecPkgNs:Null<Index<Namespace>> = null;
		function addQName(local:String, pkg:String = ""):IName {
			var nsIdx:Index<Namespace>;
			if (pkg == "") {
				nsIdx = new Index(1);
			} else if (pkg == "__AS3__.vec") {
				if (vecPkgNs == null) {
					abc.namespaces.push(NPublic(addStr(pkg)));
					vecPkgNs = new Index(abc.namespaces.length);
				}
				nsIdx = vecPkgNs;
			} else {
				abc.namespaces.push(NPublic(addStr(pkg)));
				nsIdx = new Index(abc.namespaces.length);
			}
			abc.names.push(NName(addStr(local), nsIdx));
			return new Index(abc.names.length);
		}

		function addMeth(
			code:Bytes,
			args:Array<Null<IName>>,
			?ret:IName,
			nRegs:Int = 8,
			newBlock:Bool = false,
			varArgs:Bool = false,
			argsDef:Bool = false,
			?defs:Array<Null<Value>>,
			?trys:Array<TryCatch>
		):Index<MethodType> {
			var needExtra = newBlock || varArgs || argsDef || (defs != null && defs.length > 0);
			abc.methodTypes.push({
				args: ([for (a in args) (a : Null<IName>)] : Array<Null<IName>>),
				ret: ret,
				extra: needExtra ? {
					native: false,
					variableArgs: varArgs,
					argumentsDefined: argsDef,
					usesDXNS: false,
					newBlock: newBlock,
					unused: false,
					debugName: null,
					defaultParameters: defs,
					paramNames: null
				} : null
			});
			var idx = new Index<MethodType>(abc.methodTypes.length - 1);
			abc.functions.push({
				type: idx,
				maxStack: 64,
				nRegs: nRegs,
				initScope: 0,
				maxScope: 8,
				code: code,
				trys: trys != null ? trys : [],
				locals: []
			});
			return idx;
		}

		var nObject = addQName("Object");
		var nInt = addQName("int");
		var nNum = addQName("Number");
		var nStr = addQName("String");
		var nBool = addQName("Boolean");
		var nArr = addQName("Array");
		var nError = addQName("Error");
		var nTypeError = addQName("TypeError");
		var nVector = addQName("Vector", "__AS3__.vec");

		var nBaseHero = addQName("BaseHero");
		var nSubHero = addQName("SubHero");

		var nBaseHp = addQName("baseHp");
		var nArmor = addQName("armor");
		var nBonus = addQName("bonus");
		var nPower = addQName("power");
		var nLength = addQName("length");
		var nMessage = addQName("message");
		var nErrVar = addQName("err");
		var nSeedSlot = addQName("seedVal");

		var nStaticCounter = addQName("staticCounter");
		var nStaticHelper = addQName("staticHelper");
		var nStaticCompute = addQName("staticCompute");
		var nStaticDeep = addQName("staticDeep");
		var nHostHop = addQName("hostHop");

		var nBigDyn = addQName("largeDynPast1100");
		var nIterAndOps = addQName("iterateAndReflect");
		var nMopsAndTypes = addQName("mopsConstructApply");
		var nSuperCombo = addQName("superCombo");
		var nSumRest = addQName("sumRest");
		var nSumArgs = addQName("sumArgs");
		var nMakeActClosure = addQName("makeActClosure");
		var nTryCatchRes = addQName("tryCatchLiveLocals");
		var nDynBigObj = addQName("dynAndBigObjLiteral");

		// =========================================================================
		// Class 0: BaseHero { public var baseHp:int; public var armor:int; public function get power():int; public function set power(v:int):void }
		// =========================================================================
		// BaseHero.<iinit>(hp:int, arm:int = 10)
		var bBaseInit = new BytesBuffer();
		bBaseInit.addByte(0xD0); // getlocal0
		bBaseInit.addByte(0x30); // pushscope
		bBaseInit.addByte(0xD0); // getlocal0
		bBaseInit.addByte(0x49); writeU30(bBaseInit, 0); // constructsuper 0
		bBaseInit.addByte(0xD0); // getlocal0
		bBaseInit.addByte(0xD1); // getlocal1 (hp)
		bBaseInit.addByte(0x61); writeU30(bBaseInit, nBaseHp.asInt());
		bBaseInit.addByte(0xD0); // getlocal0
		bBaseInit.addByte(0xD2); // getlocal2 (arm)
		bBaseInit.addByte(0x61); writeU30(bBaseInit, nArmor.asInt());
		bBaseInit.addByte(0x47); // returnvoid
		// abc.ints[6] == 10 (1-based index 7 in ints)
		var mBaseIinit = addMeth(bBaseInit.getBytes(), [nInt, nInt], null, 3, false, false, false, [VInt(new Index(7))]);

		// BaseHero.get power():int { return this.baseHp + this.armor; }
		var bBaseGetPow = new BytesBuffer();
		bBaseGetPow.addByte(0xD0);
		bBaseGetPow.addByte(0x30);
		bBaseGetPow.addByte(0xD0);
		bBaseGetPow.addByte(0x66); writeU30(bBaseGetPow, nBaseHp.asInt());
		bBaseGetPow.addByte(0xD0);
		bBaseGetPow.addByte(0x66); writeU30(bBaseGetPow, nArmor.asInt());
		bBaseGetPow.addByte(0xC5); // add_i
		bBaseGetPow.addByte(0x48);
		var mBaseGetPow = addMeth(bBaseGetPow.getBytes(), [], nInt, 2);

		// BaseHero.set power(v:int):void { this.baseHp = v * 2; }
		var bBaseSetPow = new BytesBuffer();
		bBaseSetPow.addByte(0xD0);
		bBaseSetPow.addByte(0x30);
		bBaseSetPow.addByte(0xD0);
		bBaseSetPow.addByte(0xD1);
		bBaseSetPow.addByte(0x24); bBaseSetPow.addByte(2);
		bBaseSetPow.addByte(0xC7); // multiply_i
		bBaseSetPow.addByte(0x61); writeU30(bBaseSetPow, nBaseHp.asInt());
		bBaseSetPow.addByte(0x47);
		var mBaseSetPow = addMeth(bBaseSetPow.getBytes(), [nInt], null, 2);

		var bEmpty = new BytesBuffer();
		bEmpty.addByte(0x47);
		var mBaseCinit = addMeth(bEmpty.getBytes(), [], null, 1);

		abc.classes.push({
			name: nBaseHero,
			superclass: nObject,
			interfaces: [],
			constructor: mBaseIinit,
			fields: [
				{name: nBaseHp, slot: 1, kind: FVar(nInt, null, false), metadatas: null},
				{name: nArmor, slot: 2, kind: FVar(nInt, null, false), metadatas: null},
				{name: nPower, slot: 0, kind: FMethod(mBaseGetPow, KGetter, false, false), metadatas: null},
				{name: nPower, slot: 0, kind: FMethod(mBaseSetPow, KSetter, false, false), metadatas: null}
			],
			namespace: null,
			isSealed: true,
			isFinal: false,
			isInterface: false,
			statics: mBaseCinit,
			staticFields: []
		});

		// =========================================================================
		// Class 1: SubHero extends BaseHero
		// =========================================================================
		// SubHero.<iinit>(hp:int, bonus:int) -> super(hp, bonus + 5); this.bonus = bonus;
		var bSubInit = new BytesBuffer();
		bSubInit.addByte(0xD0); // getlocal0
		bSubInit.addByte(0x30); // pushscope
		bSubInit.addByte(0xD0); // getlocal0
		bSubInit.addByte(0xD1); // hp
		bSubInit.addByte(0xD2); // bonus
		bSubInit.addByte(0x24); bSubInit.addByte(5);
		bSubInit.addByte(0xC5); // bonus + 5
		bSubInit.addByte(0x49); writeU30(bSubInit, 2); // constructsuper 2 -> invokes BaseHero.<iinit>!
		bSubInit.addByte(0xD0);
		bSubInit.addByte(0xD2);
		bSubInit.addByte(0x61); writeU30(bSubInit, nBonus.asInt());
		bSubInit.addByte(0x47);
		var mSubIinit = addMeth(bSubInit.getBytes(), [nInt, nInt], null, 3);

		// SubHero.get power():int (override) { return super.power + this.bonus; }
		var bSubGetPow = new BytesBuffer();
		bSubGetPow.addByte(0xD0);
		bSubGetPow.addByte(0x30);
		bSubGetPow.addByte(0xD0);
		bSubGetPow.addByte(0x04); writeU30(bSubGetPow, nPower.asInt()); // getsuper power
		bSubGetPow.addByte(0x73); // convert_i
		bSubGetPow.addByte(0xD0);
		bSubGetPow.addByte(0x66); writeU30(bSubGetPow, nBonus.asInt());
		bSubGetPow.addByte(0xC5);
		bSubGetPow.addByte(0x48);
		var mSubGetPow = addMeth(bSubGetPow.getBytes(), [], nInt, 2);

		// SubHero.superCombo(v:int):int { super.power = v; return super.power + this.bonus; }
		var bSupCombo = new BytesBuffer();
		bSupCombo.addByte(0xD0);
		bSupCombo.addByte(0x30);
		bSupCombo.addByte(0xD0);
		bSupCombo.addByte(0xD1);
		bSupCombo.addByte(0x05); writeU30(bSupCombo, nPower.asInt()); // setsuper power
		bSupCombo.addByte(0xD0);
		bSupCombo.addByte(0x04); writeU30(bSupCombo, nPower.asInt()); // getsuper power
		bSupCombo.addByte(0x73);
		bSupCombo.addByte(0xD0);
		bSupCombo.addByte(0x66); writeU30(bSupCombo, nBonus.asInt());
		bSupCombo.addByte(0xC5);
		bSupCombo.addByte(0x48);
		var mSupCombo = addMeth(bSupCombo.getBytes(), [nInt], nInt, 2);

		// 1. P0 Large Method (>1,150 ABC ops) with DYN_ADD / DYN_EQ / DYN_CMP / J_EQ / J_LT past pc >= 1100!
		// largeDynPast1100(dynA:*, dynB:*):String
		var bBig = new BytesBuffer();
		bBig.addByte(0xD0);
		bBig.addByte(0x30);
		bBig.addByte(0x24); bBig.addByte(0);
		bBig.addByte(0xD7); // reg3 = 0
		// Emit 380 * 3 = 1,140 ops of arithmetic so pc > 1,140!
		for (_ in 0...380) {
			bBig.addByte(0xD3); // getlocal3
			bBig.addByte(0x24); bBig.addByte(1); // pushbyte 1
			bBig.addByte(0xC5); // add_i
			bBig.addByte(0xD7); // setlocal3 (4 ops * 290 = 1160 ops!)
		}
		// Now pc >= 1524 (> 1024 and > 512!):
		// reg4 = (dynA + dynB)  [DYN_ADD at pc > 1500!]
		bBig.addByte(0xD1);
		bBig.addByte(0xD2);
		bBig.addByte(0xA0); // OP_ADD on JDyn!
		bBig.addByte(0x63); writeU30(bBig, 4);
		// reg5 = (dynA == dynB) ? 10 : 20  [DYN_EQ + J_EQ at pc > 1500!]
		bBig.addByte(0xD1);
		bBig.addByte(0xD2);
		bBig.addByte(0xAB); // OP_EQ on JDyn!
		bBig.addByte(0x63); writeU30(bBig, 5);
		// reg6 = (dynA < dynB)  [DYN_CMP at pc > 1500!]
		bBig.addByte(0xD1);
		bBig.addByte(0xD2);
		bBig.addByte(0xAD); // OP_LT on JDyn!
		bBig.addByte(0x63); writeU30(bBig, 6);
		// Return reg4 + "|" + reg3 + "|" + reg5 + "|" + reg6
		var sPipe = addStr("|");
		bBig.addByte(0x62); writeU30(bBig, 4);
		bBig.addByte(0x2C); writeU30(bBig, sPipe.asInt());
		bBig.addByte(0xA0);
		bBig.addByte(0xD3);
		bBig.addByte(0xA0);
		bBig.addByte(0x2C); writeU30(bBig, sPipe.asInt());
		bBig.addByte(0xA0);
		bBig.addByte(0x62); writeU30(bBig, 5);
		bBig.addByte(0xA0);
		bBig.addByte(0x2C); writeU30(bBig, sPipe.asInt());
		bBig.addByte(0xA0);
		bBig.addByte(0x62); writeU30(bBig, 6);
		bBig.addByte(0xA0);
		bBig.addByte(0x85); // coerce_s
		bBig.addByte(0x48);
		var mBigDyn = addMeth(bBig.getBytes(), [null, null], nStr, 8);

		// 2. P0 Static methods + static typed slot + deep wDepth > 6 re-entrancy!
		// staticHelper(x:int):int { ++staticCounter; return x * 3 + staticCounter; }
		var bStHelp = new BytesBuffer();
		bStHelp.addByte(0xD0);
		bStHelp.addByte(0x30);
		bStHelp.addByte(0x5D); writeU30(bStHelp, nStaticCounter.asInt());
		bStHelp.addByte(0x2A); // dup (tests our WKFindThis DUP fast-path on static slot!)
		bStHelp.addByte(0x66); writeU30(bStHelp, nStaticCounter.asInt());
		bStHelp.addByte(0xC0); // increment_i
		bStHelp.addByte(0x61); writeU30(bStHelp, nStaticCounter.asInt());
		bStHelp.addByte(0xD1);
		bStHelp.addByte(0x24); bStHelp.addByte(3);
		bStHelp.addByte(0xC7);
		bStHelp.addByte(0x60); writeU30(bStHelp, nStaticCounter.asInt());
		bStHelp.addByte(0xC5);
		bStHelp.addByte(0x48);
		var mStHelp = addMeth(bStHelp.getBytes(), [nInt], nInt, 2);

		// staticCompute(n:int):int { var s:int = 0; for (var i=0; i<n; i++) s += staticHelper(i); return s; }
		var bStLoopBody = new BytesBuffer();
		bStLoopBody.addByte(0xD2); // s
		bStLoopBody.addByte(0x5D); writeU30(bStLoopBody, nStaticHelper.asInt());
		bStLoopBody.addByte(0xD3); // i
		bStLoopBody.addByte(0x46); writeU30(bStLoopBody, nStaticHelper.asInt()); writeU30(bStLoopBody, 1);
		bStLoopBody.addByte(0x73);
		bStLoopBody.addByte(0xC5);
		bStLoopBody.addByte(0xD6); // s = ...
		bStLoopBody.addByte(0xC2); writeU30(bStLoopBody, 3); // inclocal_i 3
		var stBodyBytes = bStLoopBody.getBytes();

		var bStComp = new BytesBuffer();
		bStComp.addByte(0xD0);
		bStComp.addByte(0x30);
		bStComp.addByte(0x24); bStComp.addByte(0); bStComp.addByte(0xD6); // s = 0
		bStComp.addByte(0x24); bStComp.addByte(0); bStComp.addByte(0xD7); // i = 0
		bStComp.addByte(0x10); writeS24(bStComp, stBodyBytes.length);
		bStComp.addBytes(stBodyBytes, 0, stBodyBytes.length);
		bStComp.addByte(0xD3);
		bStComp.addByte(0xD1);
		bStComp.addByte(0x15); writeS24(bStComp, -(stBodyBytes.length + 2 + 4)); // iflt
		bStComp.addByte(0xD2);
		bStComp.addByte(0x48);
		var mStComp = addMeth(bStComp.getBytes(), [nInt], nInt, 4);

		// staticDeep(depth:int, bridgeFn:Function):int
		// If depth <= 0 return staticCounter; else return depth + int(bridgeFn(depth - 1));
		// (bridgeFn is a Haxe native Function on global/arg that re-enters SubHero.staticDeep, exercising wDepth = 1..12!)
		var bStDeep = new BytesBuffer();
		bStDeep.addByte(0xD0);
		bStDeep.addByte(0x30);
		bStDeep.addByte(0xD1);
		bStDeep.addByte(0x24); bStDeep.addByte(1);
		bStDeep.addByte(0x15); writeS24(bStDeep, 13); // if depth < 1 jump to base
		// recursive branch: depth + int(bridgeFn.call(this, depth - 1, bridgeFn)) via CALL_STACK (0x41)!
		bStDeep.addByte(0xD1); // [depth] (1)
		bStDeep.addByte(0xD2); // [depth, bridgeFn] (2)
		bStDeep.addByte(0x20); // [depth, bridgeFn, null] (3)
		bStDeep.addByte(0xD1); // (4)
		bStDeep.addByte(0x24); bStDeep.addByte(1); // (6)
		bStDeep.addByte(0xC6); // depth - 1 (7)
		bStDeep.addByte(0xD2); // bridgeFn (8)
		bStDeep.addByte(0x41); writeU30(bStDeep, 2); // CALL_STACK 2 (10)
		bStDeep.addByte(0x73); // convert_i (11)
		bStDeep.addByte(0xC5); // add_i (12)
		bStDeep.addByte(0x48); // returnvalue (13)
		// base case:
		bStDeep.addByte(0x60); writeU30(bStDeep, nStaticCounter.asInt());
		bStDeep.addByte(0x48);
		var mStDeep = addMeth(bStDeep.getBytes(), [nInt, null], nInt, 4);

		// 3. P1 HAS_NEXT2 / NEXT_NAME / NEXT_VALUE (for..in & for each) + OP_IS / OP_AS / INSTANCE_OF / OP_IN / DELETE_PROP!
		// iterateAndReflect(arr:Array, obj:Object):int
		// reg1=arr, reg2=obj, reg3=acc, reg4=iterObj, reg5=iterIdx, reg6=tmp
		var bForEachBody = new BytesBuffer();
		// v = nextvalue(reg4, reg5); acc += int(v)
		bForEachBody.addByte(0xD3); // acc
		bForEachBody.addByte(0x62); writeU30(bForEachBody, 4);
		bForEachBody.addByte(0x62); writeU30(bForEachBody, 5);
		bForEachBody.addByte(0x23); // nextvalue
		bForEachBody.addByte(0x73); // convert_i
		bForEachBody.addByte(0xC5);
		bForEachBody.addByte(0xD7); // acc = ...
		var feBytes = bForEachBody.getBytes();

		var bForInBody = new BytesBuffer();
		// k = nextname(reg4, reg5); acc += int(obj[k])
		bForInBody.addByte(0x62); writeU30(bForInBody, 4);
		bForInBody.addByte(0x62); writeU30(bForInBody, 5);
		bForInBody.addByte(0x1E); // nextname
		bForInBody.addByte(0x82); // coerce_a
		bForInBody.addByte(0x63); writeU30(bForInBody, 6); // reg6 = k
		bForInBody.addByte(0xD3); // acc
		bForInBody.addByte(0xD2); // obj
		bForInBody.addByte(0x62); writeU30(bForInBody, 6); // k
		bForInBody.addByte(0x66); writeU30(bForInBody, 1); // MultinameL get obj[k]
		bForInBody.addByte(0x73);
		bForInBody.addByte(0xC5);
		bForInBody.addByte(0xD7);
		var fiBytes = bForInBody.getBytes();

		var sKeep = addStr("keep");
		var sDrop = addStr("drop");
		var nKeepProp = addQName("keep");
		var nDropProp = addQName("drop");

		var bIter = new BytesBuffer();
		bIter.addByte(0xD0);
		bIter.addByte(0x30);
		bIter.addByte(0x24); bIter.addByte(0); bIter.addByte(0xD7); // reg3 (acc) = 0
		// Loop 1: for each (v in arr)
		bIter.addByte(0xD1); bIter.addByte(0x82); bIter.addByte(0x63); writeU30(bIter, 4); // reg4 = arr
		bIter.addByte(0x24); bIter.addByte(0); bIter.addByte(0x63); writeU30(bIter, 5); // reg5 = 0
		bIter.addByte(0x10); writeS24(bIter, feBytes.length);
		bIter.addBytes(feBytes, 0, feBytes.length);
		bIter.addByte(0x32); writeU30(bIter, 4); writeU30(bIter, 5); // hasnext2 4, 5 (3 bytes)
		bIter.addByte(0x11); writeS24(bIter, -(feBytes.length + 3 + 4)); // iftrue

		// Type reflection & property operators:
		// if ("drop" in obj) { delete obj.drop; acc += 100; }
		bIter.addByte(0x2C); writeU30(bIter, sDrop.asInt());
		bIter.addByte(0xD2);
		bIter.addByte(0xB4); // OP_IN ("drop" in obj)
		var bDelSub = new BytesBuffer();
		bDelSub.addByte(0xD2);
		bDelSub.addByte(0x6A); writeU30(bDelSub, nDropProp.asInt()); // DELETE_PROP obj.drop
		bDelSub.addByte(0x29); // pop bool
		bDelSub.addByte(0xD3);
		bDelSub.addByte(0x24); bDelSub.addByte(100);
		bDelSub.addByte(0xC5);
		bDelSub.addByte(0xD7);
		var delBytes = bDelSub.getBytes();
		bIter.addByte(0x12); writeS24(bIter, delBytes.length); // iffalse skip
		bIter.addBytes(delBytes, 0, delBytes.length);

		// Loop 2: for (k in obj) acc += int(obj[k])  (verifies deleted "drop" is NOT visited!)
		bIter.addByte(0xD2); bIter.addByte(0x82); bIter.addByte(0x63); writeU30(bIter, 4);
		bIter.addByte(0x24); bIter.addByte(0); bIter.addByte(0x63); writeU30(bIter, 5);
		bIter.addByte(0x10); writeS24(bIter, fiBytes.length);
		bIter.addBytes(fiBytes, 0, fiBytes.length);
		bIter.addByte(0x32); writeU30(bIter, 4); writeU30(bIter, 5);
		bIter.addByte(0x11); writeS24(bIter, -(fiBytes.length + 3 + 4));

		// OP_IS (0xB3), OP_AS (0x87), INSTANCE_OF (0xB1):
		// if (this is BaseHero) acc += 1000;
		bIter.addByte(0xD0);
		bIter.addByte(0x60); writeU30(bIter, nBaseHero.asInt());
		bIter.addByte(0xB3); // OP_IS
		bIter.addByte(0x73); // bool -> 1/0
		bIter.addByte(0x25); writeU30(bIter, 1000);
		bIter.addByte(0xC7);
		bIter.addByte(0xD3);
		bIter.addByte(0xC5);
		bIter.addByte(0xD7);

		// if ((this as Array) == null) acc += 2000;
		bIter.addByte(0xD0);
		bIter.addByte(0x60); writeU30(bIter, nArr.asInt());
		bIter.addByte(0x87); // OP_AS -> null!
		bIter.addByte(0x20); // pushnull
		bIter.addByte(0xAB); // equals -> true!
		bIter.addByte(0x73);
		bIter.addByte(0x25); writeU30(bIter, 2000);
		bIter.addByte(0xC7);
		bIter.addByte(0xD3);
		bIter.addByte(0xC5);
		bIter.addByte(0xD7);

		// if (arr instanceof Array) acc += 4000;
		bIter.addByte(0xD1);
		bIter.addByte(0x60); writeU30(bIter, nArr.asInt());
		bIter.addByte(0xB1); // INSTANCE_OF
		bIter.addByte(0x73);
		bIter.addByte(0x25); writeU30(bIter, 4000);
		bIter.addByte(0xC7);
		bIter.addByte(0xD3);
		bIter.addByte(0xC5);
		bIter.addByte(0xD7);

		bIter.addByte(0xD3);
		bIter.addByte(0x48);
		var mIter = addMeth(bIter.getBytes(), [nArr, nObject], nInt, 8);

		// 4. P1 MOPS (all 10 load/store ops) + CONSTRUCT (0x42) + APPLY_TYPE (0x53) + GET_SLOT / SET_SLOT (0x6C/0x6D)!
		// mopsConstructApply(ctor:Class, delta:int):Number
		var bMops = new BytesBuffer();
		bMops.addByte(0xD0);
		bMops.addByte(0x30);
		// si8(0x7F, 0); si16(0x1234, 4); si32(100000 + delta, 8); sf32(1.5, 16); sf64(42.5, 24)
		bMops.addByte(0x24); bMops.addByte(0x7F);
		bMops.addByte(0x24); bMops.addByte(0);
		bMops.addByte(0x3A); // si8
		bMops.addByte(0x25); writeU30(bMops, 0x1234);
		bMops.addByte(0x24); bMops.addByte(4);
		bMops.addByte(0x3B); // si16
		bMops.addByte(0x25); writeU30(bMops, 1000);
		bMops.addByte(0xD2);
		bMops.addByte(0xC5);
		bMops.addByte(0x24); bMops.addByte(8);
		bMops.addByte(0x3C); // si32
		bMops.addByte(0x2F); writeU30(bMops, 1); // 1.5
		bMops.addByte(0x24); bMops.addByte(16);
		bMops.addByte(0x3D); // sf32
		bMops.addByte(0x2F); writeU30(bMops, 3); // 42.5
		bMops.addByte(0x24); bMops.addByte(24);
		bMops.addByte(0x3E); // sf64

		// APPLY_TYPE: var vec:Vector.<int> = new Vector.<int>(2); vec[0] = delta;
		bMops.addByte(0x60); writeU30(bMops, nVector.asInt());
		bMops.addByte(0x60); writeU30(bMops, nInt.asInt());
		bMops.addByte(0x53); writeU30(bMops, 1); // APPLY_TYPE 1 -> Class<Vector.<int>>
		bMops.addByte(0x24); bMops.addByte(2);
		bMops.addByte(0x42); writeU30(bMops, 1); // CONSTRUCT 1 -> new Vector.<int>(2)!
		bMops.addByte(0xD7); // reg3 = vec
		bMops.addByte(0xD3);
		bMops.addByte(0x24); bMops.addByte(0);
		bMops.addByte(0xD2);
		bMops.addByte(0x61); writeU30(bMops, 1); // vec[0] = delta

		// CONSTRUCT dynamic class arg: var hero = new ctor(50, 25); hero.setSlot(1, hero.getSlot(1) + vec[0])
		bMops.addByte(0xD1); // ctor (BaseHero)
		bMops.addByte(0x24); bMops.addByte(50);
		bMops.addByte(0x24); bMops.addByte(25);
		bMops.addByte(0x42); writeU30(bMops, 2); // CONSTRUCT 2 -> new BaseHero(50, 25)
		bMops.addByte(0x63); writeU30(bMops, 4); // reg4 = hero
		bMops.addByte(0x62); writeU30(bMops, 4);
		bMops.addByte(0x62); writeU30(bMops, 4);
		bMops.addByte(0x6C); writeU30(bMops, 1); // GET_SLOT 1 (baseHp = 50)
		bMops.addByte(0x73);
		bMops.addByte(0xD3);
		bMops.addByte(0x24); bMops.addByte(0);
		bMops.addByte(0x66); writeU30(bMops, 1); // vec[0]
		bMops.addByte(0x73);
		bMops.addByte(0xC5);
		bMops.addByte(0x6D); writeU30(bMops, 1); // SET_SLOT 1 (baseHp = 50 + delta)

		// Also GET_SLOT / SET_SLOT directly on `this` (slot 3 = bonus on SubHero -> slotId in SubHero!)
		// Return li8(0) + li16(4) + li32(8) + lf32(16) + lf64(24) + hero.getSlot(1)
		bMops.addByte(0x24); bMops.addByte(0); bMops.addByte(0x35); // li8
		bMops.addByte(0x24); bMops.addByte(4); bMops.addByte(0x36); // li16
		bMops.addByte(0xC5);
		bMops.addByte(0x24); bMops.addByte(8); bMops.addByte(0x37); // li32
		bMops.addByte(0xC5);
		bMops.addByte(0x75); // convert_d
		bMops.addByte(0x24); bMops.addByte(16); bMops.addByte(0x38); // lf32
		bMops.addByte(0xA0);
		bMops.addByte(0x24); bMops.addByte(24); bMops.addByte(0x39); // lf64
		bMops.addByte(0xA0);
		bMops.addByte(0x62); writeU30(bMops, 4);
		bMops.addByte(0x6C); writeU30(bMops, 1); // hero.getSlot(1)
		bMops.addByte(0xA0);
		bMops.addByte(0x75);
		bMops.addByte(0x48);
		var mMops = addMeth(bMops.getBytes(), [null, nInt], nNum, 6);

		// 5. P2 Variadic `...rest` & `arguments`
		// sumRest(scale:int, ...rest):int -> scale * 100 + sum(rest)
		var bRestLoop = new BytesBuffer();
		bRestLoop.addByte(0xD3); // sum
		bRestLoop.addByte(0xD2); // rest (reg2!)
		bRestLoop.addByte(0x62); writeU30(bRestLoop, 4); // i
		bRestLoop.addByte(0x66); writeU30(bRestLoop, 1); // rest[i]
		bRestLoop.addByte(0x73);
		bRestLoop.addByte(0xC5);
		bRestLoop.addByte(0xD7);
		bRestLoop.addByte(0xC2); writeU30(bRestLoop, 4);
		var rlBytes = bRestLoop.getBytes();

		var bRest = new BytesBuffer();
		bRest.addByte(0xD0);
		bRest.addByte(0x30);
		bRest.addByte(0xD1);
		bRest.addByte(0x24); bRest.addByte(100);
		bRest.addByte(0xC7);
		bRest.addByte(0xD7); // reg3 = scale * 100
		bRest.addByte(0x24); bRest.addByte(0);
		bRest.addByte(0x63); writeU30(bRest, 4); // reg4 = i = 0
		bRest.addByte(0x10); writeS24(bRest, rlBytes.length);
		bRest.addBytes(rlBytes, 0, rlBytes.length);
		bRest.addByte(0x62); writeU30(bRest, 4);
		bRest.addByte(0xD2);
		bRest.addByte(0x66); writeU30(bRest, nLength.asInt());
		bRest.addByte(0x73);
		bRest.addByte(0x15); writeS24(bRest, -(rlBytes.length + 5 + 4)); // wait: let's measure cond length dynamically!
		// Rebuild bRest with exact dynamic cond bytes!
		var bRestCond = new BytesBuffer();
		bRestCond.addByte(0x62); writeU30(bRestCond, 4);
		bRestCond.addByte(0xD2);
		bRestCond.addByte(0x66); writeU30(bRestCond, nLength.asInt());
		bRestCond.addByte(0x73);
		var rcBytes = bRestCond.getBytes();

		bRest = new BytesBuffer();
		bRest.addByte(0xD0);
		bRest.addByte(0x30);
		bRest.addByte(0xD1);
		bRest.addByte(0x24); bRest.addByte(100);
		bRest.addByte(0xC7);
		bRest.addByte(0xD7);
		bRest.addByte(0x24); bRest.addByte(0);
		bRest.addByte(0x63); writeU30(bRest, 4);
		bRest.addByte(0x10); writeS24(bRest, rlBytes.length);
		bRest.addBytes(rlBytes, 0, rlBytes.length);
		bRest.addBytes(rcBytes, 0, rcBytes.length);
		bRest.addByte(0x15); writeS24(bRest, -(rlBytes.length + rcBytes.length + 4));
		bRest.addByte(0xD3);
		bRest.addByte(0x48);
		var mSumRest = addMeth(bRest.getBytes(), [nInt], nInt, 6, false, true, false);

		// sumArgs(a:int = 5):int (uses `arguments` in reg2!) -> a * 10 + arguments.length
		var bArgs = new BytesBuffer();
		bArgs.addByte(0xD0);
		bArgs.addByte(0x30);
		bArgs.addByte(0xD1); // a (or default 5!)
		bArgs.addByte(0x24); bArgs.addByte(10);
		bArgs.addByte(0xC7);
		bArgs.addByte(0xD2); // arguments array in reg2!
		bArgs.addByte(0x66); writeU30(bArgs, nLength.asInt());
		bArgs.addByte(0x73);
		bArgs.addByte(0xC5);
		bArgs.addByte(0x48);
		// abc.ints[4] == 5 (1-based index 5)
		var mSumArgs = addMeth(bArgs.getBytes(), [nInt], nInt, 4, false, false, true, [VInt(new Index(5))]);

		// 6. P2 Inner Scopes (`NEW_ACTIVATION` + `PUSH_SCOPE` + `GET_LEX` inside activation + `NEW_FUNCTION`)
		// Inner closure: function(step:int):int { seedVal = seedVal + step + bonus; return seedVal; }
		var bClInner = new BytesBuffer();
		bClInner.addByte(0xD0);
		bClInner.addByte(0x30);
		bClInner.addByte(0x5D); writeU30(bClInner, nSeedSlot.asInt());
		bClInner.addByte(0x60); writeU30(bClInner, nSeedSlot.asInt());
		bClInner.addByte(0xD1);
		bClInner.addByte(0xA0);
		bClInner.addByte(0x60); writeU30(bClInner, nBonus.asInt()); // reads `bonus` from captured outer `this` scope [0]!
		bClInner.addByte(0xA0);
		bClInner.addByte(0x73);
		bClInner.addByte(0x61); writeU30(bClInner, nSeedSlot.asInt());
		bClInner.addByte(0x60); writeU30(bClInner, nSeedSlot.asInt());
		bClInner.addByte(0x48);
		var mClInner = addMeth(bClInner.getBytes(), [nInt], nInt, 3);

		// makeActClosure(seed:int):Function
		var bActHost = new BytesBuffer();
		bActHost.addByte(0xD0); // getlocal0 (`this`)
		bActHost.addByte(0x30); // pushscope (scope 0 = `this`)
		bActHost.addByte(0x57); // newactivation
		bActHost.addByte(0x2A); // dup
		bActHost.addByte(0xD6); // setlocal2
		bActHost.addByte(0x30); // pushscope (scope 1 = activation)
		bActHost.addByte(0x65); writeU30(bActHost, 1); // getscopeobject 1 (activation)
		bActHost.addByte(0xD1); // seed
		bActHost.addByte(0x60); writeU30(bActHost, nBonus.asInt()); // GET_LEX `bonus` through active inner scopes!
		bActHost.addByte(0xC5); // seed + bonus
		bActHost.addByte(0x6D); writeU30(bActHost, 1); // setslot 1 (seedVal)
		bActHost.addByte(0x40); writeU30(bActHost, mClInner.asInt()); // newfunction capturing [this, activation]!
		bActHost.addByte(0x1D); // popscope
		bActHost.addByte(0x48); // returnvalue
		var mMakeAct = addMeth(bActHost.getBytes(), [nInt], null, 4, true);
		abc.functions[mMakeAct.asInt()].locals = [
			{name: nSeedSlot, slot: 1, kind: FVar(nInt, null, false), metadatas: null}
		];

		// 7. P2 Zero-Hot-Overhead `try / catch` Resumption (mode 0 = normal hot path, mode 1 = explicit THROW, mode 2 = null TypeError #1009)!
		// Verifies live local register mutations inside `try` BEFORE the throw/trap are 100% preserved inside `catch`!
		// tryCatchLiveLocals(mode:int, x:int):int
		// reg1=mode, reg2=x, reg3=liveLocal (starts at 10, mutated inside try to 10 + x + 77 BEFORE throw/trap!)
		var bPrologue = new BytesBuffer();
		bPrologue.addByte(0xD0);
		bPrologue.addByte(0x30);
		bPrologue.addByte(0x24); bPrologue.addByte(10);
		bPrologue.addByte(0xD7); // reg3 = 10
		var prolBytes = bPrologue.getBytes();

		// Inside `try { ... }`:
		var bTry = new BytesBuffer();
		// Mutate reg3 inside `try`: reg3 = reg3 + x + 77
		bTry.addByte(0xD3);
		bTry.addByte(0xD2);
		bTry.addByte(0xC5);
		bTry.addByte(0x24); bTry.addByte(77);
		bTry.addByte(0xC5);
		bTry.addByte(0xD7);
		// if (mode == 1) throw new Error("boom");
		var sBoom = addStr("boom");
		var bThrowBr = new BytesBuffer();
		bThrowBr.addByte(0x5D); writeU30(bThrowBr, nError.asInt());
		bThrowBr.addByte(0x2C); writeU30(bThrowBr, sBoom.asInt());
		bThrowBr.addByte(0x4A); writeU30(bThrowBr, nError.asInt()); writeU30(bThrowBr, 1); // new Error("boom")
		bThrowBr.addByte(0x03); // THROW!
		var thrBytes = bThrowBr.getBytes();

		bTry.addByte(0xD1);
		bTry.addByte(0x24); bTry.addByte(1);
		bTry.addByte(0x14); writeS24(bTry, thrBytes.length); // ifne skip
		bTry.addBytes(thrBytes, 0, thrBytes.length);

		// if (mode == 2) { var nullStr:String = null; return nullStr.length; } (triggers C-level null trap #4 -> TypeError #1009!)
		var bNullBr = new BytesBuffer();
		bNullBr.addByte(0x20); // pushnull
		bNullBr.addByte(0x66); writeU30(bNullBr, nLength.asInt()); // null.length -> TRAP 4!
		bNullBr.addByte(0x73);
		bNullBr.addByte(0x48);
		var nulBytes = bNullBr.getBytes();

		bTry.addByte(0xD1);
		bTry.addByte(0x24); bTry.addByte(2);
		bTry.addByte(0x14); writeS24(bTry, nulBytes.length); // ifne skip
		bTry.addBytes(nulBytes, 0, nulBytes.length);

		// Normal hot path exit (mode == 0): return reg3 * 2
		bTry.addByte(0xD3);
		bTry.addByte(0x24); bTry.addByte(2);
		bTry.addByte(0xC7);
		bTry.addByte(0x48);
		var tryBytes = bTry.getBytes();

		// Catch block 0: `catch (err:TypeError)` -> return reg3 + 5000
		var bCatchType = new BytesBuffer();
		bCatchType.addByte(0xD0);
		bCatchType.addByte(0x30);
		bCatchType.addByte(0x5A); writeU30(bCatchType, 0); // newcatch 0
		bCatchType.addByte(0x2A); // dup
		bCatchType.addByte(0x30); // pushscope
		bCatchType.addByte(0x2B); // swap (catchScope, errVal)
		bCatchType.addByte(0x6D); writeU30(bCatchType, 1); // setslot 1
		bCatchType.addByte(0x1D); // popscope
		bCatchType.addByte(0xD3); // live reg3 mutated inside try!
		bCatchType.addByte(0x25); writeU30(bCatchType, 5000);
		bCatchType.addByte(0xC5);
		bCatchType.addByte(0x48);
		var catchTypeBytes = bCatchType.getBytes();

		// Catch block 1: `catch (err:Error)` -> return reg3 + 9000
		var bCatchErr = new BytesBuffer();
		bCatchErr.addByte(0xD0);
		bCatchErr.addByte(0x30);
		bCatchErr.addByte(0x5A); writeU30(bCatchErr, 1); // newcatch 1
		bCatchErr.addByte(0x2A);
		bCatchErr.addByte(0x30);
		bCatchErr.addByte(0x2B);
		bCatchErr.addByte(0x6D); writeU30(bCatchErr, 1);
		bCatchErr.addByte(0x1D);
		bCatchErr.addByte(0xD3); // live reg3 mutated inside try!
		bCatchErr.addByte(0x25); writeU30(bCatchErr, 9000);
		bCatchErr.addByte(0xC5);
		bCatchErr.addByte(0x48);
		var catchErrBytes = bCatchErr.getBytes();

		var tryStartOff = prolBytes.length;
		var tryEndOff = tryStartOff + tryBytes.length;
		var catch0Off = tryEndOff;
		var catch1Off = catch0Off + catchTypeBytes.length;

		var bFullTry = new BytesBuffer();
		bFullTry.addBytes(prolBytes, 0, prolBytes.length);
		bFullTry.addBytes(tryBytes, 0, tryBytes.length);
		bFullTry.addBytes(catchTypeBytes, 0, catchTypeBytes.length);
		bFullTry.addBytes(catchErrBytes, 0, catchErrBytes.length);

		var trys:Array<TryCatch> = [
			{start: tryStartOff, end: tryEndOff, handle: catch0Off, type: nTypeError, variable: nErrVar},
			{start: tryStartOff, end: tryEndOff, handle: catch1Off, type: nError, variable: nErrVar}
		];
		var mTryCatch = addMeth(bFullTry.getBytes(), [nInt, nInt], nInt, 5, false, false, false, null, trys);

		// 8. Dynamic-key + ternary-branch-merged-key + 22-field (>16) NEW_OBJECT + 32-element (>28) NEW_ARRAY!
		// dynAndBigObjLiteral(dynKey:String, flag:Boolean, base:int):int
		var bDynObj = new BytesBuffer();
		bDynObj.addByte(0xD0);
		bDynObj.addByte(0x30);
		// Part A: { fixedA: base, [dynKey]: (flag ? base + 10 : base + 20), fixedB: 7 } (exercises HITSYS ternary-under-keys + dynamic key!)
		var sFixedA = addStr("fixedA");
		var sFixedB = addStr("fixedB");
		var nFixedA = addQName("fixedA");
		var nFixedB = addQName("fixedB");
		bDynObj.addByte(0x2C); writeU30(bDynObj, sFixedA.asInt());
		bDynObj.addByte(0xD3); // base
		bDynObj.addByte(0xD1); // dynKey (dynamic non-const key!)
		bDynObj.addByte(0xD2); // flag
		bDynObj.addByte(0x12); writeS24(bDynObj, 8); // iffalse -> else
		bDynObj.addByte(0xD3); bDynObj.addByte(0x24); bDynObj.addByte(10); bDynObj.addByte(0xC5); // 4 bytes
		bDynObj.addByte(0x10); writeS24(bDynObj, 4); // jump over else (4 bytes)
		bDynObj.addByte(0xD3); bDynObj.addByte(0x24); bDynObj.addByte(20); bDynObj.addByte(0xC5); // 4 bytes
		bDynObj.addByte(0x2C); writeU30(bDynObj, sFixedB.asInt());
		bDynObj.addByte(0x24); bDynObj.addByte(7);
		bDynObj.addByte(0x55); writeU30(bDynObj, 3); // NEW_OBJECT 3 (with phi-merged stack & dynamic key!)
		bDynObj.addByte(0x63); writeU30(bDynObj, 4); // reg4 = obj1

		// Part B: 22-field (>16!) NEW_OBJECT { k0: 1, k1: 2, ..., k21: 22 }
		var nK0 = addQName("k0");
		var nK15 = addQName("k15");
		var nK21 = addQName("k21");
		for (fi in 0...22) {
			var sKi = addStr('k$fi');
			bDynObj.addByte(0x2C); writeU30(bDynObj, sKi.asInt());
			bDynObj.addByte(0x24); bDynObj.addByte(fi + 1);
		}
		bDynObj.addByte(0x55); writeU30(bDynObj, 22); // NEW_OBJECT 22 (>16 fields -> multi-batch!)
		bDynObj.addByte(0x63); writeU30(bDynObj, 5); // reg5 = obj22

		// Part C: 32-element (>28!) NEW_ARRAY [0, 1, ..., 31]
		for (ai in 0...32) {
			bDynObj.addByte(0x24); bDynObj.addByte(ai);
		}
		bDynObj.addByte(0x56); writeU30(bDynObj, 32); // NEW_ARRAY 32 (>28 elements -> multi-batch!)
		bDynObj.addByte(0x63); writeU30(bDynObj, 6); // reg6 = arr32

		// Return int(obj1.fixedA) + int(obj1[dynKey]) + int(obj1.fixedB) + int(obj22.k0) + int(obj22.k15) + int(obj22.k21) + int(arr32[31]) + int(arr32.length)
		bDynObj.addByte(0x62); writeU30(bDynObj, 4); bDynObj.addByte(0x66); writeU30(bDynObj, nFixedA.asInt()); bDynObj.addByte(0x73);
		bDynObj.addByte(0x62); writeU30(bDynObj, 4); bDynObj.addByte(0xD1); bDynObj.addByte(0x66); writeU30(bDynObj, 1); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 4); bDynObj.addByte(0x66); writeU30(bDynObj, nFixedB.asInt()); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 5); bDynObj.addByte(0x66); writeU30(bDynObj, nK0.asInt()); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 5); bDynObj.addByte(0x66); writeU30(bDynObj, nK15.asInt()); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 5); bDynObj.addByte(0x66); writeU30(bDynObj, nK21.asInt()); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 6); bDynObj.addByte(0x24); bDynObj.addByte(31); bDynObj.addByte(0x66); writeU30(bDynObj, 1); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x62); writeU30(bDynObj, 6); bDynObj.addByte(0x66); writeU30(bDynObj, nLength.asInt()); bDynObj.addByte(0x73); bDynObj.addByte(0xC5);
		bDynObj.addByte(0x48);
		var mDynBigObj = addMeth(bDynObj.getBytes(), [nStr, nBool, nInt], nInt, 8);

		// 7c. >64-Argument CALL_PROP_VOID (75 args) & CALL_PROPERTY (80 args) exercising SITE_CALL_VARARGS chunked fallback!
		var nBigCall80 = addQName("bigCallVarargs");
		var bBigCall = new BytesBuffer();
		bBigCall.addByte(0xD0);
		bBigCall.addByte(0x30);
		// First: CALL_PROP_VOID this.sumArgs(1..75) (75 args > 64!)
		bBigCall.addByte(0xD0);
		for (ai in 1...76) {
			bBigCall.addByte(0x24); bBigCall.addByte(ai);
		}
		bBigCall.addByte(0x4F); writeU30(bBigCall, nSumArgs.asInt()); writeU30(bBigCall, 75);
		// Second: return int(this.sumRest(seed, 1..79)) (80 args > 64! -> seed*100 + (79*80)/2 = seed*100 + 3160)
		bBigCall.addByte(0xD0);
		bBigCall.addByte(0xD1); // seed
		for (ai in 1...80) {
			bBigCall.addByte(0x24); bBigCall.addByte(ai);
		}
		bBigCall.addByte(0x46); writeU30(bBigCall, nSumRest.asInt()); writeU30(bBigCall, 80);
		bBigCall.addByte(0x73);
		bBigCall.addByte(0x48);
		var mBigCall80 = addMeth(bBigCall.getBytes(), [nInt], nInt, 4);
		abc.functions[mBigCall80.asInt()].maxStack = 96;

		// 7d. Native C Polymorphic Dynamic String-Key Read/Write (`polyDynamicKeyBench` & `loopBuildDynRec`)!
		// polyDynamicKeyBench(target:Object, keys:Array, iters:int):int
		// reg1=target, reg2=keys, reg3=iters, reg4=acc, reg5=kLen, reg6=i, reg7=key, reg8=prev
		var nPolyDynKey = addQName("polyDynamicKeyBench");
		var bPolyBody = new BytesBuffer();
		// key = String(keys[(i * 7 + 3) % kLen])
		bPolyBody.addByte(0xD2); // keys
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 6); // i
		bPolyBody.addByte(0x24); bPolyBody.addByte(7);
		bPolyBody.addByte(0xC7); // multiply_i
		bPolyBody.addByte(0x24); bPolyBody.addByte(3);
		bPolyBody.addByte(0xC5); // add_i
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 5); // kLen
		bPolyBody.addByte(0xA4); // modulo (Number)
		bPolyBody.addByte(0x73); // convert_i
		bPolyBody.addByte(0x66); writeU30(bPolyBody, 1); // keys[idx]
		bPolyBody.addByte(0x85); // coerce_s
		bPolyBody.addByte(0x63); writeU30(bPolyBody, 7); // reg7 = key
		// prev = int(target[key])
		bPolyBody.addByte(0xD1); // target
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 7); // key
		bPolyBody.addByte(0x66); writeU30(bPolyBody, 1); // LATE_GET target[key]
		bPolyBody.addByte(0x73); // convert_i
		bPolyBody.addByte(0x63); writeU30(bPolyBody, 8); // reg8 = prev
		// target[key] = prev + ((i & 3) + 1)
		bPolyBody.addByte(0xD1); // target
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 7); // key
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 8); // prev
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 6); // i
		bPolyBody.addByte(0x24); bPolyBody.addByte(3);
		bPolyBody.addByte(0xAB == 0 ? 0xA8 : 0xA8); // bitand (0xA8)
		bPolyBody.addByte(0x24); bPolyBody.addByte(1);
		bPolyBody.addByte(0xC5); // (i & 3) + 1
		bPolyBody.addByte(0xC5); // prev + ...
		bPolyBody.addByte(0x61); writeU30(bPolyBody, 1); // LATE_SET target[key] = ...
		// acc = acc + int(target[key])
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 4); // acc
		bPolyBody.addByte(0xD1); // target
		bPolyBody.addByte(0x62); writeU30(bPolyBody, 7); // key
		bPolyBody.addByte(0x66); writeU30(bPolyBody, 1); // LATE_GET target[key]
		bPolyBody.addByte(0x73); // convert_i
		bPolyBody.addByte(0xC5); // add_i
		bPolyBody.addByte(0x63); writeU30(bPolyBody, 4); // acc = ...
		bPolyBody.addByte(0xC2); writeU30(bPolyBody, 6); // inclocal_i 6
		var polyBodyBytes = bPolyBody.getBytes();

		var bPolyCond = new BytesBuffer();
		bPolyCond.addByte(0x62); writeU30(bPolyCond, 6); // i
		bPolyCond.addByte(0xD3); // iters
		var polyCondBytes = bPolyCond.getBytes();

		var bPoly = new BytesBuffer();
		bPoly.addByte(0xD0);
		bPoly.addByte(0x30);
		bPoly.addByte(0x24); bPoly.addByte(0); bPoly.addByte(0x63); writeU30(bPoly, 4); // acc = 0
		bPoly.addByte(0xD2); bPoly.addByte(0x66); writeU30(bPoly, nLength.asInt()); bPoly.addByte(0x73); bPoly.addByte(0x63); writeU30(bPoly, 5); // kLen = int(keys.length)
		bPoly.addByte(0x24); bPoly.addByte(0); bPoly.addByte(0x63); writeU30(bPoly, 6); // i = 0
		bPoly.addByte(0x10); writeS24(bPoly, polyBodyBytes.length);
		bPoly.addBytes(polyBodyBytes, 0, polyBodyBytes.length);
		bPoly.addBytes(polyCondBytes, 0, polyCondBytes.length);
		bPoly.addByte(0x15); writeS24(bPoly, -(polyBodyBytes.length + polyCondBytes.length + 4)); // iflt
		bPoly.addByte(0x62); writeU30(bPoly, 4); // return acc
		bPoly.addByte(0x48);
		var mPolyDynKey = addMeth(bPoly.getBytes(), [nObject, nArr, nInt], nInt, 10);

		// loopBuildDynRec(k0:String, k1:String, k2:String, iters:int):int
		// reg1=k0, reg2=k1, reg3=k2, reg4=iters, reg5=sum, reg6=i, reg7=rec
		var nLoopBuildRec = addQName("loopBuildDynRec");
		var sMissingProbe = addStr("__missing_probe__");
		var bLbBody = new BytesBuffer();
		bLbBody.addByte(0x55); writeU30(bLbBody, 0); // NEW_OBJECT 0 (`{}`)
		bLbBody.addByte(0x82); // coerce_a
		bLbBody.addByte(0x63); writeU30(bLbBody, 7); // reg7 = rec
		// rec[k0] = i
		bLbBody.addByte(0x62); writeU30(bLbBody, 7);
		bLbBody.addByte(0xD1);
		bLbBody.addByte(0x62); writeU30(bLbBody, 6);
		bLbBody.addByte(0x61); writeU30(bLbBody, 1);
		// rec[k1] = i + 2
		bLbBody.addByte(0x62); writeU30(bLbBody, 7);
		bLbBody.addByte(0xD2);
		bLbBody.addByte(0x62); writeU30(bLbBody, 6);
		bLbBody.addByte(0x24); bLbBody.addByte(2);
		bLbBody.addByte(0xC5);
		bLbBody.addByte(0x61); writeU30(bLbBody, 1);
		// rec[k2] = i * 3
		bLbBody.addByte(0x62); writeU30(bLbBody, 7);
		bLbBody.addByte(0xD3);
		bLbBody.addByte(0x62); writeU30(bLbBody, 6);
		bLbBody.addByte(0x24); bLbBody.addByte(3);
		bLbBody.addByte(0xC7);
		bLbBody.addByte(0x61); writeU30(bLbBody, 1);
		// sum += int(rec[k1]) + int(rec[k2]) + int(rec["__missing_probe__"])
		bLbBody.addByte(0x62); writeU30(bLbBody, 5);
		bLbBody.addByte(0x62); writeU30(bLbBody, 7); bLbBody.addByte(0xD2); bLbBody.addByte(0x66); writeU30(bLbBody, 1); bLbBody.addByte(0x73);
		bLbBody.addByte(0xC5);
		bLbBody.addByte(0x62); writeU30(bLbBody, 7); bLbBody.addByte(0xD3); bLbBody.addByte(0x66); writeU30(bLbBody, 1); bLbBody.addByte(0x73);
		bLbBody.addByte(0xC5);
		bLbBody.addByte(0x62); writeU30(bLbBody, 7); bLbBody.addByte(0x2C); writeU30(bLbBody, sMissingProbe.asInt()); bLbBody.addByte(0x66); writeU30(bLbBody, 1); bLbBody.addByte(0x73);
		bLbBody.addByte(0xC5);
		bLbBody.addByte(0x63); writeU30(bLbBody, 5);
		bLbBody.addByte(0xC2); writeU30(bLbBody, 6); // inclocal_i 6
		var lbBodyBytes = bLbBody.getBytes();

		var bLbCond = new BytesBuffer();
		bLbCond.addByte(0x62); writeU30(bLbCond, 6); // i
		bLbCond.addByte(0x62); writeU30(bLbCond, 4); // iters
		var lbCondBytes = bLbCond.getBytes();

		var bLb = new BytesBuffer();
		bLb.addByte(0xD0);
		bLb.addByte(0x30);
		bLb.addByte(0x24); bLb.addByte(0); bLb.addByte(0x63); writeU30(bLb, 5); // sum = 0
		bLb.addByte(0x24); bLb.addByte(0); bLb.addByte(0x63); writeU30(bLb, 6); // i = 0
		bLb.addByte(0x10); writeS24(bLb, lbBodyBytes.length);
		bLb.addBytes(lbBodyBytes, 0, lbBodyBytes.length);
		bLb.addBytes(lbCondBytes, 0, lbCondBytes.length);
		bLb.addByte(0x15); writeS24(bLb, -(lbBodyBytes.length + lbCondBytes.length + 4)); // iflt
		bLb.addByte(0x62); writeU30(bLb, 5);
		bLb.addByte(0x48);
		var mLoopBuildRec = addMeth(bLb.getBytes(), [nStr, nStr, nStr, nInt], nInt, 9);

		// modEdgeAudit(a:int, b:int, nf:Number, mf:Number):Array
		// Returns [int(a % b), int(a % 12), int(a % 0), int(a % -1), Number(a) % Number(b), nf % mf]
		var nModEdgeAudit = addQName("modEdgeAudit");
		var bMod = new BytesBuffer();
		bMod.addByte(0xD0);
		bMod.addByte(0x30);
		// [0] = int(a % b)
		bMod.addByte(0xD1); bMod.addByte(0xD2); bMod.addByte(0xA4); bMod.addByte(0x73);
		// [1] = int(a % 12)
		bMod.addByte(0xD1); bMod.addByte(0x24); bMod.addByte(12); bMod.addByte(0xA4); bMod.addByte(0x73);
		// [2] = int(a % 0)
		bMod.addByte(0xD1); bMod.addByte(0x24); bMod.addByte(0); bMod.addByte(0xA4); bMod.addByte(0x73);
		// [3] = int(a % -1)
		bMod.addByte(0xD1); bMod.addByte(0x24); bMod.addByte(0xFF); bMod.addByte(0xA4); bMod.addByte(0x73);
		// [4] = Number(a) % Number(b)
		bMod.addByte(0xD1); bMod.addByte(0x75); bMod.addByte(0xD2); bMod.addByte(0x75); bMod.addByte(0xA4);
		// [5] = nf % mf
		bMod.addByte(0xD3); bMod.addByte(0x62); writeU30(bMod, 4); bMod.addByte(0xA4);
		bMod.addByte(0x56); writeU30(bMod, 6); // newarray 6
		bMod.addByte(0x48);
		var mModEdge = addMeth(bMod.getBytes(), [nInt, nInt, nNum, nNum], nArr, 6);

		// dictNativeBench(dict:*, keys:Array, missKey:*, iters:int):int
		// reg1=dict, reg2=keys, reg3=missKey, reg4=iters, reg5=acc, reg6=kLen, reg7=i, reg8=k, reg9=nv
		var nDictNativeBench = addQName("dictNativeBench");
		var bDnBody = new BytesBuffer();
		// k = keys[int(i % kLen)]
		bDnBody.addByte(0xD2);
		bDnBody.addByte(0x62); writeU30(bDnBody, 7);
		bDnBody.addByte(0x62); writeU30(bDnBody, 6);
		bDnBody.addByte(0xA4); // modulo
		bDnBody.addByte(0x73); // convert_i -> ROP_MOD_I!
		bDnBody.addByte(0x66); writeU30(bDnBody, 1); // getproperty [late]
		bDnBody.addByte(0x82); // coerce_a
		bDnBody.addByte(0x63); writeU30(bDnBody, 8);
		// nv = ((int(dict[k]) + int(dict[missKey]) + (i & 7) + 1) & 0xFFFF)
		bDnBody.addByte(0xD1); bDnBody.addByte(0x62); writeU30(bDnBody, 8); bDnBody.addByte(0x66); writeU30(bDnBody, 1); bDnBody.addByte(0x73);
		bDnBody.addByte(0xD1); bDnBody.addByte(0xD3); bDnBody.addByte(0x66); writeU30(bDnBody, 1); bDnBody.addByte(0x73);
		bDnBody.addByte(0xC5); // add_i
		bDnBody.addByte(0x62); writeU30(bDnBody, 7); bDnBody.addByte(0x24); bDnBody.addByte(7); bDnBody.addByte(0xA8); // i & 7
		bDnBody.addByte(0xC5);
		bDnBody.addByte(0x24); bDnBody.addByte(1); bDnBody.addByte(0xC5);
		bDnBody.addByte(0x25); writeU30(bDnBody, 65535); bDnBody.addByte(0xA8); // & 0xFFFF
		bDnBody.addByte(0x63); writeU30(bDnBody, 9);
		// dict[k] = nv
		bDnBody.addByte(0xD1);
		bDnBody.addByte(0x62); writeU30(bDnBody, 8);
		bDnBody.addByte(0x62); writeU30(bDnBody, 9);
		bDnBody.addByte(0x61); writeU30(bDnBody, 1); // setproperty [late]
		// acc = (acc + nv) & 0x3FFFFFFF
		bDnBody.addByte(0x62); writeU30(bDnBody, 5);
		bDnBody.addByte(0x62); writeU30(bDnBody, 9);
		bDnBody.addByte(0xC5);
		bDnBody.addByte(0x25); writeU30(bDnBody, 0x3FFFFFFF);
		bDnBody.addByte(0xA8);
		bDnBody.addByte(0x63); writeU30(bDnBody, 5);
		bDnBody.addByte(0xC2); writeU30(bDnBody, 7); // inclocal_i 7
		var dnBodyBytes = bDnBody.getBytes();

		var bDnCond = new BytesBuffer();
		bDnCond.addByte(0x62); writeU30(bDnCond, 7);
		bDnCond.addByte(0x62); writeU30(bDnCond, 4);
		var dnCondBytes = bDnCond.getBytes();

		var bDn = new BytesBuffer();
		bDn.addByte(0xD0);
		bDn.addByte(0x30);
		bDn.addByte(0x24); bDn.addByte(0); bDn.addByte(0x63); writeU30(bDn, 5); // acc = 0
		bDn.addByte(0xD2); bDn.addByte(0x66); writeU30(bDn, nLength.asInt()); bDn.addByte(0x73); bDn.addByte(0x63); writeU30(bDn, 6); // kLen
		bDn.addByte(0x24); bDn.addByte(0); bDn.addByte(0x63); writeU30(bDn, 7); // i = 0
		bDn.addByte(0x10); writeS24(bDn, dnBodyBytes.length);
		bDn.addBytes(dnBodyBytes, 0, dnBodyBytes.length);
		bDn.addBytes(dnCondBytes, 0, dnCondBytes.length);
		bDn.addByte(0x15); writeS24(bDn, -(dnBodyBytes.length + dnCondBytes.length + 4));
		bDn.addByte(0x62); writeU30(bDn, 5);
		bDn.addByte(0x48);
		var mDictNative = addMeth(bDn.getBytes(), [null, nArr, null, nInt], nInt, 11);

		// vecDynamicBench(vf:*, vi:*, vs:*, iters:int):Number
		// reg1=vf, reg2=vi, reg3=vs, reg4=iters, reg5=sum(Number), reg6=i(int), reg7=idx(int), reg8=fx(Number), reg9=ix(int)
		var nVecDynamicBench = addQName("vecDynamicBench");
		var sTagV = addStr("vtag");
		abc.floats.push(0.5); var dHalf = new Index<Float>(abc.floats.length);
		abc.floats.push(0.0); var dZero = new Index<Float>(abc.floats.length);
		var bVdBody = new BytesBuffer();
		// idx = i & 15
		bVdBody.addByte(0x62); writeU30(bVdBody, 6); bVdBody.addByte(0x24); bVdBody.addByte(15); bVdBody.addByte(0xA8); bVdBody.addByte(0x63); writeU30(bVdBody, 7);
		// fx = Number(vf[idx]) + 0.5
		bVdBody.addByte(0xD1); bVdBody.addByte(0x62); writeU30(bVdBody, 7); bVdBody.addByte(0x66); writeU30(bVdBody, 1); bVdBody.addByte(0x75);
		bVdBody.addByte(0x2F); writeU30(bVdBody, dHalf.asInt());
		bVdBody.addByte(0xA0); bVdBody.addByte(0x75); bVdBody.addByte(0x63); writeU30(bVdBody, 8);
		// vf[idx] = fx
		bVdBody.addByte(0xD1); bVdBody.addByte(0x62); writeU30(bVdBody, 7); bVdBody.addByte(0x62); writeU30(bVdBody, 8); bVdBody.addByte(0x61); writeU30(bVdBody, 1);
		// ix = int(vi[idx]) + 3
		bVdBody.addByte(0xD2); bVdBody.addByte(0x62); writeU30(bVdBody, 7); bVdBody.addByte(0x66); writeU30(bVdBody, 1); bVdBody.addByte(0x73);
		bVdBody.addByte(0x24); bVdBody.addByte(3); bVdBody.addByte(0xC5); bVdBody.addByte(0x63); writeU30(bVdBody, 9);
		// vi[idx] = ix
		bVdBody.addByte(0xD2); bVdBody.addByte(0x62); writeU30(bVdBody, 7); bVdBody.addByte(0x62); writeU30(bVdBody, 9); bVdBody.addByte(0x61); writeU30(bVdBody, 1);
		// vs[idx] = "vtag"
		bVdBody.addByte(0xD3); bVdBody.addByte(0x62); writeU30(bVdBody, 7); bVdBody.addByte(0x2C); writeU30(bVdBody, sTagV.asInt()); bVdBody.addByte(0x61); writeU30(bVdBody, 1);
		// sum = Number(sum + fx + Number(ix))
		bVdBody.addByte(0x62); writeU30(bVdBody, 5);
		bVdBody.addByte(0x62); writeU30(bVdBody, 8);
		bVdBody.addByte(0xA0); bVdBody.addByte(0x75);
		bVdBody.addByte(0x62); writeU30(bVdBody, 9); bVdBody.addByte(0x75);
		bVdBody.addByte(0xA0); bVdBody.addByte(0x75);
		bVdBody.addByte(0x63); writeU30(bVdBody, 5);
		bVdBody.addByte(0xC2); writeU30(bVdBody, 6); // inclocal_i 6
		var vdBodyBytes = bVdBody.getBytes();

		var bVdCond = new BytesBuffer();
		bVdCond.addByte(0x62); writeU30(bVdCond, 6);
		bVdCond.addByte(0x62); writeU30(bVdCond, 4);
		var vdCondBytes = bVdCond.getBytes();

		var bVd = new BytesBuffer();
		bVd.addByte(0xD0);
		bVd.addByte(0x30);
		bVd.addByte(0x2F); writeU30(bVd, dZero.asInt()); bVd.addByte(0x63); writeU30(bVd, 5); // sum = 0.0
		bVd.addByte(0x24); bVd.addByte(0); bVd.addByte(0x63); writeU30(bVd, 6); // i = 0
		bVd.addByte(0x10); writeS24(bVd, vdBodyBytes.length);
		bVd.addBytes(vdBodyBytes, 0, vdBodyBytes.length);
		bVd.addBytes(vdCondBytes, 0, vdCondBytes.length);
		bVd.addByte(0x15); writeS24(bVd, -(vdBodyBytes.length + vdCondBytes.length + 4));
		bVd.addByte(0x62); writeU30(bVd, 5);
		bVd.addByte(0x48);
		var mVecDyn = addMeth(bVd.getBytes(), [null, null, null, nInt], nNum, 11);

		// istype, astype and coerce with an immediate QName use a different
		// lowering path to the late-bound is/as instructions in iterateAndReflect.
		var nExactType = addQName("exactType");
		var typeCode = new BytesBuffer();
		typeCode.addByte(0xD1);
		typeCode.addByte(0x80); writeU30(typeCode, nSubHero.asInt());
		typeCode.addByte(0x86); writeU30(typeCode, nSubHero.asInt());
		typeCode.addByte(0xB2); writeU30(typeCode, nSubHero.asInt());
		typeCode.addByte(0x73);
		typeCode.addByte(0x48);
		var mExactType = addMeth(typeCode.getBytes(), [null], nInt, 2);

		var nIsArray = addQName("isRealArray");
		var arrayCode = new BytesBuffer();
		arrayCode.addByte(0xD1);
		arrayCode.addByte(0xB2); writeU30(arrayCode, nArr.asInt());
		arrayCode.addByte(0x73);
		arrayCode.addByte(0x48);
		var mIsArray = addMeth(arrayCode.getBytes(), [null], nInt, 2);

		var nSetTransform = addQName("setTransform");
		var transformCode = new BytesBuffer();
		for (name in ["x", "y", "alpha", "scaleX", "scaleY", "rotation"]) {
			transformCode.addByte(0xD1);
			transformCode.addByte(0xD2);
			transformCode.addByte(0x61); writeU30(transformCode, addQName(name).asInt());
		}
		transformCode.addByte(0xD2); transformCode.addByte(0x73); transformCode.addByte(0x48);
		var mSetTransform = addMeth(transformCode.getBytes(), [null, null], nInt, 3);

		// SubHero.<cinit>: staticCounter = 10;
		var bSubCinit = new BytesBuffer();
		bSubCinit.addByte(0xD0);
		bSubCinit.addByte(0x24); bSubCinit.addByte(10);
		bSubCinit.addByte(0x61); writeU30(bSubCinit, nStaticCounter.asInt());
		bSubCinit.addByte(0x47);
		var mSubCinit = addMeth(bSubCinit.getBytes(), [], null, 1);

		abc.classes.push({
			name: nSubHero,
			superclass: nBaseHero,
			interfaces: [],
			constructor: mSubIinit,
			fields: [
				{name: nBonus, slot: 1, kind: FVar(nInt, null, false), metadatas: null},
				{name: nPower, slot: 0, kind: FMethod(mSubGetPow, KGetter, false, true), metadatas: null},
				{name: nSuperCombo, slot: 0, kind: FMethod(mSupCombo, KNormal, false, false), metadatas: null},
				{name: nBigDyn, slot: 0, kind: FMethod(mBigDyn, KNormal, false, false), metadatas: null},
				{name: nIterAndOps, slot: 0, kind: FMethod(mIter, KNormal, false, false), metadatas: null},
				{name: nMopsAndTypes, slot: 0, kind: FMethod(mMops, KNormal, false, false), metadatas: null},
				{name: nSumRest, slot: 0, kind: FMethod(mSumRest, KNormal, false, false), metadatas: null},
				{name: nSumArgs, slot: 0, kind: FMethod(mSumArgs, KNormal, false, false), metadatas: null},
				{name: nMakeActClosure, slot: 0, kind: FMethod(mMakeAct, KNormal, false, false), metadatas: null},
				{name: nTryCatchRes, slot: 0, kind: FMethod(mTryCatch, KNormal, false, false), metadatas: null},
				{name: nDynBigObj, slot: 0, kind: FMethod(mDynBigObj, KNormal, false, false), metadatas: null},
				{name: nBigCall80, slot: 0, kind: FMethod(mBigCall80, KNormal, false, false), metadatas: null},
				{name: nPolyDynKey, slot: 0, kind: FMethod(mPolyDynKey, KNormal, false, false), metadatas: null},
				{name: nLoopBuildRec, slot: 0, kind: FMethod(mLoopBuildRec, KNormal, false, false), metadatas: null},
				{name: nModEdgeAudit, slot: 0, kind: FMethod(mModEdge, KNormal, false, false), metadatas: null},
				{name: nDictNativeBench, slot: 0, kind: FMethod(mDictNative, KNormal, false, false), metadatas: null},
				{name: nVecDynamicBench, slot: 0, kind: FMethod(mVecDyn, KNormal, false, false), metadatas: null},
				{name: nExactType, slot: 0, kind: FMethod(mExactType, KNormal, false, false), metadatas: null},
				{name: nIsArray, slot: 0, kind: FMethod(mIsArray, KNormal, false, false), metadatas: null},
				{name: nSetTransform, slot: 0, kind: FMethod(mSetTransform, KNormal, false, false), metadatas: null}
			],
			namespace: null,
			isSealed: true,
			isFinal: true,
			isInterface: false,
			statics: mSubCinit,
			staticFields: [
				{name: nStaticCounter, slot: 1, kind: FVar(nInt, null, false), metadatas: null},
				{name: nStaticHelper, slot: 0, kind: FMethod(mStHelp, KNormal, false, false), metadatas: null},
				{name: nStaticCompute, slot: 0, kind: FMethod(mStComp, KNormal, false, false), metadatas: null},
				{name: nStaticDeep, slot: 0, kind: FMethod(mStDeep, KNormal, false, false), metadatas: null}
			]
		});

		// Script 0 registers BaseHero and SubHero
		var bScript = new BytesBuffer();
		bScript.addByte(0xD0);
		bScript.addByte(0x30);
		bScript.addByte(0x64); // getglobalscope
		bScript.addByte(0x60); writeU30(bScript, nObject.asInt());
		bScript.addByte(0x30);
		bScript.addByte(0x60); writeU30(bScript, nObject.asInt());
		bScript.addByte(0x58); writeU30(bScript, 0); // newclass BaseHero
		bScript.addByte(0x1D);
		bScript.addByte(0x68); writeU30(bScript, nBaseHero.asInt());

		bScript.addByte(0x64); // getglobalscope
		bScript.addByte(0x60); writeU30(bScript, nObject.asInt());
		bScript.addByte(0x30);
		bScript.addByte(0x60); writeU30(bScript, nBaseHero.asInt());
		bScript.addByte(0x30);
		bScript.addByte(0x60); writeU30(bScript, nBaseHero.asInt());
		bScript.addByte(0x58); writeU30(bScript, 1); // newclass SubHero
		bScript.addByte(0x1D);
		bScript.addByte(0x1D);
		bScript.addByte(0x68); writeU30(bScript, nSubHero.asInt());
		bScript.addByte(0x47);
		var mScript = addMeth(bScript.getBytes(), [], null, 2);

		abc.inits.push({
			method: mScript,
			fields: [
				{name: nBaseHero, slot: 1, kind: FClass(new Index(0)), metadatas: null},
				{name: nSubHero, slot: 2, kind: FClass(new Index(1)), metadatas: null}
			]
		});

		return SwfAbcModule.fromAbcList([abc]);
	}

	static function makeEnv(mode:String):{
		vm:SwfAvm2Runtime,
		mod:SwfAbcModule,
		hero:SwfAvm2Object,
		subStatics:SwfAvm2Object,
		baseClassObj:Dynamic,
		domBa:SwfAvm2ByteArray
	} {
		SwfAbcToHlJit.enableMixedJit = (mode == "mixed");
		SwfMixedJit.enableRegions = (mode == "mixed");
		SwfAvm2Runtime.defaultJitEnabled = (mode != "off");

		var mod = buildModule();
		mod.prewarmAll(mode != "off");
		var vm = new SwfAvm2Runtime(null, mod);
		vm.instructionLimit = 50000000;
		vm.jitEnabled = (mode != "off");
		vm.initAllScripts();

		var domBa = new SwfAvm2ByteArray(vm, 1024);
		domBa.littleEndian = true;
		domBa.setLength(1024);
		vm.domainMemory = domBa;

		var subCls = mod.classesByName.get("SubHero");
		var baseClassObj = vm.resolveClassOrAsset("BaseHero");
		var subStatics = vm.ensureClassStatics(subCls);
		var hero = vm.instantiateClassInfo(subCls, [120, 15]);
		vm.pinHostObject(hero);
		return {
			vm: vm,
			mod: mod,
			hero: hero,
			subStatics: subStatics,
			baseClassObj: baseClassObj,
			domBa: domBa
		};
	}

	static function checkStaticGuards():Void {
		function fixture(vt:Int, isStatic:Bool):SwfAvm2Object {
			var cls = new AbcClassInfo(vt, 0, 0, "Guard", "Guard", null, [], false, false, -1, -1);
			return new SwfAvm2Object(null, null, null, "Guard", cls, isStatic);
		}
		var low = fixture(1, true);
		var high = fixture(4097, true);
		var inst = fixture(4097, false);
		var highInst = fixture(8192, false);
		check(low.icGuardKey > 0 && high.icGuardKey > 0 && low.icGuardKey != high.icGuardKey,
			"static guards preserve vtable IDs above 4095");
		check(high.icGuardKey != inst.icGuardKey, "static and instance keys differ with the same class ID");
		low.set("override", 10);
		high.set("override", 20);
		inst.set("override", 30);
		highInst.set("override", 40);
		check(highInst.icGuardKey == -1, "high vtable instance leaves record guard ranges free");
		check(low.shape == high.shape && high.shape == inst.shape, "fixtures use the same dynamic shape");
		check(low.icGuardKey == -1 && high.icGuardKey == -1 && inst.icGuardKey > 0,
			"shaped statics fall back to lookup without aliasing guarded instances");
	}

	public static function main():Void {
		Sys.println("================================================================================");
		Sys.println(" HWA AVM2 Whole-Method Native SLJIT Expansion (P0 + P1 + P2) Differential Audit");
		Sys.println("================================================================================");

		checkStaticGuards();
		var eOff = makeEnv("off");
		var eMix = makeEnv("mixed");

		// 0. Audit static compilation coverage: 100% of BaseHero & SubHero non-cinit methods MUST compile to Whole-Method SLJIT!
		var baseMj = eMix.mod.classesByName.get("BaseHero").mixedJitModule;
		var subMj = eMix.mod.classesByName.get("SubHero").mixedJitModule;
		check(baseMj != null && subMj != null, "BaseHero & SubHero mixedJitModules compiled");

		var subWholeNames:Array<String> = [];
		for (p in subMj.plans) {
			if (!(p.initializer && p.isStatic)) {
				check(p.wholeCompiled != null && p.wholeCompiled.bundlePtr != null,
					'SubHero.${p.method.name} (static=${p.isStatic}, init=${p.initializer}) compiled to Whole-Method Native SLJIT');
				subWholeNames.push(p.method.name);
			}
		}
		for (expectedName in [
			"<iinit>", "get power", "superCombo", "largeDynPast1100", "iterateAndReflect",
			"mopsConstructApply", "sumRest", "sumArgs", "makeActClosure", "tryCatchLiveLocals",
			"staticHelper", "staticCompute", "staticDeep", "dynAndBigObjLiteral",
			"bigCallVarargs", "polyDynamicKeyBench", "loopBuildDynRec", "modEdgeAudit", "dictNativeBench", "vecDynamicBench"
		]) {
			check(subWholeNames.contains(expectedName), 'Whole-Method SLJIT plan list contains $expectedName');
		}
		Sys.println('[PASS] Compile Audit: ${subWholeNames.length} SubHero methods (including <iinit>, static, ...rest, arguments, activation, try/catch, >1500-op) compiled to Native SLJIT!');

		// Verify <iinit> + CONSTRUCT_SUPER + override GET_SUPER already ran identically during instantiateClassInfo([120, 15])!
		checkEq(eMix.hero.get("baseHp"), eOff.hero.get("baseHp"), "<iinit> super(120, 20) baseHp");
		checkEq(eMix.hero.get("armor"), 20, "<iinit> super(120, 15+5) armor == 20");
		checkEq(eMix.hero.get("bonus"), 15, "<iinit> SubHero bonus == 15");
		checkEq(eMix.hero.get("power"), 155, "override get power() via GET_SUPER == 120 + 20 + 15");
		checkEq(eMix.hero.get("power"), eOff.hero.get("power"), "override get power() parity");
		inline function assertDiff(name:String, argsOff:Array<Dynamic>, argsMix:Array<Dynamic>, label:String):Dynamic {
			var g0Off = eOff.vm.totalInstructionsExecuted;
			var rOff = eOff.vm.invokeMethodIfPresent(eOff.hero, name, argsOff);
			var gasOff = eOff.vm.totalInstructionsExecuted - g0Off;

			var g0Mix = eMix.vm.totalInstructionsExecuted;
			var rMix = eMix.vm.invokeMethodIfPresent(eMix.hero, name, argsMix);
			var gasMix = eMix.vm.totalInstructionsExecuted - g0Mix;

			checkEq(rMix, rOff, '$label return value parity');
			checkEq(gasMix, gasOff, '$label exact gas/instruction count parity');
			return rMix;
		}


		checkEq(assertDiff("exactType", [eOff.hero], [eMix.hero], "exact reference cast"), 1, "subclass exact name");
		checkEq(assertDiff("exactType", [null], [null], "null reference cast"), 0, "null is not a SubHero");
		checkEq(assertDiff("isRealArray", [[]], [[]], "native Array"), 1, "real Array matches");
		var pretendOff = new SwfAvm2Object(eOff.vm, null, null, "Array");
		var pretendMix = new SwfAvm2Object(eMix.vm, null, null, "Array");
		checkEq(assertDiff("isRealArray", [pretendOff], [pretendMix], "reserved type name"), 0, "name alone cannot identify Array");
		function makeBitmap(vm:SwfAvm2Runtime) {
			var obj = new SwfAvm2Object(vm, null, null, "flash.display.Bitmap");
			SwfAvm2UiPeer.ensure(null, obj, PK_BITMAP);
			return obj;
		}
		var bmOff = makeBitmap(eOff.vm), bmMix = makeBitmap(eMix.vm);
		var values:Array<Dynamic> = [37, -1.25, Math.NaN, "42"];
		for (value in values) {
			var gen = bmMix.dirtyGen;
			assertDiff("setTransform", [bmOff, value], [bmMix, value], "Bitmap transform");
			check(bmMix.dirtyGen > gen && bmMix.uiPeer.uiTransformDirty, "Bitmap transform dirty state");
			for (name in ["x", "y", "alpha", "scaleX", "scaleY", "rotation"])
				checkEq(bmMix.get(name), bmOff.get(name), 'Bitmap $name $value');
		}
		var calls = 0;
		bmMix.setters.set("x",new SwfAvm2Function(eMix.vm,null,null,args -> { calls++; return null; }));
		bmMix.hasInstanceAccessors = true;
		eMix.vm.invokeMethodIfPresent(eMix.hero, "setTransform", [bmMix, 16]);
		check(calls == 1 && bmMix.get("x") == 42 && bmMix.get("y") == 16, "setter installed after numeric writes");

		// 1. P0: >1,500-op method with DYN_ADD, DYN_EQ, DYN_CMP past pc >= 1500
		var rBig1 = assertDiff("largeDynPast1100", [12, 30], [12, 30], "P0 >1500-op numeric DYN ops");
		checkEq(rBig1, "42|380|false|true", "P0 >1500-op numeric result");
		var rBig2 = assertDiff("largeDynPast1100", ["42", 42], ["42", 42], "P0 >1500-op string+int loose DYN_EQ");
		checkEq(rBig2, "4242|380|true|false", "P0 >1500-op string+int result");
		Sys.println('[PASS] P0 Large Method (>1,500 ops) & Uncapped siteIdx DYN_ADD / DYN_EQ / DYN_CMP: 100% value & gas parity!');

		// 2. P0: Static methods, static typed slots, and deep wDepth = 12 native re-entrancy!
		var stTraitComp = eMix.mod.classesByName.get("SubHero").staticMethods.get("staticCompute");
		var g0StOff = eOff.vm.totalInstructionsExecuted;
		var rStOff = eOff.vm.executeMethodInUnit(eOff.subStatics, stTraitComp.unitIndex, stTraitComp.methodIndex, [25]);
		var gasStOff = eOff.vm.totalInstructionsExecuted - g0StOff;

		var g0StMix = eMix.vm.totalInstructionsExecuted;
		var rStMix = eMix.vm.executeMethodInUnit(eMix.subStatics, stTraitComp.unitIndex, stTraitComp.methodIndex, [25]);
		var gasStMix = eMix.vm.totalInstructionsExecuted - g0StMix;
		checkEq(rStMix, rStOff, "P0 staticCompute -> staticHelper return parity");
		checkEq(gasStMix, gasStOff, "P0 staticCompute -> staticHelper exact gas parity");
		checkEq(eMix.subStatics.get("staticCounter"), 35, "P0 staticCounter incremented 10 -> 35");

		var stTraitDeep = eMix.mod.classesByName.get("SubHero").staticMethods.get("staticDeep");
		function makeHopFn(envVm:SwfAvm2Runtime, staticsObj:SwfAvm2Object):SwfAvm2Function {
			var fn:SwfAvm2Function = null;
			fn = new SwfAvm2Function(envVm, null, null, (callArgs:Array<Dynamic>) -> {
				return envVm.executeMethodInUnit(staticsObj, stTraitDeep.unitIndex, stTraitDeep.methodIndex, callArgs);
			});
			return fn;
		}
		var hopOff = makeHopFn(eOff.vm, eOff.subStatics);
		var hopMix = makeHopFn(eMix.vm, eMix.subStatics);
		var rDeepOff = eOff.vm.executeMethodInUnit(eOff.subStatics, stTraitDeep.unitIndex, stTraitDeep.methodIndex, [12, hopOff]);
		var rDeepMix = eMix.vm.executeMethodInUnit(eMix.subStatics, stTraitDeep.unitIndex, stTraitDeep.methodIndex, [12, hopMix]);
		checkEq(rDeepMix, rDeepOff, "P0 deep wDepth=12 re-entrant WholeJit stack parity");
		checkEq(rDeepMix, 78 + 35, "P0 deep wDepth=12 sum(1..12) + staticCounter == 113");
		// Warm staticCompute above before overriding its cached static callee.
		for (e in [eOff, eMix])
			e.subStatics.set("staticHelper", new SwfAvm2Function(e.vm, null, null, args -> 100 + Std.int(args[0])));
		for (e in [eOff, eMix]) {
			var result = e.vm.executeMethodInUnit(e.subStatics, stTraitComp.unitIndex, stTraitComp.methodIndex, [3]);
			checkEq(result, 303, "static method override invalidates the warm native call cache");
			e.subStatics.removeDynProp("staticHelper");
		}
		Sys.println('[PASS] P0 Static Methods, Static Slots & wDepth=12 Deep Re-Entrant Native Stack: 100% parity!');

		// 3. P1: HAS_NEXT2 / NEXT_NAME / NEXT_VALUE + OP_IN + DELETE_PROP + OP_IS + OP_AS + INSTANCE_OF
		function makeIterRecord():SwfAvm2Record {
			var r = new SwfAvm2Record();
			r.setShapePropUnboxed("keep", SwfAvm2Value.TAG_INT, 25.0, null);
			r.setShapePropUnboxed("drop", SwfAvm2Value.TAG_INT, 999.0, null);
			r.setShapePropUnboxed("extra", SwfAvm2Value.TAG_INT, 15.0, null);
			return r;
		}
		var recOff = makeIterRecord();
		var recMix = makeIterRecord();
		var rIter = assertDiff("iterateAndReflect", [[3, 7, 11], recOff], [[3, 7, 11], recMix], "P1 HAS_NEXT2 + reflection + DELETE_PROP");
		// sum([3,7,11])=21 + 100 (drop deleted) + (25+15)=40 + 1000 (is BaseHero) + 2000 (as Array == null) + 4000 (arr instanceof Array) = 7161
		checkEq(rIter, 7161, "P1 iterateAndReflect exact total == 7161");
		check(eMix.vm.getProperty(recMix, "keep") == 25 && !eMix.vm.hasProperty(recMix, "drop"), "P1 DELETE_PROP removed drop and kept keep");
		Sys.println('[PASS] P1 HAS_NEXT2 (for..in / for each), OP_IS, OP_AS, INSTANCE_OF, OP_IN & DELETE_PROP: 100% parity!');

		// 4. P1: MOPS (all 10 load/store ops) + APPLY_TYPE (Vector.<int>) + CONSTRUCT + GET_SLOT / SET_SLOT
		var rMops = assertDiff("mopsConstructApply", [eOff.baseClassObj, 33], [eMix.baseClassObj, 33], "P1 MOPS + APPLY_TYPE + CONSTRUCT + SLOT ops");
		// 0x7F (127) + 0x1234 (4660) + 1033 + 1.5 + 42.5 + (50 + 33) = 5947.0
		checkEq(rMops, 5947.0, "P1 mopsConstructApply exact sum == 5947.0");
		checkEq(eMix.domBa.data.getInt32(8), 1033, "P1 DomainMemory si32(8) == 1033");
		Sys.println('[PASS] P1 All 10 MOPS Ops, APPLY_TYPE (Vector.<int>), CONSTRUCT & GET_SLOT/SET_SLOT: 100% parity!');

		// 5. P2: SET_SUPER / GET_SUPER + Variadic `...rest` & `arguments`
		eOff.hero.set("power", 40);
		eMix.hero.set("power", 40);
		checkEq(eMix.hero.get("baseHp"), eOff.hero.get("baseHp"), "Inherited set power parity");
		var rSup = assertDiff("superCombo", [90], [90], "P2 SET_SUPER + GET_SUPER");
		// super.power = 90 -> baseHp = 180; super.power = 180 + 20 = 200; + bonus(15) = 215
		checkEq(rSup, 215, "P2 superCombo == 215");

		checkEq(assertDiff("sumRest", [3], [3], "P2 ...rest (0 extra args)"), 300, "sumRest(3) == 300");
		checkEq(assertDiff("sumRest", [4, 10, 20, 35], [4, 10, 20, 35], "P2 ...rest (3 extra args)"), 465, "sumRest(4, 10, 20, 35) == 465");
		checkEq(assertDiff("sumArgs", [], [], "P2 arguments (0 args, default a=5)"), 50, "sumArgs() == 50");
		checkEq(assertDiff("sumArgs", [7, 8, 9], [7, 8, 9], "P2 arguments (3 args)"), 73, "sumArgs(7,8,9) == 73");
		Sys.println('[PASS] P2 Multi-Level <iinit> CONSTRUCT_SUPER, GET_SUPER/SET_SUPER, ...rest & arguments: 100% parity!');

		// 6. P2: Inner Scopes (`NEW_ACTIVATION` + `PUSH_SCOPE` + `NEW_FUNCTION`)
		var clOff:SwfAvm2Function = cast eOff.vm.invokeMethodIfPresent(eOff.hero, "makeActClosure", [100]);
		var clMix:SwfAvm2Function = cast eMix.vm.invokeMethodIfPresent(eMix.hero, "makeActClosure", [100]);
		// Initial seedVal = 100 + bonus(15) = 115; cl(5) -> 115 + 5 + 15 = 135; cl(10) -> 135 + 10 + 15 = 160
		checkEq(clMix.call([5]), clOff.call([5]), "P2 activation closure call #1 parity");
		var cl2Mix = clMix.call([10]);
		checkEq(cl2Mix, 160, "P2 activation closure call #2 == 160");
		checkEq(cl2Mix, clOff.call([10]), "P2 activation closure call #2 parity");
		Sys.println('[PASS] P2 Inner Scopes (PUSH_SCOPE / POP_SCOPE / NEW_ACTIVATION / NEW_FUNCTION): 100% parity!');

		// 7. P2: Zero-Hot-Overhead `try / catch` Resumption (Normal hot path, Explicit THROW, Null TypeError #1009 + Live Local Preservation!)
		// Mode 0 (normal hot path): reg3 = 10 + 25 + 77 = 112 -> * 2 = 224
		checkEq(assertDiff("tryCatchLiveLocals", [0, 25], [0, 25], "P2 try/catch normal hot path"), 224, "try/catch mode 0 == 224");
		// Mode 1 (explicit THROW new Error("boom") -> caught by catch #1 Error!): live reg3 (10 + 30 + 77 = 117) + 9000 = 9117!
		var rCatchThrowOff = eOff.vm.invokeMethodIfPresent(eOff.hero, "tryCatchLiveLocals", [1, 30]);
		var rCatchThrowMix = eMix.vm.invokeMethodIfPresent(eMix.hero, "tryCatchLiveLocals", [1, 30]);
		checkEq(rCatchThrowMix, rCatchThrowOff, "P2 try/catch explicit THROW parity");
		checkEq(rCatchThrowMix, 9117, "P2 try/catch explicit THROW preserved mutated live local reg3 == 9117");
		// Mode 2 (null.length C trap #4 -> caught by catch #0 TypeError!): live reg3 (10 + 40 + 77 = 127) + 5000 = 5127!
		var rCatchNullOff = eOff.vm.invokeMethodIfPresent(eOff.hero, "tryCatchLiveLocals", [2, 40]);
		var rCatchNullMix = eMix.vm.invokeMethodIfPresent(eMix.hero, "tryCatchLiveLocals", [2, 40]);
		checkEq(rCatchNullMix, rCatchNullOff, "P2 try/catch C null-trap TypeError #1009 parity");
		checkEq(rCatchNullMix, 5127, "P2 try/catch C null-trap preserved mutated live local reg3 == 5127");
		Sys.println('[PASS] P2 Zero-Hot-Overhead try/catch OSR Resumption (THROW + Null Trap + Live Locals): 100% parity!');

		// 7b. Dynamic-key / ternary-merged-key / 22-field (>16) NEW_OBJECT & 32-element (>28) NEW_ARRAY
		// base=50, flag=true -> 50 + 60 + 7 + 1 + 16 + 22 + 31 + 32 = 219
		checkEq(assertDiff("dynAndBigObjLiteral", ["hitKey", true, 50], ["hitKey", true, 50], "Dynamic+Ternary+22-field NEW_OBJECT (true)"), 219, "dynAndBigObjLiteral true == 219");
		// base=50, flag=false -> 50 + 70 + 7 + 1 + 16 + 22 + 31 + 32 = 229
		checkEq(assertDiff("dynAndBigObjLiteral", ["altKey", false, 50], ["altKey", false, 50], "Dynamic+Ternary+22-field NEW_OBJECT (false)"), 229, "dynAndBigObjLiteral false == 229");
		Sys.println('[PASS] Dynamic-Key / Ternary-Merged / >16-Field NEW_OBJECT & >28-Element NEW_ARRAY: 100% value & gas parity!');

		// 7c. >64-Argument CALL_PROP_VOID (75 args) & CALL_PROPERTY (80 args) via SITE_CALL_VARARGS
		// seed=7 -> 7*100 + (79*80)/2 = 700 + 3160 = 3860
		checkEq(assertDiff("bigCallVarargs", [7], [7], ">64-Arg CALL_PROP_VOID (75) + CALL_PROPERTY (80)"), 3860, "bigCallVarargs(7) == 3860");
		Sys.println('[PASS] >64-Argument CALL_PROP_VOID (75 args) & CALL_PROPERTY (80 args) via SITE_CALL_VARARGS: 100% value & gas parity!');

		// 7d. Native C Polymorphic Dynamic String-Key Direct Lookup (`SwfAvm2Record` 13-key inline+ext+miss, `SwfAvm2Object` 12-key dynamic shape, `SwfAvm2Object` fixed slots, & `{}` loop transition)!
		var recKeys13:Array<Dynamic> = [for (i in 0...12) ('rk$i' : Dynamic)];
		recKeys13.push("rk_new_dyn"); // starts missing -> read undefined (0), then transitions shape to 13th slot!
		function makePolyRec12():SwfAvm2Record {
			var r = new SwfAvm2Record();
			for (i in 0...12)
				r.setShapePropUnboxed('rk$i', SwfAvm2Value.TAG_INT, (i + 1) * 10.0, null);
			return r;
		}
		var pRecOff = makePolyRec12();
		var pRecMix = makePolyRec12();
		var polyPlan = [for (p in subMj.plans) if (p.method.name == "polyDynamicKeyBench") p][0];
		var lbPlan = [for (p in subMj.plans) if (p.method.name == "loopBuildDynRec") p][0];

		assertDiff("polyDynamicKeyBench", [pRecOff, recKeys13, 500], [pRecMix, recKeys13, 500], "13-Key Polymorphic SwfAvm2Record (inline+ext+miss->transition)");
		check(pRecMix.canUseShapeFastPath(), "13-Key Polymorphic SwfAvm2Record preserved V8 hidden-class shape fast-path");
		for (k in recKeys13)
			checkEq(eMix.vm.getProperty(pRecMix, Std.string(k)), eOff.vm.getProperty(pRecOff, Std.string(k)), 'SwfAvm2Record post-mutate key=$k parity');

		var objKeys12:Array<Dynamic> = [for (i in 0...12) ('dk$i' : Dynamic)];
		function makePolyObj12(envVm:SwfAvm2Runtime):SwfAvm2Object {
			var o = envVm.instantiateClass(-1, []);
			for (i in 0...12)
				o.setDynPropUnboxed('dk$i', SwfAvm2Value.TAG_INT, (i + 3) * 5.0, null);
			return o;
		}
		var pObjOff = makePolyObj12(eOff.vm);
		var pObjMix = makePolyObj12(eMix.vm);
		assertDiff("polyDynamicKeyBench", [pObjOff, objKeys12, 500], [pObjMix, objKeys12, 500], "12-Key Polymorphic SwfAvm2Object dynamic shape");
		check(!pObjMix.hasMapProps && pObjMix.shape.propCount == 12, "12-Key Polymorphic SwfAvm2Object stayed on unboxed dynTags/dynNums shape");
		for (k in objKeys12)
			checkEq(pObjMix.get(Std.string(k)), pObjOff.get(Std.string(k)), 'SwfAvm2Object post-mutate key=$k parity');

		// Fixed-slot polymorphic bracket access on sealed SubHero (`baseHp`, `armor`, `bonus`)!
		var fixedSlotKeys:Array<Dynamic> = ["baseHp", "armor", "bonus"];
		var fHeroOff = eOff.vm.instantiateClassInfo(eOff.mod.classesByName.get("SubHero"), [120, 15]);
		var fHeroMix = eMix.vm.instantiateClassInfo(eMix.mod.classesByName.get("SubHero"), [120, 15]);
		var cbBeforeFixed = polyPlan.callbacks;
		assertDiff("polyDynamicKeyBench", [fHeroOff, fixedSlotKeys, 300], [fHeroMix, fixedSlotKeys, 300], "Sealed Class Fixed-Trait Slots via hero[randomKey]");
		checkEq(polyPlan.callbacks - cbBeforeFixed, 0, "Sealed Class Fixed-Trait Slots resolved with ZERO C->Haxe callbacks");

		// Loop-local `{}` dynamic table buildup via 1-step C shape transition cache!
		assertDiff("loopBuildDynRec", ["alpha", "beta", "gamma", 400], ["alpha", "beta", "gamma", 400], "Loop-local {} dynamic key buildup + missing probe");
		check(lbPlan.callbacks <= 3, 'Loop-local {} dynamic key buildup cached transitions in C (callbacks=${lbPlan.callbacks})');

		// Pseudo-geometry `{type: "Point", x: 3, y: 4}` & Object.prototype `hasOwnProperty` non-degradation checks
		var pseudoPt = new SwfAvm2Record();
		pseudoPt.setShapePropUnboxed("type", SwfAvm2Value.TAG_OBJ, 0.0, "Point");
		pseudoPt.setShapePropUnboxed("x", SwfAvm2Value.TAG_INT, 3.0, null);
		pseudoPt.setShapePropUnboxed("y", SwfAvm2Value.TAG_INT, 4.0, null);
		checkEq(eMix.vm.getProperty(pseudoPt, "length"), 5.0, 'Pseudo-geometry {type:"Point",x:3,y:4}["length"] == 5.0');
		check(pseudoPt.canUseShapeFastPath(), "Pseudo-geometry probe kept shape fast-path");
		var hasOwnFn:SwfAvm2Function = cast eMix.vm.getProperty(pRecMix, "hasOwnProperty");
		checkEq(hasOwnFn.call(["rk5"]), true, "SwfAvm2Record hasOwnProperty(rk5) == true");
		checkEq(hasOwnFn.call(["nonexistent"]), false, "SwfAvm2Record hasOwnProperty(nonexistent) == false");
		check(pRecMix.canUseShapeFastPath(), "SwfAvm2Record hasOwnProperty kept shape fast-path");

		// 7-Sample Median Polymorphic `tbl[randomKey]` Throughput Benchmark (3,334 loop iters = ~10,000 dynamic bracket ops each!)
		var polyTrait = eMix.mod.classesByName.get("SubHero").methods.get("polyDynamicKeyBench");
		var lbTrait = eMix.mod.classesByName.get("SubHero").methods.get("loopBuildDynRec");
		var bRecOff = makePolyRec12();
		var bRecMix = makePolyRec12();
		var bObjOff = makePolyObj12(eOff.vm);
		var bObjMix = makePolyObj12(eMix.vm);
		var recTapeSamples:Array<Float> = [];
		var recJitSamples:Array<Float> = [];
		var objTapeSamples:Array<Float> = [];
		var objJitSamples:Array<Float> = [];
		var fixTapeSamples:Array<Float> = [];
		var fixJitSamples:Array<Float> = [];
		var lbTapeSamples:Array<Float> = [];
		var lbJitSamples:Array<Float> = [];
		eOff.vm.executeMethodInUnit(eOff.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bRecOff, recKeys13, 13]);
		eMix.vm.executeMethodInUnit(eMix.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bRecMix, recKeys13, 13]);
		var cbBenchStart = polyPlan.callbacks;
		var fhBenchStart = polyPlan.fieldHits;
		for (_ in 0...7) {
			var t0 = Timer.stamp();
			eOff.vm.executeMethodInUnit(eOff.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bRecOff, recKeys13, 3334]);
			recTapeSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eMix.vm.executeMethodInUnit(eMix.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bRecMix, recKeys13, 3334]);
			recJitSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eOff.vm.executeMethodInUnit(eOff.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bObjOff, objKeys12, 3334]);
			objTapeSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eMix.vm.executeMethodInUnit(eMix.hero, polyTrait.unitIndex, polyTrait.methodIndex, [bObjMix, objKeys12, 3334]);
			objJitSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eOff.vm.executeMethodInUnit(eOff.hero, polyTrait.unitIndex, polyTrait.methodIndex, [fHeroOff, fixedSlotKeys, 3334]);
			fixTapeSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eMix.vm.executeMethodInUnit(eMix.hero, polyTrait.unitIndex, polyTrait.methodIndex, [fHeroMix, fixedSlotKeys, 3334]);
			fixJitSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eOff.vm.executeMethodInUnit(eOff.hero, lbTrait.unitIndex, lbTrait.methodIndex, ["alpha", "beta", "gamma", 2000]);
			lbTapeSamples.push((Timer.stamp() - t0) * 1000.0);

			t0 = Timer.stamp();
			eMix.vm.executeMethodInUnit(eMix.hero, lbTrait.unitIndex, lbTrait.methodIndex, ["alpha", "beta", "gamma", 2000]);
			lbJitSamples.push((Timer.stamp() - t0) * 1000.0);
		}
		var cbBenchDelta = polyPlan.callbacks - cbBenchStart;
		var fhBenchDelta = polyPlan.fieldHits - fhBenchStart;
		checkEq(cbBenchDelta, 0, "Zero C->Haxe boundary callbacks across 210,000 polymorphic tbl[randomKey] accesses");
		Sys.println('[PASS] Native C Polymorphic Dynamic String-Key Lookup (210k ops, callbacks=$cbBenchDelta, fieldHits=$fhBenchDelta):');
		Sys.println('  [Bench 10k Late Ops] SwfAvm2Record 13-Key (s0..s3 + ext*): jit=${Math.round(median(recJitSamples) * 1000) / 1000} ms  (tape=${Math.round(median(recTapeSamples) * 1000) / 1000} ms)');
		Sys.println('  [Bench 10k Late Ops] SwfAvm2Object 12-Key Dynamic Shape:   jit=${Math.round(median(objJitSamples) * 1000) / 1000} ms  (tape=${Math.round(median(objTapeSamples) * 1000) / 1000} ms)');
		Sys.println('  [Bench 10k Late Ops] SwfAvm2Object 3-Key Fixed Traits:     jit=${Math.round(median(fixJitSamples) * 1000) / 1000} ms  (tape=${Math.round(median(fixTapeSamples) * 1000) / 1000} ms)');
		Sys.println('  [Bench 12k Late Ops] Loop-Local {} 3-Key C Transition:     jit=${Math.round(median(lbJitSamples) * 1000) / 1000} ms  (tape=${Math.round(median(lbTapeSamples) * 1000) / 1000} ms)');

		// 7e. Integer OP_MOD (`ROP_MOD_I` + inline `ROP_MOD_F` + `helper_fmod`), `flash.utils.Dictionary` Native C Fast-Path, and Unboxed `Vector.<T>` Dynamic Indexing!
		// (a) OP_MOD edge cases: normal positive/negative, % 0 -> NaN / int 0, INT32_MIN % -1 -> -0.0 / int 0, -12 % 12 -> -0.0, -0.0 % 5.0 -> -0.0
		var modCases:Array<{a:Int, b:Int, nf:Float, mf:Float}> = [
			{a: 137, b: 12, nf: 7.5, mf: 2.0},
			{a: -13, b: 5, nf: -7.5, mf: 2.0},
			{a: -12, b: 12, nf: -0.0, mf: 5.0},
			{a: 42, b: 0, nf: 5.0, mf: 0.0},
			{a: -2147483648, b: -1, nf: -2147483648.0, mf: -1.0}
		];
		for (mc in modCases) {
			var g0O = eOff.vm.totalInstructionsExecuted;
			var arrO:Array<Dynamic> = cast eOff.vm.invokeMethodIfPresent(eOff.hero, "modEdgeAudit", [mc.a, mc.b, mc.nf, mc.mf]);
			var gDO = eOff.vm.totalInstructionsExecuted - g0O;
			var g0M = eMix.vm.totalInstructionsExecuted;
			var arrM:Array<Dynamic> = cast eMix.vm.invokeMethodIfPresent(eMix.hero, "modEdgeAudit", [mc.a, mc.b, mc.nf, mc.mf]);
			var gDM = eMix.vm.totalInstructionsExecuted - g0M;
			checkEq(gDM, gDO, 'modEdgeAudit(${mc.a}, ${mc.b}) exact gas parity');
			for (k in 0...4)
				checkEq(arrM[k], arrO[k], 'modEdgeAudit(${mc.a}, ${mc.b}) int slot[$k]');
			for (k in 4...6) {
				var fO:Float = cast arrO[k];
				var fM:Float = cast arrM[k];
				if (Math.isNaN(fO)) {
					check(Math.isNaN(fM), 'modEdgeAudit(${mc.a}, ${mc.b}) NaN parity slot[$k]');
				} else {
					checkEq(fM, fO, 'modEdgeAudit(${mc.a}, ${mc.b}) float value slot[$k]');
					if (fO == 0.0)
						checkEq(1.0 / fM, 1.0 / fO, 'modEdgeAudit(${mc.a}, ${mc.b}) signed zero (-0.0 vs +0.0) parity slot[$k]');
				}
			}
		}
		Sys.println('[PASS] Integer & IEEE-754 OP_MOD Fast-Path (-0.0, NaN on % 0, INT32_MIN % -1, const & dynamic divisors): 100% value & gas parity!');

		// (b) `flash.utils.Dictionary` native C fast-path across SwfAvm2Object, SwfAvm2Record, String (ASCII + CJK), and Int keys (callbacks == 0!)
		var dictPlan = [for (p in subMj.plans) if (p.method.name == "dictNativeBench") p][0];
		function makeObjKeyDict(env:{vm:SwfAvm2Runtime, mod:SwfAbcModule, hero:SwfAvm2Object, subStatics:SwfAvm2Object, baseClassObj:Dynamic, domBa:SwfAvm2ByteArray}):{d:SwfAvm2Dictionary, ks:Array<Dynamic>, miss:SwfAvm2Object} {
			var d = new SwfAvm2Dictionary(false);
			var ks:Array<Dynamic> = [];
			for (i in 0...8) {
				var ko = env.vm.instantiateByName("BaseHero", [i * 10, i]);
				ks.push(ko);
				d.set(ko, i * 11 + 3);
			}
			var miss = env.vm.instantiateByName("BaseHero", [999, 1]);
			return {d: d, ks: ks, miss: miss};
		}
		var okOff = makeObjKeyDict(eOff);
		var okMix = makeObjKeyDict(eMix);
		var okRef = makeObjKeyDict(eOff);
		checkEq(assertDiff("dictNativeBench", [okOff.d, okOff.ks, okOff.miss, 400], [okMix.d, okMix.ks, okMix.miss, 400], "Dictionary SwfAvm2Object keys"),
			assertDiff("dictNativeBench", [okOff.d, okOff.ks, okOff.miss, 0], [okMix.d, okMix.ks, okMix.miss, 0], "Dictionary 0-iter") + eOff.vm.invokeMethodIfPresent(eOff.hero, "dictNativeBench", [okRef.d, okRef.ks, okRef.miss, 400]),
			"Dictionary SwfAvm2Object keys deterministic sum");
		var cbDict0 = dictPlan.callbacks;
		eMix.vm.invokeMethodIfPresent(eMix.hero, "dictNativeBench", [okMix.d, okMix.ks, okMix.miss, 2000]);
		checkEq(dictPlan.callbacks - cbDict0, 0, "Dictionary SwfAvm2Object keys steady-state callbacks == 0");

		function makeRecAndMixDict():{d:SwfAvm2Dictionary, ks:Array<Dynamic>, miss:SwfAvm2Record} {
			var d = new SwfAvm2Dictionary(false);
			var ks:Array<Dynamic> = [];
			for (i in 0...4) {
				var rk = new SwfAvm2Record();
				rk.setShapePropUnboxed("id", SwfAvm2Value.TAG_INT, i * 1.0, null);
				ks.push(rk);
				d.set(rk, i * 5 + 1);
			}
			for (s in ["idle", "宿傩_流光", "afilido_dash", ""]) {
				ks.push(s);
				d.set(s, s.length * 7 + 2);
			}
			for (ik in [-42, 0, 17, 1024]) {
				ks.push(ik);
				d.set(ik, ik + 100);
			}
			return {d: d, ks: ks, miss: new SwfAvm2Record()};
		}
		var rmOff = makeRecAndMixDict();
		var rmMix = makeRecAndMixDict();
		assertDiff("dictNativeBench", [rmOff.d, rmOff.ks, rmOff.miss, 600], [rmMix.d, rmMix.ks, rmMix.miss, 600], "Dictionary mixed Record + CJK String + Int keys");
		var cbDict1 = dictPlan.callbacks;
		eMix.vm.invokeMethodIfPresent(eMix.hero, "dictNativeBench", [rmMix.d, rmMix.ks, rmMix.miss, 2000]);
		checkEq(dictPlan.callbacks - cbDict1, 0, "Dictionary mixed Record/String/Int keys steady-state callbacks == 0");
		eOff.vm.invokeMethodIfPresent(eOff.hero, "dictNativeBench", [rmOff.d, rmOff.ks, rmOff.miss, 2000]);
		for (i in 0...rmMix.ks.length)
			checkEq(rmMix.d.valueAt(i), rmOff.d.valueAt(i), 'Dictionary mixed key[$i] post-2600-op value parity');
		Sys.println('[PASS] Native C flash.utils.Dictionary Fast-Path (Object / Record / CJK String / Int keys, callbacks=0): 100% value & gas parity!');

		// (c) Unboxed `Vector.<Number>`, `Vector.<int>`, `Vector.<String>` dynamic indexing (`ROP_LATE_GET_IF/II` & `ROP_LATE_SET_IF/II`) + OOB RangeError parity!
		var vecPlan = [for (p in subMj.plans) if (p.method.name == "vecDynamicBench") p][0];
		function makeVecPack(rt:SwfAvm2Runtime):{vf:SwfAvm2Vector, vi:SwfAvm2Vector, vs:SwfAvm2Vector} {
			var vf = new SwfAvm2Vector(rt, "Number", 16, true);
			var vi = new SwfAvm2Vector(rt, "int", 16, true);
			var vs = new SwfAvm2Vector(rt, "String", 16, true);
			for (i in 0...16) {
				vf.setFloatAt(i, i * 1.25 - 3.0);
				vi.setIntAt(i, i * 10 - 50);
				vs.setAt(i, 'init_$i');
			}
			return {vf: vf, vi: vi, vs: vs};
		}
		var vpOff = makeVecPack(eOff.vm);
		var vpMix = makeVecPack(eMix.vm);
		assertDiff("vecDynamicBench", [vpOff.vf, vpOff.vi, vpOff.vs, 512], [vpMix.vf, vpMix.vi, vpMix.vs, 512], "Vector.<Number/int/String> unboxed dynamic indexing");
		var cbVec0 = vecPlan.callbacks;
		eMix.vm.invokeMethodIfPresent(eMix.hero, "vecDynamicBench", [vpMix.vf, vpMix.vi, vpMix.vs, 2048]);
		checkEq(vecPlan.callbacks - cbVec0, 0, "Vector.<Number/int/String> dynamic indexing callbacks == 0");
		eOff.vm.invokeMethodIfPresent(eOff.hero, "vecDynamicBench", [vpOff.vf, vpOff.vi, vpOff.vs, 2048]);
		for (i in 0...16) {
			checkEq(vpMix.vf.getFloatAt(i), vpOff.vf.getFloatAt(i), 'Vector.<Number>[$i] parity');
			checkEq(vpMix.vi.getIntAt(i), vpOff.vi.getIntAt(i), 'Vector.<int>[$i] parity');
			checkEq(vpMix.vs.getAt(i), "vtag", 'Vector.<String>[$i] == vtag');
		}
		// Out-of-bounds Vector.<Number> (length 4 < 16) must throw RangeError identically!
		var shortVfOff = new SwfAvm2Vector(eOff.vm, "Number", 4, true);
		var shortVfMix = new SwfAvm2Vector(eMix.vm, "Number", 4, true);
		var errOff0 = eOff.vm.errorCount;
		var errMix0 = eMix.vm.errorCount;
		eOff.vm.invokeMethodIfPresent(eOff.hero, "vecDynamicBench", [shortVfOff, vpOff.vi, vpOff.vs, 8]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "vecDynamicBench", [shortVfMix, vpMix.vi, vpMix.vs, 8]);
		checkEq(eOff.vm.errorCount - errOff0, 1, "Tape OOB Vector.<Number> recorded 1 RangeError");
		checkEq(eMix.vm.errorCount - errMix0, 1, "WholeJit OOB Vector.<Number> recorded 1 RangeError");
		checkEq(eMix.vm.lastError, eOff.vm.lastError, "Out-of-bounds Vector.<Number> dynamic read produced identical RangeError & bytecode offset");
		Sys.println('[PASS] Unboxed SLJIT Vector.<Number/int/String> Dynamic Indexing & OOB RangeError Parity (callbacks=0): 100% parity!');

		// 8. Whole-VM Snapshot Serialization, Speculative Mutation Across All New WholeJit Paths, Rollback & Deterministic Replay!
		eMix.vm.globalObject().set("savedCl", clMix);
		eMix.vm.globalObject().set("savedPolyRec", pRecMix);
		eMix.vm.globalObject().set("savedPolyObj", pObjMix);
		eMix.vm.globalObject().set("savedFastDict", rmMix.d);
		eMix.vm.globalObject().set("savedFastVecF", vpMix.vf);
		eMix.vm.globalObject().set("savedFastVecI", vpMix.vi);
		var preDictCjk = rmMix.d.get("宿傩_流光");
		var preVecF3 = vpMix.vf.getFloatAt(3);
		var preVecI5 = vpMix.vi.getIntAt(5);
		var preRecRk5 = eMix.vm.getProperty(pRecMix, "rk5");
		var preObjDk7 = pObjMix.get("dk7");
		var preClVal = clMix.call([1]); // mutates activation slot to 160 + 1 + 15 = 176
		checkEq(preClVal, 176, "Pre-snapshot closure state == 176");
		var snapSerialized = Serializer.run(eMix.vm.captureSnapshot());
		var preHp = eMix.hero.get("baseHp");
		var preCounter = eMix.subStatics.get("staticCounter");
		var preDom8 = eMix.vm.domainMemory.data.getInt32(8);

		// Speculatively mutate instance slots via SET_SUPER, static slots via staticCompute, DomainMemory via MOPS, activation via closure, and try/catch!
		eMix.vm.invokeMethodIfPresent(eMix.hero, "superCombo", [333]);
		eMix.vm.executeMethodInUnit(eMix.subStatics, stTraitComp.unitIndex, stTraitComp.methodIndex, [10]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "mopsConstructApply", [eMix.baseClassObj, 777]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "tryCatchLiveLocals", [2, 99]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "polyDynamicKeyBench", [pRecMix, recKeys13, 60]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "polyDynamicKeyBench", [pObjMix, objKeys12, 60]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "dictNativeBench", [rmMix.d, rmMix.ks, rmMix.miss, 80]);
		eMix.vm.invokeMethodIfPresent(eMix.hero, "vecDynamicBench", [vpMix.vf, vpMix.vi, vpMix.vs, 80]);
		clMix.call([500]);
		check(eMix.hero.get("baseHp") != preHp && eMix.subStatics.get("staticCounter") != preCounter && eMix.vm.domainMemory.data.getInt32(8) != preDom8,
			"Speculative WholeJit mutations dirtied instance, static, DomainMemory & activation state");

		// Restore serialized snapshot and verify 100% bit-exact rollback + replay!
		var restoredSnap:Avm2VmSnapshot = cast Unserializer.run(snapSerialized);
		eMix.vm.restoreSnapshot(restoredSnap);
		var restoredCl:SwfAvm2Function = cast eMix.vm.globalObject().get("savedCl");
		checkEq(eMix.hero.get("baseHp"), preHp, "Rollback restored instance baseHp");
		checkEq(eMix.subStatics.get("staticCounter"), preCounter, "Rollback restored staticCounter");
		checkEq(eMix.vm.domainMemory.data.getInt32(8), preDom8, "Rollback restored DomainMemory MOPS buffer");
		checkEq(restoredCl.call([4]), 176 + 4 + 15, "Rollback restored activation closure slot state");
		var restoredRec:SwfAvm2Record = cast eMix.vm.globalObject().get("savedPolyRec");
		var restoredObj:SwfAvm2Object = cast eMix.vm.globalObject().get("savedPolyObj");
		checkEq(eMix.vm.getProperty(restoredRec, "rk5"), preRecRk5, "Rollback restored C-mutated SwfAvm2Record ext slot rk5");
		checkEq(restoredObj.get("dk7"), preObjDk7, "Rollback restored C-mutated SwfAvm2Object dynamic shape slot dk7");
		var restoredDict:SwfAvm2Dictionary = cast eMix.vm.globalObject().get("savedFastDict");
		var restoredVecF:SwfAvm2Vector = cast eMix.vm.globalObject().get("savedFastVecF");
		var restoredVecI:SwfAvm2Vector = cast eMix.vm.globalObject().get("savedFastVecI");
		checkEq(restoredDict.get("宿傩_流光"), preDictCjk, "Rollback restored C-mutated SwfAvm2Dictionary CJK entry & open-addressing index");
		checkEq(restoredVecF.getFloatAt(3), preVecF3, "Rollback restored SLJIT-mutated Vector.<Number>[3]");
		checkEq(restoredVecI.getIntAt(5), preVecI5, "Rollback restored SLJIT-mutated Vector.<int>[5]");

		// Confirm every SubHero plan actually executed via Whole-Method SLJIT (`plan.entries > 0`)!
		for (p in subMj.plans) {
			if (!(p.initializer && p.isStatic)) {
				check(p.entries > 0, 'SubHero.${p.method.name} executed via Whole-Method Native SLJIT (entries=${p.entries})');
			}
		}

		Sys.println("================================================================================");
		Sys.println(' ALL $checks WHOLE-METHOD SLJIT EXPANSION & ROLLBACK ASSERTIONS PASSED!');
		Sys.println("================================================================================");
	}
}
