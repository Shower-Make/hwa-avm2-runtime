package;

import sys.io.File;
import swf.SwfLoader;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Object;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.jit.SwfSljitNative;
import swf.avm2.jit.SwfMixedJit;
import swf.avm2.jit.SwfMixedJit.MixedPlan;

class SwfAvm2JitCoverageTest {
	static var referenceGas:Int;
	static function main():Void {
		var args = Sys.args();
		if (args.length < 2 && !sys.FileSystem.exists("testing/as3/JitCoverageProbe.swf")) {
			Sys.println("[SKIP] JIT coverage fixture is not tracked. Supply testing/as3/JitCoverageProbe.swf or pass an external SWF path and prefix.");
			return;
		}
		if (args.length >= 2) {
			if (args[2] == "default") {
				if (!SwfAbcToHlJit.enableMixedJit || !SwfMixedJit.enableRegions)
					throw "Default build must enable the mixed JIT with numeric regions";
			} else SwfAbcToHlJit.enableMixedJit = true;
			scan(args[0], args[1]);
			return;
		}
		SwfAbcToHlJit.enableMixedJit = false;
		var off = exercise(false);
		var typed = exercise(true);
		SwfAbcToHlJit.enableMixedJit = true;
		SwfMixedJit.enableRegions = false;
		var bridge = exercise(true);
		SwfMixedJit.enableRegions = true;
		var on = exercise(true);
		if (off != on || off != typed || off != bridge)
			throw 'Differential mismatch \n$off\n$typed\n$bridge\n$on';
		Sys.println('[PASS] interpreter and SLJIT results agree');
	}

	static function exercise(enabled:Bool):String {
		var movie = SwfLoader.load(File.getBytes("testing/as3/JitCoverageProbe.swf"));
		var module = SwfAbcModule.forMovie(movie);
		if (SwfAbcToHlJit.enableMixedJit) {
			module.prewarmAll(false);
			module.prewarmAll(true);
			var cls = module.classesByName["JitCoverageProbe"];
			if (cls.jitModule == null || cls.auxJitModule == null || cls.mixedJitModule == null)
				throw "Staged prewarm incomplete";
			var choose = cls.methods["choose"];
			var body = module.getDecodedBody(choose.unitIndex, choose.methodIndex);
			if (!new MixedPlan("valid", body, false).lower()) throw "Valid switch rejected";
			var original = body.tape.copy();
			// These mutations affect a temporary test body only. No malformed
			// method reaches native code or the interpreter.
			for (bad in [[Avm2Op.JUMP, -1, 0], [Avm2Op.POP, 0, 0], [Avm2Op.GET_LOCAL, body.numRegs, 0]]) {
				for (i in 0...3) body.tape[i] = bad[i];
				if (new MixedPlan("invalid", body, false).lower()) throw 'Verifier accepted $bad';
				for (i in 0...3) body.tape[i] = original[i];
			}
			Sys.println("[PASS] staged prewarm, switch and malformed branch/stack/local guards");
		}
		var vm = new SwfAvm2Runtime(movie, module, 17, true);
		vm.jitEnabled = enabled;
		vm.initAllScripts();
		var obj = vm.instantiateByName("JitCoverageProbe");
		if (obj == null) throw "Missing class";
		vm.pinHostObject(obj);
		function call(name:String, args:Array<Dynamic>):Dynamic {
			var mt = obj.classInfo.methods[name];
			return vm.executeMethodInUnit(obj, mt.unitIndex, mt.methodIndex, args);
		}
		var results:Array<Dynamic> = [];
		obj.set("meter", -37);
		if (obj.get("meter") != -37) throw "Bad accessor value";
		if (obj.get("bounded") != "negative") throw "Bad mixed getter";
		obj.set("bounded", "reset");
		obj.set("bounded", "add");
		if (obj.get("bounded") != "value=3") throw "Bad mixed setter";
		for (i in 0...3) {
			var v = call("indexed", [i, "key"]);
			var want = [7, 8, 45][i] + "|23|undefined|key";
			if (v != want) throw 'Dictionary/array mismatch $v vs $want';
		}
		var invalid = false;
		try call("vectors", [3, 1, "fail"]) catch (e:Dynamic) invalid = true;
		if (!invalid) throw "Missed fixed Vector bounds";
		var vec = call("vectors", [1, 515, "ok"]);
		if (vec != "ok|515|257.5|3") throw 'Vector result $vec';
		if (call("restSum", [5, 1, 2, 3]) != 11 || call("restSum", [-5]) != -5
			|| call("argumentCount", [3, 4]) != 5 || call("argumentCount", []) != -1) throw "Bad rest/arguments";
		var first:SwfAvm2Function = call("closureFor", [-4]);
		var second:SwfAvm2Function = call("closureFor", [10]);
		if (first.call([3]) != 7 || second.call([-1]) != 9 || first.call([2]) != 9) throw "Activation capture mismatch";
		if (call("rgb", [-1, 258]) != 65282) throw "Bad static call";
		var labels = ["other", "zero", "one", "two", "three", "four", "other"];
		for (i in 0...labels.length) if (call("choose", [i - 1]) != labels[i]) throw 'Bad switch at $i';
		if (call("enumerate", [7]) != 54 || call("enumerate", [-32]) != -12) throw "Bad array enumeration";
		if (call("lex", [-12, "L"]) != "L12" || call("lex", [5, "R"]) != "R6") throw "Bad lexical lookup";
		var peer:SwfAvm2Object = obj.get("peer");
		var threw = false;
		try call("replace", [null]) catch (_:Dynamic) threw = true;
		if (!threw || obj.get("peer") != null || obj.get("last") != "!") throw "Partial write was lost or replayed";
		call("replace", [peer]);
		if (obj.get("peer") != peer || obj.get("last") != "!!") throw "Object host callback mismatch";
		results.push(call("run", [6, "neg"]));
		results.push(call("read", []));
		if (results[0] != "neg|-26|8|3" || results[1] != 3) throw 'Bad static or instance state $results';
		results.push(call("run", [0]));
		results.push(call("math", [-15, 2, "signed"]));
		results.push(call("math", [0, 0, "zero"]));
		if (call("formatNumbers", [12, -2.0, "n="]) != "n=99|-2.625")
			throw "Numeric expression export mismatch";
		var before:Int = obj.get("writes");
		var caught:Int = call("caught", []);
		if (caught != before + 1) throw 'Unexpected write count $caught vs $before';
		results.push(caught);
		var snap = vm.captureSnapshot();
		var after = call("run", [9, "x"]);
		vm.restoreSnapshot(snap);
		var replay = call("run", [9, "x"]);
		if (after != replay) throw 'Snapshot mismatch $after vs $replay';
		results.push(after);
		vm.instructionLimit = 64;
		var trapped = false;
		try call("exhaust", [1000, "limit"]) catch (e:Dynamic) {
			trapped = Std.string(e).indexOf("instruction limit exceeded") >= 0;
			if (!trapped) throw e;
		}
		if (!trapped) throw "Gas limit missed";
		vm.instructionLimit = 100000;
		results.push(call("run", [2, "after"]));
		var start = haxe.Timer.stamp();
		var checksum = 0;
		for (i in 0...1000) {
			var value:String = call("run", [i & 15, (i & 1) == 1 ? "neg" : "x"]);
			for (j in 0...value.length)
				checksum = (checksum * 31 + value.charCodeAt(j)) | 0;
		}
		var elapsed = (haxe.Timer.stamp() - start) * 1000;
		results.push(checksum);
		results.push(obj.get("writes"));
		if (checksum != 1575852074 || obj.get("writes") != 1005) throw "Unexpected stress result";
		var regions = SwfAbcToHlJit.enableMixedJit && SwfMixedJit.enableRegions;
		Sys.println('jit=$enabled mixed=${SwfAbcToHlJit.enableMixedJit} regions=$regions results=$results stressMs=$elapsed errors=${vm.errorCount} warnings=${vm.warningCount}');
		for (n in [-3, 0, 1, 2, 31, 1024]) {
			var acc = 0;
			for (i in 0...n) acc = ((acc ^ i) * 3 - 71) | 0;
			if (call("kernel", [n, -71, "flip"]) != ~acc) throw 'Wrong integer loop n=$n';
			if (call("explicitCast", [n, -71, "flip"]) != ~acc) throw 'Wrong explicit int loop n=$n';
			var total = 0.5;
			for (_ in 0...n) total = total * 1.0001 - 1.75;
			if (call("floatLoop", [n, 1.75, "abs"]) != Math.abs(total)) throw 'Wrong floating loop n=$n';
		}
		if (call("convert", [-18.5, 1, "uint"]) != 4294967278.0 || call("convert", [1.5, 1, "uint"]) != 1
			|| call("convert", [4294967295.75, 1, "int"]) != -1 || call("convert", [-2147483648.75, 1, "int"]) != -2147483648.0)
			throw "AS3 integer truncation mismatch";
		for (x in [-18.5, 0.0, -0.0, 1.5, 2147483648.0, 4294967295.0, -4294967299.0, Math.NaN, Math.NEGATIVE_INFINITY, Math.POSITIVE_INFINITY]) {
			for (mode in ["uint", "int", "truth", "compare", "shift"]) results.push(call("convert", [x, 1, mode]));
			results.push(call("floatLoop", [2, x, "abs"]));
		}
		vm.instructionLimit = 63;
		var gasStart = vm.totalInstructionsExecuted;
		trapped = false;
		try call("kernel", [500, 3, "plain"]) catch (e:Dynamic) {
			trapped = Std.string(e).indexOf("instruction limit exceeded") >= 0;
			if (!trapped) throw e;
		}
		var trapGas = vm.totalInstructionsExecuted - gasStart;
		if (!trapped || trapGas != 64) throw 'Bad numeric gas trap $trapped $trapGas';
		// Compare reported bytecode locations across prologue, loop edges,
		// numeric blocks, exits and successive invocations of one frame.
		for (limit in 0...80) {
			vm.instructionLimit = limit;
			var location = "";
			var beforeLimit = vm.totalInstructionsExecuted;
			try call("kernel", [100, 2, "plain"]) catch (e:Dynamic) location = Std.string(e);
			if (location.indexOf("instruction limit exceeded") < 0 || vm.totalInstructionsExecuted - beforeLimit != limit + 1)
				throw 'Incorrect budget at $limit: $location';
			results.push(location);
		}
		vm.instructionLimit = 100000;
		var sum = 0;
		var sumF = 0.0;
		gasStart = vm.totalInstructionsExecuted;
		start = haxe.Timer.stamp();
		for (i in 0...100) {
			var value:Int = call("kernel", [1024, i, "plain"]);
			sum = (sum + value) | 0;
		}
		var intMs = (haxe.Timer.stamp() - start) * 1000;
		start = haxe.Timer.stamp();
		for (i in 0...100) sumF += (call("floatLoop", [1024, i * -0.125, "plain"]) : Float);
		var floatMs = (haxe.Timer.stamp() - start) * 1000;
		var gas = vm.totalInstructionsExecuted - gasStart;
		start = haxe.Timer.stamp();
		var explicitSum = 0;
		for (i in 0...100) {
			var value:Int = call("explicitCast", [1024, i, "plain"]);
			explicitSum = (explicitSum + value) | 0;
		}
		var castMs = (haxe.Timer.stamp() - start) * 1000;
		if (sum != explicitSum) throw "Explicit and implicit int disagree";
		if (regions && gas != referenceGas) throw 'Gas mismatch $gas vs $referenceGas';
		if (SwfAbcToHlJit.enableMixedJit && !regions) referenceGas = gas;
		Sys.println('intMs=$intMs floatMs=$floatMs castMs=$castMs sum=$sum sumF=$sumF gas=$gas trapGas=$trapGas');
		results.push(sum);
		results.push(sumF);
		// Exercise late overrides only after warming all paths.
		var overrides = 0;
		var fake = new SwfAvm2Function(vm, null, null, args -> { overrides++; return 321; });
		vm.globalObject().set("int", fake);
		if (call("explicitCast", [2, 1, "plain"]) != 321 || overrides != 2) throw "Overridden int was bypassed";
		vm.globalObject().removeDynProp("int");
		if (call("explicitCast", [1, 3, "plain"]) != 3) throw "Cast did not recover";
		if (call("dispatch", [9, "direct"]) != 10 || call("dispatch", [9, "getter"]) != 10
			|| obj.get("resolutions") != 1) throw "Callable getter resolved twice";
		peer.setDynPropBoxed("twist", fake);
		if (call("dispatch", [9, "direct"]) != 321 || overrides != 3) throw "Dynamic method was bypassed";
		peer.removeDynProp("twist");
		if (vm.errorCount != 0 || vm.warningCount != 0) throw "Unexpected diagnostics";
		var hits = new Map<String,Int>();
		var packs = 0;
		var accessors = 0;
		for (group in module.classesByUnit) for (cls in group) {
			if (cls.auxJitModule != null) for (rm in cls.auxJitModule.methods) {
				if (rm.name == "pack") packs += rm.entries;
				if (rm.name == "set meter" || rm.name == "get meter") accessors += rm.entries;
				Sys.println('aux ${cls.qualifiedName}.${rm.name} entries=${rm.entries}');
			}
			if (cls.jitModule != null) {
				for (rm in cls.jitModule.methods)
					if (rm.name == "replace" || rm.name == "read") hits[rm.name] = rm.entries;
				Sys.println('typed ${cls.qualifiedName} ' + [for (rm in cls.jitModule.methods) rm.name + "=" + rm.entries]);
			}
			if (cls.mixedJitModule == null) continue;
			for (p in cls.mixedJitModule.plans) {
				hits[p.method.name] = p.entries;
				if (regions && p.method.name == "explicitCast" && p.castMisses != 1) throw "Missing cast guard";
				if (regions && ["kernel", "floatLoop", "explicitCast"].indexOf(p.method.name) >= 0
					&& (p.regionOps < 15 || p.callbacks > p.entries * 4)) throw "Numeric loop crossed callback boundary";
				Sys.println('mixed ${cls.qualifiedName}.${p.method.name} static=${p.isStatic} entries=${p.entries} callbacks=${p.callbacks} branches=${p.branches} arithmetic=${p.arithmetic} regions=${p.regions} regionOps=${p.regionOps} castMisses=${p.castMisses} hotGroups=${p.hotGroups} hotOps=${p.hotOps}');
			}
		}
		if (packs != (enabled ? 1 : 0)) throw 'Bad static hit count $packs';
		if (accessors != (enabled ? 2 : 0)) throw 'Bad accessor hits $accessors';
		if (enabled && (hits["replace"] != 1 || hits["read"] != 1)) throw 'Missing object JIT returns $hits';
		for (name in ["run", "math", "failOnce", "exhaust", "scale", "enumerate", "lex", "choose", "kernel", "floatLoop",
			"convert", "get bounded", "set bounded", "indexed", "vectors", "explicitCast", "dispatch", "closureFor",
			"restSum", "argumentCount", "touch", "formatNumbers"]) {
			if (SwfAbcToHlJit.enableMixedJit != (hits.exists(name) && hits[name] > 0)) throw 'Unexpected mixed entry count for $name';
		}
		vm.dispose();
		module.dispose();
		if (obj.classInfo != null && (obj.classInfo.auxJitModule != null || obj.classInfo.mixedJitModule != null || obj.classInfo.jitModule != null))
			throw "JIT resources retained";
		return results.join(";");
	}

	static function scan(path:String, prefix:String):Void {
		scanModule(SwfAbcModule.forMovie(SwfLoader.load(File.getBytes(path))), prefix);
	}

	/** Force compilation without initializing scripts. Takes ownership of the test module. */
	public static function scanModule(module:SwfAbcModule, prefix:String):Void {
		var reasons = new Map<Int,String>();
		var mixedReasons = new Map<Int,String>();
		var typed = new Map<Int,Bool>();
		var direct = new Map<Int,Bool>();
		var mixed = new Map<Int,swf.avm2.jit.SwfMixedJit.MixedPlan>();
		var names = new Map<Int,String>();
		var statics = new Map<Int,Bool>();
		var accessors = new Map<Int,Bool>();
		var bytes = 0;
		var bundles = 0;
		var auxBytes = 0;
		var auxBundles = 0;
		var instanceBytes = 0;
		SwfMixedJit.onReject = (body, reason) -> mixedReasons[body.globalBodyId] = reason;
		SwfAbcToHlJit.onCandidate = (body, stage, op) -> {
			if (!reasons.exists(body.globalBodyId))
				reasons[body.globalBodyId] = op < 0 ? stage : 'opcode_$op';
		};
		module.prewarmAll(true);
		SwfMixedJit.onReject = null;
		SwfAbcToHlJit.onCandidate = null;
		for (group in module.classesByUnit) for (cls in group) {
			if (cls.isInterface) continue;
			for (traits in [cls.getters, cls.setters, cls.staticGetters, cls.staticSetters]) for (trait in traits) {
				var bd = module.getDecodedBody(trait.unitIndex, trait.methodIndex);
				if (bd != null) accessors[bd.globalBodyId] = true;
			}
			for (isStatic in [false,true]) for (name => trait in (isStatic ? cls.staticMethods : cls.methods)) {
				var body = module.getDecodedBody(trait.unitIndex, trait.methodIndex);
				if (body == null) continue;
				var id = body.globalBodyId;
				if (!names.exists(id) || trait.declaringClass == cls) {
					names[id] = cls.qualifiedName + "." + name;
					statics[id] = isStatic;
				}
			}
			if (cls.jitModule != null && cls.jitModule.isSljitNative) {
				instanceBytes += SwfSljitNative.getBundleCodeBytes(cls.jitModule.sljitHandle);
				for (rm in cls.jitModule.methods) if (!rm.isSyntheticSuper) {
					typed[rm.body.globalBodyId] = true;
					if (rm.canBindObjectHost || !rm.usesObjRegs || !(rm.hasHostOps || rm.hasVecOps || rm.usesDomainMemory || cls.jitModule.usesDomainMemory))
						direct[rm.body.globalBodyId] = true;
				}
			}
			if (cls.auxJitModule != null && cls.auxJitModule.isSljitNative) {
				auxBytes += SwfSljitNative.getBundleCodeBytes(cls.auxJitModule.sljitHandle);
				auxBundles++;
				for (rm in cls.auxJitModule.methods) {
					typed[rm.body.globalBodyId] = true;
					direct[rm.body.globalBodyId] = true;
				}
			}
			var mix = cls.mixedJitModule;
			if (mix == null) continue;
			if (!mix.bundle.isSljitNative) throw "Expected SLJIT";
			bytes += SwfSljitNative.getBundleCodeBytes(mix.bundle.sljitHandle);
			bundles++;
			for (plan in mix.plans) {
				var id = plan.method.body.globalBodyId;
				for (other in [cls.jitModule,cls.auxJitModule])
					if (other != null && other.getJitSlot(id) >= 0)
						throw 'Duplicate typed/mixed body $id for '+cls.qualifiedName;
				mixed[id] = plan;
			}
		}
		for (u in module.units) {
			if (u == null || u.unitMixedJit == null) continue;
			var umix = u.unitMixedJit;
			if (!umix.bundle.isSljitNative) throw "Expected SLJIT for unitMixedJit";
			bytes += SwfSljitNative.getBundleCodeBytes(umix.bundle.sljitHandle);
			bundles++;
			for (plan in umix.plans) {
				var id = plan.method.body.globalBodyId;
				if (typed.exists(id) || mixed.exists(id))
					throw 'Duplicate unit mixed body $id';
				mixed[id] = plan;
			}
		}
		var rows = ["unit\tmethod\tname\tops\tkind\ttypedFilter\tbackend\tbranches\tarithmetic\tspans\ttypedEntry\tregions\tregionOps\tfeatures\tmixedFilter\tmixedPathOps"];
		for (unit in 0...module.units.length) for (index in module.units[unit].bodies.keys()) {
			var bd = module.getDecodedBody(unit, index);
			var id = bd.globalBodyId;
			var name = names.exists(id) ? names[id] : bd.debugName;
			var kind = !names.exists(id) ? (accessors.exists(id) ? "accessor" : "other") : statics[id] ? "static" : "instance";
			// The same inherited body can use different backends on two
			// receiver classes. Count a body once, using its highest tier.
			var p = typed.exists(id) ? null : mixed[id];
			var backend = typed.exists(id) ? "typed" : p != null ? "mixed" : "tape";
			var reason = typed.exists(id) ? "compiled" : reasons.exists(id) ? reasons[id] : "initial";
			var features = [];
			var pathOps = 0;
			var reasonMixed = backend != "tape" ? "-" : mixedReasons.exists(id) ? mixedReasons[id]
				: kind == "other" ? "non-trait" : "other";
			if (p != null && backend == "mixed") {
				if (p.wholeCompiled != null && p.wholeCompiled.bundlePtr != null)
					features.push("wholeCompiled");
				if (bd.handlers.length > 0) features.push("handlerTape");
				if (p.guardedCalls > 0) features.push("guardedCall");
				if (p.foldedIntegers > 0) features.push("foldedIntegers");
				if (p.entryScope) features.push("entryScope");
				if (p.initializer) features.push(p.isStatic ? "cinit" : "iinit");
				if (bd.needsRest || bd.needsArguments) features.push("variadic");
				if (p.casts.length > 0) features.push("guardedCast");
				if (p.forwarded > 0) features.push("forwarded");
				if (p.foldedBits > 0) features.push("foldedBits");
				for (pc in 0...bd.opCount) if (p.steps[pc] != null) {
					pathOps++;
					var base = pc << 2;
					var feature = switch (bd.tape[base]) {
						case Avm2Op.GET_PROP, Avm2Op.SET_PROP, Avm2Op.DELETE_PROP if (bd.nameStaticFlags[bd.tape[base + 1]] == 0): "lateKey";
						case Avm2Op.NEW_FUNCTION: "closure";
						case Avm2Op.CALL_STACK: "callStack";
						case Avm2Op.CALL_SUPER: "callSuper";
						case Avm2Op.TYPE_OF: "typeof";
						case Avm2Op.APPLY_TYPE: "applyType";
						case Avm2Op.OP_IN, Avm2Op.DELETE_PROP: "membershipOrDelete";
						default: null;
					};
					if (feature != null && features.indexOf(feature) < 0) features.push(feature);
				}
			}
			rows.push([Std.string(unit), Std.string(index), name, Std.string(bd.opCount), kind, reason, backend,
				p == null ? "0" : Std.string(p.branches), p == null ? "0" : Std.string(p.arithmetic),
				p == null ? "0" : Std.string(p.spans.length), !typed.exists(id) ? "-" : direct.exists(id) ? "yes" : "guarded",
				p == null ? "0" : Std.string(p.regions), p == null ? "0" : Std.string(p.regionOps), features.join(","),
				reasonMixed, Std.string(pathOps)].join("\t"));
		}
		File.saveContent(prefix + ".coverage.tsv", rows.join("\n") + "\n");
		Sys.println('mixedBundles=$bundles mixedBytes=$bytes auxBundles=$auxBundles auxBytes=$auxBytes bodies=${rows.length-1} typedBytes=${instanceBytes+auxBytes}');
		module.dispose();
	}
}
