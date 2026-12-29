package swf.avm2.jit;

import format.hl.Data;
import haxe.io.Bytes;
import haxe.io.BytesOutput;

/**
 * Pure-Haxe HashLink Bytecode (`HLB` v4) binary writer.
 * Enables `SwfAbcToHlJit` to emit executable `.hl` modules in memory at runtime
 * directly from raw `.swf` ABC bytecode without external compilers.
 */
class SwfHlBytecodeWriter {
	static final OP_ARGS:Array<Int> = [
		2, 2, 2, 2, 2, 2, 1, // OMov..ONull
		3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, // OAdd..OXor
		2, 2, 1, 1, // ONeg..ODecr
		2, 3, 4, 5, 6, -1, -1, -1, -1, // OCall0..OCallClosure
		2, 3, 3, // OStaticClosure..OVirtualClosure
		2, 2, 3, 3, 2, 2, 3, 3, // OGetGlobal..ODynSet
		2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 1, // OJTrue..OJAlways
		2, 2, 2, 2, 2, 2, 2, // OToDyn..OToVirtual
		0, 1, 1, 1, -1, 1, 2, 1, // OLabel..OEndTrap
		3, 3, 3, 3, 3, 3, 3, 3, // OGetUI8..OSetArray
		1, 2, 2, 2, 2, // ONew..OGetTID
		2, 2, 2, // ORef..OSetref
		-1, 2, 2, 4, 3, // OMakeEnum..OSetEnumField
		0, 2, 3, 0, 3, 3, 1 // OAssert..OCatch
	];

	public static inline function writeIndex(o:BytesOutput, v:Int):Void {
		if (v >= 0 && v < 0x80) {
			o.writeByte(v);
		} else if (v >= 0 && v < 0x2000) {
			o.writeByte(0x80 | (v >> 8));
			o.writeByte(v & 0xFF);
		} else if (v < 0 && v > -0x2000) {
			var nv = -v;
			o.writeByte(0x80 | 0x20 | (nv >> 8));
			o.writeByte(nv & 0xFF);
		} else if (v >= 0) {
			o.writeByte(0x80 | 0x40 | ((v >> 24) & 31));
			o.writeByte((v >> 16) & 0xFF);
			o.writeByte((v >> 8) & 0xFF);
			o.writeByte(v & 0xFF);
		} else {
			var nv = -v;
			o.writeByte(0x80 | 0x40 | 0x20 | ((nv >> 24) & 31));
			o.writeByte((nv >> 16) & 0xFF);
			o.writeByte((nv >> 8) & 0xFF);
			o.writeByte(nv & 0xFF);
		}
	}

	public static function write(d:Data):Bytes {
		var o = new BytesOutput();
		o.writeString("HLB");
		o.writeByte(4); // HL bytecode v4
		writeIndex(o, 0); // flags = 0 (no debug table overhead)
		writeIndex(o, d.ints.length);
		writeIndex(o, d.floats.length);
		writeIndex(o, d.strings.length);
		writeIndex(o, d.types.length);
		writeIndex(o, d.globals.length);
		writeIndex(o, d.natives.length);
		writeIndex(o, d.functions.length);
		writeIndex(o, d.constants != null ? d.constants.length : 0);
		writeIndex(o, d.entryPoint);

		for (v in d.ints)
			o.writeInt32(v);
		for (v in d.floats)
			o.writeDouble(v);

		var sbuf = new BytesOutput();
		var slens:Array<Int> = [];
		var strMap = new Map<String, Int>();
		for (idx in 0...d.strings.length) {
			var s = d.strings[idx];
			strMap.set(s, idx);
			var sb = Bytes.ofString(s);
			slens.push(sb.length);
			sbuf.write(sb);
			sbuf.writeByte(0);
		}
		var sbytes = sbuf.getBytes();
		o.writeInt32(sbytes.length);
		o.write(sbytes);
		for (len in slens)
			writeIndex(o, len);

		inline function typeIdx(t:HLType):Int {
			var found = -1;
			for (idx in 0...d.types.length) {
				if (d.types[idx] == t) {
					found = idx;
					break;
				}
			}
			if (found < 0)
				throw 'Unregistered HLType: $t';
			return found;
		}

		for (t in d.types) {
			switch (t) {
				case HVoid: o.writeByte(0);
				case HUi8: o.writeByte(1);
				case HUi16: o.writeByte(2);
				case HI32: o.writeByte(3);
				case HI64: o.writeByte(4);
				case HF32: o.writeByte(5);
				case HF64: o.writeByte(6);
				case HBool: o.writeByte(7);
				case HBytes: o.writeByte(8);
				case HDyn: o.writeByte(9);
				case HFun(f):
					o.writeByte(10);
					o.writeByte(f.args.length);
					for (a in f.args)
						writeIndex(o, typeIdx(a));
					writeIndex(o, typeIdx(f.ret));
				case HObj(p):
					o.writeByte(11);
					writeIndex(o, strMap.get(p.name));
					writeIndex(o, p.tsuper == null ? -1 : typeIdx(p.tsuper));
					writeIndex(o, p.globalValue == null ? 0 : p.globalValue + 1);
					writeIndex(o, p.fields.length);
					writeIndex(o, p.proto.length);
					writeIndex(o, p.bindings.length);
					for (fl in p.fields) {
						writeIndex(o, strMap.get(fl.name));
						writeIndex(o, typeIdx(fl.t));
					}
					for (pr in p.proto) {
						writeIndex(o, strMap.get(pr.name));
						writeIndex(o, pr.findex);
						writeIndex(o, pr.pindex);
					}
					for (b in p.bindings) {
						writeIndex(o, b.fid);
						writeIndex(o, b.mid);
					}
				case HArray: o.writeByte(12);
				case HType: o.writeByte(13);
				case HRef(rt):
					o.writeByte(14);
					writeIndex(o, typeIdx(rt));
				default:
					throw 'Unsupported HLType in writer: $t';
			}
		}

		for (g in d.globals)
			writeIndex(o, typeIdx(g));

		for (n in d.natives) {
			writeIndex(o, strMap.get(n.lib));
			writeIndex(o, strMap.get(n.name));
			writeIndex(o, typeIdx(n.t));
			writeIndex(o, n.findex);
		}

		for (fn in d.functions) {
			writeIndex(o, typeIdx(fn.t));
			writeIndex(o, fn.findex);
			writeIndex(o, fn.regs.length);
			writeIndex(o, fn.ops.length);
			for (r in fn.regs)
				writeIndex(o, typeIdx(r));
			for (op in fn.ops) {
				var opId = Type.enumIndex(op);
				o.writeByte(opId);
				var params = Type.enumParameters(op);
				switch (OP_ARGS[opId]) {
					case -1:
						if (opId == 70) { // OSwitch(reg, cases, end)
							writeIndex(o, params[0]);
							var cases:Array<Int> = params[1];
							writeIndex(o, cases.length);
							for (c in cases)
								writeIndex(o, c);
							writeIndex(o, params[2]);
						} else {
							writeIndex(o, params[0]);
							writeIndex(o, params[1]);
							var arr:Array<Int> = params[2];
							writeIndex(o, arr.length);
							for (x in arr)
								writeIndex(o, x);
						}
					default:
						for (p in params) {
							if (Std.isOfType(p, Bool))
								writeIndex(o, (p : Bool) ? 1 : 0);
							else
								writeIndex(o, (p : Int));
						}
				}
			}
		}

		if (d.constants != null) {
			for (c in d.constants) {
				writeIndex(o, c.global);
				writeIndex(o, c.fields.length);
				for (f in c.fields)
					writeIndex(o, f);
			}
		}

		return o.getBytes();
	}
}
