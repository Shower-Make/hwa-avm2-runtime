package;

import sys.io.File;
import swf.SwfMemoryDisplayHost;
import swf.SwfLoader;
import swf.SwfMovieClipInstance;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Object;
import swf.avm2.jit.SwfAbcToHlJit;

private class CompareSession {
	final vm:SwfAvm2Runtime;
	final module:SwfAbcModule;
	final targets = new Map<String, SwfAvm2Object>();
	final root:SwfMovieClipInstance;
	final sub:SwfMovieClipInstance;
	final mode:String;

	public function new(mode:String) {
		this.mode = mode;
		activate();
		var movie = SwfLoader.load(File.getBytes("testing/as3/FlashVmCompare.swf"));
		module = SwfAbcModule.forMovie(movie);
		var backend = new SwfMemoryDisplayHost();
		root = new SwfMovieClipInstance(movie, backend);
		sub = new SwfMovieClipInstance(movie, backend);
		// A detached new MovieClip() in the projector reports currentFrame 0
		// and totalFrames 1. The timeline adapter exposes its index plus one.
		// These fixtures have no timeline advancement or placement lookups.
		@:privateAccess root.currentFrame = -1;
		@:privateAccess sub.currentFrame = -1;
		vm = new SwfAvm2Runtime(movie, module, 37, true);
		vm.jitEnabled = mode != "tape";
		vm.instructionLimit = 0x3FFFFFFF;
		vm.initAllScripts();

		function make(name:String):SwfAvm2Object {
			var obj = vm.instantiateByName(name);
			if (obj == null) throw 'Missing class $name';
			vm.pinHostObject(obj);
			return obj;
		}
		var numeric = make("VmShootout");
		var clip = make("DynamicClipBench");
		clip.clip = root;
		if (clip.uiPeer != null) clip.uiPeer.bindClipNode(root.node);
		clip.invalidateJitHeader();
		// A programmatic MovieClip has no document-class linkage.
		var child = new SwfAvm2Object(vm, sub, null, "flash.display.MovieClip");
		if (clip.get("currentFrame") != 0 || clip.get("totalFrames") != 1 ||
			child.get("currentFrame") != 0 || child.get("totalFrames") != 1) throw "Unexpected detached frame state";
		vm.pinHostObject(child);
		var bind = clip.classInfo.methods["bindSubClip"];
		vm.executeMethodInUnit(clip, bind.unitIndex, bind.methodIndex, [child]);
		var frames = make("FrameWorkload");
		bind = frames.classInfo.methods["bind"];
		vm.executeMethodInUnit(frames, bind.unitIndex, bind.methodIndex, [clip]);
		targets["benchObjects"] = targets["benchSelfSlots"] = numeric;
		targets["runTimelineFrameLoop"] = clip;
		targets["oneStepAtATime"] = targets["dispatchFrames"] = frames;
		targets["literals"] = make("JitHotProbe");
	}

	function activate():Void {
		SwfAbcToHlJit.enableMixedJit = mode == "jit";
	}

	// Profile a single warm invocation with --stats. Direct PIC calls
	// bypass the per-method counters and must be reported separately.
	function counters():Array<Int> {
		var typed = 0, mixed = 0, callbacks = 0;
		function addMixed(jit:swf.avm2.jit.SwfMixedJit) {
			if (jit != null) for (p in jit.plans) {
				mixed += p.entries;
				callbacks += p.callbacks;
			}
		}
		for (group in module.classesByUnit) if (group != null) for (cls in group) {
			for (b in [cls.jitModule, cls.auxJitModule]) if (b != null)
				for (m in b.methods) if (!m.isSyntheticSuper) typed += m.entries;
			addMixed(cls.mixedJitModule);
		}
		for (unit in module.units) if (unit != null) addMixed(unit.unitMixedJit);
		return [vm.arenaEntries, typed, vm.jitPicEntries, mixed, callbacks,
			vm.mixedSparseClipSkips, vm.clipReadHits, vm.clipWriteHits, vm.clipDynamicWriteHits];
	}

	public function run(name:String, n:Int, seed:Dynamic, sample:Int, stats:Bool):Int {
		activate();
		var obj = targets[name];
		var method = obj.classInfo.methods[name];
		var args:Array<Dynamic> = [n, seed];
		var gas = vm.totalInstructionsExecuted;
		var before = stats && sample == 7 ? counters() : null;
		var start = haxe.Timer.stamp();
		var value:Int = vm.executeMethodInUnit(obj, method.unitIndex, method.methodIndex, args);
		var ms = (haxe.Timer.stamp() - start) * 1000;
		if (vm.errorCount != 0 || vm.warningCount != 0) throw 'Runtime diagnostics $name $mode';
		if (before != null) {
			var after = counters();
			var deltas = [for (i in 0...after.length) after[i] - before[i]];
			Sys.println([name, mode, Std.string(n), Std.string(value),
				Std.string(vm.totalInstructionsExecuted - gas), deltas.join(",")].join(","));
		} else if (!stats) {
			Sys.println([name, mode, Std.string(n), Std.string(sample), Std.string(value),
				Std.string(vm.totalInstructionsExecuted - gas), Std.string(ms)].join(","));
		}
		return value;
	}

	public function dispose():Void {
		vm.dispose();
		root.dispose();
		sub.dispose();
		module.dispose();
	}
}

class SwfAvm2FlashCompare {
	static function main():Void {
		for (arg in Sys.args()) if (StringTools.startsWith(arg, "--expect-whole-abi=")) {
			var expected = Std.parseInt(arg.substr("--expect-whole-abi=".length));
			var actual = swf.avm2.jit.SwfSljitNative.getWholeAbiVersion();
			if (expected != actual)
				throw 'WholeJIT ABI mismatch: expected $expected, native library reports $actual';
		}
		if (!sys.FileSystem.exists("testing/as3/FlashVmCompare.swf")) {
			Sys.println("[SKIP] Flash-compatible comparison fixture is not tracked. Supply testing/as3/FlashVmCompare.swf to run this fixture-based test.");
			return;
		}
		var modes = ["tape", "typed", "jit"];
		var sessions = [for (m in modes) new CompareSession(m)];
		var stats = Sys.args().contains("--stats");
		if (stats)
			Sys.println("name,mode,n,checksum,instructions,arena,typed,pic,mixed,mixedCallbacks,sparseSkips,clipReads,clipWrites,clipDynWrites");
		else
			Sys.println("name,mode,n,sample,checksum,instructions,ms");
		function check(name:String, n:Int, seed:Dynamic):Void {
			var checksum:Null<Int> = null;
			for (r in 0...8) for (k in 0...sessions.length) {
				var result = sessions[(k + r) % sessions.length].run(name, n, seed, r, stats);
				if (checksum != null && checksum != result) throw 'Checksum mismatch $name $result vs $checksum';
				checksum = result;
			}
		}
		check("benchObjects", 500000, 7);
		check("benchSelfSlots", 500000, 7);
		check("runTimelineFrameLoop", 50000, 7);
		check("oneStepAtATime", 10000, 7);
		check("dispatchFrames", 10000, 7);
		check("literals", 10000, "data");
		for (s in sessions) s.dispose();
	}
}
