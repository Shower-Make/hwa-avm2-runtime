package swf.avm2.jit;

#if hl
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;
import swf.avm2.jit.SwfAbcToHlJit.SwfRegMethod;
import swf.avm2.jit.SwfMixedJit.MixedPlan;
import swf.avm2.jit.SwfMixedOps.MixedStep;

/**
 * Lower closed numeric expressions without crossing the callback ABI.
 * A region starts with an empty private stack and may export one numeric
 * result to the next callback. It never consumes dynamic stack values or
 * crosses an incoming edge. Only primitives are mirrored into native slots.
 */
class SwfMixedRegions {
	public static inline var RETURN_SLOT = 6;
	public static inline var END_PC_SLOT = 7;
	public static inline var BASE = 8;
	final body:Avm2DecodedBody;
	final steps:Array<MixedStep>;
	final targets:Array<Bool>;
	final tags:Array<Int>;
	final assigned:Array<Int>;
	final method:SwfRegMethod;
	final regions:Array<Int>;
	final outputs:Array<Bool> = [];
	final seeds:Array<Int> = [];
	public var forwarded(default, null) = 0;
	var resultEnd = -1;
	public var count(default, null) = 0;
	public var instructions(default, null) = 0;
	public var extraArithmetic(default, null) = 0;
	public var nativeWrites(default, null) = 0;
	public var nativeReads(default, null) = 0;
	public var params(default, null) = 0;
	public final casts:Array<Int> = [];
	public var unsafeCast(default, null) = false;
	final stack:Array<Int> = [];

	public function new(plan:MixedPlan, targets:Array<Bool>, allowCasts:Bool = true) {
		method = plan.method;
		body = method.body;
		steps = plan.steps;
		this.targets = targets;
		tags = [];
		assigned = [];
		regions = [];
		// One bit per local, excluding the receiver.
		if (body.numRegs > 31 || body.numRegs < 1) return;
		inferLocals();
		var pc = 0, lastEnd = 0;
		// Only specialize lexical casts in a closed numeric prefix. No
		// dynamic code can run between the entry guard and a cast.
		var prefix = allowCasts && body.opCount > 2 && body.tape[0] == Op.GET_THIS
			&& body.tape[4] == Op.PUSH_SCOPE && !targets[0] && !targets[1] ? 2 : -1;
		while (pc < body.opCount) {
			var seed = 0;
			var end = match(pc, pc == prefix);
			// The preceding host conversion has already run any dynamic coercion.
			// Carry its numeric result in f1 through a closed expression, never
			// across a jump target, a cast guard, or a second callback.
			if (pc > lastEnd && !targets[pc] && steps[pc-1] != null && steps[pc] != null && pc != prefix) {
				var tag = switch (body.tape[(pc-1)<<2]) {
					case Op.CONVERT_INT: V.TAG_INT;
					case Op.CONVERT_DOUBLE, Op.CONVERT_UINT: V.TAG_FLOAT;
					default: 0;
				};
				if (tag != 0) {
					var saved = resultEnd;
					var tail = match(pc, false, 1);
					if (tail > end && tail >= pc+2) {
						seed = tag;
						end = tail;
					} else resultEnd = saved;
				}
			}
			if (end == pc && resultEnd > pc) {
				end = resultEnd;
				outputs[pc] = true;
			}
			// Avoid splitting a surrounding host span just for a constant assignment or a tiny 3-op value sub-expression.
			if (seed == 0 && !targets[pc] && end < body.opCount && !targets[end]) {
				if (end == pc + 2 && body.tape[(pc + 1) << 2] == Op.SET_LOCAL)
					end = pc;
				else if (pc > 2 && outputs[pc] == true && end - pc <= 3
					&& body.tape[(end - 1) << 2] != Op.JUMP && body.tape[(end - 1) << 2] != Op.RET_VALUE) {
					outputs[pc] = false;
					end = pc;
				}
			}
			if (end == pc + 1 && body.tape[pc << 2] == Op.JUMP && !targets[pc])
				end = pc;
			regions[pc] = end;
			if (end > pc) {
				if (seed != 0) {
					seeds[pc] = seed;
					forwarded++;
				}
				lastEnd = end;
				if (pc == prefix) prefix = end;
				count++;
				instructions += end - pc;
				for (p in pc...end) {
					var index = p << 2;
					var local = body.tape[index + 1];
					switch (body.tape[index]) {
						case Op.OP_ADD, Op.OP_NEG, Op.OP_INEG, Op.OP_BITNOT, Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16,
							Op.OP_NOT, Op.CONVERT_BOOL, Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
							extraArithmetic++;
						case Op.FIND_PROP:
							if (casts.indexOf(local) < 0) casts.push(local);
						case Op.GET_LOCAL: nativeReads |= 1 << local;
						case Op.SET_LOCAL: nativeWrites |= 1 << local;
						case Op.INCR_LOCAL, Op.DECR_LOCAL:
							nativeReads |= 1 << local;
							nativeWrites |= 1 << local;
						default:
					}
				}
				pc = end;
			} else pc++;
		}
		// Any edge from the suffix into the prefix invalidates hoisting.
		if (casts.length != 0) for (i in prefix...body.opCount) {
			var step = steps[i];
			if (step == null) continue;
			if (step.target >= 0 && step.target < prefix) unsafeCast = true;
			if (step.cases != null) for (to in step.cases) if (to < prefix) unsafeCast = true;
		}
		params &= nativeReads | nativeWrites;
	}

	static function producer(op:Int):Int {
		return switch (op) {
			case Op.PUSH_INT, Op.CONVERT_INT, Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_INEG,
				Op.OP_IINCR, Op.OP_IDECR, Op.OP_SHL, Op.OP_SHR, Op.OP_AND, Op.OP_OR, Op.OP_XOR, Op.OP_BITNOT,
				Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
				V.TAG_INT;
			case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN, Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.OP_NEG,
				Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD, Op.OP_USHR, Op.OP_INCR, Op.OP_DECR:
				V.TAG_FLOAT;
			default: -1;
		};
	}

	function inferLocals():Void {
		var t = body.tape;
		for (i in 0...body.numRegs) {
			var tag = i == 0 ? -1 : i > body.paramCount ? 0 : switch (body.paramTypeCodes[i - 1]) {
				case V.TYPE_INT: V.TAG_INT;
				case V.TYPE_NUMBER, V.TYPE_UINT: V.TAG_FLOAT;
				default: -1;
			};
			tags.push(tag);
			if (tag > 0) params |= 1 << i;
		}
		for (pc in 0...body.opCount) {
			assigned.push(-1);
			if (steps[pc] == null) continue;
			var idx = pc << 2;
			var a = t[idx + 1];
			var kind = switch (t[idx]) {
				case Op.KILL_REG: -1;
				case Op.HAS_NEXT2:
					tags[t[idx + 2]] = -1;
					-1;
				case Op.INCR_LOCAL, Op.DECR_LOCAL: t[idx + 2] == 0 ? V.TAG_FLOAT : V.TAG_INT;
				case Op.SET_LOCAL: pc > 0 && !targets[pc] ? producer(t[idx - 4]) : -1;
				default: continue;
			};
			if (tags[a] == 0) tags[a] = kind;
			else if (tags[a] != kind) tags[a] = -1;
		}

		// Definite assignment at joins is the intersection of all incoming paths.
		var todo = [0];
		assigned[0] = params;
		function merge(pc:Int, mask:Int):Void {
			var next = assigned[pc] & mask;
			if (assigned[pc] != next) {
				assigned[pc] = next;
				todo.push(pc);
			}
		}
		while (todo.length > 0) {
			var pc = todo.pop();
			var s = steps[pc];
			var out = assigned[pc];
			var base = pc << 2;
			switch (t[base]) {
				case Op.SET_LOCAL, Op.INCR_LOCAL, Op.DECR_LOCAL: out |= 1 << t[base + 1];
				default:
			}
			if (s.cases != null) for (dest in s.cases) merge(dest, out);
			if (s.target >= 0) merge(s.target, out);
			if (!s.returns && s.cases == null && (s.target < 0 || s.read != null)) merge(pc + 1, out);
		}
		// At a join with an undefined incoming value the host needs both
		// tag and payload, even if only one branch assigned the local.
		for (pc in 0...body.opCount) if (steps[pc] != null) {
			var base = pc << 2;
			var op = t[base];
			var a = t[base + 1];
			if ((op == Op.GET_LOCAL || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL) && !initialized(pc, a))
				tags[a] = -1;
		}
	}

	public inline function seedAt(pc:Int):Int return pc < seeds.length ? seeds[pc] : 0;
	public inline function tag(local:Int):Int return tags[local];
	public inline function endAt(pc:Int):Int return pc < regions.length ? regions[pc] : 0;
	public inline function initialized(pc:Int, local:Int):Bool return (assigned[pc] & (1 << local)) != 0;

	// Match only complete expressions. If a consumer needs AS3 coercion, leave
	// its operands with the existing dynamic implementation.
	function match(start:Int, allowCast:Bool, initial:Int = 0):Int {
		resultEnd = -1;
		var top = initial;
		var work = 0;
		var bridges = 0;
		var end = start;
		var pending = -1;
		var t = body.tape;
		for (pc in start...body.opCount) {
			if (steps[pc] == null || (pc != start && targets[pc])) break;
			var idx = pc << 2;
			var a = t[idx + 1];
			var op = t[idx];
			if (op == Op.FIND_PROP && allowCast && top == 0 && pending < 0) {
				var name = body.nameLocals[a];
				if (name != "int" && name != "uint" && name != "Number") return end;
				pending = a;
				continue;
			}
			if (pending >= 0) {
				if (op == Op.CALL_PROP && a == pending && top == 1 && t[idx + 2] == 1 && (t[idx + 3] & 3) == 1) {
					pending = -1;
					continue;
				}
				if (op == Op.RET_VALUE || op == Op.SET_LOCAL || op == Op.JUMP || op == Op.INCR_LOCAL || op == Op.DECR_LOCAL)
					return end;
			}
			if (steps[pc].pops > top) break;
			switch (op) {
				case Op.NOP:
				case Op.PUSH_INT, Op.DUP: top++;
				case Op.SWAP:
				case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN: top++;
				case Op.GET_LOCAL:
					if (tags[a] <= 0 || !initialized(pc, a)) return end;
					top++;
				case Op.SET_LOCAL:
					if (tags[a] <= 0) return end;
					top--;
				case Op.INCR_LOCAL, Op.DECR_LOCAL:
					if (tags[a] <= 0 || !initialized(pc, a)) return end;
				case Op.CONVERT_INT, Op.CONVERT_DOUBLE, Op.CONVERT_UINT, Op.OP_NEG, Op.OP_INEG, Op.OP_BITNOT,
					Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16,
					Op.OP_IINCR, Op.OP_IDECR, Op.OP_INCR, Op.OP_DECR:
				case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR, Op.OP_AND, Op.OP_OR, Op.OP_XOR,
					Op.OP_ADD, Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
					top--;
				case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE, Op.OP_NOT, Op.CONVERT_BOOL:
					// A Boolean may leave a region only as a tagged return or
					// as a branch condition. Never conflate it with numeric 0/1.
					if (pending >= 0 || top != steps[pc].pops || pc+1 >= body.opCount || targets[pc+1]) return end;
					var consumer = t[idx+4];
					if (consumer == Op.RET_VALUE || (consumer == Op.JUMP && (t[idx+6] == Op.J_TRUE || t[idx+6] == Op.J_FALSE)))
						return pc+2;
					return end;
				case Op.JUMP:
					return top == steps[pc].pops ? pc + 1 : end;
				case Op.RET_VALUE:
					return top == 1 ? pc + 1 : end;
				default: return end;
			}
			if (top > 24) return end;
			var computes = steps[pc].nativeOp != 0 || op == Op.OP_ADD || op == Op.OP_NEG || op == Op.OP_INEG
				|| op == Op.OP_BITNOT || op == Op.OP_SIGN1 || op == Op.OP_SIGN8 || op == Op.OP_SIGN16;
			if (computes) work++;
			if (steps[pc].nativeOp != 0) bridges++;
			// A dynamic consumer can use the same f1 writeback as a single
			// bridged operation. Require at least two arithmetic operations
			// and a unique fallthrough so this removes a callback.
			if ((bridges >= 2 || work >= 3) && top == 1 && pending < 0 && pc + 1 < body.opCount && !targets[pc + 1]
				&& computes && steps[pc].pushes == 1 && end == start) resultEnd = pc + 1;
			if (pending < 0 && top == 0 && op != Op.NOP) end = pc + 1;
		}
		return end;
	}

	inline function emit(op:Int, dst:Int = 0, a:Int = 0, b:Int = 0):Void {
		var c = method.code;
		c.push(op); c.push(dst); c.push(a); c.push(b);
	}

	inline function asInt(r:Int):Void {
		if (stack[r] != V.TAG_INT) emit(R.F2I, r, r);
		stack[r] = V.TAG_INT;
	}

	inline function asFloat(r:Int):Void {
		if (stack[r] != V.TAG_FLOAT) emit(R.I2F, r, r);
		stack[r] = V.TAG_FLOAT;
	}

	function constant(r:Int, value:Float):Void {
		emit(R.CONST_F, r, method.floatConsts.length);
		method.floatConsts.push(value);
		stack[r] = V.TAG_FLOAT;
	}

	static function cc(style:Int):Int {
		return switch (style) {
			case Op.J_EQ, Op.J_PHYSEQ: R.CC_EQ;
			case Op.J_NEQ, Op.J_PHYSNEQ: R.CC_NEQ;
			case Op.J_LT: R.CC_LT;
			case Op.J_LTE: R.CC_LTE;
			case Op.J_GT: R.CC_GT;
			case Op.J_GTE: R.CC_GTE;
			case Op.J_NOTLT: R.CC_NOTLT;
			case Op.J_NOTLTE: R.CC_NOTLTE;
			case Op.J_NOTGT: R.CC_NOTGT;
			default: R.CC_NOTGTE;
		};
	}

	// AS3 treats both signed zeros and NaN as false. Ordered comparisons
	// are required here because a plain floating-point != also accepts NaN.
	function truth(r:Int, scratch:Int) {
		if (stack[r] != V.TAG_FLOAT) return;
		constant(scratch, 0);
		emit(R.CMP_F, 0, r, scratch | (R.CC_LT << 24));
		emit(R.CMP_F, 1, r, scratch | (R.CC_GT << 24));
		emit(R.OR_I, r, 0, 1);
	}

	// Reserve f0..f2 and i0..i1 for the dynamic bridge.
	public function emitRegion(start:Int, end:Int, fixups:Array<Int>):Int {
		// Record the exclusive end before charging the block. On a trap
		// end + negative remaining budget identifies the exact failing PC.
		emit(R.CONST_I, 0, method.intConsts.length);
		method.intConsts.push(end);
		emit(R.SET_SLOT_I, END_PC_SLOT, 0, V.TAG_INT);
		emit(R.LABEL, 0, end - start);
		var next = 3;
		var seed = seedAt(start);
		if (seed != 0) {
			emit(seed == V.TAG_INT ? R.F2I : R.MOV_F, next, 1);
			stack[next++] = seed;
		}
		var t = body.tape;
		for (pc in start...end) {
			var idx = pc << 2;
			var op = t[idx], a = t[idx + 1], b = t[idx + 2];
			var r = next - 1;
			switch (op) {
				case Op.DUP:
					emit(stack[r] == V.TAG_INT ? R.MOV_I : R.MOV_F, next, r);
					stack[next++] = stack[r];
				case Op.SWAP:
					var left = stack[r-1], right = stack[r];
					var moveLeft = left == V.TAG_INT ? R.MOV_I : R.MOV_F;
					emit(moveLeft, next, r-1);
					emit(right == V.TAG_INT ? R.MOV_I : R.MOV_F, r-1, r);
					emit(moveLeft, r, next);
					stack[r-1] = right;
					stack[r] = left;
				case Op.PUSH_INT:
					emit(R.CONST_I, next, method.intConsts.length);
					method.intConsts.push(a);
					stack[next++] = V.TAG_INT;
				case Op.PUSH_FLOAT, Op.PUSH_UINT, Op.PUSH_NAN:
					constant(next++, op == Op.PUSH_NAN ? Math.NaN : body.floatConsts[a]);
				case Op.GET_LOCAL:
					emit(tags[a] == V.TAG_INT ? R.GET_SLOT_I : R.GET_SLOT_F, next, BASE + a);
					stack[next++] = tags[a];
				case Op.SET_LOCAL, Op.RET_VALUE:
					emit(stack[r] == V.TAG_FLOAT ? R.SET_SLOT_F : R.SET_SLOT_I, op == Op.SET_LOCAL ? BASE + a : RETURN_SLOT, r, stack[r]);
					next--;
					if (op == Op.RET_VALUE) emit(R.RET_VOID);
				case Op.INCR_LOCAL, Op.DECR_LOCAL:
					if (tags[a] == V.TAG_INT) {
						emit(R.GET_SLOT_I, next, BASE + a);
						emit(op == Op.INCR_LOCAL ? R.INCR_I : R.DECR_I, next);
						emit(R.SET_SLOT_I, BASE + a, next, V.TAG_INT);
					} else {
						emit(R.GET_SLOT_F, next, BASE + a);
						constant(next + 1, op == Op.INCR_LOCAL ? 1 : -1);
						emit(R.ADD_F, next, next, next + 1);
						emit(R.SET_SLOT_F, BASE + a, next, V.TAG_FLOAT);
					}
				case Op.FIND_PROP: // Checked before entry.
				case Op.CALL_PROP:
					var name = body.nameLocals[a];
					if (name == "Number") asFloat(r);
					else {
						asInt(r);
						if (name == "uint") {
							emit(R.U2F, r, r);
							stack[r] = V.TAG_FLOAT;
						}
					}
				case Op.CONVERT_INT: asInt(r);
				case Op.CONVERT_DOUBLE: asFloat(r);
				case Op.CONVERT_UINT:
					asInt(r);
					emit(R.U2F, r, r);
					stack[r] = V.TAG_FLOAT;
				case Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
					asInt(r);
					emit(op == Op.OP_SIGN1 ? R.SIGN1_I : op == Op.OP_SIGN8 ? R.SIGN8_I : R.SIGN16_I, r, r);
				case Op.OP_INEG, Op.OP_BITNOT, Op.OP_IINCR, Op.OP_IDECR:
					asInt(r);
					emit(op == Op.OP_INEG ? R.NEG_I : op == Op.OP_BITNOT ? R.BITNOT_I : op == Op.OP_IINCR ? R.INCR_I : R.DECR_I, r, r);
				case Op.OP_NEG, Op.OP_INCR, Op.OP_DECR:
					asFloat(r);
					if (op == Op.OP_NEG) emit(R.NEG_F, r, r);
					else {
						constant(next, op == Op.OP_INCR ? 1 : -1);
						emit(R.ADD_F, r, r, next);
					}
				case Op.OP_IADD, Op.OP_ISUB, Op.OP_IMUL, Op.OP_SHL, Op.OP_SHR, Op.OP_USHR, Op.OP_AND, Op.OP_OR, Op.OP_XOR:
					asInt(r - 1);
					asInt(r);
					emit(steps[pc].nativeOp, r - 1, r - 1, r);
					if (op == Op.OP_USHR) {
						emit(R.U2F, r - 1, r - 1);
						stack[r - 1] = V.TAG_FLOAT;
					}
					next--;
				case Op.OP_ADD, Op.OP_SUB, Op.OP_MUL, Op.OP_DIV, Op.OP_MOD:
					asFloat(r - 1);
					asFloat(r);
					emit(op == Op.OP_ADD ? R.ADD_F : steps[pc].nativeOp, r - 1, r - 1, r);
					next--;
				case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
					var ints = stack[r - 1] == V.TAG_INT && stack[r] == V.TAG_INT;
					if (!ints) {
						asFloat(r - 1);
						asFloat(r);
					}
					var cond = switch (op) {
						case Op.OP_LT: R.CC_LT;
						case Op.OP_LTE: R.CC_LTE;
						case Op.OP_GT: R.CC_GT;
						case Op.OP_GTE: R.CC_GTE;
						default: R.CC_EQ;
					};
					emit(ints ? R.CMP_I : R.CMP_F, r - 1, r - 1, r | (cond << 24));
					stack[r - 1] = V.TAG_BOOL;
					next--;
				case Op.OP_NOT, Op.CONVERT_BOOL:
					truth(r, next);
					emit(R.CONST_I, 0, method.intConsts.length);
					method.intConsts.push(0);
					emit(R.CMP_I, r, r, 0 | ((op == Op.OP_NOT ? R.CC_EQ : R.CC_NEQ) << 24));
					stack[r] = V.TAG_BOOL;
				case Op.JUMP:
					if (b == Op.J_ALWAYS) {
						fixups.push(method.code.length + 2);
						emit(R.JMP, 0, a);
					} else if (b == Op.J_TRUE || b == Op.J_FALSE) {
						truth(r, next);
						fixups.push(method.code.length + 2);
						emit(b == Op.J_TRUE ? R.JNZ_I : R.JZ_I, r, a);
					} else {
						var ints = stack[r - 1] == V.TAG_INT && stack[r] == V.TAG_INT;
						if (!ints) {
							asFloat(r - 1);
							asFloat(r);
						}
						fixups.push(method.code.length + 3);
						emit(ints ? R.JCC_I : R.JCC_F, r - 1, r, a | (cc(b) << 24));
					}
				case Op.NOP:
				default: throw "Unverified numeric operation";
			}
			var required = next + 2;
			if (method.numIntRegs < required) method.numIntRegs = required;
			if (method.numFloatRegs < required) method.numFloatRegs = required;
		}
		if (start < outputs.length && outputs[start]) {
			if (next != 4) throw "Invalid region result";
			emit(stack[3] == V.TAG_INT ? R.I2F : R.MOV_F, 1, 3);
			return stack[3];
		}
		return 0;
	}
}
#end
