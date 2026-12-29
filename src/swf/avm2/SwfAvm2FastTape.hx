package swf.avm2;

import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;

/** Fuse straight-line instructions without crossing branch targets or exception handlers. */
class SwfAvm2FastTape {
	public static function build(body:Avm2DecodedBody):Array<Int> {
		var opCount = body.opCount;
		if (body.handlers.length > 0 || opCount < 3) {
			body.fastTape = body.tape;
			return body.tape;
		}
		var src = body.tape;
		var isTarget:Array<Int> = [];
		isTarget.resize(opCount);
		for (k in 0...opCount)
			isTarget[k] = 0;
		for (k in 0...opCount) {
			var kb = k << 2;
			var kop = src[kb];
			if (kop == Avm2Op.JUMP) {
				var tgt = src[kb + 1];
				if (tgt >= 0 && tgt < opCount)
					isTarget[tgt] = 1;
			} else if (kop == Avm2Op.SWITCH) {
				var dt = src[kb + 1];
				if (dt >= 0 && dt < opCount)
					isTarget[dt] = 1;
				var cases = body.switchTables[src[kb + 2]];
				if (cases != null) {
					for (ct in cases)
						if (ct >= 0 && ct < opCount)
							isTarget[ct] = 1;
				}
			}
		}
		var ft = src.copy();
		var staticFlags = body.nameStaticFlags;
		var namePool = body.namePool;
		var i = 0;
		while (i + 2 < opCount) {
			var b0 = i << 2;
			if (ft[b0] == Avm2Op.INCR_LOCAL && ft[b0 + 2] != 0 && ft[b0 + 1] >= 0 && ft[b0 + 1] < 0x7FFF
				&& i + 3 < opCount && isTarget[i + 2] == 0 && isTarget[i + 3] == 0) {
				var rInc = ft[b0 + 1];
				var b1i = (i + 1) << 2;
				var b2iL = (i + 2) << 2;
				var b3iL = (i + 3) << 2;
				if (ft[b1i] == Avm2Op.GET_LOCAL && ft[b1i + 1] == rInc
					&& ft[b3iL] == Avm2Op.JUMP && ft[b3iL + 2] == Avm2Op.J_LT && ft[b3iL + 1] >= 0 && ft[b3iL + 1] < opCount) {
					if (ft[b2iL] == Avm2Op.PUSH_INT) {
						ft[b0] = Avm2Op.FUSED_INCR_IF_LOCAL_LT_ICONST;
						ft[b0 + 1] = rInc;
						ft[b0 + 2] = ft[b2iL + 1];
						ft[b0 + 3] = ft[b3iL + 1];
						i += 1; // step to i+1 so L_cond at i+1 ALSO fuses to FUSED_IF_LOCAL_LT_ICONST!
						continue;
					}
					if (ft[b2iL] == Avm2Op.GET_LOCAL && ft[b2iL + 1] >= 0 && ft[b2iL + 1] < 0x7FFF) {
						ft[b0] = Avm2Op.FUSED_INCR_IF_LOCAL_LT_LOCAL;
						ft[b0 + 1] = rInc;
						ft[b0 + 2] = ft[b2iL + 1];
						ft[b0 + 3] = ft[b3iL + 1];
						i += 1; // step to i+1 so L_cond at i+1 ALSO fuses to FUSED_IF_LOCAL_LT_LOCAL!
						continue;
					}
				}
			}
			if (ft[b0] == Avm2Op.GET_LEX && staticFlags[ft[b0 + 1]] != 0 && ft[b0 + 2] >= 0 && ft[b0 + 2] < 0x7FFF
				&& isTarget[i + 1] == 0 && isTarget[i + 2] == 0) {
				var b1Lx = (i + 1) << 2;
				var b2Lx = (i + 2) << 2;
				if (ft[b1Lx] == Avm2Op.GET_LOCAL && ft[b1Lx + 1] >= 0 && ft[b1Lx + 1] < 0x7FFF
					&& ft[b2Lx] == Avm2Op.SET_PROP && staticFlags[ft[b2Lx + 1]] != 0 && ft[b2Lx + 2] >= 0 && ft[b2Lx + 2] < 0x7FFF) {
					ft[b0] = Avm2Op.FUSED_LEX_SET_PROP_LOCAL;
					ft[b0 + 1] = ft[b1Lx + 1];
					ft[b0 + 3] = ft[b2Lx + 2];
					i += 3;
					continue;
				}
			}
			if (ft[b0] == Avm2Op.GET_LOCAL && isTarget[i + 1] == 0 && isTarget[i + 2] == 0) {
				var r0 = ft[b0 + 1];
				if (r0 >= 0 && r0 < 0x7FFF) {
					var b1 = (i + 1) << 2;
					var op1 = ft[b1];
					var a1 = ft[b1 + 1];
					var argB1 = ft[b1 + 2];
					var b2 = (i + 2) << 2;
					var op2 = ft[b2];
					var a2 = ft[b2 + 1];
					var argB2 = ft[b2 + 2];
					var argC2 = ft[b2 + 3];

					if (op1 == Avm2Op.PUSH_INT && op2 == Avm2Op.JUMP && argB2 == Avm2Op.J_LT && a2 >= 0 && a2 < opCount) {
						ft[b0] = Avm2Op.FUSED_IF_LOCAL_LT_ICONST;
						ft[b0 + 1] = r0;
						ft[b0 + 2] = a1;
						ft[b0 + 3] = a2;
						i += 3;
						continue;
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x7FFF && op2 == Avm2Op.JUMP && argB2 == Avm2Op.J_LT && a2 >= 0 && a2 < opCount) {
						ft[b0] = Avm2Op.FUSED_IF_LOCAL_LT_LOCAL;
						ft[b0 + 1] = r0;
						ft[b0 + 2] = a1;
						ft[b0 + 3] = a2;
						i += 3;
						continue;
					}
					if ((op1 == Avm2Op.PUSH_FLOAT || op1 == Avm2Op.PUSH_UINT) && op2 == Avm2Op.SET_PROP && staticFlags[a2] != 0 && a2 < 0xFFFF && argB2 >= 0 && argB2 < 0x7FFF) {
						ft[b0] = Avm2Op.FUSED_SET_PROP_FCONST;
						ft[b0 + 1] = r0;
						ft[b0 + 2] = a1;
						ft[b0 + 3] = (argB2 << 16) | a2;
						i += 3;
						continue;
					}
					if (op1 == Avm2Op.PUSH_INT && op2 == Avm2Op.SET_PROP && staticFlags[a2] != 0 && a2 < 0xFFFF && argB2 >= 0 && argB2 < 0x7FFF) {
						ft[b0] = Avm2Op.FUSED_SET_PROP_ICONST;
						ft[b0 + 1] = r0;
						ft[b0 + 2] = a1;
						ft[b0 + 3] = (argB2 << 16) | a2;
						i += 3;
						continue;
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x7FFF && op2 == Avm2Op.SET_PROP && staticFlags[a2] != 0) {
						ft[b0] = Avm2Op.FUSED_SET_PROP_LOCAL;
						ft[b0 + 1] = (a1 << 16) | r0;
						ft[b0 + 2] = a2;
						ft[b0 + 3] = argB2;
						i += 3;
						continue;
					}
					if (op1 == Avm2Op.GET_PROP && staticFlags[a1] != 0 && a1 < 0x7FFFFF) {
						if (op2 == Avm2Op.SET_LOCAL && a2 >= 0 && a2 < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_GET_PROP_TO_LOCAL;
							ft[b0 + 1] = (a2 << 16) | r0;
							ft[b0 + 2] = (3 << 24) | a1;
							ft[b0 + 3] = argB1;
							i += 3;
							continue;
						}
						if ((op2 == Avm2Op.COERCE_ANY || op2 == Avm2Op.CONVERT_DOUBLE) && i + 3 < opCount && isTarget[i + 3] == 0) {
							var b3p = (i + 3) << 2;
							if (ft[b3p] == Avm2Op.SET_LOCAL && ft[b3p + 1] >= 0 && ft[b3p + 1] < 0x7FFF) {
								var cvtFlag = op2 == Avm2Op.CONVERT_DOUBLE ? 1 : 0;
								ft[b0] = Avm2Op.FUSED_GET_PROP_TO_LOCAL;
								ft[b0 + 1] = (ft[b3p + 1] << 16) | r0;
								ft[b0 + 2] = (4 << 24) | (cvtFlag << 23) | a1;
								ft[b0 + 3] = argB1;
								i += 4;
								continue;
							}
						}
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x7FFF && op2 == Avm2Op.PUSH_INT && a2 >= 0 && a2 <= 0xFFFF
						&& i + 5 < opCount && isTarget[i + 3] == 0 && isTarget[i + 4] == 0 && isTarget[i + 5] == 0) {
						var b3ba = (i + 3) << 2;
						var b4ba = (i + 4) << 2;
						var b5ba = (i + 5) << 2;
						if (ft[b3ba] == Avm2Op.OP_AND && ft[b4ba] == Avm2Op.GET_PROP && staticFlags[ft[b4ba + 1]] == 0 && namePool[ft[b4ba + 1]].match(RLate(_))) {
							var op5ba = ft[b5ba];
							if (op5ba == Avm2Op.SET_LOCAL && ft[b5ba + 1] >= 0 && ft[b5ba + 1] < 0xFFFF) {
								ft[b0] = Avm2Op.FUSED_GET_ELEM_BITAND_TO_LOCAL;
								ft[b0 + 1] = (a1 << 16) | r0;
								ft[b0 + 2] = (6 << 24) | ft[b5ba + 1];
								ft[b0 + 3] = a2;
								i += 6;
								continue;
							}
							if ((op5ba == Avm2Op.COERCE_ANY || op5ba == Avm2Op.COERCE_OBJECT || op5ba == Avm2Op.COERCE_TYPE) && i + 6 < opCount && isTarget[i + 6] == 0) {
								var b6ba = (i + 6) << 2;
								if (ft[b6ba] == Avm2Op.SET_LOCAL && ft[b6ba + 1] >= 0 && ft[b6ba + 1] < 0xFFFF) {
									var cmBa = op5ba == Avm2Op.COERCE_TYPE ? 2 : (op5ba == Avm2Op.COERCE_OBJECT ? 1 : 0);
									if (cmBa != 2 || (ft[b5ba + 2] >= 0 && ft[b5ba + 2] < 0x7FFF)) {
										ft[b0] = Avm2Op.FUSED_GET_ELEM_BITAND_TO_LOCAL;
										ft[b0 + 1] = (a1 << 16) | r0;
										ft[b0 + 2] = (7 << 24) | (cmBa << 20) | ft[b6ba + 1];
										ft[b0 + 3] = ((cmBa == 2 ? ft[b5ba + 2] : 0) << 16) | a2;
										i += 7;
										continue;
									}
								}
							}
						}
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x7FFF && op2 == Avm2Op.GET_PROP && staticFlags[a2] == 0 && namePool[a2].match(RLate(_))
						&& i + 3 < opCount && isTarget[i + 3] == 0) {
						var b3e = (i + 3) << 2;
						var op3e = ft[b3e];
						var a3e = ft[b3e + 1];
						var argB3e = ft[b3e + 2];
						if (op3e == Avm2Op.SET_LOCAL && a3e >= 0 && a3e < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_GET_ELEM_TO_LOCAL;
							ft[b0 + 1] = (a1 << 16) | r0;
							ft[b0 + 2] = (4 << 24) | a3e;
							ft[b0 + 3] = 0;
							i += 4;
							continue;
						}
						if ((op3e == Avm2Op.COERCE_ANY || op3e == Avm2Op.COERCE_OBJECT || op3e == Avm2Op.COERCE_TYPE) && i + 4 < opCount && isTarget[i + 4] == 0) {
							var b4e = (i + 4) << 2;
							if (ft[b4e] == Avm2Op.SET_LOCAL && ft[b4e + 1] >= 0 && ft[b4e + 1] < 0x7FFF) {
								var cMode = op3e == Avm2Op.COERCE_TYPE ? 2 : (op3e == Avm2Op.COERCE_OBJECT ? 1 : 0);
								if (cMode != 2 || (a3e >= 0 && a3e < 0xFFFF && argB3e >= 0 && argB3e < 0x7FFF)) {
									ft[b0] = Avm2Op.FUSED_GET_ELEM_TO_LOCAL;
									ft[b0 + 1] = (a1 << 16) | r0;
									ft[b0 + 2] = (5 << 24) | (cMode << 20) | ft[b4e + 1];
									ft[b0 + 3] = cMode == 2 ? ((argB3e << 16) | a3e) : 0;
									i += 5;
									continue;
								}
							}
						}
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x7FFF && op2 == Avm2Op.CALL_PROP && argB2 == 1 && (argC2 & 3) == 0 && staticFlags[a2] != 0) {
						ft[b0] = Avm2Op.FUSED_CALL_LOCAL_1;
						ft[b0 + 1] = (a1 << 16) | r0;
						ft[b0 + 2] = a2;
						ft[b0 + 3] = argC2 >>> 2;
						i += 3;
						continue;
					}
					if (op1 == Avm2Op.GET_LOCAL && a1 >= 0 && a1 < 0x3FF && op2 == Avm2Op.GET_LOCAL && a2 >= 0 && a2 < 0x3FF && r0 < 0x3FF
						&& i + 3 < opCount && isTarget[i + 3] == 0) {
						var b3c = (i + 3) << 2;
						if (ft[b3c] == Avm2Op.CALL_PROP && ft[b3c + 2] == 2 && (ft[b3c + 3] & 3) == 0 && staticFlags[ft[b3c + 1]] != 0) {
							ft[b0] = Avm2Op.FUSED_CALL_LOCAL_2;
							ft[b0 + 1] = (a2 << 20) | (a1 << 10) | r0;
							ft[b0 + 2] = ft[b3c + 1];
							ft[b0 + 3] = ft[b3c + 3] >>> 2;
							i += 4;
							continue;
						}
					}
				}
			} else if (ft[b0] == Avm2Op.GET_SCOPE_OBJ && ft[b0 + 1] == 1 && isTarget[i + 1] == 0) {
				var b1s = (i + 1) << 2;
				var op1s = ft[b1s];
				var s0 = ft[b1s + 1];

				// 7/8-op pattern: act[sDst] = act[sArr][act[sIdx]] (+ optional coerce)
				if (op1s == Avm2Op.GET_SCOPE_OBJ && s0 == 1 && i + 6 < opCount
					&& isTarget[i + 2] == 0 && isTarget[i + 3] == 0 && isTarget[i + 4] == 0 && isTarget[i + 5] == 0 && isTarget[i + 6] == 0) {
					var b2s = (i + 2) << 2;
					var b3s = (i + 3) << 2;
					var b4s = (i + 4) << 2;
					var b5s = (i + 5) << 2;
					var b6s = (i + 6) << 2;
					if (ft[b2s] == Avm2Op.GET_SLOT && ft[b2s + 1] > 0 && ft[b2s + 1] < 0x7FFF
						&& ft[b3s] == Avm2Op.GET_SCOPE_OBJ && ft[b3s + 1] == 1
						&& ft[b4s] == Avm2Op.GET_SLOT && ft[b4s + 1] > 0 && ft[b4s + 1] < 0x7FFF
						&& ft[b5s] == Avm2Op.GET_PROP && staticFlags[ft[b5s + 1]] == 0 && namePool[ft[b5s + 1]].match(RLate(_))) {
						var op6s = ft[b6s];
						if (op6s == Avm2Op.SET_SLOT && ft[b6s + 1] > 0 && ft[b6s + 1] < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_GET_ELEM_ACT_TO_ACT;
							ft[b0 + 1] = (ft[b4s + 1] << 16) | ft[b2s + 1];
							ft[b0 + 2] = (7 << 24) | ft[b6s + 1];
							ft[b0 + 3] = 0;
							i += 7;
							continue;
						}
						if ((op6s == Avm2Op.COERCE_ANY || op6s == Avm2Op.COERCE_OBJECT || op6s == Avm2Op.COERCE_TYPE)
							&& i + 7 < opCount && isTarget[i + 7] == 0) {
							var b7s = (i + 7) << 2;
							if (ft[b7s] == Avm2Op.SET_SLOT && ft[b7s + 1] > 0 && ft[b7s + 1] < 0x7FFF) {
								var cmA = op6s == Avm2Op.COERCE_TYPE ? 2 : (op6s == Avm2Op.COERCE_OBJECT ? 1 : 0);
								if (cmA != 2 || (ft[b6s + 1] >= 0 && ft[b6s + 1] < 0xFFFF && ft[b6s + 2] >= 0 && ft[b6s + 2] < 0x7FFF)) {
									ft[b0] = Avm2Op.FUSED_GET_ELEM_ACT_TO_ACT;
									ft[b0 + 1] = (ft[b4s + 1] << 16) | ft[b2s + 1];
									ft[b0 + 2] = (8 << 24) | (cmA << 20) | ft[b7s + 1];
									ft[b0 + 3] = cmA == 2 ? ((ft[b6s + 2] << 16) | ft[b6s + 1]) : 0;
									i += 8;
									continue;
								}
							}
						}
					}
				}

				// 5/6-op pattern: act[sDst] = act[sObj].prop (+ optional CONVERT_DOUBLE / COERCE_ANY)
				if (op1s == Avm2Op.GET_SCOPE_OBJ && s0 == 1 && i + 4 < opCount
					&& isTarget[i + 2] == 0 && isTarget[i + 3] == 0 && isTarget[i + 4] == 0) {
					var b2p = (i + 2) << 2;
					var b3pA = (i + 3) << 2;
					var b4pA = (i + 4) << 2;
					if (ft[b2p] == Avm2Op.GET_SLOT && ft[b2p + 1] > 0 && ft[b2p + 1] < 0x7FFF
						&& ft[b3pA] == Avm2Op.GET_PROP && staticFlags[ft[b3pA + 1]] != 0 && ft[b3pA + 1] < 0x7FFFFF) {
						var op4p = ft[b4pA];
						if (op4p == Avm2Op.SET_SLOT && ft[b4pA + 1] > 0 && ft[b4pA + 1] < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_GET_PROP_ACT_TO_ACT;
							ft[b0 + 1] = (ft[b4pA + 1] << 16) | ft[b2p + 1];
							ft[b0 + 2] = (5 << 24) | ft[b3pA + 1];
							ft[b0 + 3] = ft[b3pA + 2];
							i += 5;
							continue;
						}
						if ((op4p == Avm2Op.COERCE_ANY || op4p == Avm2Op.CONVERT_DOUBLE) && i + 5 < opCount && isTarget[i + 5] == 0) {
							var b5pA = (i + 5) << 2;
							if (ft[b5pA] == Avm2Op.SET_SLOT && ft[b5pA + 1] > 0 && ft[b5pA + 1] < 0x7FFF) {
								var cvtA = op4p == Avm2Op.CONVERT_DOUBLE ? 1 : 0;
								ft[b0] = Avm2Op.FUSED_GET_PROP_ACT_TO_ACT;
								ft[b0 + 1] = (ft[b5pA + 1] << 16) | ft[b2p + 1];
								ft[b0 + 2] = (6 << 24) | (cvtA << 23) | ft[b3pA + 1];
								ft[b0 + 3] = ft[b3pA + 2];
								i += 6;
								continue;
							}
						}
					}
				}

				if (op1s == Avm2Op.GET_SLOT && s0 > 0 && s0 < 0x7FFF) {
					// 7-op pattern: act[sRecv].method(act[sA0], act[sA1]) void
					if (i + 6 < opCount && s0 < 0x3FF
						&& isTarget[i + 2] == 0 && isTarget[i + 3] == 0 && isTarget[i + 4] == 0 && isTarget[i + 5] == 0 && isTarget[i + 6] == 0) {
						var b2c = (i + 2) << 2;
						var b3c2 = (i + 3) << 2;
						var b4c = (i + 4) << 2;
						var b5c = (i + 5) << 2;
						var b6c = (i + 6) << 2;
						if (ft[b2c] == Avm2Op.GET_SCOPE_OBJ && ft[b2c + 1] == 1
							&& ft[b3c2] == Avm2Op.GET_SLOT && ft[b3c2 + 1] > 0 && ft[b3c2 + 1] < 0x3FF
							&& ft[b4c] == Avm2Op.GET_SCOPE_OBJ && ft[b4c + 1] == 1
							&& ft[b5c] == Avm2Op.GET_SLOT && ft[b5c + 1] > 0 && ft[b5c + 1] < 0x3FF
							&& ft[b6c] == Avm2Op.CALL_PROP && ft[b6c + 2] == 2 && (ft[b6c + 3] & 3) == 0 && staticFlags[ft[b6c + 1]] != 0) {
							ft[b0] = Avm2Op.FUSED_CALL_ACT_2;
							ft[b0 + 1] = (ft[b5c + 1] << 20) | (ft[b3c2 + 1] << 10) | s0;
							ft[b0 + 2] = ft[b6c + 1];
							ft[b0 + 3] = ft[b6c + 3] >>> 2;
							i += 7;
							continue;
						}
					}
					// 6-op pattern: act[s0]++ (GET_SCOPE_OBJ 1, GET_SLOT s0, OP_IINCR, GET_SCOPE_OBJ 1, SWAP, SET_SLOT s0)
					if (i + 5 < opCount && isTarget[i + 2] == 0 && isTarget[i + 3] == 0 && isTarget[i + 4] == 0 && isTarget[i + 5] == 0) {
						var b2i = (i + 2) << 2;
						var b3i = (i + 3) << 2;
						var b4i = (i + 4) << 2;
						var b5i = (i + 5) << 2;
						if (ft[b2i] == Avm2Op.OP_IINCR
							&& ft[b3i] == Avm2Op.GET_SCOPE_OBJ && ft[b3i + 1] == 1
							&& ft[b4i] == Avm2Op.SWAP
							&& ft[b5i] == Avm2Op.SET_SLOT && ft[b5i + 1] == s0) {
							if (i + 9 < opCount && isTarget[i + 7] == 0 && isTarget[i + 8] == 0 && isTarget[i + 9] == 0) {
								var b6i = (i + 6) << 2;
								var b7i = (i + 7) << 2;
								var b8i = (i + 8) << 2;
								var b9i = (i + 9) << 2;
								if (ft[b6i] == Avm2Op.GET_SCOPE_OBJ && ft[b6i + 1] == 1
									&& ft[b7i] == Avm2Op.GET_SLOT && ft[b7i + 1] == s0
									&& ft[b8i] == Avm2Op.PUSH_INT
									&& ft[b9i] == Avm2Op.JUMP && ft[b9i + 2] == Avm2Op.J_LT && ft[b9i + 1] >= 0 && ft[b9i + 1] < opCount) {
									ft[b0] = Avm2Op.FUSED_IINCR_IF_ACT_LT_ICONST;
									ft[b0 + 1] = s0;
									ft[b0 + 2] = ft[b8i + 1];
									ft[b0 + 3] = ft[b9i + 1];
									i += 6; // step to i+6 so L_cond at i+6 ALSO fuses to FUSED_IF_ACT_LT_ICONST!
									continue;
								}
								if (i + 10 < opCount && isTarget[i + 10] == 0
									&& ft[b6i] == Avm2Op.GET_SCOPE_OBJ && ft[b6i + 1] == 1
									&& ft[b7i] == Avm2Op.GET_SLOT && ft[b7i + 1] == s0
									&& ft[b8i] == Avm2Op.GET_SCOPE_OBJ && ft[b8i + 1] == 1
									&& ft[b9i] == Avm2Op.GET_SLOT && ft[b9i + 1] > 0 && ft[b9i + 1] < 0x7FFF) {
									var b10i = (i + 10) << 2;
									if (ft[b10i] == Avm2Op.JUMP && ft[b10i + 2] == Avm2Op.J_LT && ft[b10i + 1] >= 0 && ft[b10i + 1] < opCount) {
										ft[b0] = Avm2Op.FUSED_IINCR_IF_ACT_LT_ACT;
										ft[b0 + 1] = s0;
										ft[b0 + 2] = ft[b9i + 1];
										ft[b0 + 3] = ft[b10i + 1];
										i += 6; // step to i+6 so L_cond at i+6 ALSO fuses to FUSED_IF_ACT_LT_ACT!
										continue;
									}
								}
							}
							ft[b0] = Avm2Op.FUSED_IINCR_ACT_SLOT;
							ft[b0 + 1] = s0;
							ft[b0 + 2] = 0;
							ft[b0 + 3] = 0;
							i += 6;
							continue;
						}
					}
					// 5-op pattern: act[sRecv].method(act[sA0]) void
					if (i + 4 < opCount && isTarget[i + 2] == 0 && isTarget[i + 3] == 0 && isTarget[i + 4] == 0) {
						var b2c1 = (i + 2) << 2;
						var b3c1 = (i + 3) << 2;
						var b4c1 = (i + 4) << 2;
						if (ft[b2c1] == Avm2Op.GET_SCOPE_OBJ && ft[b2c1 + 1] == 1
							&& ft[b3c1] == Avm2Op.GET_SLOT && ft[b3c1 + 1] > 0 && ft[b3c1 + 1] < 0x7FFF
							&& ft[b4c1] == Avm2Op.CALL_PROP && ft[b4c1 + 2] == 1 && (ft[b4c1 + 3] & 3) == 0 && staticFlags[ft[b4c1 + 1]] != 0) {
							ft[b0] = Avm2Op.FUSED_CALL_ACT_1;
							ft[b0 + 1] = (ft[b3c1 + 1] << 16) | s0;
							ft[b0 + 2] = ft[b4c1 + 1];
							ft[b0 + 3] = ft[b4c1 + 3] >>> 2;
							i += 5;
							continue;
						}
					}
					// 4-op patterns: if (act[s0] < lim) jump OR act[s0].prop = const
					if (i + 3 < opCount && isTarget[i + 2] == 0 && isTarget[i + 3] == 0) {
						var b2f = (i + 2) << 2;
						var b3f = (i + 3) << 2;
						var op2f = ft[b2f];
						var op3f = ft[b3f];
						if (op2f == Avm2Op.PUSH_INT && op3f == Avm2Op.JUMP && ft[b3f + 2] == Avm2Op.J_LT && ft[b3f + 1] >= 0 && ft[b3f + 1] < opCount) {
							ft[b0] = Avm2Op.FUSED_IF_ACT_LT_ICONST;
							ft[b0 + 1] = s0;
							ft[b0 + 2] = ft[b2f + 1];
							ft[b0 + 3] = ft[b3f + 1];
							i += 4;
							continue;
						}
						if (i + 4 < opCount && isTarget[i + 4] == 0
							&& op2f == Avm2Op.GET_SCOPE_OBJ && ft[b2f + 1] == 1
							&& op3f == Avm2Op.GET_SLOT && ft[b3f + 1] > 0 && ft[b3f + 1] < 0x7FFF) {
							var b4f = (i + 4) << 2;
							if (ft[b4f] == Avm2Op.JUMP && ft[b4f + 2] == Avm2Op.J_LT && ft[b4f + 1] >= 0 && ft[b4f + 1] < opCount) {
								ft[b0] = Avm2Op.FUSED_IF_ACT_LT_ACT;
								ft[b0 + 1] = s0;
								ft[b0 + 2] = ft[b3f + 1];
								ft[b0 + 3] = ft[b4f + 1];
								i += 5;
								continue;
							}
						}
						if ((op2f == Avm2Op.PUSH_FLOAT || op2f == Avm2Op.PUSH_UINT) && op3f == Avm2Op.SET_PROP
							&& staticFlags[ft[b3f + 1]] != 0 && ft[b3f + 1] < 0xFFFF && ft[b3f + 2] >= 0 && ft[b3f + 2] < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_SET_PROP_ACT_FCONST;
							ft[b0 + 1] = s0;
							ft[b0 + 2] = ft[b2f + 1];
							ft[b0 + 3] = (ft[b3f + 2] << 16) | ft[b3f + 1];
							i += 4;
							continue;
						}
						if (op2f == Avm2Op.PUSH_INT && op3f == Avm2Op.SET_PROP
							&& staticFlags[ft[b3f + 1]] != 0 && ft[b3f + 1] < 0xFFFF && ft[b3f + 2] >= 0 && ft[b3f + 2] < 0x7FFF) {
							ft[b0] = Avm2Op.FUSED_SET_PROP_ACT_ICONST;
							ft[b0 + 1] = s0;
							ft[b0 + 2] = ft[b2f + 1];
							ft[b0 + 3] = (ft[b3f + 2] << 16) | ft[b3f + 1];
							i += 4;
							continue;
						}
					}
					// 2-op general fallback fusion: GET_SCOPE_OBJ 1 + GET_SLOT s0
					ft[b0] = Avm2Op.FUSED_GET_ACT_SLOT;
					ft[b0 + 1] = s0;
					ft[b0 + 2] = 0;
					ft[b0 + 3] = 0;
					i += 2;
					continue;
				}
			}
			i++;
		}
		body.fastTape = ft;
		return ft;
	}
}
