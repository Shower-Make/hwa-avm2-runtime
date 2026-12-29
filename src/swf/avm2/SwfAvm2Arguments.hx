package swf.avm2;

import swf.avm2.SwfAbcModule.Avm2DecodedBody;

/** Bind coerced, optional, rest and arguments registers after the fast signature checks. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2Arguments {
	public static function bind(vm:SwfAvm2Runtime, body:Avm2DecodedBody, argBase:Int, nargs:Int, regBase:Int, regCount:Int):Void {
		var pCount = body.paramCount;
		var pCodes = body.paramTypeCodes;
		var pNames = body.paramTypeNames;
		if (!body.paramClassesResolved) {
			body.paramClassesResolved = true;
			body.paramTargetClasses.resize(pCount);
			for (pi in 0...pCount)
				body.paramTargetClasses[pi] = pCodes[pi] == SwfAvm2Value.TYPE_CUSTOM ? vm.module.classesByName.get(pNames[pi]) : null;
		}
		var pClasses = body.paramTargetClasses;
		for (i in 0...pCount) {
			var dst = regBase + 1 + i;
			if (i < nargs) {
				var src = argBase + i;
				var tc = pCodes[i];
				switch (tc) {
					case SwfAvm2Value.TYPE_ANY:
						vm.vTags[dst] = vm.vTags[src];
						vm.vNums[dst] = vm.vNums[src];
						vm.vObjs[dst] = vm.vObjs[src];
					case SwfAvm2Value.TYPE_INT:
						var iv = vm.intAt(src);
						vm.vTags[dst] = SwfAvm2Value.TAG_INT;
						vm.vNums[dst] = (iv : Float);
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_UINT:
						var uv = (vm.vTags[src] == SwfAvm2Value.TAG_INT && vm.vNums[src] >= 0.0) ? vm.vNums[src] : SwfAvm2Builtins.toUInt(vm.boxAt(src));
						vm.vTags[dst] = SwfAvm2Value.TAG_FLOAT;
						vm.vNums[dst] = uv;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_NUMBER:
						var fv = vm.numAt(src);
						vm.vTags[dst] = SwfAvm2Value.TAG_FLOAT;
						vm.vNums[dst] = fv;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_BOOL:
						var bv = vm.boolAt(src);
						vm.vTags[dst] = SwfAvm2Value.TAG_BOOL;
						vm.vNums[dst] = bv ? 1.0 : 0.0;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_STRING:
						var st = vm.vTags[src];
						if (st == SwfAvm2Value.TAG_NULL || st == SwfAvm2Value.TAG_UNDEFINED) {
							vm.vTags[dst] = SwfAvm2Value.TAG_NULL;
							vm.vNums[dst] = 0.0;
							vm.vObjs[dst] = null;
						} else {
							vm.vTags[dst] = SwfAvm2Value.TAG_OBJ;
							vm.vNums[dst] = 0.0;
							vm.vObjs[dst] = vm.stringAt(src);
						}
					case SwfAvm2Value.TYPE_OBJECT:
						if (vm.vTags[src] == SwfAvm2Value.TAG_UNDEFINED) {
							vm.vTags[dst] = SwfAvm2Value.TAG_NULL;
							vm.vNums[dst] = 0.0;
							vm.vObjs[dst] = null;
						} else {
							vm.vTags[dst] = vm.vTags[src];
							vm.vNums[dst] = vm.vNums[src];
							vm.vObjs[dst] = vm.vObjs[src];
						}
					default:
						var stC = vm.vTags[src];
						if (stC == SwfAvm2Value.TAG_NULL || stC == SwfAvm2Value.TAG_UNDEFINED) {
							vm.vTags[dst] = SwfAvm2Value.TAG_NULL;
							vm.vNums[dst] = 0.0;
							vm.vObjs[dst] = null;
						} else {
							var expCls = pClasses[i];
							if (expCls != null && stC == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[src], SwfAvm2Object)) {
								var argObj:SwfAvm2Object = cast vm.vObjs[src];
								if (argObj.classInfo != null && argObj.classInfo.isSubtypeOfClass(expCls)) {
									vm.vTags[dst] = SwfAvm2Value.TAG_OBJ;
									vm.vNums[dst] = 0.0;
									vm.vObjs[dst] = argObj;
								} else {
									vm.writeBoxedAt(dst, vm.coerceToTypeName(argObj, pNames[i]));
								}
							} else if (stC == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[src], SwfAvm2Record) && (cast vm.vObjs[src] : SwfAvm2Record).isEventRecord && pNames[i] == "flash.events.Event") {
								vm.vTags[dst] = SwfAvm2Value.TAG_OBJ;
							vm.vNums[dst] = 0.0;
							vm.vObjs[dst] = vm.vObjs[src];
							} else {
								vm.writeBoxedAt(dst, vm.coerceToTypeName(vm.boxAt(src), pNames[i]));
							}
						}
				}
			} else if (i >= body.optStartParam) {
				var oi = i - body.optStartParam;
				vm.vTags[dst] = body.optTags[oi];
				vm.vNums[dst] = body.optNums[oi];
				vm.vObjs[dst] = body.optObjs[oi];
			} else {
				switch (pCodes[i]) {
					case SwfAvm2Value.TYPE_INT:
						vm.vTags[dst] = SwfAvm2Value.TAG_INT;
						vm.vNums[dst] = 0.0;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_UINT:
						vm.vTags[dst] = SwfAvm2Value.TAG_FLOAT;
						vm.vNums[dst] = 0.0;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_NUMBER:
						vm.vTags[dst] = SwfAvm2Value.TAG_FLOAT;
						vm.vNums[dst] = Math.NaN;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_BOOL:
						vm.vTags[dst] = SwfAvm2Value.TAG_BOOL;
						vm.vNums[dst] = 0.0;
						vm.vObjs[dst] = null;
					case SwfAvm2Value.TYPE_ANY:
						vm.vTags[dst] = SwfAvm2Value.TAG_UNDEFINED;
						vm.vNums[dst] = 0.0;
						vm.vObjs[dst] = null;
					default:
						vm.vTags[dst] = SwfAvm2Value.TAG_NULL;
						vm.vNums[dst] = 0.0;
						vm.vObjs[dst] = null;
				}
			}
		}

		var nextLocal = 1 + pCount;
		if (body.needsRest) {
			var restArr:Array<Dynamic> = [];
			if (nargs > pCount) {
				restArr.resize(nargs - pCount);
				for (ri in pCount...nargs)
					restArr[ri - pCount] = vm.boxAt(argBase + ri);
			}
			var rDst = regBase + nextLocal;
			vm.vTags[rDst] = SwfAvm2Value.TAG_OBJ;
			vm.vNums[rDst] = 0.0;
			vm.vObjs[rDst] = restArr;
			nextLocal++;
		} else if (body.needsArguments) {
			var argsArr:Array<Dynamic> = [];
			argsArr.resize(nargs);
			for (ai in 0...nargs)
				argsArr[ai] = vm.boxAt(argBase + ai);
			var aDst = regBase + nextLocal;
			vm.vTags[aDst] = SwfAvm2Value.TAG_OBJ;
			vm.vNums[aDst] = 0.0;
			vm.vObjs[aDst] = argsArr;
			nextLocal++;
		} else if (nargs > pCount) {
			// Preserve extra unnamed arguments for untyped 0-param bytecode functions if numRegs reserves space
			for (ei in pCount...nargs) {
				var dst = regBase + 1 + ei;
				vm.vTags[dst] = vm.vTags[argBase + ei];
				vm.vNums[dst] = vm.vNums[argBase + ei];
				vm.vObjs[dst] = vm.vObjs[argBase + ei];
			}
			nextLocal = 1 + nargs;
		}

		for (r in nextLocal...regCount) {
			var dst = regBase + r;
			vm.vTags[dst] = SwfAvm2Value.TAG_UNDEFINED;
			vm.vNums[dst] = 0.0;
			vm.vObjs[dst] = null;
		}
	}
}
