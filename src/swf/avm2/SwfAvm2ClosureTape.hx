package swf.avm2;

import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;
import swf.avm2.SwfAvm2Frame as ArenaFrame;

/** Run short lexical closures and resume the full tape at the original PC on a miss. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2ClosureTape {
	public static function execute(vm:SwfAvm2Runtime, frame:ArenaFrame, body:Avm2DecodedBody):Void {
		var tape = body.fastTape != null ? body.fastTape : SwfAvm2FastTape.build(body);
		var ic = body.icCount > 0 ? vm.icTableFor(body) : null;
		var icKinds = ic != null ? ic.kinds : null;
		var icVtables = ic != null ? ic.vtableIds : null;
		var icTargets = ic != null ? ic.targets : null;
		var icUnits = ic != null ? ic.units : null;
		var icObjs = ic != null ? ic.cachedObjs : null;
		var vTags = vm.vTags;
		var vNums = vm.vNums;
		var vObjs = vm.vObjs;
		var regBase = frame.regBase;
		var outers = frame.outerScopes;
		var sp = frame.stackBase;
		var pc = 0;
		var opCount = body.opCount;
		var gas = vm.remaining;
		var gasAnchor = gas;
		var knownRec:Dynamic = null;
		var knownRecRef:Null<SwfAvm2Record> = null;

		while (pc < opCount) {
			var curPc = pc;
			var base = curPc << 2;
			// The longest fused operation consumes eleven original opcodes.
			// Finish on the original tape when a block could straddle the limit.
			if (gas < 11) tape = body.tape;
			var op = tape[base];
			var a = tape[base + 1];
			var b = tape[base + 2];
			var c = tape[base + 3];
			if (--gas < 0) {
				gas++;
				var used0 = gasAnchor - gas;
				if (used0 > 0) vm.totalInstructionsExecuted += used0;
				vm.remaining = gas;
				vm.executeTapeCore(frame, body, curPc, sp);
				return;
			}
			pc = curPc + 1;
			switch (op) {
				case Avm2Op.NOP, Avm2Op.COERCE_ANY:
				case Avm2Op.GET_LOCAL:
					var rG = regBase + a;
					var tG = vTags[rG];
					if (tG == SwfAvm2Value.TAG_UNSET) tG = SwfAvm2Value.TAG_UNDEFINED;
					vTags[sp] = tG;
					vNums[sp] = vNums[rG];
					vObjs[sp] = tG == SwfAvm2Value.TAG_OBJ ? vObjs[rG] : null;
					sp++;
				case Avm2Op.SET_LOCAL:
					sp--;
					var rS = regBase + a;
					var tS = vTags[sp];
					vTags[rS] = tS;
					vNums[rS] = vNums[sp];
					vObjs[rS] = tS == SwfAvm2Value.TAG_OBJ ? vObjs[sp] : null;
				case Avm2Op.KILL_REG:
					var rK = regBase + a;
					vTags[rK] = SwfAvm2Value.TAG_UNDEFINED;
					vNums[rK] = 0.0;
					vObjs[rK] = null;
				case Avm2Op.DUP:
					var dSrc = sp - 1;
					var tD = vTags[dSrc];
					vTags[sp] = tD;
					vNums[sp] = vNums[dSrc];
					vObjs[sp] = tD == SwfAvm2Value.TAG_OBJ ? vObjs[dSrc] : null;
					sp++;
				case Avm2Op.POP:
					sp--;
				case Avm2Op.PUSH_INT:
					vTags[sp] = SwfAvm2Value.TAG_INT; vNums[sp] = (a : Float); vObjs[sp] = null; sp++;
				case Avm2Op.PUSH_NULL:
					vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0.0; vObjs[sp] = null; sp++;
				case Avm2Op.PUSH_TRUE:
					vTags[sp] = SwfAvm2Value.TAG_BOOL; vNums[sp] = 1.0; vObjs[sp] = null; sp++;
				case Avm2Op.PUSH_FALSE:
					vTags[sp] = SwfAvm2Value.TAG_BOOL; vNums[sp] = 0.0; vObjs[sp] = null; sp++;
				case Avm2Op.OP_INCR:
					var topI = sp - 1;
					var tI = vTags[topI];
					if (tI == SwfAvm2Value.TAG_FLOAT || tI == SwfAvm2Value.TAG_INT) {
						vTags[topI] = SwfAvm2Value.TAG_FLOAT;
						vNums[topI] = vNums[topI] + 1.0;
					} else {
						gas++;
						var u1 = gasAnchor - gas; if (u1 > 0) vm.totalInstructionsExecuted += u1;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_IINCR:
					var topII = sp - 1;
					if (vTags[topII] == SwfAvm2Value.TAG_INT) {
						vNums[topII] = (Std.int(vNums[topII]) + 1 : Float);
					} else {
						gas++;
						var u2 = gasAnchor - gas; if (u2 > 0) vm.totalInstructionsExecuted += u2;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_IDECR:
					var topID = sp - 1;
					if (vTags[topID] == SwfAvm2Value.TAG_INT) {
						vNums[topID] = (Std.int(vNums[topID]) - 1 : Float);
					} else {
						gas++;
						var uId = gasAnchor - gas; if (uId > 0) vm.totalInstructionsExecuted += uId;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_ADD:
					var a1 = sp - 2, a2 = sp - 1;
					var ta1 = vTags[a1], ta2 = vTags[a2];
					if ((ta1 == SwfAvm2Value.TAG_INT || ta1 == SwfAvm2Value.TAG_FLOAT)
						&& (ta2 == SwfAvm2Value.TAG_INT || ta2 == SwfAvm2Value.TAG_FLOAT)) {
						vTags[a1] = SwfAvm2Value.TAG_FLOAT;
						vNums[a1] = vNums[a1] + vNums[a2];
						vObjs[a1] = null;
						sp--;
					} else {
						gas++;
						var uAdd = gasAnchor - gas; if (uAdd > 0) vm.totalInstructionsExecuted += uAdd;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_SUB:
					var s1 = sp - 2, s2 = sp - 1;
					var ts1 = vTags[s1], ts2 = vTags[s2];
					if ((ts1 == SwfAvm2Value.TAG_INT || ts1 == SwfAvm2Value.TAG_FLOAT)
						&& (ts2 == SwfAvm2Value.TAG_INT || ts2 == SwfAvm2Value.TAG_FLOAT)) {
						vTags[s1] = SwfAvm2Value.TAG_FLOAT;
						vNums[s1] = vNums[s1] - vNums[s2];
						vObjs[s1] = null;
						sp--;
					} else {
						gas++;
						var uSub = gasAnchor - gas; if (uSub > 0) vm.totalInstructionsExecuted += uSub;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_MUL:
					var m1 = sp - 2, m2 = sp - 1;
					var tm1 = vTags[m1], tm2 = vTags[m2];
					if ((tm1 == SwfAvm2Value.TAG_INT || tm1 == SwfAvm2Value.TAG_FLOAT)
						&& (tm2 == SwfAvm2Value.TAG_INT || tm2 == SwfAvm2Value.TAG_FLOAT)) {
						vTags[m1] = SwfAvm2Value.TAG_FLOAT;
						vNums[m1] = vNums[m1] * vNums[m2];
						vObjs[m1] = null;
						sp--;
					} else {
						gas++;
						var uMul = gasAnchor - gas; if (uMul > 0) vm.totalInstructionsExecuted += uMul;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_IADD:
					var ia1 = sp - 2, ia2 = sp - 1;
					if (vTags[ia1] == SwfAvm2Value.TAG_INT && vTags[ia2] == SwfAvm2Value.TAG_INT) {
						vNums[ia1] = ((Std.int(vNums[ia1]) + Std.int(vNums[ia2])) : Float);
						sp--;
					} else {
						gas++;
						var uIa = gasAnchor - gas; if (uIa > 0) vm.totalInstructionsExecuted += uIa;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_ISUB:
					var is1 = sp - 2, is2 = sp - 1;
					if (vTags[is1] == SwfAvm2Value.TAG_INT && vTags[is2] == SwfAvm2Value.TAG_INT) {
						vNums[is1] = ((Std.int(vNums[is1]) - Std.int(vNums[is2])) : Float);
						sp--;
					} else {
						gas++;
						var uIs = gasAnchor - gas; if (uIs > 0) vm.totalInstructionsExecuted += uIs;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_IMUL:
					var im1 = sp - 2, im2 = sp - 1;
					if (vTags[im1] == SwfAvm2Value.TAG_INT && vTags[im2] == SwfAvm2Value.TAG_INT) {
						vNums[im1] = ((Std.int(vNums[im1]) * Std.int(vNums[im2])) : Float);
						sp--;
					} else {
						gas++;
						var uIm = gasAnchor - gas; if (uIm > 0) vm.totalInstructionsExecuted += uIm;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.CONVERT_INT:
					var ci = sp - 1;
					var tci = vTags[ci];
					if (tci == SwfAvm2Value.TAG_INT) {
					} else if (tci == SwfAvm2Value.TAG_FLOAT) {
						vTags[ci] = SwfAvm2Value.TAG_INT;
						vNums[ci] = (SwfAvm2Builtins.floatToInt32Fast(vNums[ci]) : Float);
					} else {
						gas++;
						var uCi = gasAnchor - gas; if (uCi > 0) vm.totalInstructionsExecuted += uCi;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.OP_AND:
					var ba1 = sp - 2, ba2 = sp - 1;
					var tba1 = vTags[ba1], tba2 = vTags[ba2];
					if ((tba1 == SwfAvm2Value.TAG_INT || tba1 == SwfAvm2Value.TAG_FLOAT)
						&& (tba2 == SwfAvm2Value.TAG_INT || tba2 == SwfAvm2Value.TAG_FLOAT)) {
						var iL = tba1 == SwfAvm2Value.TAG_INT ? Std.int(vNums[ba1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[ba1]);
						var iR = tba2 == SwfAvm2Value.TAG_INT ? Std.int(vNums[ba2]) : SwfAvm2Builtins.floatToInt32Fast(vNums[ba2]);
						vTags[ba1] = SwfAvm2Value.TAG_INT;
						vNums[ba1] = ((iL & iR) : Float);
						vObjs[ba1] = null;
						sp--;
					} else {
						gas++; var uBa = gasAnchor - gas; if (uBa > 0) vm.totalInstructionsExecuted += uBa;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_OR:
					var bo1 = sp - 2, bo2 = sp - 1;
					var tbo1 = vTags[bo1], tbo2 = vTags[bo2];
					if ((tbo1 == SwfAvm2Value.TAG_INT || tbo1 == SwfAvm2Value.TAG_FLOAT)
						&& (tbo2 == SwfAvm2Value.TAG_INT || tbo2 == SwfAvm2Value.TAG_FLOAT)) {
						var oL = tbo1 == SwfAvm2Value.TAG_INT ? Std.int(vNums[bo1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[bo1]);
						var oR = tbo2 == SwfAvm2Value.TAG_INT ? Std.int(vNums[bo2]) : SwfAvm2Builtins.floatToInt32Fast(vNums[bo2]);
						vTags[bo1] = SwfAvm2Value.TAG_INT;
						vNums[bo1] = ((oL | oR) : Float);
						vObjs[bo1] = null;
						sp--;
					} else {
						gas++; var uBo = gasAnchor - gas; if (uBo > 0) vm.totalInstructionsExecuted += uBo;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_XOR:
					var bx1 = sp - 2, bx2 = sp - 1;
					var tbx1 = vTags[bx1], tbx2 = vTags[bx2];
					if ((tbx1 == SwfAvm2Value.TAG_INT || tbx1 == SwfAvm2Value.TAG_FLOAT)
						&& (tbx2 == SwfAvm2Value.TAG_INT || tbx2 == SwfAvm2Value.TAG_FLOAT)) {
						var xL = tbx1 == SwfAvm2Value.TAG_INT ? Std.int(vNums[bx1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[bx1]);
						var xR = tbx2 == SwfAvm2Value.TAG_INT ? Std.int(vNums[bx2]) : SwfAvm2Builtins.floatToInt32Fast(vNums[bx2]);
						vTags[bx1] = SwfAvm2Value.TAG_INT;
						vNums[bx1] = ((xL ^ xR) : Float);
						vObjs[bx1] = null;
						sp--;
					} else {
						gas++; var uBx = gasAnchor - gas; if (uBx > 0) vm.totalInstructionsExecuted += uBx;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_SHL:
					var sl1 = sp - 2, sl2 = sp - 1;
					var tsl1 = vTags[sl1], tsl2 = vTags[sl2];
					if ((tsl1 == SwfAvm2Value.TAG_INT || tsl1 == SwfAvm2Value.TAG_FLOAT)
						&& (tsl2 == SwfAvm2Value.TAG_INT || tsl2 == SwfAvm2Value.TAG_FLOAT)) {
						var sL = tsl1 == SwfAvm2Value.TAG_INT ? Std.int(vNums[sl1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[sl1]);
						var sR = tsl2 == SwfAvm2Value.TAG_INT ? Std.int(vNums[sl2]) : SwfAvm2Builtins.floatToInt32Fast(vNums[sl2]);
						vTags[sl1] = SwfAvm2Value.TAG_INT;
						vNums[sl1] = (SwfAvm2Runtime.safeShl32(sL, sR) : Float);
						vObjs[sl1] = null;
						sp--;
					} else {
						gas++; var uSl = gasAnchor - gas; if (uSl > 0) vm.totalInstructionsExecuted += uSl;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_SHR:
					var sr1 = sp - 2, sr2 = sp - 1;
					var tsr1 = vTags[sr1], tsr2 = vTags[sr2];
					if ((tsr1 == SwfAvm2Value.TAG_INT || tsr1 == SwfAvm2Value.TAG_FLOAT)
						&& (tsr2 == SwfAvm2Value.TAG_INT || tsr2 == SwfAvm2Value.TAG_FLOAT)) {
						var rL = tsr1 == SwfAvm2Value.TAG_INT ? Std.int(vNums[sr1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[sr1]);
						var rR = tsr2 == SwfAvm2Value.TAG_INT ? Std.int(vNums[sr2]) : SwfAvm2Builtins.floatToInt32Fast(vNums[sr2]);
						vTags[sr1] = SwfAvm2Value.TAG_INT;
						vNums[sr1] = (SwfAvm2Runtime.safeShr32(rL, rR) : Float);
						vObjs[sr1] = null;
						sp--;
					} else {
						gas++; var uSr = gasAnchor - gas; if (uSr > 0) vm.totalInstructionsExecuted += uSr;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_BITNOT:
					var bn1 = sp - 1;
					var tbn = vTags[bn1];
					if (tbn == SwfAvm2Value.TAG_INT || tbn == SwfAvm2Value.TAG_FLOAT) {
						var bnv = tbn == SwfAvm2Value.TAG_INT ? Std.int(vNums[bn1]) : SwfAvm2Builtins.floatToInt32Fast(vNums[bn1]);
						vTags[bn1] = SwfAvm2Value.TAG_INT;
						vNums[bn1] = ((~bnv) : Float);
					} else {
						gas++; var uBn = gasAnchor - gas; if (uBn > 0) vm.totalInstructionsExecuted += uBn;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_NEG:
					var ng1 = sp - 1;
					var tng = vTags[ng1];
					if (tng == SwfAvm2Value.TAG_INT || tng == SwfAvm2Value.TAG_FLOAT) {
						vTags[ng1] = SwfAvm2Value.TAG_FLOAT;
						vNums[ng1] = -vNums[ng1];
					} else {
						gas++; var uNg = gasAnchor - gas; if (uNg > 0) vm.totalInstructionsExecuted += uNg;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.OP_INEG:
					var ing1 = sp - 1;
					if (vTags[ing1] == SwfAvm2Value.TAG_INT) {
						vNums[ing1] = (-Std.int(vNums[ing1]) : Float);
					} else {
						gas++; var uIng = gasAnchor - gas; if (uIng > 0) vm.totalInstructionsExecuted += uIng;
						vm.remaining = gas; vm.executeTapeCore(frame, body, curPc, sp); return;
					}
				case Avm2Op.CONVERT_DOUBLE:
					var cd = sp - 1;
					var tcd = vTags[cd];
					if (tcd == SwfAvm2Value.TAG_FLOAT || tcd == SwfAvm2Value.TAG_INT) {
						vTags[cd] = SwfAvm2Value.TAG_FLOAT;
					} else {
						gas++;
						var uCd = gasAnchor - gas; if (uCd > 0) vm.totalInstructionsExecuted += uCd;
						vm.remaining = gas;
						vm.executeTapeCore(frame, body, curPc, sp);
						return;
					}
				case Avm2Op.FUSED_LEX_SET_PROP_LOCAL:
					if (icKinds != null && icKinds[b] == SwfAvm2Runtime.IC_OUTER_ACT_SLOT && vm.scopeTop == frame.scopeBase) {
						var oiLx = icUnits[b];
						if (oiLx < outers.length) {
							var seLx = outers[oiLx];
							var rawActLx:Dynamic = seLx.value;
							var actLx:Null<SwfAvm2Object> = (icObjs != null && rawActLx != null && rawActLx == icObjs[b])
								? (cast rawActLx : SwfAvm2Object)
								: (!seLx.isWith && Std.isOfType(rawActLx, SwfAvm2Object) ? (cast rawActLx : SwfAvm2Object) : null);
							if (actLx != null && actLx.actGuardId == icVtables[b]) {
								var sidLx = icTargets[b];
								if (actLx.slotTags[sidLx] == SwfAvm2Value.TAG_OBJ) {
									var rawTargetLx:Dynamic = actLx.slotObjs[sidLx];
									var kLx = icKinds[c];
									var vIdxLx = regBase + a;
									if (kLx == SwfAvm2Runtime.IC_REC_SHAPE) {
										var recLx:Null<SwfAvm2Record> = (rawTargetLx != null && rawTargetLx == knownRec)
											? knownRecRef
											: (Std.isOfType(rawTargetLx, SwfAvm2Record) ? { knownRec = rawTargetLx; knownRecRef = cast rawTargetLx; knownRecRef; } : null);
										if (recLx != null && recLx.canUseShapeFastPath() && recLx.shape.shapeId == icVtables[c]) {
											if (vTags[vIdxLx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
											recLx.dirtyGen = ++vm.dirtyCounter;
											recLx.setShapeSlotUnboxed(icTargets[c], vTags[vIdxLx], vNums[vIdxLx], vObjs[vIdxLx]);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
									} else if (kLx == SwfAvm2Runtime.IC_SLOT && Std.isOfType(rawTargetLx, SwfAvm2Object)) {
										var objLx:SwfAvm2Object = cast rawTargetLx;
										if (objLx.icGuardKey > 0 && objLx.icGuardKey == icVtables[c] && ic.watched[c] == 0) {
											objLx.setSlotUnboxed(icTargets[c], vTags[vIdxLx], vNums[vIdxLx], vObjs[vIdxLx]);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
									}
								}
							}
						}
					}
					gas++;
					var uLx = gasAnchor - gas; if (uLx > 0) vm.totalInstructionsExecuted += uLx;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
				case Avm2Op.GET_LEX:
					if (icKinds != null && icKinds[b] == SwfAvm2Runtime.IC_OUTER_ACT_SLOT && vm.scopeTop == frame.scopeBase) {
						var oiL = icUnits[b];
						if (oiL < outers.length) {
							var seL = outers[oiL];
							var rawActL:Dynamic = seL.value;
							var actL:Null<SwfAvm2Object> = (icObjs != null && rawActL != null && rawActL == icObjs[b])
								? (cast rawActL : SwfAvm2Object)
								: (!seL.isWith && Std.isOfType(rawActL, SwfAvm2Object) ? (cast rawActL : SwfAvm2Object) : null);
							if (actL != null) {
								if (actL.actGuardId == icVtables[b]) {
									var sidL = icTargets[b];
									var stL = actL.slotTags[sidL];
									if (stL != SwfAvm2Value.TAG_UNSET) {
										vTags[sp] = stL;
										vNums[sp] = actL.slotNums[sidL];
										vObjs[sp] = stL == SwfAvm2Value.TAG_OBJ ? actL.slotObjs[sidL] : null;
										sp++;
										continue;
									}
								}
							}
						}
					}
					gas++;
					var u3 = gasAnchor - gas; if (u3 > 0) vm.totalInstructionsExecuted += u3;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
				case Avm2Op.GET_PROP:
					var tIdxP = sp - 1;
					if (icKinds != null && vTags[tIdxP] == SwfAvm2Value.TAG_OBJ) {
						var kP = icKinds[b];
						var rawP:Dynamic = vObjs[tIdxP];
						if (kP == SwfAvm2Runtime.IC_REC_SHAPE) {
							var recP:Null<SwfAvm2Record> = (rawP != null && rawP == knownRec) ? knownRecRef : (Std.isOfType(rawP, SwfAvm2Record) ? { knownRec = rawP; knownRecRef = cast rawP; knownRecRef; } : null);
							if (recP != null && recP.canUseShapeFastPath() && recP.shape.shapeId == icVtables[b]) {
								recP.readShapeSlotToArena(icTargets[b], vTags, vNums, vObjs, tIdxP);
								continue;
							}
						} else if (kP == SwfAvm2Runtime.IC_SLOT && Std.isOfType(rawP, SwfAvm2Object)) {
							var objP:SwfAvm2Object = cast rawP;
							if (objP.icGuardKey > 0 && objP.icGuardKey == icVtables[b]) {
								var sidP = icTargets[b];
								var stP = objP.slotTags[sidP];
								if (stP != SwfAvm2Value.TAG_UNSET) {
									vTags[tIdxP] = stP;
									vNums[tIdxP] = objP.slotNums[sidP];
									vObjs[tIdxP] = stP == SwfAvm2Value.TAG_OBJ ? objP.slotObjs[sidP] : null;
									continue;
								}
							}
						}
					}
					gas++;
					var u4 = gasAnchor - gas; if (u4 > 0) vm.totalInstructionsExecuted += u4;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
				case Avm2Op.SET_PROP:
					var vIdxW = sp - 1;
					var tIdxW = sp - 2;
					if (icKinds != null && vTags[tIdxW] == SwfAvm2Value.TAG_OBJ) {
						var kW = icKinds[b];
						var rawW:Dynamic = vObjs[tIdxW];
						if (kW == SwfAvm2Runtime.IC_REC_SHAPE) {
							var recW:Null<SwfAvm2Record> = (rawW != null && rawW == knownRec) ? knownRecRef : (Std.isOfType(rawW, SwfAvm2Record) ? { knownRec = rawW; knownRecRef = cast rawW; knownRecRef; } : null);
							if (recW != null && recW.canUseShapeFastPath() && recW.shape.shapeId == icVtables[b]) {
								if (vTags[vIdxW] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
								recW.dirtyGen = ++vm.dirtyCounter;
								recW.setShapeSlotUnboxed(icTargets[b], vTags[vIdxW], vNums[vIdxW], vObjs[vIdxW]);
								sp -= 2;
								continue;
							}
						} else if (kW == SwfAvm2Runtime.IC_SLOT && Std.isOfType(rawW, SwfAvm2Object)) {
							var objW:SwfAvm2Object = cast rawW;
							if (objW.icGuardKey > 0 && objW.icGuardKey == icVtables[b] && ic.watched[b] == 0) {
								objW.setSlotUnboxed(icTargets[b], vTags[vIdxW], vNums[vIdxW], vObjs[vIdxW]);
								sp -= 2;
								continue;
							}
						}
					}
					gas++;
					var u5 = gasAnchor - gas; if (u5 > 0) vm.totalInstructionsExecuted += u5;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
				case Avm2Op.FUSED_SET_PROP_LOCAL:
					var rObjF = a & 0xFFFF;
					var rValF = a >>> 16;
					if (icKinds != null) {
						var oIdxF = regBase + rObjF;
						var vIdxF = regBase + rValF;
						if (vTags[oIdxF] == SwfAvm2Value.TAG_OBJ) {
							var kF = icKinds[c];
							var rawF:Dynamic = vObjs[oIdxF];
							if (kF == SwfAvm2Runtime.IC_REC_SHAPE) {
								var recF:Null<SwfAvm2Record> = (rawF != null && rawF == knownRec) ? knownRecRef : (Std.isOfType(rawF, SwfAvm2Record) ? { knownRec = rawF; knownRecRef = cast rawF; knownRecRef; } : null);
								if (recF != null && recF.canUseShapeFastPath() && recF.shape.shapeId == icVtables[c]) {
									if (vTags[vIdxF] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
									recF.dirtyGen = ++vm.dirtyCounter;
									recF.setShapeSlotUnboxed(icTargets[c], vTags[vIdxF], vNums[vIdxF], vObjs[vIdxF]);
									gas -= 2;
									pc = curPc + 3;
									continue;
								}
							} else if (kF == SwfAvm2Runtime.IC_SLOT && Std.isOfType(rawF, SwfAvm2Object)) {
								var objF:SwfAvm2Object = cast rawF;
								if (objF.icGuardKey > 0 && objF.icGuardKey == icVtables[c] && ic.watched[c] == 0) {
									objF.setSlotUnboxed(icTargets[c], vTags[vIdxF], vNums[vIdxF], vObjs[vIdxF]);
									gas -= 2;
									pc = curPc + 3;
									continue;
								}
							}
						}
					}
					gas++;
					var u6 = gasAnchor - gas; if (u6 > 0) vm.totalInstructionsExecuted += u6;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
				case Avm2Op.RET_VOID:
					var u7 = gasAnchor - gas; if (u7 > 0) vm.totalInstructionsExecuted += u7;
					vm.remaining = gas;
					vm.retTag = SwfAvm2Value.TAG_NULL;
					vm.retNum = 0.0;
					vm.retObj = null;
					return;
				case Avm2Op.RET_VALUE:
					var u8 = gasAnchor - gas; if (u8 > 0) vm.totalInstructionsExecuted += u8;
					vm.remaining = gas;
					sp--;
					var rtOut = vTags[sp];
					vm.retTag = rtOut;
					vm.retNum = vNums[sp];
					vm.retObj = rtOut == SwfAvm2Value.TAG_OBJ ? vObjs[sp] : null;
					return;
				default:
					gas++;
					var uDef = gasAnchor - gas; if (uDef > 0) vm.totalInstructionsExecuted += uDef;
					vm.remaining = gas;
					vm.executeTapeCore(frame, body, curPc, sp);
					return;
			}
		}
		var uEnd = gasAnchor - gas; if (uEnd > 0) vm.totalInstructionsExecuted += uEnd;
		vm.remaining = gas;
	}
}
