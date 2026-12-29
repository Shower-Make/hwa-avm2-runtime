package swf.avm2;

import swf.avm2.SwfAvm2Runtime.Avm2VmTrap;
import swf.avm2.SwfAvm2Runtime.Avm2ThrownBox;
import swf.avm2.ISwfAvm2Host.ISwfFilteredPropertyHost;

import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.SwfAvm2PropertyOps.PropertyRef;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

import format.abc.Data.ABCData;
import format.swf.Data.FontData;
import format.swf.Data.FontInfoData;
import haxe.ds.ObjectMap;
import swf.ISwfFrameScriptQueue;
import swf.ISwfTimelineRuntime;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;
import swf.SwfMovieClipInstance;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.AbcScriptDef;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;
import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Snapshot.Avm2VmSnapshot;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.jit.SwfJitHost;
import swf.avm2.jit.SwfAbcToHlJit.JitValKind;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
#if hl
import hl.Bytes as HlBytes;
import hl.NativeArray;
import hl.types.ArrayDyn;
import hl.types.ArrayObj;
import swf.avm2.jit.SwfSljitNative;
#end


/** Zero-boxing flat tape interpreter loop and inline-cache PIC helpers extracted from SwfAvm2Runtime. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2TapeExecutor {
	/** A UI peer owns some properties even when a same-named dynamic slot exists. */
	public static function clipDynamicWriteSlot(obj:SwfAvm2Object, name:String):Int {
		var peer = obj.uiPeer;
		if (obj.disposed || obj.clip == null || obj.isStaticContainer || obj.hasInstanceAccessors
			|| obj.hasMapProps || obj.nameSlots != null || obj.shape.shapeId <= 0
			|| SwfAvm2DisplayOps.classifyClipWriteProp(name) != 0)
			return -1;
		if (peer != null && ((peer.kind != PK_CONTAINER && peer.kind != PK_DISPLAY && peer.kind != PK_DISPATCHER)
			|| peer.hasProperty(name))) return -1;
		var cls = obj.classInfo;
		if (cls != null && (cls.slotsByName.exists(name) || cls.setters.exists(name)
			|| cls.getters.exists(name) || cls.methods.exists(name))) return -1;
		return obj.shape.getSlot(name);
	}

	#if hl
	public static function resolveDirectSljitForPic(vm:SwfAvm2Runtime, obj:SwfAvm2Object, cls:AbcClassInfo, unitIndex:Int, methodIndex:Int, nargs:Int, depthIdx:Int):Null<HlBytes> {
		vm._picResolvedJid = -1;
		if (!vm.jitEnabled || obj.icGuardKey <= 0 || (obj.hasDynamicProps && !cls.isSealed))
			return null;
		var mBody = vm.module.getDecodedBody(unitIndex, methodIndex);
		if (mBody == null || mBody.jitSlotIndex == -1 || mBody.handlers.length > 0 || mBody.needsRest || mBody.needsArguments)
			return null;
		if (!cls.jitCompiled) {
			obj.ensureJitHeader();
			SwfAbcToHlJit.compileClass(vm.module, cls);
		}
		var bundle = cls.jitModule;
		if (bundle == null || !bundle.isSljitNative || bundle.sljitHandle == null || bundle.usesDomainMemory)
			return null;
		var jid = bundle.getJitSlot(mBody.globalBodyId);
		if (jid < 0)
			return null;
		var rm = bundle.methods[jid];
		if (nargs != rm.paramKinds.length || rm.hasVecOps || rm.hasHostOps || rm.usesDomainMemory
			|| (rm.hasInlinedLeaf && depthIdx >= SwfAvm2Runtime.DEPTH_LIMIT - 1))
			return null;
		if (vm.host != null && rm.writtenSlotIds.length > 0) {
			if (!vm.hostIsFiltered)
				return null;
			for (wsid in rm.writtenSlotIds) {
				var wst = cls.slotsById.get(wsid);
				if (wst == null || vm.host.isWatchedSlotProperty(wst.name))
					return null;
			}
		}
		if (obj.slotTags.length <= cls.maxSlotId)
			@:privateAccess obj.ensureSlotCapacity(cls.maxSlotId);
		if (obj.jitHdr == null)
			obj.ensureJitHeader();
		vm._picResolvedJid = jid;
		return bundle.sljitHandle;
	}
	#end

	public static inline function classifyRecordReadProp(geomKind:Int, propName:String):Int {
		return geomKind == SwfAvm2Record.GEOM_POINT
			? (propName == "x" ? SwfAvm2Runtime.RPROP_GX : (propName == "y" ? SwfAvm2Runtime.RPROP_GY : 0))
			: (geomKind == SwfAvm2Record.GEOM_RECT ? switch (propName) {
				case "x", "left": SwfAvm2Runtime.RPROP_GX;
				case "y", "top": SwfAvm2Runtime.RPROP_GY;
				case "width": SwfAvm2Runtime.RPROP_GW;
				case "height": SwfAvm2Runtime.RPROP_GH;
				case "right": SwfAvm2Runtime.RPROP_RIGHT;
				case "bottom": SwfAvm2Runtime.RPROP_BOTTOM;
				default: 0;
			} : 0);
	}

	public static inline function classifyRecordWriteProp(geomKind:Int, propName:String):Int {
		return geomKind == SwfAvm2Record.GEOM_POINT
			? (propName == "x" ? SwfAvm2Runtime.RPROP_GX : (propName == "y" ? SwfAvm2Runtime.RPROP_GY : 0))
			: (geomKind == SwfAvm2Record.GEOM_RECT ? switch (propName) {
				case "x": SwfAvm2Runtime.RPROP_GX;
				case "y": SwfAvm2Runtime.RPROP_GY;
				case "width": SwfAvm2Runtime.RPROP_GW;
				case "height": SwfAvm2Runtime.RPROP_GH;
				default: 0;
			} : 0);
	}

	public static inline function readRecordIcToArena(vm:SwfAvm2Runtime, rec:SwfAvm2Record, code:Int, dstIdx:Int):Void {
		vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
		vm.vObjs[dstIdx] = null;
		vm.vNums[dstIdx] = switch (code) {
			case SwfAvm2Runtime.RPROP_GX: rec.gx;
			case SwfAvm2Runtime.RPROP_GY: rec.gy;
			case SwfAvm2Runtime.RPROP_GW: rec.gw;
			case SwfAvm2Runtime.RPROP_GH: rec.gh;
			case SwfAvm2Runtime.RPROP_RIGHT: rec.gx + rec.gw;
			default: rec.gy + rec.gh;
		};
	}

	public static inline function writeRecordIcScalar(vm:SwfAvm2Runtime, rec:SwfAvm2Record, code:Int, fVal:Float):Void {
		switch (code) {
			case SwfAvm2Runtime.RPROP_GX: rec.gx = fVal;
			case SwfAvm2Runtime.RPROP_GY: rec.gy = fVal;
			case SwfAvm2Runtime.RPROP_GW: rec.gw = fVal;
			case SwfAvm2Runtime.RPROP_GH: rec.gh = fVal;
			default:
		}
	}

	public static inline function tryWriteUiPropScalarFast(vm:SwfAvm2Runtime, peer:SwfAvm2UiPeer, code:Int, fVal:Float):Bool {
		var ok = false;
		if (peer.useFastUiTransform && code != SwfAvm2DisplayOps.UPROP_VISIBLE) {
			if (Math.isNaN(fVal)) {
				ok = true;
			} else {
				ok = true;
				switch (code) {
					case SwfAvm2DisplayOps.UPROP_X: peer.uiX = fVal;
					case SwfAvm2DisplayOps.UPROP_Y: peer.uiY = fVal;
					case SwfAvm2DisplayOps.UPROP_SCALEX: peer.uiScaleX = fVal;
					case SwfAvm2DisplayOps.UPROP_SCALEY: peer.uiScaleY = fVal;
					case SwfAvm2DisplayOps.UPROP_ROTATION: peer.uiRotationDeg = fVal;
					case SwfAvm2DisplayOps.UPROP_ALPHA: peer.uiAlpha = fVal < 0.0 ? 0.0 : (fVal > 1.0 ? 1.0 : fVal);
					default: ok = false;
				}
				if (ok && !peer.uiTransformDirty)
					peer.markUiTransformDirty();
			}
		}
		return ok;
	}

	public static inline function writeFastObjElemAt(vm:SwfAvm2Runtime, dstIdx:Int, elem:Dynamic):Void {
		if (elem == null) {
			vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL;
			vm.vNums[dstIdx] = 0.0;
			vm.vObjs[dstIdx] = null;
		} else if (Std.isOfType(elem, SwfAvm2Object) || Std.isOfType(elem, SwfAvm2Record)) {
			vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
			vm.vNums[dstIdx] = 0.0;
			vm.vObjs[dstIdx] = elem;
		} else {
			vm.writeBoxedAt(dstIdx, elem);
		}
	}

	public static function executeTapeCore(vm:SwfAvm2Runtime, frame:ArenaFrame, body:Avm2DecodedBody, startPc:Int, startSp:Int):Void {
		var tape = body.fastTape != null ? body.fastTape : SwfAvm2FastTape.build(body);
		var floatConsts = body.floatConsts;
		var stringConsts = body.stringConsts;
		var namePool = body.namePool;
		var nameLocals = body.nameLocals;
		var nameStaticFlags = body.nameStaticFlags;
		var namePackages = body.namePackages;
		var switchTables = body.switchTables;
		var handlers = body.handlers;
		var hasHandlers = handlers.length > 0;
		var opCount = body.opCount;
		var frameDepth = frame.depth;

		var ic = body.icCount > 0 ? vm.icTableFor(body) : null;
		var icVtables = ic != null ? ic.vtableIds : null;
		var icKinds = ic != null ? ic.kinds : null;
		var icTargets = ic != null ? ic.targets : null;
		var icUnits = ic != null ? ic.units : null;
		var icWatched = ic != null ? ic.watched : null;
		var icVtables2 = ic != null ? ic.vtableIds2 : null;
		var icTargets2 = ic != null ? ic.targets2 : null;
		var icUnits2 = ic != null ? ic.units2 : null;
		var icVtables3 = ic != null ? ic.vtableIds3 : null;
		var icTargets3 = ic != null ? ic.targets3 : null;
		var icUnits3 = ic != null ? ic.units3 : null;
		var icVtables4 = ic != null ? ic.vtableIds4 : null;
		var icTargets4 = ic != null ? ic.targets4 : null;
		var icUnits4 = ic != null ? ic.units4 : null;
		var icCachedTags = ic != null ? ic.cachedTags : null;
		var icCachedNums = ic != null ? ic.cachedNums : null;
		var icCachedObjs = ic != null ? ic.cachedObjs : null;
		var icCachedFns = ic != null ? ic.cachedFns : null;
		var icBodies1 = ic != null ? ic.bodies1 : null;
		var icBodies2 = ic != null ? ic.bodies2 : null;
		var icBodies3 = ic != null ? ic.bodies3 : null;
		var icBodies4 = ic != null ? ic.bodies4 : null;
		#if hl
		var icSljit1 = ic != null ? ic.sljit1 : null;
		var icJid1 = ic != null ? ic.jid1 : null;
		var icSljit2 = ic != null ? ic.sljit2 : null;
		var icJid2 = ic != null ? ic.jid2 : null;
		var icSljit3 = ic != null ? ic.sljit3 : null;
		var icJid3 = ic != null ? ic.jid3 : null;
		var icSljit4 = ic != null ? ic.sljit4 : null;
		var icJid4 = ic != null ? ic.jid4 : null;
		#end

		var vTags = vm.vTags;
		var vNums = vm.vNums;
		var vObjs = vm.vObjs;
		var regBase = frame.regBase;
		var stackBase = frame.stackBase;
		var sp = startSp;
		var pc = startPc;
		var curPc = startPc;
		var gas = vm.remaining;
		var gasAnchor = gas;

		var scope1Obj:Null<SwfAvm2Object> = (vm.scopeTop > frame.scopeBase + 1 && vm.sWith[frame.scopeBase + 1] == 0 && Std.isOfType(vm.sVals[frame.scopeBase + 1], SwfAvm2Object))
			? cast vm.sVals[frame.scopeBase + 1] : null;
		#if hl
		var scope1TagsB:Null<HlBytes> = null;
		var scope1NumsB:Null<HlBytes> = null;
		var scope1ObjsN:Null<NativeArray<Dynamic>> = null;
		var scope1Cap:Int = -1;
		#end

		inline function syncGasOut(atPc:Int):Void {
			frame.curPc = atPc;
			var used = gasAnchor - gas;
			if (used > 0)
				vm.totalInstructionsExecuted += used;
			vm.remaining = gas;
			gasAnchor = gas;
		}

		inline function reloadGasIn():Void {
			gas = vm.remaining;
			gasAnchor = gas;
		}

		{
			{
				while (pc < opCount) {
					curPc = pc;
					if (hasHandlers)
						frame.curPc = curPc;
					var next = curPc + 1;
					var base = curPc << 2;
					// The longest fused operation consumes eleven original opcodes.
					// Finish on the original tape when a block could straddle the limit.
					if (gas < 11) tape = body.tape;
					var op = tape[base];
					var a = tape[base + 1];
					var b = tape[base + 2];
					var c = tape[base + 3];

					if (--gas < 0) {
						syncGasOut(curPc);
						throw new Avm2VmTrap("instruction limit exceeded");
					}

					switch (op) {
					case Avm2Op.NOP, Avm2Op.COERCE_ANY:

					case Avm2Op.GET_THIS:
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = frame.receiver;
						sp++;

					case Avm2Op.SET_THIS:
						sp--;
						if (vTags[sp] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[sp], SwfAvm2Object))
							frame.receiver = cast vObjs[sp];

					case Avm2Op.GET_LOCAL:
						if (a >= 0 && a < frame.regCount) {
							var rIdx = regBase + a;
							var rTag = vTags[rIdx];
							vTags[sp] = rTag;
							vNums[sp] = vNums[rIdx];
							if (rTag == SwfAvm2Value.TAG_OBJ)
								vObjs[sp] = vObjs[rIdx];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[sp] = 0.0;
							vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.SET_LOCAL:
						sp--;
						if (a >= 0 && a < frame.regCount) {
							var wIdx = regBase + a;
							var sTag = vTags[sp];
							vTags[wIdx] = sTag;
							vNums[wIdx] = vNums[sp];
							if (sTag == SwfAvm2Value.TAG_OBJ)
								vObjs[wIdx] = vObjs[sp];
						} else if (a >= frame.regCount && a <= 4096) {
							// Rare dynamic register growth beyond body.numRegs: grow current frame window cleanly
							frame.sp = sp;
							vm.growFrameRegisters(frame, a + 1, body.maxStack);
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							regBase = frame.regBase;
							stackBase = frame.stackBase;
							var delta = frame.sp - sp;
							sp = frame.sp;
							var wIdx2 = regBase + a;
							var src2 = sp + delta; // adjusted below inside growFrameRegisters
							vTags[wIdx2] = frame.grownPendingTag;
							vNums[wIdx2] = frame.grownPendingNum;
							vObjs[wIdx2] = frame.grownPendingObj;
						}

					case Avm2Op.KILL_REG:
						if (a >= 0 && a < frame.regCount) {
							var kIdx = regBase + a;
							vTags[kIdx] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[kIdx] = 0.0;
							vObjs[kIdx] = null;
						}

					case Avm2Op.PUSH_INT:
						vTags[sp] = SwfAvm2Value.TAG_INT;
						vNums[sp] = (a : Float);
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_UINT, Avm2Op.PUSH_FLOAT:
						vTags[sp] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp] = floatConsts[a];
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_STRING, Avm2Op.PUSH_NAMESPACE:
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = stringConsts[a];
						sp++;

					case Avm2Op.PUSH_TRUE:
						vTags[sp] = SwfAvm2Value.TAG_BOOL;
						vNums[sp] = 1.0;
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_FALSE:
						vTags[sp] = SwfAvm2Value.TAG_BOOL;
						vNums[sp] = 0.0;
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_NULL:
						vTags[sp] = SwfAvm2Value.TAG_NULL;
						vNums[sp] = 0.0;
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_UNDEFINED:
						vTags[sp] = SwfAvm2Value.TAG_UNDEFINED;
						vNums[sp] = 0.0;
						vObjs[sp] = null;
						sp++;

					case Avm2Op.PUSH_NAN:
						vTags[sp] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp] = Math.NaN;
						vObjs[sp] = null;
						sp++;

					case Avm2Op.POP:
						sp--;

					case Avm2Op.DUP:
						var top = sp - 1;
						vTags[sp] = vTags[top];
						vNums[sp] = vNums[top];
						vObjs[sp] = vObjs[top];
						sp++;

					case Avm2Op.SWAP:
						var i1 = sp - 1;
						var i2 = sp - 2;
						var tt = vTags[i1];
						var tn = vNums[i1];
						var to = vObjs[i1];
						vTags[i1] = vTags[i2];
						vNums[i1] = vNums[i2];
						vObjs[i1] = vObjs[i2];
						vTags[i2] = tt;
						vNums[i2] = tn;
						vObjs[i2] = to;

					case Avm2Op.PUSH_SCOPE:
						sp--;
						vm.ensureScopeCapacity(vm.scopeTop + 2);
						var pushedSc = vm.boxAt(sp);
						vm.sVals[vm.scopeTop] = pushedSc;
						vm.sWith[vm.scopeTop] = 0;
						vm.scopeTop++;
						if (vm.scopeTop == frame.scopeBase + 2) {
							scope1Obj = Std.isOfType(pushedSc, SwfAvm2Object) ? cast pushedSc : null;
							#if hl scope1Cap = -1; #end
						}

					case Avm2Op.PUSH_WITH:
						sp--;
						if (vTags[sp] == SwfAvm2Value.TAG_NULL || vTags[sp] == SwfAvm2Value.TAG_UNDEFINED)
							throw new Avm2ThrownBox(vm.makeError("TypeError", "Cannot apply with() to null or undefined", 1009));
						vm.ensureScopeCapacity(vm.scopeTop + 2);
						vm.sVals[vm.scopeTop] = vm.boxAt(sp);
						vm.sWith[vm.scopeTop] = 1;
						vm.scopeTop++;
						if (vm.scopeTop == frame.scopeBase + 2) {
							scope1Obj = null;
							#if hl scope1Cap = -1; #end
						}

					case Avm2Op.POP_SCOPE:
						if (vm.scopeTop > frame.scopeBase) {
							vm.scopeTop--;
							vm.sVals[vm.scopeTop] = null;
							if (vm.scopeTop <= frame.scopeBase + 1) {
								scope1Obj = null;
								#if hl scope1Cap = -1; #end
							}
						}

					case Avm2Op.GET_GLOBAL_SCOPE:
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = vm.global;
						sp++;

					case Avm2Op.GET_SCOPE_OBJ:
						if (a == 1 && scope1Obj != null) {
							vTags[sp] = SwfAvm2Value.TAG_OBJ;
							vNums[sp] = 0.0;
							vObjs[sp] = scope1Obj;
							sp++;
							pc = next;
							continue;
						}
						var sIdx = frame.scopeBase + a;
						if (sIdx >= frame.scopeBase && sIdx < vm.scopeTop)
							vm.writeBoxedAt(sp, vm.sVals[sIdx]);
						else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[sp] = 0.0;
							vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.GET_OUTER_SCOPE:
						if (a >= 0 && a < frame.outerScopes.length)
							vm.writeBoxedAt(sp, frame.outerScopes[a].value);
						else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[sp] = 0.0;
							vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.INCR_LOCAL:
						if (a >= 0 && a < frame.regCount) {
							var rIdx = regBase + a;
							if (b != 0) {
								var iv = vm.intAt(rIdx) + 1;
								vTags[rIdx] = SwfAvm2Value.TAG_INT;
								vNums[rIdx] = (iv : Float);
								vObjs[rIdx] = null;
							} else {
								var fv = vm.numAt(rIdx) + 1.0;
								vTags[rIdx] = SwfAvm2Value.TAG_FLOAT;
								vNums[rIdx] = fv;
								vObjs[rIdx] = null;
							}
						}

					case Avm2Op.DECR_LOCAL:
						if (a >= 0 && a < frame.regCount) {
							var rIdx = regBase + a;
							if (b != 0) {
								var iv = vm.intAt(rIdx) - 1;
								vTags[rIdx] = SwfAvm2Value.TAG_INT;
								vNums[rIdx] = (iv : Float);
								vObjs[rIdx] = null;
							} else {
								var fv = vm.numAt(rIdx) - 1.0;
								vTags[rIdx] = SwfAvm2Value.TAG_FLOAT;
								vNums[rIdx] = fv;
								vObjs[rIdx] = null;
							}
						}

					case Avm2Op.OP_IADD:
						var rhs = vm.intAt(sp - 1);
						var lhs = vm.intAt(sp - 2);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = ((lhs + rhs) : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_ISUB:
						var rhs = vm.intAt(sp - 1);
						var lhs = vm.intAt(sp - 2);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = ((lhs - rhs) : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_IMUL:
						var rhs = vm.intAt(sp - 1);
						var lhs = vm.intAt(sp - 2);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = ((lhs * rhs) : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_IINCR:
						var iv = vm.intAt(sp - 1) + 1;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_IDECR:
						var iv = vm.intAt(sp - 1) - 1;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_INEG:
						var iv = -vm.intAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_ADD:
						var i1 = sp - 2;
						var i2 = sp - 1;
						var t1 = vTags[i1];
						var t2 = vTags[i2];
						if ((t1 == SwfAvm2Value.TAG_INT || t1 == SwfAvm2Value.TAG_FLOAT)
							&& (t2 == SwfAvm2Value.TAG_INT || t2 == SwfAvm2Value.TAG_FLOAT)) {
							vTags[i1] = SwfAvm2Value.TAG_FLOAT;
							vNums[i1] = vNums[i1] + vNums[i2];
							vObjs[i1] = null;
						} else if ((t1 == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[i1], String))
							|| (t2 == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[i2], String))) {
							var s = vm.stringAt(i1) + vm.stringAt(i2);
							vTags[i1] = SwfAvm2Value.TAG_OBJ;
							vNums[i1] = 0.0;
							vObjs[i1] = s;
						} else if (t1 == SwfAvm2Value.TAG_OBJ || t2 == SwfAvm2Value.TAG_OBJ) {
							frame.sp = sp;
							syncGasOut(curPc);
							var sumVal = vm.addDynamicObjects(vm.boxAt(i1), vm.boxAt(i2));
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							vm.writeBoxedAt(i1, sumVal);
						} else {
							var n = vm.numAt(i1) + vm.numAt(i2);
							vTags[i1] = SwfAvm2Value.TAG_FLOAT;
							vNums[i1] = n;
							vObjs[i1] = null;
						}
						sp--;

					case Avm2Op.OP_SUB:
						var n = vm.numAt(sp - 2) - vm.numAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = n;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_MUL:
						var n = vm.numAt(sp - 2) * vm.numAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = n;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_DIV:
						var n = vm.numAt(sp - 2) / vm.numAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = n;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_MOD:
						var n = vm.numAt(sp - 2) % vm.numAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = n;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_NEG:
						var n = -vm.numAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = n;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_INCR:
						var topI = sp - 1;
						var tInc = vTags[topI];
						if (tInc == SwfAvm2Value.TAG_FLOAT || tInc == SwfAvm2Value.TAG_INT) {
							vTags[topI] = SwfAvm2Value.TAG_FLOAT;
							vNums[topI] = vNums[topI] + 1.0;
						} else {
							var n = vm.numAt(topI) + 1.0;
							vTags[topI] = SwfAvm2Value.TAG_FLOAT;
							vNums[topI] = n;
							vObjs[topI] = null;
						}

					case Avm2Op.OP_DECR:
						var topD = sp - 1;
						var tDec = vTags[topD];
						if (tDec == SwfAvm2Value.TAG_FLOAT || tDec == SwfAvm2Value.TAG_INT) {
							vTags[topD] = SwfAvm2Value.TAG_FLOAT;
							vNums[topD] = vNums[topD] - 1.0;
						} else {
							var n = vm.numAt(topD) - 1.0;
							vTags[topD] = SwfAvm2Value.TAG_FLOAT;
							vNums[topD] = n;
							vObjs[topD] = null;
						}

					case Avm2Op.OP_NOT:
						var bVal = !vm.boolAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = bVal ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_BITNOT:
						var iv = ~vm.intAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_SHL:
						var iv = SwfAvm2Runtime.safeShl32(vm.intAt(sp - 2), vm.intAt(sp - 1));
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_SHR:
						var iv = SwfAvm2Runtime.safeShr32(vm.intAt(sp - 2), vm.intAt(sp - 1));
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_USHR:
						var raw = SwfAvm2Runtime.safeUshr32(vm.intAt(sp - 2), vm.intAt(sp - 1));
						var uv:Float = raw < 0 ? (raw : Float) + 4294967296.0 : (raw : Float);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = uv;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_AND:
						var iv = vm.intAt(sp - 2) & vm.intAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_OR:
						var iv = vm.intAt(sp - 2) | vm.intAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_XOR:
						var iv = vm.intAt(sp - 2) ^ vm.intAt(sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_SIGN1:
						var v = vm.intAt(sp - 1) & 1;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = v != 0 ? -1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_SIGN8:
						var v = vm.intAt(sp - 1) & 0xFF;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = ((v >= 128 ? v - 256 : v) : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_SIGN16:
						var v = vm.intAt(sp - 1) & 0xFFFF;
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = ((v >= 32768 ? v - 65536 : v) : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.OP_EQ:
						var eq = vm.looseEqAt(sp - 2, sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = eq ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_PHYSEQ:
						var eq = vm.strictEqAt(sp - 2, sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = eq ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_LT:
						var cmp = vm.lessThanAt(sp - 2, sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = cmp ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_LTE:
						var cmp = vm.lessEqualAt(sp - 2, sp - 1);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = cmp ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_GT:
						var cmp = vm.lessThanAt(sp - 1, sp - 2);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = cmp ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_GTE:
						var cmp = vm.lessEqualAt(sp - 1, sp - 2);
						sp--;
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = cmp ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.JUMP:
						// a = targetPc, b = jumpStyle, c = rawByte
						var taken:Bool;
						if (b == Avm2Op.J_ALWAYS) {
							taken = true;
						} else if (b == Avm2Op.J_TRUE) {
							sp--;
							taken = vm.boolAt(sp);
						} else if (b == Avm2Op.J_FALSE) {
							sp--;
							taken = !vm.boolAt(sp);
						} else {
							var lhsIdx = sp - 2;
							var rhsIdx = sp - 1;
							sp -= 2;
							taken = switch (b) {
								case Avm2Op.J_LT: vm.lessThanAt(lhsIdx, rhsIdx);
								case Avm2Op.J_LTE: vm.lessEqualAt(lhsIdx, rhsIdx);
								case Avm2Op.J_GT: vm.lessThanAt(rhsIdx, lhsIdx);
								case Avm2Op.J_GTE: vm.lessEqualAt(rhsIdx, lhsIdx);
								case Avm2Op.J_EQ: vm.looseEqAt(lhsIdx, rhsIdx);
								case Avm2Op.J_NEQ: !vm.looseEqAt(lhsIdx, rhsIdx);
								case Avm2Op.J_PHYSEQ: vm.strictEqAt(lhsIdx, rhsIdx);
								case Avm2Op.J_PHYSNEQ: !vm.strictEqAt(lhsIdx, rhsIdx);
								case Avm2Op.J_NOTLT: !vm.lessThanAt(lhsIdx, rhsIdx);
								case Avm2Op.J_NOTLTE: !vm.lessEqualAt(lhsIdx, rhsIdx);
								case Avm2Op.J_NOTGT: !vm.lessThanAt(rhsIdx, lhsIdx);
								default: !vm.lessEqualAt(rhsIdx, lhsIdx);
							};
						}
						if (taken) {
							if (a < 0 || a >= opCount)
								throw 'Invalid ABC branch target $c';
							next = a;
						}

					case Avm2Op.SWITCH:
						sp--;
						var sel = vm.intAt(sp);
						var cases = switchTables[b];
						var targetPc = (sel >= 0 && sel < cases.length) ? cases[sel] : a;
						if (targetPc < 0 || targetPc >= opCount)
							throw 'Invalid ABC switch target $targetPc';
						next = targetPc;

					case Avm2Op.GET_PROP:
						if (nameStaticFlags[a] != 0) {
							var propName = nameLocals[a];
							var tIdx = sp - 1;
							if (ic != null && vTags[tIdx] == SwfAvm2Value.TAG_OBJ) {
								var rawTarget:Dynamic = vObjs[tIdx];
								if (Std.isOfType(rawTarget, SwfAvm2Object)) {
									var obj:SwfAvm2Object = cast rawTarget;
									var gkG = obj.icGuardKey > 0 ? obj.icGuardKey : obj.clipGuardKey;
									if (gkG > 0) {
										var kFastG = icKinds[b];
										if (kFastG == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == gkG || icVtables2[b] == gkG)) {
											var dSidF = icVtables[b] == gkG ? icTargets[b] : icTargets2[b];
											var dTagF = obj.dynTags[dSidF];
											vTags[tIdx] = dTagF;
											vNums[tIdx] = obj.dynNums[dSidF];
											vObjs[tIdx] = dTagF == SwfAvm2Value.TAG_OBJ ? obj.dynObjs[dSidF] : null;
											pc = next;
											continue;
										}
										if (kFastG == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[b] == gkG) {
											#if avm2_jit_stats vm.clipReadHits++; #end
											SwfAvm2DisplayOps.readClipPropToArena(vm, obj, icTargets[b], tIdx);
											pc = next;
											continue;
										}
										if (kFastG == SwfAvm2Runtime.IC_SLOT && icVtables[b] == gkG) {
											var sidF = icTargets[b];
											if (sidF < obj.slotTags.length) {
												var stTagF = obj.slotTags[sidF];
												if (stTagF != SwfAvm2Value.TAG_UNSET && (stTagF != SwfAvm2Value.TAG_NULL || obj.clip == null)) {
													vTags[tIdx] = stTagF;
													vNums[tIdx] = obj.slotNums[sidF];
													vObjs[tIdx] = stTagF == SwfAvm2Value.TAG_OBJ ? obj.slotObjs[sidF] : null;
													pc = next;
													continue;
												}
											}
										}
										if (kFastG == SwfAvm2Runtime.IC_UI_PROP && icVtables[b] == gkG && obj.uiPeer != null && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, obj.uiPeer, icTargets[b], tIdx)) {
											pc = next;
											continue;
										}
									}
									var objShape = obj.shape;
									var shId = objShape.shapeId;
									var kindB = icKinds[b];
									var cls = obj.classInfo;
									if (shId > 0 && !obj.hasInstanceAccessors && obj.nameSlots == null) {
										if (kindB == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == shId || icVtables2[b] == shId)) {
											var dSid = icVtables[b] == shId ? icTargets[b] : icTargets2[b];
											var dTag = obj.dynTags[dSid];
											vTags[tIdx] = dTag;
											vNums[tIdx] = obj.dynNums[dSid];
											vObjs[tIdx] = dTag == SwfAvm2Value.TAG_OBJ ? obj.dynObjs[dSid] : null;
											pc = next;
											continue;
										}
										var hasFixedTrait = cls != null && (obj.isStaticContainer
											? (cls.staticSlotsByName.exists(propName) || cls.staticGetters.exists(propName))
											: (cls.slotsByName.exists(propName) || cls.getters.exists(propName)));
										var foundDyn = !hasFixedTrait ? objShape.getSlot(propName) : -1;
										if (foundDyn >= 0) {
											var dynKeyG = gkG > 0 ? gkG : shId;
											if (kindB == SwfAvm2Runtime.IC_DYN_SHAPE && icVtables[b] > 0) {
												icVtables2[b] = icVtables[b];
												icTargets2[b] = icTargets[b];
											}
											icVtables[b] = dynKeyG;
											icKinds[b] = SwfAvm2Runtime.IC_DYN_SHAPE;
											icTargets[b] = foundDyn;
											var fdTag = obj.dynTags[foundDyn];
											vTags[tIdx] = fdTag;
											vNums[tIdx] = obj.dynNums[foundDyn];
											vObjs[tIdx] = fdTag == SwfAvm2Value.TAG_OBJ ? obj.dynObjs[foundDyn] : null;
											pc = next;
											continue;
										}
									}
									var vtId = cls != null ? cls.vtableId : -1;
									if (kindB == SwfAvm2Runtime.IC_UI_PROP && obj.uiPeer != null && obj.clip == null && !obj.hasMapProps && !obj.hasInstanceAccessors && obj.nameSlots == null) {
										var uiKeyG = gkG > 0 ? gkG : (0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | ((obj.uiPeer.kind : Int) & 0x1F));
										if (icVtables[b] == uiKeyG && icUnits[b] == shId && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, obj.uiPeer, icTargets[b], tIdx)) {
											pc = next;
											continue;
										}
									}
									if (kindB == SwfAvm2Runtime.IC_CLIP_PROP && obj.clip != null && icVtables[b] == vtId && icUnits[b] == shId && !obj.hasMapProps && !obj.hasInstanceAccessors && obj.nameSlots == null) {
										#if avm2_jit_stats vm.clipReadHits++; #end
										SwfAvm2DisplayOps.readClipPropToArena(vm, obj, icTargets[b], tIdx);
										pc = next;
										continue;
									}
									if (cls != null && !obj.isStaticContainer && obj.nameSlots == null
										&& !obj.hasInstanceGetter(propName) && !obj.hasDynProp(propName)) {
										var slotKeyG = gkG > 0 ? gkG : -(vtId + 2);
										if (icVtables[b] == slotKeyG && kindB == SwfAvm2Runtime.IC_SLOT) {
											var sid = icTargets[b];
											if (sid < obj.slotTags.length) {
												var stTag = obj.slotTags[sid];
												if (stTag != SwfAvm2Value.TAG_UNSET && (stTag != SwfAvm2Value.TAG_NULL || obj.clip == null || (icUnits[b] == 0 && !obj.clip.hasNamedDisplay(propName)))) {
													vTags[tIdx] = stTag;
													vNums[tIdx] = obj.slotNums[sid];
													vObjs[tIdx] = stTag == SwfAvm2Value.TAG_OBJ ? obj.slotObjs[sid] : null;
													pc = next;
													continue;
												}
											}
										} else {
											var st = cls.slotsByName.get(propName);
											if (st != null) {
												var sid = st.slotId;
												var blk = (vm.host != null && vm.host.isDynamicLibraryFallbackBlocked(propName)) ? 1 : 0;
												icVtables[b] = slotKeyG;
												icKinds[b] = SwfAvm2Runtime.IC_SLOT;
												icTargets[b] = sid;
												icUnits[b] = blk;
												icWatched[b] = (vm.host != null && vm.host.isWatchedSlotProperty(propName)) ? 1 : 0;
												if (sid < obj.slotTags.length) {
													var stTag = obj.slotTags[sid];
													if (stTag != SwfAvm2Value.TAG_UNSET && (stTag != SwfAvm2Value.TAG_NULL || obj.clip == null || (blk == 0 && !obj.clip.hasNamedDisplay(propName)))) {
														vTags[tIdx] = stTag;
														vNums[tIdx] = obj.slotNums[sid];
														vObjs[tIdx] = stTag == SwfAvm2Value.TAG_OBJ ? obj.slotObjs[sid] : null;
														pc = next;
														continue;
													}
												}
											}
										}
									}
									if (obj.uiPeer != null && obj.clip == null && !obj.isStaticContainer && !obj.hasMapProps && !obj.hasInstanceAccessors && obj.nameSlots == null && !obj.hasDynProp(propName)
										&& (cls == null || (!cls.slotsByName.exists(propName) && !cls.getters.exists(propName) && !cls.methods.exists(propName)))) {
										var upCode = SwfAvm2DisplayOps.classifyUiReadProp(obj.uiPeer, propName);
										if (upCode != 0 && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, obj.uiPeer, upCode, tIdx)) {
											icKinds[b] = SwfAvm2Runtime.IC_UI_PROP;
											icVtables[b] = gkG > 0 ? gkG : (0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | ((obj.uiPeer.kind : Int) & 0x1F));
											icUnits[b] = shId;
											icTargets[b] = upCode;
											pc = next;
											continue;
										}
									}
									if (obj.clip != null && !obj.isStaticContainer && !obj.hasMapProps && !obj.hasInstanceAccessors && obj.nameSlots == null && !obj.hasDynProp(propName)
										&& (cls == null || (!cls.slotsByName.exists(propName) && !cls.getters.exists(propName) && !cls.methods.exists(propName)))) {
										var cpCode = SwfAvm2DisplayOps.classifyClipReadProp(propName);
										if (cpCode != 0) {
											icKinds[b] = SwfAvm2Runtime.IC_CLIP_PROP;
											icVtables[b] = obj.clipGuardKey > 0 ? obj.clipGuardKey : vtId;
											icUnits[b] = shId;
											icTargets[b] = cpCode;
											SwfAvm2DisplayOps.readClipPropToArena(vm, obj, cpCode, tIdx);
											pc = next;
											continue;
										}
									}
								} else if (propName == "length") {
									if (Std.isOfType(rawTarget, String)) {
										vTags[tIdx] = SwfAvm2Value.TAG_INT;
										vNums[tIdx] = ((cast rawTarget : String).length : Float);
										vObjs[tIdx] = null;
										pc = next;
										continue;
									} else if (Std.isOfType(rawTarget, Array)) {
										vTags[tIdx] = SwfAvm2Value.TAG_INT;
										vNums[tIdx] = ((cast rawTarget : Array<Dynamic>).length : Float);
										vObjs[tIdx] = null;
										pc = next;
										continue;
									} else if (Std.isOfType(rawTarget, SwfAvm2Vector)) {
										vTags[tIdx] = SwfAvm2Value.TAG_INT;
										vNums[tIdx] = ((cast rawTarget : SwfAvm2Vector).getLength() : Float);
										vObjs[tIdx] = null;
										pc = next;
										continue;
									}
								} else if (Std.isOfType(rawTarget, SwfAvm2Record)) {
									var recT:SwfAvm2Record = cast rawTarget;
									if (recT.canUseShapeFastPath()) {
										var rShId = recT.shape.shapeId;
										if (rShId > 0) {
											if (icKinds[b] == SwfAvm2Runtime.IC_REC_SHAPE && icVtables[b] == rShId) {
												recT.readShapeSlotToArena(icTargets[b], vTags, vNums, vObjs, tIdx);
												pc = next;
												continue;
											}
											var rFound = recT.shape.getSlot(propName);
											if (rFound >= 0) {
												icKinds[b] = SwfAvm2Runtime.IC_REC_SHAPE;
												icVtables[b] = rShId;
												icTargets[b] = rFound;
												recT.readShapeSlotToArena(rFound, vTags, vNums, vObjs, tIdx);
												pc = next;
												continue;
											}
										}
									}
									var rGk = recT.geomKind;
									if (rGk != SwfAvm2Record.GEOM_NONE) {
										if (icKinds[b] == SwfAvm2Runtime.IC_RECORD_PROP && icVtables[b] == rGk) {
											vm.readRecordIcToArena(recT, icTargets[b], tIdx);
											pc = next;
											continue;
										}
										var rCode = SwfAvm2Runtime.classifyRecordReadProp(rGk, propName);
										if (rCode != 0) {
											icKinds[b] = SwfAvm2Runtime.IC_RECORD_PROP;
											icVtables[b] = rGk;
											icTargets[b] = rCode;
											vm.readRecordIcToArena(recT, rCode, tIdx);
											pc = next;
											continue;
										}
									}
									if (vm.tryReadRecordUnboxed(recT, propName, tIdx)) {
										pc = next;
										continue;
									}
								}
							}
							var target = vm.boxAt(tIdx);
							frame.sp = tIdx;
							syncGasOut(curPc);
							var val = vm.getPropertyWithPackages(target, propName, namePackages[a]);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							vm.writeBoxedAt(tIdx, val);
						} else {
							var nk = namePool[a];
							if (nk.match(RLate(_))) {
								var ltIdx = sp - 2;
								var lkIdx = sp - 1;
								if (ic != null && vTags[ltIdx] == SwfAvm2Value.TAG_OBJ && vTags[lkIdx] == SwfAvm2Value.TAG_OBJ) {
									var lkRaw:Dynamic = vObjs[lkIdx];
									var cachedKey:Dynamic = icCachedObjs[b];
									if (cachedKey != null && (lkRaw == cachedKey || (Std.isOfType(lkRaw, String) && (cast lkRaw : String) == (cast cachedKey : String)))) {
										var ltRaw:Dynamic = vObjs[ltIdx];
										var lkKind = icKinds[b];
										if (lkKind == SwfAvm2Runtime.IC_LATE_DYN_SHAPE && Std.isOfType(ltRaw, SwfAvm2Object)) {
											var objLD:SwfAvm2Object = cast ltRaw;
											var gkLD = objLD.icGuardKey > 0 ? objLD.icGuardKey : objLD.clipGuardKey;
											if (gkLD > 0 && icVtables[b] == gkLD) {
												var dSidLD = icTargets[b];
												var dTagLD = objLD.dynTags[dSidLD];
												vTags[ltIdx] = dTagLD;
												vNums[ltIdx] = objLD.dynNums[dSidLD];
												vObjs[ltIdx] = dTagLD == SwfAvm2Value.TAG_OBJ ? objLD.dynObjs[dSidLD] : null;
												sp -= 1;
												pc = next;
												continue;
											}
										} else if (lkKind == SwfAvm2Runtime.IC_LATE_SLOT && Std.isOfType(ltRaw, SwfAvm2Object)) {
											var objLS:SwfAvm2Object = cast ltRaw;
											var gkLS = objLS.icGuardKey > 0 ? objLS.icGuardKey : objLS.clipGuardKey;
											if (gkLS > 0 && icVtables[b] == gkLS) {
												var sidLS = icTargets[b];
												if (sidLS < objLS.slotTags.length) {
													var stLS = objLS.slotTags[sidLS];
													if (stLS != SwfAvm2Value.TAG_UNSET && (stLS != SwfAvm2Value.TAG_NULL || objLS.clip == null)) {
														vTags[ltIdx] = stLS;
														vNums[ltIdx] = objLS.slotNums[sidLS];
														vObjs[ltIdx] = stLS == SwfAvm2Value.TAG_OBJ ? objLS.slotObjs[sidLS] : null;
														sp -= 1;
														pc = next;
														continue;
													}
												}
											}
										} else if (lkKind == SwfAvm2Runtime.IC_LATE_REC_SHAPE && Std.isOfType(ltRaw, SwfAvm2Record)) {
											var recLR:SwfAvm2Record = cast ltRaw;
											if (recLR.canUseShapeFastPath() && recLR.shape.shapeId == icVtables[b]) {
												recLR.readShapeSlotToArena(icTargets[b], vTags, vNums, vObjs, ltIdx);
												sp -= 1;
												pc = next;
												continue;
											}
										}
									}
								}
								// A fixed Vector can throw before ordinary property lookup.
								syncGasOut(curPc);
								var handled = SwfAvm2ArenaOps.tryReadLate(vm, sp);
								reloadGasIn();
								if (handled) {
									sp -= 1;
									pc = next;
									continue;
								}
								if (ic != null && vTags[ltIdx] == SwfAvm2Value.TAG_OBJ && vTags[lkIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[lkIdx], String)) {
									var lKeyStr:String = cast vObjs[lkIdx];
									var ltRawP:Dynamic = vObjs[ltIdx];
									if (Std.isOfType(ltRawP, SwfAvm2Record)) {
										var recLP:SwfAvm2Record = cast ltRawP;
										if (recLP.canUseShapeFastPath() && recLP.shape.shapeId > 0) {
											var rFoundLP = recLP.shape.getSlot(lKeyStr);
											if (rFoundLP >= 0) {
												icKinds[b] = SwfAvm2Runtime.IC_LATE_REC_SHAPE;
												icVtables[b] = recLP.shape.shapeId;
												icTargets[b] = rFoundLP;
												icCachedObjs[b] = lKeyStr;
												recLP.readShapeSlotToArena(rFoundLP, vTags, vNums, vObjs, ltIdx);
												sp -= 1;
												pc = next;
												continue;
											}
										}
									} else if (Std.isOfType(ltRawP, SwfAvm2Object)) {
										var objLP:SwfAvm2Object = cast ltRawP;
										var gkLP = objLP.icGuardKey > 0 ? objLP.icGuardKey : objLP.clipGuardKey;
										if (gkLP > 0) {
											var clsLP = objLP.classInfo;
											if (objLP.shape.shapeId > 0 && (clsLP == null || (!clsLP.slotsByName.exists(lKeyStr) && !clsLP.getters.exists(lKeyStr)))) {
												var dFoundLP = objLP.shape.getSlot(lKeyStr);
												if (dFoundLP >= 0) {
													icKinds[b] = SwfAvm2Runtime.IC_LATE_DYN_SHAPE;
													icVtables[b] = gkLP;
													icTargets[b] = dFoundLP;
													icCachedObjs[b] = lKeyStr;
													var dfTagLP = objLP.dynTags[dFoundLP];
													vTags[ltIdx] = dfTagLP;
													vNums[ltIdx] = objLP.dynNums[dFoundLP];
													vObjs[ltIdx] = dfTagLP == SwfAvm2Value.TAG_OBJ ? objLP.dynObjs[dFoundLP] : null;
													sp -= 1;
													pc = next;
													continue;
												}
											}
											if (clsLP != null && !clsLP.getters.exists(lKeyStr) && !objLP.shape.has(lKeyStr)) {
												var stLP = clsLP.slotsByName.get(lKeyStr);
												if (stLP != null && stLP.slotId < objLP.slotTags.length) {
													var stTagLP = objLP.slotTags[stLP.slotId];
													if (stTagLP != SwfAvm2Value.TAG_UNSET && (stTagLP != SwfAvm2Value.TAG_NULL || objLP.clip == null)) {
														icKinds[b] = SwfAvm2Runtime.IC_LATE_SLOT;
														icVtables[b] = gkLP;
														icTargets[b] = stLP.slotId;
														icCachedObjs[b] = lKeyStr;
														vTags[ltIdx] = stTagLP;
														vNums[ltIdx] = objLP.slotNums[stLP.slotId];
														vObjs[ltIdx] = stTagLP == SwfAvm2Value.TAG_OBJ ? objLP.slotObjs[stLP.slotId] : null;
														sp -= 1;
														pc = next;
														continue;
													}
												}
											}
										}
									}
								}
							}
							var propName = vm.popRuntimeNameFromArena(sp, nk);
							sp = vm.runtimePopAdjustedSp;
							var tIdx = sp - 1;
							var target = vm.boxAt(tIdx);
							frame.sp = tIdx;
							syncGasOut(curPc);
							var val = vm.getPropertyWithPackages(target, propName, namePackages[a]);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							vm.writeBoxedAt(tIdx, val);
						}

					case Avm2Op.SET_PROP:
						// Zero-Boxing 1-Slot Inline Cache fast path for static property writes!
						if (nameStaticFlags[a] != 0) {
							var propName = nameLocals[a];
							var vIdx = sp - 1;
							var tIdx = sp - 2;
							if (vTags[tIdx] == SwfAvm2Value.TAG_OBJ) {
								var rawW:Dynamic = vObjs[tIdx];
								if (ic != null && Std.isOfType(rawW, SwfAvm2Object)) {
									var obj:SwfAvm2Object = cast rawW;
									var gkW = obj.icGuardKey > 0 ? obj.icGuardKey : obj.clipGuardKey;
									if (gkW > 0) {
										var kFastW = icKinds[b];
										if (kFastW == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == gkW || icVtables2[b] == gkW)) {
											obj.setDynSlotUnboxed(icVtables[b] == gkW ? icTargets[b] : icTargets2[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											sp -= 2;
											pc = next;
											continue;
										}
										if (kFastW == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE && (icVtables[b] == gkW || icVtables2[b] == gkW) && (vm.host == null || (obj.clip != vm.host.library && !vm.host.isWatchedSlotProperty(propName)))) {
											#if avm2_jit_stats vm.clipDynamicWriteHits++; #end
											obj.setDynSlotUnboxed(icVtables[b] == gkW ? icTargets[b] : icTargets2[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											sp -= 2;
											pc = next;
											continue;
										}
										if (kFastW == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[b] == gkW && SwfAvm2DisplayOps.tryWriteClipPropFromArena(vm, obj, icTargets[b], vIdx)) {
											#if avm2_jit_stats vm.clipWriteHits++; #end
											if (vm.host != null && obj.clip == vm.host.library)
												vm.host.propertySet(obj, propName, vm.boxAt(vIdx));
											sp -= 2;
											pc = next;
											continue;
										}
										if (kFastW == SwfAvm2Runtime.IC_SLOT && icVtables[b] == gkW) {
											var sidFW = icTargets[b];
											obj.setSlotUnboxed(sidFW, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											if (vm.host != null && (icWatched[b] != 0 || obj.clip == vm.host.library))
												vm.host.propertySet(obj, propName, obj.getSlot(sidFW));
											sp -= 2;
											pc = next;
											continue;
										}
										if (kFastW == SwfAvm2Runtime.IC_UI_PROP && icVtables[b] == gkW && obj.uiPeer != null && SwfAvm2DisplayOps.tryWriteUiPropFromArena(vm, obj.uiPeer, icTargets[b], vIdx)) {
											sp -= 2;
											pc = next;
											continue;
										}
									}
									var cls = obj.classInfo;
									if (cls != null && !obj.isStaticContainer && (!obj.hasInstanceAccessors || !obj.setters.exists(propName))) {
										var slotKeyW = gkW > 0 ? gkW : -(cls.vtableId + 2);
										if (icVtables[b] == slotKeyW && icKinds[b] == SwfAvm2Runtime.IC_SLOT) {
											var sid = icTargets[b];
											obj.setSlotUnboxed(sid, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											if (vm.host != null && (icWatched[b] != 0 || obj.clip == vm.host.library))
												vm.host.propertySet(obj, propName, obj.getSlot(sid));
											sp -= 2;
											pc = next;
											continue;
										}
										var st = !cls.setters.exists(propName) ? cls.slotsByName.get(propName) : null;
										if (st != null) {
											var sid = st.slotId;
											var watched = (vm.host != null && vm.host.isWatchedSlotProperty(propName)) ? 1 : 0;
											icVtables[b] = slotKeyW;
											icKinds[b] = SwfAvm2Runtime.IC_SLOT;
											icTargets[b] = sid;
											icWatched[b] = watched;
											obj.setSlotUnboxed(sid, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											if (vm.host != null && (watched != 0 || obj.clip == vm.host.library))
												vm.host.propertySet(obj, propName, obj.getSlot(sid));
											sp -= 2;
											pc = next;
											continue;
										}
									}
									var shIdW = obj.shape.shapeId;
									var dynKeyW = gkW > 0 ? gkW : shIdW;
									if (obj.clip == null && shIdW > 0 && icKinds[b] == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == dynKeyW || icVtables2[b] == dynKeyW)
										&& !obj.hasInstanceAccessors && obj.nameSlots == null && (vm.host == null || obj.clip != vm.host.library)) {
										obj.setDynSlotUnboxed(icVtables[b] == dynKeyW ? icTargets[b] : icTargets2[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
										sp -= 2;
										pc = next;
										continue;
									}
									var vtIdW = cls != null ? cls.vtableId : -1;
									if (obj.clip != null && shIdW > 0 && !obj.hasMapProps && !obj.hasInstanceAccessors
										&& obj.nameSlots == null && !obj.isStaticContainer && !obj.disposed
										&& icKinds[b] != SwfAvm2Runtime.IC_CLIP_PROP
										&& (vm.host == null || (vm.hostIsFiltered
											&& obj.clip != vm.host.library && !vm.host.isWatchedSlotProperty(propName)))) {
										var ckW = obj.clipGuardKey;
										var slot = clipDynamicWriteSlot(obj, propName);
										if (slot >= 0) {
											if (ckW > 0) {
												if (icKinds[b] == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE && icVtables[b] > 0 && icVtables[b] != ckW) {
													icVtables2[b] = icVtables[b];
													icTargets2[b] = icTargets[b];
												}
												icKinds[b] = SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE;
												icVtables[b] = ckW;
												icTargets[b] = slot;
											}
											obj.setDynSlotUnboxed(slot, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											sp -= 2;
											pc = next;
											continue;
										}
									}
									if (icKinds[b] == SwfAvm2Runtime.IC_UI_PROP && obj.uiPeer != null && obj.clip == null && !obj.hasInstanceAccessors && obj.nameSlots == null) {
										var uiKeyW = gkW > 0 ? gkW : (0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | ((obj.uiPeer.kind : Int) & 0x1F));
										if (icVtables[b] == uiKeyW && SwfAvm2DisplayOps.tryWriteUiPropFromArena(vm, obj.uiPeer, icTargets[b], vIdx)) {
											sp -= 2;
											pc = next;
											continue;
										}
									}
									if (obj.uiPeer != null && obj.clip == null && !obj.isStaticContainer && !obj.hasInstanceAccessors && obj.nameSlots == null
										&& (cls == null || (!cls.setters.exists(propName) && !cls.slotsByName.exists(propName)))) {
										var upW = SwfAvm2DisplayOps.classifyUiWriteProp(obj.uiPeer, propName);
										if (upW != 0 && SwfAvm2DisplayOps.tryWriteUiPropFromArena(vm, obj.uiPeer, upW, vIdx)) {
											icKinds[b] = SwfAvm2Runtime.IC_UI_PROP;
											icVtables[b] = gkW > 0 ? gkW : (0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | ((obj.uiPeer.kind : Int) & 0x1F));
											icTargets[b] = upW;
											sp -= 2;
											pc = next;
											continue;
										}
									}
								if (icKinds[b] == SwfAvm2Runtime.IC_CLIP_PROP && obj.clip != null && icVtables[b] == vtIdW && !obj.hasInstanceAccessors && obj.nameSlots == null) {
									if (SwfAvm2DisplayOps.tryWriteClipPropFromArena(vm, obj, icTargets[b], vIdx)) {
										#if avm2_jit_stats vm.clipWriteHits++; #end
										if (vm.host != null && obj.clip == vm.host.library)
											vm.host.propertySet(obj, propName, vm.boxAt(vIdx));
										sp -= 2;
										pc = next;
										continue;
									}
								}
								if (obj.clip != null && !obj.isStaticContainer && !obj.hasInstanceAccessors && obj.nameSlots == null
									&& (cls == null || (obj.isStaticContainer ? (!cls.staticSetters.exists(propName) && !cls.staticSlotsByName.exists(propName)) : (!cls.setters.exists(propName) && !cls.slotsByName.exists(propName))))) {
									var cpW = SwfAvm2DisplayOps.classifyClipWriteProp(propName);
									if (cpW != 0 && SwfAvm2DisplayOps.tryWriteClipPropFromArena(vm, obj, cpW, vIdx)) {
										icKinds[b] = SwfAvm2Runtime.IC_CLIP_PROP;
										icVtables[b] = obj.clipGuardKey > 0 ? obj.clipGuardKey : vtIdW;
										icTargets[b] = cpW;
										if (vm.host != null && obj.clip == vm.host.library)
											vm.host.propertySet(obj, propName, vm.boxAt(vIdx));
										sp -= 2;
										pc = next;
										continue;
									}
								}
								if ((obj.uiPeer == null || (obj.clip != null && (obj.uiPeer.kind == PK_CONTAINER || obj.uiPeer.kind == PK_DISPLAY || obj.uiPeer.kind == PK_DISPATCHER) && !obj.uiPeer.hasProperty(propName)))
									&& obj.isDynamicObject() && !obj.hasInstanceAccessors && obj.nameSlots == null && !obj.disposed
									&& (obj.clip == null || (!obj.isStaticContainer && SwfAvm2DisplayOps.classifyClipWriteProp(propName) == 0 && propName != "blendMode" && propName != "filters" && (cls == null || (!cls.getters.exists(propName) && !cls.methods.exists(propName)))))
									&& (cls == null || (obj.isStaticContainer ? (!cls.staticSetters.exists(propName) && !cls.staticSlotsByName.exists(propName)) : (!cls.setters.exists(propName) && !cls.slotsByName.exists(propName))))
									&& (vm.host == null || ((obj.clip == null || vm.hostIsFiltered) && obj.clip != vm.host.library && !vm.host.isWatchedSlotProperty(propName)))) {
									var dSlotW = obj.setDynPropUnboxed(propName, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
									if (dSlotW >= 0 && obj.shape.shapeId > 0) {
										if (obj.clip != null) {
											var newCkW = obj.clipGuardKey;
											if (newCkW > 0) {
												if (icKinds[b] == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE && icVtables[b] > 0 && icVtables[b] != newCkW) {
													icVtables2[b] = icVtables[b];
													icTargets2[b] = icTargets[b];
												}
												icVtables[b] = newCkW;
												icKinds[b] = SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE;
												icTargets[b] = dSlotW;
											}
										} else {
											var newGkW = obj.icGuardKey > 0 ? obj.icGuardKey : obj.shape.shapeId;
											if (icKinds[b] == SwfAvm2Runtime.IC_DYN_SHAPE && icVtables[b] > 0 && icVtables[b] != newGkW) {
												icVtables2[b] = icVtables[b];
												icTargets2[b] = icTargets[b];
											}
											icVtables[b] = newGkW;
											icKinds[b] = SwfAvm2Runtime.IC_DYN_SHAPE;
											icTargets[b] = dSlotW;
										}
									}
									sp -= 2;
									pc = next;
									continue;
									}
								} else if (Std.isOfType(rawW, SwfAvm2Record)) {
									var recW:SwfAvm2Record = cast rawW;
									if (recW.canUseShapeFastPath()) {
										var rShW = recW.shape.shapeId;
										if (ic != null && rShW > 0 && icKinds[b] == SwfAvm2Runtime.IC_REC_SHAPE && icVtables[b] == rShW) {
											if (vTags[vIdx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
											recW.dirtyGen = ++vm.dirtyCounter;
											recW.setShapeSlotUnboxed(icTargets[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											sp -= 2;
											pc = next;
											continue;
										}
										if (vTags[vIdx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
										recW.dirtyGen = ++vm.dirtyCounter;
										var rSlotW = recW.setShapePropUnboxed(propName, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
										if (ic != null && rSlotW >= 0 && recW.shape.shapeId > 0) {
											icKinds[b] = SwfAvm2Runtime.IC_REC_SHAPE;
											icVtables[b] = recW.shape.shapeId;
											icTargets[b] = rSlotW;
										}
										sp -= 2;
										pc = next;
										continue;
									}
									var rGkW = recW.geomKind;
									if (rGkW != SwfAvm2Record.GEOM_NONE) {
										if (ic != null && icKinds[b] == SwfAvm2Runtime.IC_RECORD_PROP && icVtables[b] == rGkW) {
											vm.writeRecordIcScalar(recW, icTargets[b], vm.numAt(vIdx));
											sp -= 2;
											pc = next;
											continue;
										}
										var rwCode = SwfAvm2Runtime.classifyRecordWriteProp(rGkW, propName);
										if (rwCode != 0) {
											if (ic != null) {
												icKinds[b] = SwfAvm2Runtime.IC_RECORD_PROP;
												icVtables[b] = rGkW;
												icTargets[b] = rwCode;
											}
											vm.writeRecordIcScalar(recW, rwCode, vm.numAt(vIdx));
											sp -= 2;
											pc = next;
											continue;
										}
									}
									if (vm.tryWriteRecordUnboxed(recW, propName, vIdx)) {
										sp -= 2;
										pc = next;
										continue;
									}
								}
							}
							var boxedVal = vm.boxAt(vIdx);
							var boxedTarget = vm.boxAt(tIdx);
							sp -= 2;
							frame.sp = sp;
							syncGasOut(curPc);
							vm.setProperty(boxedTarget, propName, boxedVal);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
						} else {
							var nk = namePool[a];
							var vIdx = sp - 1;
							if (nk.match(RLate(_))) {
								var ltIdxW = sp - 3;
								var lkIdxW = sp - 2;
								if (ic != null && vTags[ltIdxW] == SwfAvm2Value.TAG_OBJ && vTags[lkIdxW] == SwfAvm2Value.TAG_OBJ) {
									var lkRawW:Dynamic = vObjs[lkIdxW];
									var cachedKeyW:Dynamic = icCachedObjs[b];
									if (cachedKeyW != null && (lkRawW == cachedKeyW || (Std.isOfType(lkRawW, String) && (cast lkRawW : String) == (cast cachedKeyW : String)))) {
										var ltRawW:Dynamic = vObjs[ltIdxW];
										var lkKindW = icKinds[b];
										if (lkKindW == SwfAvm2Runtime.IC_LATE_DYN_SHAPE && Std.isOfType(ltRawW, SwfAvm2Object)) {
											var objLDW:SwfAvm2Object = cast ltRawW;
											var gkLDW = objLDW.icGuardKey > 0 ? objLDW.icGuardKey : objLDW.clipGuardKey;
											if (gkLDW > 0 && icVtables[b] == gkLDW && (vm.host == null || objLDW.clip != vm.host.library)) {
												objLDW.setDynSlotUnboxed(icTargets[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
												sp -= 3;
												pc = next;
												continue;
											}
										} else if (lkKindW == SwfAvm2Runtime.IC_LATE_SLOT && Std.isOfType(ltRawW, SwfAvm2Object)) {
											var objLSW:SwfAvm2Object = cast ltRawW;
											var gkLSW = objLSW.icGuardKey > 0 ? objLSW.icGuardKey : objLSW.clipGuardKey;
											if (gkLSW > 0 && icVtables[b] == gkLSW && icWatched[b] == 0 && (vm.host == null || objLSW.clip != vm.host.library)) {
												objLSW.setSlotUnboxed(icTargets[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
												sp -= 3;
												pc = next;
												continue;
											}
										} else if (lkKindW == SwfAvm2Runtime.IC_LATE_REC_SHAPE && Std.isOfType(ltRawW, SwfAvm2Record)) {
											var recLRW:SwfAvm2Record = cast ltRawW;
											if (recLRW.canUseShapeFastPath() && recLRW.shape.shapeId == icVtables[b]) {
												if (vTags[vIdx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
												recLRW.dirtyGen = ++vm.dirtyCounter;
												recLRW.setShapeSlotUnboxed(icTargets[b], vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
												sp -= 3;
												pc = next;
												continue;
											}
										}
									}
								}
								syncGasOut(curPc);
								var handled = SwfAvm2ArenaOps.tryWriteLate(vm, sp);
								reloadGasIn();
								if (handled) {
									sp -= 3;
									pc = next;
									continue;
								}
								if (ic != null && vTags[ltIdxW] == SwfAvm2Value.TAG_OBJ && vTags[lkIdxW] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[lkIdxW], String)) {
									var lKeyStrW:String = cast vObjs[lkIdxW];
									var ltRawPW:Dynamic = vObjs[ltIdxW];
									if (Std.isOfType(ltRawPW, SwfAvm2Record)) {
										var recLPW:SwfAvm2Record = cast ltRawPW;
										if (recLPW.canUseShapeFastPath()) {
											if (vTags[vIdx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
											recLPW.dirtyGen = ++vm.dirtyCounter;
											var rSlotLW = recLPW.setShapePropUnboxed(lKeyStrW, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
											if (rSlotLW >= 0 && recLPW.shape.shapeId > 0) {
												icKinds[b] = SwfAvm2Runtime.IC_LATE_REC_SHAPE;
												icVtables[b] = recLPW.shape.shapeId;
												icTargets[b] = rSlotLW;
												icCachedObjs[b] = lKeyStrW;
											}
											sp -= 3;
											pc = next;
											continue;
										}
									} else if (Std.isOfType(ltRawPW, SwfAvm2Object)) {
										var objLPW:SwfAvm2Object = cast ltRawPW;
										var gkLPW = objLPW.icGuardKey > 0 ? objLPW.icGuardKey : objLPW.clipGuardKey;
										if (gkLPW > 0 && (vm.host == null || ((objLPW.clip == null || vm.hostIsFiltered) && objLPW.clip != vm.host.library && !vm.host.isWatchedSlotProperty(lKeyStrW)))) {
											var clsLPW = objLPW.classInfo;
											if (clsLPW != null && !clsLPW.setters.exists(lKeyStrW)) {
												var stLPW = clsLPW.slotsByName.get(lKeyStrW);
												if (stLPW != null) {
													objLPW.setSlotUnboxed(stLPW.slotId, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
													icKinds[b] = SwfAvm2Runtime.IC_LATE_SLOT;
													icVtables[b] = gkLPW;
													icTargets[b] = stLPW.slotId;
													icWatched[b] = 0;
													icCachedObjs[b] = lKeyStrW;
													sp -= 3;
													pc = next;
													continue;
												}
											}
											if ((objLPW.uiPeer == null || (objLPW.clip != null && (objLPW.uiPeer.kind == PK_CONTAINER || objLPW.uiPeer.kind == PK_DISPLAY || objLPW.uiPeer.kind == PK_DISPATCHER) && !objLPW.uiPeer.hasProperty(lKeyStrW)))
												&& objLPW.isDynamicObject()
												&& (clsLPW == null || (!clsLPW.setters.exists(lKeyStrW) && !clsLPW.slotsByName.exists(lKeyStrW) && !clsLPW.getters.exists(lKeyStrW) && !clsLPW.methods.exists(lKeyStrW)))
												&& (objLPW.clip == null || (SwfAvm2DisplayOps.classifyClipWriteProp(lKeyStrW) == 0 && lKeyStrW != "blendMode" && lKeyStrW != "filters"))) {
												var dSlotLW = objLPW.setDynPropUnboxed(lKeyStrW, vTags[vIdx], vNums[vIdx], vObjs[vIdx]);
												var newGkLW = objLPW.icGuardKey > 0 ? objLPW.icGuardKey : objLPW.clipGuardKey;
												if (dSlotLW >= 0 && newGkLW > 0) {
													icKinds[b] = SwfAvm2Runtime.IC_LATE_DYN_SHAPE;
													icVtables[b] = newGkLW;
													icTargets[b] = dSlotLW;
													icCachedObjs[b] = lKeyStrW;
												}
												sp -= 3;
												pc = next;
												continue;
											}
										}
									}
								}
							}
							var boxedVal = vm.boxAt(vIdx);
							var propName = vm.popRuntimeNameFromArena(vIdx, nk);
							var afterKeySp = vm.runtimePopAdjustedSp;
							var boxedTarget = vm.boxAt(afterKeySp - 1);
							sp = afterKeySp - 1;
							frame.sp = sp;
							syncGasOut(curPc);
							vm.setProperty(boxedTarget, propName, boxedVal);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
						}

					case Avm2Op.CALL_PROP:
						// a = nameIdx, b = nargs, c = pushResult(bit0) | isLex(bit1) | (icSlot << 2)
						var pushRes = (c & 1) != 0;
						var isLex = (c & 2) != 0;
						var icSlot = c >>> 2;

						if (nameStaticFlags[a] != 0) {
							var propName = nameLocals[a];
							var argBase = sp - b;
							var recvIdx = argBase - 1;

							// ZERO-BOXING 4-Way Polymorphic VTable Method IC + UI Peer + Geometry Direct Fast Path!
							if (b == 1 && ic != null && icKinds[icSlot] == SwfAvm2Runtime.IC_CLASS_CAST && icUnits[icSlot] == vm.globalGen) {
								var cCode = icTargets[icSlot];
								if (cCode != 0 && vTags[recvIdx] == SwfAvm2Value.TAG_OBJ
									&& (vObjs[recvIdx] == icCachedObjs[icSlot]
										|| (Std.isOfType(vObjs[recvIdx], PropertyRef) && (cast vObjs[recvIdx] : PropertyRef).holder == vm.global))
									&& icVtables[icSlot] == vm.global.shape.shapeId && !vm.global.hasMapProps) {
									if (cCode == 1) {
										var iv = vTags[argBase] == SwfAvm2Value.TAG_INT ? Std.int(vNums[argBase]) : vm.intAt(argBase);
										if (pushRes) { vTags[recvIdx] = SwfAvm2Value.TAG_INT; vNums[recvIdx] = iv; vObjs[recvIdx] = null; }
									} else if (cCode == 2) {
										var fv = (vTags[argBase] == SwfAvm2Value.TAG_FLOAT || vTags[argBase] == SwfAvm2Value.TAG_INT) ? vNums[argBase] : vm.numAt(argBase);
										if (pushRes) { vTags[recvIdx] = SwfAvm2Value.TAG_FLOAT; vNums[recvIdx] = fv; vObjs[recvIdx] = null; }
									} else if (cCode == 3) {
										var uv = vTags[argBase] == SwfAvm2Value.TAG_INT ? Std.int(vNums[argBase]) : vm.intAt(argBase);
										if (pushRes) { vTags[recvIdx] = SwfAvm2Value.TAG_FLOAT; vNums[recvIdx] = uv < 0 ? (uv : Float) + 4294967296.0 : (uv : Float); vObjs[recvIdx] = null; }
									} else {
										var bv = vTags[argBase] == SwfAvm2Value.TAG_BOOL ? (vNums[argBase] != 0.0) : vm.boolAt(argBase);
										if (pushRes) { vTags[recvIdx] = SwfAvm2Value.TAG_BOOL; vNums[recvIdx] = bv ? 1.0 : 0.0; vObjs[recvIdx] = null; }
									}
									sp = pushRes ? recvIdx + 1 : recvIdx;
									pc = next;
									continue;
								} else if (isLex && cCode == 0 && vm.scopeTop == frame.scopeBase + 1 && vm.sWith[frame.scopeBase] == 0 && frame.outerScopes.length == 0) {
									var castCls:SwfAvm2Class = cast icCachedObjs[icSlot];
									frame.sp = sp;
									if (vm.tryExecClassCastFromArena(castCls, argBase, recvIdx, pushRes)) {
										vTags = vm.vTags;
										vNums = vm.vNums;
										vObjs = vm.vObjs;
										sp = pushRes ? recvIdx + 1 : recvIdx;
										pc = next;
										continue;
									}
								}
							}
							if (b == 1 && vTags[recvIdx] == SwfAvm2Value.TAG_OBJ
								&& (propName == "int" || propName == "Number" || propName == "uint" || propName == "Boolean")) {
								var refCastObj:Dynamic = vObjs[recvIdx];
								if (vm.tryGlobalCast(refCastObj, propName, recvIdx, pushRes)) {
									if (ic != null && !vm.global.hasMapProps) {
										icKinds[icSlot] = SwfAvm2Runtime.IC_CLASS_CAST;
										icUnits[icSlot] = vm.globalGen;
										icVtables[icSlot] = vm.global.shape.shapeId;
										icTargets[icSlot] = propName == "int" ? 1 : (propName == "Number" ? 2 : (propName == "uint" ? 3 : 4));
										icCachedObjs[icSlot] = refCastObj;
									}
									sp = pushRes ? recvIdx + 1 : recvIdx;
									pc = next;
									continue;
								}
							}
							if (vTags[recvIdx] == SwfAvm2Value.TAG_OBJ) {
								var recvRaw:Dynamic = vObjs[recvIdx];
								if (ic != null && Std.isOfType(recvRaw, SwfAvm2Object)
									&& (!isLex || ((cast recvRaw : SwfAvm2Object) != vm.global
										&& (cast recvRaw : SwfAvm2Object).nameSlots == null
										&& !(cast recvRaw : SwfAvm2Object).hasInstanceAccessors))) {
									var obj:SwfAvm2Object = cast recvRaw;
									var gkC = obj.icGuardKey > 0 ? obj.icGuardKey : obj.clipGuardKey;
									var kFastC = icKinds[icSlot];
									if (gkC > 0) {
										if (kFastC == SwfAvm2Runtime.IC_METHOD) {
											var hitUnit = -1;
											var hitTarget = -1;
											var hitBody:Null<Avm2DecodedBody> = null;
											#if hl
											var hitSljit:Null<HlBytes> = null;
											var hitJid = -1;
											#end
											if (icVtables[icSlot] == gkC) {
												hitUnit = icUnits[icSlot]; hitTarget = icTargets[icSlot]; hitBody = icBodies1[icSlot];
												#if hl hitSljit = icSljit1[icSlot]; hitJid = icJid1[icSlot]; #end
											} else if (icVtables2[icSlot] == gkC) {
												hitUnit = icUnits2[icSlot]; hitTarget = icTargets2[icSlot]; hitBody = icBodies2[icSlot];
												#if hl hitSljit = icSljit2[icSlot]; hitJid = icJid2[icSlot]; #end
											} else if (icVtables3[icSlot] == gkC) {
												hitUnit = icUnits3[icSlot]; hitTarget = icTargets3[icSlot]; hitBody = icBodies3[icSlot];
												#if hl hitSljit = icSljit3[icSlot]; hitJid = icJid3[icSlot]; #end
											} else if (icVtables4[icSlot] == gkC) {
												hitUnit = icUnits4[icSlot]; hitTarget = icTargets4[icSlot]; hitBody = icBodies4[icSlot];
												#if hl hitSljit = icSljit4[icSlot]; hitJid = icJid4[icSlot]; #end
											}
											if (hitTarget >= 0) {
												#if hl
												if (hitSljit != null && obj.icGuardKey > 0 && vm.jitEnabled && vm.jitCallDepth == 0) {
													var hdrP = obj.jitHdr != null ? obj.jitHdr : obj.ensureJitHeader();
													vm.jitVmState.setI32(0, gas);
													var picFlags = (pushRes ? 1 : 0) | ((frameDepth & 0xFF) << 8);
													var rc = SwfSljitNative.rawInvokePicFast(
														hitSljit, hitJid, obj, hdrP, vm.jitVmState,
														vm.vTagsBytes, vm.vNumsBytes, vm.vObjsNative,
														argBase, -1, recvIdx, picFlags
													);
													if (rc >= 0) {
														#if avm2_jit_stats vm.jitPicEntries++; #end
														gas = vm.jitVmState.getI32(0);
														if (rc != 0) {
															if ((rc & 4) != 0) {
																hdrP.setI32(4, 0);
																obj.dirtyGen = ++vm.dirtyCounter;
															}
															if ((rc & 2) != 0) {
																vm.refMutatedSinceGc = true;
																++vm.dirtyCounter;
															}
															if ((rc & 0x100) != 0) {
																syncGasOut(curPc);
																vm.raiseJitTrap(rc & 0xFF, frameDepth);
															}
														}
														sp = pushRes ? recvIdx + 1 : recvIdx;
														pc = next;
														continue;
													}
												}
												#end
												frame.sp = sp;
												syncGasOut(curPc);
												vm.executeArenaMethod(obj, hitUnit, hitTarget, argBase, b, null, obj.classInfo, true, hitBody);
												reloadGasIn();
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												sp = recvIdx;
												if (pushRes) {
													vTags[sp] = vm.retTag;
													vNums[sp] = vm.retNum;
													vObjs[sp] = vm.retObj;
													sp++;
												}
												pc = next;
												continue;
											}
										} else if (kFastC == SwfAvm2Runtime.IC_CLIP_CALL && icVtables[icSlot] == gkC) {
											frame.sp = sp;
											#if avm2_jit_stats vm.clipCallHits++; #end
											SwfAvm2DisplayOps.execClipNativeCallFromArena(vm, obj, icTargets[icSlot], argBase, b, recvIdx, pushRes);
											vTags = vm.vTags;
											vNums = vm.vNums;
											vObjs = vm.vObjs;
											sp = pushRes ? recvIdx + 1 : recvIdx;
											pc = next;
											continue;
										} else if (kFastC == SwfAvm2Runtime.IC_UI_CALL && icVtables[icSlot] == gkC && obj.uiPeer != null) {
											var uCodeFast = icTargets[icSlot];
											if (uCodeFast == SwfAvm2DisplayOps.UCALL_DISPATCH_EVENT && b >= 1 && vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[argBase], SwfAvm2Record)) {
												var evRecFast:SwfAvm2Record = cast vObjs[argBase];
												if (evRecFast.isEventRecord) {
													frame.sp = sp;
													syncGasOut(curPc);
													var evOkF = obj.uiPeer.dispatchDirectEventRecord(evRecFast);
													reloadGasIn();
													vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
													if (pushRes) {
														vTags[recvIdx] = SwfAvm2Value.TAG_BOOL; vNums[recvIdx] = evOkF ? 1.0 : 0.0; vObjs[recvIdx] = null;
														sp = recvIdx + 1;
													} else {
														sp = recvIdx;
													}
													pc = next;
													continue;
												}
											}
											if (uCodeFast == SwfAvm2DisplayOps.UCALL_LOCAL_TO_GLOBAL && b >= 1) {
												if (pushRes) {
													var ptF:Null<SwfAvm2Record> = (vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[argBase], SwfAvm2Record)) ? cast vObjs[argBase] : null;
													var outPtF = obj.uiPeer.localToGlobalFast(ptF, true);
													vTags[recvIdx] = SwfAvm2Value.TAG_OBJ; vNums[recvIdx] = 0.0; vObjs[recvIdx] = outPtF;
													sp = recvIdx + 1;
												} else {
													sp = recvIdx;
												}
												pc = next;
												continue;
											}
											frame.sp = sp;
											syncGasOut(curPc);
											var uiOkFast = SwfAvm2DisplayOps.tryExecUiCallFromArena(vm, obj.uiPeer, uCodeFast, argBase, b, recvIdx, pushRes);
											reloadGasIn();
											if (uiOkFast) {
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												sp = pushRes ? recvIdx + 1 : recvIdx;
												pc = next;
												continue;
											}
										}
									}
									var cls = obj.classInfo;
									if (cls != null && !obj.isStaticContainer && !obj.hasDynProp(propName)) {
										var mKey = gkC > 0 ? gkC : -(cls.vtableId + 2);
										if (kFastC == SwfAvm2Runtime.IC_METHOD && gkC <= 0 && !obj.hasInstanceAccessors) {
											var hitUnit2 = -1;
											var hitTarget2 = -1;
											var hitBody2:Null<Avm2DecodedBody> = null;
											if (icVtables[icSlot] == mKey) { hitUnit2 = icUnits[icSlot]; hitTarget2 = icTargets[icSlot]; hitBody2 = icBodies1[icSlot]; }
											else if (icVtables2[icSlot] == mKey) { hitUnit2 = icUnits2[icSlot]; hitTarget2 = icTargets2[icSlot]; hitBody2 = icBodies2[icSlot]; }
											else if (icVtables3[icSlot] == mKey) { hitUnit2 = icUnits3[icSlot]; hitTarget2 = icTargets3[icSlot]; hitBody2 = icBodies3[icSlot]; }
											else if (icVtables4[icSlot] == mKey) { hitUnit2 = icUnits4[icSlot]; hitTarget2 = icTargets4[icSlot]; hitBody2 = icBodies4[icSlot]; }
											if (hitTarget2 >= 0) {
												frame.sp = sp;
												syncGasOut(curPc);
												vm.executeArenaMethod(obj, hitUnit2, hitTarget2, argBase, b, null, cls, true, hitBody2);
												reloadGasIn();
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												sp = recvIdx;
												if (pushRes) {
													vTags[sp] = vm.retTag;
													vNums[sp] = vm.retNum;
													vObjs[sp] = vm.retObj;
													sp++;
												}
												pc = next;
												continue;
											}
										}
										var mt = (!obj.hasInstanceAccessors && !cls.slotsByName.exists(propName) && !cls.getters.exists(propName)
											&& !(obj.clip != null && obj.isDeferredHostMethod(propName))) ? cls.methods.get(propName) : null;
										if (mt != null) {
											var mBody = vm.module.getDecodedBody(mt.unitIndex, mt.methodIndex);
											#if hl
											var sljitH = vm.resolveDirectSljitForPic(obj, cls, mt.unitIndex, mt.methodIndex, b, frameDepth);
											var sljitJ = vm._picResolvedJid;
											#end
											if (icKinds[icSlot] == SwfAvm2Runtime.IC_METHOD && icVtables[icSlot] != 0) {
												icVtables4[icSlot] = icVtables3[icSlot];
												icUnits4[icSlot] = icUnits3[icSlot];
												icTargets4[icSlot] = icTargets3[icSlot];
												icBodies4[icSlot] = icBodies3[icSlot];
												icVtables3[icSlot] = icVtables2[icSlot];
												icUnits3[icSlot] = icUnits2[icSlot];
												icTargets3[icSlot] = icTargets2[icSlot];
												icBodies3[icSlot] = icBodies2[icSlot];
												icVtables2[icSlot] = icVtables[icSlot];
												icUnits2[icSlot] = icUnits[icSlot];
												icTargets2[icSlot] = icTargets[icSlot];
												icBodies2[icSlot] = icBodies1[icSlot];
												#if hl
												icSljit4[icSlot] = icSljit3[icSlot]; icJid4[icSlot] = icJid3[icSlot];
												icSljit3[icSlot] = icSljit2[icSlot]; icJid3[icSlot] = icJid2[icSlot];
												icSljit2[icSlot] = icSljit1[icSlot]; icJid2[icSlot] = icJid1[icSlot];
												#end
											} else {
												icVtables2[icSlot] = 0;
												icVtables3[icSlot] = 0;
												icVtables4[icSlot] = 0;
												icBodies2[icSlot] = null;
												icBodies3[icSlot] = null;
												icBodies4[icSlot] = null;
												#if hl
												icSljit2[icSlot] = null; icJid2[icSlot] = -1;
												icSljit3[icSlot] = null; icJid3[icSlot] = -1;
												icSljit4[icSlot] = null; icJid4[icSlot] = -1;
												#end
											}
											icVtables[icSlot] = mKey;
											icKinds[icSlot] = SwfAvm2Runtime.IC_METHOD;
											icUnits[icSlot] = mt.unitIndex;
											icTargets[icSlot] = mt.methodIndex;
											icBodies1[icSlot] = mBody;
											#if hl
											icSljit1[icSlot] = sljitH;
											icJid1[icSlot] = sljitJ;
											#end
											frame.sp = sp;
											syncGasOut(curPc);
											vm.executeArenaMethod(obj, mt.unitIndex, mt.methodIndex, argBase, b, null, cls, true, mBody);
											reloadGasIn();
											vTags = vm.vTags;
											vNums = vm.vNums;
											vObjs = vm.vObjs;
											sp = recvIdx;
											if (pushRes) {
												vTags[sp] = vm.retTag;
												vNums[sp] = vm.retNum;
												vObjs[sp] = vm.retObj;
												sp++;
											}
											pc = next;
											continue;
										}
									}
									if (obj.uiPeer != null && obj.clip == null && !obj.isStaticContainer && !obj.hasMapProps && !obj.hasInstanceAccessors && obj.nameSlots == null) {
										var uiKeyC = gkC > 0 ? gkC : (0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | ((obj.uiPeer.kind : Int) & 0x1F));
										var shU = obj.shape.shapeId;
										if (icKinds[icSlot] == SwfAvm2Runtime.IC_UI_CALL && icVtables[icSlot] == uiKeyC && icUnits[icSlot] == shU) {
											frame.sp = sp;
											syncGasOut(curPc);
											var okUi1 = SwfAvm2DisplayOps.tryExecUiCallFromArena(vm, obj.uiPeer, icTargets[icSlot], argBase, b, recvIdx, pushRes);
											reloadGasIn();
											if (okUi1) {
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												sp = pushRes ? recvIdx + 1 : recvIdx;
												pc = next;
												continue;
											}
										}
										if (!obj.hasDynProp(propName)
											&& (cls == null || (!cls.methods.exists(propName) && !cls.getters.exists(propName) && !cls.slotsByName.exists(propName)))) {
											var ucCode = SwfAvm2DisplayOps.classifyUiCall(obj.uiPeer, propName);
											if (ucCode != 0) {
												frame.sp = sp;
												syncGasOut(curPc);
												var okUi2 = SwfAvm2DisplayOps.tryExecUiCallFromArena(vm, obj.uiPeer, ucCode, argBase, b, recvIdx, pushRes);
												reloadGasIn();
												if (okUi2) {
													icKinds[icSlot] = SwfAvm2Runtime.IC_UI_CALL;
													icVtables[icSlot] = uiKeyC;
													icUnits[icSlot] = shU;
													icTargets[icSlot] = ucCode;
													vTags = vm.vTags;
													vNums = vm.vNums;
													vObjs = vm.vObjs;
													sp = pushRes ? recvIdx + 1 : recvIdx;
													pc = next;
													continue;
												}
											}
										}
									}
									if (obj.clip != null && !obj.isStaticContainer && !obj.hasMapProps) {
										var vtC = cls != null ? cls.vtableId : -1;
										var shC = obj.shape.shapeId;
										if (icKinds[icSlot] == SwfAvm2Runtime.IC_CLIP_CALL && icVtables[icSlot] == vtC && icUnits[icSlot] == shC && !obj.hasInstanceAccessors && obj.nameSlots == null) {
											frame.sp = sp;
											#if avm2_jit_stats vm.clipCallHits++; #end
											SwfAvm2DisplayOps.execClipNativeCallFromArena(vm, obj, icTargets[icSlot], argBase, b, recvIdx, pushRes);
											vTags = vm.vTags;
											vNums = vm.vNums;
											vObjs = vm.vObjs;
											sp = pushRes ? recvIdx + 1 : recvIdx;
											pc = next;
											continue;
										}
										if (!obj.hasDynProp(propName) && !obj.hasInstanceAccessors
											&& (cls == null || (!cls.methods.exists(propName) && !cls.getters.exists(propName) && !cls.slotsByName.exists(propName)))) {
											var ccCode = SwfAvm2DisplayOps.classifyClipNativeCall(propName);
											if (ccCode != 0) {
												icKinds[icSlot] = SwfAvm2Runtime.IC_CLIP_CALL;
												icVtables[icSlot] = obj.clipGuardKey > 0 ? obj.clipGuardKey : vtC;
												icUnits[icSlot] = shC;
												icTargets[icSlot] = ccCode;
												frame.sp = sp;
												SwfAvm2DisplayOps.execClipNativeCallFromArena(vm, obj, ccCode, argBase, b, recvIdx, pushRes);
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												sp = pushRes ? recvIdx + 1 : recvIdx;
												pc = next;
												continue;
											}
										}
									}
								} else if (!isLex && ic != null && Std.isOfType(recvRaw, SwfAvm2Class)) {
									var clsRecv:SwfAvm2Class = cast recvRaw;
									if (clsRecv.isMathClass) {
										var mCode = icKinds[icSlot] == SwfAvm2Runtime.IC_MATH_CALL ? icTargets[icSlot] : SwfAvm2Runtime.classifyMathCall(propName);
										if (mCode != 0 && vm.tryExecMathCallFromArena(mCode, argBase, b, recvIdx, pushRes)) {
											icKinds[icSlot] = SwfAvm2Runtime.IC_MATH_CALL;
											icTargets[icSlot] = mCode;
											sp = pushRes ? recvIdx + 1 : recvIdx;
											pc = next;
											continue;
										}
									}
								} else if (!isLex && (ic != null && icKinds[icSlot] == SwfAvm2Runtime.IC_FUNC_APPLY || propName == "apply") && b >= 1 && b <= 2 && Std.isOfType(recvRaw, SwfAvm2Function)) {
									var fnApp:SwfAvm2Function = cast recvRaw;
									if (fnApp.methodIndex != null && @:privateAccess fnApp.nativeCall == null) {
										var arrVal:Dynamic = b == 2 && vTags[argBase + 1] == SwfAvm2Value.TAG_OBJ ? vObjs[argBase + 1] : null;
										if (arrVal == null || Std.isOfType(arrVal, Array)) {
											if (ic != null)
												icKinds[icSlot] = SwfAvm2Runtime.IC_FUNC_APPLY;
											var appArr:Null<Array<Dynamic>> = arrVal != null ? cast arrVal : null;
											var appLen = appArr != null ? appArr.length : 0;
											var thisArgObj:Null<SwfAvm2Object> = vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[argBase], SwfAvm2Object)
												? cast vObjs[argBase] : null;
											var appRecv = fnApp.owner != null ? fnApp.owner : (thisArgObj != null ? thisArgObj : vm.global);
											if (sp + appLen + 16 >= vm.arenaCap) {
												vm.ensureArenaCapacity(sp + appLen + 16);
												vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
											}
											var appBase = sp;
											if (appLen > 0) {
												#if hl
												var aoApp = SwfAvm2Array.asArrayObj(appArr);
												if (aoApp != null) {
													for (k in 0...appLen)
														vm.writeFastObjElemAt(appBase + k, SwfAvm2Array.getObjElemFast(aoApp, k));
												} else {
													var aiApp = SwfAvm2Array.asDenseI32(appArr);
													if (aiApp != null) {
														for (k in 0...appLen) {
															vTags[appBase + k] = SwfAvm2Value.TAG_INT;
															vNums[appBase + k] = (SwfAvm2Array.getFast(aiApp, k) : Float);
															vObjs[appBase + k] = null;
														}
													} else {
														for (k in 0...appLen)
															vm.writeBoxedAt(appBase + k, appArr[k]);
													}
												}
												#else
												for (k in 0...appLen)
													vm.writeBoxedAt(appBase + k, appArr[k]);
												#end
											}
											var appBody = fnApp._cachedBody != null ? fnApp._cachedBody : (fnApp._cachedBody = vm.module.getDecodedBody(fnApp.unitIndex, fnApp.methodIndex));
											frame.sp = appBase + appLen;
											syncGasOut(curPc);
											#if hl
											if (fnApp.capturedScopes != null && fnApp.capturedScopes.length > 0 && swf.avm2.jit.SwfClosureJit.tryInvokeArena(vm, fnApp, appBody, appBase, appLen, -1)) {}
											else
											#end
											if (fnApp.capturedScopes != null && fnApp.capturedScopes.length > 0 && vm.canFastBindShortClosure(appBody, appBase, appLen))
												vm.callShortClosureDirect(appRecv, fnApp, appBody, appBase, appLen);
											else
												vm.executeArenaMethod(appRecv, fnApp.unitIndex, fnApp.methodIndex, appBase, appLen, fnApp.capturedScopes, null, true, appBody);
											reloadGasIn();
											vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
											sp = recvIdx;
											if (pushRes) {
												vTags[sp] = vm.retTag; vNums[sp] = vm.retNum; vObjs[sp] = vm.retObj;
												sp++;
											}
											pc = next;
											continue;
										}
									}
								} else if (!isLex && Std.isOfType(recvRaw, SwfAvm2ByteArray)) {
									// Primitive I/O stays in the arena. Non-numeric arguments retain normal AS3 coercion.
									var stream:SwfAvm2ByteArray = cast recvRaw;
									if (b == 1 && (vTags[argBase] == SwfAvm2Value.TAG_INT || vTags[argBase] == SwfAvm2Value.TAG_FLOAT)
										&& (propName == "writeInt" || propName == "writeUnsignedInt" || propName == "writeShort" || propName == "writeByte")) {
										var num = SwfAvm2Builtins.floatToInt32Fast(vNums[argBase]);
										switch (propName) {
											case "writeByte": stream.writeByte(num);
											case "writeShort": stream.writeShort(num);
											default: stream.writeInt(num);
										}
										sp = recvIdx;
										if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0; vObjs[sp] = null; sp++; }
										pc = next;
										continue;
									}
									if (b == 0 && (propName == "readInt" || propName == "readByte" || propName == "readUnsignedByte"
										|| propName == "readShort" || propName == "readUnsignedShort")) {
										var num = switch (propName) {
											case "readByte": stream.readByte();
											case "readUnsignedByte": stream.readUnsignedByte();
											case "readShort": stream.readShort();
											case "readUnsignedShort": stream.readUnsignedShort();
											default: stream.readInt();
										};
										sp = recvIdx;
										if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_INT; vNums[sp] = num; vObjs[sp] = null; sp++; }
										pc = next;
										continue;
									}
								} else if (!isLex && Std.isOfType(recvRaw, SwfAvm2Record)) {
									var recRecv:SwfAvm2Record = cast recvRaw;
									if (recRecv.isEventRecord) {
										var handledEvCall = true;
										switch (propName) {
											case "stopPropagation":
												recRecv.evStopProp = true;
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0.0; vObjs[sp] = null; sp++; }
											case "stopImmediatePropagation":
												recRecv.evStopProp = true; recRecv.evStopImm = true;
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0.0; vObjs[sp] = null; sp++; }
											case "preventDefault":
												if (recRecv.evCancelable) recRecv.evDefaultPrev = true;
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0.0; vObjs[sp] = null; sp++; }
											case "isDefaultPrevented":
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_BOOL; vNums[sp] = recRecv.evDefaultPrev ? 1.0 : 0.0; vObjs[sp] = null; sp++; }
											case "updateAfterEvent":
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_NULL; vNums[sp] = 0.0; vObjs[sp] = null; sp++; }
											case "clone":
												sp = recvIdx;
												if (pushRes) { vTags[sp] = SwfAvm2Value.TAG_OBJ; vNums[sp] = 0.0; vObjs[sp] = vm.cloneEvent(recRecv); sp++; }
											default:
												handledEvCall = false;
										}
										if (handledEvCall) {
											pc = next;
											continue;
										}
									}
									if (recRecv.geomKind != SwfAvm2Record.GEOM_NONE) {
										var gKind = SwfAvm2Geometry.tryCallDirect(recRecv, propName, vTags, vNums, vObjs, argBase, b, vm.geomOutBox);
										if (gKind != 0) {
											sp = recvIdx;
											if (pushRes) {
												if (gKind == 1) {
													vTags[sp] = SwfAvm2Value.TAG_NULL;
													vNums[sp] = 0.0;
													vObjs[sp] = null;
												} else if (gKind == 3) {
													vTags[sp] = SwfAvm2Value.TAG_BOOL;
													vNums[sp] = (cast vm.geomOutBox[0] : Bool) ? 1.0 : 0.0;
													vObjs[sp] = null;
												} else {
													vTags[sp] = SwfAvm2Value.TAG_OBJ;
													vNums[sp] = 0.0;
													vObjs[sp] = vm.geomOutBox[0];
												}
												vm.geomOutBox[0] = null;
												sp++;
											}
											pc = next;
											continue;
										}
									} else if (ic != null && recRecv.controllerHost != null) {
										#if avm2_jit_stats vm.controllerProbes++; #end
										var hasRecShadow = recRecv.hasRawValues() && recRecv.values.exists(propName);
										if (icKinds[icSlot] == SwfAvm2Runtime.IC_REC_CTRL_CALL && icVtables[icSlot] == recRecv.recordIcId && !hasRecShadow) {
											#if avm2_jit_stats vm.controllerHits++; #end
											var cArgsFast = vm.popBoxedArgs(argBase, b);
											sp = recvIdx;
											frame.sp = sp;
											// A controller may re-enter AVM2 or throw. Publish the call site and budget first.
											syncGasOut(curPc);
											var cRes = icCachedFns[icSlot](cArgsFast);
											reloadGasIn();
											vTags = vm.vTags;
											vNums = vm.vNums;
											vObjs = vm.vObjs;
											if (pushRes) {
												vm.writeBoxedAt(sp, cRes);
												sp++;
											}
											pc = next;
											continue;
										}
										if (!hasRecShadow) {
											var ctrlCb = recRecv.resolveControllerCallback(propName);
											if (ctrlCb != null) {
												icKinds[icSlot] = SwfAvm2Runtime.IC_REC_CTRL_CALL;
												icVtables[icSlot] = recRecv.recordIcId;
												icCachedFns[icSlot] = ctrlCb;
												var cArgs0 = vm.popBoxedArgs(argBase, b);
												sp = recvIdx;
												frame.sp = sp;
												syncGasOut(curPc);
												var cRes0 = ctrlCb(cArgs0);
												reloadGasIn();
												vTags = vm.vTags;
												vNums = vm.vNums;
												vObjs = vm.vObjs;
												if (pushRes) {
													vm.writeBoxedAt(sp, cRes0);
													sp++;
												}
												pc = next;
												continue;
											}
										}
									}
								}
							}

							var args = vm.popBoxedArgs(argBase, b);
							var target = vm.boxAt(recvIdx);
							sp = recvIdx;
							frame.sp = sp;
							syncGasOut(curPc);
							if (isLex) {
								var fn = vm.resolveLex(frame, namePool[a], true);
								if (b == 1 && ic != null && Std.isOfType(fn, SwfAvm2Class)
									&& vm.scopeTop == frame.scopeBase + 1 && vm.sWith[frame.scopeBase] == 0 && frame.outerScopes.length == 0
									&& frame.receiver != null && !frame.receiver.has(propName)) {
									icKinds[icSlot] = SwfAvm2Runtime.IC_CLASS_CAST;
									icUnits[icSlot] = vm.globalGen;
									icTargets[icSlot] = 0;
									icCachedObjs[icSlot] = fn;
								}
								var res = vm.invokeValue(fn, args);
								reloadGasIn();
								vTags = vm.vTags;
								vNums = vm.vNums;
								vObjs = vm.vObjs;
								if (pushRes) {
									vm.writeBoxedAt(sp, res);
									sp++;
								}
							} else {
								var res = vm.callBoxedProperty(target, propName, namePackages[a], args);
								reloadGasIn();
								vTags = vm.vTags;
								vNums = vm.vNums;
								vObjs = vm.vObjs;
								if (pushRes) {
									vm.writeBoxedAt(sp, res);
									sp++;
								}
							}
						} else {
							var argBase = sp - b;
							var args = vm.popBoxedArgs(argBase, b);
							var propName = vm.popRuntimeNameFromArena(argBase, namePool[a]);
							var tIdx = vm.runtimePopAdjustedSp - 1;
							var target = vm.boxAt(tIdx);
							sp = tIdx;
							frame.sp = sp;
							syncGasOut(curPc);
							var res = vm.callBoxedProperty(target, propName, namePackages[a], args);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							if (pushRes) {
								vm.writeBoxedAt(sp, res);
								sp++;
							}
						}

					case Avm2Op.GET_LEX:
						if (nameStaticFlags[a] != 0 && ic != null && vm.scopeTop == frame.scopeBase && frame.outerScopes.length > 0) {
							var outersL = frame.outerScopes;
							if (icKinds[b] == SwfAvm2Runtime.IC_OUTER_ACT_SLOT) {
								var oiHit = icUnits[b];
								if (oiHit < outersL.length) {
									var seHit = outersL[oiHit];
									var rawHit:Dynamic = seHit.value;
									var actHit:Null<SwfAvm2Object> = (rawHit != null && rawHit == ic.cachedObjs[b])
										? (cast rawHit : SwfAvm2Object)
										: (!seHit.isWith && Std.isOfType(rawHit, SwfAvm2Object) ? (cast rawHit : SwfAvm2Object) : null);
									if (actHit != null) {
										if (actHit.actGuardId == icVtables[b]) {
											var sidHit = icTargets[b];
											var stHit = actHit.slotTags[sidHit];
											if (stHit != SwfAvm2Value.TAG_UNSET) {
												vTags[sp] = stHit;
												vNums[sp] = actHit.slotNums[sidHit];
												vObjs[sp] = stHit == SwfAvm2Value.TAG_OBJ ? actHit.slotObjs[sidHit] : null;
												sp++;
												pc = next;
												continue;
											}
										}
									}
								}
							} else if (icKinds[b] == SwfAvm2Runtime.IC_NONE) {
								var propOuter = nameLocals[a];
								var oi = outersL.length - 1;
								var hitAct = false;
								while (oi >= 0) {
									var se = outersL[oi];
									if (se.isWith || !Std.isOfType(se.value, SwfAvm2Object))
										break;
									var scObj:SwfAvm2Object = cast se.value;
									if (scObj.actGuardId > 0 && scObj.nameSlots != null) {
										var actSid = scObj.nameSlots.get(propOuter);
										if (actSid != null && actSid < scObj.slotTags.length) {
											var actSt = scObj.slotTags[actSid];
											if (actSt != SwfAvm2Value.TAG_UNSET) {
												icKinds[b] = SwfAvm2Runtime.IC_OUTER_ACT_SLOT;
												icVtables[b] = scObj.actGuardId;
												icUnits[b] = oi;
												icTargets[b] = actSid;
												ic.cachedObjs[b] = scObj;
												vTags[sp] = actSt;
												vNums[sp] = scObj.slotNums[actSid];
												vObjs[sp] = actSt == SwfAvm2Value.TAG_OBJ ? scObj.slotObjs[actSid] : null;
												sp++;
												hitAct = true;
											}
											break;
										}
									}
									if (scObj.has(propOuter))
										break;
									oi--;
								}
								if (hitAct) {
									pc = next;
									continue;
								}
							}
						}
						var canCacheLex = nameStaticFlags[a] != 0 && ic != null && vm.scopeTop == frame.scopeBase + 1 && vm.sWith[frame.scopeBase] == 0
							&& frame.outerScopes.length == 0 && vm.sVals[frame.scopeBase] == frame.receiver && frame.receiver != vm.global;
						if (canCacheLex) {
							var recv = frame.receiver;
							var gkL = recv.icGuardKey > 0 ? recv.icGuardKey : recv.clipGuardKey;
							var kindL = icKinds[b];
							if (gkL > 0) {
								if (kindL == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == gkL || icVtables2[b] == gkL)) {
									var dSidLF = icVtables[b] == gkL ? icTargets[b] : icTargets2[b];
									var dTagLF = recv.dynTags[dSidLF];
									vTags[sp] = dTagLF;
									vNums[sp] = recv.dynNums[dSidLF];
									vObjs[sp] = dTagLF == SwfAvm2Value.TAG_OBJ ? recv.dynObjs[dSidLF] : null;
									sp++;
									pc = next;
									continue;
								}
								if (kindL == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[b] == gkL) {
									#if avm2_jit_stats vm.clipReadHits++; #end
									SwfAvm2DisplayOps.readClipPropToArena(vm, recv, icTargets[b], sp);
									sp++;
									pc = next;
									continue;
								}
								if (kindL == SwfAvm2Runtime.IC_SLOT && icVtables[b] == gkL) {
									var sidLF = icTargets[b];
									if (sidLF < recv.slotTags.length) {
										var stTagLF = recv.slotTags[sidLF];
										if (stTagLF != SwfAvm2Value.TAG_UNSET && (stTagLF != SwfAvm2Value.TAG_NULL || recv.clip == null)) {
											vTags[sp] = stTagLF;
											vNums[sp] = recv.slotNums[sidLF];
											vObjs[sp] = stTagLF == SwfAvm2Value.TAG_OBJ ? recv.slotObjs[sidLF] : null;
											sp++;
											pc = next;
											continue;
										}
									}
								}
								if (kindL == SwfAvm2Runtime.IC_GLOBAL_VAL && icVtables[b] == gkL && icTargets[b] == vm.globalGen && (recv.clip == null || !recv.clip.hasNamedDisplay(nameLocals[a]))) {
									vTags[sp] = icCachedTags[b];
									vNums[sp] = icCachedNums[b];
									vObjs[sp] = icCachedObjs[b];
									sp++;
									pc = next;
									continue;
								}
							}
							var cls = recv.classInfo;
							var vtL = cls != null ? cls.vtableId : -1;
							var shL = recv.shape.shapeId;
							var propName = nameLocals[a];
							if (shL > 0 && !recv.hasInstanceAccessors && recv.nameSlots == null) {
								if (kindL == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[b] == shL || icVtables2[b] == shL)) {
									var dSidL = icVtables[b] == shL ? icTargets[b] : icTargets2[b];
									var dTagL = recv.dynTags[dSidL];
									vTags[sp] = dTagL;
									vNums[sp] = recv.dynNums[dSidL];
									vObjs[sp] = dTagL == SwfAvm2Value.TAG_OBJ ? recv.dynObjs[dSidL] : null;
									sp++;
									pc = next;
									continue;
								}
								{
									var hasTraitL = cls != null && (recv.isStaticContainer
										? (cls.staticSlotsByName.exists(propName) || cls.staticGetters.exists(propName))
										: (cls.slotsByName.exists(propName) || cls.getters.exists(propName)));
									var foundL = !hasTraitL ? recv.shape.getSlot(propName) : -1;
									if (foundL >= 0) {
										var lexDynKey = gkL > 0 ? gkL : shL;
										if (kindL == SwfAvm2Runtime.IC_DYN_SHAPE && icVtables[b] > 0 && icVtables[b] != lexDynKey) {
											icVtables2[b] = icVtables[b];
											icTargets2[b] = icTargets[b];
										}
										icVtables[b] = lexDynKey;
										icKinds[b] = SwfAvm2Runtime.IC_DYN_SHAPE;
										icTargets[b] = foundL;
										var fdTagL = recv.dynTags[foundL];
										vTags[sp] = fdTagL;
										vNums[sp] = recv.dynNums[foundL];
										vObjs[sp] = fdTagL == SwfAvm2Value.TAG_OBJ ? recv.dynObjs[foundL] : null;
										sp++;
										pc = next;
										continue;
									}
								}
							}
							if (kindL == SwfAvm2Runtime.IC_GLOBAL_VAL && icVtables[b] == vtL && icUnits[b] == shL && icTargets[b] == vm.globalGen && !recv.hasMapProps) {
								if (recv.clip == null || !recv.clip.hasNamedDisplay(propName)) {
									vTags[sp] = icCachedTags[b];
									vNums[sp] = icCachedNums[b];
									vObjs[sp] = icCachedObjs[b];
									sp++;
									pc = next;
									continue;
								}
							}
							if (kindL == SwfAvm2Runtime.IC_UI_PROP && recv.uiPeer != null && recv.clip == null && !recv.hasMapProps && !recv.hasInstanceAccessors && recv.nameSlots == null) {
								var uiKeyL = 0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | (recv.uiPeer.kind : Int);
								if (icVtables[b] == uiKeyL && icUnits[b] == shL && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, recv.uiPeer, icTargets[b], sp)) {
									sp++;
									pc = next;
									continue;
								}
							}
							if (kindL == SwfAvm2Runtime.IC_CLIP_PROP && recv.clip != null && icVtables[b] == vtL && icUnits[b] == shL && !recv.hasMapProps && !recv.hasInstanceAccessors && recv.nameSlots == null) {
								#if avm2_jit_stats vm.clipReadHits++; #end
								SwfAvm2DisplayOps.readClipPropToArena(vm, recv, icTargets[b], sp);
								sp++;
								pc = next;
								continue;
							}
							if (cls != null && !recv.isStaticContainer && !recv.hasDynProp(propName)) {
								if (icVtables[b] == vtL && kindL == SwfAvm2Runtime.IC_SLOT) {
									var sid = icTargets[b];
									if (sid < recv.slotTags.length) {
										var stTag = recv.slotTags[sid];
										if (stTag != SwfAvm2Value.TAG_UNSET && (stTag != SwfAvm2Value.TAG_NULL || recv.clip == null || (icUnits[b] == 0 && !recv.clip.hasNamedDisplay(propName)))) {
											vTags[sp] = stTag;
											vNums[sp] = recv.slotNums[sid];
											vObjs[sp] = stTag == SwfAvm2Value.TAG_OBJ ? recv.slotObjs[sid] : null;
											sp++;
											pc = next;
											continue;
										}
									}
								} else {
									var st = cls.slotsByName.get(propName);
									if (st != null) {
										var sid = st.slotId;
										var blkL = (vm.host != null && vm.host.isDynamicLibraryFallbackBlocked(propName)) ? 1 : 0;
										icVtables[b] = gkL > 0 ? gkL : vtL;
										icKinds[b] = SwfAvm2Runtime.IC_SLOT;
										icTargets[b] = sid;
										icUnits[b] = blkL;
										if (sid < recv.slotTags.length) {
											var stTag = recv.slotTags[sid];
											if (stTag != SwfAvm2Value.TAG_UNSET && (stTag != SwfAvm2Value.TAG_NULL || recv.clip == null || (blkL == 0 && !recv.clip.hasNamedDisplay(propName)))) {
												vTags[sp] = stTag;
												vNums[sp] = recv.slotNums[sid];
												vObjs[sp] = stTag == SwfAvm2Value.TAG_OBJ ? recv.slotObjs[sid] : null;
												sp++;
												pc = next;
												continue;
											}
										}
									}
								}
							}
							if (recv.uiPeer != null && recv.clip == null && !recv.isStaticContainer && !recv.hasMapProps && !recv.hasInstanceAccessors && recv.nameSlots == null && !recv.hasDynProp(propName)
								&& (cls == null || (!cls.slotsByName.exists(propName) && !cls.getters.exists(propName) && !cls.methods.exists(propName)))) {
								var upL = SwfAvm2DisplayOps.classifyUiReadProp(recv.uiPeer, propName);
								if (upL != 0 && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, recv.uiPeer, upL, sp)) {
									icKinds[b] = SwfAvm2Runtime.IC_UI_PROP;
									icVtables[b] = 0x10000000 | ((cls != null ? cls.vtableId : 0) << 5) | (recv.uiPeer.kind : Int);
									icUnits[b] = shL;
									icTargets[b] = upL;
									sp++;
									pc = next;
									continue;
								}
							}
							if (recv.clip != null && !recv.isStaticContainer && !recv.hasMapProps && !recv.hasInstanceAccessors && recv.nameSlots == null && !recv.hasDynProp(propName)
								&& (cls == null || (!cls.slotsByName.exists(propName) && !cls.getters.exists(propName) && !cls.methods.exists(propName)))) {
								var cpL = SwfAvm2DisplayOps.classifyClipReadProp(propName);
								if (cpL != 0) {
									icKinds[b] = SwfAvm2Runtime.IC_CLIP_PROP;
									icVtables[b] = gkL > 0 ? gkL : vtL;
									icUnits[b] = shL;
									icTargets[b] = cpL;
									SwfAvm2DisplayOps.readClipPropToArena(vm, recv, cpL, sp);
									sp++;
									pc = next;
									continue;
								}
							}
						}
						frame.sp = sp;
						syncGasOut(curPc);
						var val = vm.resolveLex(frame, namePool[a], true);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vm.writeBoxedAt(sp, val);
						if (canCacheLex && val != null && !SwfAvm2Undefined.is(val)) {
							var recvC = frame.receiver;
							var propC = nameLocals[a];
							if (!recvC.isStaticContainer && !recvC.hasMapProps && recvC.nameSlots == null && !recvC.has(propC) && vm.nativeMethod(recvC, propC) == null) {
								var gkC2 = recvC.icGuardKey > 0 ? recvC.icGuardKey : recvC.clipGuardKey;
								icKinds[b] = SwfAvm2Runtime.IC_GLOBAL_VAL;
								icVtables[b] = gkC2 > 0 ? gkC2 : (recvC.classInfo != null ? recvC.classInfo.vtableId : -1);
								icUnits[b] = recvC.shape.shapeId;
								icTargets[b] = vm.globalGen;
								icCachedTags[b] = vTags[sp];
								icCachedNums[b] = vNums[sp];
								icCachedObjs[b] = vObjs[sp];
							}
						}
						sp++;

					case Avm2Op.FIND_PROP:
						var findActId = -1;
						if (nameStaticFlags[a] != 0 && ic != null && vm.sWith[frame.scopeBase] == 0 && frame.outerScopes.length == 0) {
							if (vm.scopeTop == frame.scopeBase + 1)
								findActId = 0;
							else if (vm.scopeTop == frame.scopeBase + 2 && vm.sWith[frame.scopeBase + 1] == 0
								&& scope1Obj != null && scope1Obj.actGuardId > 0 && !scope1Obj.hasRawMapEntries()
								&& scope1Obj.shape.propCount == 0 && !scope1Obj.hasInstanceAccessors && scope1Obj.nameSlots != null)
								findActId = scope1Obj.actGuardId;
						}
						var canCacheFind = false;
						if (findActId >= 0) {
							var recv = frame.receiver;
							if (!recv.isStaticContainer && vm.sVals[frame.scopeBase] == recv && recv != vm.global) {
								var gkF = recv.icGuardKey > 0 ? recv.icGuardKey : recv.clipGuardKey;
								if (gkF > 0 && icVtables[b] == gkF && icVtables2[b] == findActId) {
									var kfFast = icKinds[b];
									if (kfFast == SwfAvm2Runtime.IC_SCOPE_THIS) {
										vTags[sp] = SwfAvm2Value.TAG_OBJ;
										vNums[sp] = 0.0;
										vObjs[sp] = recv;
										sp++;
										pc = next;
										continue;
									}
									if (kfFast == SwfAvm2Runtime.IC_FIND_GLOBAL && icTargets[b] == vm.globalGen) {
										vTags[sp] = SwfAvm2Value.TAG_OBJ;
										vNums[sp] = 0.0;
										vObjs[sp] = icCachedObjs[b];
										sp++;
										pc = next;
										continue;
									}
								}
								var cls = recv.classInfo;
								var vtF = cls != null ? cls.vtableId : -1;
								var shF = recv.shape.shapeId;
								var keyF = gkF > 0 ? gkF : vtF;
								if (gkF <= 0) {
									if (icKinds[b] == SwfAvm2Runtime.IC_SCOPE_THIS && icVtables[b] == vtF && icVtables2[b] == findActId && icUnits[b] == shF) {
										vTags[sp] = SwfAvm2Value.TAG_OBJ;
										vNums[sp] = 0.0;
										vObjs[sp] = recv;
										sp++;
										pc = next;
										continue;
									}
									if (icKinds[b] == SwfAvm2Runtime.IC_FIND_GLOBAL && icVtables[b] == vtF && icVtables2[b] == findActId && icUnits[b] == shF && icTargets[b] == vm.globalGen && !recv.hasMapProps) {
										vTags[sp] = SwfAvm2Value.TAG_OBJ;
										vNums[sp] = 0.0;
										vObjs[sp] = icCachedObjs[b];
										sp++;
										pc = next;
										continue;
									}
								}
								canCacheFind = findActId == 0 || !scope1Obj.nameSlots.exists(nameLocals[a]);
								if (canCacheFind) {
									var propFast = nameLocals[a];
									var ownedByRecv = (cls != null && (cls.slotsByName.exists(propFast)
											|| (cls.methods.exists(propFast) && !(recv.clip != null && recv.isDeferredHostMethod(propFast)))
											|| cls.getters.exists(propFast) || cls.setters.exists(propFast)))
										|| recv.shape.has(propFast)
										|| (recv.uiPeer != null && recv.clip == null && recv.uiPeer.hasProperty(propFast))
										|| (recv.clip != null && (SwfAvm2DisplayOps.classifyClipNativeCall(propFast) != 0 || SwfAvm2DisplayOps.classifyClipReadProp(propFast) != 0));
									if (ownedByRecv) {
										icVtables[b] = keyF;
										icVtables2[b] = findActId;
										icUnits[b] = shF;
										icKinds[b] = SwfAvm2Runtime.IC_SCOPE_THIS;
									vTags[sp] = SwfAvm2Value.TAG_OBJ;
									vNums[sp] = 0.0;
									vObjs[sp] = recv;
										sp++;
										pc = next;
										continue;
									}
								}
							}
						}
						var nk = namePool[a];
						var propName:String;
						if (nameStaticFlags[a] != 0) {
							propName = nameLocals[a];
						} else {
							propName = vm.popRuntimeNameFromArena(sp, nk);
							sp = vm.runtimePopAdjustedSp;
						}
						var pkgs = namePackages[a];
						frame.sp = sp;
						syncGasOut(curPc);
						var holder = vm.findScopeHolder(frame, propName, pkgs, c != 0);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						var holderRef = vm.scopeReference(holder, propName, pkgs);
						if (canCacheFind && frame.receiver != null && !frame.receiver.isStaticContainer
							&& vm.sVals[frame.scopeBase] == frame.receiver && frame.receiver != vm.global
							&& !frame.receiver.hasMapProps && frame.receiver.nameSlots == null && holder != frame.receiver
							&& (frame.receiver.clip == null || !frame.receiver.clip.hasNamedDisplay(propName))) {
							var gkFG = frame.receiver.icGuardKey > 0 ? frame.receiver.icGuardKey : frame.receiver.clipGuardKey;
							icKinds[b] = SwfAvm2Runtime.IC_FIND_GLOBAL;
							icVtables[b] = gkFG > 0 ? gkFG : (frame.receiver.classInfo != null ? frame.receiver.classInfo.vtableId : -1);
							icVtables2[b] = findActId;
							icUnits[b] = frame.receiver.shape.shapeId;
							icTargets[b] = vm.globalGen;
							icCachedObjs[b] = holderRef;
						}
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = holderRef;
						sp++;

					case Avm2Op.FIND_DEF:
						var nk = namePool[a];
						var propName:String;
						if (nameStaticFlags[a] != 0)
							propName = nameLocals[a];
						else {
							propName = vm.popRuntimeNameFromArena(sp, nk);
							sp = vm.runtimePopAdjustedSp;
						}
						frame.sp = sp;
						syncGasOut(curPc);
						vm.ensureExportInitialized(propName, SwfAvm2Runtime.packagesOf(nk));
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = vm.global;
						sp++;

					case Avm2Op.DELETE_PROP:
						sp = SwfAvm2ArenaOps.remove(vm, sp, body, a);

					case Avm2Op.GET_SLOT:
						var gsIdx = sp - 1;
						if (vTags[gsIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[gsIdx], SwfAvm2Object)) {
							var gsObj:SwfAvm2Object = cast vObjs[gsIdx];
							if (gsObj != vm.global && a >= 0 && a < gsObj.slotTags.length) {
								var gsTag = gsObj.slotTags[a];
								if (gsTag != SwfAvm2Value.TAG_UNSET) {
									vTags[gsIdx] = gsTag;
									vNums[gsIdx] = gsObj.slotNums[a];
									vObjs[gsIdx] = gsTag == SwfAvm2Value.TAG_OBJ ? gsObj.slotObjs[a] : null;
									pc = next;
									continue;
								}
							}
						}
						vm.readSlotAt(SwfAvm2Runtime.asObject(vm.boxAt(gsIdx)), frame.unitIndex, a, gsIdx);

					case Avm2Op.SET_SLOT:
						var ssIdx = sp - 2;
						if (vTags[ssIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[ssIdx], SwfAvm2Object)) {
							var ssObj:SwfAvm2Object = cast vObjs[ssIdx];
							if (ssObj != vm.global) {
								ssObj.setSlotUnboxed(a, vTags[sp - 1], vNums[sp - 1], vObjs[sp - 1]);
								sp -= 2;
								pc = next;
								continue;
							}
						}
						vm.writeSlotAt(SwfAvm2Runtime.asObject(vm.boxAt(ssIdx)), frame.unitIndex, a, sp - 1);
						sp -= 2;

					case Avm2Op.GET_GLOBAL_SLOT:
						vm.readSlotAt(vm.global, frame.unitIndex, a, sp++);

					case Avm2Op.SET_GLOBAL_SLOT:
						vm.writeSlotAt(vm.global, frame.unitIndex, a, --sp);

					case Avm2Op.CALL_STACK:
						var argBase = sp - a;
						var topIdx = argBase - 1;
						var fastFnIdx = topIdx - 1;
						if (fastFnIdx >= frame.stackBase && vTags[fastFnIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[fastFnIdx], SwfAvm2Function)
							&& !(vTags[topIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[topIdx], SwfAvm2Function))) {
							var fastFn:SwfAvm2Function = cast vObjs[fastFnIdx];
							if (fastFn.methodIndex != null && @:privateAccess fastFn.nativeCall == null) {
								var fastRecv:Null<SwfAvm2Object> = (vTags[topIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[topIdx], SwfAvm2Object))
									? cast vObjs[topIdx] : null;
								var fastTarget = fastFn.owner != null ? fastFn.owner : (fastRecv != null ? fastRecv : vm.global);
								var fastBody = fastFn._cachedBody != null ? fastFn._cachedBody : (fastFn._cachedBody = vm.module.getDecodedBody(fastFn.unitIndex, fastFn.methodIndex));
								frame.sp = sp;
								syncGasOut(curPc);
								#if hl
								if (fastFn.capturedScopes != null && fastFn.capturedScopes.length > 0 && swf.avm2.jit.SwfClosureJit.tryInvokeArena(vm, fastFn, fastBody, argBase, a, fastFnIdx)) {
									reloadGasIn();
									sp = fastFnIdx + 1;
									pc = next;
									continue;
								}
								#end
								if (fastFn.capturedScopes != null && fastFn.capturedScopes.length > 0 && vm.canFastBindShortClosure(fastBody, argBase, a))
									vm.callShortClosureDirect(fastTarget, fastFn, fastBody, argBase, a);
								else
									vm.executeArenaMethod(fastTarget, fastFn.unitIndex, fastFn.methodIndex, argBase, a, fastFn.capturedScopes, null, true, fastBody);
								reloadGasIn();
								vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
								sp = fastFnIdx;
								vTags[sp] = vm.retTag; vNums[sp] = vm.retNum; vObjs[sp] = vm.retObj;
								sp++;
								pc = next;
								continue;
							}
						}
						var topVal = vm.boxAt(topIdx);
						if (Std.isOfType(topVal, SwfAvm2Function) || Reflect.isFunction(topVal)) {
							frame.sp = sp;
							if (Std.isOfType(topVal, SwfAvm2Function)) {
								var fnObj:SwfAvm2Function = cast topVal;
								if (fnObj.methodIndex != null && @:privateAccess fnObj.nativeCall == null) {
									var target = fnObj.owner != null ? fnObj.owner : vm.global;
									var impBody = fnObj._cachedBody != null ? fnObj._cachedBody : (fnObj._cachedBody = vm.module.getDecodedBody(fnObj.unitIndex, fnObj.methodIndex));
									syncGasOut(curPc);
									#if hl
									if (fnObj.capturedScopes != null && fnObj.capturedScopes.length > 0 && swf.avm2.jit.SwfClosureJit.tryInvokeArena(vm, fnObj, impBody, argBase, a, topIdx)) {
										reloadGasIn();
										sp = topIdx + 1;
										pc = next;
										continue;
									}
									#end
									if (fnObj.capturedScopes != null && fnObj.capturedScopes.length > 0 && vm.canFastBindShortClosure(impBody, argBase, a))
										vm.callShortClosureDirect(target, fnObj, impBody, argBase, a);
									else
										vm.executeArenaMethod(target, fnObj.unitIndex, fnObj.methodIndex, argBase, a, fnObj.capturedScopes, null, true, impBody);
									reloadGasIn();
									vTags = vm.vTags;
									vNums = vm.vNums;
									vObjs = vm.vObjs;
									sp = topIdx;
									vTags[sp] = vm.retTag;
									vNums[sp] = vm.retNum;
									vObjs[sp] = vm.retObj;
									sp++;
									pc = next;
									continue;
								}
							}
							var args = vm.popBoxedArgs(argBase, a);
							sp = topIdx;
							frame.sp = sp;
							syncGasOut(curPc);
							var res = vm.invokeValue(topVal, args);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							vm.writeBoxedAt(sp, res);
							sp++;
						} else {
							var fnIdx = topIdx - 1;
							var fnVal = vm.boxAt(fnIdx);
							if (Std.isOfType(fnVal, SwfAvm2Function)) {
								var fnObj:SwfAvm2Function = cast fnVal;
								if (fnObj.methodIndex != null && @:privateAccess fnObj.nativeCall == null) {
									var recvObj = SwfAvm2Runtime.asObject(topVal);
									var target = fnObj.owner != null ? fnObj.owner : (recvObj != null ? recvObj : vm.global);
									frame.sp = sp;
									syncGasOut(curPc);
									vm.executeArenaMethod(target, fnObj.unitIndex, fnObj.methodIndex, argBase, a, fnObj.capturedScopes, null, true);
									reloadGasIn();
									vTags = vm.vTags;
									vNums = vm.vNums;
									vObjs = vm.vObjs;
									sp = fnIdx;
									vTags[sp] = vm.retTag;
									vNums[sp] = vm.retNum;
									vObjs[sp] = vm.retObj;
									sp++;
									pc = next;
									continue;
								}
								var args = vm.popBoxedArgs(argBase, a);
								sp = fnIdx;
								frame.sp = sp;
								syncGasOut(curPc);
								var res = fnObj.callWithReceiver(SwfAvm2Runtime.asObject(topVal), args);
								reloadGasIn();
								vTags = vm.vTags;
								vNums = vm.vNums;
								vObjs = vm.vObjs;
								vm.writeBoxedAt(sp, res);
								sp++;
							} else {
								var args = vm.popBoxedArgs(argBase, a);
								sp = fnIdx;
								frame.sp = sp;
								syncGasOut(curPc);
								var res = vm.invokeValue(fnVal, args);
								reloadGasIn();
								vTags = vm.vTags;
								vNums = vm.vNums;
								vObjs = vm.vObjs;
								vm.writeBoxedAt(sp, res);
								sp++;
							}
						}

					case Avm2Op.CALL_METHOD:
						var argBase = sp - b;
						var recvIdx = argBase - 1;
						var recv = SwfAvm2Runtime.asObject(vm.boxAt(recvIdx));
						var lookupCls = (c != 0 && frame.boundSuper != null) ? frame.boundSuper.superClass : (recv != null ? recv.classInfo : null);
						var mt = lookupCls != null ? lookupCls.methodByDispId.get(a) : null;
						if (recv != null && mt != null) {
							frame.sp = sp;
							syncGasOut(curPc);
							vm.executeArenaMethod(recv, mt.unitIndex, mt.methodIndex, argBase, b, null, lookupCls, true);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							sp = recvIdx;
							vTags[sp] = vm.retTag;
							vNums[sp] = vm.retNum;
							vObjs[sp] = vm.retObj;
							sp++;
						} else {
							sp = recvIdx;
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[sp] = 0.0;
							vObjs[sp] = null;
							sp++;
						}

					case Avm2Op.CALL_STATIC:
						// a = unitIndex, b = methodId, c = nargs
						var argBase = sp - c;
						var recvIdx = argBase - 1;
						var recv = SwfAvm2Runtime.asObject(vm.boxAt(recvIdx)) ?? vm.global;
						frame.sp = sp;
						syncGasOut(curPc);
						vm.executeArenaMethod(recv, a, b, argBase, c, null, null, true);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						sp = recvIdx;
						vTags[sp] = vm.retTag;
						vNums[sp] = vm.retNum;
						vObjs[sp] = vm.retObj;
						sp++;

					case Avm2Op.CONSTRUCT_SUPER:
						var argBase = sp - a;
						frame.sp = sp;
						syncGasOut(curPc);
						SwfAvm2CallOps.constructSuper(vm, frame, argBase, a);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						sp = argBase - 1;

					case Avm2Op.CALL_SUPER:
						// a = nameIdx, b = nargs, c = pushResult(bit0) | (icSlot << 1)
						var pushResSup = (c & 1) != 0;
						var icSup = c >>> 1;
						var argBase = sp - b;
						var propName:String;
						var recvIdx:Int;
						if (nameStaticFlags[a] != 0) {
							propName = nameLocals[a];
							recvIdx = argBase - 1;
						} else {
							var tmpArgs = vm.popBoxedArgs(argBase, b);
							propName = vm.popRuntimeNameFromArena(argBase, namePool[a]);
							recvIdx = vm.runtimePopAdjustedSp - 1;
							var recv0 = SwfAvm2Runtime.asObject(vm.boxAt(recvIdx)) ?? frame.receiver;
							sp = recvIdx;
							frame.sp = sp;
							syncGasOut(curPc);
							var res0 = vm.invokeSuperMethodBoxed(frame, recv0, propName, tmpArgs);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							if (pushResSup) {
								vm.writeBoxedAt(sp, res0);
								sp++;
							}
							pc = next;
							continue;
						}
						var recv:SwfAvm2Object = (vTags[recvIdx] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[recvIdx], SwfAvm2Object))
							? (cast vObjs[recvIdx] : SwfAvm2Object) : frame.receiver;
						var bSup = frame.boundSuper;
						if (ic != null && bSup != null && icKinds[icSup] == SwfAvm2Runtime.IC_SUPER_METHOD && icVtables[icSup] == bSup.vtableId) {
							var cachedSup:AbcClassInfo = cast icCachedObjs[icSup];
							frame.sp = sp;
							syncGasOut(curPc);
							vm.executeArenaMethod(recv, icUnits[icSup], icTargets[icSup], argBase, b, null, cachedSup, true);
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							sp = recvIdx;
							if (pushResSup) {
								vTags[sp] = vm.retTag;
								vNums[sp] = vm.retNum;
								vObjs[sp] = vm.retObj;
								sp++;
							}
							pc = next;
							continue;
						}
						var sup = bSup == null ? null : bSup.superClass;
						var handled = false;
						while (sup != null) {
							var mt = sup.methods.get(propName);
							if (mt != null) {
								if (ic != null && bSup != null) {
									icKinds[icSup] = SwfAvm2Runtime.IC_SUPER_METHOD;
									icVtables[icSup] = bSup.vtableId;
									icUnits[icSup] = mt.unitIndex;
									icTargets[icSup] = mt.methodIndex;
									icCachedObjs[icSup] = sup;
								}
								frame.sp = sp;
								syncGasOut(curPc);
								vm.executeArenaMethod(recv, mt.unitIndex, mt.methodIndex, argBase, b, null, sup, true);
								reloadGasIn();
								vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
								sp = recvIdx;
								if (pushResSup) {
									vTags[sp] = vm.retTag;
									vNums[sp] = vm.retNum;
									vObjs[sp] = vm.retObj;
									sp++;
								}
								handled = true;
								break;
							}
							sup = sup.superClass;
						}
						if (!handled) {
							var args = vm.popBoxedArgs(argBase, b);
							sp = recvIdx;
							frame.sp = sp;
							syncGasOut(curPc);
							var native = vm.nativeMethod(recv, propName);
							var res = native != null ? vm.invokeValue(native, args) : null;
							reloadGasIn();
							vTags = vm.vTags;
							vNums = vm.vNums;
							vObjs = vm.vObjs;
							if (pushResSup) {
								vm.writeBoxedAt(sp, res);
								sp++;
							}
						}

					case Avm2Op.GET_SUPER:
						var propName:String;
						if (nameStaticFlags[a] != 0)
							propName = nameLocals[a];
						else {
							propName = vm.popRuntimeNameFromArena(sp, namePool[a]);
							sp = vm.runtimePopAdjustedSp;
						}
						var rIdx = sp - 1;
						var recv = SwfAvm2Runtime.asObject(vm.boxAt(rIdx)) ?? frame.receiver;
						frame.sp = rIdx;
						syncGasOut(curPc);
						var val = vm.readSuperProperty(frame, recv, propName);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vm.writeBoxedAt(rIdx, val);

					case Avm2Op.SET_SUPER:
						var vIdx = sp - 1;
						var val = vm.boxAt(vIdx);
						var propName:String;
						var rIdx:Int;
						if (nameStaticFlags[a] != 0) {
							propName = nameLocals[a];
							rIdx = vIdx - 1;
						} else {
							propName = vm.popRuntimeNameFromArena(vIdx, namePool[a]);
							rIdx = vm.runtimePopAdjustedSp - 1;
						}
						var recv = SwfAvm2Runtime.asObject(vm.boxAt(rIdx)) ?? frame.receiver;
						sp = rIdx;
						frame.sp = sp;
						syncGasOut(curPc);
						vm.writeSuperProperty(frame, recv, propName, val);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;

					case Avm2Op.CONSTRUCT:
						var argBase = sp - a;
						var ctorIdx = argBase - 1;
						var ctor = vm.boxAt(ctorIdx);
						var args = vm.popBoxedArgs(argBase, a);
						sp = ctorIdx;
						frame.sp = sp;
						syncGasOut(curPc);
						var inst = vm.constructValue(ctor, args);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vm.writeBoxedAt(sp, inst);
						sp++;

					case Avm2Op.CONSTRUCT_PROP:
						var argBase = sp - b;
						var args = vm.popBoxedArgs(argBase, b);
						var nk = namePool[a];
						var propName:String;
						var hIdx:Int;
						if (nameStaticFlags[a] != 0) {
							propName = nameLocals[a];
							hIdx = argBase - 1;
						} else {
							propName = vm.popRuntimeNameFromArena(argBase, nk);
							hIdx = vm.runtimePopAdjustedSp - 1;
						}
						var holder = vm.boxAt(hIdx);
						sp = hIdx;
						frame.sp = sp;
						syncGasOut(curPc);
						var pkgs = SwfAvm2Runtime.packagesOf(nk);
						var ctor = vm.propertyConstructor(holder, nk, propName, pkgs);
						var inst = vm.constructValue(ctor, args);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vm.writeBoxedAt(sp, inst);
						sp++;

					case Avm2Op.NEW_ACTIVATION:
						SwfAvm2ArenaOps.activation(vm, sp++, body);

					case Avm2Op.NEW_FUNCTION:
						SwfAvm2ArenaOps.closure(vm, sp++, a, b);

					case Avm2Op.NEW_CATCH:
						var catchObj = vm.allocateObject(null, null, "CatchScope");
						var map:Map<Int, String> = new Map();
						if (a >= 0 && a < handlers.length && handlers[a].varName != null)
							map.set(1, handlers[a].varName);
						catchObj.bindNamedSlots(map);
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = catchObj;
						sp++;

					case Avm2Op.NEW_OBJECT:
						var firstObj = sp - (a << 1);
						var hitObjShape:Null<SwfAvm2Shape> = (a >= 1 && a <= 32 && ic != null && icKinds[b] == SwfAvm2Runtime.IC_NEW_OBJ_SHAPE)
							? (cast icCachedObjs[b] : SwfAvm2Shape) : null;
						if (hitObjShape != null) {
							var pNamesObj = hitObjShape.propNames;
							for (oi in 0...a) {
								var kSlot = firstObj + (oi << 1);
								var ko:Dynamic = vObjs[kSlot];
								var pn:String = pNamesObj[oi];
								if (vTags[kSlot] != SwfAvm2Value.TAG_OBJ || (ko != (pn : Dynamic) && (!Std.isOfType(ko, String) || (cast ko : String) != pn))) {
									hitObjShape = null;
									break;
								}
							}
						}
						if (hitObjShape != null) {
							var litRec = new SwfAvm2Record();
							litRec.shape = hitObjShape;
							litRec.ensureShapeCapacity(a);
							for (oi in 0...a) {
								var vSlot = firstObj + (oi << 1) + 1;
								var vTg = vTags[vSlot];
								if (vTg == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
								litRec.setShapeSlotUnboxed(oi, vTg, vNums[vSlot], vObjs[vSlot]);
							}
							vTags[firstObj] = SwfAvm2Value.TAG_OBJ;
							vNums[firstObj] = 0.0;
							vObjs[firstObj] = litRec;
						} else {
							SwfAvm2ArenaOps.newObject(vm, sp, a);
							if (a >= 1 && a <= 32 && ic != null) {
								var builtRec:SwfAvm2Record = cast vObjs[firstObj];
								if (builtRec.shape.propCount == a && builtRec.shape.shapeId > 0) {
									icKinds[b] = SwfAvm2Runtime.IC_NEW_OBJ_SHAPE;
									icCachedObjs[b] = builtRec.shape;
								}
							}
						}
						sp = firstObj + 1;

					case Avm2Op.NEW_ARRAY:
						SwfAvm2ArenaOps.newArray(vm, sp, a);
						sp += 1 - a;

					case Avm2Op.HAS_NEXT2:
						SwfAvm2ArenaOps.hasNext2(vm, sp, a, b);
						sp++;

					case Avm2Op.HAS_NEXT:
						SwfAvm2ArenaOps.hasNext(vm, sp);
						sp--;

					case Avm2Op.NEXT_NAME:
						SwfAvm2ArenaOps.nextName(vm, sp);
						sp--;

					case Avm2Op.NEXT_VALUE:
						frame.sp = sp;
						syncGasOut(curPc);
						SwfAvm2ArenaOps.nextValue(vm, sp);
						sp--;
						reloadGasIn();
						vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;

					case Avm2Op.NEW_CLASS:
						sp--; // pop base class
						var unitClasses = a < vm.module.classesByUnit.length ? vm.module.classesByUnit[a] : null;
						if (unitClasses == null || b < 0 || b >= unitClasses.length)
							throw 'Invalid ABC class index $b';
						var clsInfo = unitClasses[b];
						var domCls = (vm.uiContext != null && vm.uiContext.unitDomains.exists(a)) ? vm.uiContext.unitDomains.get(a).classes.get(clsInfo.qualifiedName) : null;
						var cObj = domCls ?? vm.classObjects.get(clsInfo.qualifiedName);
						if (cObj == null) {
							cObj = new SwfAvm2Class(vm, b, clsInfo.qualifiedName, vm.symbolForClass(clsInfo.qualifiedName), clsInfo);
							vm.classObjects.set(clsInfo.qualifiedName, cObj);
						}
						frame.sp = sp;
						syncGasOut(curPc);
						vm.ensureClassStatics(clsInfo);
						reloadGasIn();
						vTags = vm.vTags;
						vNums = vm.vNums;
						vObjs = vm.vObjs;
						vTags[sp] = SwfAvm2Value.TAG_OBJ;
						vNums[sp] = 0.0;
						vObjs[sp] = cObj;
						sp++;

					case Avm2Op.APPLY_TYPE:
						SwfAvm2ArenaOps.applyType(vm, sp, a);
						sp -= a;

					case Avm2Op.GET_DESCENDANTS:
						var propName:String;
						if (nameStaticFlags[a] != 0)
							propName = nameLocals[a];
						else {
							propName = vm.popRuntimeNameFromArena(sp, namePool[a]);
							sp = vm.runtimePopAdjustedSp;
						}
						var xmlTarget = vm.boxAt(sp - 1);
						if (Std.isOfType(xmlTarget, SwfAvm2Xml))
							vm.writeBoxedAt(sp - 1, (cast xmlTarget : SwfAvm2Xml).descendants(propName));
						else if (Std.isOfType(xmlTarget, SwfAvm2XmlList))
							vm.writeBoxedAt(sp - 1, (cast xmlTarget : SwfAvm2XmlList).descendants(propName));
						else {
							vTags[sp - 1] = SwfAvm2Value.TAG_UNDEFINED;
							vNums[sp - 1] = 0.0;
							vObjs[sp - 1] = null;
						}

					case Avm2Op.RET_VOID:
						syncGasOut(curPc);
						vm.retTag = SwfAvm2Value.TAG_NULL;
						vm.retNum = 0.0;
						vm.retObj = null;
						return;

					case Avm2Op.RET_VALUE:
						syncGasOut(curPc);
						sp--;
						vm.retTag = vTags[sp];
						vm.retNum = vNums[sp];
						vm.retObj = vObjs[sp];
						return;

					case Avm2Op.CONVERT_INT:
						var iv = vm.intAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (iv : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.CONVERT_UINT:
						var uv = SwfAvm2Builtins.toUInt(vm.boxAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = uv;
						vObjs[sp - 1] = null;

					case Avm2Op.CONVERT_DOUBLE:
						var fv = vm.numAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = fv;
						vObjs[sp - 1] = null;

					case Avm2Op.CONVERT_BOOL:
						var bv = vm.boolAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = bv ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.CONVERT_OBJECT:
						var t = vTags[sp - 1];
						if (t == SwfAvm2Value.TAG_NULL || t == SwfAvm2Value.TAG_UNDEFINED)
							throw new Avm2ThrownBox(vm.makeError("TypeError", "Cannot convert null or undefined to Object", 1009));

					case Avm2Op.CONVERT_STRING:
						var s = vm.stringAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_OBJ;
						vNums[sp - 1] = 0.0;
						vObjs[sp - 1] = s;

					case Avm2Op.COERCE_STRING:
						var t = vTags[sp - 1];
						if (t == SwfAvm2Value.TAG_NULL || t == SwfAvm2Value.TAG_UNDEFINED) {
							vTags[sp - 1] = SwfAvm2Value.TAG_NULL;
							vNums[sp - 1] = 0.0;
							vObjs[sp - 1] = null;
						} else {
							var s = vm.stringAt(sp - 1);
							vTags[sp - 1] = SwfAvm2Value.TAG_OBJ;
							vNums[sp - 1] = 0.0;
							vObjs[sp - 1] = s;
						}

					case Avm2Op.COERCE_OBJECT:
						if (vTags[sp - 1] == SwfAvm2Value.TAG_UNDEFINED) {
							vTags[sp - 1] = SwfAvm2Value.TAG_NULL;
							vNums[sp - 1] = 0.0;
							vObjs[sp - 1] = null;
						}

					case Avm2Op.COERCE_TYPE:
						var ctIdx = sp - 1;
						var ctTag = vTags[ctIdx];
						var tStr = stringConsts[a];
						if (ctTag == SwfAvm2Value.TAG_NULL) {
							if (tStr == "int" || tStr == "uint" || tStr == "Number" || tStr == "Boolean") {
								vm.writeBoxedAt(ctIdx, vm.coerceToTypeName(null, tStr));
							}
						} else if (ic != null && ctTag == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[ctIdx], SwfAvm2Object)) {
							var cObjT:SwfAvm2Object = cast vObjs[ctIdx];
							var cKey = cObjT.icGuardKey > 0 ? cObjT.icGuardKey
								: (cObjT.classInfo != null ? cObjT.classInfo.vtableId : (cObjT.uiPeer != null && (cObjT.uiPeer.kind : Int) > 0 ? (0x10000000 | (cObjT.uiPeer.kind : Int)) : -1));
							if (icKinds[b] == SwfAvm2Runtime.IC_COERCE_CLS && cKey > 0 && (icVtables[b] == cKey || icVtables2[b] == cKey)) {
								// O(1) verified type match: zero-alloc no-op!
							} else {
								var coercedObj = vm.coerceToTypeName(cObjT, tStr);
								if (coercedObj == cObjT && cKey > 0) {
									if (icKinds[b] == SwfAvm2Runtime.IC_COERCE_CLS && icVtables[b] > 0)
										icVtables2[b] = icVtables[b];
									icKinds[b] = SwfAvm2Runtime.IC_COERCE_CLS;
									icVtables[b] = cKey;
								} else {
									vm.writeBoxedAt(ctIdx, coercedObj);
								}
							}
						} else {
							vm.writeBoxedAt(ctIdx, vm.coerceToTypeName(vm.boxAt(ctIdx), tStr));
						}

					case Avm2Op.AS_TYPE:
						var bv = vm.boxAt(sp - 1);
						vm.writeBoxedAt(sp - 1, vm.matchesTypeName(bv, stringConsts[a]) ? bv : null);

					case Avm2Op.IS_TYPE:
						var ok = vm.matchesTypeName(vm.boxAt(sp - 1), stringConsts[a]);
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = ok ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_IS:
						var ctor = vm.boxAt(sp - 1);
						var val = vm.boxAt(sp - 2);
						sp--;
						var ok = vm.isInstanceOf(val, ctor);
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = ok ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.OP_AS:
						var ctor = vm.boxAt(sp - 1);
						var val = vm.boxAt(sp - 2);
						sp--;
						if (!vm.isInstanceOf(val, ctor)) {
							vTags[sp - 1] = SwfAvm2Value.TAG_NULL;
							vNums[sp - 1] = 0.0;
							vObjs[sp - 1] = null;
						}

					case Avm2Op.OP_IN:
						SwfAvm2ArenaOps.contains(vm, sp);
						sp--;

					case Avm2Op.ESC_XELEM:
						var rawElem = vm.stringAt(sp - 1);
						var escElem = StringTools.replace(StringTools.replace(StringTools.replace(rawElem, "&", "&amp;"), "<", "&lt;"), ">", "&gt;");
						vTags[sp - 1] = SwfAvm2Value.TAG_OBJ;
						vNums[sp - 1] = 0.0;
						vObjs[sp - 1] = escElem;

					case Avm2Op.ESC_XATTR:
						var rawAttr = vm.stringAt(sp - 1);
						var escAttr = StringTools.replace(StringTools.replace(StringTools.replace(StringTools.replace(rawAttr, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), '"', "&quot;");
						vTags[sp - 1] = SwfAvm2Value.TAG_OBJ;
						vNums[sp - 1] = 0.0;
						vObjs[sp - 1] = escAttr;

					case Avm2Op.CHECK_FILTER:
						if (vTags[sp - 1] == SwfAvm2Value.TAG_NULL || vTags[sp - 1] == SwfAvm2Value.TAG_UNDEFINED)
							throw new Avm2ThrownBox(vm.makeError("TypeError", "Filter operator not supported on null/undefined", 1123));

					case Avm2Op.OP_UNPLUS:
						var unp = vm.numAt(sp - 1);
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = unp;
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_LI8:
						var v8 = vm.ensureDomainMemory().mopsLi8(vm.intAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (v8 : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_LI16:
						var v16 = vm.ensureDomainMemory().mopsLi16(vm.intAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (v16 : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_LI32:
						var v32 = vm.ensureDomainMemory().mopsLi32(vm.intAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_INT;
						vNums[sp - 1] = (v32 : Float);
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_LF32:
						var f32 = vm.ensureDomainMemory().mopsLf32(vm.intAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = f32;
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_LF64:
						var f64 = vm.ensureDomainMemory().mopsLf64(vm.intAt(sp - 1));
						vTags[sp - 1] = SwfAvm2Value.TAG_FLOAT;
						vNums[sp - 1] = f64;
						vObjs[sp - 1] = null;

					case Avm2Op.MOPS_SI8:
						var addr = vm.intAt(sp - 1);
						var val = vm.intAt(sp - 2);
						sp -= 2;
						vm.ensureDomainMemory().mopsSi8(addr, val);

					case Avm2Op.MOPS_SI16:
						var addr = vm.intAt(sp - 1);
						var val = vm.intAt(sp - 2);
						sp -= 2;
						vm.ensureDomainMemory().mopsSi16(addr, val);

					case Avm2Op.MOPS_SI32:
						var addr = vm.intAt(sp - 1);
						var val = vm.intAt(sp - 2);
						sp -= 2;
						vm.ensureDomainMemory().mopsSi32(addr, val);

					case Avm2Op.MOPS_SF32:
						var addr = vm.intAt(sp - 1);
						var val = vm.numAt(sp - 2);
						sp -= 2;
						vm.ensureDomainMemory().mopsSf32(addr, val);

					case Avm2Op.MOPS_SF64:
						var addr = vm.intAt(sp - 1);
						var val = vm.numAt(sp - 2);
						sp -= 2;
						vm.ensureDomainMemory().mopsSf64(addr, val);

					case Avm2Op.TYPE_OF:
						var tStr = switch (vTags[sp - 1]) {
							case SwfAvm2Value.TAG_UNDEFINED, SwfAvm2Value.TAG_UNSET: "undefined";
							case SwfAvm2Value.TAG_NULL: "object";
							case SwfAvm2Value.TAG_BOOL: "boolean";
							case SwfAvm2Value.TAG_INT, SwfAvm2Value.TAG_FLOAT: "number";
							default: vm.typeOf(vObjs[sp - 1]);
						};
						vTags[sp - 1] = SwfAvm2Value.TAG_OBJ;
						vNums[sp - 1] = 0.0;
						vObjs[sp - 1] = tStr;

					case Avm2Op.INSTANCE_OF:
						var ctor = vm.boxAt(sp - 1);
						var val = vm.boxAt(sp - 2);
						sp--;
						var ok = vm.isInstanceOf(val, ctor);
						vTags[sp - 1] = SwfAvm2Value.TAG_BOOL;
						vNums[sp - 1] = ok ? 1.0 : 0.0;
						vObjs[sp - 1] = null;

					case Avm2Op.FUSED_IF_LOCAL_LT_ICONST:
						if (a < frame.regCount) {
							var rLt = regBase + a;
							var tLt = vTags[rLt];
							if (tLt == SwfAvm2Value.TAG_INT || tLt == SwfAvm2Value.TAG_FLOAT) {
								gas -= 2;
								pc = (vNums[rLt] < (b : Float)) ? c : (curPc + 3);
								continue;
							}
							vTags[sp] = tLt;
							vNums[sp] = vNums[rLt];
							if (tLt == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rLt];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_IF_LOCAL_LT_LOCAL:
						if (a < frame.regCount && b < frame.regCount) {
							var rL1 = regBase + a;
							var rL2 = regBase + b;
							var tL1 = vTags[rL1];
							var tL2 = vTags[rL2];
							if ((tL1 == SwfAvm2Value.TAG_INT || tL1 == SwfAvm2Value.TAG_FLOAT)
								&& (tL2 == SwfAvm2Value.TAG_INT || tL2 == SwfAvm2Value.TAG_FLOAT)) {
								gas -= 2;
								pc = (vNums[rL1] < vNums[rL2]) ? c : (curPc + 3);
								continue;
							}
						}
						if (a < frame.regCount) {
							var rFb0 = regBase + a;
							var tFb0 = vTags[rFb0];
							vTags[sp] = tFb0; vNums[sp] = vNums[rFb0];
							if (tFb0 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb0];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_SET_PROP_FCONST, Avm2Op.FUSED_SET_PROP_ICONST:
						// a = rObj, b = floatConstIdx or intImm, c = (icSlot << 16) | nameIdx
						if (ic != null && a < frame.regCount) {
							var rObjC = regBase + a;
							if (vTags[rObjC] == SwfAvm2Value.TAG_OBJ) {
								var rawC:Dynamic = vObjs[rObjC];
								var icS = c >>> 16;
								var isIntC = (op == Avm2Op.FUSED_SET_PROP_ICONST);
								var fValC:Float = isIntC ? (b : Float) : floatConsts[b];
								var kSC = icKinds[icS];
								if (Std.isOfType(rawC, SwfAvm2Object)) {
									var objC:SwfAvm2Object = cast rawC;
									var gkSC = objC.icGuardKey > 0 ? objC.icGuardKey : objC.clipGuardKey;
									if (gkSC > 0) {
										if ((kSC == SwfAvm2Runtime.IC_DYN_SHAPE || kSC == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE)
											&& (icVtables[icS] == gkSC || icVtables2[icS] == gkSC)
											&& (objC.clip == null || vm.host == null || objC.clip != vm.host.library)) {
											#if avm2_jit_stats if (kSC == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE) vm.clipDynamicWriteHits++; #end
											objC.setDynSlotUnboxed(icVtables[icS] == gkSC ? icTargets[icS] : icTargets2[icS], isIntC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValC, null);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSC == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[icS] == gkSC && !Math.isNaN(fValC)
											&& icTargets[icS] != SwfAvm2DisplayOps.CPROP_VISIBLE
											&& (vm.host == null || objC.clip != vm.host.library)) {
											#if avm2_jit_stats vm.clipWriteHits++; #end
											objC.dirtyGen = ++vm.dirtyCounter;
											var clpC = objC.clip;
											switch (icTargets[icS]) {
												case SwfAvm2DisplayOps.CPROP_X: clpC.node.x = fValC - clpC.node.getLocalMatrixX();
												case SwfAvm2DisplayOps.CPROP_Y: clpC.node.y = fValC - clpC.node.getLocalMatrixY();
												case SwfAvm2DisplayOps.CPROP_SCALEX: clpC.node.scaleX = fValC;
												case SwfAvm2DisplayOps.CPROP_SCALEY: clpC.node.scaleY = fValC;
												case SwfAvm2DisplayOps.CPROP_ROTATION: clpC.node.rotation = fValC * Math.PI / 180.0;
												case SwfAvm2DisplayOps.CPROP_ALPHA: clpC.node.alpha = fValC;
												default:
											}
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSC == SwfAvm2Runtime.IC_SLOT && icVtables[icS] == gkSC && icWatched[icS] == 0
											&& (objC.clip == null || vm.host == null || objC.clip != vm.host.library)) {
											objC.setSlotUnboxed(icTargets[icS], isIntC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValC, null);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSC == SwfAvm2Runtime.IC_UI_PROP && icVtables[icS] == gkSC && objC.uiPeer != null && vm.tryWriteUiPropScalarFast(objC.uiPeer, icTargets[icS], fValC)) {
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
									}
								} else if (Std.isOfType(rawC, SwfAvm2Record)) {
									var recC:SwfAvm2Record = cast rawC;
									if (kSC == SwfAvm2Runtime.IC_REC_SHAPE && recC.canUseShapeFastPath() && recC.shape.shapeId == icVtables[icS]) {
										recC.dirtyGen = ++vm.dirtyCounter;
										recC.setShapeSlotUnboxed(icTargets[icS], isIntC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValC, null);
										gas -= 2;
										pc = curPc + 3;
										continue;
									}
									if (kSC == SwfAvm2Runtime.IC_RECORD_PROP && recC.geomKind == icVtables[icS]) {
										vm.writeRecordIcScalar(recC, icTargets[icS], fValC);
										gas -= 2;
										pc = curPc + 3;
										continue;
									}
								}
							}
						}
						if (a < frame.regCount) {
							var rFb1 = regBase + a; var tFb1 = vTags[rFb1];
							vTags[sp] = tFb1; vNums[sp] = vNums[rFb1];
							if (tFb1 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb1];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_SET_PROP_LOCAL:
						// a = (rVal << 16) | rObj, b = nameIdx, c = icSlot
						var rObjL = a & 0xFFFF;
						var rValL = a >>> 16;
						if (ic != null && rObjL < frame.regCount && rValL < frame.regCount) {
							var oIdxL = regBase + rObjL;
							var vIdxL = regBase + rValL;
							if (vTags[oIdxL] == SwfAvm2Value.TAG_OBJ) {
								var rawSL:Dynamic = vObjs[oIdxL];
								var kSL = icKinds[c];
								if (Std.isOfType(rawSL, SwfAvm2Object)) {
									var objSL:SwfAvm2Object = cast rawSL;
									var gkSL = objSL.icGuardKey > 0 ? objSL.icGuardKey : objSL.clipGuardKey;
									if (gkSL > 0) {
										if ((kSL == SwfAvm2Runtime.IC_DYN_SHAPE || kSL == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE)
											&& (icVtables[c] == gkSL || icVtables2[c] == gkSL)
											&& (objSL.clip == null || vm.host == null || objSL.clip != vm.host.library)) {
											#if avm2_jit_stats if (kSL == SwfAvm2Runtime.IC_CLIP_DYNAMIC_WRITE) vm.clipDynamicWriteHits++; #end
											objSL.setDynSlotUnboxed(icVtables[c] == gkSL ? icTargets[c] : icTargets2[c], vTags[vIdxL], vNums[vIdxL], vObjs[vIdxL]);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSL == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[c] == gkSL
											&& (vm.host == null || objSL.clip != vm.host.library)
											&& SwfAvm2DisplayOps.tryWriteClipPropFromArena(vm, objSL, icTargets[c], vIdxL)) {
											#if avm2_jit_stats vm.clipWriteHits++; #end
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSL == SwfAvm2Runtime.IC_SLOT && icVtables[c] == gkSL && icWatched[c] == 0
											&& (objSL.clip == null || vm.host == null || objSL.clip != vm.host.library)) {
											objSL.setSlotUnboxed(icTargets[c], vTags[vIdxL], vNums[vIdxL], vObjs[vIdxL]);
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (kSL == SwfAvm2Runtime.IC_UI_PROP && icVtables[c] == gkSL && objSL.uiPeer != null && SwfAvm2DisplayOps.tryWriteUiPropFromArena(vm, objSL.uiPeer, icTargets[c], vIdxL)) {
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
									}
								} else if (Std.isOfType(rawSL, SwfAvm2Record)) {
									var recSL:SwfAvm2Record = cast rawSL;
									if (kSL == SwfAvm2Runtime.IC_REC_SHAPE && recSL.canUseShapeFastPath() && recSL.shape.shapeId == icVtables[c]) {
										if (vTags[vIdxL] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
										recSL.dirtyGen = ++vm.dirtyCounter;
										recSL.setShapeSlotUnboxed(icTargets[c], vTags[vIdxL], vNums[vIdxL], vObjs[vIdxL]);
										gas -= 2;
										pc = curPc + 3;
										continue;
									}
									if (kSL == SwfAvm2Runtime.IC_RECORD_PROP && recSL.geomKind == icVtables[c]) {
										vm.writeRecordIcScalar(recSL, icTargets[c], vm.numAt(vIdxL));
										gas -= 2;
										pc = curPc + 3;
										continue;
									}
								}
							}
						}
						if (rObjL < frame.regCount) {
							var rFb2 = regBase + rObjL; var tFb2 = vTags[rFb2];
							vTags[sp] = tFb2; vNums[sp] = vNums[rFb2];
							if (tFb2 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb2];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_GET_PROP_TO_LOCAL:
						// a = (rDst << 16) | rObj, b = (span << 24) | (cvtDbl << 23) | nameIdx, c = icSlot
						var rObjG = a & 0xFFFF;
						var rDstG = a >>> 16;
						if (ic != null && rObjG < frame.regCount && rDstG < frame.regCount) {
							var oIdxG = regBase + rObjG;
							var dIdxG = regBase + rDstG;
							if (vTags[oIdxG] == SwfAvm2Value.TAG_OBJ) {
								var rawGG:Dynamic = vObjs[oIdxG];
								var kGG = icKinds[c];
								var hitGG = false;
								if (Std.isOfType(rawGG, SwfAvm2Object)) {
									var objGG:SwfAvm2Object = cast rawGG;
									var gkGG = objGG.icGuardKey > 0 ? objGG.icGuardKey : objGG.clipGuardKey;
									if (gkGG > 0) {
										if (kGG == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[c] == gkGG || icVtables2[c] == gkGG)) {
											var dSidGG = icVtables[c] == gkGG ? icTargets[c] : icTargets2[c];
											var dTagGG = objGG.dynTags[dSidGG];
											vTags[dIdxG] = dTagGG;
											vNums[dIdxG] = objGG.dynNums[dSidGG];
											vObjs[dIdxG] = dTagGG == SwfAvm2Value.TAG_OBJ ? objGG.dynObjs[dSidGG] : null;
											hitGG = true;
										} else if (kGG == SwfAvm2Runtime.IC_CLIP_PROP && icVtables[c] == gkGG) {
											#if avm2_jit_stats vm.clipReadHits++; #end
											SwfAvm2DisplayOps.readClipPropToArena(vm, objGG, icTargets[c], dIdxG);
											hitGG = true;
										} else if (kGG == SwfAvm2Runtime.IC_SLOT && icVtables[c] == gkGG) {
											var sidGG = icTargets[c];
											if (sidGG < objGG.slotTags.length) {
												var stGG = objGG.slotTags[sidGG];
												if (stGG != SwfAvm2Value.TAG_UNSET && (stGG != SwfAvm2Value.TAG_NULL || objGG.clip == null)) {
													vTags[dIdxG] = stGG;
													vNums[dIdxG] = objGG.slotNums[sidGG];
													vObjs[dIdxG] = stGG == SwfAvm2Value.TAG_OBJ ? objGG.slotObjs[sidGG] : null;
													hitGG = true;
												}
											}
										} else if (kGG == SwfAvm2Runtime.IC_UI_PROP && icVtables[c] == gkGG && objGG.uiPeer != null && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, objGG.uiPeer, icTargets[c], dIdxG)) {
											hitGG = true;
										}
									}
								} else if (Std.isOfType(rawGG, SwfAvm2Record)) {
									var recGG:SwfAvm2Record = cast rawGG;
									if (kGG == SwfAvm2Runtime.IC_REC_SHAPE && recGG.canUseShapeFastPath() && recGG.shape.shapeId == icVtables[c]) {
										recGG.readShapeSlotToArena(icTargets[c], vTags, vNums, vObjs, dIdxG);
										hitGG = true;
									} else if (kGG == SwfAvm2Runtime.IC_RECORD_PROP && recGG.geomKind == icVtables[c]) {
										vm.readRecordIcToArena(recGG, icTargets[c], dIdxG);
										hitGG = true;
									}
								}
								if (hitGG) {
									if (((b >>> 23) & 1) != 0 && vTags[dIdxG] != SwfAvm2Value.TAG_FLOAT) {
										var fvGG = vm.numAt(dIdxG);
										vTags[dIdxG] = SwfAvm2Value.TAG_FLOAT;
										vNums[dIdxG] = fvGG;
										vObjs[dIdxG] = null;
									}
									var spanGG = b >>> 24;
									gas -= (spanGG - 1);
									pc = curPc + spanGG;
									continue;
								}
							}
						}
						if (rObjG < frame.regCount) {
							var rFb3 = regBase + rObjG; var tFb3 = vTags[rFb3];
							vTags[sp] = tFb3; vNums[sp] = vNums[rFb3];
							if (tFb3 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb3];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_LEX_SET_PROP_LOCAL:
						if (ic != null && icKinds[b] == SwfAvm2Runtime.IC_OUTER_ACT_SLOT && vm.scopeTop == frame.scopeBase && frame.outerScopes.length > 0) {
							var oiCL = icUnits[b];
							if (oiCL < frame.outerScopes.length) {
								var seCL = frame.outerScopes[oiCL];
								var rawCL:Dynamic = seCL.value;
								var actCL:Null<SwfAvm2Object> = (rawCL != null && rawCL == ic.cachedObjs[b])
									? (cast rawCL : SwfAvm2Object)
									: (!seCL.isWith && Std.isOfType(rawCL, SwfAvm2Object) ? (cast rawCL : SwfAvm2Object) : null);
								if (actCL != null && actCL.actGuardId == icVtables[b]) {
									var sidCL = icTargets[b];
									if (actCL.slotTags[sidCL] == SwfAvm2Value.TAG_OBJ) {
										var tgtCL:Dynamic = actCL.slotObjs[sidCL];
										var kCL = icKinds[c];
										var vIdxCL = regBase + a;
										if (kCL == SwfAvm2Runtime.IC_REC_SHAPE && Std.isOfType(tgtCL, SwfAvm2Record)) {
											var recCL:SwfAvm2Record = cast tgtCL;
											if (recCL.canUseShapeFastPath() && recCL.shape.shapeId == icVtables[c]) {
												if (vTags[vIdxCL] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
												recCL.dirtyGen = ++vm.dirtyCounter;
												recCL.setShapeSlotUnboxed(icTargets[c], vTags[vIdxCL], vNums[vIdxCL], vObjs[vIdxCL]);
												gas -= 2; pc = curPc + 3; continue;
											}
										} else if (kCL == SwfAvm2Runtime.IC_SLOT && Std.isOfType(tgtCL, SwfAvm2Object)) {
											var objCL:SwfAvm2Object = cast tgtCL;
											if (objCL.icGuardKey > 0 && objCL.icGuardKey == icVtables[c] && ic.watched[c] == 0) {
												objCL.setSlotUnboxed(icTargets[c], vTags[vIdxCL], vNums[vIdxCL], vObjs[vIdxCL]);
												gas -= 2; pc = curPc + 3; continue;
											}
										}
									}
								}
							}
						}
						// Cold warmup fallback: execute original GET_LEX from body.tape and let pc = next run GET_LOCAL + SET_PROP
						var origLexIdx = body.tape[(curPc << 2) + 1];
						if (ic != null && icKinds[b] == SwfAvm2Runtime.IC_NONE && vm.scopeTop == frame.scopeBase && frame.outerScopes.length > 0) {
							var propOuterF = nameLocals[origLexIdx];
							var oiF = frame.outerScopes.length - 1;
							var hitActF = false;
							while (oiF >= 0) {
								var seF = frame.outerScopes[oiF];
								if (seF.isWith || !Std.isOfType(seF.value, SwfAvm2Object)) break;
								var scObjF:SwfAvm2Object = cast seF.value;
								if (scObjF.actGuardId > 0 && scObjF.nameSlots != null) {
									var actSidF = scObjF.nameSlots.get(propOuterF);
									if (actSidF != null && actSidF < scObjF.slotTags.length) {
										var actStF = scObjF.slotTags[actSidF];
										if (actStF != SwfAvm2Value.TAG_UNSET) {
											icKinds[b] = SwfAvm2Runtime.IC_OUTER_ACT_SLOT;
											icVtables[b] = scObjF.actGuardId;
											icUnits[b] = oiF;
											icTargets[b] = actSidF;
											ic.cachedObjs[b] = scObjF;
											vTags[sp] = actStF;
											vNums[sp] = scObjF.slotNums[actSidF];
											vObjs[sp] = actStF == SwfAvm2Value.TAG_OBJ ? scObjF.slotObjs[actSidF] : null;
											sp++;
											hitActF = true;
										}
										break;
									}
								}
								if (scObjF.has(propOuterF)) break;
								oiF--;
							}
							if (hitActF) { pc = next; continue; }
						}
						var fbBaseLx = curPc << 2;
						tape[fbBaseLx] = Avm2Op.GET_LEX;
						tape[fbBaseLx + 1] = origLexIdx;
						tape[fbBaseLx + 2] = b;
						tape[fbBaseLx + 3] = 0;
						gas++;
						pc = curPc;
						continue;

					case Avm2Op.FUSED_GET_ELEM_BITAND_TO_LOCAL:
						// a = (rIdx << 16) | rArr, b = (span << 24) | (cMode << 20) | rDst, c = (coerceIc << 16) | mask
						var rArrBa = a & 0xFFFF;
						var rIdxBa = a >>> 16;
						var rDstBa = b & 0xFFFFF;
						if (rArrBa < frame.regCount && rIdxBa < frame.regCount && rDstBa < frame.regCount
							&& vTags[regBase + rArrBa] == SwfAvm2Value.TAG_OBJ && vTags[regBase + rIdxBa] == SwfAvm2Value.TAG_INT) {
							var idxBa = Std.int(vNums[regBase + rIdxBa]) & (c & 0xFFFF);
							if (idxBa >= 0) {
								var arrRawBa:Dynamic = vObjs[regBase + rArrBa];
								var cModeBa = (b >>> 20) & 0xF;
								var spanBa = b >>> 24;
								var dRegBa = regBase + rDstBa;
								#if hl
								if (Std.isOfType(arrRawBa, Array)) {
									var arrBa:Array<Dynamic> = cast arrRawBa;
									var aoBa = SwfAvm2Array.asArrayObj(arrBa);
									if (aoBa != null && idxBa < aoBa.length) {
										var elemBa:Dynamic = SwfAvm2Array.getObjElemFast(aoBa, idxBa);
										if (cModeBa == 2) {
											var cIcBa = c >>> 16;
											if (ic != null && icKinds[cIcBa] == SwfAvm2Runtime.IC_COERCE_CLS && elemBa != null && Std.isOfType(elemBa, SwfAvm2Object)) {
												var eObjBa:SwfAvm2Object = cast elemBa;
												var eKeyBa = eObjBa.icGuardKey > 0 ? eObjBa.icGuardKey
													: (eObjBa.classInfo != null ? eObjBa.classInfo.vtableId : (eObjBa.uiPeer != null && (eObjBa.uiPeer.kind : Int) > 0 ? (0x10000000 | (eObjBa.uiPeer.kind : Int)) : -1));
												if (eKeyBa > 0 && (icVtables[cIcBa] == eKeyBa || icVtables2[cIcBa] == eKeyBa)) {
													vTags[dRegBa] = SwfAvm2Value.TAG_OBJ; vNums[dRegBa] = 0.0; vObjs[dRegBa] = eObjBa;
													gas -= (spanBa - 1); pc = curPc + spanBa; continue;
												}
											}
										} else if (cModeBa == 1) {
											if (elemBa == null || SwfAvm2Undefined.is(elemBa)) {
												vTags[dRegBa] = SwfAvm2Value.TAG_NULL; vNums[dRegBa] = 0.0; vObjs[dRegBa] = null;
											} else {
												vm.writeFastObjElemAt(dRegBa, elemBa);
											}
											gas -= (spanBa - 1); pc = curPc + spanBa; continue;
										} else {
											vm.writeFastObjElemAt(dRegBa, elemBa);
											gas -= (spanBa - 1); pc = curPc + spanBa; continue;
										}
									} else if (cModeBa == 0) {
										var aiBa = SwfAvm2Array.asDenseI32(arrBa);
										if (aiBa != null && idxBa < aiBa.length) {
											vTags[dRegBa] = SwfAvm2Value.TAG_INT;
											vNums[dRegBa] = (SwfAvm2Array.getFast(aiBa, idxBa) : Float);
											vObjs[dRegBa] = null;
											gas -= (spanBa - 1); pc = curPc + spanBa; continue;
										}
									}
								}
								#end
							}
						}
						// Fallback: execute original GET_LOCAL rArrBa and let pc = next run the remaining unfused ops
						if (rArrBa < frame.regCount) {
							var rFbBa = regBase + rArrBa;
							var tFbBa = vTags[rFbBa];
							if (tFbBa == SwfAvm2Value.TAG_UNSET) tFbBa = SwfAvm2Value.TAG_UNDEFINED;
							vTags[sp] = tFbBa; vNums[sp] = vNums[rFbBa]; vObjs[sp] = tFbBa == SwfAvm2Value.TAG_OBJ ? vObjs[rFbBa] : null;
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_GET_ELEM_TO_LOCAL:
						// a = (rIdx << 16) | rArr, b = (span << 24) | (cMode << 20) | rDst, c = (coerceIc << 16) | typeStrIdx
						var rArrE = a & 0xFFFF;
						var rIdxE = a >>> 16;
						var rDstE = b & 0xFFFFF;
						if (rArrE < frame.regCount && rIdxE < frame.regCount && rDstE < frame.regCount
							&& vTags[regBase + rArrE] == SwfAvm2Value.TAG_OBJ && vTags[regBase + rIdxE] == SwfAvm2Value.TAG_INT) {
							var idxE = Std.int(vNums[regBase + rIdxE]);
							if (idxE >= 0) {
								var arrRawE:Dynamic = vObjs[regBase + rArrE];
								var cModeE = (b >>> 20) & 0xF;
								var spanE = b >>> 24;
								var dRegE = regBase + rDstE;
								#if hl
								if (Std.isOfType(arrRawE, Array)) {
									var arrE:Array<Dynamic> = cast arrRawE;
									var aoE = SwfAvm2Array.asArrayObj(arrE);
									if (aoE != null && idxE < aoE.length) {
										var elemE:Dynamic = SwfAvm2Array.getObjElemFast(aoE, idxE);
										if (cModeE == 2) {
											var cIcE = c >>> 16;
											if (elemE == null) {
												var tStrE = stringConsts[c & 0xFFFF];
												if (tStrE != "int" && tStrE != "uint" && tStrE != "Number" && tStrE != "Boolean") {
													vTags[dRegE] = SwfAvm2Value.TAG_NULL; vNums[dRegE] = 0.0; vObjs[dRegE] = null;
													gas -= (spanE - 1); pc = curPc + spanE; continue;
												}
											} else if (ic != null && icKinds[cIcE] == SwfAvm2Runtime.IC_COERCE_CLS && Std.isOfType(elemE, SwfAvm2Object)) {
												var eObj:SwfAvm2Object = cast elemE;
												var eKey = eObj.icGuardKey > 0 ? eObj.icGuardKey
													: (eObj.classInfo != null ? eObj.classInfo.vtableId : (eObj.uiPeer != null && (eObj.uiPeer.kind : Int) > 0 ? (0x10000000 | (eObj.uiPeer.kind : Int)) : -1));
												if (eKey > 0 && (icVtables[cIcE] == eKey || icVtables2[cIcE] == eKey)) {
													vTags[dRegE] = SwfAvm2Value.TAG_OBJ; vNums[dRegE] = 0.0; vObjs[dRegE] = eObj;
													gas -= (spanE - 1); pc = curPc + spanE; continue;
												}
											}
										} else if (cModeE == 1) {
											if (elemE == null || SwfAvm2Undefined.is(elemE)) {
												vTags[dRegE] = SwfAvm2Value.TAG_NULL; vNums[dRegE] = 0.0; vObjs[dRegE] = null;
											} else {
												vm.writeFastObjElemAt(dRegE, elemE);
											}
											gas -= (spanE - 1); pc = curPc + spanE; continue;
										} else {
											vm.writeFastObjElemAt(dRegE, elemE);
											gas -= (spanE - 1); pc = curPc + spanE; continue;
										}
									} else if (cModeE == 0) {
										var aiE = SwfAvm2Array.asDenseI32(arrE);
										if (aiE != null && idxE < aiE.length) {
											vTags[dRegE] = SwfAvm2Value.TAG_INT;
											vNums[dRegE] = (SwfAvm2Array.getFast(aiE, idxE) : Float);
											vObjs[dRegE] = null;
											gas -= (spanE - 1); pc = curPc + spanE; continue;
										}
									}
								}
								#end
							}
						}
						if (rArrE < frame.regCount) {
							var rFb4 = regBase + rArrE; var tFb4 = vTags[rFb4];
							vTags[sp] = tFb4; vNums[sp] = vNums[rFb4];
							if (tFb4 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb4];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_CALL_LOCAL_1:
						// a = (rA0 << 16) | rRecv, b = nameIdx, c = icSlot (void call: !pushRes && !isLex)
						var rRecv1 = a & 0xFFFF;
						var rArg01 = a >>> 16;
						if (ic != null && rRecv1 < frame.regCount && rArg01 < frame.regCount && vTags[regBase + rRecv1] == SwfAvm2Value.TAG_OBJ) {
							var rawR1:Dynamic = vObjs[regBase + rRecv1];
							if (Std.isOfType(rawR1, SwfAvm2Object)) {
								var objR1:SwfAvm2Object = cast rawR1;
								var gkR1 = objR1.icGuardKey > 0 ? objR1.icGuardKey : objR1.clipGuardKey;
								if (gkR1 > 0) {
									var kR1 = icKinds[c];
									if (kR1 == SwfAvm2Runtime.IC_CLIP_CALL && icVtables[c] == gkR1) {
										frame.sp = sp;
										#if avm2_jit_stats vm.clipCallHits++; #end
										gas -= 2;
										syncGasOut(curPc);
										SwfAvm2DisplayOps.execClipNativeCallFromArena(vm, objR1, icTargets[c], regBase + rArg01, 1, sp, false);
										reloadGasIn();
										vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
										pc = curPc + 3;
										continue;
									}
									if (kR1 == SwfAvm2Runtime.IC_UI_CALL && icVtables[c] == gkR1 && objR1.uiPeer != null) {
										var uCode1 = icTargets[c];
										if (uCode1 == SwfAvm2DisplayOps.UCALL_LOCAL_TO_GLOBAL || uCode1 == SwfAvm2DisplayOps.UCALL_GLOBAL_TO_LOCAL) {
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
										if (uCode1 == SwfAvm2DisplayOps.UCALL_DISPATCH_EVENT) {
											var aIdx1 = regBase + rArg01;
											if (vTags[aIdx1] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[aIdx1], SwfAvm2Record)) {
												var evRec1:SwfAvm2Record = cast vObjs[aIdx1];
												if (evRec1.isEventRecord) {
													frame.sp = sp;
													gas -= 2;
													syncGasOut(curPc);
													objR1.uiPeer.dispatchDirectEventRecord(evRec1);
													reloadGasIn();
													vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
													pc = curPc + 3;
													continue;
												}
											}
										}
										frame.sp = sp;
										syncGasOut(curPc);
										var okU1 = SwfAvm2DisplayOps.tryExecUiCallFromArena(vm, objR1.uiPeer, uCode1, regBase + rArg01, 1, sp, false);
										reloadGasIn();
										if (okU1) {
											vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
											gas -= 2;
											pc = curPc + 3;
											continue;
										}
									}
									#if hl
									if (kR1 == SwfAvm2Runtime.IC_METHOD && objR1.icGuardKey > 0 && vm.jitEnabled && vm.jitCallDepth == 0) {
										var hSljit1:Null<HlBytes> = null;
										var hJid1 = -1;
										if (icVtables[c] == gkR1) { hSljit1 = icSljit1[c]; hJid1 = icJid1[c]; }
										else if (icVtables2[c] == gkR1) { hSljit1 = icSljit2[c]; hJid1 = icJid2[c]; }
										else if (icVtables3[c] == gkR1) { hSljit1 = icSljit3[c]; hJid1 = icJid3[c]; }
										else if (icVtables4[c] == gkR1) { hSljit1 = icSljit4[c]; hJid1 = icJid4[c]; }
										if (hSljit1 != null) {
											var hdr1 = objR1.jitHdr != null ? objR1.jitHdr : objR1.ensureJitHeader();
											vm.jitVmState.setI32(0, gas - 2);
											var rc1 = SwfSljitNative.rawInvokePicFast(
												hSljit1, hJid1, objR1, hdr1, vm.jitVmState,
												vm.vTagsBytes, vm.vNumsBytes, vm.vObjsNative,
												regBase + rArg01, -2, 0, (frameDepth & 0xFF) << 8
											);
											if (rc1 >= 0) {
												#if avm2_jit_stats vm.jitPicEntries++; #end
												gas = vm.jitVmState.getI32(0);
												if (rc1 != 0) {
													if ((rc1 & 4) != 0) { hdr1.setI32(4, 0); objR1.dirtyGen = ++vm.dirtyCounter; }
													if ((rc1 & 2) != 0) { vm.refMutatedSinceGc = true; ++vm.dirtyCounter; }
													if ((rc1 & 0x100) != 0) { syncGasOut(curPc); vm.raiseJitTrap(rc1 & 0xFF, frameDepth); }
												}
												pc = curPc + 3;
												continue;
											}
										}
									}
									#end
								}
							}
						}
						if (rRecv1 < frame.regCount) {
							var rFb5 = regBase + rRecv1; var tFb5 = vTags[rFb5];
							vTags[sp] = tFb5; vNums[sp] = vNums[rFb5];
							if (tFb5 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb5];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_CALL_LOCAL_2:
						// a = (rA1 << 20) | (rA0 << 10) | rRecv, b = nameIdx, c = icSlot (void call)
						var rRecv2 = a & 0x3FF;
						#if hl
						var rArg02 = (a >>> 10) & 0x3FF;
						var rArg12 = a >>> 20;
						if (ic != null && vm.jitEnabled && vm.jitCallDepth == 0 && rRecv2 < frame.regCount && rArg02 < frame.regCount && rArg12 < frame.regCount
							&& vTags[regBase + rRecv2] == SwfAvm2Value.TAG_OBJ && icKinds[c] == SwfAvm2Runtime.IC_METHOD) {
							var rawR2:Dynamic = vObjs[regBase + rRecv2];
							if (Std.isOfType(rawR2, SwfAvm2Object)) {
								var objR2:SwfAvm2Object = cast rawR2;
								var gkR2 = objR2.icGuardKey;
								if (gkR2 > 0) {
									var hSljit2:Null<HlBytes> = null;
									var hJid2 = -1;
									if (icVtables[c] == gkR2) { hSljit2 = icSljit1[c]; hJid2 = icJid1[c]; }
									else if (icVtables2[c] == gkR2) { hSljit2 = icSljit2[c]; hJid2 = icJid2[c]; }
									else if (icVtables3[c] == gkR2) { hSljit2 = icSljit3[c]; hJid2 = icJid3[c]; }
									else if (icVtables4[c] == gkR2) { hSljit2 = icSljit4[c]; hJid2 = icJid4[c]; }
									if (hSljit2 != null) {
										var hdr2 = objR2.jitHdr != null ? objR2.jitHdr : objR2.ensureJitHeader();
										vm.jitVmState.setI32(0, gas - 3);
										var rc2 = SwfSljitNative.rawInvokePicFast(
											hSljit2, hJid2, objR2, hdr2, vm.jitVmState,
											vm.vTagsBytes, vm.vNumsBytes, vm.vObjsNative,
											regBase + rArg02, regBase + rArg12, 0, (frameDepth & 0xFF) << 8
										);
										if (rc2 >= 0) {
											#if avm2_jit_stats vm.jitPicEntries++; #end
											gas = vm.jitVmState.getI32(0);
											if (rc2 != 0) {
												if ((rc2 & 4) != 0) { hdr2.setI32(4, 0); objR2.dirtyGen = ++vm.dirtyCounter; }
												if ((rc2 & 2) != 0) { vm.refMutatedSinceGc = true; ++vm.dirtyCounter; }
												if ((rc2 & 0x100) != 0) { syncGasOut(curPc); vm.raiseJitTrap(rc2 & 0xFF, frameDepth); }
											}
											pc = curPc + 4;
											continue;
										}
									}
								}
							}
						}
						#end
						if (rRecv2 < frame.regCount) {
							var rFb6 = regBase + rRecv2; var tFb6 = vTags[rFb6];
							vTags[sp] = tFb6; vNums[sp] = vNums[rFb6];
							if (tFb6 == SwfAvm2Value.TAG_OBJ) vObjs[sp] = vObjs[rFb6];
						} else {
							vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null;
						}
						sp++;

					case Avm2Op.FUSED_GET_ACT_SLOT:
						if (scope1Obj != null && a < scope1Obj.slotTags.length) {
							var stA = scope1Obj.slotTags[a];
							if (stA != SwfAvm2Value.TAG_UNSET) {
								vTags[sp] = stA;
								vNums[sp] = scope1Obj.slotNums[a];
								vObjs[sp] = stA == SwfAvm2Value.TAG_OBJ ? scope1Obj.slotObjs[a] : null;
								sp++;
								gas -= 1;
								pc = curPc + 2;
								continue;
							}
						}
						var sFb0 = frame.scopeBase + 1;
						if (sFb0 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb0]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_IINCR_ACT_SLOT:
						if (scope1Obj != null && scope1Obj.classInfo == null && a < scope1Obj.slotTags.length && scope1Obj.slotTags[a] == SwfAvm2Value.TAG_INT) {
							var ivA = Std.int(scope1Obj.slotNums[a]) + 1;
							scope1Obj.slotNums[a] = (ivA : Float);
							gas -= 5;
							pc = curPc + 6;
							continue;
						}
						var sFb1 = frame.scopeBase + 1;
						if (sFb1 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb1]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_IF_ACT_LT_ICONST:
						if (scope1Obj != null && a < scope1Obj.slotTags.length) {
							var stIf = scope1Obj.slotTags[a];
							if (stIf == SwfAvm2Value.TAG_INT || stIf == SwfAvm2Value.TAG_FLOAT) {
								gas -= 3;
								pc = (scope1Obj.slotNums[a] < (b : Float)) ? c : (curPc + 4);
								continue;
							}
						}
						var sFb2 = frame.scopeBase + 1;
						if (sFb2 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb2]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_SET_PROP_ACT_FCONST, Avm2Op.FUSED_SET_PROP_ACT_ICONST:
						if (ic != null && scope1Obj != null && a < scope1Obj.slotTags.length && scope1Obj.slotTags[a] == SwfAvm2Value.TAG_OBJ) {
							var rawAC:Dynamic = scope1Obj.slotObjs[a];
							var icSA = c >>> 16;
							var isIntAC = (op == Avm2Op.FUSED_SET_PROP_ACT_ICONST);
							var fValAC:Float = isIntAC ? (b : Float) : floatConsts[b];
							var kSAC = icKinds[icSA];
							if (Std.isOfType(rawAC, SwfAvm2Object)) {
								var objAC:SwfAvm2Object = cast rawAC;
								var gkAC = objAC.icGuardKey;
								if (gkAC > 0) {
									if (kSAC == SwfAvm2Runtime.IC_UI_PROP && icVtables[icSA] == gkAC && vm.tryWriteUiPropScalarFast(objAC.uiPeer, icTargets[icSA], fValAC)) {
										gas -= 3; pc = curPc + 4; continue;
									}
									if (kSAC == SwfAvm2Runtime.IC_SLOT && icVtables[icSA] == gkAC && icWatched[icSA] == 0) {
										objAC.setSlotUnboxed(icTargets[icSA], isIntAC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValAC, null);
										gas -= 3; pc = curPc + 4; continue;
									}
									if (kSAC == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[icSA] == gkAC || icVtables2[icSA] == gkAC)) {
										objAC.setDynSlotUnboxed(icVtables[icSA] == gkAC ? icTargets[icSA] : icTargets2[icSA], isIntAC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValAC, null);
										gas -= 3; pc = curPc + 4; continue;
									}
								}
							} else if (Std.isOfType(rawAC, SwfAvm2Record)) {
								var recAC:SwfAvm2Record = cast rawAC;
								if (kSAC == SwfAvm2Runtime.IC_REC_SHAPE && recAC.canUseShapeFastPath() && recAC.shape.shapeId == icVtables[icSA]) {
									recAC.dirtyGen = ++vm.dirtyCounter;
									recAC.setShapeSlotUnboxed(icTargets[icSA], isIntAC ? SwfAvm2Value.TAG_INT : SwfAvm2Value.TAG_FLOAT, fValAC, null);
									gas -= 3; pc = curPc + 4; continue;
								}
								if (kSAC == SwfAvm2Runtime.IC_RECORD_PROP && recAC.geomKind == icVtables[icSA]) {
									vm.writeRecordIcScalar(recAC, icTargets[icSA], fValAC);
									gas -= 3; pc = curPc + 4; continue;
								}
							}
						}
						var sFb3 = frame.scopeBase + 1;
						if (sFb3 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb3]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_GET_PROP_ACT_TO_ACT:
						var sObjGA = a & 0xFFFF;
						var sDstGA = a >>> 16;
						if (ic != null && scope1Obj != null && scope1Obj.classInfo == null
							&& sObjGA < scope1Obj.slotTags.length && sDstGA < scope1Obj.slotTags.length
							&& scope1Obj.slotTags[sObjGA] == SwfAvm2Value.TAG_OBJ) {
							var rawGA:Dynamic = scope1Obj.slotObjs[sObjGA];
							var kGA = icKinds[c];
							var hitGA = false;
							// Use scratch stack slot `sp` cleanly without bumping sp, then copy to scope1Obj slot `sDstGA`
							if (Std.isOfType(rawGA, SwfAvm2Object)) {
								var objGA:SwfAvm2Object = cast rawGA;
								var gkGA = objGA.icGuardKey;
								if (gkGA > 0) {
									if (kGA == SwfAvm2Runtime.IC_UI_PROP && icVtables[c] == gkGA && SwfAvm2DisplayOps.tryReadUiPropToArena(vm, objGA.uiPeer, icTargets[c], sp)) {
										hitGA = true;
									} else if (kGA == SwfAvm2Runtime.IC_SLOT && icVtables[c] == gkGA) {
										var sidGA = icTargets[c];
										if (sidGA < objGA.slotTags.length && objGA.slotTags[sidGA] != SwfAvm2Value.TAG_UNSET) {
											var stGA = objGA.slotTags[sidGA];
											vTags[sp] = stGA; vNums[sp] = objGA.slotNums[sidGA];
											vObjs[sp] = stGA == SwfAvm2Value.TAG_OBJ ? objGA.slotObjs[sidGA] : null;
											hitGA = true;
										}
									} else if (kGA == SwfAvm2Runtime.IC_DYN_SHAPE && (icVtables[c] == gkGA || icVtables2[c] == gkGA)) {
										var dSidGA = icVtables[c] == gkGA ? icTargets[c] : icTargets2[c];
										var dTagGA = objGA.dynTags[dSidGA];
										vTags[sp] = dTagGA; vNums[sp] = objGA.dynNums[dSidGA];
										vObjs[sp] = dTagGA == SwfAvm2Value.TAG_OBJ ? objGA.dynObjs[dSidGA] : null;
										hitGA = true;
									}
								}
							} else if (Std.isOfType(rawGA, SwfAvm2Record)) {
								var recGA:SwfAvm2Record = cast rawGA;
								if (kGA == SwfAvm2Runtime.IC_REC_SHAPE && recGA.canUseShapeFastPath() && recGA.shape.shapeId == icVtables[c]) {
									recGA.readShapeSlotToArena(icTargets[c], vTags, vNums, vObjs, sp);
									hitGA = true;
								} else if (kGA == SwfAvm2Runtime.IC_RECORD_PROP && recGA.geomKind == icVtables[c]) {
									vm.readRecordIcToArena(recGA, icTargets[c], sp);
									hitGA = true;
								}
							}
							if (hitGA) {
								var outTagGA = vTags[sp];
								var outNumGA = vNums[sp];
								var outObjGA:Dynamic = outTagGA == SwfAvm2Value.TAG_OBJ ? vObjs[sp] : null;
								if (((b >>> 23) & 1) != 0 && outTagGA != SwfAvm2Value.TAG_FLOAT) {
									outNumGA = vm.numAt(sp);
									outTagGA = SwfAvm2Value.TAG_FLOAT;
									outObjGA = null;
								}
								if (outTagGA == SwfAvm2Value.TAG_OBJ || scope1Obj.slotTags[sDstGA] == SwfAvm2Value.TAG_OBJ) {
									vm.refMutatedSinceGc = true;
									scope1Obj.dirtyGen = ++vm.dirtyCounter;
								}
								scope1Obj.slotTags[sDstGA] = outTagGA;
								scope1Obj.slotNums[sDstGA] = outNumGA;
								scope1Obj.slotObjs[sDstGA] = outObjGA;
								vObjs[sp] = null;
								var spanGA = b >>> 24;
								gas -= (spanGA - 1);
								pc = curPc + spanGA;
								continue;
							}
						}
						var sFb4 = frame.scopeBase + 1;
						if (sFb4 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb4]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_GET_ELEM_ACT_TO_ACT:
						#if hl
						var sArrEA = a & 0xFFFF;
						var sIdxEA = a >>> 16;
						var sDstEA = b & 0xFFFFF;
						if (scope1Obj != null && scope1Obj.classInfo == null
							&& sArrEA < scope1Obj.slotTags.length && sIdxEA < scope1Obj.slotTags.length && sDstEA < scope1Obj.slotTags.length
							&& scope1Obj.slotTags[sArrEA] == SwfAvm2Value.TAG_OBJ && scope1Obj.slotTags[sIdxEA] == SwfAvm2Value.TAG_INT) {
							var idxEA = Std.int(scope1Obj.slotNums[sIdxEA]);
							var arrRawEA:Dynamic = scope1Obj.slotObjs[sArrEA];
							if (idxEA >= 0 && Std.isOfType(arrRawEA, Array)) {
								var arrEA:Array<Dynamic> = cast arrRawEA;
								var aoEA = SwfAvm2Array.asArrayObj(arrEA);
								var cmEA = (b >>> 20) & 0xF;
								var spanEA = b >>> 24;
								if (aoEA != null && idxEA < aoEA.length) {
									var elemEA:Dynamic = SwfAvm2Array.getObjElemFast(aoEA, idxEA);
									if (cmEA == 2) {
										var cIcEA = c >>> 16;
										if (elemEA == null) {
											var tStrEA = stringConsts[c & 0xFFFF];
											if (tStrEA != "int" && tStrEA != "uint" && tStrEA != "Number" && tStrEA != "Boolean") {
												scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_NULL; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = null;
												gas -= (spanEA - 1); pc = curPc + spanEA; continue;
											}
										} else if (ic != null && icKinds[cIcEA] == SwfAvm2Runtime.IC_COERCE_CLS && Std.isOfType(elemEA, SwfAvm2Object)) {
											var eObjA:SwfAvm2Object = cast elemEA;
											var eKeyA = eObjA.icGuardKey > 0 ? eObjA.icGuardKey
												: (eObjA.classInfo != null ? eObjA.classInfo.vtableId : (eObjA.uiPeer != null && (eObjA.uiPeer.kind : Int) > 0 ? (0x10000000 | (eObjA.uiPeer.kind : Int)) : -1));
											if (eKeyA > 0 && (icVtables[cIcEA] == eKeyA || icVtables2[cIcEA] == eKeyA)) {
												vm.refMutatedSinceGc = true;
												scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_OBJ; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = eObjA;
												gas -= (spanEA - 1); pc = curPc + spanEA; continue;
											}
										}
									} else if (cmEA == 1) {
										if (elemEA == null || SwfAvm2Undefined.is(elemEA)) {
											scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_NULL; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = null;
											gas -= (spanEA - 1); pc = curPc + spanEA; continue;
										} else if (Std.isOfType(elemEA, SwfAvm2Object) || Std.isOfType(elemEA, SwfAvm2Record)) {
											vm.refMutatedSinceGc = true;
											scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_OBJ; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = elemEA;
											gas -= (spanEA - 1); pc = curPc + spanEA; continue;
										}
									} else if (elemEA == null) {
										scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_NULL; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = null;
										gas -= (spanEA - 1); pc = curPc + spanEA; continue;
									} else if (Std.isOfType(elemEA, SwfAvm2Object) || Std.isOfType(elemEA, SwfAvm2Record)) {
										vm.refMutatedSinceGc = true;
										scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_OBJ; scope1Obj.slotNums[sDstEA] = 0.0; scope1Obj.slotObjs[sDstEA] = elemEA;
										gas -= (spanEA - 1); pc = curPc + spanEA; continue;
									}
								} else if (cmEA == 0) {
									var aiEA = SwfAvm2Array.asDenseI32(arrEA);
									if (aiEA != null && idxEA < aiEA.length) {
										scope1Obj.slotTags[sDstEA] = SwfAvm2Value.TAG_INT;
										scope1Obj.slotNums[sDstEA] = (SwfAvm2Array.getFast(aiEA, idxEA) : Float);
										scope1Obj.slotObjs[sDstEA] = null;
										gas -= (spanEA - 1); pc = curPc + spanEA; continue;
									}
								}
							}
						}
						#end
						var sFb5 = frame.scopeBase + 1;
						if (sFb5 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb5]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_CALL_ACT_1:
						// a = (sA0 << 16) | sRecv, b = nameIdx, c = icSlot (void call)
						var sRecvA1 = a & 0xFFFF;
						var sArgA1 = a >>> 16;
						if (ic != null && scope1Obj != null && sRecvA1 < scope1Obj.slotTags.length && sArgA1 < scope1Obj.slotTags.length
							&& scope1Obj.slotTags[sRecvA1] == SwfAvm2Value.TAG_OBJ && scope1Obj.slotTags[sArgA1] != SwfAvm2Value.TAG_UNSET) {
							var rawCA1:Dynamic = scope1Obj.slotObjs[sRecvA1];
							if (Std.isOfType(rawCA1, SwfAvm2Object)) {
								var objCA1:SwfAvm2Object = cast rawCA1;
								var gkCA1 = objCA1.icGuardKey;
								if (gkCA1 > 0) {
									var kCA1 = icKinds[c];
									if (kCA1 == SwfAvm2Runtime.IC_UI_CALL && icVtables[c] == gkCA1) {
										var uCodeA1 = icTargets[c];
										if (uCodeA1 == SwfAvm2DisplayOps.UCALL_LOCAL_TO_GLOBAL || uCodeA1 == SwfAvm2DisplayOps.UCALL_GLOBAL_TO_LOCAL) {
											gas -= 4; pc = curPc + 5; continue;
										}
										var stArg1 = scope1Obj.slotTags[sArgA1];
										if (uCodeA1 == SwfAvm2DisplayOps.UCALL_DISPATCH_EVENT && stArg1 == SwfAvm2Value.TAG_OBJ) {
											var rawEvA1:Dynamic = scope1Obj.slotObjs[sArgA1];
											if (Std.isOfType(rawEvA1, SwfAvm2Record)) {
												var evRecA1:SwfAvm2Record = cast rawEvA1;
												if (evRecA1.isEventRecord) {
													frame.sp = sp;
													gas -= 4;
													syncGasOut(curPc);
													objCA1.uiPeer.dispatchDirectEventRecord(evRecA1);
													reloadGasIn();
													vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
													pc = curPc + 5;
													continue;
												}
											}
										}
										vTags[sp] = stArg1;
										vNums[sp] = scope1Obj.slotNums[sArgA1];
										vObjs[sp] = stArg1 == SwfAvm2Value.TAG_OBJ ? scope1Obj.slotObjs[sArgA1] : null;
										frame.sp = sp + 1;
										syncGasOut(curPc);
										var okUA1 = SwfAvm2DisplayOps.tryExecUiCallFromArena(vm, objCA1.uiPeer, uCodeA1, sp, 1, sp, false);
										reloadGasIn();
										vTags = vm.vTags; vNums = vm.vNums; vObjs = vm.vObjs;
										vObjs[sp] = null;
										if (okUA1) {
											gas -= 4; pc = curPc + 5; continue;
										}
									}
									#if hl
									if (kCA1 == SwfAvm2Runtime.IC_METHOD && vm.jitEnabled && vm.jitCallDepth == 0) {
										var hSljA1:Null<HlBytes> = null;
										var hJidA1 = -1;
										if (icVtables[c] == gkCA1) { hSljA1 = icSljit1[c]; hJidA1 = icJid1[c]; }
										else if (icVtables2[c] == gkCA1) { hSljA1 = icSljit2[c]; hJidA1 = icJid2[c]; }
										else if (icVtables3[c] == gkCA1) { hSljA1 = icSljit3[c]; hJidA1 = icJid3[c]; }
										else if (icVtables4[c] == gkCA1) { hSljA1 = icSljit4[c]; hJidA1 = icJid4[c]; }
										if (hSljA1 != null) {
											if (scope1Cap != scope1Obj.slotTags.length) {
												scope1TagsB = HlBytes.getArray(scope1Obj.slotTags);
												scope1NumsB = HlBytes.getArray(scope1Obj.slotNums);
												scope1ObjsN = scope1Obj.rawSlotObjsNative();
												scope1Cap = scope1Obj.slotTags.length;
											}
											var hdrA1 = objCA1.jitHdr != null ? objCA1.jitHdr : objCA1.ensureJitHeader();
											vm.jitVmState.setI32(0, gas - 4);
											var rcA1 = SwfSljitNative.rawInvokePicFast(
												hSljA1, hJidA1, objCA1, hdrA1, vm.jitVmState,
												scope1TagsB, scope1NumsB, scope1ObjsN,
												sArgA1, -2, 0, (frameDepth & 0xFF) << 8
											);
											if (rcA1 >= 0) {
												#if avm2_jit_stats vm.jitPicEntries++; #end
												gas = vm.jitVmState.getI32(0);
												if (rcA1 != 0) {
													if ((rcA1 & 4) != 0) { hdrA1.setI32(4, 0); objCA1.dirtyGen = ++vm.dirtyCounter; }
													if ((rcA1 & 2) != 0) { vm.refMutatedSinceGc = true; ++vm.dirtyCounter; }
													if ((rcA1 & 0x100) != 0) { syncGasOut(curPc); vm.raiseJitTrap(rcA1 & 0xFF, frameDepth); }
												}
												pc = curPc + 5;
												continue;
											}
										}
									}
									#end
								}
							}
						}
						var sFb6 = frame.scopeBase + 1;
						if (sFb6 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb6]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_CALL_ACT_2:
						// a = (sA1 << 20) | (sA0 << 10) | sRecv, b = nameIdx, c = icSlot (void call)
						#if hl
						var sRecvA2 = a & 0x3FF;
						var sArg0A2 = (a >>> 10) & 0x3FF;
						var sArg1A2 = a >>> 20;
						if (ic != null && vm.jitEnabled && vm.jitCallDepth == 0 && scope1Obj != null && icKinds[c] == SwfAvm2Runtime.IC_METHOD) {
							var sLenA2 = scope1Obj.slotTags.length;
							if (sRecvA2 < sLenA2 && sArg0A2 < sLenA2 && sArg1A2 < sLenA2 && scope1Obj.slotTags[sRecvA2] == SwfAvm2Value.TAG_OBJ
								&& scope1Obj.slotTags[sArg0A2] != SwfAvm2Value.TAG_UNSET && scope1Obj.slotTags[sArg1A2] != SwfAvm2Value.TAG_UNSET) {
								var rawCA2:Dynamic = scope1Obj.slotObjs[sRecvA2];
								if (Std.isOfType(rawCA2, SwfAvm2Object)) {
									var objCA2:SwfAvm2Object = cast rawCA2;
									var gkCA2 = objCA2.icGuardKey;
									if (gkCA2 > 0) {
										var hSljA2:Null<HlBytes> = null;
										var hJidA2 = -1;
										if (icVtables[c] == gkCA2) { hSljA2 = icSljit1[c]; hJidA2 = icJid1[c]; }
										else if (icVtables2[c] == gkCA2) { hSljA2 = icSljit2[c]; hJidA2 = icJid2[c]; }
										else if (icVtables3[c] == gkCA2) { hSljA2 = icSljit3[c]; hJidA2 = icJid3[c]; }
										else if (icVtables4[c] == gkCA2) { hSljA2 = icSljit4[c]; hJidA2 = icJid4[c]; }
										if (hSljA2 != null) {
											if (scope1Cap != sLenA2) {
												scope1TagsB = HlBytes.getArray(scope1Obj.slotTags);
												scope1NumsB = HlBytes.getArray(scope1Obj.slotNums);
												scope1ObjsN = scope1Obj.rawSlotObjsNative();
												scope1Cap = sLenA2;
											}
											var hdrA2 = objCA2.jitHdr != null ? objCA2.jitHdr : objCA2.ensureJitHeader();
											vm.jitVmState.setI32(0, gas - 6);
											var rcA2 = SwfSljitNative.rawInvokePicFast(
												hSljA2, hJidA2, objCA2, hdrA2, vm.jitVmState,
												scope1TagsB, scope1NumsB, scope1ObjsN,
												sArg0A2, sArg1A2, 0, (frameDepth & 0xFF) << 8
											);
											if (rcA2 >= 0) {
												#if avm2_jit_stats vm.jitPicEntries++; #end
												gas = vm.jitVmState.getI32(0);
												if (rcA2 != 0) {
													if ((rcA2 & 4) != 0) { hdrA2.setI32(4, 0); objCA2.dirtyGen = ++vm.dirtyCounter; }
													if ((rcA2 & 2) != 0) { vm.refMutatedSinceGc = true; ++vm.dirtyCounter; }
													if ((rcA2 & 0x100) != 0) { syncGasOut(curPc); vm.raiseJitTrap(rcA2 & 0xFF, frameDepth); }
												}
												pc = curPc + 7;
												continue;
											}
										}
									}
								}
							}
						}
						#end
						var sFb7 = frame.scopeBase + 1;
						if (sFb7 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb7]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_IF_ACT_LT_ACT:
						if (scope1Obj != null && a < scope1Obj.slotTags.length && b < scope1Obj.slotTags.length
							&& scope1Obj.slotTags[a] == SwfAvm2Value.TAG_INT) {
							var ltTag = scope1Obj.slotTags[b];
							if (ltTag == SwfAvm2Value.TAG_INT || ltTag == SwfAvm2Value.TAG_FLOAT) {
								gas -= 4;
								pc = (scope1Obj.slotNums[a] < scope1Obj.slotNums[b]) ? c : (curPc + 5);
								continue;
							}
						}
						var sFbAA = frame.scopeBase + 1;
						if (sFbAA < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFbAA]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_IINCR_IF_ACT_LT_ACT:
						if (scope1Obj != null && scope1Obj.classInfo == null
							&& a < scope1Obj.slotTags.length && b < scope1Obj.slotTags.length
							&& scope1Obj.slotTags[a] == SwfAvm2Value.TAG_INT) {
							var limTagAA = scope1Obj.slotTags[b];
							if (limTagAA == SwfAvm2Value.TAG_INT || limTagAA == SwfAvm2Value.TAG_FLOAT) {
								var nxtAA = Std.int(scope1Obj.slotNums[a]) + 1;
								scope1Obj.slotNums[a] = (nxtAA : Float);
								gas -= 10;
								pc = ((nxtAA : Float) < scope1Obj.slotNums[b]) ? c : (curPc + 11);
								continue;
							}
						}
						var sFbIAA = frame.scopeBase + 1;
						if (sFbIAA < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFbIAA]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_IINCR_IF_ACT_LT_ICONST:
						if (scope1Obj != null && scope1Obj.classInfo == null && a < scope1Obj.slotTags.length && scope1Obj.slotTags[a] == SwfAvm2Value.TAG_INT) {
							var ivAI = Std.int(scope1Obj.slotNums[a]) + 1;
							scope1Obj.slotNums[a] = (ivAI : Float);
							gas -= 9;
							pc = (ivAI < b) ? c : (curPc + 10);
							continue;
						}
						var sFb8 = frame.scopeBase + 1;
						if (sFb8 < vm.scopeTop) vm.writeBoxedAt(sp, vm.sVals[sFb8]);
						else { vTags[sp] = SwfAvm2Value.TAG_UNDEFINED; vNums[sp] = 0.0; vObjs[sp] = null; }
						sp++;

					case Avm2Op.FUSED_INCR_IF_LOCAL_LT_ICONST, Avm2Op.FUSED_INCR_IF_LOCAL_LT_LOCAL:
						if (a < frame.regCount) {
							var counter = regBase + a;
							var constant = op == Avm2Op.FUSED_INCR_IF_LOCAL_LT_ICONST;
							if ((constant || b < frame.regCount) && vTags[counter] == SwfAvm2Value.TAG_INT) {
								var tag = constant ? SwfAvm2Value.TAG_INT : vTags[regBase + b];
								if (tag == SwfAvm2Value.TAG_INT || tag == SwfAvm2Value.TAG_FLOAT) {
									var value = Std.int(vNums[counter]) + 1;
									vNums[counter] = (value : Float);
									var bound:Float = constant ? (b : Float) : vNums[regBase + b];
									gas -= 3;
									pc = ((value : Float) < bound) ? c : (curPc + 4);
									continue;
								}
							}
							var iv = vm.intAt(counter) + 1;
							vTags[counter] = SwfAvm2Value.TAG_INT;
							vNums[counter] = (iv : Float);
							vObjs[counter] = null;
						}

					case Avm2Op.THROW:
						syncGasOut(curPc);
						vm.throwAt(--sp);

					case Avm2Op.UNSUPPORTED:
						syncGasOut(curPc);
						throw 'unsupported ABC opcode ${stringConsts[a]} in ${body.debugName}';

					default:
						syncGasOut(curPc);
						throw 'invalid tape opcode $op in ${body.debugName}';
					}
					pc = next;
				}
			}
		}

		syncGasOut(curPc);
		vm.retTag = SwfAvm2Value.TAG_NULL;
		vm.retNum = 0.0;
		vm.retObj = null;
	}

	public static function growFrameRegisters(vm:SwfAvm2Runtime, frame:ArenaFrame, newRegCount:Int, maxStack:Int):Void {
		// Save popped value that triggered SET_LOCAL
		var valIdx = frame.sp;
		frame.grownPendingTag = vm.vTags[valIdx];
		frame.grownPendingNum = vm.vNums[valIdx];
		frame.grownPendingObj = vm.vObjs[valIdx];

		var delta = newRegCount - frame.regCount;
		var stackDepth = frame.sp - frame.stackBase;
		vm.ensureArenaCapacity(frame.stackBase + delta + stackDepth + maxStack + 64);

		// Shift active operand stack up by `delta`
		var k = stackDepth - 1;
		while (k >= 0) {
			var src = frame.stackBase + k;
			var dst = src + delta;
			vm.vTags[dst] = vm.vTags[src];
			vm.vNums[dst] = vm.vNums[src];
			vm.vObjs[dst] = vm.vObjs[src];
			k--;
		}
		for (r in frame.regCount...newRegCount) {
			var idx = frame.regBase + r;
			vm.vTags[idx] = SwfAvm2Value.TAG_UNDEFINED;
			vm.vNums[idx] = 0.0;
			vm.vObjs[idx] = null;
		}
		frame.regCount = newRegCount;
		frame.stackBase += delta;
		frame.sp += delta;
	}

	public static function popRuntimeNameFromArena(vm:SwfAvm2Runtime, curSp:Int, nk:ResolvedNameKind):String {
		return switch (nk) {
			case RQName(local, _, _), RMulti(local, _):
				vm.runtimePopAdjustedSp = curSp;
				local;
			case RTypeApply(_, _, fullName):
				vm.runtimePopAdjustedSp = curSp;
				fullName;
			case RRuntimeName(local):
				vm.runtimePopAdjustedSp = curSp - 1;
				local;
			case RLate(_):
				vm.runtimePopAdjustedSp = curSp - 1;
				vm.stringAt(curSp - 1);
			case RRuntimeLate:
				vm.runtimePopAdjustedSp = curSp - 2;
				vm.stringAt(curSp - 1);
		};
	}
}
