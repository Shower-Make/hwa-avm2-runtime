package swf.avm2;

import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;

/** Trace the live VM roots and reclaim unreachable AVM2 objects and detached branches. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2GarbageCollector {
	public static function collect(vm:SwfAvm2Runtime):Int {
		vm.allocsSinceGc = 0;
		vm.refMutatedSinceGc = false;
		var epoch = SwfAvm2Runtime.nextGcEpoch++;
		if (SwfAvm2Runtime.nextGcEpoch <= 0)
			SwfAvm2Runtime.nextGcEpoch = 1;
		var objQueue = vm.gcObjQueue;
		var valQueue = vm.gcValQueue;
		objQueue.resize(0);
		valQueue.resize(0);
		var seenArrs:Array<Array<Dynamic>> = null;

		inline function markObj(o:Null<SwfAvm2Object>):Void {
			if (o != null && !o.disposed && o.objId > 0 && o._gcMark != epoch) {
				o._gcMark = epoch;
				objQueue.push(o);
			}
		}
		function enqueueVal(v:Dynamic):Void {
			if (v == null || Std.isOfType(v, Int) || Std.isOfType(v, Float) || Std.isOfType(v, String) || Std.isOfType(v, Bool) || SwfAvm2Undefined.is(v))
				return;
			if (Std.isOfType(v, SwfAvm2Object)) {
				markObj(cast v);
				return;
			}
			if (Std.isOfType(v, SwfAvm2Function)) {
				var fn:SwfAvm2Function = cast v;
				if (fn._gcMark != epoch) {
					fn._gcMark = epoch;
					markObj(fn.owner);
					var cs = fn.capturedScopes;
					for (i in 0...cs.length)
						valQueue.push(cs[i].value);
				}
				return;
			}
			valQueue.push(v);
		}

		markObj(vm.global);
		var hasDetached = vm.uiContext != null && vm.uiContext.hasDetachedBranches();
		if (hasDetached) {
			for (cname => st in vm.classStatics) {
				if (!vm.uiContext.isDetachedClassName(cname))
					markObj(st);
			}
			for (co in vm.classObjects) {
				if (vm.uiContext.isDetachedClassName(co.className)
					|| (co.classInfo != null && vm.uiContext.isDetachedUnit(co.classInfo.unitIndex)))
					continue;
				if (co._gcMark != epoch) {
					co._gcMark = epoch;
					var proto = @:privateAccess co.prototypeRecord;
					if (proto != null)
						valQueue.push(proto);
				}
			}
		} else {
			for (st in vm.classStatics)
				markObj(st);
			for (co in vm.classObjects) {
				if (co._gcMark != epoch) {
					co._gcMark = epoch;
					var proto = @:privateAccess co.prototypeRecord;
					if (proto != null)
						valQueue.push(proto);
				}
			}
		}
		for (peer in vm.peers)
			markObj(peer);
		for (peer in vm.peersByClipUid)
			markObj(peer);
		for (_ => obj in vm.heapObjects)
			if (obj != null && !obj.disposed && obj.clip != null && !@:privateAccess obj.clip.disposed)
				markObj(obj);
		for (hr in vm.hostRoots)
			markObj(hr);
		for (ht in vm.hostTokens)
			enqueueVal(ht);
		for (rf in vm.registeredFonts)
			enqueueVal(rf);
		if (vm.appDomainRecord != null)
			enqueueVal(vm.appDomainRecord);
		if (vm.domainMemory != null)
			vm.domainMemory._gcMark = epoch;
		vm.network.traceGcRoots(enqueueVal);
		vm.desktop.traceGcRoots(enqueueVal);
		vm.gameInput.traceRoots(enqueueVal);
		vm.diagnostics.traceRoots(enqueueVal);
		vm.sensors.traceRoots(enqueueVal);
		if (vm.uiContext != null)
			vm.uiContext.traceGcRoots(enqueueVal);
		if (vm.onTraceHostRoots != null)
			vm.onTraceHostRoots(enqueueVal);
		// retObj is the VM's transient return register. Once execution has returned to the
		// host, durable host-held values must be pinned explicitly with pinHostObject().
		if (vm.current != null && vm.retTag == SwfAvm2Value.TAG_OBJ && vm.retObj != null)
			enqueueVal(vm.retObj);
		if (vm.jitActiveReceiver != null)
			markObj(vm.jitActiveReceiver);
		if (vm.jitActiveArr0 != null)
			enqueueVal(vm.jitActiveArr0);
		if (vm.jitActiveArr1 != null)
			enqueueVal(vm.jitActiveArr1);
		if (vm.jitActiveVec0 != null)
			enqueueVal(vm.jitActiveVec0);
		if (vm.jitActiveVec1 != null)
			enqueueVal(vm.jitActiveVec1);
		#if hl
		if (vm.wholeActiveDepth == 0 && vm.wholeGcObjsByDepth != null) {
			var byDepthIdle = vm.wholeGcObjsByDepth;
			for (wd in 0...SwfAvm2Runtime.MAX_WHOLE_DEPTH) {
				var dObjs = byDepthIdle[wd];
				if (dObjs == null) continue;
				for (pi in 0...64) {
					var pr:Dynamic = dObjs[64 + pi];
					if (pr != null && Std.isOfType(pr, SwfAvm2Record)) {
						var pRec:SwfAvm2Record = cast pr;
						if (!pRec.hasRawValues() && pRec.extTags == null)
							pRec.scrubPooledInlineSlots();
					}
				}
			}
		}
		if (vm.wholeActiveDepth > 0 && vm.wholeGcObjsByDepth != null) {
			var byDepth = vm.wholeGcObjsByDepth;
			for (wd in 0...vm.wholeActiveDepth) {
				var wObjs = byDepth[wd];
				if (wObjs == null) continue;
				for (i in 0...SwfAvm2Runtime.WHOLE_SIO_STRIDE) {
					var so:Dynamic = wObjs[i];
					if (so != null) enqueueVal(so);
				}
				var pBase = SwfAvm2Runtime.WHOLE_SIO_STRIDE;
				var vBase = pBase + SwfAvm2Runtime.WHOLE_ROOT_SLOTS;
				for (i in 0...SwfAvm2Runtime.WHOLE_ROOT_SLOTS) {
					var po:Dynamic = wObjs[pBase + i];
					if (po != null) enqueueVal(po);
					var vo:Dynamic = wObjs[vBase + i];
					if (vo != null) enqueueVal(vo);
				}
			}
		}
		#end

		if (vm.current != null) {
			var f = vm.current;
			while (f != null) {
				markObj(f.receiver);
				if (f.outerScopes != null)
					for (s in f.outerScopes)
						enqueueVal(s.value);
				var lim = f.sp > (f.regBase + f.regCount) ? f.sp : (f.regBase + f.regCount);
				if (lim > vm.arenaCap)
					lim = vm.arenaCap;
				for (idx in f.regBase...lim)
					if (vm.vTags[idx] == SwfAvm2Value.TAG_OBJ)
						enqueueVal(vm.vObjs[idx]);
				f = f.previous;
			}
			for (si in 0...vm.scopeTop)
				enqueueVal(vm.sVals[si]);
		}

		while (objQueue.length > 0 || valQueue.length > 0) {
			while (objQueue.length > 0) {
				var obj = objQueue.pop();
				if (obj.shape.propCount > 0) {
					for (di in 0...obj.shape.propCount)
						if (obj.dynTags[di] == SwfAvm2Value.TAG_OBJ && obj.dynObjs[di] != null)
							enqueueVal(obj.dynObjs[di]);
				}
				if (obj.hasRawMapEntries()) {
					for (pv in obj.properties)
						enqueueVal(pv);
				}
				for (sid in 0...obj.slotTags.length)
					if (obj.slotTags[sid] == SwfAvm2Value.TAG_OBJ)
						enqueueVal(obj.slotObjs[sid]);
				if (obj.hasInstanceAccessors) {
					if (@:privateAccess obj._getters != null)
						for (fn in obj.getters)
							enqueueVal(fn);
					if (@:privateAccess obj._setters != null)
						for (fn in obj.setters)
							enqueueVal(fn);
				}
				if (obj.hasEnterFrameListeners()) {
					for (entry in obj.enterFrameListeners)
						enqueueVal(entry.listener);
				}
				if (obj.frameScripts != null) {
					for (fsFn in obj.frameScripts)
						enqueueVal(fsFn);
				}
				if (obj.isEventObject) {
					enqueueVal(obj.evTarget);
					enqueueVal(obj.evCurrentTarget);
				}
				if (obj.uiPeer != null)
					obj.uiPeer.traceRefs(enqueueVal);
			}
			while (valQueue.length > 0) {
				var v = valQueue.pop();
				if (v == null)
					continue;
				if (Std.isOfType(v, SwfAvm2Object)) {
					markObj(cast v);
				} else if (Std.isOfType(v, SwfAvm2Function)) {
					var fn2:SwfAvm2Function = cast v;
					if (fn2._gcMark != epoch) {
						fn2._gcMark = epoch;
						markObj(fn2.owner);
						for (sc in fn2.capturedScopes)
							enqueueVal(sc.value);
					}
				} else if (Std.isOfType(v, SwfAvm2ScopeEntry)) {
					enqueueVal((cast v : SwfAvm2ScopeEntry).value);
				} else if (Std.isOfType(v, SwfAvm2Record)) {
					var rec:SwfAvm2Record = cast v;
					if (rec._gcMark != epoch) {
						rec._gcMark = epoch;
						rec.traceContents(enqueueVal);
						if (rec.isEventRecord) {
							enqueueVal(rec.evTarget);
							enqueueVal(rec.evCurrentTarget);
						}
						if (rec.shape != null && rec.shape.propCount > 0) {
							for (ri in 0...rec.shape.propCount)
								if (rec.getShapeTag(ri) == SwfAvm2Value.TAG_OBJ) {
									var ro = rec.getShapeObj(ri);
									if (ro != null) enqueueVal(ro);
								}
						}
						var rawMap = rec.rawValues();
						if (rawMap != null) {
							for (rv in rawMap)
								enqueueVal(rv);
						}
					}
				} else if (Std.isOfType(v, SwfAvm2Dictionary)) {
					var dict:SwfAvm2Dictionary = cast v;
					if (dict._gcMark != epoch) {
						dict._gcMark = epoch;
						for (k in dict.keysList)
							enqueueVal(k);
						for (di in 0...dict.valTags.length)
							if (dict.valTags[di] == SwfAvm2Value.TAG_OBJ)
								enqueueVal(dict.valObjs[di]);
					}
				} else if (Std.isOfType(v, SwfAvm2Vector)) {
					var vec:SwfAvm2Vector = cast v;
					if (vec._gcMark != epoch) {
						vec._gcMark = epoch;
						if (!vec.isScalarNumericVec) {
							var oi = @:privateAccess vec._objItems;
							for (i in 0...oi.length)
								enqueueVal(oi[i]);
						}
					}
				} else if (Std.isOfType(v, SwfAvm2Class)) {
					var cls:SwfAvm2Class = cast v;
					if (cls._gcMark != epoch) {
						cls._gcMark = epoch;
						var proto = @:privateAccess cls.prototypeRecord;
						if (proto != null)
							enqueueVal(proto);
					}
				} else if (Std.isOfType(v, SwfAvm2Xml)) {
					var x:SwfAvm2Xml = cast v;
					if (x._gcMark != epoch) {
						x._gcMark = epoch;
						@:privateAccess {
							if (x.notificationFn != null)
								enqueueVal(x.notificationFn);
							if (x.declaredNs != null)
								for (ns in x.declaredNs)
									enqueueVal(ns);
							if (x.activeNsPrefix != null)
								enqueueVal(x.activeNsPrefix);
						}
					}
				} else if (Std.isOfType(v, SwfAvm2Xml.SwfAvm2XmlList)) {
					var xl:SwfAvm2Xml.SwfAvm2XmlList = cast v;
					if (xl._gcMark != epoch) {
						xl._gcMark = epoch;
						for (it in xl.items)
							enqueueVal(it);
					}
				} else if (Std.isOfType(v, SwfAvm2Asset)) {
					(cast v : SwfAvm2Asset)._gcMark = epoch;
				} else if (Std.isOfType(v, Array)) {
					var arr:Array<Dynamic> = cast v;
					if (seenArrs == null)
						seenArrs = [];
					var already = false;
					for (sa in seenArrs)
						if (sa == arr) {
							already = true;
							break;
						}
					if (!already) {
						seenArrs.push(arr);
						for (av in arr)
							enqueueVal(av);
					}
				} else if (Reflect.isObject(v) && Reflect.hasField(v, "value") && Reflect.hasField(v, "isWith")) {
					enqueueVal(Reflect.field(v, "value"));
				}
			}
			if (hasDetached && objQueue.length == 0 && valQueue.length == 0) {
				vm.uiContext.promoteLiveDetachedBranches(epoch, enqueueVal);
			}
		}

		var toSweep:Array<Int> = null;
		for (id => obj in vm.heapObjects) {
			if (obj == null || obj.disposed || obj._gcMark != epoch) {
				if (toSweep == null)
					toSweep = [];
				toSweep.push(id);
			}
		}
		var sweptCount = 0;
		if (toSweep != null) {
			for (id in toSweep) {
				var dead = vm.heapObjects.get(id);
				vm.heapObjects.remove(id);
				vm.hostRoots.remove(id);
				if (dead != null && !dead.disposed)
					dead.dispose();
			}
			sweptCount = toSweep.length;
		}
		var reapedBranches = hasDetached ? vm.uiContext.reapDeadDetachedBranches(epoch) : 0;
		if (sweptCount > 0 || reapedBranches > 0) {
			vm.scrubDisposedIcRefs();
		}
		return sweptCount;
	}
}
