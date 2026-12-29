package swf.avm2.aot;

import format.abc.Data.ABCData;
import format.abc.Data.IName;
import format.abc.Data.Index;
import format.swf.Data.SWFTag;
import haxe.io.Bytes;
import haxe.io.BytesInput;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.AbcMethodTrait;
import swf.avm2.SwfAbcModule.AbcSlotTrait;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;

private enum abstract AotValType(String) to String {
	var TUnset = "";
	var TInt = "Int";
	var TFloat = "Float";
	var TBool = "Bool";
	var TString = "String";
	var TThis = "THIS";
	var TDynamic = "Dynamic";
}

private typedef AotExpr = {
	var code:String;
	var ty:String;
	var isSelfScope:Bool;
};

private typedef AotBlock = {
	var id:Int;
	var startPc:Int;
	var endPc:Int; // exclusive
	var opGas:Int;
};

/**
 * Pure-Haxe Ahead-of-Time (AOT) Compiler from raw AVM2 ABC bytecode (`SwfAbcModule` / `.swf`)
 * into strictly sandboxed, zero-boxing, rollback-capable Haxe source code.
 *
 * Key properties:
 * - Zero global/static leakage: every instance holds `ctx:SwfAotSandboxContext`
 * - Amortized basic-block gas metering (`ctx.gas -= blockOps; if (ctx.gas <= 0) ctx.trapGas();`)
 *   preserving deterministic protection against infinite loops and runaway recursion
 * - Natural loop reconstruction (`while (true)`) so both HashLink x86_64 JIT and HL/C (`gcc/clang -O3`)
 *   compile hot loops directly into native CPU registers without switch-dispatch overhead
 * - Zero-reflection typed struct `captureFields()` / `restoreFields()` for sub-microsecond rollback
 */
class SwfAbcToHaxeCompiler {
	final module:SwfAbcModule;
	final targetPackage:String;
	final compiledClasses:Map<String, AbcClassInfo> = new Map();

	public function new(module:SwfAbcModule, targetPackage:String = "swf.avm2.aot.gen") {
		this.module = module;
		this.targetPackage = targetPackage;
	}

	public static function fromSwfBytes(swfBytes:Bytes, targetPackage:String = "swf.avm2.aot.gen"):SwfAbcToHaxeCompiler {
		var swf = new format.swf.Reader(new BytesInput(swfBytes)).read();
		var abcs:Array<ABCData> = [];
		for (tag in swf.tags) {
			switch (tag) {
				case TActionScript3(data, _):
					abcs.push(new format.abc.Reader(new BytesInput(data)).read());
				default:
			}
		}
		return new SwfAbcToHaxeCompiler(SwfAbcModule.fromAbcList(abcs), targetPackage);
	}

	public static function aotClassIdent(qname:String):String {
		var clean = ~/[^A-Za-z0-9_]/g.replace(qname, "_");
		return 'Aot_$clean';
	}

	public static function aotFieldIdent(name:String):String {
		var clean = ~/[^A-Za-z0-9_]/g.replace(name, "_");
		return 'f_$clean';
	}

	public static function aotMethodIdent(name:String):String {
		var clean = ~/[^A-Za-z0-9_]/g.replace(name, "_");
		return 'm_$clean';
	}

	/** Compile selected classes (or all non-Flash-Boot classes if `classNames == null`) into a single `.hx` module. */
	public function compileModule(?classNames:Array<String>, moduleFileName:String = "GeneratedSwfAot"):String {
		compiledClasses.clear();
		var targets:Array<AbcClassInfo> = [];
		if (classNames != null) {
			for (cn in classNames) {
				var ci = module.classesByName.get(cn);
				if (ci != null && !compiledClasses.exists(ci.qualifiedName)) {
					compiledClasses.set(ci.qualifiedName, ci);
					targets.push(ci);
				}
			}
		} else {
			for (unitClasses in module.classesByUnit) {
				for (ci in unitClasses) {
					if (StringTools.startsWith(ci.qualifiedName, "flash.") || StringTools.startsWith(ci.qualifiedName, "haxe."))
						continue;
					if (!compiledClasses.exists(ci.qualifiedName)) {
						compiledClasses.set(ci.qualifiedName, ci);
						targets.push(ci);
					}
				}
			}
		}

		var out = new StringBuf();
		if (targetPackage != null && targetPackage.length > 0)
			out.add('package $targetPackage;\n\n');
		else
			out.add('package;\n\n');

		out.add('import swf.avm2.aot.SwfAotSandbox;\n');
		out.add('import swf.avm2.aot.SwfAotSandbox.SwfAotObject;\n');
		out.add('import swf.avm2.aot.SwfAotSandbox.SwfAotSandboxContext;\n\n');
		out.add('class $moduleFileName {\n\tpublic static inline var COMPILER_VERSION:String = "1.0.0-pure-haxe-aot";\n}\n\n');

		for (cls in targets) {
			emitClass(out, cls);
			out.add("\n");
		}
		return out.toString();
	}

	function mapAs3Type(as3Type:Null<String>):String {
		if (as3Type == null || as3Type == "" || as3Type == "*" || as3Type == "Object")
			return "Dynamic";
		return switch (as3Type) {
			case "int", "uint": "Int";
			case "Number": "Float";
			case "Boolean": "Bool";
			case "String": "String";
			case "Void", "void": "Void";
			default:
				if (compiledClasses.exists(as3Type))
					aotClassIdent(as3Type);
				else
					"Dynamic";
		};
	}

	function defaultLiteralForType(hxType:String, rawDefault:Dynamic):String {
		return switch (hxType) {
			case "Int": rawDefault != null && Std.isOfType(rawDefault, Int) ? Std.string(rawDefault) : "0";
			case "Float":
				if (rawDefault != null && (Std.isOfType(rawDefault, Float) || Std.isOfType(rawDefault, Int)))
					formatFloatLiteral( rawDefault );
				else
					"0.0";
			case "Bool": rawDefault == true ? "true" : "false";
			case "String": rawDefault != null && Std.isOfType(rawDefault, String) ? quoteString(cast rawDefault) : "null";
			default: "null";
		};
	}

	function emitClass(out:StringBuf, cls:AbcClassInfo):Void {
		var hxCls = aotClassIdent(cls.qualifiedName);
		var parentCls = (cls.superName != null && compiledClasses.exists(cls.superName))
			? aotClassIdent(cls.superName) : "SwfAotObject";

		out.add('@:keep\nclass $hxCls extends $parentCls {\n');

		// 1. Emit typed unboxed fields for own slots
		var sortedSlots:Array<AbcSlotTrait> = [for (st in cls.slotsByName) st];
		sortedSlots.sort((a, b) -> a.slotId - b.slotId);

		var ownSlots:Array<AbcSlotTrait> = [];
		for (st in sortedSlots) {
			if (cls.superClass != null && cls.superClass.slotsByName.exists(st.name))
				continue;
			ownSlots.push(st);
			var fIdent = aotFieldIdent(st.name);
			var fType = mapAs3Type(st.typeName);
			var defLit = defaultLiteralForType(fType, st.defaultValue);
			out.add('\tpublic var $fIdent:$fType = $defLit;\n');
		}
		if (ownSlots.length > 0)
			out.add("\n");

		// 2. Emit constructor (with isolated SwfAotSandboxContext)
		var unit = module.units[cls.unitIndex];
		var ctorArgs = getMethodSignature(unit.abc, cls.iinitMethodIndex);
		var ctorParams = ["ctx:SwfAotSandboxContext"];
		for (i in 0...ctorArgs.paramTypes.length)
			ctorParams.push('p${i + 1}:${ctorArgs.paramTypes[i]}');

		out.add('\tpublic function new(${ctorParams.join(", ")}) {\n');
		if (parentCls == "SwfAotObject")
			out.add('\t\tsuper(ctx, ${quoteString(cls.qualifiedName)});\n');
		else
			out.add('\t\tsuper(ctx);\n');

		var ctorBody = module.getDecodedBody(cls.unitIndex, cls.iinitMethodIndex);
		if (ctorBody != null && ctorBody.opCount > 1) {
			emitMethodBody(out, cls, ctorBody, ctorArgs.paramTypes, "Void", true);
		}
		out.add('\t}\n\n');

		// 3. Emit all instance methods
		var methodNames = [for (k in cls.methods.keys()) k];
		methodNames.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		var ownMethods:Array<{name:String, trait:AbcMethodTrait, sig:{paramTypes:Array<String>, retType:String}}> = [];

		for (mName in methodNames) {
			var mt = cls.methods.get(mName);
			var isOverride = cls.superClass != null && compiledClasses.exists(cls.superName) && cls.superClass.methods.exists(mName);
			if (isOverride && cls.superClass.methods.get(mName).methodIndex == mt.methodIndex
				&& cls.superClass.methods.get(mName).unitIndex == mt.unitIndex)
				continue;

			var mUnit = module.units[mt.unitIndex];
			var sig = getMethodSignature(mUnit.abc, mt.methodIndex);
			ownMethods.push({name: mName, trait: mt, sig: sig});

			var params = [for (i in 0...sig.paramTypes.length) 'p${i + 1}:${sig.paramTypes[i]}'];
			var ovPrefix = isOverride ? "override " : "";
			out.add('\t${ovPrefix}public function ${aotMethodIdent(mName)}(${params.join(", ")}):${sig.retType} {\n');
			var body = module.getDecodedBody(mt.unitIndex, mt.methodIndex);
			if (body != null) {
				emitMethodBody(out, cls, body, sig.paramTypes, sig.retType, false);
			} else if (sig.retType != "Void") {
				out.add('\t\treturn ${defaultLiteralForType(sig.retType, null)};\n');
			}
			out.add('\t}\n\n');
		}

		// 4. Emit zero-reflection typed struct snapshot capture & restore (sub-microsecond rollback!)
		out.add('\toverride public function captureFields():Dynamic {\n');
		if (sortedSlots.length == 0) {
			out.add('\t\treturn null;\n');
		} else {
			out.add('\t\treturn {\n');
			for (i in 0...sortedSlots.length) {
				var fId = aotFieldIdent(sortedSlots[i].name);
				var comma = i + 1 < sortedSlots.length ? "," : "";
				out.add('\t\t\t$fId: this.$fId$comma\n');
			}
			out.add('\t\t};\n');
		}
		out.add('\t}\n\n');

		out.add('\toverride public function restoreFields(state:Dynamic):Void {\n');
		if (sortedSlots.length > 0) {
			out.add('\t\tif (state == null) return;\n');
			for (st in sortedSlots) {
				var fId = aotFieldIdent(st.name);
				var fType = mapAs3Type(st.typeName);
				out.add('\t\tthis.$fId = (state.$fId : $fType);\n');
			}
		}
		out.add('\t}\n\n');

		// 5. Emit O(1) switch dispatchers for dynamic property access
		out.add('\toverride public function getPropDyn(name:String):Dynamic {\n');
		out.add('\t\treturn switch (name) {\n');
		for (st in sortedSlots)
			out.add('\t\t\tcase ${quoteString(st.name)}: this.${aotFieldIdent(st.name)};\n');
		out.add('\t\t\tdefault: super.getPropDyn(name);\n\t\t};\n\t}\n\n');

		out.add('\toverride public function setPropDyn(name:String, value:Dynamic):Void {\n');
		out.add('\t\tswitch (name) {\n');
		for (st in sortedSlots) {
			var fId = aotFieldIdent(st.name);
			var fType = mapAs3Type(st.typeName);
			out.add('\t\t\tcase ${quoteString(st.name)}: this.$fId = ${coerceExpr("value", "Dynamic", fType)};\n');
		}
		out.add('\t\t\tdefault: super.setPropDyn(name, value);\n\t\t}\n\t}\n\n');

		out.add('\toverride public function callPropDyn(name:String, args:Array<Dynamic>):Dynamic {\n');
		out.add('\t\tswitch (name) {\n');
		for (mName in methodNames) {
			var mt = cls.methods.get(mName);
			var sig = getMethodSignature(module.units[mt.unitIndex].abc, mt.methodIndex);
			var callArgs = [
				for (i in 0...sig.paramTypes.length)
					coerceExpr('args != null && args.length > $i ? args[$i] : null', "Dynamic", sig.paramTypes[i])
			];
			if (sig.retType == "Void") {
				out.add('\t\t\tcase ${quoteString(mName)}: this.${aotMethodIdent(mName)}(${callArgs.join(", ")}); return null;\n');
			} else {
				out.add('\t\t\tcase ${quoteString(mName)}: return this.${aotMethodIdent(mName)}(${callArgs.join(", ")});\n');
			}
		}
		out.add('\t\t\tdefault: return super.callPropDyn(name, args);\n\t\t}\n\t}\n');

		out.add('}\n');
	}

	function getMethodSignature(abc:ABCData, methodIndex:Int):{paramTypes:Array<String>, retType:String} {
		if (methodIndex < 0 || methodIndex >= abc.methodTypes.length)
			return {paramTypes: [], retType: "Dynamic"};
		var mt = abc.methodTypes[methodIndex];
		var pTypes:Array<String> = [];
		for (arg in mt.args) {
			var tName = arg == null || arg.asInt() == 0 ? "*" : SwfAbcModule.qualifiedName(abc, arg, true);
			pTypes.push(mapAs3Type(tName));
		}
		var rName = mt.ret == null ? "Void" : (mt.ret.asInt() == 0 ? "*" : SwfAbcModule.qualifiedName(abc, mt.ret, true));
		return {paramTypes: pTypes, retType: mapAs3Type(rName)};
	}

	function inferRegisterTypes(cls:AbcClassInfo, body:Avm2DecodedBody, paramTypes:Array<String>):Array<String> {
		var regCount = body.numRegs > (paramTypes.length + 1) ? body.numRegs : (paramTypes.length + 1);
		var types:Array<String> = [for (_ in 0...regCount) (TUnset : String)];
		types[0] = aotClassIdent(cls.qualifiedName);
		for (i in 0...paramTypes.length)
			types[i + 1] = paramTypes[i];

		var tape = body.tape;
		var opCount = body.opCount;

		// Two-pass abstract stack scan to infer precise unboxed types for local registers
		for (_ in 0...2) {
			var stack:Array<String> = [];
			function popT():String
				return stack.length > 0 ? stack.pop() : "Dynamic";
			function mergeReg(r:Int, ty:String):Void {
				if (r <= paramTypes.length || r >= regCount || ty == "")
					return;
				var cur = types[r];
				if (cur == "" || cur == ty)
					types[r] = ty;
				else if ((cur == "Int" && ty == "Float") || (cur == "Float" && ty == "Int"))
					types[r] = "Float";
				else
					types[r] = "Dynamic";
			}

			for (pc in 0...opCount) {
				var base = pc << 2;
				var op = tape[base];
				var a = tape[base + 1];
				var b = tape[base + 2];
				var c = tape[base + 3];

				switch (op) {
					case Avm2Op.NOP, Avm2Op.COERCE_ANY, Avm2Op.POP_SCOPE, Avm2Op.RET_VOID:
					case Avm2Op.KILL_REG:
						// Do not widen type on KILL_REG
					case Avm2Op.GET_THIS:
						stack.push(types[0]);
					case Avm2Op.GET_LOCAL:
						stack.push(a >= 0 && a < regCount && types[a] != "" ? types[a] : "Dynamic");
					case Avm2Op.SET_LOCAL:
						var vt = popT();
						mergeReg(a, vt);
					case Avm2Op.INCR_LOCAL, Avm2Op.DECR_LOCAL:
						mergeReg(a, b != 0 ? "Int" : "Float");
					case Avm2Op.PUSH_INT:
						stack.push("Int");
					case Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT, Avm2Op.PUSH_NAN:
						stack.push("Float");
					case Avm2Op.PUSH_TRUE, Avm2Op.PUSH_FALSE:
						stack.push("Bool");
					case Avm2Op.PUSH_STRING, Avm2Op.CONVERT_STRING, Avm2Op.COERCE_STRING:
						if (op != Avm2Op.PUSH_STRING) popT();
						stack.push("String");
					case Avm2Op.PUSH_NULL, Avm2Op.PUSH_UNDEFINED, Avm2Op.GET_GLOBAL_SCOPE:
						stack.push("Dynamic");
					case Avm2Op.POP, Avm2Op.PUSH_SCOPE, Avm2Op.PUSH_WITH, Avm2Op.RET_VALUE, Avm2Op.THROW:
						popT();
					case Avm2Op.DUP:
						var top = popT();
						stack.push(top);
						stack.push(top);
					case Avm2Op.SWAP:
						var t1 = popT();
						var t2 = popT();
						stack.push(t1);
						stack.push(t2);
					case Avm2Op.CONVERT_INT, Avm2Op.OP_IINCR, Avm2Op.OP_IDECR, Avm2Op.OP_INEG, Avm2Op.OP_BITNOT,
						Avm2Op.OP_SIGN1, Avm2Op.OP_SIGN8, Avm2Op.OP_SIGN16:
						popT();
						stack.push("Int");
					case Avm2Op.CONVERT_DOUBLE, Avm2Op.CONVERT_UINT, Avm2Op.OP_NEG, Avm2Op.OP_INCR, Avm2Op.OP_DECR:
						popT();
						stack.push("Float");
					case Avm2Op.CONVERT_BOOL, Avm2Op.OP_NOT, Avm2Op.IS_TYPE:
						popT();
						stack.push("Bool");
					case Avm2Op.OP_IADD, Avm2Op.OP_ISUB, Avm2Op.OP_IMUL, Avm2Op.OP_SHL, Avm2Op.OP_SHR,
						Avm2Op.OP_AND, Avm2Op.OP_OR, Avm2Op.OP_XOR:
						popT();
						popT();
						stack.push("Int");
					case Avm2Op.OP_USHR:
						popT();
						popT();
						stack.push("Int");
					case Avm2Op.OP_SUB, Avm2Op.OP_MUL, Avm2Op.OP_DIV, Avm2Op.OP_MOD:
						popT();
						popT();
						stack.push("Float");
					case Avm2Op.OP_ADD:
						var rt = popT();
						var lt = popT();
						if ((lt == "Float" || lt == "Int") && (rt == "Float" || rt == "Int"))
							stack.push("Float");
						else if (lt == "String" || rt == "String")
							stack.push("String");
						else
							stack.push("Dynamic");
					case Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ, Avm2Op.OP_LT, Avm2Op.OP_LTE, Avm2Op.OP_GT, Avm2Op.OP_GTE,
						Avm2Op.OP_IS, Avm2Op.OP_IN, Avm2Op.INSTANCE_OF:
						popT();
						popT();
						stack.push("Bool");
					case Avm2Op.FIND_PROP:
						stack.push(types[0]);
					case Avm2Op.GET_LEX:
						var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
						var st = cls.slotsByName.get(prop);
						stack.push(st != null ? mapAs3Type(st.typeName) : "Dynamic");
					case Avm2Op.GET_PROP:
						var objT = popT();
						var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
						if (objT == types[0] && cls.slotsByName.exists(prop))
							stack.push(mapAs3Type(cls.slotsByName.get(prop).typeName));
						else
							stack.push("Dynamic");
					case Avm2Op.SET_PROP:
						popT();
						popT();
					case Avm2Op.CALL_PROP:
						var isLex = (c & 2) != 0;
						var pushRes = (c & 1) != 0;
						for (_ in 0...b)
							popT();
						var recvT = isLex ? types[0] : popT();
						if (pushRes) {
							var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
							if (recvT == types[0] && cls.methods.exists(prop)) {
								var mt = cls.methods.get(prop);
								var sig = getMethodSignature(module.units[mt.unitIndex].abc, mt.methodIndex);
								stack.push(sig.retType);
							} else {
								stack.push("Dynamic");
							}
						}
					case Avm2Op.CONSTRUCT_SUPER:
						for (_ in 0...a)
							popT();
						popT();
					case Avm2Op.JUMP:
						if (b == Avm2Op.J_TRUE || b == Avm2Op.J_FALSE)
							popT();
						else if (b != Avm2Op.J_ALWAYS) {
							popT();
							popT();
						}
					default:
						stack.resize(0);
				}
			}
		}

		for (r in 1...regCount)
			if (types[r] == "")
				types[r] = "Dynamic";
		return types;
	}

	function buildBasicBlocks(body:Avm2DecodedBody):Array<AotBlock> {
		var opCount = body.opCount;
		var tape = body.tape;
		var isLeader:Array<Bool> = [for (_ in 0...(opCount + 1)) false];
		isLeader[0] = true;
		isLeader[opCount] = true;

		for (pc in 0...opCount) {
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			if (op == Avm2Op.JUMP) {
				if (a >= 0 && a <= opCount)
					isLeader[a] = true;
				if (pc + 1 <= opCount)
					isLeader[pc + 1] = true;
			} else if (op == Avm2Op.SWITCH) {
				if (a >= 0 && a <= opCount)
					isLeader[a] = true;
				for (t in body.switchTables[tape[base + 2]])
					if (t >= 0 && t <= opCount)
						isLeader[t] = true;
				if (pc + 1 <= opCount)
					isLeader[pc + 1] = true;
			} else if (op == Avm2Op.RET_VOID || op == Avm2Op.RET_VALUE || op == Avm2Op.THROW) {
				if (pc + 1 <= opCount)
					isLeader[pc + 1] = true;
			}
		}

		var blocks:Array<AotBlock> = [];
		var curStart = 0;
		for (pc in 1...(opCount + 1)) {
			if (isLeader[pc]) {
				var gasCount = 0;
				for (k in curStart...pc)
					if (tape[k << 2] != Avm2Op.NOP)
						gasCount++;
				blocks.push({
					id: blocks.length,
					startPc: curStart,
					endPc: pc,
					opGas: gasCount > 0 ? gasCount : 1
				});
				curStart = pc;
			}
		}
		return blocks;
	}

	function hasOutgoingCalls(body:Avm2DecodedBody):Bool {
		var tape = body.tape;
		for (pc in 0...body.opCount) {
			var op = tape[pc << 2];
			if (op == Avm2Op.CALL_PROP || op == Avm2Op.CALL_STACK || op == Avm2Op.CALL_STATIC
				|| op == Avm2Op.CALL_SUPER || op == Avm2Op.CONSTRUCT || op == Avm2Op.CONSTRUCT_PROP)
				return true;
		}
		return false;
	}

	function emitMethodBody(out:StringBuf, cls:AbcClassInfo, body:Avm2DecodedBody, paramTypes:Array<String>, retType:String,
			isCtor:Bool):Void {
		var regTypes = inferRegisterTypes(cls, body, paramTypes);
		var blocks = buildBasicBlocks(body);
		var hasCalls = hasOutgoingCalls(body);

		// Declare Haxe local register variables (r1..pCount initialized from p1..pN, r_{pCount+1}.. initialized to default)
		for (i in 0...paramTypes.length) {
			out.add('\t\tvar r${i + 1}:${regTypes[i + 1]} = p${i + 1};\n');
		}
		for (r in (paramTypes.length + 1)...regTypes.length) {
			out.add('\t\tvar r$r:${regTypes[r]} = ${defaultLiteralForType(regTypes[r], null)};\n');
		}

		// Recursion depth guard on non-leaf methods
		if (hasCalls) {
			out.add('\t\tif (++ctx.callDepth > SwfAotSandboxContext.MAX_CALL_DEPTH) ctx.trapDepth();\n');
		}

		var pcToBlock:Map<Int, Int> = new Map();
		for (b in blocks)
			pcToBlock.set(b.startPc, b.id);

		// Attempt structured natural-loop lowering first (produces native Haxe `while (true)` loops with zero switch-dispatch!)
		if (tryEmitStructuredBlocks(out, cls, body, regTypes, retType, isCtor, hasCalls, blocks, pcToBlock))
			return;

		// General basic-block state-machine fallback for arbitrary multi-branch / irreducible CFGs
		out.add('\t\tvar _bb:Int = 0;\n');
		out.add('\t\twhile (true) {\n');
		out.add('\t\t\tswitch (_bb) {\n');
		for (b in blocks) {
			out.add('\t\t\t\tcase ${b.id}:\n');
			out.add('\t\t\t\t\tif ((ctx.gas -= ${b.opGas}) <= 0) ctx.trapGas();\n');
			emitBlockRange(out, "\t\t\t\t\t", cls, body, regTypes, retType, isCtor, hasCalls, b.startPc, b.endPc, pcToBlock, true);
		}
		out.add('\t\t\t\tdefault:\n');
		if (hasCalls)
			out.add('\t\t\t\t\tctx.callDepth--;\n');
		if (retType == "Void" || isCtor)
			out.add('\t\t\t\t\treturn;\n');
		else
			out.add('\t\t\t\t\treturn ${defaultLiteralForType(retType, null)};\n');
		out.add('\t\t\t}\n\t\t}\n');
	}

	/**
	 * Recognizes linear & standard AS3/Haxe compiler natural `while`/`for` loop CFGs
	 * (`prologue -> JUMP cond; body: ...; cond: if (test) goto body; epilogue`) and emits
	 * native Haxe `while (true)` loops so HashLink JIT & C compilers keep all locals in CPU registers.
	 */
	function tryEmitStructuredBlocks(out:StringBuf, cls:AbcClassInfo, body:Avm2DecodedBody, regTypes:Array<String>, retType:String,
			isCtor:Bool, hasCalls:Bool, blocks:Array<AotBlock>, pcToBlock:Map<Int, Int>):Bool {
		var tape = body.tape;

		// Verify every jump in every block is either:
		// (a) part of a clean `JUMP -> condBlock` + `condBlock conditional JUMP -> bodyBlock` natural loop, or
		// (b) a method without unstructured cross-jumps
		var bi = 0;
		var plan:Array<Void->Void> = [];

		while (bi < blocks.length) {
			var b = blocks[bi];
			var lastPc = b.endPc - 1;
			var lastBase = lastPc << 2;
			var lastOp = tape[lastBase];

			if (lastOp == Avm2Op.SWITCH)
				return false;

			if (lastOp == Avm2Op.JUMP) {
				var targetPc = tape[lastBase + 1];
				var jStyle = tape[lastBase + 2];
				var targetBid = pcToBlock.get(targetPc);
				if (targetBid == null)
					return false;

				// Pattern A: `b` ends with unconditional `JUMP -> condBid` where `condBid > bi + 1`,
				// `body = [bi + 1 .. condBid - 1]` has no internal jumps, and `condBid` ends with conditional `JUMP -> bi + 1`!
				if (jStyle == Avm2Op.J_ALWAYS && targetBid >= bi + 2 && targetBid < blocks.length) {
					var bodyBid = bi + 1;
					var condBid = targetBid;
					var condBlock = blocks[condBid];
					var condLastPc = condBlock.endPc - 1;
					var condLastOp = tape[condLastPc << 2];
					var condTargetPc = tape[(condLastPc << 2) + 1];
					var condStyle = tape[(condLastPc << 2) + 2];

					var cleanBody = condLastOp == Avm2Op.JUMP && condStyle != Avm2Op.J_ALWAYS && pcToBlock.get(condTargetPc) == bodyBid;
					if (cleanBody) {
						for (mid in bodyBid...condBid) {
							var mLast = blocks[mid].endPc - 1;
							var mOp = tape[mLast << 2];
							if (mOp == Avm2Op.JUMP || mOp == Avm2Op.SWITCH || mOp == Avm2Op.RET_VOID || mOp == Avm2Op.RET_VALUE)
								cleanBody = false;
						}
					}

					if (cleanBody) {
						var entryBlk = b;
						var cBlk = condBlock;
						var bStartBid = bodyBid;
						var cBid = condBid;
						var bodyGas = 0;
						for (mid in bStartBid...cBid)
							bodyGas += blocks[mid].opGas;

						plan.push(() -> {
							// 1. Emit prefix of entryBlk before the trailing `JUMP -> cond`
							out.add('\t\tif ((ctx.gas -= ${entryBlk.opGas}) <= 0) ctx.trapGas();\n');
							if (entryBlk.endPc - 1 > entryBlk.startPc) {
								emitStraightLine(out, "\t\t", cls, body, regTypes, retType, isCtor, hasCalls, entryBlk.startPc, entryBlk.endPc - 1);
							}
							// 2. Emit native Haxe `while (true)` loop with amortized gas check!
							out.add('\t\twhile (true) {\n');
							out.add('\t\t\tif ((ctx.gas -= ${cBlk.opGas}) <= 0) ctx.trapGas();\n');
							var condExpr = emitCondBlockTest(out, "\t\t\t", cls, body, regTypes, cBlk.startPc, cBlk.endPc - 1, condStyle);
							out.add('\t\t\tif (!($condExpr)) break;\n');
							out.add('\t\t\tctx.gas -= $bodyGas;\n');
							for (mid in bStartBid...cBid) {
								emitStraightLine(out, "\t\t\t", cls, body, regTypes, retType, isCtor, hasCalls, blocks[mid].startPc, blocks[mid].endPc);
							}
							out.add('\t\t}\n');
						});

						bi = condBid + 1;
						continue;
					}
				}

				// Pattern B: Top-tested single-block or 2-block `while(true)` (`b` jumps backward unconditionally to `b` itself!)
				if (jStyle == Avm2Op.J_ALWAYS && targetBid == bi) {
					var selfBlk = b;
					plan.push(() -> {
						out.add('\t\twhile (true) {\n');
						out.add('\t\t\tif ((ctx.gas -= ${selfBlk.opGas}) <= 0) ctx.trapGas();\n');
						if (selfBlk.endPc - 1 > selfBlk.startPc)
							emitStraightLine(out, "\t\t\t", cls, body, regTypes, retType, isCtor, hasCalls, selfBlk.startPc, selfBlk.endPc - 1);
						out.add('\t\t}\n');
					});
					bi++;
					continue;
				}

				// Any other jump falls back cleanly to general `_bb` state-machine
				return false;
			}

			// Straight-line / return block
			var curBlk = b;
			plan.push(() -> {
				out.add('\t\tif ((ctx.gas -= ${curBlk.opGas}) <= 0) ctx.trapGas();\n');
				emitBlockRange(out, "\t\t", cls, body, regTypes, retType, isCtor, hasCalls, curBlk.startPc, curBlk.endPc, pcToBlock, false);
			});
			bi++;
		}

		for (step in plan)
			step();
		return true;
	}

	function emitCondBlockTest(out:StringBuf, indent:String, cls:AbcClassInfo, body:Avm2DecodedBody, regTypes:Array<String>,
			startPc:Int, jumpPc:Int, jStyle:Int):String {
		var stack = evalRangeToStack(out, indent, cls, body, regTypes, "Void", false, false, startPc, jumpPc);
		return buildJumpCondition(stack, jStyle);
	}

	function emitStraightLine(out:StringBuf, indent:String, cls:AbcClassInfo, body:Avm2DecodedBody, regTypes:Array<String>,
			retType:String, isCtor:Bool, hasCalls:Bool, startPc:Int, endPc:Int):Void {
		evalRangeToStack(out, indent, cls, body, regTypes, retType, isCtor, hasCalls, startPc, endPc);
	}

	function emitBlockRange(out:StringBuf, indent:String, cls:AbcClassInfo, body:Avm2DecodedBody, regTypes:Array<String>,
			retType:String, isCtor:Bool, hasCalls:Bool, startPc:Int, endPc:Int, pcToBlock:Map<Int, Int>, inSwitch:Bool):Void {
		if (startPc >= endPc) {
			if (inSwitch)
				out.add('${indent}_bb = -1;\n');
			return;
		}
		var tape = body.tape;
		var lastPc = endPc - 1;
		var lastOp = tape[lastPc << 2];

		if (lastOp == Avm2Op.JUMP) {
			var stack = evalRangeToStack(out, indent, cls, body, regTypes, retType, isCtor, hasCalls, startPc, lastPc);
			var targetBid = pcToBlock.get(tape[(lastPc << 2) + 1]) ?? -1;
			var fallBid = pcToBlock.get(endPc) ?? -1;
			var jStyle = tape[(lastPc << 2) + 2];
			if (jStyle == Avm2Op.J_ALWAYS) {
				out.add('${indent}_bb = $targetBid;\n');
			} else {
				var cond = buildJumpCondition(stack, jStyle);
				out.add('${indent}_bb = ($cond) ? $targetBid : $fallBid;\n');
			}
			return;
		}

		evalRangeToStack(out, indent, cls, body, regTypes, retType, isCtor, hasCalls, startPc, endPc);
		if (inSwitch && lastOp != Avm2Op.RET_VOID && lastOp != Avm2Op.RET_VALUE && lastOp != Avm2Op.THROW) {
			var nextBid = pcToBlock.get(endPc) ?? -1;
			out.add('${indent}_bb = $nextBid;\n');
		}
	}

	function buildJumpCondition(stack:Array<AotExpr>, jStyle:Int):String {
		function popE():AotExpr
			return stack.length > 0 ? stack.pop() : {code: "null", ty: "Dynamic", isSelfScope: false};

		return switch (jStyle) {
			case Avm2Op.J_TRUE:
				var v = popE();
				coerceExpr(v.code, v.ty, "Bool");
			case Avm2Op.J_FALSE:
				var v = popE();
				'!(${coerceExpr(v.code, v.ty, "Bool")})';
			default:
				var rhs = popE();
				var lhs = popE();
				var bothNum = (lhs.ty == "Int" || lhs.ty == "Float") && (rhs.ty == "Int" || rhs.ty == "Float");
				var lCode = bothNum ? lhs.code : (jStyle == Avm2Op.J_EQ || jStyle == Avm2Op.J_NEQ || jStyle == Avm2Op.J_PHYSEQ || jStyle == Avm2Op.J_PHYSNEQ ? lhs.code : coerceExpr(lhs.code, lhs.ty, "Float"));
				var rCode = bothNum ? rhs.code : (jStyle == Avm2Op.J_EQ || jStyle == Avm2Op.J_NEQ || jStyle == Avm2Op.J_PHYSEQ || jStyle == Avm2Op.J_PHYSNEQ ? rhs.code : coerceExpr(rhs.code, rhs.ty, "Float"));
				switch (jStyle) {
					case Avm2Op.J_EQ, Avm2Op.J_PHYSEQ: '($lCode == $rCode)';
					case Avm2Op.J_NEQ, Avm2Op.J_PHYSNEQ: '($lCode != $rCode)';
					case Avm2Op.J_LT: '($lCode < $rCode)';
					case Avm2Op.J_LTE: '($lCode <= $rCode)';
					case Avm2Op.J_GT: '($lCode > $rCode)';
					case Avm2Op.J_GTE: '($lCode >= $rCode)';
					case Avm2Op.J_NOTLT: '!($lCode < $rCode)';
					case Avm2Op.J_NOTLTE: '!($lCode <= $rCode)';
					case Avm2Op.J_NOTGT: '!($lCode > $rCode)';
					case Avm2Op.J_NOTGTE: '!($lCode >= $rCode)';
					default: "false";
				}
		};
	}

	function evalRangeToStack(out:StringBuf, indent:String, cls:AbcClassInfo, body:Avm2DecodedBody, regTypes:Array<String>,
			retType:String, isCtor:Bool, hasCalls:Bool, startPc:Int, endPc:Int):Array<AotExpr> {
		var stack:Array<AotExpr> = [];
		var tape = body.tape;
		var selfType = regTypes[0];
		var tmpCounter = 0;

		function popE():AotExpr
			return stack.length > 0 ? stack.pop() : {code: "null", ty: "Dynamic", isSelfScope: false};

		function pushE(code:String, ty:String, isSelf:Bool = false):Void
			stack.push({code: code, ty: ty, isSelfScope: isSelf});

		// Flush any stack expression referencing register `regIdx` into a temporary local BEFORE `regIdx` is mutated!
		function spillStackBeforeRegWrite(regName:String):Void {
			for (i in 0...stack.length) {
				if (stack[i].code.indexOf(regName) >= 0) {
					var tmp = '_t${startPc}_${tmpCounter++}';
					out.add('${indent}var $tmp:${stack[i].ty} = ${stack[i].code};\n');
					stack[i] = {code: tmp, ty: stack[i].ty, isSelfScope: stack[i].isSelfScope};
				}
			}
		}

		for (pc in startPc...endPc) {
			var base = pc << 2;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			var c = tape[base + 3];

			switch (op) {
				case Avm2Op.NOP, Avm2Op.COERCE_ANY, Avm2Op.POP_SCOPE:
				case Avm2Op.PUSH_SCOPE, Avm2Op.PUSH_WITH:
					popE();
				case Avm2Op.GET_THIS:
					pushE("this", selfType, true);
				case Avm2Op.GET_LOCAL:
					if (a == 0)
						pushE("this", selfType, true);
					else
						pushE('r$a', regTypes[a]);
				case Avm2Op.SET_LOCAL:
					var val = popE();
					if (a > 0 && a < regTypes.length) {
						var rName = 'r$a';
						spillStackBeforeRegWrite(rName);
						out.add('${indent}$rName = ${coerceExpr(val.code, val.ty, regTypes[a])};\n');
					}
				case Avm2Op.KILL_REG:
					if (a > 0 && a < regTypes.length) {
						var rName = 'r$a';
						spillStackBeforeRegWrite(rName);
						out.add('${indent}$rName = ${defaultLiteralForType(regTypes[a], null)};\n');
					}
				case Avm2Op.INCR_LOCAL:
					if (a > 0 && a < regTypes.length) {
						var rName = 'r$a';
						spillStackBeforeRegWrite(rName);
						if (regTypes[a] == "Int")
							out.add('${indent}$rName++;\n');
						else if (regTypes[a] == "Float")
							out.add('${indent}$rName += 1.0;\n');
						else
							out.add('${indent}$rName = ${coerceExpr(rName, regTypes[a], b != 0 ? "Int" : "Float")} + 1;\n');
					}
				case Avm2Op.DECR_LOCAL:
					if (a > 0 && a < regTypes.length) {
						var rName = 'r$a';
						spillStackBeforeRegWrite(rName);
						if (regTypes[a] == "Int")
							out.add('${indent}$rName--;\n');
						else
							out.add('${indent}$rName -= 1.0;\n');
					}
				case Avm2Op.PUSH_INT:
					pushE(Std.string(a), "Int");
				case Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT:
					pushE(formatFloatLiteral(body.floatConsts[a]), "Float");
				case Avm2Op.PUSH_NAN:
					pushE("Math.NaN", "Float");
				case Avm2Op.PUSH_TRUE:
					pushE("true", "Bool");
				case Avm2Op.PUSH_FALSE:
					pushE("false", "Bool");
				case Avm2Op.PUSH_NULL, Avm2Op.PUSH_UNDEFINED, Avm2Op.GET_GLOBAL_SCOPE:
					pushE("null", "Dynamic");
				case Avm2Op.PUSH_STRING:
					pushE(quoteString(body.stringConsts[a]), "String");
				case Avm2Op.POP:
					var popped = popE();
					// Preserve side-effecting calls if any remained on stack
					if (popped.code.indexOf("(") >= 0 && popped.code.indexOf("m_") >= 0)
						out.add('${indent}${popped.code};\n');
				case Avm2Op.DUP:
					var top = popE();
					var tmp = '_d${pc}_${tmpCounter++}';
					out.add('${indent}var $tmp:${top.ty} = ${top.code};\n');
					pushE(tmp, top.ty, top.isSelfScope);
					pushE(tmp, top.ty, top.isSelfScope);
				case Avm2Op.SWAP:
					var t1 = popE();
					var t2 = popE();
					pushE(t1.code, t1.ty, t1.isSelfScope);
					pushE(t2.code, t2.ty, t2.isSelfScope);
				case Avm2Op.CONVERT_INT:
					var v = popE();
					pushE(coerceExpr(v.code, v.ty, "Int"), "Int");
				case Avm2Op.CONVERT_DOUBLE, Avm2Op.CONVERT_UINT:
					var v = popE();
					pushE(coerceExpr(v.code, v.ty, "Float"), "Float");
				case Avm2Op.CONVERT_BOOL:
					var v = popE();
					pushE(coerceExpr(v.code, v.ty, "Bool"), "Bool");
				case Avm2Op.CONVERT_STRING, Avm2Op.COERCE_STRING:
					var v = popE();
					pushE('Std.string(${v.code})', "String");
				case Avm2Op.OP_IADD:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} + ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_ISUB:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} - ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_IMUL:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} * ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_INEG:
					var v = popE();
					pushE('(-${coerceExpr(v.code, v.ty, "Int")})', "Int");
				case Avm2Op.OP_IINCR:
					var v = popE();
					pushE('(${coerceExpr(v.code, v.ty, "Int")} + 1)', "Int");
				case Avm2Op.OP_IDECR:
					var v = popE();
					pushE('(${coerceExpr(v.code, v.ty, "Int")} - 1)', "Int");
				case Avm2Op.OP_SHL:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} << (${coerceExpr(r.code, r.ty, "Int")} & 31))', "Int");
				case Avm2Op.OP_SHR:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} >> (${coerceExpr(r.code, r.ty, "Int")} & 31))', "Int");
				case Avm2Op.OP_USHR:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} >>> (${coerceExpr(r.code, r.ty, "Int")} & 31))', "Int");
				case Avm2Op.OP_AND:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} & ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_OR:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} | ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_XOR:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Int")} ^ ${coerceExpr(r.code, r.ty, "Int")})', "Int");
				case Avm2Op.OP_BITNOT:
					var v = popE();
					pushE('(~${coerceExpr(v.code, v.ty, "Int")})', "Int");
				case Avm2Op.OP_ADD:
					var r = popE();
					var l = popE();
					if ((l.ty == "Float" || l.ty == "Int") && (r.ty == "Float" || r.ty == "Int"))
						pushE('(${coerceExpr(l.code, l.ty, "Float")} + ${coerceExpr(r.code, r.ty, "Float")})', "Float");
					else
						pushE('(Std.string(${l.code}) + Std.string(${r.code}))', "String");
				case Avm2Op.OP_SUB:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} - ${coerceExpr(r.code, r.ty, "Float")})', "Float");
				case Avm2Op.OP_MUL:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} * ${coerceExpr(r.code, r.ty, "Float")})', "Float");
				case Avm2Op.OP_DIV:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} / ${coerceExpr(r.code, r.ty, "Float")})', "Float");
				case Avm2Op.OP_MOD:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} % ${coerceExpr(r.code, r.ty, "Float")})', "Float");
				case Avm2Op.OP_NEG:
					var v = popE();
					pushE('(-${coerceExpr(v.code, v.ty, "Float")})', "Float");
				case Avm2Op.OP_NOT:
					var v = popE();
					pushE('(!${coerceExpr(v.code, v.ty, "Bool")})', "Bool");
				case Avm2Op.OP_LT:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} < ${coerceExpr(r.code, r.ty, "Float")})', "Bool");
				case Avm2Op.OP_LTE:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} <= ${coerceExpr(r.code, r.ty, "Float")})', "Bool");
				case Avm2Op.OP_GT:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} > ${coerceExpr(r.code, r.ty, "Float")})', "Bool");
				case Avm2Op.OP_GTE:
					var r = popE();
					var l = popE();
					pushE('(${coerceExpr(l.code, l.ty, "Float")} >= ${coerceExpr(r.code, r.ty, "Float")})', "Bool");
				case Avm2Op.OP_EQ, Avm2Op.OP_PHYSEQ:
					var r = popE();
					var l = popE();
					pushE('(${l.code} == ${r.code})', "Bool");

				case Avm2Op.FIND_PROP:
					var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
					if (cls.slotsByName.exists(prop) || cls.methods.exists(prop))
						pushE("this", selfType, true);
					else
						pushE("ctx", "SwfAotSandboxContext", false);

				case Avm2Op.GET_LEX:
					var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
					if (cls.slotsByName.exists(prop)) {
						var st = cls.slotsByName.get(prop);
						pushE('this.${aotFieldIdent(prop)}', mapAs3Type(st.typeName));
					} else {
						pushE("null", "Dynamic");
					}

				case Avm2Op.GET_PROP:
					var target = popE();
					var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
					if ((target.isSelfScope || target.ty == selfType) && cls.slotsByName.exists(prop)) {
						var st = cls.slotsByName.get(prop);
						pushE('${target.code}.${aotFieldIdent(prop)}', mapAs3Type(st.typeName));
					} else {
						pushE('ctx.getPropDynamic(${target.code}, ${quoteString(prop)})', "Dynamic");
					}

				case Avm2Op.SET_PROP:
					var val = popE();
					var target = popE();
					var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";
					if ((target.isSelfScope || target.ty == selfType) && cls.slotsByName.exists(prop)) {
						var st = cls.slotsByName.get(prop);
						var fType = mapAs3Type(st.typeName);
						out.add('${indent}${target.code}.${aotFieldIdent(prop)} = ${coerceExpr(val.code, val.ty, fType)};\n');
					} else {
						out.add('${indent}ctx.setPropDynamic(${target.code}, ${quoteString(prop)}, ${val.code});\n');
					}

				case Avm2Op.CALL_PROP:
					var pushRes = (c & 1) != 0;
					var isLex = (c & 2) != 0;
					var callArgs:Array<AotExpr> = [];
					for (_ in 0...b)
						callArgs.unshift(popE());
					var recv = isLex ? {code: "this", ty: selfType, isSelfScope: true} : popE();
					var prop = body.nameStaticFlags[a] != 0 ? body.nameLocals[a] : "";

					if ((recv.isSelfScope || recv.ty == selfType) && cls.methods.exists(prop)) {
						var mt = cls.methods.get(prop);
						var sig = getMethodSignature(module.units[mt.unitIndex].abc, mt.methodIndex);
						var formattedArgs = [
							for (i in 0...sig.paramTypes.length)
								i < callArgs.length ? coerceExpr(callArgs[i].code, callArgs[i].ty, sig.paramTypes[i])
									: defaultLiteralForType(sig.paramTypes[i], null)
						];
						var callCode = '${recv.code}.${aotMethodIdent(prop)}(${formattedArgs.join(", ")})';
						if (pushRes && sig.retType != "Void") {
							var tmp = '_c${pc}_${tmpCounter++}';
							out.add('${indent}var $tmp:${sig.retType} = $callCode;\n');
							pushE(tmp, sig.retType);
						} else {
							out.add('${indent}$callCode;\n');
							if (pushRes)
								pushE("null", "Dynamic");
						}
					} else if (prop == "trace" && recv.ty == "SwfAotSandboxContext") {
						var msgExpr = callArgs.length > 0 ? callArgs[0].code : '""';
						out.add('${indent}ctx.traceValue($msgExpr);\n');
						if (pushRes)
							pushE("null", "Dynamic");
					} else if (prop == "getTimer" && recv.ty == "SwfAotSandboxContext") {
						if (pushRes)
							pushE("ctx.getTimer()", "Int");
					} else {
						var arrCode = '[' + [for (ca in callArgs) '(${ca.code} : Dynamic)'].join(", ") + ']';
						var dynCall = 'ctx.callPropDynamic(${recv.code}, ${quoteString(prop)}, $arrCode)';
						if (pushRes) {
							var tmp = '_dc${pc}_${tmpCounter++}';
							out.add('${indent}var $tmp:Dynamic = $dynCall;\n');
							pushE(tmp, "Dynamic");
						} else {
							out.add('${indent}$dynCall;\n');
						}
					}

				case Avm2Op.CONSTRUCT_SUPER:
					for (_ in 0...a)
						popE();
					popE();

				case Avm2Op.RET_VOID:
					if (hasCalls)
						out.add('${indent}ctx.callDepth--;\n');
					if (retType == "Void" || isCtor)
						out.add('${indent}return;\n');
					else
						out.add('${indent}return ${defaultLiteralForType(retType, null)};\n');

				case Avm2Op.RET_VALUE:
					var rv = popE();
					if (hasCalls)
						out.add('${indent}ctx.callDepth--;\n');
					if (retType == "Void" || isCtor)
						out.add('${indent}return;\n');
					else
						out.add('${indent}return ${coerceExpr(rv.code, rv.ty, retType)};\n');

				case Avm2Op.THROW:
					var err = popE();
					if (hasCalls)
						out.add('${indent}ctx.callDepth--;\n');
					out.add('${indent}throw ${err.code};\n');

				default:
			}
		}
		return stack;
	}

	static function coerceExpr(code:String, fromTy:String, toTy:String):String {
		if (fromTy == toTy || toTy == "Dynamic")
			return code;
		return switch (toTy) {
			case "Int":
				if (fromTy == "Float")
					'Std.int($code)';
				else if (fromTy == "Bool")
					'(($code) ? 1 : 0)';
				else
					'SwfAotSandboxContext.toInt32($code)';
			case "Float":
				if (fromTy == "Int")
					'($code : Float)';
				else if (fromTy == "Bool")
					'(($code) ? 1.0 : 0.0)';
				else
					'SwfAotSandboxContext.toNumber($code)';
			case "Bool":
				if (fromTy == "Int")
					'(($code) != 0)';
				else if (fromTy == "Float")
					'(($code) != 0.0 && !Math.isNaN($code))';
				else
					'SwfAotSandboxContext.toBool($code)';
			case "String":
				'Std.string($code)';
			default:
				'(cast $code : $toTy)';
		};
	}

	static function formatFloatLiteral(f:Float):String {
		if (Math.isNaN(f))
			return "Math.NaN";
		if (!Math.isFinite(f))
			return f > 0 ? "Math.POSITIVE_INFINITY" : "Math.NEGATIVE_INFINITY";
		var s = Std.string(f);
		if (s.indexOf(".") < 0 && s.indexOf("e") < 0 && s.indexOf("E") < 0)
			return s + ".0";
		return s;
	}

	static function quoteString(s:String):String {
		if (s == null)
			return "null";
		var esc = StringTools.replace(s, "\\", "\\\\");
		esc = StringTools.replace(esc, "\"", "\\\"");
		esc = StringTools.replace(esc, "\n", "\\n");
		esc = StringTools.replace(esc, "\r", "\\r");
		esc = StringTools.replace(esc, "\t", "\\t");
		return '"$esc"';
	}
}
