package;

import format.abc.Data;
import format.abc.OpWriter;
import format.abc.Writer;
import haxe.Timer;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.BytesOutput;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2GarbageCollector;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2PropertyOps;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.jit.SwfMixedJit;

/**
 * Adversarial Verification & Benchmark Suite for:
 *  - Tier 1: General-Purpose CFG Escape Analysis & Scalar Replacement (PEA, 3-level nesting, mutation, ToInt32 overflow, null trap)
 *  - Overlap Soundness: Self-overlapping sliding-window loop allocations (`prev = cur; cur = {x: i}`)
 *  - Tier 2: Rollback- & Incremental-GC-safe Frame-Scoped `SwfAvm2Record` Pool (`tbl[dynKey]` & branch-merged `cond ? {..} : {..}`)
 *  - Tier 3: Truly Escaping Heap Records under Incremental GC & Whole-VM Snapshot Rollback
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2RecordEscapePoolTest {
	static var checks:Int = 0;

	static function check(cond:Bool, label:String):Void {
		if (!cond)
			throw 'ESCAPE/POOL CHECK FAILED: $label';
		checks++;
	}

	static function checkEq(actual:Dynamic, expected:Dynamic, label:String):Void {
		if (actual != expected)
			throw 'ESCAPE/POOL ASSERT FAILED [$label]: expected=$expected, actual=$actual';
		checks++;
	}

	static function median(vals:Array<Float>):Float {
		var c = vals.copy();
		c.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return c[c.length >> 1];
	}

	static function buildModule():SwfAbcModule {
		var abc = new ABCData();
		abc.ints = [0, 1, 2, 3, 5, 7, 10, 15, 20, 31, 2000000000];
		abc.uints = [];
		abc.floats = [];
		abc.strings = [""];
		abc.namespaces = [NPublic(new Index(1))];
		abc.nssets = [[new Index(1)]];
		abc.names = [NMultiLate(new Index(1))]; // 1 = MultinameL
		abc.methodTypes = [];
		abc.metadatas = [];
		abc.classes = [];
		abc.inits = [];
		abc.functions = [];

		function addStr(s:String):Index<String> {
			var idx = abc.strings.indexOf(s);
			if (idx >= 0) return new Index(idx + 1);
			abc.strings.push(s);
			return new Index(abc.strings.length);
		}

		function addQName(local:String):IName {
			abc.names.push(NName(addStr(local), new Index(1)));
			return new Index(abc.names.length);
		}

		function compileOps(ops:Array<OpCode>):Bytes {
			var out = new BytesOutput();
			var ow = new OpWriter(out);
			for (o in ops) ow.write(o);
			return out.getBytes();
		}

		function addMeth(ops:Array<OpCode>, args:Array<IName>, ?ret:IName, nRegs:Int = 8):Index<MethodType> {
			abc.methodTypes.push({
				args: ([for (a in args) (a : Null<IName>)] : Array<Null<IName>>),
				ret: ret,
				extra: null
			});
			var idx = new Index<MethodType>(abc.methodTypes.length);
			abc.functions.push({
				type: idx,
				maxStack: 16,
				nRegs: nRegs,
				initScope: 0,
				maxScope: 4,
				code: compileOps(ops),
				trys: [],
				locals: []
			});
			return idx;
		}

		var nObj = addQName("Object");
		var nInt = addQName("int");
		var nStr = addQName("String");
		var nArr = addQName("Array");
		var nProbe = addQName("EscapePoolProbe");

		var sX = addStr("x");
		var sY = addStr("y");
		var sZ = addStr("z");
		var sMid = addStr("mid");
		var sLeaf = addStr("leaf");
		var sTag = addStr("tag");
		var sA = addStr("a");
		var sB = addStr("b");
		var sC = addStr("c");
		var sW = addStr("w");
		var sSub = addStr("sub");
		var sV = addStr("v");

		var qX = addQName("x");
		var qY = addQName("y");
		var qZ = addQName("z");
		var qMid = addQName("mid");
		var qLeaf = addQName("leaf");
		var qTag = addQName("tag");
		var qLen = addQName("length");
		var qW = addQName("w");
		var qSub = addQName("sub");
		var qV = addQName("v");
		var qLate:IName = new Index(1);

		var mTier1Name = addQName("tier1DeepNestedAndOverflow");
		var mOverlapName = addQName("overlapSlidingWindow");
		var mTier2DynName = addQName("tier2DynamicKeyedPool");
		var mTier2PhiName = addQName("tier2BranchMergedPool");
		var mTier3EscName = addQName("tier3EscapingRing");
		var mLexBranchName = addQName("lexCastAcrossBranchAndZeroArg");
		var nNum = addQName("Number");
		var sNumLit = addStr("3.25");
		var sFallback = addStr("fallback");

		// Helper to measure exact byte jump deltas via OpWriter
		function byteLen(ops:Array<OpCode>):Int {
			return compileOps(ops).length;
		}

		// 1. tier1DeepNestedAndOverflow(n:int, key:String):int
		// reg1=n, reg2=key, reg3=acc, reg4=i, reg5=rec
		var t1Body:Array<OpCode> = [
			// rec = {x: i, mid: {y: i + 2, leaf: {z: 2000000000}}, tag: key}
			OString(sX), OReg(4),
			OString(sMid),
				OString(sY), OReg(4), OSmallInt(2), OOp(OpIAdd),
				OString(sLeaf),
					OString(sZ), OIntRef(new Index(11)), // 2000000000
				OObject(1),
			OObject(2),
			OString(sTag), OReg(2),
			OObject(3),
			OAsObject, OSetReg(5),
			// rec.x = rec.x + 3
			OReg(5), OReg(5), OGetProp(qX), OSmallInt(3), OOp(OpAdd), OSetProp(qX),
			// acc = acc + int(rec.mid.leaf.z + rec.mid.leaf.z + rec.x + rec.mid.y + rec.tag.length)
			OReg(3),
			OReg(5), OGetProp(qMid), OGetProp(qLeaf), OGetProp(qZ),
			OReg(5), OGetProp(qMid), OGetProp(qLeaf), OGetProp(qZ), OOp(OpAdd),
			OReg(5), OGetProp(qX), OOp(OpAdd),
			OReg(5), OGetProp(qMid), OGetProp(qY), OOp(OpAdd),
			OReg(5), OGetProp(qTag), OGetProp(qLen), OOp(OpAdd),
			OToInt,
			OOp(OpIAdd), OSetReg(3),
			OIncrIReg(4)
		];
		var t1Cond:Array<OpCode> = [OReg(4), OReg(1)];
		var t1BodyBytes = byteLen(t1Body);
		var t1CondBytes = byteLen(t1Cond);
		var mTier1 = addMeth([
			OSmallInt(0), OSetReg(3),
			OSmallInt(0), OSetReg(4),
			OJump(JAlways, t1BodyBytes)
		].concat(t1Body).concat(t1Cond).concat([
			OJump(JLt, -(t1BodyBytes + t1CondBytes + 4)),
			OReg(3), ORet
		]), [nInt, nStr], nInt, 6);

		// 2. overlapSlidingWindow(n:int):int
		// reg1=n, reg2=sum, reg3=i, reg4=prev, reg5=cur
		var ovBody:Array<OpCode> = [
			OString(sX), OReg(3), OObject(1), OAsObject, OSetReg(5),
			OReg(2),
			OReg(4), OGetProp(qX), OToInt, OSmallInt(3), OOp(OpIMul),
			OReg(5), OGetProp(qX), OToInt, OOp(OpIAdd),
			OOp(OpIAdd), OSetReg(2),
			OReg(5), OSetReg(4),
			OIncrIReg(3)
		];
		var ovCond:Array<OpCode> = [OReg(3), OReg(1)];
		var ovBodyBytes = byteLen(ovBody);
		var ovCondBytes = byteLen(ovCond);
		var mOverlap = addMeth([
			OSmallInt(0), OSetReg(2),
			OSmallInt(0), OSetReg(3),
			OString(sX), OSmallInt(7), OObject(1), OAsObject, OSetReg(4),
			OJump(JAlways, ovBodyBytes)
		].concat(ovBody).concat(ovCond).concat([
			OJump(JLt, -(ovBodyBytes + ovCondBytes + 4)),
			OReg(2), ORet
		]), [nInt], nInt, 6);

		// 3. tier2DynamicKeyedPool(n:int, dynKey:String):int
		// reg1=n, reg2=dynKey, reg3=sum, reg4=i, reg5=tbl
		var t2dBody:Array<OpCode> = [
			OString(sA), OReg(4),
			OString(sB), OReg(4), OSmallInt(5), OOp(OpIAdd),
			OString(sC), OReg(4), OSmallInt(2), OOp(OpIMul),
			OObject(3), OAsObject, OSetReg(5),
			OReg(3),
			OReg(5), OReg(2), OGetProp(qLate), OToInt,
			OOp(OpIAdd), OSetReg(3),
			OIncrIReg(4)
		];
		var t2dCond:Array<OpCode> = [OReg(4), OReg(1)];
		var t2dBodyBytes = byteLen(t2dBody);
		var t2dCondBytes = byteLen(t2dCond);
		var mTier2Dyn = addMeth([
			OSmallInt(0), OSetReg(3),
			OSmallInt(0), OSetReg(4),
			OJump(JAlways, t2dBodyBytes)
		].concat(t2dBody).concat(t2dCond).concat([
			OJump(JLt, -(t2dBodyBytes + t2dCondBytes + 4)),
			OReg(3), ORet
		]), [nInt, nStr], nInt, 6);

		// 4. tier2BranchMergedPool(n:int):int
		// reg1=n, reg2=sum, reg3=i, reg4=rec
		var brTrue:Array<OpCode> = [
			OString(sX), OReg(3), OString(sW), OSmallInt(10), OObject(2), OAsObject, OSetReg(4)
		];
		var brFalse:Array<OpCode> = [
			OString(sX), OReg(3), OSmallInt(3), OOp(OpIAdd), OString(sW), OSmallInt(20), OObject(2), OAsObject, OSetReg(4)
		];
		var brTruePlusJmp = brTrue.concat([OJump(JAlways, byteLen(brFalse))]);
		var t2pBody:Array<OpCode> = [
			OReg(3), OSmallInt(1), OOp(OpAnd), OSmallInt(0),
			OJump(JNeq, byteLen(brTruePlusJmp))
		].concat(brTruePlusJmp).concat(brFalse).concat([
			OReg(2),
			OReg(4), OGetProp(qX), OReg(4), OGetProp(qW), OOp(OpAdd), OToInt,
			OOp(OpIAdd), OSetReg(2),
			OIncrIReg(3)
		]);
		var t2pCond:Array<OpCode> = [OReg(3), OReg(1)];
		var t2pBodyBytes = byteLen(t2pBody);
		var t2pCondBytes = byteLen(t2pCond);
		var mTier2Phi = addMeth([
			OSmallInt(0), OSetReg(2),
			OSmallInt(0), OSetReg(3),
			OJump(JAlways, t2pBodyBytes)
		].concat(t2pBody).concat(t2pCond).concat([
			OJump(JLt, -(t2pBodyBytes + t2pCondBytes + 4)),
			OReg(2), ORet
		]), [nInt], nInt, 5);

		// 5. tier3EscapingRing(n:int, ring:Array):int
		// reg1=n, reg2=ring, reg3=sum, reg4=i, reg5=idx, reg6=rec
		var t3Body:Array<OpCode> = [
			OReg(4), OSmallInt(31), OOp(OpAnd), OSetReg(5),
			OString(sX), OReg(4),
			OString(sSub), OString(sV), OReg(4), OSmallInt(15), OOp(OpXor), OObject(1),
			OObject(2), OAsObject, OSetReg(6),
			OReg(2), OReg(5), OReg(6), OSetProp(qLate),
			OReg(3),
			OReg(2), OReg(5), OGetProp(qLate), OGetProp(qSub), OGetProp(qV), OToInt,
			OOp(OpIAdd), OSetReg(3),
			OIncrIReg(4)
		];
		var t3Cond:Array<OpCode> = [OReg(4), OReg(1)];
		var t3BodyBytes = byteLen(t3Body);
		var t3CondBytes = byteLen(t3Cond);
		var mTier3Esc = addMeth([
			OSmallInt(0), OSetReg(3),
			OSmallInt(0), OSetReg(4),
			OJump(JAlways, t3BodyBytes)
		].concat(t3Body).concat(t3Cond).concat([
			OJump(JLt, -(t3BodyBytes + t3CondBytes + 4)),
			OReg(3), ORet
		]), [nInt, nObj], nInt, 7);

		// 6. lexCastAcrossBranchAndZeroArg(x:Object):Number
		// Covers GreenSock SimpleTimeline.insert `Number(time || 0)` + `Number()` + `String(x || "fallback")` + `(findpropstrict(Number), getprop(Number))(2)`
		var fbNum:Array<OpCode> = [OPop, OString(sNumLit)];
		var fbStr:Array<OpCode> = [OPop, OString(sFallback)];
		var mLexBranch = addMeth([
			OThis, OScope,
			OFindPropStrict(nNum),
			OReg(1), ODup, OToBool,
			OJump(JTrue, byteLen(fbNum))
		].concat(fbNum).concat([
			OCallProperty(nNum, 1),
			OFindPropStrict(nNum),
			OCallProperty(nNum, 0),
			OOp(OpAdd),
			OFindPropStrict(nStr),
			OReg(1), ODup, OToBool,
			OJump(JTrue, byteLen(fbStr))
		]).concat(fbStr).concat([
			OCallProperty(nStr, 1),
			OGetProp(qLen),
			OOp(OpAdd),
			OFindPropStrict(nNum),
			OGetProp(nNum),
			OThis,
			OSmallInt(2),
			OCallStack(1),
			OOp(OpAdd),
			ORet
		]), [nObj], nNum, 3);

		var mIinit = addMeth([OThis, OScope, OThis, OConstructSuper(0), ORetVoid], [], null, 1);
		var mCinit = addMeth([ORetVoid], [], null, 1);

		abc.classes.push({
			name: nProbe,
			superclass: nObj,
			interfaces: [],
			constructor: mIinit,
			fields: [
				{name: mTier1Name, slot: 0, kind: FMethod(mTier1, KNormal, false, false), metadatas: null},
				{name: mOverlapName, slot: 0, kind: FMethod(mOverlap, KNormal, false, false), metadatas: null},
				{name: mTier2DynName, slot: 0, kind: FMethod(mTier2Dyn, KNormal, false, false), metadatas: null},
				{name: mTier2PhiName, slot: 0, kind: FMethod(mTier2Phi, KNormal, false, false), metadatas: null},
				{name: mTier3EscName, slot: 0, kind: FMethod(mTier3Esc, KNormal, false, false), metadatas: null},
				{name: mLexBranchName, slot: 0, kind: FMethod(mLexBranch, KNormal, false, false), metadatas: null}
			],
			namespace: null,
			isSealed: true,
			isFinal: true,
			isInterface: false,
			statics: mCinit,
			staticFields: []
		});

		var mScript = addMeth([
			OThis, OScope,
			OGetGlobalScope,
			OGetLex(nObj), OScope,
			OGetLex(nObj), OClassDef(new Index(0)),
			OPopScope,
			OInitProp(nProbe),
			ORetVoid
		], [], null, 1);
		abc.inits.push({
			method: mScript,
			fields: [{name: nProbe, slot: 1, kind: FClass(new Index(0)), metadatas: null}]
		});

		return SwfAbcModule.fromAbcList([abc]);
	}

	static function makeVm(mode:String):{vm:SwfAvm2Runtime, probe:SwfAvm2Object} {
		SwfAbcToHlJit.enableMixedJit = (mode == "mixed");
		SwfMixedJit.enableRegions = (mode == "mixed");
		SwfAvm2Runtime.defaultBattleJitEnabled = (mode != "off");
		var mod = buildModule();
		mod.prewarmAll(mode != "off");
		var vm = new SwfAvm2Runtime(null, mod);
		vm.instructionLimit = 50000000;
		vm.jitEnabled = (mode != "off");
		vm.initAllScripts();
		var probe = vm.instantiateByName("EscapePoolProbe");
		vm.pinHostObject(probe);
		return {vm: vm, probe: probe};
	}

	public static function main():Void {
		Sys.println("================================================================================");
		Sys.println(" Here_We_Are Record Escape Analysis (PEA) + Scoped Pool + Rollback/GC Audit");
		Sys.println("================================================================================");
		var sOff = makeVm("off");
		var sMix = makeVm("mixed");
		var mj = sMix.probe.classInfo.mixedJitModule;
		check(mj != null && mj.plans.length >= 5, "Whole-method SLJIT compiled all 5 probe methods");
		for (p in mj.plans) {
			if (p.method.name == "tier1DeepNestedAndOverflow") {
				check(p.wholeCompiled != null && p.wholeCompiled.directFieldReads >= 9, "Tier1 PEA scalar-replaced all nested field reads");
			}
		}

		inline function callBoth(name:String, argsOff:Array<Dynamic>, argsMix:Array<Dynamic>, label:String):Dynamic {
			// Warm mixed lazy compilation (3 calls)
			for (_ in 0...3) sMix.vm.invokeMethodIfPresent(sMix.probe, name, argsMix);
			var g0Off = sOff.vm.totalInstructionsExecuted;
			var rOff = sOff.vm.invokeMethodIfPresent(sOff.probe, name, argsOff);
			var opsOff = sOff.vm.totalInstructionsExecuted - g0Off;

			var g0Mix = sMix.vm.totalInstructionsExecuted;
			var rMix = sMix.vm.invokeMethodIfPresent(sMix.probe, name, argsMix);
			var opsMix = sMix.vm.totalInstructionsExecuted - g0Mix;

			checkEq(rMix, rOff, '$label return value parity');
			checkEq(opsMix, opsOff, '$label exact instruction/gas parity');
			return rMix;
		}

		// 1. Tier 1 Deep Nested + Property Mutation + Signed 32-Bit ToInt32 Overflow + Null Trap Parity
		callBoth("tier1DeepNestedAndOverflow", [1000, "hello"], [1000, "hello"], "Tier1 3-level nested + overflow");
		var errCntOff0 = sOff.vm.errors.length;
		var errCntMix0 = sMix.vm.errors.length;
		sOff.vm.invokeMethodIfPresent(sOff.probe, "tier1DeepNestedAndOverflow", [5, null]);
		sMix.vm.invokeMethodIfPresent(sMix.probe, "tier1DeepNestedAndOverflow", [5, null]);
		checkEq(sOff.vm.errors.length, errCntOff0 + 1, "Tier1 off logged null TypeError");
		checkEq(sMix.vm.errors.length, errCntMix0 + 1, "Tier1 mixed logged null TypeError");
		var nullErrOff = sOff.vm.errors[sOff.vm.errors.length - 1];
		var nullErrMix = sMix.vm.errors[sMix.vm.errors.length - 1];
		check(nullErrMix.indexOf("TypeError") >= 0, 'Tier1 null String.length TypeError message ($nullErrMix)');
		checkEq(nullErrMix, nullErrOff, "Tier1 null String.length exact offset & stack-trace parity");
		Sys.println("[PASS] Tier 1 (3-Level Nested PEA + Field Write + ToInt32 Overflow + Null Trap): 100% parity!");

		// 2. Self-Overlapping Sliding Window Loop Soundness (`prev` & `cur` from same NEW_REC site alive together!)
		var ovRes = callBoth("overlapSlidingWindow", [2500], [2500], "Self-overlapping sliding-window loop");
		Sys.println('[PASS] Overlap Soundness (prev & cur coexisting in loop, sum=${Std.string(ovRes)}): 100% parity!');

		// 3. Tier 2 Frame-Scoped Pool (`tbl[dynKey]` dynamic keyed lookup & `cond ? {..} : {..}` phi-merge) + Incremental GC Scrub
		for (k in ["a", "b", "c", "missing"])
			callBoth("tier2DynamicKeyedPool", [1000, k], [1000, k], 'Tier2 dynamic key=$k');
		callBoth("tier2BranchMergedPool", [2000], [2000], "Tier2 branch-merged phi records");
		SwfAvm2GarbageCollector.collect(sMix.vm);
		callBoth("tier2DynamicKeyedPool", [500, "c"], [500, "c"], "Tier2 post-GC reuse");
		Sys.println("[PASS] Tier 2 (Frame-Scoped Record Pool on dynamic keys + phi-merge + Incremental GC scrub): 100% parity!");

		// 4. Tier 3 Truly Escaping Ring Buffer + Mid-Run Whole-VM Rollback + Incremental GC
		var ringOff:Array<Dynamic> = [];
		var ringMix:Array<Dynamic> = [];
		var holderOff = sOff.vm.instantiateClass(-1, []);
		var holderMix = sMix.vm.instantiateClass(-1, []);
		sOff.vm.pinHostObject(holderOff);
		sMix.vm.pinHostObject(holderMix);
		holderOff.set("ring", ringOff);
		holderMix.set("ring", ringMix);

		callBoth("tier3EscapingRing", [300, ringOff], [300, ringMix], "Tier3 pre-snapshot escaping ring");
		var snapOff = sOff.vm.captureSnapshot();
		var snapMix = sMix.vm.captureSnapshot();

		// Divergent mutations + GC cycle!
		sOff.vm.invokeMethodIfPresent(sOff.probe, "tier3EscapingRing", [777, ringOff]);
		sMix.vm.invokeMethodIfPresent(sMix.probe, "tier3EscapingRing", [777, ringMix]);
		SwfAvm2PropertyOps.setProperty(sMix.vm, ringMix[0], "x", -99999);
		SwfAvm2GarbageCollector.collect(sMix.vm);

		// Roll back both VMs and verify ring contents & post-rollback replay match bit-for-bit!
		sOff.vm.restoreSnapshot(snapOff);
		sMix.vm.restoreSnapshot(snapMix);
		var resRingOff:Array<Dynamic> = cast holderOff.get("ring");
		var resRingMix:Array<Dynamic> = cast holderMix.get("ring");
		checkEq(resRingMix.length, 32, "Restored ring length");
		for (ri in 0...32) {
			var ro:SwfAvm2Record = cast resRingOff[ri];
			var rm:SwfAvm2Record = cast resRingMix[ri];
			check(rm.canUseShapeFastPath(), 'Restored ring[$ri] kept shape fast-path');
			checkEq(SwfAvm2PropertyOps.getProperty(sMix.vm, rm, "x"), SwfAvm2PropertyOps.getProperty(sOff.vm, ro, "x"), 'Restored ring[$ri].x');
			checkEq(SwfAvm2PropertyOps.getProperty(sMix.vm, SwfAvm2PropertyOps.getProperty(sMix.vm, rm, "sub"), "v"),
				SwfAvm2PropertyOps.getProperty(sOff.vm, SwfAvm2PropertyOps.getProperty(sOff.vm, ro, "sub"), "v"), 'Restored ring[$ri].sub.v');
		}
		callBoth("tier3EscapingRing", [600, resRingOff], [600, resRingMix], "Tier3 post-rollback replay");
		Sys.println("[PASS] Tier 3 (Escaping Heap Records + Incremental GC + Whole-VM Rollback): 100% parity!");

		// 4b. Cross-Branch FIND_PROP (`Number(time || "3.25")`, `Number()`, `String(x || "fallback")`, `findpropstrict+getprop`)
		callBoth("lexCastAcrossBranchAndZeroArg", [null], [null], "FIND_PROP Number(time || 3.25) null-branch");
		callBoth("lexCastAcrossBranchAndZeroArg", ["12.5"], ["12.5"], "FIND_PROP Number(time || 3.25) truthy-branch");
		Sys.println("[PASS] Cross-Branch FIND_PROP & Global Casts (GreenSock SimpleTimeline / TweenLite pattern): 100% parity!");

		// 5. 7-Sample Release Throughput Benchmarks (n = 10,000 iterations each)
		var t1Samples:Array<Float> = [];
		var t2PhiSamples:Array<Float> = [];
		var t2DynSamples:Array<Float> = [];
		var t3EscSamples:Array<Float> = [];
		var benchRing:Array<Dynamic> = [];
		var errBeforeBench = sMix.vm.errors.length;
		var tOff0 = Timer.stamp();
		var exp1 = sOff.vm.invokeMethodIfPresent(sOff.probe, "tier1DeepNestedAndOverflow", [10000, "data"]);
		var off1Ms = (Timer.stamp() - tOff0) * 1000.0;
		tOff0 = Timer.stamp();
		var exp2p = sOff.vm.invokeMethodIfPresent(sOff.probe, "tier2BranchMergedPool", [10000]);
		var off2pMs = (Timer.stamp() - tOff0) * 1000.0;
		tOff0 = Timer.stamp();
		var exp2d = sOff.vm.invokeMethodIfPresent(sOff.probe, "tier2DynamicKeyedPool", [10000, "b"]);
		var off2dMs = (Timer.stamp() - tOff0) * 1000.0;
		tOff0 = Timer.stamp();
		var exp3 = sOff.vm.invokeMethodIfPresent(sOff.probe, "tier3EscapingRing", [10000, []]);
		var off3Ms = (Timer.stamp() - tOff0) * 1000.0;
		var mt1 = sMix.probe.classInfo.methods.get("tier1DeepNestedAndOverflow");
		var mt2p = sMix.probe.classInfo.methods.get("tier2BranchMergedPool");
		var mt2d = sMix.probe.classInfo.methods.get("tier2DynamicKeyedPool");
		var mt3 = sMix.probe.classInfo.methods.get("tier3EscapingRing");
		for (_ in 0...7) {
			var t0 = Timer.stamp();
			var r1 = sMix.vm.executeMethodInUnit(sMix.probe, mt1.unitIndex, mt1.methodIndex, [10000, "data"]);
			t1Samples.push((Timer.stamp() - t0) * 1000.0);
			checkEq(r1, exp1, "Bench 10k Tier1 checksum");

			t0 = Timer.stamp();
			var r2p = sMix.vm.executeMethodInUnit(sMix.probe, mt2p.unitIndex, mt2p.methodIndex, [10000]);
			t2PhiSamples.push((Timer.stamp() - t0) * 1000.0);
			checkEq(r2p, exp2p, "Bench 10k Tier2 Phi checksum");

			t0 = Timer.stamp();
			var r2d = sMix.vm.executeMethodInUnit(sMix.probe, mt2d.unitIndex, mt2d.methodIndex, [10000, "b"]);
			t2DynSamples.push((Timer.stamp() - t0) * 1000.0);
			checkEq(r2d, exp2d, "Bench 10k Tier2 Dyn checksum");

			t0 = Timer.stamp();
			var r3 = sMix.vm.executeMethodInUnit(sMix.probe, mt3.unitIndex, mt3.methodIndex, [10000, benchRing]);
			t3EscSamples.push((Timer.stamp() - t0) * 1000.0);
			checkEq(r3, exp3, "Bench 10k Tier3 Escaping checksum");
		}
		checkEq(sMix.vm.errors.length, errBeforeBench, "Zero runtime/gas errors during 10k bench");
		#if avm2_jit_stats
		if (mj != null) for (p in mj.plans) Sys.println("  STATS " + p.method.name + " entries=" + p.entries + " callbacks=" + p.callbacks + " fieldHits=" + p.fieldHits);
		#end
		Sys.println('[Bench 10k iters] Tier1 (3-Rec Nested PEA):     jit=${Math.round(median(t1Samples) * 1000) / 1000} ms  (tape=${Math.round(off1Ms * 1000) / 1000} ms)');
		Sys.println('[Bench 10k iters] Tier2 (Scoped Pool Phi-IC):   jit=${Math.round(median(t2PhiSamples) * 1000) / 1000} ms  (tape=${Math.round(off2pMs * 1000) / 1000} ms)');
		Sys.println('[Bench 10k iters] Tier2 (Scoped Pool tbl[key]): jit=${Math.round(median(t2DynSamples) * 1000) / 1000} ms  (tape=${Math.round(off2dMs * 1000) / 1000} ms)');
		Sys.println('[Bench 10k iters] Tier3 (20k Escaping Heap):    jit=${Math.round(median(t3EscSamples) * 1000) / 1000} ms  (tape=${Math.round(off3Ms * 1000) / 1000} ms)');
		Sys.println('================================================================================');
		Sys.println(' ALL $checks ESCAPE ANALYSIS, SCOPED POOL, GC & ROLLBACK CHECKS PASSED!');
		Sys.println('================================================================================');
	}
}
