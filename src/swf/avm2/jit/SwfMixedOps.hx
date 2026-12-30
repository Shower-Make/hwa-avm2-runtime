package swf.avm2.jit;

#if hl
import hl.Bytes as HlBytes;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.Avm2Op as Op;
import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.SwfAvm2Runtime as VM;
import swf.avm2.SwfAvm2CallOps;
import swf.avm2.SwfAvm2DisplayOps;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Class;
import swf.avm2.SwfAvm2Array;
import swf.avm2.SwfAvm2ByteArray;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Undefined;
import swf.avm2.SwfAvm2Value as V;
import swf.avm2.SwfAvm2Builtins;
import swf.avm2.SwfAvm2ArenaOps as Arena;
import swf.avm2.jit.SwfMixedSite.MixedLiteral;
import swf.avm2.jit.SwfAbcToHlJit.RegOp as R;

class MixedStep {
	public final pops:Int;
	public final pushes:Int;
	public final action:Null<(VM, Int) -> Void>;
	public var scope:Int = 0;
	public var target:Int = -1;
	public var cases:Null<Array<Int>>;
	public var returns:Bool = false;
	public var nativeOp:Int = 0;
	public var hot:Null<SwfMixedHot>;
	public var integer:Bool = false;
	public var guardReceiver:Bool = false;
	public var read:Null<(VM, Int, hl.Bytes) -> Float>;
	public var write:Null<(VM, Int, Float) -> Void>;

	public function new(pops:Int, pushes:Int, ?action:(VM, Int) -> Void) {
		this.pops = pops;
		this.pushes = pushes;
		this.action = action;
	}
}

/** Bind pool operands and stack effects once. No tape lookup or opcode dispatch in a host span. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfMixedOps {
	static final _picStates:Array<HlBytes> = [for (_ in 0...8) new HlBytes(64)];
	static var _picDepth:Int = 0;

	static inline function copy(v:VM, dst:Int, src:Int):Void {
		v.vTags[dst] = v.vTags[src];
		v.vNums[dst] = v.vNums[src];
		v.vObjs[dst] = v.vObjs[src];
	}

	static inline function number(v:VM, dst:Int, tag:Int, value:Float):Void {
		v.vTags[dst] = tag;
		v.vNums[dst] = value;
		v.vObjs[dst] = null;
	}

	public static function regionResult(offset:Int, tag:Int):(VM, Int, Float) -> Void {
		return (v, _, value) -> number(v, v.current.stackBase + offset, tag, value);
	}

	static function numeric(op:Int, integer:Bool, local:Int = -1, delta:Int = 0):MixedStep {
		var count = local >= 0 ? 0 : delta == 0 ? 2 : 1;
		var step = new MixedStep(count, local >= 0 ? 0 : 1);
		step.nativeOp = op;
		step.integer = integer;
		step.read = (v, sp, buf) -> {
			var src = local >= 0 ? v.current.regBase + local : sp - count;
			if (integer) {
				buf.setF64(40, delta == 0 ? v.intAt(sp - 1) : delta);
				return v.intAt(src);
			}
			var left = v.numAt(src);
			buf.setF64(40, delta == 0 ? v.numAt(sp - 1) : delta);
			return left;
		};
		var tag = integer && op != R.USHR_I ? V.TAG_INT : V.TAG_FLOAT;
		step.write = (v, sp, value) -> number(v, local >= 0 ? v.current.regBase + local : sp - count, tag, value);
		return step;
	}

	// Fold isolated integer operations between host actions without crossing the FFI callback boundary.
	// Preserve exact right-to-left coercion (including user-defined valueOf) and signed 32-bit overflow.
	public static function integerAction(tape:Array<Int>, base:Int):Null<MixedStep> {
		var op = tape[base];
		var a = tape[base + 1];
		return switch op {
			case Op.OP_IADD: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT) {
					var res:Int = Std.int(v.vNums[i1]) + Std.int(v.vNums[i2]);
					v.vNums[i1] = res;
				} else {
					var right = v.intAt(i2);
					var result:Int = v.intAt(i1) + right;
					number(v, i1, V.TAG_INT, result);
				}
			});
			case Op.OP_ISUB: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT) {
					var res:Int = Std.int(v.vNums[i1]) - Std.int(v.vNums[i2]);
					v.vNums[i1] = res;
				} else {
					var right = v.intAt(i2);
					var result:Int = v.intAt(i1) - right;
					number(v, i1, V.TAG_INT, result);
				}
			});
			case Op.OP_IMUL: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT) {
					var res:Int = Std.int(v.vNums[i1]) * Std.int(v.vNums[i2]);
					v.vNums[i1] = res;
				} else {
					var right = v.intAt(i2);
					var result:Int = v.intAt(i1) * right;
					number(v, i1, V.TAG_INT, result);
				}
			});
			case Op.OP_IINCR, Op.OP_IDECR:
				var d = op == Op.OP_IINCR ? 1 : -1;
				new MixedStep(1, 1, (v, s) -> {
					var idx = s - 1;
					var res:Int = (v.vTags[idx] == V.TAG_INT ? Std.int(v.vNums[idx]) : v.intAt(idx)) + d;
					number(v, idx, V.TAG_INT, res);
				});
			case Op.INCR_LOCAL, Op.DECR_LOCAL if (tape[base + 2] != 0):
				var d = op == Op.INCR_LOCAL ? 1 : -1;
				new MixedStep(0, 0, (v, _) -> {
					var idx = v.current.regBase + a;
					var res:Int = (v.vTags[idx] == V.TAG_INT ? Std.int(v.vNums[idx]) : v.intAt(idx)) + d;
					number(v, idx, V.TAG_INT, res);
				});
			default: null;
		};
	}

	// Fold isolated float operations between host actions, preserving exact left-to-right coercion order.
	public static function floatAction(tape:Array<Int>, base:Int):Null<MixedStep> {
		var op = tape[base];
		var a = tape[base + 1];
		return switch op {
			case Op.OP_SUB: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				var t1 = v.vTags[i1], t2 = v.vTags[i2];
				if ((t1 == V.TAG_FLOAT || t1 == V.TAG_INT) && (t2 == V.TAG_FLOAT || t2 == V.TAG_INT)) {
					v.vTags[i1] = V.TAG_FLOAT;
					v.vNums[i1] = v.vNums[i1] - v.vNums[i2];
				} else {
					var left = v.numAt(i1);
					var right = v.numAt(i2);
					number(v, i1, V.TAG_FLOAT, left - right);
				}
			});
			case Op.OP_MUL: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				var t1 = v.vTags[i1], t2 = v.vTags[i2];
				if ((t1 == V.TAG_FLOAT || t1 == V.TAG_INT) && (t2 == V.TAG_FLOAT || t2 == V.TAG_INT)) {
					v.vTags[i1] = V.TAG_FLOAT;
					v.vNums[i1] = v.vNums[i1] * v.vNums[i2];
				} else {
					var left = v.numAt(i1);
					var right = v.numAt(i2);
					number(v, i1, V.TAG_FLOAT, left * right);
				}
			});
			case Op.OP_DIV: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				var t1 = v.vTags[i1], t2 = v.vTags[i2];
				if ((t1 == V.TAG_FLOAT || t1 == V.TAG_INT) && (t2 == V.TAG_FLOAT || t2 == V.TAG_INT)) {
					v.vTags[i1] = V.TAG_FLOAT;
					v.vNums[i1] = v.vNums[i1] / v.vNums[i2];
				} else {
					var left = v.numAt(i1);
					var right = v.numAt(i2);
					number(v, i1, V.TAG_FLOAT, left / right);
				}
			});
			case Op.OP_MOD: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				var t1 = v.vTags[i1], t2 = v.vTags[i2];
				if ((t1 == V.TAG_FLOAT || t1 == V.TAG_INT) && (t2 == V.TAG_FLOAT || t2 == V.TAG_INT)) {
					v.vTags[i1] = V.TAG_FLOAT;
					v.vNums[i1] = v.vNums[i1] % v.vNums[i2];
				} else {
					var left = v.numAt(i1);
					var right = v.numAt(i2);
					number(v, i1, V.TAG_FLOAT, left % right);
				}
			});
			case Op.OP_INCR, Op.OP_DECR:
				var d = op == Op.OP_INCR ? 1.0 : -1.0;
				new MixedStep(1, 1, (v, s) -> {
					var idx = s - 1;
					var t = v.vTags[idx];
					if (t == V.TAG_FLOAT || t == V.TAG_INT) {
						v.vTags[idx] = V.TAG_FLOAT;
						v.vNums[idx] = v.vNums[idx] + d;
					} else {
						number(v, idx, V.TAG_FLOAT, v.numAt(idx) + d);
					}
				});
			case Op.INCR_LOCAL, Op.DECR_LOCAL if (tape[base + 2] == 0):
				var d = op == Op.INCR_LOCAL ? 1.0 : -1.0;
				new MixedStep(0, 0, (v, _) -> {
					var idx = v.current.regBase + a;
					var t = v.vTags[idx];
					if (t == V.TAG_FLOAT || t == V.TAG_INT) {
						v.vTags[idx] = V.TAG_FLOAT;
						v.vNums[idx] = v.vNums[idx] + d;
					} else {
						number(v, idx, V.TAG_FLOAT, v.numAt(idx) + d);
					}
				});
			default: null;
		};
	}

	// A lone bit operation between two host actions is cheaper inside their
	// existing callback. Bind it once, retaining the VM's coercion order.
	public static function bitAction(op:Int):Null<MixedStep> {
		return switch op {
			case Op.OP_AND: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT)
					v.vNums[i1] = Std.int(v.vNums[i1]) & Std.int(v.vNums[i2]);
				else
					number(v, i1, V.TAG_INT, v.intAt(i1) & v.intAt(i2));
			});
			case Op.OP_OR: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT)
					v.vNums[i1] = Std.int(v.vNums[i1]) | Std.int(v.vNums[i2]);
				else
					number(v, i1, V.TAG_INT, v.intAt(i1) | v.intAt(i2));
			});
			case Op.OP_XOR: new MixedStep(2, 1, (v, s) -> {
				var i1 = s - 2, i2 = s - 1;
				if (v.vTags[i1] == V.TAG_INT && v.vTags[i2] == V.TAG_INT)
					v.vNums[i1] = Std.int(v.vNums[i1]) ^ Std.int(v.vNums[i2]);
				else
					number(v, i1, V.TAG_INT, v.intAt(i1) ^ v.intAt(i2));
			});
			case Op.OP_SHL: new MixedStep(2, 1, (v, s) -> number(v, s-2, V.TAG_INT, VM.safeShl32(v.intAt(s-2), v.intAt(s-1))));
			case Op.OP_SHR: new MixedStep(2, 1, (v, s) -> number(v, s-2, V.TAG_INT, VM.safeShr32(v.intAt(s-2), v.intAt(s-1))));
			case Op.OP_USHR: new MixedStep(2, 1, (v, s) -> {
				var n = VM.safeUshr32(v.intAt(s-2), v.intAt(s-1));
				number(v, s-2, V.TAG_FLOAT, n < 0 ? n + 4294967296.0 : (n:Float));
			});
			default: null;
		}
	}

	static function condition(style:Int):Null<(VM, Int) -> Bool> {
		return switch (style) {
			case Op.J_TRUE: (v, s) -> v.boolAt(s - 1);
			case Op.J_FALSE: (v, s) -> !v.boolAt(s - 1);
			case Op.J_LT: (v, s) -> v.lessThanAt(s - 2, s - 1);
			case Op.J_LTE: (v, s) -> v.lessEqualAt(s - 2, s - 1);
			case Op.J_GT: (v, s) -> v.lessThanAt(s - 1, s - 2);
			case Op.J_GTE: (v, s) -> v.lessEqualAt(s - 1, s - 2);
			case Op.J_EQ: (v, s) -> v.looseEqAt(s - 2, s - 1);
			case Op.J_NEQ: (v, s) -> !v.looseEqAt(s - 2, s - 1);
			case Op.J_PHYSEQ: (v, s) -> v.strictEqAt(s - 2, s - 1);
			case Op.J_PHYSNEQ: (v, s) -> !v.strictEqAt(s - 2, s - 1);
			case Op.J_NOTLT: (v, s) -> !v.lessThanAt(s - 2, s - 1);
			case Op.J_NOTLTE: (v, s) -> !v.lessEqualAt(s - 2, s - 1);
			case Op.J_NOTGT: (v, s) -> !v.lessThanAt(s - 1, s - 2);
			case Op.J_NOTGTE: (v, s) -> !v.lessEqualAt(s - 1, s - 2);
			default: null;
		};
	}

	static function dynamicAdd(v:VM, sp:Int):Void {
		var i = sp - 2;
		var j = sp - 1;
		var ti = v.vTags[i];
		var tj = v.vTags[j];
		if ((ti == V.TAG_INT || ti == V.TAG_FLOAT) && (tj == V.TAG_INT || tj == V.TAG_FLOAT)) {
			v.vTags[i] = V.TAG_FLOAT;
			v.vNums[i] = v.vNums[i] + v.vNums[j];
			return;
		}
		if ((ti == V.TAG_OBJ && Std.isOfType(v.vObjs[i], String))
			|| (tj == V.TAG_OBJ && Std.isOfType(v.vObjs[j], String)))
			v.writeBoxedAt(i, v.stringAt(i) + v.stringAt(j));
		else if (ti == V.TAG_OBJ || tj == V.TAG_OBJ)
			v.writeBoxedAt(i, v.addDynamicObjects(v.boxAt(i), v.boxAt(j)));
		else
			number(v, i, V.TAG_FLOAT, v.numAt(i) + v.numAt(j));
	}

	public static inline function plain(v:VM, obj:SwfAvm2Object):Bool {
		return obj != null && obj.runtime == v && !obj.disposed && obj.classInfo != null
			&& obj.clip == null && obj.nameSlots == null && !obj.hasInstanceAccessors;
	}

	public static inline function validObj(v:VM, obj:SwfAvm2Object):Bool {
		return obj != null && obj.runtime == v && !obj.disposed
			&& obj.nameSlots == null && !obj.hasInstanceAccessors;
	}

	/** No calls, throws, or writes on a miss, so a fused prefix can safely decline. */
	public static inline function readSlot(v:VM, obj:SwfAvm2Object, dst:Int, site:SwfMixedSite):Bool {
		var hit = false;
		if (validObj(v, obj) && obj.classInfo != null) {
			site.syncRead(obj.classInfo, obj.isStaticContainer);
			var id = site.readSlotId;
			if (id >= 0 && id < obj.slotTags.length) {
				var tag = obj.slotTags[id];
				if (tag == V.TAG_INT || tag == V.TAG_FLOAT || tag == V.TAG_BOOL || (tag == V.TAG_OBJ && obj.slotObjs[id] != null)) {
					v.vTags[dst] = tag;
					v.vNums[dst] = obj.slotNums[id];
					v.vObjs[dst] = tag == V.TAG_OBJ ? obj.slotObjs[id] : null;
					hit = true;
				} else if (tag == V.TAG_NULL && !obj.isStaticContainer && !site.mayBeNativeMethod
					&& (obj.clip == null || (!obj.clip.hasNamedDisplay(site.name)
						&& (v.host == null || (obj.clip != v.host.library && !v.host.isDynamicLibraryFallbackBlocked(site.name)))))) {
					v.vTags[dst] = V.TAG_NULL;
					v.vNums[dst] = 0.;
					v.vObjs[dst] = null;
					hit = true;
				}
			}
		}
		return hit;
	}

	/** Side-effect-free read covering fixed slots, dynamic shape slots, and MovieClip / UI display properties. */
	public static function tryReadObjFast(v:VM, obj:SwfAvm2Object, dst:Int, site:SwfMixedSite):Bool {
		if (readSlot(v, obj, dst, site))
			return true;
		if (!validObj(v, obj))
			return false;
		var cls = obj.classInfo;
		if (cls != null) {
			site.syncRead(cls, obj.isStaticContainer);
			if (site.hasFixedRead)
				return false;
		}
		var sh = obj.shape;
		var shId = sh.shapeId;
		if (shId > 0) {
			var dIdx = site.field(sh);
			if (dIdx >= 0) {
				var dTag = obj.dynTags[dIdx];
				if (dTag != V.TAG_NULL && !(dTag == V.TAG_OBJ && obj.dynObjs[dIdx] == null)
					|| (!site.mayBeNativeMethod && (v.host == null || obj.clip != v.host.library))) {
					v.vTags[dst] = dTag;
					v.vNums[dst] = obj.dynNums[dIdx];
					v.vObjs[dst] = dTag == V.TAG_OBJ ? obj.dynObjs[dIdx] : null;
					return true;
				}
				return false;
			}
		}
		if (!obj.isStaticContainer && !obj.hasMapProps && shId >= 0 && (cls == null || !site.hasAnyFixed)) {
			if (obj.clip != null && site.clipReadCode != 0 && !(obj.uiPeer != null && site.name == "root")
				&& (v.host == null || obj.clip != v.host.library)) {
				SwfAvm2DisplayOps.readClipPropToArena(v, obj, site.clipReadCode, dst);
				return true;
			}
			if (obj.uiPeer != null && obj.clip == null) {
				var upCode = SwfAvm2DisplayOps.classifyUiReadProp(obj.uiPeer, site.name);
				if (upCode != 0 && SwfAvm2DisplayOps.tryReadUiPropToArena(v, obj.uiPeer, upCode, dst))
					return true;
			}
		}
		return false;
	}

	/** Side-effect-free lexical receiver read for SwfMixedHot GET_LEX prefixes. */
	public static inline function tryFastLex(v:VM, frame:ArenaFrame, dst:Int, site:SwfMixedSite):Bool {
		var recv = frame.receiver;
		return v.scopeTop == frame.scopeBase + 1 && v.sWith[frame.scopeBase] == 0 && frame.outerScopes.length == 0
			&& v.sVals[frame.scopeBase] == recv && recv != v.global && tryReadObjFast(v, recv, dst, site);
	}

	static function get(v:VM, dst:Int, name:String, packages:Null<Array<String>>, site:SwfMixedSite):Void {
		if (v.vTags[dst] == V.TAG_OBJ) {
			var raw:Dynamic = v.vObjs[dst];
			var obj = Std.downcast(raw, SwfAvm2Object);
			if (obj != null) {
				if (tryReadObjFast(v, obj, dst, site))
					return;
			} else {
				var record = Std.downcast(raw, SwfAvm2Record);
				if (record != null) {
					if (record.canUseShapeFastPath()) {
						var index = site.field(record.shape);
						if (index >= 0) {
							record.readShapeSlotToArena(index, v.vTags, v.vNums, v.vObjs, dst);
							return;
						}
					}
					if (record.geomKind != SwfAvm2Record.GEOM_NONE) {
						var rCode = VM.classifyRecordReadProp(record.geomKind, name);
						if (rCode != 0) {
							v.readRecordIcToArena(record, rCode, dst);
							return;
						}
					}
					if (v.tryReadRecordUnboxed(record, name, dst))
						return;
				} else if (name == "length" && Std.isOfType(raw, Array)) {
					number(v, dst, V.TAG_INT, (cast raw : Array<Dynamic>).length);
					return;
				}
			}
		}
		v.writeBoxedAt(dst, v.getPropertyWithPackages(v.boxAt(dst), name, packages));
	}

	static function set(v:VM, dst:Int, name:String, site:SwfMixedSite):Void {
		var src = dst + 1;
		if (v.vTags[dst] == V.TAG_OBJ) {
			var raw:Dynamic = v.vObjs[dst];
			var obj = Std.downcast(raw, SwfAvm2Object);
			if (obj != null) {
				if (validObj(v, obj)) {
					var cls = obj.classInfo;
					if (cls != null) {
						site.syncWrite(cls, obj.isStaticContainer);
						var id = site.writeSlotId;
						if (id >= 0) {
							obj.setSlotUnboxed(id, v.vTags[src], v.vNums[src], v.vObjs[src]);
							if (v.host != null && (obj.clip == v.host.library || v.host.isWatchedSlotProperty(name)))
								v.host.propertySet(obj, name, obj.getSlot(id));
							return;
						}
					}
					if (!obj.isStaticContainer && (cls == null || !site.hasFixedWrite)) {
						if (obj.uiPeer == null && !site.isClipSpecialWrite && obj.shape.shapeId > 0) {
							var dIdx = site.field(obj.shape);
							if (dIdx >= 0) {
								obj.setDynSlotUnboxed(dIdx, v.vTags[src], v.vNums[src], v.vObjs[src]);
								if (v.host != null && (obj.clip == v.host.library || v.host.isWatchedSlotProperty(name)))
									v.host.propertySet(obj, name, v.boxAt(src));
								return;
							}
						}
						if (obj.clip != null && obj.uiPeer == null && site.clipWriteCode != 0
							&& SwfAvm2DisplayOps.tryWriteClipPropFromArena(v, obj, site.clipWriteCode, src)) {
							if (v.host != null && (obj.clip == v.host.library || v.host.isWatchedSlotProperty(name)))
								v.host.propertySet(obj, name, v.boxAt(src));
							return;
						}
						if (obj.uiPeer != null && obj.clip == null) {
							var upW = SwfAvm2DisplayOps.classifyUiWriteProp(obj.uiPeer, name);
							if (upW != 0 && SwfAvm2DisplayOps.tryWriteUiPropFromArena(v, obj.uiPeer, upW, src)) {
								if (v.host != null && v.host.isWatchedSlotProperty(name))
									v.host.propertySet(obj, name, v.boxAt(src));
								return;
							}
						}
						if (obj.uiPeer == null && obj.isDynamicObject() && !site.isClipSpecialWrite) {
							obj.setDynPropUnboxed(name, v.vTags[src], v.vNums[src], v.vObjs[src]);
							if (v.host != null && (obj.clip == v.host.library || v.host.isWatchedSlotProperty(name)))
								v.host.propertySet(obj, name, v.boxAt(src));
							return;
						}
					}
				}
			} else {
				var record = Std.downcast(raw, SwfAvm2Record);
				if (record != null) {
					if (record.canUseShapeFastPath()) {
						var index = site.field(record.shape);
						if (index >= 0) {
							if (v.vTags[src] == V.TAG_OBJ || record.getShapeTag(index) == V.TAG_OBJ) v.refMutatedSinceGc = true;
							record.dirtyGen = ++v.dirtyCounter;
							record.setShapeSlotUnboxed(index, v.vTags[src], v.vNums[src], v.vObjs[src]);
							return;
						}
						if (v.vTags[src] == V.TAG_OBJ) v.refMutatedSinceGc = true;
						record.dirtyGen = ++v.dirtyCounter;
						record.setShapePropUnboxed(name, v.vTags[src], v.vNums[src], v.vObjs[src]);
						return;
					}
					if (record.geomKind != SwfAvm2Record.GEOM_NONE) {
						var rwCode = VM.classifyRecordWriteProp(record.geomKind, name);
						if (rwCode != 0) {
							v.writeRecordIcScalar(record, rwCode, v.numAt(src));
							return;
						}
					}
					if (v.tryWriteRecordUnboxed(record, name, src))
						return;
				} else if (name == "position" && Std.isOfType(raw, SwfAvm2ByteArray)) {
					var ba:SwfAvm2ByteArray = cast raw;
					var pos = v.intAt(src);
					ba.position = pos < 0 ? 0 : pos;
					return;
				}
			}
		}
		v.setProperty(v.boxAt(dst), name, v.boxAt(src));
	}

	static function lex(v:VM, sp:Int, body:Avm2DecodedBody, name:String, nk:ResolvedNameKind, slot:Int, site:SwfMixedSite):Void {
		var frame = v.current;
		if (tryFastLex(v, frame, sp, site))
			return;
		if (slot >= 0 && slot < body.icCount) {
			if (v.scopeTop == frame.scopeBase && frame.outerScopes.length > 0) {
				var icO = v.icTableFor(body);
				var outers = frame.outerScopes;
				if (icO.kinds[slot] == VM.IC_OUTER_ACT_SLOT) {
					var oiHit = icO.units[slot];
					if (oiHit < outers.length) {
						var seHit = outers[oiHit];
						var rawHit:Dynamic = seHit.value;
						var actHit:Null<SwfAvm2Object> = (rawHit != null && rawHit == icO.cachedObjs[slot])
							? (cast rawHit : SwfAvm2Object)
							: (!seHit.isWith && Std.isOfType(rawHit, SwfAvm2Object) ? (cast rawHit : SwfAvm2Object) : null);
						if (actHit != null && actHit.actGuardId == icO.vtableIds[slot]) {
							var sidHit = icO.targets[slot];
							var stHit = actHit.slotTags[sidHit];
							if (stHit != V.TAG_UNSET) {
								v.vTags[sp] = stHit;
								v.vNums[sp] = actHit.slotNums[sidHit];
								v.vObjs[sp] = stHit == V.TAG_OBJ ? actHit.slotObjs[sidHit] : null;
								return;
							}
						}
					}
				} else if (icO.kinds[slot] == VM.IC_NONE) {
					var oi = outers.length - 1;
					while (oi >= 0) {
						var se = outers[oi];
						if (se.isWith || !Std.isOfType(se.value, SwfAvm2Object))
							break;
						var scObj:SwfAvm2Object = cast se.value;
						if (scObj.actGuardId > 0 && scObj.nameSlots != null) {
							var actSid = scObj.nameSlots.get(name);
							if (actSid != null && actSid < scObj.slotTags.length) {
								var actSt = scObj.slotTags[actSid];
								if (actSt != V.TAG_UNSET) {
									icO.kinds[slot] = VM.IC_OUTER_ACT_SLOT;
									icO.vtableIds[slot] = scObj.actGuardId;
									icO.units[slot] = oi;
									icO.targets[slot] = actSid;
									icO.cachedObjs[slot] = scObj;
									v.vTags[sp] = actSt;
									v.vNums[sp] = scObj.slotNums[actSid];
									v.vObjs[sp] = actSt == V.TAG_OBJ ? scObj.slotObjs[actSid] : null;
									return;
								}
								break;
							}
						}
						if (scObj.has(name))
							break;
						oi--;
					}
				}
			} else if (v.scopeTop == frame.scopeBase + 1 && v.sWith[frame.scopeBase] == 0 && frame.outerScopes.length == 0) {
				var recv = frame.receiver;
				if (validObj(v, recv) && !recv.isStaticContainer && !recv.hasMapProps && v.sVals[frame.scopeBase] == recv && recv != v.global) {
					var icG = v.icTableFor(body);
					var vtL = recv.classInfo != null ? recv.classInfo.vtableId : -1;
					var shL = recv.shape.shapeId;
					if (icG.kinds[slot] == VM.IC_GLOBAL_VAL && icG.vtableIds[slot] == vtL && icG.units[slot] == shL && icG.targets[slot] == v.globalGen) {
						if (recv.clip == null || !recv.clip.hasNamedDisplay(name)) {
							v.vTags[sp] = icG.cachedTags[slot];
							v.vNums[sp] = icG.cachedNums[slot];
							v.vObjs[sp] = icG.cachedObjs[slot];
							return;
						}
					}
					var val = v.resolveLex(frame, nk, true);
					v.writeBoxedAt(sp, val);
					if (val != null && !SwfAvm2Undefined.is(val) && !recv.hasMapProps && recv.nameSlots == null && !recv.has(name) && v.nativeMethod(recv, name) == null) {
						icG.kinds[slot] = VM.IC_GLOBAL_VAL;
						icG.vtableIds[slot] = recv.classInfo != null ? recv.classInfo.vtableId : -1;
						icG.units[slot] = recv.shape.shapeId;
						icG.targets[slot] = v.globalGen;
						icG.cachedTags[slot] = v.vTags[sp];
						icG.cachedNums[slot] = v.vNums[sp];
						icG.cachedObjs[slot] = v.vObjs[sp];
					}
					return;
				}
			}
		}
		v.writeBoxedAt(sp, v.resolveLex(frame, nk, true));
	}

	static inline function storeReturn(v:VM, dst:Int):Void {
		v.vTags[dst] = v.retTag == V.TAG_UNDEFINED ? V.TAG_NULL : v.retTag;
		v.vNums[dst] = v.retNum;
		v.vObjs[dst] = v.retTag == V.TAG_OBJ ? v.retObj : null;
	}

	// A callback may retain its argument array. Never recycle nonempty arrays.
	public static function callNative(v:VM, callback:Array<Dynamic>->Dynamic, start:Int, argc:Int, dst:Int):Void {
		var args:Array<Dynamic> = switch argc {
			case 0: VM.EMPTY_ARGS;
			case 1: [v.boxAt(start)];
			case 2: [v.boxAt(start),v.boxAt(start+1)];
			default: v.popBoxedArgs(start, argc);
		};
		v.writeBoxedAt(dst, callback(args));
	}

	public static function callImplicitAbc(v:VM, fn:SwfAvm2Function, start:Int, argc:Int, dst:Int):Void {
		var body = fn._cachedBody;
		if (body == null) fn._cachedBody = body = v.module.getDecodedBody(fn.unitIndex, fn.methodIndex);
		if (fn.capturedScopes.length != 0 && SwfClosureJit.tryInvokeArena(v, fn, body, start, argc, dst)) {
			v.current.sp = dst;
			return;
		}
		var target = fn.owner != null ? fn.owner : v.global;
		if (fn.capturedScopes.length != 0 && v.canFastBindShortClosure(body, start, argc))
			v.callShortClosureDirect(target, fn, body, start, argc);
		else
			v.executeArenaMethod(target, fn.unitIndex, fn.methodIndex, start, argc, fn.capturedScopes, null, true, body);
		v.current.sp = dst;
		v.vTags[dst] = v.retTag;
		v.vNums[dst] = v.retNum;
		v.vObjs[dst] = v.retTag == V.TAG_OBJ ? v.retObj : null;
	}

	// Verification or the span entry guard established the ABC layout
	// (function, receiver, arguments). AS3 closures keep the captured scopes and
	// their original bound receiver, even across reentrant calls.
	static function callStack(v:VM, sp:Int, argc:Int):Void {
		var start = sp - argc, dst = start - 2;
		var fn = v.vTags[dst] == V.TAG_OBJ ? Std.downcast(v.vObjs[dst], SwfAvm2Function) : null;
		if (fn != null) {
			var callback = @:privateAccess fn.nativeCall;
			if (callback != null) {
				callNative(v, callback, start, argc, dst);
				return;
			}
			if (fn.runtime == v && fn.methodIndex != null) {
				var body = fn._cachedBody;
				if (body == null) fn._cachedBody = body = v.module.getDecodedBody(fn.unitIndex, fn.methodIndex);
				if (fn.capturedScopes.length != 0 && SwfClosureJit.tryInvokeArena(v, fn, body, start, argc, dst))
					return;
				var target = fn.owner;
				if (target == null) {
					var rSlot = dst + 1;
					var rObj = v.vTags[rSlot] == V.TAG_OBJ ? Std.downcast(v.vObjs[rSlot], SwfAvm2Object) : null;
					target = rObj != null ? rObj : v.global;
				}
				if (fn.capturedScopes.length != 0 && v.canFastBindShortClosure(body, start, argc))
					v.callShortClosureDirect(target, fn, body, start, argc);
				else
					v.executeArenaMethod(target, fn.unitIndex, fn.methodIndex, start, argc, fn.capturedScopes, null, true, body);
				v.vTags[dst] = v.retTag;
				v.vNums[dst] = v.retNum;
				v.vObjs[dst] = v.retTag == V.TAG_OBJ ? v.retObj : null;
				return;
			}
		}
		var callee = v.boxAt(dst);
		var receiver = VM.asObject(v.boxAt(dst+1));
		var args = v.popBoxedArgs(start, argc);
		v.writeBoxedAt(dst, fn != null ? fn.callWithReceiver(receiver, args) : v.invokeValue(callee, args));
	}

	static function callSuper(v:VM, dst:Int, argc:Int, name:String, keep:Bool):Void {
		var frame = v.current;
		var receiver = VM.asObject(v.boxAt(dst)) ?? frame.receiver;
		var parent = frame.boundSuper == null ? null : frame.boundSuper.superClass;
		while (parent != null) {
			var method = parent.methods.get(name);
			if (method != null) {
				v.executeArenaMethod(receiver, method.unitIndex, method.methodIndex, dst+1, argc, null, parent, true);
				if (keep) {
					v.vTags[dst] = v.retTag;
					v.vNums[dst] = v.retNum;
					v.vObjs[dst] = v.retObj;
				}
				return;
			}
			parent = parent.superClass;
		}
		var native = v.nativeMethod(receiver, name);
		var value = native == null ? null : v.invokeValue(native, v.popBoxedArgs(dst+1, argc));
		if (keep) v.writeBoxedAt(dst, value);
	}

	// Check every higher-priority property kind before using an ABC trait.
	// Never retain a bound function or a VM object in a shared plan.
	static function call(v:VM, dst:Int, nargs:Int, name:String, packages:Null<Array<String>>, keep:Bool, site:SwfMixedSite):Void {
		if (v.vTags[dst] == V.TAG_OBJ) {
			var raw:Dynamic = v.vObjs[dst];
			var obj = Std.downcast(raw, SwfAvm2Object);
			if (obj != null) {
				if (nargs == 1 && obj == v.global && (name == "int" || name == "Number" || name == "uint" || name == "Boolean")
					&& v.tryGlobalCast(obj, name, dst, keep))
					return;
				if (validObj(v, obj)) {
					var cls = obj.classInfo;
					var noDyn = !obj.hasMapProps && (obj.shape.shapeId <= 0 || site.field(obj.shape) < 0);
					if (cls != null && noDyn && !(obj.clip != null && @:privateAccess obj.isDeferredHostMethod(name)) && site.resolve(obj)) {
						if (!obj.isStaticContainer && obj.icGuardKey > 0 && v.jitEnabled) {
							if (site.picJid == -2) {
								var h = v.resolveDirectSljitForPic(obj, cls, site.unit, site.method, nargs, v.current.depth);
								site.picJid = h != null ? v._picResolvedJid : -1;
							}
							if (site.picJid >= 0) {
								var bundle = cls.jitModule;
								if (bundle != null && bundle.sljitHandle != null) {
									var hdrP = obj.jitHdr != null ? obj.jitHdr : obj.ensureJitHeader();
									var pDepth = _picDepth;
									var picSt = pDepth < 8 ? _picStates[pDepth] : new HlBytes(64);
									_picDepth = pDepth + 1;
									var startGas = v.remaining;
									var fDepth = v.current.depth;
									picSt.setI32(0, startGas);
									var picFlags = (keep ? 1 : 0) | ((fDepth & 0xFF) << 8);
									var rc = SwfSljitNative.rawInvokePicFast(
										bundle.sljitHandle, site.picJid, obj, hdrP, picSt,
										v.vTagsBytes, v.vNumsBytes, v.vObjsNative,
										dst + 1, -1, dst, picFlags
									);
									_picDepth = pDepth;
									if (rc >= 0) {
										v.jitPicEntries++;
										var endGas = picSt.getI32(0);
										if (startGas > endGas)
											v.totalInstructionsExecuted += (startGas - endGas);
										v.remaining = endGas;
										if (rc != 0) {
											if ((rc & 4) != 0) {
												hdrP.setI32(4, 0);
												obj.dirtyGen = ++v.dirtyCounter;
											}
											if ((rc & 2) != 0) {
												v.refMutatedSinceGc = true;
												++v.dirtyCounter;
											}
											if ((rc & 0x100) != 0)
												v.raiseJitTrap(rc & 0xFF, fDepth);
										}
										return;
									}
								}
							}
						}
						v.executeArenaMethod(obj, site.unit, site.method, dst + 1, nargs, null, null, true);
						if (keep) storeReturn(v, dst);
						return;
					}
					if (obj.clip != null && !obj.isStaticContainer && noDyn && site.clipCallCode != 0
						&& (cls == null || !site.checkAnyFixed(cls, false))
						&& !(site.clipCallCode == 7 && v.uiContext != null)
						&& !(nargs > 1 && (site.clipCallCode == 5 || site.clipCallCode == 6))) {
						SwfAvm2DisplayOps.execClipNativeCallFromArena(v, obj, site.clipCallCode, dst + 1, nargs, dst, keep);
						return;
					}
					if (obj.uiPeer != null && obj.clip == null && !obj.isStaticContainer && noDyn
						&& (cls == null || !site.checkAnyFixed(cls, false))) {
						var ucCode = SwfAvm2DisplayOps.classifyUiCall(obj.uiPeer, name);
						if (ucCode != 0 && SwfAvm2DisplayOps.tryExecUiCallFromArena(v, obj.uiPeer, ucCode, dst + 1, nargs, dst, keep))
							return;
					}
				}
			} else if (Std.isOfType(raw, SwfAvm2ByteArray)) {
				var bytes:SwfAvm2ByteArray = cast raw;
				if (nargs == 0 && name == "readInt") {
					var value = bytes.readInt();
					if (keep) number(v, dst, V.TAG_INT, value);
					return;
				}
				if (nargs == 1 && (name == "writeInt" || name == "writeUnsignedInt")) {
					bytes.writeInt(v.intAt(dst + 1));
					if (keep) number(v, dst, V.TAG_NULL, 0);
					return;
				}
			} else if (nargs == 1 && name == "push" && Std.isOfType(raw, Array)) {
				var arr:Array<Dynamic> = cast raw;
				var dense = SwfAvm2Array.asDenseI32(arr);
				if (dense != null && v.vTags[dst + 1] == V.TAG_INT)
					dense.push(v.intAt(dst + 1));
				else {
					if (dense != null) SwfAvm2Array.ensureBoxed(arr);
					if (v.vTags[dst + 1] == V.TAG_OBJ) v.refMutatedSinceGc = true;
					arr.push(v.boxAt(dst + 1));
				}
				if (keep) number(v, dst, V.TAG_INT, arr.length);
				return;
			} else if (name != "prototype" && Std.isOfType(raw, SwfAvm2Class)) {
				var type:SwfAvm2Class = cast raw;
				if (type.isMathClass) {
					var mCode = VM.classifyMathCall(name);
					if (mCode != 0 && v.tryExecMathCallFromArena(mCode, dst + 1, nargs, dst, keep))
						return;
				}
				if (type.runtime == v && type.classInfo != null) {
					var sObj = v.ensureClassStatics(type.classInfo);
					if (validObj(v, sObj) && !sObj.hasDynProp(name) && site.resolve(sObj)) {
						v.executeArenaMethod(sObj, site.unit, site.method, dst + 1, nargs, null, null, true);
						if (keep) storeReturn(v, dst);
						return;
					}
				}
			}
		}
		var receiver = v.boxAt(dst);
		if (nargs == 1 && (name == "int" || name == "Number" || name == "uint" || name == "Boolean")
			&& v.tryGlobalCast(receiver, name, dst, keep)) return;
		// Resolve once, including getters and dynamic overrides.
		var value = v.getPropertyWithPackages(receiver, name, packages);
		if (nargs == 1 && Std.isOfType(value, SwfAvm2Class)) {
			var type:SwfAvm2Class = cast value;
			if (type.runtime == v && type.classInfo == null && (type.className == "int" || type.className == "Number"
				|| type.className == "Boolean" || type.className == "uint")
				&& v.tryExecClassCastFromArena(type, dst + 1, dst, keep)) return;
		}
		var fn = Std.downcast(value, SwfAvm2Function);
		if (fn != null && fn.runtime == v && fn.owner != null && fn.methodIndex != null && @:privateAccess fn.nativeCall == null) {
			v.executeArenaMethod(fn.owner, fn.unitIndex, fn.methodIndex, dst + 1, nargs, fn.capturedScopes, null, true);
			if (keep) storeReturn(v, dst);
			return;
		}
		var result = v.callResolvedProperty(receiver, name, value, v.popBoxedArgs(dst + 1, nargs));
		if (keep) v.writeBoxedAt(dst, result);
	}

	// Fast-return `recv` directly (`IC_SCOPE_THIS`) when `recv` owns `name` on an unmodified
	// single/activation scope, or hit the per-VM `IC_FIND_GLOBAL` cache for global symbols.
	static function find(v:VM, sp:Int, body:Avm2DecodedBody, name:String, packages:Null<Array<String>>, slot:Int, strict:Bool, site:SwfMixedSite):Void {
		var frame = v.current;
		var recv = frame.receiver;
		var actId = -1;
		var actS:SwfAvm2Object = null;
		if (v.scopeTop == frame.scopeBase + 1)
			actId = 0;
		else if (v.scopeTop == frame.scopeBase + 2 && v.sWith[frame.scopeBase + 1] == 0) {
			actS = Std.downcast(v.sVals[frame.scopeBase + 1], SwfAvm2Object);
			if (actS != null && actS.actGuardId > 0 && !actS.hasRawMapEntries() && actS.shape.propCount == 0
				&& !actS.hasInstanceAccessors && actS.nameSlots != null)
				actId = actS.actGuardId;
		}
		if (actId >= 0 && validObj(v, recv) && !recv.isStaticContainer && v.sWith[frame.scopeBase] == 0
			&& v.sVals[frame.scopeBase] == recv && recv != v.global && frame.outerScopes.length == 0
			&& (actId == 0 || !actS.nameSlots.exists(name))) {
			var cls = recv.classInfo;
			var ownedByRecv = (cls != null && site.checkAnyFixed(cls, false)
					&& !(recv.clip != null && @:privateAccess recv.isDeferredHostMethod(name)))
				|| (recv.shape.shapeId > 0 && site.field(recv.shape) >= 0)
				|| (recv.clip != null && (site.clipReadCode != 0 || site.clipWriteCode != 0 || site.clipCallCode != 0))
				|| (recv.uiPeer != null && recv.clip == null && recv.uiPeer.hasProperty(name));
			if (ownedByRecv) {
				v.vTags[sp] = V.TAG_OBJ;
				v.vNums[sp] = 0.;
				v.vObjs[sp] = recv;
				return;
			}
			if (slot >= 0 && slot < body.icCount && cls != null && !recv.hasMapProps
				&& (recv.clip == null || !recv.clip.hasNamedDisplay(name))) {
				var ic = v.icTableFor(body);
				if (ic.kinds[slot] == VM.IC_FIND_GLOBAL && ic.vtableIds[slot] == cls.vtableId
					&& ic.vtableIds2[slot] == actId && ic.units[slot] == recv.shape.shapeId && ic.targets[slot] == v.globalGen) {
					v.vTags[sp] = V.TAG_OBJ;
					v.vNums[sp] = 0.;
					v.vObjs[sp] = ic.cachedObjs[slot];
					return;
				}
				var holder = v.findScopeHolder(frame, name, packages, strict);
				var ref = v.scopeReference(holder, name, packages);
				if (v.isGlobalVal(holder)) {
					ic.kinds[slot] = VM.IC_FIND_GLOBAL;
					ic.vtableIds[slot] = cls.vtableId;
					ic.vtableIds2[slot] = actId;
					ic.units[slot] = recv.shape.shapeId;
					ic.targets[slot] = v.globalGen;
					ic.cachedObjs[slot] = ref;
				}
				v.writeBoxedAt(sp, ref);
				return;
			}
		}
		var holder = v.findScopeHolder(frame, name, packages, strict);
		var ref = v.scopeReference(holder, name, packages);
		v.writeBoxedAt(sp, ref);
	}

	static function property(body:Avm2DecodedBody, op:Int, a:Int, b:Int, c:Int):Null<MixedStep> {
		if (a < 0 || a >= body.namePool.length)
			return null;
		var name = body.nameLocals[a];
		var nk = body.namePool[a];
		var pkgs = body.namePackages[a];
		var late = body.nameStaticFlags[a] == 0;
		if (late && !nk.match(RLate(_))) return null;
		if (op == Op.DELETE_PROP)
			return new MixedStep(late ? 2 : 1, 1, (v, s) -> { Arena.remove(v, s, body, a); });
		if (late) return switch (op) {
			case Op.GET_PROP:
				new MixedStep(2, 1, (v, s) -> {
					var lt = s - 2, lk = s - 1;
					if (b >= 0 && b < body.icCount && v.vTags[lt] == V.TAG_OBJ && v.vTags[lk] == V.TAG_OBJ) {
						var ic = v.icTableFor(body);
						var ck:Dynamic = ic.cachedObjs[b];
						var kr:Dynamic = v.vObjs[lk];
						if (ck != null && (kr == ck || (Std.isOfType(kr, String) && (cast kr : String) == (cast ck : String)))) {
							var tr:Dynamic = v.vObjs[lt];
							var ik = ic.kinds[b];
							if (ik == VM.IC_LATE_DYN_SHAPE && Std.isOfType(tr, SwfAvm2Object)) {
								var o:SwfAvm2Object = cast tr;
								var gk = o.icGuardKey > 0 ? o.icGuardKey : o.clipGuardKey;
								if (gk > 0 && ic.vtableIds[b] == gk) {
									var sl = ic.targets[b];
									var tg = o.dynTags[sl];
									v.vTags[lt] = tg; v.vNums[lt] = o.dynNums[sl];
									v.vObjs[lt] = tg == V.TAG_OBJ ? o.dynObjs[sl] : null;
									return;
								}
							} else if (ik == VM.IC_LATE_REC_SHAPE && Std.isOfType(tr, SwfAvm2Record)) {
								var r:SwfAvm2Record = cast tr;
								if (r.canUseShapeFastPath() && r.shape.shapeId == ic.vtableIds[b]) {
									r.readShapeSlotToArena(ic.targets[b], v.vTags, v.vNums, v.vObjs, lt);
									return;
								}
							}
						}
					}
					if (Arena.tryReadLate(v, s)) return;
					if (b >= 0 && b < body.icCount && v.vTags[lt] == V.TAG_OBJ && v.vTags[lk] == V.TAG_OBJ && Std.isOfType(v.vObjs[lk], String)) {
						var ks:String = cast v.vObjs[lk];
						var tr:Dynamic = v.vObjs[lt];
						if (Std.isOfType(tr, SwfAvm2Object)) {
							var o:SwfAvm2Object = cast tr;
							var gk = o.icGuardKey > 0 ? o.icGuardKey : o.clipGuardKey;
							var cls = o.classInfo;
							if (gk > 0 && o.shape.shapeId > 0 && (cls == null || (!cls.slotsByName.exists(ks) && !cls.getters.exists(ks)))) {
								var sl = o.shape.getSlot(ks);
								if (sl >= 0) {
									var ic = v.icTableFor(body);
									ic.kinds[b] = VM.IC_LATE_DYN_SHAPE; ic.vtableIds[b] = gk; ic.targets[b] = sl; ic.cachedObjs[b] = ks;
									var tg = o.dynTags[sl];
									v.vTags[lt] = tg; v.vNums[lt] = o.dynNums[sl];
									v.vObjs[lt] = tg == V.TAG_OBJ ? o.dynObjs[sl] : null;
									return;
								}
							}
						} else if (Std.isOfType(tr, SwfAvm2Record)) {
							var r:SwfAvm2Record = cast tr;
							if (r.canUseShapeFastPath() && r.shape.shapeId > 0) {
								var sl = r.shape.getSlot(ks);
								if (sl >= 0) {
									var ic = v.icTableFor(body);
									ic.kinds[b] = VM.IC_LATE_REC_SHAPE; ic.vtableIds[b] = r.shape.shapeId; ic.targets[b] = sl; ic.cachedObjs[b] = ks;
									r.readShapeSlotToArena(sl, v.vTags, v.vNums, v.vObjs, lt);
									return;
								}
							}
						}
					}
					v.writeBoxedAt(s - 2, v.getPropertyWithPackages(v.boxAt(s - 2), v.stringAt(s - 1), pkgs));
				});
			case Op.SET_PROP:
				new MixedStep(3, 0, (v, s) -> {
					var lt = s - 3, lk = s - 2, lv = s - 1;
					if (b >= 0 && b < body.icCount && v.vTags[lt] == V.TAG_OBJ && v.vTags[lk] == V.TAG_OBJ) {
						var ic = v.icTableFor(body);
						var ck:Dynamic = ic.cachedObjs[b];
						var kr:Dynamic = v.vObjs[lk];
						if (ck != null && (kr == ck || (Std.isOfType(kr, String) && (cast kr : String) == (cast ck : String)))) {
							var tr:Dynamic = v.vObjs[lt];
							var ik = ic.kinds[b];
							if (ik == VM.IC_LATE_DYN_SHAPE && Std.isOfType(tr, SwfAvm2Object)) {
								var o:SwfAvm2Object = cast tr;
								var gk = o.icGuardKey > 0 ? o.icGuardKey : o.clipGuardKey;
								if (gk > 0 && ic.vtableIds[b] == gk && (v.host == null || o.clip != v.host.library)) {
									o.setDynSlotUnboxed(ic.targets[b], v.vTags[lv], v.vNums[lv], v.vObjs[lv]);
									return;
								}
							} else if (ik == VM.IC_LATE_REC_SHAPE && Std.isOfType(tr, SwfAvm2Record)) {
								var r:SwfAvm2Record = cast tr;
								if (r.canUseShapeFastPath() && r.shape.shapeId == ic.vtableIds[b]) {
									if (v.vTags[lv] == V.TAG_OBJ) v.refMutatedSinceGc = true;
									r.dirtyGen = ++v.dirtyCounter;
									r.setShapeSlotUnboxed(ic.targets[b], v.vTags[lv], v.vNums[lv], v.vObjs[lv]);
									return;
								}
							}
						}
					}
					if (Arena.tryWriteLate(v, s)) return;
					if (b >= 0 && b < body.icCount && v.vTags[lt] == V.TAG_OBJ && v.vTags[lk] == V.TAG_OBJ && Std.isOfType(v.vObjs[lk], String)) {
						var ks:String = cast v.vObjs[lk];
						var tr:Dynamic = v.vObjs[lt];
						if (Std.isOfType(tr, SwfAvm2Object)) {
							var o:SwfAvm2Object = cast tr;
							var gk = o.icGuardKey > 0 ? o.icGuardKey : o.clipGuardKey;
							var cls = o.classInfo;
							if (gk > 0 && o.isDynamicObject()
								&& (o.uiPeer == null || (o.clip != null && !o.uiPeer.hasProperty(ks)))
								&& (cls == null || (!cls.setters.exists(ks) && !cls.slotsByName.exists(ks) && !cls.getters.exists(ks) && !cls.methods.exists(ks)))
								&& (o.clip == null || (SwfAvm2DisplayOps.classifyClipWriteProp(ks) == 0 && ks != "blendMode" && ks != "filters"))
								&& (v.host == null || ((o.clip == null || v.hostIsFiltered) && o.clip != v.host.library && !v.host.isWatchedSlotProperty(ks)))) {
								var sl = o.setDynPropUnboxed(ks, v.vTags[lv], v.vNums[lv], v.vObjs[lv]);
								var ngk = o.icGuardKey > 0 ? o.icGuardKey : o.clipGuardKey;
								if (sl >= 0 && ngk > 0) {
									var ic = v.icTableFor(body);
									ic.kinds[b] = VM.IC_LATE_DYN_SHAPE; ic.vtableIds[b] = ngk; ic.targets[b] = sl; ic.cachedObjs[b] = ks;
								}
								return;
							}
						} else if (Std.isOfType(tr, SwfAvm2Record)) {
							var r:SwfAvm2Record = cast tr;
							if (r.canUseShapeFastPath()) {
								if (v.vTags[lv] == V.TAG_OBJ) v.refMutatedSinceGc = true;
								r.dirtyGen = ++v.dirtyCounter;
								var sl = r.setShapePropUnboxed(ks, v.vTags[lv], v.vNums[lv], v.vObjs[lv]);
								if (sl >= 0 && r.shape.shapeId > 0) {
									var ic = v.icTableFor(body);
									ic.kinds[b] = VM.IC_LATE_REC_SHAPE; ic.vtableIds[b] = r.shape.shapeId; ic.targets[b] = sl; ic.cachedObjs[b] = ks;
								}
								return;
							}
						}
					}
					v.setProperty(v.boxAt(s - 3), v.stringAt(s - 2), v.boxAt(s - 1));
				});
			default: null;
		};
		if ((op == Op.CALL_PROP || op == Op.CONSTRUCT_PROP) && (b < 0 || b > 8192))
			return null;
		return switch (op) {
			case Op.FIND_PROP:
				var site = new SwfMixedSite(name);
				new MixedStep(0, 1, (v, s) -> find(v, s, body, name, pkgs, b, c != 0, site));
			case Op.GET_LEX:
				var site = new SwfMixedSite(name);
				new MixedStep(0, 1, (v, s) -> lex(v, s, body, name, nk, b, site));
			case Op.GET_PROP:
				var site = new SwfMixedSite(name);
				new MixedStep(1, 1, (v, s) -> get(v, s - 1, name, pkgs, site));
			case Op.SET_PROP:
				var site = new SwfMixedSite(name);
				new MixedStep(2, 0, (v, s) -> set(v, s - 2, name, site));
			case Op.CALL_PROP:
				var isLex = (c & 2) != 0;
				var site = new SwfMixedSite(name);
				var keepRes = (c & 1) != 0;
				var icSlot = c >>> 2;
				var castKind = b == 1 ? (name == "int" ? 1 : (name == "Number" ? 2 : (name == "uint" ? 3 : (name == "Boolean" ? 4 : 0)))) : 0;
				if (castKind != 0 && icSlot >= 0 && icSlot < body.icCount) {
					new MixedStep(2, c & 1, (v, s) -> {
						var dst = s - 2;
						if (v.vTags[dst] == V.TAG_OBJ) {
							var ic = v.icTableFor(body);
							var recvObj:Dynamic = v.vObjs[dst];
							if (ic.kinds[icSlot] == VM.IC_CLASS_CAST && ic.targets[icSlot] == castKind
								&& (ic.cachedObjs[icSlot] == recvObj || (Std.isOfType(recvObj, swf.avm2.SwfAvm2PropertyOps.PropertyRef) && (cast recvObj : swf.avm2.SwfAvm2PropertyOps.PropertyRef).holder == v.global))
								&& ic.units[icSlot] == v.globalGen && ic.vtableIds[icSlot] == v.global.shape.shapeId && !v.global.hasMapProps) {
								if (castKind == 1) {
									var iv = v.vTags[dst + 1] == V.TAG_INT ? Std.int(v.vNums[dst + 1]) : v.intAt(dst + 1);
									if (keepRes) number(v, dst, V.TAG_INT, iv);
								} else if (castKind == 2) {
									var fv = (v.vTags[dst + 1] == V.TAG_FLOAT || v.vTags[dst + 1] == V.TAG_INT) ? v.vNums[dst + 1] : v.numAt(dst + 1);
									if (keepRes) number(v, dst, V.TAG_FLOAT, fv);
								} else if (castKind == 3) {
									var uv = v.vTags[dst + 1] == V.TAG_INT ? Std.int(v.vNums[dst + 1]) : v.intAt(dst + 1);
									if (keepRes) number(v, dst, V.TAG_FLOAT, uv < 0 ? (uv : Float) + 4294967296.0 : (uv : Float));
								} else {
									var bv = v.vTags[dst + 1] == V.TAG_BOOL ? (v.vNums[dst + 1] != 0.0) : v.boolAt(dst + 1);
									if (keepRes) number(v, dst, V.TAG_BOOL, bv ? 1 : 0);
								}
								return;
							}
							if (v.tryGlobalCast(recvObj, name, dst, keepRes)) {
								if (!v.global.hasMapProps) {
									ic.kinds[icSlot] = VM.IC_CLASS_CAST;
									ic.units[icSlot] = v.globalGen;
									ic.vtableIds[icSlot] = v.global.shape.shapeId;
									ic.targets[icSlot] = castKind;
									ic.cachedObjs[icSlot] = recvObj;
								}
								return;
							}
						}
						if (!isLex) {
							call(v, dst, 1, name, pkgs, keepRes, site);
						} else {
							var args = v.popBoxedArgs(dst + 1, 1);
							var result = v.invokeValue(v.resolveLex(v.current, nk, true), args);
							if (keepRes) v.writeBoxedAt(dst, result);
						}
					});
				} else if (!isLex) {
					new MixedStep(b + 1, c & 1, (v, s) -> call(v, s - b - 1, b, name, pkgs, keepRes, site));
				} else {
					new MixedStep(b + 1, c & 1, (v, s) -> {
						var dst = s - b - 1;
						if (v.vTags[dst] == V.TAG_OBJ && Std.isOfType(v.vObjs[dst], SwfAvm2Object)) {
							var obj:SwfAvm2Object = cast v.vObjs[dst];
							if (obj != v.global && obj.nameSlots == null && !obj.hasInstanceAccessors && !obj.isStaticContainer && validObj(v, obj)) {
								var cls = obj.classInfo;
								var noDyn = !obj.hasMapProps && (obj.shape.shapeId <= 0 || site.field(obj.shape) < 0);
								if (cls != null && noDyn && !(obj.clip != null && @:privateAccess obj.isDeferredHostMethod(name)) && site.resolve(obj)) {
									call(v, dst, b, name, pkgs, keepRes, site);
									return;
								}
								if (obj.clip != null && noDyn && site.clipCallCode != 0 && (cls == null || !site.checkAnyFixed(cls, false))) {
									call(v, dst, b, name, pkgs, keepRes, site);
									return;
								}
							}
						}
						var args = v.popBoxedArgs(dst + 1, b);
						var result = v.invokeValue(v.resolveLex(v.current, nk, true), args);
						if (keepRes)
							v.writeBoxedAt(dst, result);
					});
				}
			case Op.CONSTRUCT_PROP:
				new MixedStep(b + 1, 1, (v, s) -> {
					var dst = s - b - 1;
					var args = v.popBoxedArgs(dst + 1, b);
					var ctor = v.propertyConstructor(v.boxAt(dst), nk, name, VM.packagesOf(nk));
					v.writeBoxedAt(dst, v.constructValue(ctor, args));
				});
			default: null;
		};
	}

	public static function bind(body:Avm2DecodedBody, pc:Int, instanceInit:Bool):Null<MixedStep> {
		var base = pc << 2;
		var op = body.tape[base];
		var a = body.tape[base + 1];
		var b = body.tape[base + 2];
		var c = body.tape[base + 3];
		switch (op) {
			case Op.GET_LOCAL, Op.SET_LOCAL, Op.KILL_REG, Op.INCR_LOCAL, Op.DECR_LOCAL:
				if (a < 0 || a >= body.numRegs) return null;
			case Op.PUSH_STRING, Op.COERCE_TYPE, Op.IS_TYPE, Op.AS_TYPE:
				if (a < 0 || a >= body.stringConsts.length) return null;
			case Op.PUSH_UINT, Op.PUSH_FLOAT:
				if (a < 0 || a >= body.floatConsts.length) return null;
			default:
		}
		return switch (op) {
			case Op.NOP: new MixedStep(0, 0);
			case Op.COERCE_ANY: new MixedStep(1, 1);
			case Op.GET_THIS: new MixedStep(0, 1, SwfMixedHot.receiver);
			case Op.GET_LOCAL: new MixedStep(0, 1, (v, s) -> copy(v, s, v.current.regBase + a));
			case Op.SET_LOCAL: new MixedStep(1, 0, (v, s) -> copy(v, v.current.regBase + a, s - 1));
			case Op.KILL_REG: new MixedStep(0, 0, (v, s) -> number(v, v.current.regBase + a, V.TAG_UNDEFINED, 0));
			case Op.PUSH_INT: new MixedStep(0, 1, (v, s) -> number(v, s, V.TAG_INT, a));
			case Op.PUSH_UINT, Op.PUSH_FLOAT:
				var f = body.floatConsts[a];
				new MixedStep(0, 1, (v, s) -> number(v, s, V.TAG_FLOAT, f));
			case Op.PUSH_STRING:
				var text = body.stringConsts[a];
				new MixedStep(0, 1, (v, s) -> {
					v.vTags[s] = V.TAG_OBJ;
					v.vNums[s] = 0.;
					v.vObjs[s] = text;
				});
			case Op.PUSH_TRUE, Op.PUSH_FALSE:
				new MixedStep(0, 1, (v, s) -> number(v, s, V.TAG_BOOL, op == Op.PUSH_TRUE ? 1 : 0));
			case Op.PUSH_NAN: new MixedStep(0, 1, (v, s) -> number(v, s, V.TAG_FLOAT, Math.NaN));
			case Op.PUSH_NULL, Op.PUSH_UNDEFINED:
				var tag = op == Op.PUSH_NULL ? V.TAG_NULL : V.TAG_UNDEFINED;
				new MixedStep(0, 1, (v, s) -> number(v, s, tag, 0));
			case Op.POP: new MixedStep(1, 0);
			case Op.NEW_ACTIVATION: new MixedStep(0, 1, (v, s) -> Arena.activation(v, s, body));
			case Op.NEW_FUNCTION if (a == body.unitIndex && b >= 0): new MixedStep(0, 1, (v, s) -> Arena.closure(v, s, a, b));
			case Op.NEW_OBJECT if (a >= 1 && a <= 16):
				var literal = new MixedLiteral(a);
				new MixedStep(a * 2, 1, literal.create);
			case Op.NEW_OBJECT if (a >= 0 && a <= 256):
				new MixedStep(a * 2, 1, (v, s) -> Arena.newObject(v, s, a));
			case Op.NEW_ARRAY if (a >= 0 && a <= 512):
				new MixedStep(a, 1, (v, s) -> Arena.newArray(v, s, a));
			case Op.APPLY_TYPE if (a >= 0 && a <= 64):
				new MixedStep(a + 1, 1, (v, s) -> Arena.applyType(v, s, a));
			case Op.OP_IN: new MixedStep(2, 1, Arena.contains);
			case Op.HAS_NEXT2 if (a >= 0 && b >= 0 && a < body.numRegs && b < body.numRegs):
				new MixedStep(0, 1, (v, s) -> Arena.hasNext2(v, s, a, b));
			case Op.HAS_NEXT: new MixedStep(2, 1, Arena.hasNext);
			case Op.NEXT_NAME: new MixedStep(2, 1, Arena.nextName);
			case Op.NEXT_VALUE: new MixedStep(2, 1, Arena.nextValue);
			case Op.DUP: new MixedStep(1, 2, (v, s) -> copy(v, s, s - 1));
			case Op.SWAP:
				new MixedStep(2, 2, (v, s) -> {
					copy(v, s, s - 2);
					copy(v, s - 2, s - 1);
					copy(v, s - 1, s);
				});
			case Op.PUSH_SCOPE:
				var st = new MixedStep(1, 0, (v, s) -> {
					v.ensureScopeCapacity(v.scopeTop + 2);
					v.sVals[v.scopeTop] = v.boxAt(s - 1);
					v.sWith[v.scopeTop++] = 0;
				});
				st.scope = 1;
				st;
			case Op.POP_SCOPE:
				var st = new MixedStep(0, 0, (v, s) -> {
					v.sVals[--v.scopeTop] = null;
					v.sWith[v.scopeTop] = 0;
				});
				st.scope = -1;
				st;
			case Op.GET_GLOBAL_SCOPE:
				new MixedStep(0, 1, (v, s) -> {
					v.vTags[s] = V.TAG_OBJ;
					v.vNums[s] = 0.;
					v.vObjs[s] = v.global;
				});
			case Op.GET_SLOT if (a > 0):
				new MixedStep(1, 1, (v, s) -> {
					var idx = s - 1;
					if (v.vTags[idx] == V.TAG_OBJ && Std.isOfType(v.vObjs[idx], SwfAvm2Object)) {
						var obj:SwfAvm2Object = cast v.vObjs[idx];
						if (obj != v.global && a < obj.slotTags.length) {
							var tg = obj.slotTags[a];
							if (tg != V.TAG_UNSET) {
								v.vTags[idx] = tg;
								v.vNums[idx] = obj.slotNums[a];
								v.vObjs[idx] = tg == V.TAG_OBJ ? obj.slotObjs[a] : null;
								return;
							}
						}
					}
					v.readSlotAt(VM.asObject(v.boxAt(idx)), v.current.unitIndex, a, idx);
				});
			case Op.SET_SLOT if (a > 0):
				new MixedStep(2, 0, (v, s) -> {
					var idx = s - 2;
					if (v.vTags[idx] == V.TAG_OBJ && Std.isOfType(v.vObjs[idx], SwfAvm2Object)) {
						var obj:SwfAvm2Object = cast v.vObjs[idx];
						if (obj != v.global) {
							obj.setSlotUnboxed(a, v.vTags[s - 1], v.vNums[s - 1], v.vObjs[s - 1]);
							return;
						}
					}
					v.writeSlotAt(VM.asObject(v.boxAt(idx)), v.current.unitIndex, a, s - 1);
				});
			case Op.GET_GLOBAL_SLOT if (a > 0):
				new MixedStep(0, 1, (v, s) -> v.readSlotAt(v.global, v.current.unitIndex, a, s));
			case Op.SET_GLOBAL_SLOT if (a > 0):
				new MixedStep(1, 0, (v, s) -> v.writeSlotAt(v.global, v.current.unitIndex, a, s - 1));
			case Op.GET_SCOPE_OBJ:
				new MixedStep(0, 1, (v, s) -> {
					var idx = v.current.scopeBase + a;
					if (a >= 0 && idx >= v.current.scopeBase && idx < v.scopeTop) {
						var sv:Dynamic = v.sVals[idx];
						if (Std.isOfType(sv, SwfAvm2Object)) {
							v.vTags[s] = V.TAG_OBJ;
							v.vNums[s] = 0.;
							v.vObjs[s] = sv;
						} else {
							v.writeBoxedAt(s, sv);
						}
					} else {
						number(v, s, V.TAG_UNDEFINED, 0);
					}
				});
			case Op.FIND_PROP, Op.GET_LEX, Op.GET_PROP, Op.SET_PROP, Op.DELETE_PROP, Op.CALL_PROP, Op.CONSTRUCT_PROP:
				property(body, op, a, b, c);
			case Op.CALL_STACK if (a >= 0 && a <= 8192):
				new MixedStep(a + 2, 1, (v,s) -> callStack(v, s, a));
			case Op.CONSTRUCT_SUPER if (instanceInit && a >= 0 && a <= 8192):
				new MixedStep(a+1, 0, (v, s) -> SwfAvm2CallOps.constructSuper(v, v.current, s-a, a));
			case Op.CALL_SUPER if (a >= 0 && a < body.namePool.length && body.nameStaticFlags[a] != 0 && b >= 0 && b <= 8192):
				var name = body.nameLocals[a];
				new MixedStep(b+1, c & 1, (v,s) -> callSuper(v, s-b-1, b, name, (c & 1) != 0));
			case Op.TYPE_OF:
				new MixedStep(1, 1, (v,s) -> {
					var dst = s-1;
					var name = switch (v.vTags[dst]) {
						case V.TAG_UNDEFINED, V.TAG_UNSET: "undefined";
						case V.TAG_NULL: "object";
						case V.TAG_BOOL: "boolean";
						case V.TAG_INT, V.TAG_FLOAT: "number";
						default: v.typeOf(v.vObjs[dst]);
					};
					v.vTags[dst] = V.TAG_OBJ;
					v.vNums[dst] = 0.;
					v.vObjs[dst] = name;
				});
			case Op.CONSTRUCT if (a >= 0 && a <= 8192):
				new MixedStep(a + 1, 1, (v, s) -> {
					var i = s - a - 1;
					v.writeBoxedAt(i, v.constructValue(v.boxAt(i), v.popBoxedArgs(i + 1, a)));
				});
			case Op.CONVERT_INT: new MixedStep(1, 1, (v, s) -> {
				var idx = s - 1;
				if (v.vTags[idx] != V.TAG_INT)
					number(v, idx, V.TAG_INT, v.intAt(idx));
			});
			case Op.CONVERT_DOUBLE: new MixedStep(1, 1, (v, s) -> {
				var idx = s - 1;
				var t = v.vTags[idx];
				if (t == V.TAG_INT) v.vTags[idx] = V.TAG_FLOAT;
				else if (t != V.TAG_FLOAT) number(v, idx, V.TAG_FLOAT, v.numAt(idx));
			});
			case Op.CONVERT_UINT:
				new MixedStep(1, 1, (v, s) -> number(v, s - 1, V.TAG_FLOAT, SwfAvm2Builtins.toUInt(v.boxAt(s - 1))));
			case Op.OP_NOT, Op.CONVERT_BOOL:
				new MixedStep(1, 1, (v, s) -> number(v, s - 1, V.TAG_BOOL, v.boolAt(s - 1) == (op == Op.CONVERT_BOOL) ? 1 : 0));
			case Op.COERCE_STRING, Op.CONVERT_STRING:
				new MixedStep(1, 1, (v, s) -> {
					var t = v.vTags[s - 1];
					var nullable = op == Op.COERCE_STRING && (t == V.TAG_NULL || t == V.TAG_UNDEFINED);
					v.writeBoxedAt(s - 1, nullable ? null : v.stringAt(s - 1));
				});
			case Op.COERCE_OBJECT, Op.COERCE_TYPE if (op == Op.COERCE_OBJECT || body.stringConsts[a] == "Object"):
				new MixedStep(1, 1, (v, s) -> {
					if (v.vTags[s - 1] == V.TAG_UNDEFINED || v.vTags[s - 1] == V.TAG_UNSET) number(v, s - 1, V.TAG_NULL, 0);
				});
			case Op.COERCE_TYPE:
				var type = body.stringConsts[a];
				new MixedStep(1, 1, (v, s) -> v.writeBoxedAt(s - 1, v.coerceToTypeName(v.boxAt(s - 1), type)));
			case Op.AS_TYPE, Op.IS_TYPE:
				var type = body.stringConsts[a];
				new MixedStep(1, 1, (v, s) -> {
					var value = v.boxAt(s - 1);
					var ok = v.matchesTypeName(value, type);
					if (op == Op.IS_TYPE)
						number(v, s - 1, V.TAG_BOOL, ok ? 1 : 0);
					else
						v.writeBoxedAt(s - 1, ok ? value : null);
				});
			case Op.OP_AS, Op.OP_IS, Op.INSTANCE_OF:
				new MixedStep(2, 1, (v, s) -> {
					var ok = v.isInstanceOf(v.boxAt(s - 2), v.boxAt(s - 1));
					if (op != Op.OP_AS)
						number(v, s - 2, V.TAG_BOOL, ok ? 1 : 0);
					else if (!ok)
						number(v, s - 2, V.TAG_NULL, 0);
				});
			case Op.INCR_LOCAL, Op.DECR_LOCAL: numeric(b != 0 ? R.ADD_I : R.ADD_F, b != 0, a, op == Op.INCR_LOCAL ? 1 : -1);
			case Op.OP_IINCR, Op.OP_IDECR: numeric(R.ADD_I, true, -1, op == Op.OP_IINCR ? 1 : -1);
			case Op.OP_INCR, Op.OP_DECR: numeric(R.ADD_F, false, -1, op == Op.OP_INCR ? 1 : -1);
			case Op.OP_IADD: numeric(R.ADD_I, true);
			case Op.OP_ISUB: numeric(R.SUB_I, true);
			case Op.OP_IMUL: numeric(R.MUL_I, true);
			case Op.OP_AND: numeric(R.AND_I, true);
			case Op.OP_OR: numeric(R.OR_I, true);
			case Op.OP_XOR: numeric(R.XOR_I, true);
			case Op.OP_SHL: numeric(R.SHL_I, true);
			case Op.OP_SHR: numeric(R.SHR_I, true);
			case Op.OP_USHR: numeric(R.USHR_I, true);
			case Op.OP_ADD: new MixedStep(2, 1, dynamicAdd);
			case Op.OP_SUB: numeric(R.SUB_F, false);
			case Op.OP_MUL: numeric(R.MUL_F, false);
			case Op.OP_DIV: numeric(R.DIV_F, false);
			case Op.OP_MOD: numeric(R.MOD_F, false);
			case Op.OP_SIGN1, Op.OP_SIGN8, Op.OP_SIGN16:
				var shift = op == Op.OP_SIGN1 ? 31 : op == Op.OP_SIGN8 ? 24 : 16;
				new MixedStep(1, 1, (v,s) -> number(v, s-1, V.TAG_INT, VM.safeShr32(VM.safeShl32(v.intAt(s-1),shift), shift)));
			case Op.OP_NEG: new MixedStep(1, 1, (v, s) -> number(v, s - 1, V.TAG_FLOAT, -v.numAt(s - 1)));
			case Op.OP_INEG: new MixedStep(1, 1, (v, s) -> number(v, s - 1, V.TAG_INT, -v.intAt(s - 1)));
			case Op.OP_BITNOT: new MixedStep(1, 1, (v, s) -> number(v, s - 1, V.TAG_INT, ~v.intAt(s - 1)));
			case Op.OP_EQ, Op.OP_PHYSEQ, Op.OP_LT, Op.OP_LTE, Op.OP_GT, Op.OP_GTE:
				var cond = condition([Op.J_EQ, Op.J_PHYSEQ, Op.J_LT, Op.J_LTE, Op.J_GT, Op.J_GTE][op - Op.OP_EQ]);
				new MixedStep(2, 1, (v, s) -> number(v, s - 2, V.TAG_BOOL, cond(v, s) ? 1 : 0));
			case Op.SWITCH if (a >= 0 && b >= 0 && b < body.switchTables.length):
				var cases = body.switchTables[b];
				if (cases.length == 0 || cases.length > 32) return null;
				var st = new MixedStep(1, 0);
				st.target = a;
				st.cases = cases;
				st.read = (v, s, _) -> v.intAt(s - 1);
				st;
			case Op.JUMP if (a >= 0 && b >= Op.J_ALWAYS && b <= Op.J_NOTGTE):
				var st = new MixedStep(b == Op.J_ALWAYS ? 0 : b <= Op.J_FALSE ? 1 : 2, 0);
				st.target = a;
				if (b != Op.J_ALWAYS) {
					var test = condition(b);
					st.read = (v, s, _) -> test(v, s) ? 1.0 : 0.0;
				}
				st;
			case Op.GET_SUPER if (body.nameStaticFlags[a] != 0):
				var sProp = body.nameLocals[a];
				new MixedStep(1, 1, (v, s) -> {
					var recv = SwfAvm2Runtime.asObject(v.boxAt(s - 1)) ?? v.current.receiver;
					v.current.sp = s - 1;
					v.writeBoxedAt(s - 1, v.readSuperProperty(v.current, recv, sProp));
				});
			case Op.SET_SUPER if (body.nameStaticFlags[a] != 0):
				var wProp = body.nameLocals[a];
				new MixedStep(2, 0, (v, s) -> {
					var val = v.boxAt(s - 1);
					var recv = SwfAvm2Runtime.asObject(v.boxAt(s - 2)) ?? v.current.receiver;
					v.current.sp = s - 2;
					v.writeSuperProperty(v.current, recv, wProp, val);
				});
			case Op.MOPS_LI8, Op.MOPS_LI16, Op.MOPS_LI32, Op.MOPS_LF32, Op.MOPS_LF64:
				var mOpL = op;
				new MixedStep(1, 1, (v, s) -> {
					var addr = v.intAt(s - 1);
					var dm = @:privateAccess v.ensureDomainMemory();
					switch (mOpL) {
						case Op.MOPS_LI8: number(v, s - 1, V.TAG_INT, dm.mopsLi8(addr));
						case Op.MOPS_LI16: number(v, s - 1, V.TAG_INT, dm.mopsLi16(addr));
						case Op.MOPS_LI32: number(v, s - 1, V.TAG_INT, dm.mopsLi32(addr));
						case Op.MOPS_LF32: number(v, s - 1, V.TAG_FLOAT, dm.mopsLf32(addr));
						default: number(v, s - 1, V.TAG_FLOAT, dm.mopsLf64(addr));
					}
				});
			case Op.MOPS_SI8, Op.MOPS_SI16, Op.MOPS_SI32, Op.MOPS_SF32, Op.MOPS_SF64:
				var mOpS = op;
				new MixedStep(2, 0, (v, s) -> {
					var addr = v.intAt(s - 1);
					var dm = @:privateAccess v.ensureDomainMemory();
					switch (mOpS) {
						case Op.MOPS_SI8: dm.mopsSi8(addr, v.intAt(s - 2));
						case Op.MOPS_SI16: dm.mopsSi16(addr, v.intAt(s - 2));
						case Op.MOPS_SI32: dm.mopsSi32(addr, v.intAt(s - 2));
						case Op.MOPS_SF32: dm.mopsSf32(addr, v.numAt(s - 2));
						default: dm.mopsSf64(addr, v.numAt(s - 2));
					}
				});
			case Op.THROW:
				var st = new MixedStep(1, 0, (v, s) -> v.throwAt(s - 1));
				st.returns = true;
				st;
			case Op.RET_VOID, Op.RET_VALUE:
				var st = new MixedStep(op == Op.RET_VOID ? 0 : 1, 0, (v, s) -> {
					v.retTag = op == Op.RET_VOID ? V.TAG_NULL : v.vTags[s - 1];
					v.retNum = op == Op.RET_VOID ? 0.0 : v.vNums[s - 1];
					v.retObj = v.retTag == V.TAG_OBJ ? v.vObjs[s - 1] : null;
				});
				st.returns = true;
				st;
			default: null;
		};
	}
}
#end
