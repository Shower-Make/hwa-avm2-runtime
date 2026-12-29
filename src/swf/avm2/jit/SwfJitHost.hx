package swf.avm2.jit;

import swf.avm2.*;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.jit.SwfAbcToHlJit.JitHostOp;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
#if hl
import hl.Bytes as HlBytes;
#end

/** Bridge typed JIT code to the active VM, including nested dispatch, slots and domain memory. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfJitHost {
	public static function callback(vm:SwfAvm2Runtime, hop:Int, descId:Int, arg0:Float, arg1:Float):Float {
		var recv = vm.jitActiveReceiver;
		var bundle = vm.jitActiveBundle;
		if (recv == null || bundle == null)
			return 0.0;
		var activeGasRef = vm.jitActiveGasRef != null ? vm.jitActiveGasRef : vm.jitGasRef;
		#if hl
		var activeVmState = vm.jitActiveVmState != null ? vm.jitActiveVmState : vm.jitVmState;
		var isNat = bundle.isNativeHlJit && bundle.nativeDispatch != null;
		var curGas = isNat ? activeVmState.getI32(0) : activeGasRef[0];
		#else
		var isNat = false;
		var curGas = activeGasRef[0];
		#end
		if (vm.jitLastSyncedGas > curGas)
			vm.totalInstructionsExecuted += (vm.jitLastSyncedGas - curGas);
		vm.remaining = curGas;
		vm.jitLastSyncedGas = vm.remaining;

		var out:Float = 0.0;
		try {
			switch (hop) {
				case JitHostOp.MATH_RANDOM:
					out = vm.nextRandom();
				case JitHostOp.MATH_ROUND:
					out = (!Math.isFinite(arg0) || arg0 == 0.0) ? arg0 : Math.ffloor(arg0 + 0.5);
				case JitHostOp.GET_THIS_NUM:
					if (vm.jitActiveMethodId >= 0 && bundle.writesAnySlot[vm.jitActiveMethodId] && recv.classInfo != null)
						syncSlots(vm, recv, recv.classInfo, bundle.methods[vm.jitActiveMethodId].writtenSlotIds);
					var pName = bundle.propNames[descId];
					out = SwfAvm2Runtime.toNumber(vm.getProperty(recv, pName));
				case JitHostOp.SET_THIS_NUM:
					if (vm.jitActiveMethodId >= 0 && bundle.writesAnySlot[vm.jitActiveMethodId] && recv.classInfo != null)
						syncSlots(vm, recv, recv.classInfo, bundle.methods[vm.jitActiveMethodId].writtenSlotIds);
					var wpName = bundle.propNames[descId];
					vm.setProperty(recv, wpName, arg0);
				case JitHostOp.CALL_THIS, JitHostOp.CALL_SUBPROP:
					if (vm.jitActiveMethodId >= 0 && bundle.writesAnySlot[vm.jitActiveMethodId] && recv.classInfo != null)
						syncSlots(vm, recv, recv.classInfo, bundle.methods[vm.jitActiveMethodId].writtenSlotIds);
					var desc = bundle.hostCalls[descId];
					var target:Dynamic;
					if (hop == JitHostOp.CALL_THIS) {
						target = recv;
					} else if (recv.has(desc.propName) || vm.nativeMethod(recv, desc.propName) != null || recv.isDynamicObject()) {
						target = vm.getProperty(recv, desc.propName);
					} else {
						var lexTarget:Dynamic = vm.global.has(desc.propName) ? vm.global.get(desc.propName) : vm.resolveClassOrAsset(desc.propName);
						target = lexTarget != null ? lexTarget : vm.getProperty(recv, desc.propName);
					}
					var cArgs:Array<Dynamic> = switch (desc.nargs) {
						case 0: [];
						case 1: [desc.argIsStr0 ? (desc.str0 : Dynamic) : (arg0 : Dynamic)];
						default: [
							desc.argIsStr0 ? (desc.str0 : Dynamic) : (arg0 : Dynamic),
							desc.argIsStr1 ? (desc.str1 : Dynamic) : (arg1 : Dynamic)
						];
					};
					var res = vm.callBoxedProperty(target, desc.methodName, null, cArgs);
					if (desc.wantRet)
						out = SwfAvm2Runtime.toNumber(res);
				case swf.avm2.jit.SwfAbcToHlJit.JitHostOp.ARR_GROW_VEC0, swf.avm2.jit.SwfAbcToHlJit.JitHostOp.ARR_GROW_VEC1:
					var targetArr = hop == swf.avm2.jit.SwfAbcToHlJit.JitHostOp.ARR_GROW_VEC0 ? vm.jitActiveArr0 : vm.jitActiveArr1;
					if (targetArr != null) {
						var gIdx = SwfAvm2Builtins.floatToInt32Fast(arg0);
						var gVal = SwfAvm2Builtins.floatToInt32Fast(arg1);
						#if hl
						var ai = SwfAvm2Array.asDenseI32(targetArr);
						if (ai != null && gIdx == ai.length) {
							ai.push(gVal);
							if (isNat) {
								var wIdx = hop == swf.avm2.jit.SwfAbcToHlJit.JitHostOp.ARR_GROW_VEC0 ? 0 : 1;
								activeVmState.setI32(wIdx == 0 ? 24 : 28, ai.length);
								swf.avm2.jit.SwfSljitNative.updateVecPtr(wIdx, SwfAvm2Array.rawBytes(ai));
							}
						} else
						#end
						if (gIdx >= 0 && gIdx < 1000000) {
							SwfAvm2Array.ensureBoxed(targetArr);
							while (targetArr.length <= gIdx) targetArr.push(SwfAvm2Undefined.VALUE);
							targetArr[gIdx] = gVal;
							if (isNat) {
								#if hl
								activeVmState.setI32(hop == swf.avm2.jit.SwfAbcToHlJit.JitHostOp.ARR_GROW_VEC0 ? 24 : 28, 0);
								#end
							}
						}
					}
				default:
			}
		} catch (e:Dynamic) {
			vm.jitPendingError = e;
			vm.jitLastSyncedGas = vm.remaining;
			#if hl
			if (isNat) {
				activeVmState.setI32(0, vm.remaining);
				activeVmState.setI32(8, 6);
			} else {
				activeGasRef[0] = vm.remaining;
				activeGasRef[2] = 6;
			}
			#else
			activeGasRef[0] = vm.remaining;
			activeGasRef[2] = 6;
			#end
			return 0.0;
		}

		vm.jitLastSyncedGas = vm.remaining;
		#if hl
		if (isNat) {
			activeVmState.setI32(0, vm.remaining);
			if (vm.domainMemory != null) {
				activeVmState.setI32(12, vm.domainMemory.byteLength);
				swf.avm2.jit.SwfSljitNative.updateVecPtr(2, @:privateAccess vm.domainMemory.data.b);
			} else {
				activeVmState.setI32(12, 0);
				swf.avm2.jit.SwfSljitNative.updateVecPtr(2, activeVmState);
			}
			if (vm.jitActiveVec0 != null) {
				activeVmState.setI32(24, vm.jitActiveVec0.getLength());
				swf.avm2.jit.SwfSljitNative.updateVecPtr(0, vm.jitActiveVec0.isIntVec ? HlBytes.getArray(vm.jitActiveVec0.intItems) : HlBytes.getArray(vm.jitActiveVec0.floatItems));
			} else if (vm.jitActiveArr0 != null) {
				var dai0 = SwfAvm2Array.asDenseI32(vm.jitActiveArr0);
				if (dai0 != null) {
					activeVmState.setI32(24, dai0.length);
					swf.avm2.jit.SwfSljitNative.updateVecPtr(0, SwfAvm2Array.rawBytes(dai0));
				} else {
					activeVmState.setI32(24, 0);
				}
			}
			if (vm.jitActiveVec1 != null) {
				activeVmState.setI32(28, vm.jitActiveVec1.getLength());
				swf.avm2.jit.SwfSljitNative.updateVecPtr(1, vm.jitActiveVec1.isIntVec ? HlBytes.getArray(vm.jitActiveVec1.intItems) : HlBytes.getArray(vm.jitActiveVec1.floatItems));
			} else if (vm.jitActiveArr1 != null) {
				var dai1 = SwfAvm2Array.asDenseI32(vm.jitActiveArr1);
				if (dai1 != null) {
					activeVmState.setI32(28, dai1.length);
					swf.avm2.jit.SwfSljitNative.updateVecPtr(1, SwfAvm2Array.rawBytes(dai1));
				} else {
					activeVmState.setI32(28, 0);
				}
			}
		} else {
			activeGasRef[0] = vm.remaining;
		}
		#else
		activeGasRef[0] = vm.remaining;
		#end
		return out;
	}

	public static function syncSlots(vm:SwfAvm2Runtime, activeReceiver:SwfAvm2Object, activeCls:AbcClassInfo, writtenIds:Array<Int>):Void {
		if (vm.host == null || writtenIds.length == 0)
			return;
		var isLib = activeReceiver.clip != null && activeReceiver.clip == vm.host.library;
		for (sid in writtenIds) {
			var st = activeCls.slotsById.get(sid);
			if (st != null && (isLib || vm.host.isWatchedSlotProperty(st.name)))
				vm.host.propertySet(activeReceiver, st.name, activeReceiver.getSlot(sid));
		}
	}

	#if hl
	public static function runBound(vm:SwfAvm2Runtime, receiver:SwfAvm2Object, cls:AbcClassInfo, jid:Int, body:Avm2DecodedBody, depth:Int):Void {
		var bundle = cls.jitModule;
		if (tryRun(vm, receiver, cls, bundle, jid, vm.current.regBase + 1, depth)) {
			#if avm2_jit_stats bundle.methods[jid].entries++; #end
		} else {
			// Only pre-entry argument validation can return false.
			vm.executeTape(vm.current, body, true);
		}
	}
	#end

	public static function tryRun(vm:SwfAvm2Runtime, activeReceiver:SwfAvm2Object, activeCls:AbcClassInfo,
			bundle:SwfClassJitBundle, jid:Int, argBase:Int, depthIdx:Int):Bool {
		if (activeReceiver.slotTags.length <= activeCls.maxSlotId)
			@:privateAccess activeReceiver.ensureSlotCapacity(activeCls.maxSlotId);

		var rm = bundle.methods[jid];
		var vec0:Null<SwfAvm2Vector> = null;
		var vec1:Null<SwfAvm2Vector> = null;
		var arr0:Null<Array<Dynamic>> = null;
		var arr1:Null<Array<Dynamic>> = null;
		#if hl
		var denseArr0:Null<hl.types.ArrayBytes.ArrayI32> = null;
		var denseArr1:Null<hl.types.ArrayBytes.ArrayI32> = null;
		#end
		if (rm.hasVecOps) {
			for (vi in 0...rm.vecBindings.length) {
				var vb = rm.vecBindings[vi];
				var vObj:Dynamic = vb.isParam ? vm.vObjs[argBase + vb.index]
					: (activeReceiver.slotTags[vb.index] == SwfAvm2Value.TAG_OBJ ? activeReceiver.slotObjs[vb.index] : null);
				if (vb.elemKind == swf.avm2.jit.SwfAbcToHlJit.JitValKind.JArrayInt) {
					if (vObj != null && !Std.isOfType(vObj, Array))
						return false;
					var aCast:Null<Array<Dynamic>> = vObj != null ? cast vObj : null;
					#if hl
					if (aCast != null) {
						var dai = SwfAvm2Array.asDenseI32(aCast);
						if (dai == null) return false;
						if (vi == 0) denseArr0 = dai; else denseArr1 = dai;
					}
					#else
					if (aCast != null) return false;
					#end
					if (vi == 0) arr0 = aCast; else arr1 = aCast;
				} else {
					var vec:Null<SwfAvm2Vector> = Std.isOfType(vObj, SwfAvm2Vector) ? cast vObj : null;
					if (rm.hasVecWrite && vec != null && !vec.fixed && vec.getLength() == 0)
						return false;
					if (rm.hasVecWrite && vec != null)
						vec.markScalarMutated();
					if (vi == 0) vec0 = vec; else vec1 = vec;
				}
			}
		}

		var dm:Null<SwfAvm2ByteArray> = (rm.usesDomainMemory || bundle.usesDomainMemory) ? vm.ensureDomainMemory() : vm.domainMemory;
		var prevRecv = vm.jitActiveReceiver;
		var prevBundle = vm.jitActiveBundle;
		var prevMethodId = vm.jitActiveMethodId;
		var prevArr0 = vm.jitActiveArr0;
		var prevArr1 = vm.jitActiveArr1;
		var prevVec0 = vm.jitActiveVec0;
		var prevVec1 = vm.jitActiveVec1;
		var prevGasRef = vm.jitActiveGasRef;
		var prevSyncedGas = vm.jitLastSyncedGas;
		#if hl
		var prevVmState = vm.jitActiveVmState;
		#end

		var frameGasRef:Array<Int> = vm.jitCallDepth > 0 ? [vm.remaining, depthIdx, 0] : vm.jitGasRef;
		vm.jitActiveReceiver = activeReceiver;
		vm.jitActiveBundle = bundle;
		vm.jitActiveMethodId = jid;
		vm.jitActiveArr0 = arr0;
		vm.jitActiveArr1 = arr1;
		vm.jitActiveVec0 = vec0;
		vm.jitActiveVec1 = vec1;
		vm.jitActiveGasRef = frameGasRef;
		vm.jitLastSyncedGas = vm.remaining;
		vm.jitCallDepth++;
		var hostFn = vm.getJitHostCallback();

		inline function restoreJitFrame() {
			vm.jitCallDepth--;
			vm.jitActiveReceiver = prevRecv;
			vm.jitActiveBundle = prevBundle;
			vm.jitActiveMethodId = prevMethodId;
			vm.jitActiveArr0 = prevArr0;
			vm.jitActiveArr1 = prevArr1;
			vm.jitActiveVec0 = prevVec0;
			vm.jitActiveVec1 = prevVec1;
			vm.jitActiveGasRef = prevGasRef;
			vm.jitLastSyncedGas = prevSyncedGas;
			#if hl
			vm.jitActiveVmState = prevVmState;
			#end
		}

		var trapCode = 0;
		#if hl
		if (bundle.isNativeHlJit && bundle.nativeDispatch != null) {
			var frameVmState:HlBytes = vm.jitCallDepth > 1 ? new HlBytes(40) : vm.jitVmState;
			vm.jitActiveVmState = frameVmState;
			var len0 = vec0 != null ? vec0.getLength() : (denseArr0 != null ? denseArr0.length : -1);
			var len1 = vec1 != null ? vec1.getLength() : (denseArr1 != null ? denseArr1.length : -1);
			frameVmState.setI32(0, vm.remaining);
			frameVmState.setI32(4, depthIdx);
			frameVmState.setI32(8, 0);
			frameVmState.setI32(12, dm != null ? dm.byteLength : 0);
			frameVmState.setF64(16, 0.0);
			frameVmState.setI32(24, len0);
			frameVmState.setI32(28, len1);
			var sTagsBytes:HlBytes = HlBytes.getArray(activeReceiver.slotTags);
			var sNumsBytes:HlBytes = HlBytes.getArray(activeReceiver.slotNums);
			var aNumsBytes:HlBytes = HlBytes.getArray(vm.vNums);
			var dmBytes:HlBytes = dm != null ? @:privateAccess dm.data.b : frameVmState;
			var v0Bytes:HlBytes = vec0 != null ? (vec0.isIntVec ? HlBytes.getArray(vec0.intItems) : HlBytes.getArray(vec0.floatItems))
				: (denseArr0 != null ? @:privateAccess denseArr0.bytes : frameVmState);
			var v1Bytes:HlBytes = vec1 != null ? (vec1.isIntVec ? HlBytes.getArray(vec1.intItems) : HlBytes.getArray(vec1.floatItems))
				: (denseArr1 != null ? @:privateAccess denseArr1.bytes : frameVmState);
			var rTag:Int;
			if (rm.canBindObjectHost) {
				frameVmState.setI32(32, 0);
				rTag = SwfSljitNative.rawInvokeBundleObj(bundle.sljitHandle, jid, activeReceiver, activeReceiver.ensureJitHeader(),
					frameVmState, vm.vTagsBytes, vm.vNumsBytes, vm.vObjsNative, argBase, vm.jitRetObjBox, dmBytes, v0Bytes, v1Bytes, hostFn);
				if (rTag < 0) {
					restoreJitFrame();
					return false;
				}
				if (frameVmState.getI32(32) != 0)
					vm.refMutatedSinceGc = true;
			} else {
				rTag = bundle.nativeDispatch(jid, sTagsBytes, sNumsBytes, frameVmState, aNumsBytes, argBase, dmBytes, v0Bytes, v1Bytes, hostFn);
			}
			var endGas = frameVmState.getI32(0);
			if (vm.jitLastSyncedGas > endGas)
				vm.totalInstructionsExecuted += (vm.jitLastSyncedGas - endGas);
			restoreJitFrame();
			vm.remaining = endGas;
			trapCode = frameVmState.getI32(8);
			if (bundle.writesAnySlot[jid]) {
				activeReceiver.dirtyGen = vm.bumpDirtyGen();
				syncSlots(vm, activeReceiver, activeCls, rm.writtenSlotIds);
			}
			if (trapCode != 0)
				vm.raiseJitTrap(trapCode, depthIdx);
			vm.retTag = rTag;
			vm.retNum = frameVmState.getF64(16);
			vm.retObj = null;
			return true;
		}
		#end

		frameGasRef[0] = vm.remaining;
		frameGasRef[1] = depthIdx;
		frameGasRef[2] = 0;
		var rVal = 0.0;
		var endRegGas = vm.remaining;
		try {
			rVal = SwfAbcToHlJit.executeRegDispatch(bundle, jid, activeReceiver.slotTags, activeReceiver.slotNums, vm.vNums, argBase, frameGasRef, dm, vec0, vec1, hostFn, arr0, arr1);
			endRegGas = frameGasRef[0];
			if (vm.jitLastSyncedGas > endRegGas)
				vm.totalInstructionsExecuted += (vm.jitLastSyncedGas - endRegGas);
		} catch (e:Dynamic) {
			restoreJitFrame();
			throw e;
		}
		restoreJitFrame();
		vm.remaining = endRegGas;
		trapCode = frameGasRef[2];
		if (bundle.writesAnySlot[jid]) {
			activeReceiver.dirtyGen = vm.bumpDirtyGen();
			syncSlots(vm, activeReceiver, activeCls, rm.writtenSlotIds);
		}
		if (trapCode != 0)
			vm.raiseJitTrap(trapCode, depthIdx);
		vm.retTag = rm.retTag;
		vm.retNum = rVal;
		vm.retObj = null;
		return true;
	}
}
