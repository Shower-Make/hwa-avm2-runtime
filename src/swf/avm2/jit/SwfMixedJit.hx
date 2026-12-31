package swf.avm2.jit;

#if hl
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;
import swf.avm2.jit.SwfMixedOps.MixedStep;

/**
 * Separate ABI for methods with dynamic values. SLJIT owns the control flow
 * and arithmetic. Bound host actions operate on the live AVM2 arena, keeping
 * object references visible to GC across nested calls. Never publish this
 * bundle to the native object vtable or to a direct call cache.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfMixedJit {
	// Private to the mixed callback ABI. The call is still uncharged.
	public static inline var RESUME_CALL = 7;
	public static inline var IMPLICIT_THROW = 8;
	public static inline var MAX_BODY_OPS = 16384;
	public static var onReject:Null<(Avm2DecodedBody,String)->Void>;
	public static inline function reject(body:Avm2DecodedBody, reason:String):Bool {
		if (onReject != null) onReject(body, reason);
		return false;
	}
	public static var enableRegions = true;
	public final bundle:SwfClassJitBundle;
	public final plans:Array<MixedPlan>;

	function new(bundle:SwfClassJitBundle, plans:Array<MixedPlan>) {
		this.bundle = bundle;
		this.plans = plans;
	}

	// Avoid eager class compilation for the many constant-only class initializers.
	// The normal verifier and lowering pass still decide whether to accept a body.
	public static function mayCompute(body:Avm2DecodedBody):Bool {
		if (body.opCount < 3 || body.opCount > MAX_BODY_OPS) return false;
		for (pc in 0...body.opCount) {
			var op = body.tape[pc<<2];
			if (op == Op.JUMP || op == Op.SWITCH || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL
				|| op == Op.CONVERT_BOOL || (op >= Op.OP_NEG && op <= Op.OP_SIGN16)) return true;
		}
		return false;
	}

	/**
	 * Runtime profitability gate for top-level lazy Tier-2 compilation on timeline/host-attached clips.
	 * Straight-line `<iinit>` frame-script registrars and loop-free glue scripts with < 4 arithmetic ops
	 * run faster in zero-FFI `FastTape` (`IC_CLIP_CALL` / `IC_REC_CTRL_CALL`) without C<->Haxe boundary bounce.
	 */
	public static function isProfitableLazyClipEntry(body:Avm2DecodedBody, isInitializer:Bool):Bool {
		var n = body.opCount;
		if (n < 3 || n > MAX_BODY_OPS) return false;
		var tape = body.tape;
		var arith = 0;
		for (pc in 0...n) {
			var base = pc << 2;
			var op = tape[base];
			if (op == Op.JUMP) {
				if (tape[base + 1] <= pc) return true;
			} else if (op == Op.INCR_LOCAL || op == Op.DECR_LOCAL || (op >= Op.OP_NEG && op <= Op.OP_SIGN16)
				|| (op >= Op.MOPS_LI8 && op <= Op.MOPS_SF64)) {
				if (++arith >= 4 && !isInitializer) return true;
			}
		}
		return false;
	}

	public static function compile(module:SwfAbcModule, cls:AbcClassInfo):Null<SwfMixedJit> {
		var plans:Array<MixedPlan> = [];
		var seen = new Map<Int, Bool>();
		function candidate(body:Avm2DecodedBody, label:String, isStatic:Bool, initializer:Bool):Void {
			if (body == null || seen.exists(body.globalBodyId)) return;
			var id = body.globalBodyId;
			if ((cls.jitModule != null && cls.jitModule.getJitSlot(id) >= 0)
				|| (cls.auxJitModule != null && cls.auxJitModule.getJitSlot(id) >= 0)) return;
			seen.set(id, true);
			if (body.opCount < 2 || body.opCount > MAX_BODY_OPS) {
				reject(body, "size");
				return;
			}
			if ((body.needsArguments && body.needsRest)
				|| body.numRegs < body.paramCount + (body.needsArguments || body.needsRest ? 2 : 1)) return;
			if (initializer && isStatic && !mayCompute(body)) {
				reject(body, "no-native-work");
				return;
			}
			var plan = new MixedPlan(label, body, isStatic, initializer);
			var allowZeroWork = !(initializer && isStatic) && SwfMixedJit.enableRegions;
			if (plan.lower(allowZeroWork) && validClosures(module, plan)) {
				if (plan.branches + plan.arithmetic == 0 && !SwfWholeJit.canLowerPlan(module, cls, plan)) {
					reject(body, "no-native-work");
					return;
				}
				plans.push(plan);
			}
		}
		for (isStatic in [false, true]) for (kind in 0...3) {
			var methods = switch (kind) {
				case 1: isStatic ? cls.staticGetters : cls.getters;
				case 2: isStatic ? cls.staticSetters : cls.setters;
				default: isStatic ? cls.staticMethods : cls.methods;
			};
			for (name => trait in methods) {
				var localName = trait.name;
				var isPrivOrProt = StringTools.startsWith(name, "priv:") || StringTools.startsWith(name, "prot:");
				if (trait.unitIndex != cls.unitIndex || (!isPrivOrProt && (name.indexOf(":") >= 0 || name.indexOf(".") >= 0))
					|| @:privateAccess SwfAbcToHlJit.isDeferredEntryName(module, !isStatic && cls.isSubtypeOf("flash.display.DisplayObject"), localName))
					continue;
				if (kind == 0 && (isStatic ? cls.staticGetters.exists(localName) || cls.staticSetters.exists(localName)
					: cls.getters.exists(localName) || cls.setters.exists(localName)))
					continue;
				var label = kind == 0 ? localName : (kind == 1 ? "get " : "set ") + localName;
				candidate(module.getDecodedBody(trait.unitIndex, trait.methodIndex), label, isStatic, false);
			}
		}
		// These are direct method identities, never callable traits or vtable entries.
		candidate(module.getDecodedBody(cls.unitIndex, cls.iinitMethodIndex), "<iinit>", false, true);
		candidate(module.getDecodedBody(cls.unitIndex, cls.cinitMethodIndex), "<cinit>", true, true);
		if (plans.length == 0)
			return null;
		var bundle = new SwfClassJitBundle([for (p in plans) p.method], [], []);
		if (!SwfSljitNative.tryCompileBundle(bundle))
			return null;
		bundle.wholeCompanion = SwfWholeJit.compilePlansForBundle(module, cls, plans, true);
		return new SwfMixedJit(bundle, plans);
	}

	public static function compileUnit(module:SwfAbcModule, unitIndex:Int):Null<SwfMixedJit> {
		var unit = unitIndex >= 0 && unitIndex < module.units.length ? module.units[unitIndex] : null;
		if (unit == null) return null;
		var owned = new Map<Int, Bool>();
		if (unitIndex < module.classesByUnit.length && module.classesByUnit[unitIndex] != null) {
			for (cls in module.classesByUnit[unitIndex]) {
				if (cls == null || cls.isInterface) continue;
				var ib = module.getDecodedBody(cls.unitIndex, cls.iinitMethodIndex);
				if (ib != null) owned.set(ib.globalBodyId, true);
				var cb = module.getDecodedBody(cls.unitIndex, cls.cinitMethodIndex);
				if (cb != null) owned.set(cb.globalBodyId, true);
				for (traits in [cls.methods, cls.getters, cls.setters, cls.staticMethods, cls.staticGetters, cls.staticSetters])
					for (_ => t in traits) {
						var tb = module.getDecodedBody(t.unitIndex, t.methodIndex);
						if (tb != null) owned.set(tb.globalBodyId, true);
					}
			}
		}
		var plans:Array<MixedPlan> = [];
		var seen = new Map<Int, Bool>();
		function candidate(body:Avm2DecodedBody, label:String):Void {
			if (body == null || owned.exists(body.globalBodyId) || seen.exists(body.globalBodyId)) return;
			seen.set(body.globalBodyId, true);
			if (body.opCount < 2 || body.opCount > MAX_BODY_OPS) {
				reject(body, "size");
				return;
			}
			if ((body.needsArguments && body.needsRest)
				|| body.numRegs < body.paramCount + (body.needsArguments || body.needsRest ? 2 : 1)) return;
			var plan = new MixedPlan(label, body, false, false);
			var allowZeroU = SwfMixedJit.enableRegions;
			if (plan.lower(allowZeroU) && validClosures(module, plan)) {
				if (plan.branches + plan.arithmetic == 0 && !SwfWholeJit.canLowerPlan(module, null, plan)) {
					reject(body, "no-native-work");
					return;
				}
				plans.push(plan);
			}
		}
		for (def in module.scripts) {
			if (def == null || def.unitIndex != unitIndex) continue;
			for (kind in 0...3) {
				var list = kind == 0 ? def.globalMethods : (kind == 1 ? def.globalGetters : def.globalSetters);
				for (t in list) {
					if (t.unitIndex != unitIndex || t.name.indexOf(":") >= 0 || t.name.indexOf(".") >= 0
						|| @:privateAccess SwfAbcToHlJit.isDeferredEntryName(module, false, t.name)) continue;
					var label = kind == 0 ? "global." + t.name : (kind == 1 ? "get global." : "set global.") + t.name;
					candidate(module.getDecodedBody(t.unitIndex, t.methodIndex), label);
				}
			}
		}
		var totalMethods = unit.abc.methodTypes.length;
		for (m in 0...totalMethods) {
			if (!unit.bodies.exists(m)) continue;
			var hostBody = module.getDecodedBody(unitIndex, m);
			if (hostBody == null) continue;
			for (pc in 0...hostBody.opCount) {
				var idx = pc << 2;
				if (hostBody.tape[idx] == Op.NEW_FUNCTION && hostBody.tape[idx + 1] == unitIndex) {
					var targetIdx = hostBody.tape[idx + 2];
					var targetBody = module.getDecodedBody(unitIndex, targetIdx);
					if (targetBody != null)
						candidate(targetBody, targetBody.debugName);
				}
			}
		}
		if (plans.length == 0) return null;
		var bundle = new SwfClassJitBundle([for (p in plans) p.method], [], []);
		if (!SwfSljitNative.tryCompileBundle(bundle)) return null;
		bundle.wholeCompanion = SwfWholeJit.compilePlansForBundle(module, null, plans, false);
		return new SwfMixedJit(bundle, plans);
	}

	public static function getOrCompileLazyWhole(module:SwfAbcModule, cls:AbcClassInfo, body:Avm2DecodedBody, isStatic:Bool = false, isInitializer:Bool = false):Null<MixedPlan> {
		if (cls == null || cls.isInterface || body == null) return null;
		var gid = body.globalBodyId;
		var key = isStatic ? (gid | 0x40000000) : gid;
		if (cls.lazyWholePlans != null && cls.lazyWholePlans.exists(key)) {
			var existing = cls.lazyWholePlans.get(key);
			body.lazyWholePlan = existing;
			return existing;
		}
		if (cls.lazyWholeTried != null && cls.lazyWholeTried.exists(key)) {
			return null;
		}
		if (cls.lazyWholeTried == null) cls.lazyWholeTried = new Map();
		cls.lazyWholeTried.set(key, true);
		if ((cls.jitModule != null && cls.jitModule.getJitSlot(gid) >= 0)
			|| (cls.auxJitModule != null && cls.auxJitModule.getJitSlot(gid) >= 0)
			|| body.opCount < 2 || body.opCount > MAX_BODY_OPS || (body.needsArguments && body.needsRest)
			|| body.numRegs < body.paramCount + (body.needsArguments || body.needsRest ? 2 : 1)) {
			return null;
		}
		var plan = new MixedPlan(body.debugName, body, isStatic, isInitializer);
		if (!plan.verifyOnly()) {
			return null;
		}
		var wb = SwfWholeJit.compilePlansForBundle(module, cls, [plan], false);
		if (wb == null || plan.wholeCompiled == null) {
			body.mixedHeat = -0x3FFFFFFF;
			return null;
		}
		if (cls.lazyWholeBundles == null) cls.lazyWholeBundles = [];
		cls.lazyWholeBundles.push(wb);
		if (cls.lazyWholePlans == null) cls.lazyWholePlans = new Map();
		cls.lazyWholePlans.set(key, plan);
		body.lazyWholePlan = plan;
		return plan;
	}

	static function validClosures(module:SwfAbcModule, plan:MixedPlan):Bool {
		var body = plan.method.body;
		for (pc in 0...body.opCount) {
			var idx = pc << 2;
			if (plan.steps[pc] != null && body.tape[idx] == Op.NEW_FUNCTION
				&& !module.hasMethodBody(body.unitIndex, body.tape[idx + 2])) return false;
		}
		return true;
	}

	public function run(vm:SwfAvm2Runtime, slot:Int):Void {
		var plan = plans[slot];
		var frame = vm.current;
		for (a in plan.inputs) {
			var tag = vm.vTags[frame.regBase + a];
			if (tag != plan.localTags[a] && !(tag == V.TAG_INT && plan.localTags[a] == V.TAG_FLOAT)) {
				vm.executeTape(frame, plan.method.body);
				return;
			}
		}
		if (plan.casts.length != 0 && !canCast(vm, plan)) {
			plan.castMisses++;
			vm.executeTape(frame, plan.method.body);
			return;
		}
		if (plan.entryScope) {
			// Keep partial-budget failures on the exact originating instruction.
			if (vm.remaining < 2) {
				vm.executeTape(frame, plan.method.body);
				return;
			}
			vm.ensureScopeCapacity(vm.scopeTop+2);
			vm.sVals[vm.scopeTop] = frame.receiver;
			vm.sWith[vm.scopeTop++] = 0;
			vm.remaining -= 2;
			vm.totalInstructionsExecuted += 2;
		}
		var ctx = frame.mixedContext;
		if (ctx == null)
			frame.mixedContext = ctx = new MixedInvocation(vm);
		ctx.plan = plan;
		var buf = ctx.state;
		var depth = frame.depth - 1;
		for (a in plan.inputs)
			buf.setF64((SwfMixedRegions.BASE + a) << 3, vm.vNums[frame.regBase + a]);
		ctx.tags.setI32(SwfMixedRegions.RETURN_SLOT << 2, 0);
		buf.setI32(0, vm.remaining);
		buf.setI32(4, depth);
		buf.setI32(8, 0);
		// MixedInvocation uses per-frame ctx.state (never vm.jitVmState) and catches all Haxe
		// exceptions inside MixedInvocation.host, allowing nested Typed/Closure SLJIT fast paths.
		SwfSljitNative.rawInvokeBundle(bundle.sljitHandle, slot, ctx.tags, buf, buf, buf, 0, buf, buf, buf, ctx.callback);
		ctx.plan = null;
		plan.entries++;
		ctx.syncGas();
		var trap = buf.getI32(8);
		if (trap == 1 && !ctx.hostLimit)
			frame.curPc = Std.int(buf.getF64(SwfMixedRegions.END_PC_SLOT << 3)) + buf.getI32(0);
		ctx.hostLimit = false;
		if (trap == RESUME_CALL) {
			plan.callResumes++;
			vm.executeTapeWithTrap(frame, plan.method.body, frame.curPc);
			return;
		}
		if (trap == 6 || trap == IMPLICIT_THROW) {
			var error = ctx.error;
			ctx.error = null;
			// Unwind inner direct frames once and resume at a matched handler if present.
			var pc = vm.enterHandler(frame, plan.method.body, error);
			plan.handlerResumes++;
			vm.executeTapeWithTrap(frame, plan.method.body, pc);
			return;
		}
		if (trap != 0)
			vm.raiseJitTrap(trap, depth);

		var tag = ctx.tags.getI32(SwfMixedRegions.RETURN_SLOT << 2);
		if (tag != 0) {
			vm.retTag = tag;
			vm.retNum = buf.getF64(SwfMixedRegions.RETURN_SLOT << 3);
			vm.retObj = null;
		}
	}

	// Do not initialize exports, invoke accessors, or resolve a host class
	// speculatively. Check the active VM on every call, including after restore.
	static function canCast(vm:SwfAvm2Runtime, plan:MixedPlan):Bool {
		var recv = vm.current.receiver;
		if (vm.host != null || vm.uiContext != null || vm.current.outerScopes.length != 0
			|| recv == null || recv.clip != null
			|| recv.disposed || recv.classInfo == null || vm.global.hasInstanceAccessors) return false;
		var body = plan.method.body;
		for (a in plan.casts) {
			var name = body.nameLocals[a];
			if (recv.has(name) || vm.nativeMethod(recv, name) != null || vm.global.has(name)
				|| vm.module.scriptForExport.exists(name)) return false;
			var cls = recv.classInfo;
			while (cls != null) {
				if (cls.staticSlotsByName.exists(name) || cls.staticMethods.exists(name)
					|| cls.staticGetters.exists(name) || cls.staticSetters.exists(name)) return false;
				cls = cls.superClass;
			}
			var pkgs = body.namePackages[a];
			if (pkgs != null) for (pkg in pkgs)
				if (pkg != "" && vm.module.scriptForExport.exists(pkg + "." + name)) return false;
			var value = vm.classObjects.get(name);
			if (value != null && (value.classInfo != null || value.classIndex != null || value.className != name)) return false;
		}
		return true;
	}
}

typedef Span = {
	var visits:Int;
	final start:Int;
	final end:Int;
	final guardPc:Int;
	final receiver:Int;
	final implicitTail:Bool;
	var selfLoop:Bool;
	var loopBody:Null<Span>;
	final write:Null<(SwfAvm2Runtime, Int, Float) -> Void>;
	final load:Array<Int>;
	final save:Array<Int>;
	var compiled:Null<(SwfAvm2Runtime, Int, hl.Bytes, MixedInvocation) -> Float>;
}

/** Reuse only at the same arena depth. Nested calls have separate frames. */
@:access(swf.avm2.SwfAvm2Runtime)
class MixedInvocation {
	final vm:SwfAvm2Runtime;
	public var plan:Null<MixedPlan>;
	public final state = new hl.Bytes((SwfMixedRegions.BASE + 31) * 8);
	public final tags = new hl.Bytes((SwfMixedRegions.BASE + 31) * 4);
	public final callback:(Int, Int, Float, Float) -> Float;
	public var error:Dynamic;
	public var hostLimit:Bool = false;

	public function new(vm:SwfAvm2Runtime) {
		this.vm = vm;
		callback = host;
	}

	public inline function syncGas():Void {
		var left = state.getI32(0);
		// A pure block charges as a unit. Stop counting at the first
		// over-budget instruction, exactly as the tagged stack does.
		if (left < -1) left = -1;
		vm.totalInstructionsExecuted += vm.remaining - left;
		vm.remaining = left;
	}

	public function stepTail(spanEnd:Int, pc:Int, stack:Int):Float {
		var frame = vm.current;
		var out = 0.0;
		while (pc < spanEnd) {
			var step = plan.steps[pc];
			var hot = step.hot;
			if (hot != null && vm.remaining >= hot.width
				&& (hot.field == null || SwfMixedOps.readSlot(vm, frame.receiver, stack + plan.heights[pc], hot.field))
				&& (hot.lexSite == null || SwfMixedOps.tryFastLex(vm, frame, stack + plan.heights[pc], hot.lexSite))) {
				pc += hot.width;
				frame.curPc = pc - 1;
				vm.totalInstructionsExecuted += hot.width;
				vm.remaining -= hot.width;
				frame.sp = stack + plan.heights[pc - 1];
				if (hot.action != null) hot.action(vm, frame.sp);
				plan.hotOps += hot.width;
				if (hot.field != null) plan.fieldHits++;
				continue;
			}
			frame.curPc = pc;
			vm.totalInstructionsExecuted++;
			if (--vm.remaining < 0) {
				hostLimit = true;
				state.setI32(8, 1);
				break;
			}
			var sp = stack + plan.heights[pc++];
			frame.sp = sp;
			if (step.action != null)
				step.action(vm, sp);
			if (step.read != null)
				out = step.read(vm, sp, state);
		}
		return out;
	}

	public function host(_:Int, index:Int, value:Float, unused:Float):Float {
		plan.callbacks++;
		var span = plan.spans[index];
		var frame = vm.current;
		var stack = frame.stackBase;
		var out = 0.0;
		syncGas();
		try {
			for (a in span.load) {
				var dst = frame.regBase + a;
				vm.vTags[dst] = plan.localTags[a];
				vm.vNums[dst] = state.getF64((SwfMixedRegions.BASE + a) << 3);
				vm.vObjs[dst] = null;
			}
			if (span.write != null)
				span.write(vm, stack + plan.heights[span.start - 1], value);
			var spanLen = span.end - span.start;
			var guardPc = span.guardPc;
			do {
				stack = frame.stackBase;
				if (span.visits < SwfMixedHot.THRESHOLD && ++span.visits == SwfMixedHot.THRESHOLD)
					SwfMixedHot.prepareSpan(plan, span);
				if (span.compiled != null && vm.remaining >= spanLen) {
					out = span.compiled(vm, stack, state, this);
				} else {
					var pc = span.start;
					while (pc < span.end) {
						if (pc == guardPc) {
							var slot = stack + span.receiver;
							plan.callChecks++;
							if (vm.vTags[slot] == V.TAG_OBJ && (Std.isOfType(vm.vObjs[slot], SwfAvm2Function)
								|| Reflect.isFunction(vm.vObjs[slot]))) {
								frame.curPc = pc;
								frame.sp = stack + plan.heights[pc];
								var fn = span.implicitTail ? Std.downcast(vm.vObjs[slot], SwfAvm2Function) : null;
								var cb = fn == null ? null : @:privateAccess fn.nativeCall;
								var abcClosure = cb == null && fn != null && fn.runtime == vm && fn.methodIndex != null;
								if ((cb == null && !abcClosure) || vm.remaining <= 0) {
									// Keep ambiguous calls, branch joins and budget failures on tape.
									state.setI32(8, SwfMixedJit.RESUME_CALL);
									state.setI32(0, vm.remaining);
									return 0.;
								}
								// A wrapped native function or ABC closure in this slot always takes
								// the one-input layout. The value below it stays live until return.
								var argc = frame.sp - slot - 1;
								vm.remaining--;
								vm.totalInstructionsExecuted++;
								pc++;
								stack++;
								plan.implicitCalls++;
								if (cb != null) {
									frame.sp = slot;
									SwfMixedOps.callNative(vm, cb, slot+1, argc, slot);
								} else {
									SwfMixedOps.callImplicitAbc(vm, fn, slot+1, argc, slot);
								}
								continue;
							}
						}
						var step = plan.steps[pc];
						var hot = step.hot;
						if (hot != null && vm.remaining >= hot.width
							&& (hot.field == null || SwfMixedOps.readSlot(vm, frame.receiver, stack + plan.heights[pc], hot.field))
							&& (hot.lexSite == null || SwfMixedOps.tryFastLex(vm, frame, stack + plan.heights[pc], hot.lexSite))) {
							pc += hot.width;
							frame.curPc = pc-1;
							vm.totalInstructionsExecuted += hot.width;
							vm.remaining -= hot.width;
							frame.sp = stack + plan.heights[pc-1];
							if (hot.action != null) hot.action(vm, frame.sp);
							plan.hotOps += hot.width;
							if (hot.field != null) plan.fieldHits++;
							continue;
						}
						frame.curPc = pc;
						vm.totalInstructionsExecuted++;
						if (--vm.remaining < 0) {
							hostLimit = true;
							state.setI32(8, 1);
							break;
						}
						var sp = stack + plan.heights[pc++];
						frame.sp = sp;
						if (step.action != null)
							step.action(vm, sp);
						if (step.read != null)
							out = step.read(vm, sp, state);
					}
				}
			} while (span.selfLoop && out != 0.0 && state.getI32(8) == 0);
			if (span.selfLoop && state.getI32(8) == 0)
				out = 0.0;
			var lb = span.loopBody;
			if (lb != null && out != 0.0 && state.getI32(8) == 0) {
				var lbLen = lb.end - lb.start;
				while (out != 0.0 && state.getI32(8) == 0) {
					stack = frame.stackBase;
					if (lb.visits < SwfMixedHot.THRESHOLD && ++lb.visits == SwfMixedHot.THRESHOLD)
						SwfMixedHot.prepareSpan(plan, lb);
					if (lb.compiled != null && vm.remaining >= lbLen)
						lb.compiled(vm, stack, state, this);
					else
						stepTail(lb.end, lb.start, stack);
					if (state.getI32(8) != 0)
						break;
					stack = frame.stackBase;
					if (span.visits < SwfMixedHot.THRESHOLD && ++span.visits == SwfMixedHot.THRESHOLD)
						SwfMixedHot.prepareSpan(plan, span);
					if (span.compiled != null && vm.remaining >= spanLen)
						out = span.compiled(vm, stack, state, this);
					else
						out = stepTail(span.end, span.start, stack);
				}
				if (state.getI32(8) == 0)
					out = 0.0;
			}
			for (a in span.save)
				state.setF64((SwfMixedRegions.BASE + a) << 3, vm.vNums[frame.regBase + a]);
		} catch (e:Dynamic) {
			// Never unwind through the SLJIT trampoline or replay a partial call.
			error = e;
			state.setI32(8, stack == frame.stackBase ? 6 : SwfMixedJit.IMPLICIT_THROW);
		}
		state.setI32(0, vm.remaining);
		return out;
	}
}

@:access(swf.avm2.SwfAvm2Runtime)
class MixedPlan {
	public final method:SwfRegMethod;
	public final isStatic:Bool;
	public final heights:Array<Int> = [];
	public final steps:Array<MixedStep> = [];
	public final spans:Array<Span> = [];
	public final inputs:Array<Int> = [];
	public final localTags:Array<Int> = [];
	public var casts:Array<Int> = [];
	public var regions:Int = 0;
	public var regionOps:Int = 0;
	public var forwarded:Int = 0;
	public var arithmetic:Int = 0;
	public var foldedBits:Int = 0;
	public var foldedIntegers:Int = 0;
	public var entryScope:Bool = false;
	public var branches:Int = 0;
	public var guardedCalls:Int = 0;
	public var entries:Int = 0;
	public var callbacks:Int = 0;
	public var castMisses:Int = 0;
	public var hotGroups:Int = 0;
	public var hotOps:Int = 0;
	public var fieldHits:Int = 0;
	public var handlerResumes:Int = 0;
	public var callChecks:Int = 0;
	public var callResumes:Int = 0;
	public var implicitCalls:Int = 0;

	public final initializer:Bool;
	public var wholeCompiled:Null<swf.avm2.jit.SwfWholeJit.WholeMethodCompiled> = null;
	public var wholeGroupMethods:Null<Array<swf.avm2.jit.SwfWholeJit.WholeMethodCompiled>> = null;
	public var wholeCastVerifiedVmId:Int = -1;
	public var wholeCastVerifiedGen:Int = -1;
	public var wholeCastVerifiedGuardKey:Int = -1;
	public var wholeCastVerifiedClip:Null<swf.SwfMovieClipInstance> = null;
	public var wholeCastVerifiedClipFrame:Int = -1;
	public var cachedHostModeVmId:Int = -1;
	public var cachedHostModeGen:Int = -1;
	public var cachedHostMode:Int = 0;
	public function verifyOnly():Bool {
		var targets = [for (_ in 0...method.body.opCount) false];
		return verify(targets);
	}

	public function new(name:String, body:Avm2DecodedBody, isStatic:Bool, initializer:Bool = false) {
		this.initializer = initializer;
		this.isStatic = isStatic;
		method = new SwfRegMethod(name, body.methodIndex, body, [], JitValKind.JVoid, V.TAG_NULL);
		method.hasHostOps = true;
		method.numFloatRegs = 3;
		method.numIntRegs = 2;
	}

	inline function emit(op:Int, d:Int = 0, a:Int = 0, b:Int = 0):Void {
		var code = method.code;
		code.push(op);
		code.push(d);
		code.push(a);
		code.push(b);
	}

	function addSpan(start:Int, end:Int, write:Null<(SwfAvm2Runtime, Int, Float) -> Void>, native:Null<SwfMixedRegions>):Span {
		var load = [], save = [];
		var guardPc = -1;
		for (p in start...end) {
			if (steps[p] != null && steps[p].guardReceiver) {
				guardPc = p;
				break;
			}
		}
		var receiver = guardPc >= 0 ? heights[guardPc] - steps[guardPc].pops + 1 : -1;
		if (native != null && (native.nativeReads | native.nativeWrites) != 0) {
			// The continuation can read locals not used by this span.
			if (receiver >= 0) for (a in 1...method.body.numRegs)
				if ((native.nativeWrites & (1 << a)) != 0) load.push(a);
			var t = method.body.tape;
			for (pc in (write == null ? start : start - 1)...end) {
				var off = pc << 2;
				var a = t[off + 1];
				var op = t[off];
				var update = op == Op.INCR_LOCAL || op == Op.DECR_LOCAL;
				if ((op == Op.GET_LOCAL || update) && pc >= start && (native.nativeWrites & (1 << a)) != 0
					&& native.initialized(pc, a) && save.indexOf(a) < 0 && load.indexOf(a) < 0)
					load.push(a);
				if ((op == Op.SET_LOCAL || (update && pc < start)) && ((native.nativeReads | native.nativeWrites) & (1 << a)) != 0
					&& save.indexOf(a) < 0)
					save.push(a);
			}
		}
		emit(R.HOST_OP_F, 1, spans.length << 8, write == null ? 0 : 1);
		// Only shift the stack for a terminal host span. No later branch,
		// exception edge or native region may observe the extra slot.
		var implicitTail = receiver == 1 && method.body.handlers.length == 0
			&& steps[end-1].returns && method.body.tape[(end-1)<<2] != Op.THROW;
		if (implicitTail) for (pc in (guardPc+1)...end)
			if (heights[pc] >= method.body.maxStack) { implicitTail = false; break; }
		var span:Span = {
			visits: 0,
			start: start,
			end: end,
			guardPc: guardPc,
			receiver: receiver,
			implicitTail: implicitTail,
			selfLoop: false,
			loopBody: null,
			write: write,
			load: load,
			save: save,
			compiled: null
		};
		spans.push(span);
		return span;
	}

	// The tape also accepts a legacy call with no receiver when it sees
	// a callable in that slot. Prove an unambiguous receiver on this basic
	// block, otherwise require a runtime check before the call.
	function fixedReceiver(pc:Int, targets:Array<Bool>):Bool {
		var tape = method.body.tape;
		var position = heights[pc] - tape[(pc<<2)+1] - 1;
		while (pc > 0 && !targets[pc]) {
			var prev = steps[--pc];
			if (prev == null || prev.returns || prev.target >= 0) return false;
			if (heights[pc] - prev.pops <= position) {
				return switch tape[pc<<2] {
					case Op.PUSH_NULL, Op.PUSH_UNDEFINED, Op.GET_GLOBAL_SCOPE, Op.GET_THIS: true;
					default: false;
				}
			}
		}
		return false;
	}

	function verify(targets:Array<Bool>):Bool {
		var body = method.body;
		var n = body.opCount;
		for (handler in body.handlers)
			if (body.maxStack < 1 || handler.startPc < 0 || handler.startPc >= handler.endPc || handler.endPc > n ||
				handler.targetPc < 0 || handler.targetPc >= n) return false;
		var scopes = [for (_ in 0...n) -1];
		// Flex leaves dead jumps after terminal switch arms. Only reachable
		// instructions may contribute work, stack edges or branch fixups.
		steps.resize(n);
		for (_ in 0...n) heights.push(-1);
		var todo = [0];
		heights[0] = scopes[0] = 0;
		while (todo.length > 0) {
			var pc = todo.pop();
			var step = SwfMixedOps.bind(body, pc, initializer && !isStatic);
			if (step == null)
				return SwfMixedJit.reject(body, "unsupported-step");
			steps[pc] = step;
			if (step.target >= 0) {
				if (step.target >= n)
					return false;
				targets[step.target] = true;
				if (step.cases != null) for (to in step.cases) {
					if (to < 0 || to >= n) return false;
					targets[to] = true;
				}
				if (step.read != null)
					branches++;
			}
			if (step.nativeOp != 0)
				arithmetic++;
			var h = heights[pc] - step.pops;
			var sc = scopes[pc] + step.scope;
			if (h < 0 || h + step.pushes > body.maxStack || sc < 0 || sc > 64)
				return false;
			h += step.pushes;
			if (step.returns && h != 0)
				return false;
			var edges = step.cases != null ? step.cases.copy()
				: step.returns || (step.target >= 0 && step.read == null) ? [] : [pc + 1];
			if (step.target >= 0)
				edges.push(step.target);
			for (to in edges) {
				if (to >= n)
					return false;
				if (heights[to] < 0) {
					heights[to] = h;
					scopes[to] = sc;
					todo.push(to);
				} else if (h != heights[to] || sc != scopes[to])
					return false;
			}
		}
		for (pc in 0...n) if (steps[pc] != null && body.tape[pc<<2] == Op.CALL_STACK && !fixedReceiver(pc, targets)) {
			steps[pc].guardReceiver = true;
			guardedCalls++;
		}
		return true;
	}

	public function lower(allowZeroWork:Bool = false):Bool {
		var body = method.body;
		var n = body.opCount;
		var targets = [for (_ in 0...n) false];
		if (!verify(targets)) return false;
		// A catch may observe any preceding local assignment. Keep the arena
		// authoritative until numeric regions have exceptional-edge liveness.
		var native = SwfMixedJit.enableRegions && body.handlers.length == 0 ? new SwfMixedRegions(this, targets) : null;
		if (native != null && native.unsafeCast) native = new SwfMixedRegions(this, targets, false);
		if (native != null && guardedCalls != 0 && native.nativeWrites != 0) {
			// Only restore scratch locals that are defined on every incoming
			// path. Otherwise leave all local writes on the live VM frame.
			for (pc in 0...n) if (steps[pc] != null && steps[pc].guardReceiver) {
				for (a in 1...body.numRegs) if ((native.nativeWrites & (1 << a)) != 0 && !native.initialized(pc,a)) {
					native = null;
					break;
				}
				if (native == null) break;
			}
		}
		if (native != null) {
			arithmetic += native.extraArithmetic;
			casts = native.casts;
			regions = native.count;
			regionOps = native.instructions;
			forwarded = native.forwarded;
			if (regions > 0) for (i in 0...body.numRegs) {
				localTags.push(native.tag(i));
				if ((native.params & (1 << i)) != 0) inputs.push(i);
			}
		}
		// A host-only wrapper is never a candidate. Dynamic addition only
		// counts after both operands were verified inside a numeric region.
		if (branches + arithmetic == 0 && !allowZeroWork) return SwfMixedJit.reject(body, "no-native-work");
		var offsets = [for (_ in 0...n) -1];
		var fixups:Array<Int> = [];
		// A scope prologue immediately followed by a native region would
		// otherwise cost a callback just to store the known receiver.
		entryScope = native != null && n > 2 && native.endAt(2) > 2 && !targets[0] && !targets[1]
			&& body.tape[0] == Op.GET_THIS && body.tape[4] == Op.PUSH_SCOPE;
		var start = entryScope ? 2 : 0;
		var spanHasGuard = false;
		var write:Null<(SwfAvm2Runtime, Int, Float) -> Void> = null;
		// Registers are zeroed on entry. f0 is reserved for the unused argument.
		for (pc in 0...n) {
			if (pc < start) continue;
			var s = steps[pc];
			if (s == null) {
				start = pc + 1;
				spanHasGuard = false;
				continue;
			}
			var end = native == null ? 0 : native.endAt(pc);
			if (end > pc) {
				if (native.seedAt(pc) != 0) {
					if (start == pc) return false;
					steps[pc-1].read = (v,sp,_) -> v.vNums[sp-1];
				}
				if (start != pc || write != null)
					addSpan(start, pc, write, native);
				offsets[pc] = method.code.length >> 2;
				var result = native.emitRegion(pc, end, fixups);
				start = end;
				spanHasGuard = false;
				write = result == 0 ? null : SwfMixedOps.regionResult(heights[end] - 1, result);
				continue;
			}
			// Keep actual native work in every method. A single integer op
			// between host actions should not split a call or its return.
			if (native != null && (branches > 0 || regions > 0) && s.nativeOp != 0 && pc + 1 < n
				&& !targets[pc + 1] && native.endAt(pc + 1) <= pc + 1) {
				var merged = s.integer && branches > 0 ? SwfMixedOps.bitAction(body.tape[pc << 2]) : null;
				if (merged != null) foldedBits++;
				else if (branches > 0 || arithmetic > 1) {
					merged = s.integer ? SwfMixedOps.integerAction(body.tape, pc << 2)
						: SwfMixedOps.floatAction(body.tape, pc << 2);
					if (merged != null) foldedIntegers++;
				}
				if (merged != null) {
					steps[pc] = s = merged;
					arithmetic--;
				}
			}
			if (pc == start)
				offsets[pc] = method.code.length >> 2;
			if (s.guardReceiver)
				spanHasGuard = true;
			if (!s.returns && s.target < 0 && s.nativeOp == 0 && !targets[pc + 1]
				&& !(spanHasGuard && steps[pc + 1].guardReceiver))
				continue;
			var spanStart = start;
			var prevWrite = write;
			var emittedSpan = addSpan(spanStart, pc + 1, prevWrite, native);
			start = pc + 1;
			spanHasGuard = false;
			write = null;
			if (s.returns) {
				emit(R.RET_VOID);
			} else if (s.target >= 0) {
				if (s.read != null && s.cases == null && prevWrite == null
					&& emittedSpan.guardPc < 0 && emittedSpan.load.length == 0 && emittedSpan.save.length == 0
					&& offsets[spanStart] == (method.code.length >> 2) - 1) {
					if (s.target == spanStart) {
						emittedSpan.selfLoop = true;
					} else if (spans.length >= 2) {
						var prevSpan = spans[spans.length - 2];
						if (prevSpan.end == spanStart && s.target == prevSpan.start && !prevSpan.selfLoop
							&& prevSpan.write == null && prevSpan.guardPc < 0
							&& prevSpan.load.length == 0 && prevSpan.save.length == 0
							&& offsets[prevSpan.start] == offsets[spanStart] - 1) {
							emittedSpan.loopBody = prevSpan;
						}
					}
				}
				if (s.read != null)
					emit(R.F2I, 0, 1);
				if (s.cases != null) for (i in 0...s.cases.length) {
					emit(R.CONST_I, 1, method.intConsts.length);
					method.intConsts.push(i);
					fixups.push(method.code.length + 3);
					emit(R.JCC_I, 0, 1, s.cases[i] | (R.CC_EQ << 24));
				}
				fixups.push(method.code.length + 2);
				emit(s.read != null && s.cases == null ? R.JNZ_I : R.JMP, 0, s.target);
			} else if (s.nativeOp != 0) {
				var directReturn = body.handlers.length == 0 && start < n && !targets[start]
					&& body.tape[start << 2] == Op.RET_VALUE;
				emit(R.GET_SLOT_F, 2, 5);
				if (s.integer) {
					emit(R.F2I, 0, 1);
					emit(R.F2I, 1, 2);
					emit(s.nativeOp, 0, 0, 1);
					if (directReturn && s.nativeOp != R.USHR_I) {
						emit(R.CONST_I, 1, method.intConsts.length);
						method.intConsts.push(start + 1);
						emit(R.SET_SLOT_I, SwfMixedRegions.END_PC_SLOT, 1, V.TAG_INT);
						emit(R.LABEL, 0, 1);
						emit(R.SET_SLOT_I, SwfMixedRegions.RETURN_SLOT, 0, V.TAG_INT);
						emit(R.RET_VOID);
						start++;
						continue;
					}
					emit(s.nativeOp == R.USHR_I ? R.U2F : R.I2F, 1, 0);
				} else {
					emit(s.nativeOp, 1, 1, 2);
				}
				if (directReturn) {
					emit(R.CONST_I, 0, method.intConsts.length);
					method.intConsts.push(start + 1);
					emit(R.SET_SLOT_I, SwfMixedRegions.END_PC_SLOT, 0, V.TAG_INT);
					emit(R.LABEL, 0, 1);
					emit(R.SET_SLOT_F, SwfMixedRegions.RETURN_SLOT, 1, V.TAG_FLOAT);
					emit(R.RET_VOID);
					start++;
					continue;
				}
				write = s.write;
				// A branch to the next PC must skip the predecessor's writeback.
				if (targets[start]) {
					addSpan(start, start, write, native);
					write = null;
				}
			}
		}
		for (idx in fixups) {
			var target = offsets[method.code[idx] & 0xFFFFFF];
			if (target < 0)
				return false;
			method.code[idx] = target | (method.code[idx] & 0xFF000000);
		}
		return true;
	}
}
#end
