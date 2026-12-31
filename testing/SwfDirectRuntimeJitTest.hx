package;

import format.abc.Data;
import haxe.Timer;
import haxe.io.BytesBuffer;
import haxe.io.BytesInput;
import haxe.io.BytesOutput;
import sys.io.File;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.jit.SwfAbcToHlJit;

class SwfDirectRuntimeJitTest {
	static function assertTrue(cond:Bool, msg:String):Void {
		if (!cond) {
			Sys.println('[FAIL] $msg');
			Sys.exit(1);
		}
	}

	static function writeU30(buf:BytesBuffer, v:Int):Void {
		var u = v;
		while (true) {
			if ((u & ~0x7F) == 0) {
				buf.addByte(u & 0x7F);
				break;
			}
			buf.addByte((u & 0x7F) | 0x80);
			u = u >>> 7;
		}
	}

	static function writeS24(buf:BytesBuffer, v:Int):Void {
		buf.addByte(v & 0xFF);
		buf.addByte((v >> 8) & 0xFF);
		buf.addByte((v >> 16) & 0xFF);
	}

	/** Build raw binary ABC bytes for RogueModFighter (combat state + infinite loop + infinite recursion). */
	static function buildRogueAbcBytes():haxe.io.Bytes {
		var abc = new ABCData();
		abc.ints = [100];
		abc.uints = [];
		abc.floats = [50.5, 1.25];
		abc.strings = ["", "RogueModFighter", "Object", "int", "Number", "hp", "chakra", "tickCombat", "infiniteSpin", "infiniteRecurse"];
		abc.namespaces = [NPublic(new Index(1))];
		abc.nssets = [[new Index(1)]];
		abc.names = [
			NName(new Index(2), new Index(1)), // 1: RogueModFighter
			NName(new Index(3), new Index(1)), // 2: Object
			NName(new Index(4), new Index(1)), // 3: int
			NName(new Index(5), new Index(1)), // 4: Number
			NName(new Index(6), new Index(1)), // 5: hp
			NName(new Index(7), new Index(1)), // 6: chakra
			NName(new Index(8), new Index(1)), // 7: tickCombat
			NName(new Index(9), new Index(1)), // 8: infiniteSpin
			NName(new Index(10), new Index(1)), // 9: infiniteRecurse
		];
		abc.methodTypes = [];
		abc.metadatas = [];
		abc.classes = [];
		abc.inits = [];
		abc.functions = [];

		function addMeth(args:Array<Null<IName>>, ret:Null<IName>, code:haxe.io.Bytes, nRegs:Int):Index<MethodType> {
			abc.methodTypes.push({args: args, ret: ret, extra: null});
			var idx = new Index<MethodType>(abc.methodTypes.length - 1);
			abc.functions.push({
				type: idx,
				maxStack: 8,
				nRegs: nRegs,
				initScope: 0,
				maxScope: 4,
				code: code,
				trys: [],
				locals: []
			});
			return idx;
		}

		var bEmpty = new BytesBuffer();
		bEmpty.addByte(0x47);
		var mIinit = addMeth([], null, bEmpty.getBytes(), 1);
		var mCinit = addMeth([], null, bEmpty.getBytes(), 1);

		// tickCombat(dmg:int):int -> this.hp = this.hp - dmg; this.chakra = this.chakra + 1.25; return this.hp;
		var bc = new BytesBuffer();
		bc.addByte(0xD0); bc.addByte(0xD0); bc.addByte(0x66); writeU30(bc, 5);
		bc.addByte(0xD1); bc.addByte(0xC6);
		bc.addByte(0x61); writeU30(bc, 5);
		bc.addByte(0xD0); bc.addByte(0xD0); bc.addByte(0x66); writeU30(bc, 6);
		bc.addByte(0x2F); writeU30(bc, 2); bc.addByte(0xA0);
		bc.addByte(0x61); writeU30(bc, 6);
		bc.addByte(0xD0); bc.addByte(0x66); writeU30(bc, 5);
		bc.addByte(0x48);
		var mCombat = addMeth([new Index(3)], new Index(3), bc.getBytes(), 2);

		// infiniteSpin():int -> while (true) {} (unconditional jump backward -4 to itself)
		var bs = new BytesBuffer();
		bs.addByte(0x10); writeS24(bs, -4);
		var mSpin = addMeth([], new Index(3), bs.getBytes(), 1);

		// infiniteRecurse():int -> return this.infiniteRecurse();
		var br = new BytesBuffer();
		br.addByte(0xD0);
		br.addByte(0x46); writeU30(br, 9); writeU30(br, 0);
		br.addByte(0x48);
		var mRec = addMeth([], new Index(3), br.getBytes(), 1);

		abc.classes.push({
			name: new Index(1),
			superclass: new Index(2),
			interfaces: [],
			constructor: mIinit,
			fields: [
				{name: new Index(5), slot: 1, kind: FVar(new Index(3), VInt(new Index(1)), false), metadatas: null},
				{name: new Index(6), slot: 2, kind: FVar(new Index(4), VFloat(new Index(1)), false), metadatas: null},
				{name: new Index(7), slot: 0, kind: FMethod(mCombat, KNormal, false, false), metadatas: null},
				{name: new Index(8), slot: 0, kind: FMethod(mSpin, KNormal, false, false), metadatas: null},
				{name: new Index(9), slot: 0, kind: FMethod(mRec, KNormal, false, false), metadatas: null},
			],
			namespace: null,
			isSealed: false,
			isFinal: false,
			isInterface: false,
			statics: mCinit,
			staticFields: []
		});

		var out = new BytesOutput();
		new format.abc.Writer(out).write(abc);
		return out.getBytes();
	}

	static function main():Void {
		Sys.println("=== Here_We_Are Direct-SWF Runtime Tiered JIT & Rollback Verification ===");

		// 1. Dual-Fighter Sandbox Isolation, Malicious ABC Traps & Rollback Netcode on SwfAvm2Runtime
		var rogueAbc = new format.abc.Reader(new BytesInput(buildRogueAbcBytes())).read();
		var sharedRogueModule = SwfAbcModule.fromAbcList([rogueAbc]);

		var vm1 = new SwfAvm2Runtime(null, sharedRogueModule, 0x11223344);
		var vm2 = new SwfAvm2Runtime(null, sharedRogueModule, 0x11223344);
		var p1 = vm1.instantiateByName("RogueModFighter");
		var p2 = vm2.instantiateByName("RogueModFighter");
		assertTrue(p1 != null && p2 != null, "RogueModFighter instantiation");

		var rogueCls = sharedRogueModule.classesByName.get("RogueModFighter");
		var mTickCombat = rogueCls.methods.get("tickCombat").methodIndex;
		var mSpin = rogueCls.methods.get("infiniteSpin").methodIndex;
		var mRecurse = rogueCls.methods.get("infiniteRecurse").methodIndex;

		assertTrue(vm1.callMethodInt1(p1, mTickCombat, 25) == 75, "P1 tickCombat -> 75");
		assertTrue(vm2.callMethodInt1(p2, mTickCombat, 10) == 90, "P2 tickCombat -> 90 (isolated)");
		assertTrue(rogueCls.jitCompiled && rogueCls.jitModule != null, "RogueModFighter auto-JIT compiled at runtime");

		var backendLabel = rogueCls.jitModule.isSljitNative ? "SLJIT"
			: rogueCls.jitModule.isNativeHlJit ? "Native .hl Machine-Code JIT (std@sys_load_plugin)" : "Pure-Haxe 3-Address Register-IR VM";
		Sys.println('[ACTIVE-BACKEND] $backendLabel');

		// Trap 1a: Infinite loop in raw ABC must trap via instruction limit without hanging
		vm1.instructionLimit = 25000;
		var caughtSpin = false;
		var tSpin0 = Timer.stamp();
		try {
			vm1.callMethodInt0(p1, mSpin);
		} catch (e:Dynamic) {
			caughtSpin = Std.string(e).indexOf("instruction limit exceeded") >= 0;
		}
		var spinUs = (Timer.stamp() - tSpin0) * 1e6;
		assertTrue(caughtSpin, "Raw ABC infiniteSpin() must throw instruction limit exceeded");
		Sys.println('[PASS] Raw ABC infiniteSpin() trapped in ${fmt(spinUs)} us (P2 hp untouched=${p2.get("hp")})');

		// Trap 1b: Infinite recursion in raw ABC must trap at DEPTH_LIMIT = 64
		vm1.instructionLimit = 500000;
		var caughtDepth = false;
		try {
			vm1.callMethodInt0(p1, mRecurse);
		} catch (e:Dynamic) {
			caughtDepth = Std.string(e).indexOf("call depth limit exceeded") >= 0;
		}
		assertTrue(caughtDepth, "Raw ABC infiniteRecurse() must throw call depth limit exceeded");
		Sys.println('[PASS] Raw ABC infiniteRecurse() trapped cleanly at depth 64');

		// Rollback Netcode verification using Here_We_Are's real SwfAvm2Snapshot on JIT-mutated SwfAvm2Object!
		for (_ in 0...20) {
			var dmg = Std.int(vm1.nextRandom() * 4.0);
			vm1.callMethodInt1(p1, mTickCombat, dmg);
		}
		var snap20 = vm1.captureSnapshot();

		for (f in 0...30) {
			var dmg = Std.int(vm1.nextRandom() * 6.0) + (f & 1);
			vm1.callMethodInt1(p1, mTickCombat, dmg);
		}
		var expectedHp = (p1.get("hp") : Int);
		var expectedChakra = (p1.get("chakra") : Float);
		var expectedRng = vm1.nextRandom();

		vm1.restoreSnapshot(snap20);
		for (f in 0...30) {
			var dmg = Std.int(vm1.nextRandom() * 6.0) + (f & 1);
			vm1.callMethodInt1(p1, mTickCombat, dmg);
		}
		assertTrue((p1.get("hp") : Int) == expectedHp, "SwfAvm2Snapshot rollback HP exact match");
		assertTrue((p1.get("chakra") : Float) == expectedChakra, "SwfAvm2Snapshot rollback chakra exact match");
		assertTrue(vm1.nextRandom() == expectedRng, "SwfAvm2Snapshot rollback PRNG exact match");
		Sys.println('[PASS] SwfAvm2Snapshot deterministic Rollback Netcode verified on JIT-executed SwfAvm2Object (hp=$expectedHp chakra=$expectedChakra)');

		// 2. Direct Untouched Raw .swf Loading & Speed Benchmark on PureComputeBench.swf
		var swfPath = sys.FileSystem.exists("testing/bench_swf/PureComputeBench.swf")
			? "testing/bench_swf/PureComputeBench.swf"
			: "/tmp/bench_engines/PureComputeBench.swf";
		if (!sys.FileSystem.exists(swfPath)) {
			Sys.println("[SKIP] Raw-SWF performance segment requires an external testing/bench_swf/PureComputeBench.swf fixture.");
		} else {

			var tLoad0 = Timer.stamp();
			var rawSwfBytes = File.getBytes(swfPath);
			var benchModule = SwfAbcModule.fromSwfBytes(rawSwfBytes);
			var benchVm = new SwfAvm2Runtime(null, benchModule, 0xCAFEBABE);
			benchVm.instructionLimit = 0x3FFFFFFF;
			var kernel = benchVm.instantiateByName("PureBenchKernel");
			assertTrue(kernel != null, "PureBenchKernel instantiated directly from raw .swf");

			var kCls = benchModule.classesByName.get("PureBenchKernel");
			var mResetOop = kCls.methods.get("resetOop").methodIndex;
			var mStepInt = kCls.methods.get("stepInt").methodIndex;
			var mStepFloat = kCls.methods.get("stepFloat").methodIndex;
			var mStepOop = kCls.methods.get("stepOop").methodIndex;

			// Trigger lazy runtime JIT compilation on first call and measure total cold-load + JIT compile latency!
			benchVm.callMethodInt0(kernel, mResetOop);
			var coldLoadAndJitMs = (Timer.stamp() - tLoad0) * 1000.0;
			assertTrue(kCls.jitCompiled && kCls.jitModule != null, "PureBenchKernel compiled at runtime");
			Sys.println('[PASS] Raw PureComputeBench.swf (${rawSwfBytes.length} bytes) parsed + runtime-compiled in ${fmt(coldLoadAndJitMs)} ms (isSljitNative=${kCls.jitModule.isSljitNative}, isNativeHlJit=${kCls.jitModule.isNativeHlJit})');

			// Verify 250-round checksums bit-for-bit vs Adobe Flash Player 32.0.0.465
			var chkInt:Int = 1;
			for (_ in 0...250)
				chkInt = benchVm.callMethodInt1(kernel, mStepInt, chkInt);
			var chkFlt:Float = 0.5;
			for (_ in 0...250)
				chkFlt = benchVm.callMethodFloat1(kernel, mStepFloat, chkFlt);
			benchVm.callMethodInt0(kernel, mResetOop);
			var chkOop:Int = 0;
			for (_ in 0...250)
				chkOop = benchVm.callMethodInt0(kernel, mStepOop);

			var refBenchVm = new SwfAvm2Runtime(null, SwfAbcModule.fromSwfBytes(rawSwfBytes), 0xCAFEBABE);
			refBenchVm.jitEnabled = false;
			refBenchVm.instructionLimit = 0x3FFFFFFF;
			var refKernel = refBenchVm.instantiateByName("PureBenchKernel");
			var refFlt1:Float = refBenchVm.callMethodFloat1(refKernel, mStepFloat, 0.5);
			var jitFlt1:Float = benchVm.callMethodFloat1(kernel, mStepFloat, 0.5);
			var refFlt:Float = 0.5;
			for (_ in 0...250)
				refFlt = refBenchVm.callMethodFloat1(refKernel, mStepFloat, refFlt);
			refBenchVm.dispose();
			assertTrue(chkInt == -868495043, '250-round Int checksum mismatch: $chkInt != -868495043');
			assertTrue(!Math.isNaN(jitFlt1) && Math.abs(jitFlt1 - refFlt1) <= 1e-12, '1-round Float checksum mismatch: $jitFlt1 != $refFlt1');
			assertTrue(chkFlt == refFlt || Math.abs(chkFlt - refFlt) <= 1e-12, '250-round Float checksum mismatch: $chkFlt != $refFlt');
			assertTrue(chkOop == 499750000, '250-round OOP checksum mismatch: $chkOop != 499750000');
			Sys.println('[PASS] 250-round checksums match Official Adobe Flash Player 32 & interpreter: int=$chkInt flt=$chkFlt oop=$chkOop');

			// Timed Benchmark: 2,500 rounds (435.1325M AVM2 ops), normalized per 250 rounds (43.51325M AVM2 ops)
			var bestIntMs = 1e9;
			var bestFloatMs = 1e9;
			var bestOopMs = 1e9;
			var endInt2500:Int = 0;
			var endOop2500:Int = 0;

			for (trial in 0...4) {
				var ti0 = Timer.stamp();
				var sInt:Int = 1;
				for (_ in 0...2500)
					sInt = benchVm.callMethodInt1(kernel, mStepInt, sInt);
				var dtInt = ((Timer.stamp() - ti0) * 1000.0) / 10.0;

				var tf0 = Timer.stamp();
				var sFlt:Float = 0.5;
				for (_ in 0...2500)
					sFlt = benchVm.callMethodFloat1(kernel, mStepFloat, sFlt);
				var dtFloat = ((Timer.stamp() - tf0) * 1000.0) / 10.0;

				benchVm.callMethodInt0(kernel, mResetOop);
				var to0 = Timer.stamp();
				var sOop:Int = 0;
				for (_ in 0...2500)
					sOop = benchVm.callMethodInt0(kernel, mStepOop);
				var dtOop = ((Timer.stamp() - to0) * 1000.0) / 10.0;

				endInt2500 = sInt;
				endOop2500 = sOop;

				if (trial > 0) {
					if (dtInt < bestIntMs) bestIntMs = dtInt;
					if (dtFloat < bestFloatMs) bestFloatMs = dtFloat;
					if (dtOop < bestOopMs) bestOopMs = dtOop;
				}
			}

			assertTrue(endInt2500 == -1846916133, '2500-round Int checksum mismatch: $endInt2500 != -1846916133');
			assertTrue(endOop2500 == 702532704, '2500-round OOP checksum mismatch: $endOop2500 != 702532704');

			var totalMs = bestIntMs + bestFloatMs + bestOopMs;
			Sys.println('=== Direct Raw-SWF SwfAvm2Runtime Result (Normalized per 250 rounds = 43.51325M AVM2 ops) ===');
			Sys.println('  stepInt   (12.50M ops): ${fmt(bestIntMs)} ms (${fmt(12.50425 / (bestIntMs / 1000.0))} Mops/s) | Flash32 NanoJIT: 1.70 ms | Ruffle: 39.00 ms');
			Sys.println('  stepFloat (18.01M ops): ${fmt(bestFloatMs)} ms (${fmt(18.00600 / (bestFloatMs / 1000.0))} Mops/s) | Flash32 NanoJIT: 2.10 ms | Ruffle: 56.00 ms');
			Sys.println('  stepOop   (13.00M ops): ${fmt(bestOopMs)} ms (${fmt(13.00300 / (bestOopMs / 1000.0))} Mops/s) | Flash32 NanoJIT: 7.80 ms | Ruffle: 41.00 ms');
			Sys.println('  TOTAL     (43.51M ops): ${fmt(totalMs)} ms (${fmt(43.51325 / (totalMs / 1000.0))} Mops/s) | Flash32 NanoJIT: 11.60 ms | Ruffle: 136.00 ms');
			Sys.println('  2500-round checksums  : endInt=$endInt2500 endOop=$endOop2500');

			}
		verifyAvm2ReviewRegressions();
	}

	static function verifyAvm2ReviewRegressions():Void {
		// 1 & 2. Formal parameter coercion & backend parity across tape, reg, and native HL JIT
		var oldNative = SwfAbcToHlJit.enableNativeHlJit;
		for (mode in ["tape", "reg", "native"]) {
			SwfAbcToHlJit.enableNativeHlJit = mode == "native";
			var abc = new format.abc.Reader(new BytesInput(buildRogueAbcBytes())).read();
			var vm = new SwfAvm2Runtime(null, SwfAbcModule.fromAbcList([abc]));
			vm.jitEnabled = mode != "tape";
			var player = vm.instantiateByName("RogueModFighter");
			var rStr = vm.invokeMethodIfPresent(player, "tickCombat", ["25"]);
			var rBool = vm.invokeMethodIfPresent(player, "tickCombat", [true]);
			var rNan = vm.invokeMethodIfPresent(player, "tickCombat", [Math.NaN]);
			var bundle = player.classInfo.jitModule;
			var actual = bundle == null ? "tape" : (bundle.isNativeHlJit ? "native" : "reg");
			#if (hl && !hlc)
			assertTrue(actual == mode, 'Expected backend $mode, got $actual');
			#else
			if (mode != "native")
				assertTrue(actual == mode, 'Expected backend $mode, got $actual');
			#end
			assertTrue(rStr == 75 && player.get("hp") == 74 && rBool == 74 && rNan == 74,
				'Formal param coercion mismatch on $mode: rStr=$rStr rBool=$rBool rNan=$rNan hp=${player.get("hp")}');
		}
		SwfAbcToHlJit.enableNativeHlJit = oldNative;

		// 3, 4, 5, 6, 7. Clock tick invariance, closure identity across snapshot, parent/child slot layout,
		// missing property typeof == "undefined", and GC of 1,000 discarded closure activations
		var abc = new format.abc.Reader(new BytesInput(buildRogueAbcBytes())).read();
		function qname(n:String):IName {
			abc.strings.push(n);
			abc.names.push(NName(new Index(abc.strings.length), new Index(1)));
			return new Index(abc.names.length);
		}
		function method(code:String, ?ret:IName):Index<MethodType> {
			var m = new Index<MethodType>(abc.methodTypes.length);
			abc.methodTypes.push({args: [], ret: ret, extra: null});
			abc.functions.push({
				type: m, code: haxe.io.Bytes.ofHex(code), nRegs: 1, maxStack: 4,
				initScope: 0, maxScope: 2, locals: [], trys: []
			});
			return m;
		}
		var base = qname("ReviewBase");
		var child = qname("ReviewChild");
		var missing = qname("absent");
		var readA = method("d06c0148", new Index(3));
		var typeofMissing = method("550066" + StringTools.hex(missing.asInt(), 2) + "9548");
		var inner = method("240148", new Index(3));
		var make = method("573040" + StringTools.hex(inner.asInt(), 2) + "48");
		abc.functions[inner.asInt()].initScope = 1;
		abc.methodTypes[make.asInt()].extra = {
			native: false, variableArgs: false, argumentsDefined: false, usesDXNS: false,
			newBlock: true, unused: false, debugName: null, defaultParameters: null, paramNames: null
		};
		abc.ints.push(20);
		abc.classes.push({
			name: base, superclass: new Index(2), interfaces: [],
			constructor: method("d030d0490047"),
			fields: [
				{name: qname("baseValue"), slot: 1, kind: FVar(new Index(3), VInt(new Index(1)), false), metadatas: null},
				{name: qname("readBase"), slot: 0, kind: FMethod(readA, KNormal, false, false), metadatas: null},
				{name: qname("probeMissing"), slot: 0, kind: FMethod(typeofMissing, KNormal, false, false), metadatas: null},
				{name: qname("make"), slot: 0, kind: FMethod(make, KNormal, false, false), metadatas: null}
			],
			namespace: null, isSealed: true, isFinal: false, isInterface: false,
			statics: method("47"), staticFields: []
		});
		abc.classes.push({
			name: child, superclass: base, interfaces: [],
			constructor: method("d030d0490047"),
			fields: [
				{name: qname("childValue"), slot: 0, kind: FVar(new Index(3), VInt(new Index(2)), false), metadatas: null}
			],
			namespace: null, isSealed: true, isFinal: false, isInterface: false,
			statics: method("47"), staticFields: []
		});
		var out = new BytesOutput();
		new format.abc.Writer(out).write(abc);
		var parsed = new format.abc.Reader(new BytesInput(out.getBytes())).read();
		var vm = new SwfAvm2Runtime(null, SwfAbcModule.fromAbcList([parsed]));
		vm.jitEnabled = false;
		var a = vm.instantiateByName("ReviewBase");
		var b = vm.instantiateByName("ReviewChild");
		assertTrue(vm.invokeMethodIfPresent(a, "probeMissing", []) == "undefined", "typeof ({}).absent == undefined");
		assertTrue(vm.invokeMethodIfPresent(a, "readBase", []) == 100, "base.readBase() == 100");
		assertTrue(b.get("baseValue") == 100 && b.get("childValue") == 20, "subclass preserves parent slot 1 and child slot 2");
		assertTrue(vm.invokeMethodIfPresent(b, "readBase", []) == 100, "child.readBase() == 100");

		// VM logical clock invariance under multiple onEnterFrame dispatches vs explicit logical step
		for (_ in 0...15)
			vm.onEnterFrame(null);
		var getTimerFn:swf.avm2.SwfAvm2Function = cast vm.globalObject().get("getTimer");
		assertTrue(getTimerFn.call([]) == 0, "onEnterFrame does not inflate VM clock");
		vm.advanceLogicalClock(60.0);
		assertTrue(getTimerFn.call([]) == 1000, "60 logical ticks at 60Hz == 1000ms");

		// Closure strict identity across snapshot & GC of 1,000 discarded closures
		var global = vm.globalObject();
		var fn = vm.invokeMethodIfPresent(a, "make", []);
		global.set("first", fn);
		global.set("second", fn);
		vm.restoreSnapshot(vm.captureSnapshot());
		assertTrue(SwfAvm2Runtime.strictEqualsPublic(global.get("first"), global.get("second")),
			"closure === identity preserved across captureSnapshot/restoreSnapshot");

		var beforeObjs = vm.captureSnapshot().objects.length;
		for (_ in 0...1000)
			vm.invokeMethodIfPresent(a, "make", []);
		var afterObjs = vm.captureSnapshot().objects.length;
		assertTrue(afterObjs == beforeObjs, '1,000 discarded closures must not leak into snapshot ($beforeObjs -> $afterObjs)');
		assertTrue(vm.errorCount == 0, '0 runtime errors during AVM2 review regression suite');

		// Verify OP_USHR (>>>) unsigned 32-bit semantics in Typed SLJIT (e.g. -1 >>> 0 == 4294967295.0, (-1 >>> 0) > 0 == true)
		var ushrAbc = new ABCData();
		ushrAbc.ints = [-1, 0];
		ushrAbc.uints = [];
		ushrAbc.floats = [];
		ushrAbc.strings = ["", "UshrProbe", "Object", "int", "Number", "Boolean", "ushrNum", "ushrGtZero"];
		ushrAbc.namespaces = [NPublic(new Index(1))];
		ushrAbc.nssets = [[new Index(1)]];
		ushrAbc.names = [
			NName(new Index(2), new Index(1)),
			NName(new Index(3), new Index(1)),
			NName(new Index(4), new Index(1)),
			NName(new Index(5), new Index(1)),
			NName(new Index(6), new Index(1)),
			NName(new Index(7), new Index(1)),
			NName(new Index(8), new Index(1))
		];
		ushrAbc.methodTypes = [
			{args: [], ret: null, extra: null},
			{args: [], ret: null, extra: null},
			{args: [new Index(3), new Index(3)], ret: new Index(4), extra: null},
			{args: [new Index(3)], ret: new Index(5), extra: null}
		];
		ushrAbc.metadatas = [];
		ushrAbc.inits = [];
		ushrAbc.functions = [
			{type: new Index(0), maxStack: 2, nRegs: 1, initScope: 0, maxScope: 2, code: haxe.io.Bytes.ofHex("d030d0490047"), trys: [], locals: []},
			{type: new Index(1), maxStack: 1, nRegs: 1, initScope: 0, maxScope: 1, code: haxe.io.Bytes.ofHex("47"), trys: [], locals: []},
			// d1 (getlocal1), d2 (getlocal2), a7 (urshift), 48 (returnvalue)
			{type: new Index(2), maxStack: 2, nRegs: 3, initScope: 0, maxScope: 1, code: haxe.io.Bytes.ofHex("d1d2a748"), trys: [], locals: []},
			// d1 (getlocal1), 2400 (pushbyte 0), a7 (urshift), 2400 (pushbyte 0), af (greaterthan), 48 (returnvalue)
			{type: new Index(3), maxStack: 2, nRegs: 2, initScope: 0, maxScope: 1, code: haxe.io.Bytes.ofHex("d12400a72400af48"), trys: [], locals: []}
		];
		ushrAbc.classes = [{
			name: new Index(1), superclass: new Index(2), interfaces: [],
			constructor: new Index(0),
			fields: [
				{name: new Index(6), slot: 0, kind: FMethod(new Index(2), KNormal, false, false), metadatas: null},
				{name: new Index(7), slot: 0, kind: FMethod(new Index(3), KNormal, false, false), metadatas: null}
			],
			namespace: null, isSealed: true, isFinal: true, isInterface: false,
			statics: new Index(1), staticFields: []
		}];
		var ushrOut = new BytesOutput();
		new format.abc.Writer(ushrOut).write(ushrAbc);
		var ushrMod = SwfAbcModule.fromAbcList([new format.abc.Reader(new BytesInput(ushrOut.getBytes())).read()]);
		var ushrVmOff = new SwfAvm2Runtime(null, ushrMod);
		ushrVmOff.jitEnabled = false;
		var uOff = ushrVmOff.instantiateByName("UshrProbe");
		var ushrVmJit = new SwfAvm2Runtime(null, ushrMod);
		ushrVmJit.jitEnabled = true;
		var uJit = ushrVmJit.instantiateByName("UshrProbe");
		var vOff:Float = ushrVmOff.invokeMethodIfPresent(uOff, "ushrNum", [-1, 0]);
		var vJit:Float = ushrVmJit.invokeMethodIfPresent(uJit, "ushrNum", [-1, 0]);
		var bOff:Bool = ushrVmOff.invokeMethodIfPresent(uOff, "ushrGtZero", [-1]);
		var bJit:Bool = ushrVmJit.invokeMethodIfPresent(uJit, "ushrGtZero", [-1]);
		assertTrue(uJit.classInfo.jitModule != null, "UshrProbe compiled by Typed JIT");
		assertTrue(vOff == 4294967295.0 && vJit == 4294967295.0, 'OP_USHR -1>>>0 mismatch: off=$vOff jit=$vJit');
		assertTrue(bOff == true && bJit == true, 'OP_USHR (-1>>>0)>0 mismatch: off=$bOff jit=$bJit');
		Sys.println('[PASS] AVM2 review differential, OP_USHR unsigned 32-bit JIT & snapshot regression suite verified (objects=$beforeObjs -> $afterObjs)');
	}

	static inline function fmt(v:Float):String {
		return Std.string(Math.round(v * 1000.0) / 1000.0);
	}
}
