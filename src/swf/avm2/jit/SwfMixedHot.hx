package swf.avm2.jit;

#if hl
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Runtime as VM;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.jit.SwfMixedJit.MixedInvocation;
import swf.avm2.jit.SwfMixedJit.MixedPlan;
import swf.avm2.jit.SwfMixedJit.Span;
import swf.avm2.jit.SwfMixedOps.MixedStep;

private typedef SpanSeg = {
	final startPc:Int;
	final guardPc:Int;
	final endPc:Int;
	final preCost:Int;
	final cost:Int;
	final hotCost:Int;
	final guardOff:Int;
	final spOff:Int;
	final field:Null<SwfMixedSite>;
	final lexSite:Null<SwfMixedSite>;
	final action:Null<(VM, Int) -> Void>;
	final read:Null<(VM, Int, hl.Bytes) -> Float>;
};

/**
 * Specialize frequently executed host spans only. The prefix consists of
 * pure pushes or a guarded slot/lexical load. The last action may call AS3, throw, or trigger GC,
 * so it must see its original PC, stack top and gas. Never cross a branch or a callback.
 */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfMixedHot {
	public static inline var THRESHOLD = 16;
	public final width:Int;
	public final action:(VM,Int)->Void;
	public final field:SwfMixedSite;
	public final lexSite:SwfMixedSite;

	function new(width:Int, action:(VM,Int)->Void, ?field:SwfMixedSite, ?lexSite:SwfMixedSite) {
		this.width = width;
		this.action = action;
		this.field = field;
		this.lexSite = lexSite;
	}

	public static inline function receiver(vm:VM, dst:Int) {
		var obj = vm.current.receiver;
		vm.vTags[dst] = obj == null ? V.TAG_NULL : V.TAG_OBJ;
		vm.vNums[dst] = 0.;
		vm.vObjs[dst] = obj;
	}

	static inline function local(vm:VM, dst:Int, index:Int) {
		var src = vm.current.regBase + index;
		vm.vTags[dst] = vm.vTags[src];
		vm.vNums[dst] = vm.vNums[src];
		vm.vObjs[dst] = vm.vObjs[src];
	}

	static inline function integer(vm:VM, dst:Int, value:Int) {
		vm.vTags[dst] = V.TAG_INT;
		vm.vNums[dst] = value;
		vm.vObjs[dst] = null;
	}

	static inline function floatNum(vm:VM, dst:Int, value:Float) {
		vm.vTags[dst] = V.TAG_FLOAT;
		vm.vNums[dst] = value;
		vm.vObjs[dst] = null;
	}

	static inline function pushNull(vm:VM, dst:Int) {
		vm.vTags[dst] = V.TAG_NULL;
		vm.vNums[dst] = 0.;
		vm.vObjs[dst] = null;
	}

	static inline function globalScope(vm:VM, dst:Int) {
		vm.vTags[dst] = V.TAG_OBJ;
		vm.vNums[dst] = 0.;
		vm.vObjs[dst] = vm.global;
	}

	static inline function scopeSlotRead(vm:VM, dst:Int, scopeOff:Int, slotId:Int) {
		var idx = vm.current.scopeBase + scopeOff;
		var done = false;
		if (scopeOff >= 0 && idx >= vm.current.scopeBase && idx < vm.scopeTop) {
			var sv:Dynamic = vm.sVals[idx];
			if (Std.isOfType(sv, SwfAvm2Object)) {
				var obj:SwfAvm2Object = cast sv;
				if (obj != vm.global && slotId < obj.slotTags.length) {
					var tg = obj.slotTags[slotId];
					if (tg != V.TAG_UNSET) {
						vm.vTags[dst] = tg;
						vm.vNums[dst] = obj.slotNums[slotId];
						vm.vObjs[dst] = tg == V.TAG_OBJ ? obj.slotObjs[slotId] : null;
						done = true;
					}
				}
			}
			if (!done) vm.writeBoxedAt(dst, sv);
		} else {
			vm.vTags[dst] = V.TAG_UNDEFINED;
			vm.vNums[dst] = 0.;
			vm.vObjs[dst] = null;
		}
		if (!done) vm.readSlotAt(VM.asObject(vm.boxAt(dst)), vm.current.unitIndex, slotId, dst);
	}

	// A direct this.field load is side-effect free after the receiver and
	// slot guards. Only the final indexed operation or call may run user code.
	static function fieldGroup(plan:MixedPlan, pc:Int, end:Int, name:String):SwfMixedHot {
		var tape = plan.method.body.tape;
		var site = new SwfMixedSite(name);
		var i = pc + 2;
		var pos = i << 2;
		if (i < end && tape[pos] == Op.CALL_PROP && plan.steps[i].pops == 1 && !plan.steps[i].guardReceiver)
			return new SwfMixedHot(3, plan.steps[i].action, site);
		if (i+1 < end && tape[pos] == Op.GET_LOCAL && !plan.steps[i].guardReceiver && !plan.steps[i+1].guardReceiver) {
			var a = tape[pos+1];
			var next = tape[pos+4];
			if ((next == Op.GET_PROP || next == Op.CALL_PROP) && plan.steps[i+1].pops == 2) {
				var run = plan.steps[i+1].action;
				return new SwfMixedHot(4, (v,s) -> {
					local(v,s-1,a);
					run(v,s);
				}, site);
			}
			if (i+2 < end && next == Op.GET_LOCAL && (tape[pos+8] == Op.SET_PROP || tape[pos+8] == Op.CALL_PROP)
				&& plan.steps[i+2].pops == 3 && !plan.steps[i+2].guardReceiver) {
				var b = tape[pos+5], run = plan.steps[i+2].action;
				return new SwfMixedHot(5, (v,s) -> {
					local(v,s-2,a);
					local(v,s-1,b);
					run(v,s);
				}, site);
			}
		}
		return new SwfMixedHot(2, null, site);
	}

	// Guarded receiver GET_LEX fusion (e.g. `v[i]`, `dict[obj]`, `ba.writeInt(x)`, `ctrl.stepPhysics(i, acc)`).
	static function lexGroup(plan:MixedPlan, pc:Int, end:Int, name:String):Null<SwfMixedHot> {
		var body = plan.method.body;
		var tape = body.tape;
		var site = new SwfMixedSite(name);
		var i = pc + 1;
		var pos = i << 2;
		if (i < end && (tape[pos] == Op.CALL_PROP || tape[pos] == Op.GET_PROP)
			&& plan.steps[i].pops == 1 && !plan.steps[i].guardReceiver && plan.steps[i].read == null)
			return new SwfMixedHot(2, plan.steps[i].action, null, site);
		if (i + 1 < end && tape[pos] == Op.GET_LOCAL && !plan.steps[i].guardReceiver && !plan.steps[i + 1].guardReceiver) {
			var a = tape[pos + 1];
			var next = tape[pos + 4];
			var stNext = plan.steps[i + 1];
			if ((next == Op.GET_PROP || next == Op.CALL_PROP || next == Op.OP_IADD || next == Op.OP_ISUB || next == Op.OP_ADD)
				&& stNext.pops == 2 && stNext.action != null && stNext.read == null) {
				var run = stNext.action;
				return new SwfMixedHot(3, (v, s) -> {
					local(v, s - 1, a);
					run(v, s);
				}, null, site);
			}
			if (i + 2 < end && next == Op.GET_LOCAL && (tape[pos + 8] == Op.SET_PROP || tape[pos + 8] == Op.CALL_PROP)
				&& plan.steps[i + 2].pops == 3 && !plan.steps[i + 2].guardReceiver && plan.steps[i + 2].read == null) {
				var b = tape[pos + 5], run2 = plan.steps[i + 2].action;
				return new SwfMixedHot(4, (v, s) -> {
					local(v, s - 2, a);
					local(v, s - 1, b);
					run2(v, s);
				}, null, site);
			}
		}
		if (i + 1 < end && tape[pos] == Op.PUSH_INT && !plan.steps[i].guardReceiver && !plan.steps[i + 1].guardReceiver) {
			var imm = tape[pos + 1];
			var nextI = tape[pos + 4];
			var stI = plan.steps[i + 1];
			if ((nextI == Op.SET_PROP || nextI == Op.GET_PROP || nextI == Op.CALL_PROP || nextI == Op.OP_IADD || nextI == Op.OP_ISUB)
				&& stI.pops == 2 && stI.action != null && stI.read == null) {
				var runI = stI.action;
				return new SwfMixedHot(3, (v, s) -> {
					integer(v, s - 1, imm);
					runI(v, s);
				}, null, site);
			}
		}
		if (i + 1 < end && (tape[pos] == Op.PUSH_FLOAT || tape[pos] == Op.PUSH_UINT)
			&& !plan.steps[i].guardReceiver && !plan.steps[i + 1].guardReceiver) {
			var flt = body.floatConsts[tape[pos + 1]];
			var nextF = tape[pos + 4];
			var stF = plan.steps[i + 1];
			if ((nextF == Op.OP_ADD || nextF == Op.OP_SUB || nextF == Op.OP_MUL || nextF == Op.SET_PROP)
				&& stF.pops == 2 && stF.action != null && stF.read == null) {
				var runF = stF.action;
				return new SwfMixedHot(3, (v, s) -> {
					floatNum(v, s - 1, flt);
					runF(v, s);
				}, null, site);
			}
		}
		return null;
	}

	public static function prepareSpan(plan:MixedPlan, span:Span):Void {
		if (span.guardPc >= 0) {
			if (span.guardPc > span.start + 1)
				prepare(plan, span.start, span.guardPc);
			if (span.end > span.guardPc + 2)
				prepare(plan, span.guardPc + 1, span.end);
			return;
		}
		prepare(plan, span.start, span.end);
		compileMonolithicSpan(plan, span);
	}

	public static function prepare(plan:MixedPlan, start:Int, end:Int) {
		var body = plan.method.body;
		var tape = body.tape;
		var pc = start;
		while (pc + 1 < end) {
			if (plan.steps[pc].guardReceiver || plan.steps[pc + 1].guardReceiver) {
				pc++;
				continue;
			}
			var pos = pc << 2, op = tape[pos], a = tape[pos+1];
			var next = tape[pos+4], b = tape[pos+5];
			if (op == Op.GET_SCOPE_OBJ && next == Op.GET_SLOT && b > 0) {
				if (pc + 3 < end && !plan.steps[pc + 2].guardReceiver && !plan.steps[pc + 3].guardReceiver
					&& tape[pos + 8] == Op.GET_SCOPE_OBJ && tape[pos + 12] == Op.GET_SLOT && tape[pos + 13] > 0) {
					var sc2 = tape[pos + 9], sl2 = tape[pos + 13];
					plan.steps[pc].hot = new SwfMixedHot(4, (v, s) -> {
						scopeSlotRead(v, s - 2, a, b);
						scopeSlotRead(v, s - 1, sc2, sl2);
					});
					#if avm2_jit_stats plan.hotGroups++; #end
					pc += 4;
					continue;
				}
				plan.steps[pc].hot = new SwfMixedHot(2, (v, s) -> scopeSlotRead(v, s - 1, a, b));
				#if avm2_jit_stats plan.hotGroups++; #end
				pc += 2;
				continue;
			}
			if (op == Op.CONVERT_INT && next == Op.SET_SLOT && b > 0) {
				plan.steps[pc].hot = new SwfMixedHot(2, (v, s) -> {
					var iv = v.vTags[s - 1] == V.TAG_INT ? Std.int(v.vNums[s - 1]) : v.intAt(s - 1);
					if (v.vTags[s - 2] == V.TAG_OBJ && Std.isOfType(v.vObjs[s - 2], SwfAvm2Object)) {
						var obj:SwfAvm2Object = cast v.vObjs[s - 2];
						if (obj != v.global) {
							obj.setSlotUnboxed(b, V.TAG_INT, iv, null);
							return;
						}
					}
					v.vTags[s - 1] = V.TAG_INT;
					v.vNums[s - 1] = iv;
					v.vObjs[s - 1] = null;
					v.writeSlotAt(VM.asObject(v.boxAt(s - 2)), v.current.unitIndex, b, s - 1);
				});
				#if avm2_jit_stats plan.hotGroups++; #end
				pc += 2;
				continue;
			}
			if (op == Op.FIND_PROP && next == Op.GET_LEX && a == b && body.nameStaticFlags[a] != 0) {
				var flSite = new SwfMixedSite(body.nameLocals[a]);
				if (pc + 3 < end && !plan.steps[pc + 2].guardReceiver && !plan.steps[pc + 3].guardReceiver) {
					var op2 = tape[pos + 8], c2 = tape[pos + 9], op3 = tape[pos + 12];
					var st3 = plan.steps[pc + 3];
					if (op2 == Op.PUSH_INT && (op3 == Op.OP_IADD || op3 == Op.OP_ISUB || op3 == Op.OP_ADD) && st3.pops == 2 && st3.action != null && st3.read == null) {
						var runFlI = st3.action;
						if (pc + 4 < end && !plan.steps[pc + 4].guardReceiver && tape[pos + 16] == Op.SET_PROP && tape[pos + 17] == a && plan.steps[pc + 4].action != null) {
							var setFlI = plan.steps[pc + 4].action;
							plan.steps[pc].hot = new SwfMixedHot(5, (v, s) -> {
								integer(v, s + 2, c2);
								runFlI(v, s + 3);
								receiver(v, s);
								setFlI(v, s + 2);
							}, null, flSite);
							#if avm2_jit_stats plan.hotGroups++; #end
							pc += 5;
							continue;
						}
					} else if ((op2 == Op.PUSH_FLOAT || op2 == Op.PUSH_UINT) && (op3 == Op.OP_ADD || op3 == Op.OP_SUB || op3 == Op.OP_MUL) && st3.pops == 2 && st3.action != null && st3.read == null) {
						var fltC = body.floatConsts[c2];
						var runFlF = st3.action;
						if (pc + 4 < end && !plan.steps[pc + 4].guardReceiver && tape[pos + 16] == Op.SET_PROP && tape[pos + 17] == a && plan.steps[pc + 4].action != null) {
							var setFlF = plan.steps[pc + 4].action;
							plan.steps[pc].hot = new SwfMixedHot(5, (v, s) -> {
								floatNum(v, s + 2, fltC);
								runFlF(v, s + 3);
								receiver(v, s);
								setFlF(v, s + 2);
							}, null, flSite);
							#if avm2_jit_stats plan.hotGroups++; #end
							pc += 5;
							continue;
						}
					}
				}
			}
			if (op == Op.GET_LEX && body.nameStaticFlags[a] != 0) {
				var lGroup = lexGroup(plan, pc, end, body.nameLocals[a]);
				if (lGroup != null) {
					plan.steps[pc].hot = lGroup;
					#if avm2_jit_stats plan.hotGroups++; #end
					pc += lGroup.width;
					continue;
				}
			}
			if (op != Op.GET_LOCAL && op != Op.GET_THIS && op != Op.PUSH_INT) {
				pc++;
				continue;
			}
			if (op == Op.GET_THIS && next == Op.GET_PROP && body.nameStaticFlags[b] != 0) {
				var group = fieldGroup(plan, pc, end, body.nameLocals[b]);
				plan.steps[pc].hot = group;
				#if avm2_jit_stats plan.hotGroups++; #end
				pc += group.width;
				continue;
			}
			// Leave a subsequent receiver or lexical load available to the longer group.
			if ((next == Op.GET_THIS && pc + 2 < end && tape[pos + 8] == Op.GET_PROP)
				|| (next == Op.GET_LEX && body.nameStaticFlags[b] != 0)) {
				pc++;
				continue;
			}
			if (pc+3 < end && op == Op.GET_LOCAL && (next == Op.PUSH_NULL || next == Op.GET_GLOBAL_SCOPE)
				&& !plan.steps[pc+2].guardReceiver && !plan.steps[pc+3].guardReceiver) {
				var op2 = tape[pos+8], c = tape[pos+9];
				var last4 = plan.steps[pc+3];
				if ((op2 == Op.GET_LOCAL || op2 == Op.PUSH_INT) && tape[pos+12] == Op.CALL_STACK && tape[pos+13] == 1
					&& last4.action != null && last4.read == null) {
					var run4 = last4.action;
					var isGlobal = next == Op.GET_GLOBAL_SCOPE;
					var isLoc2 = op2 == Op.GET_LOCAL;
					plan.steps[pc].hot = new SwfMixedHot(4, (v,s) -> {
						local(v,s-3,a);
						if (isGlobal) globalScope(v,s-2); else pushNull(v,s-2);
						if (isLoc2) local(v,s-1,c); else integer(v,s-1,c);
						run4(v,s);
					});
					#if avm2_jit_stats plan.hotGroups++; #end
					pc += 4;
					continue;
				}
			}
			var pair = pc+2 < end && op == Op.GET_LOCAL && !plan.steps[pc+2].guardReceiver
				&& (next == Op.GET_LOCAL || next == Op.PUSH_INT || next == Op.PUSH_NULL || next == Op.GET_GLOBAL_SCOPE);
			var width = pair ? 3 : 2;
			var last = plan.steps[pc+width-1];
			if (last.action == null || last.read != null) {
				pc++;
				continue;
			}
			plan.steps[pc].hot = new SwfMixedHot(width, bind(last, op, a, pair ? next : -1, b));
			#if avm2_jit_stats
			plan.hotGroups++;
			#end
			pc += width;
		}
	}

	/**
	 * Synthesize a warmed straight-line span without call-stack receiver guards into a single flat
	 * Haxe closure, supporting both unguarded fused actions and guarded `this.field` / `GET_LEX`
	 * prefixes (with instant exact-PC fallback to `stepTail` on guard miss).
	 */
	static function compileMonolithicSpan(plan:MixedPlan, span:Span):Void {
		var segs:Array<SpanSeg> = [];
		var pc = span.start;
		var chunkStart = span.start;
		var chunkHot = 0;
		var hasGuardedSeg = false;
		while (pc < span.end) {
			var step = plan.steps[pc];
			if (step.guardReceiver)
				return;
			var hot = step.hot;
			if (hot != null) {
				var endPc = pc + hot.width - 1;
				if (hot.field != null || hot.lexSite != null) {
					hasGuardedSeg = true;
					segs.push({
						startPc: chunkStart,
						guardPc: pc,
						endPc: endPc,
						preCost: pc - chunkStart,
						cost: hot.width,
						hotCost: chunkHot + hot.width,
						guardOff: plan.heights[pc],
						spOff: plan.heights[endPc],
						field: hot.field,
						lexSite: hot.lexSite,
						action: hot.action,
						read: null
					});
					chunkStart = endPc + 1;
					chunkHot = 0;
				} else {
					chunkHot += hot.width;
					if (hot.action != null) {
						segs.push({
							startPc: chunkStart,
							guardPc: chunkStart,
							endPc: endPc,
							preCost: 0,
							cost: endPc - chunkStart + 1,
							hotCost: chunkHot,
							guardOff: 0,
							spOff: plan.heights[endPc],
							field: null,
							lexSite: null,
							action: hot.action,
							read: null
						});
						chunkStart = endPc + 1;
						chunkHot = 0;
					}
				}
				pc += hot.width;
				continue;
			}
			if (step.read != null && pc != span.end - 1)
				return;
			if (step.action != null || step.read != null) {
				segs.push({
					startPc: chunkStart,
					guardPc: chunkStart,
					endPc: pc,
					preCost: 0,
					cost: pc - chunkStart + 1,
					hotCost: chunkHot,
					guardOff: 0,
					spOff: plan.heights[pc],
					field: null,
					lexSite: null,
					action: step.action,
					read: step.read
				});
				chunkStart = pc + 1;
				chunkHot = 0;
			}
			pc++;
		}
		var spanEnd = span.end;
		var spanLen = spanEnd - span.start;
		var tailStart = chunkStart;
		var tailCost = spanEnd - tailStart;
		var tailHot = chunkHot;
		if (segs.length == 0) {
			span.compiled = (v, _, _, _) -> {
				v.remaining -= spanLen;
				v.totalInstructionsExecuted += spanLen;
				#if avm2_jit_stats
				if (tailHot != 0) plan.hotOps += tailHot;
				#end
				return 0.0;
			};
			return;
		}
		if (!hasGuardedSeg && segs.length == 1 && tailCost == 0) {
			var s0 = segs[0];
			var a0 = s0.action, r0 = s0.read, p0 = s0.endPc, h0 = s0.spOff, c0 = s0.cost, hc0 = s0.hotCost;
			if (r0 == null) {
				span.compiled = (v, stack, _, _) -> {
					var f = v.current;
					var sp = stack + h0;
					v.remaining -= c0;
					v.totalInstructionsExecuted += c0;
					#if avm2_jit_stats if (hc0 != 0) plan.hotOps += hc0; #end
					f.curPc = p0;
					f.sp = sp;
					a0(v, sp);
					return 0.0;
				};
			} else if (a0 == null) {
				span.compiled = (v, stack, st, _) -> {
					var f = v.current;
					var sp = stack + h0;
					v.remaining -= c0;
					v.totalInstructionsExecuted += c0;
					#if avm2_jit_stats if (hc0 != 0) plan.hotOps += hc0; #end
					f.curPc = p0;
					f.sp = sp;
					return r0(v, sp, st);
				};
			} else {
				span.compiled = (v, stack, st, _) -> {
					var f = v.current;
					var sp = stack + h0;
					v.remaining -= c0;
					v.totalInstructionsExecuted += c0;
					#if avm2_jit_stats if (hc0 != 0) plan.hotOps += hc0; #end
					f.curPc = p0;
					f.sp = sp;
					a0(v, sp);
					return r0(v, sp, st);
				};
			}
			return;
		}
		if (!hasGuardedSeg && segs.length == 2 && tailCost == 0) {
			var s0 = segs[0], s1 = segs[1];
			var a0 = s0.action, p0 = s0.endPc, h0 = s0.spOff, c0 = s0.cost, hc0 = s0.hotCost;
			var a1 = s1.action, r1 = s1.read, st1 = s1.startPc, p1 = s1.endPc, h1 = s1.spOff, c1 = s1.cost, hc1 = s1.hotCost;
			span.compiled = (v, stack, st, ctx) -> {
				var f = v.current;
				var sp0 = stack + h0;
				v.remaining -= c0;
				v.totalInstructionsExecuted += c0;
				#if avm2_jit_stats if (hc0 != 0) plan.hotOps += hc0; #end
				f.curPc = p0; f.sp = sp0;
				if (a0 != null) a0(v, sp0);
				if (v.remaining < c1) return ctx.stepTail(spanEnd, st1, stack);
				var sp1 = stack + h1;
				v.remaining -= c1;
				v.totalInstructionsExecuted += c1;
				#if avm2_jit_stats if (hc1 != 0) plan.hotOps += hc1; #end
				f.curPc = p1; f.sp = sp1;
				if (a1 != null) a1(v, sp1);
				return r1 != null ? r1(v, sp1, st) : 0.0;
			};
			return;
		}
		var count = segs.length;
		var lastSeg = segs[count - 1];
		var hasTailRead = lastSeg.read != null;
		span.compiled = (v, stack, st, ctx) -> {
			var f = v.current;
			for (i in 0...count) {
				var sg = segs[i];
				if (i > 0 && v.remaining < sg.preCost + sg.cost)
					return ctx.stepTail(spanEnd, sg.startPc, stack);
				if (sg.field != null) {
					if (sg.preCost != 0) {
						v.remaining -= sg.preCost;
						v.totalInstructionsExecuted += sg.preCost;
					}
					if (!SwfMixedOps.readSlot(v, f.receiver, stack + sg.guardOff, sg.field))
						return ctx.stepTail(spanEnd, sg.guardPc, stack);
					#if avm2_jit_stats plan.fieldHits++; #end
				} else if (sg.lexSite != null) {
					if (sg.preCost != 0) {
						v.remaining -= sg.preCost;
						v.totalInstructionsExecuted += sg.preCost;
					}
					if (!SwfMixedOps.tryFastLex(v, f, stack + sg.guardOff, sg.lexSite))
						return ctx.stepTail(spanEnd, sg.guardPc, stack);
				}
				var sp = stack + sg.spOff;
				v.remaining -= sg.cost;
				v.totalInstructionsExecuted += sg.cost;
				#if avm2_jit_stats if (sg.hotCost != 0) plan.hotOps += sg.hotCost; #end
				f.curPc = sg.endPc;
				f.sp = sp;
				if (sg.action != null)
					sg.action(v, sp);
			}
			if (tailCost > 0) {
				if (v.remaining < tailCost)
					return ctx.stepTail(spanEnd, tailStart, stack);
				v.remaining -= tailCost;
				v.totalInstructionsExecuted += tailCost;
				#if avm2_jit_stats if (tailHot != 0) plan.hotOps += tailHot; #end
			}
			return hasTailRead ? lastSeg.read(v, stack + lastSeg.spOff, st) : 0.0;
		};
	}

	static function bind(last:MixedStep, op:Int, a:Int, next:Int, b:Int):(VM,Int)->Void {
		var run = last.action;
		if (next == Op.GET_LOCAL) return (v,s) -> {
			local(v,s-2,a);
			local(v,s-1,b);
			run(v,s);
		};
		if (next == Op.PUSH_INT) return (v,s) -> {
			local(v,s-2,a);
			integer(v,s-1,b);
			run(v,s);
		};
		if (next == Op.PUSH_NULL) return (v,s) -> {
			local(v,s-2,a);
			pushNull(v,s-1);
			run(v,s);
		};
		if (next == Op.GET_GLOBAL_SCOPE) return (v,s) -> {
			local(v,s-2,a);
			globalScope(v,s-1);
			run(v,s);
		};
		if (op == Op.GET_THIS) return (v,s) -> {
			receiver(v,s-1);
			run(v,s);
		};
		if (op == Op.PUSH_INT) return (v,s) -> {
			integer(v,s-1,a);
			run(v,s);
		};
		return (v,s) -> {
			local(v,s-1,a);
			run(v,s);
		};
	}
}
#end
