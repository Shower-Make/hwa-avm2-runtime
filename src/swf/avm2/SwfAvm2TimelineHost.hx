package swf.avm2;

import swf.avm2.SwfAvm2Runtime.Avm2VmTrap;
import swf.avm2.SwfAvm2Runtime.Avm2ThrownBox;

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


/** Timeline lifecycle, clip peers, dynamic domain branches, fonts, assets and class instantiation extracted from SwfAvm2Runtime. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2TimelineHost {
	public static function registerDynamicClass(vm:SwfAvm2Runtime, cls:AbcClassInfo, cObj:SwfAvm2Class, mergeGlobal:Bool):Void {
		if (mergeGlobal || !vm.classObjects.exists(cls.qualifiedName))
			vm.classObjects.set(cls.qualifiedName, cObj);
		if ((mergeGlobal || !vm.classObjects.exists(cls.localName)) && !vm.classObjects.exists(cls.localName))
			vm.classObjects.set(cls.localName, cObj);
		vm.globalGen++;
	}

	public static function registerDynamicAsset(vm:SwfAvm2Runtime, name:String, ast:SwfAvm2Asset, mergeGlobal:Bool):Void {
		if (mergeGlobal || !vm.assetObjects.exists(name))
			vm.assetObjects.set(name, ast);
		vm.globalGen++;
	}

	public static function hasStackFrameInUnits(vm:SwfAvm2Runtime, startUnit:Int, endUnit:Int):Bool {
		if (startUnit >= endUnit)
			return false;
		var f = vm.current;
		while (f != null) {
			if (f.unitIndex >= startUnit && f.unitIndex < endUnit)
				return true;
			f = f.previous;
		}
		return false;
	}

	public static function hasMarkedObjectInUnits(vm:SwfAvm2Runtime, startUnit:Int, endUnit:Int, epoch:Int):Bool {
		if (startUnit >= endUnit)
			return false;
		for (_ => obj in vm.heapObjects) {
			if (obj != null && !obj.disposed && obj._gcMark == epoch && obj.classInfo != null
				&& obj.classInfo.unitIndex >= startUnit && obj.classInfo.unitIndex < endUnit) {
				return true;
			}
		}
		return false;
	}

	public static function enqueueClassStaticsForClasses(vm:SwfAvm2Runtime, classes:Null<Array<AbcClassInfo>>, enqueueVal:Dynamic->Void):Void {
		if (classes == null)
			return;
		for (cls in classes) {
			if (cls == null)
				continue;
			var st = vm.classStatics.get(cls.qualifiedName);
			if (st != null && !st.disposed)
				enqueueVal(st);
		}
	}

	public static function disposeObjectsFromUnits(vm:SwfAvm2Runtime, startUnit:Int, endUnit:Int):Void {
		if (vm._disposed || startUnit >= endUnit)
			return;
		var toDispose:Array<SwfAvm2Object> = [];
		for (_ => obj in vm.heapObjects) {
			if (obj != null && !obj.disposed && obj.classInfo != null
				&& obj.classInfo.unitIndex >= startUnit && obj.classInfo.unitIndex < endUnit) {
				toDispose.push(obj);
			}
		}
		for (obj in toDispose) {
			vm.heapObjects.remove(obj.objId);
			vm.hostRoots.remove(obj.objId);
			if (!obj.disposed)
				obj.dispose();
		}
	}

	public static function unregisterDynamicBranch(vm:SwfAvm2Runtime,
		addedClasses:Null<Array<AbcClassInfo>>,
		addedClassObjs:Null<Array<SwfAvm2Class>>,
		addedAssets:Null<Array<{name:String, asset:SwfAvm2Asset}>>,
		startScript:Int,
		endScript:Int
	):Void {
		if (addedClassObjs != null) {
			for (cObj in addedClassObjs) {
				if (cObj == null)
					continue;
				var cls = cObj.classInfo;
				if (cls != null) {
					if (vm.classObjects.get(cls.qualifiedName) == cObj)
						vm.classObjects.remove(cls.qualifiedName);
					if (vm.classObjects.get(cls.localName) == cObj)
						vm.classObjects.remove(cls.localName);
					var st = vm.classStatics.get(cls.qualifiedName);
					if (st != null) {
						vm.classStatics.remove(cls.qualifiedName); @:privateAccess vm.initMetaGen++;
						if (!st.disposed)
							st.dispose();
					}
					vm.initializingStatics.remove(cls.qualifiedName);
				}
			}
		}
		if (addedClassObjs != null && vm.global != null && !vm.global.disposed) {
			for (cObj in addedClassObjs) {
				if (cObj == null || cObj.classInfo == null)
					continue;
				var def = vm.module.scriptForExport.get(cObj.classInfo.qualifiedName);
				if (def != null && vm.module.scriptForExport.get(cObj.classInfo.localName) == def)
					vm.global.removeDynProp(cObj.classInfo.localName);
				if (def != null)
					for (gv in def.globalVars) if (vm.module.scriptForExport.get(gv.name) == def) vm.global.removeDynProp(gv.name);
				if (vm.global.get(cObj.classInfo.localName) == cObj) vm.global.removeDynProp(cObj.classInfo.localName);
				if (vm.global.get(cObj.classInfo.qualifiedName) == cObj) vm.global.removeDynProp(cObj.classInfo.qualifiedName);
			}
		}
		if (addedClasses != null) {
			for (cls in addedClasses) {
				if (cls == null)
					continue;
				var st = vm.classStatics.get(cls.qualifiedName);
				if (st != null) {
					vm.classStatics.remove(cls.qualifiedName); @:privateAccess vm.initMetaGen++;
					if (!st.disposed)
						st.dispose();
				}
				vm.initializingStatics.remove(cls.qualifiedName);
			}
		}
		if (addedAssets != null) {
			for (entry in addedAssets) {
				if (entry != null && vm.assetObjects.get(entry.name) == entry.asset)
					vm.assetObjects.remove(entry.name);
			}
		}
		if (vm.module != null && startScript >= 0 && startScript < endScript) {
			var sEnd = endScript < vm.module.scripts.length ? endScript : vm.module.scripts.length;
			for (s in startScript...sEnd) {
				vm.initializedScripts.remove(s); @:privateAccess vm.initMetaGen++;
				vm.initializingScripts.remove(s);
				var def = vm.module.scripts[s];
				if (def != null && vm.global != null && !vm.global.disposed) {
					for (gv in def.globalVars) {
						if (vm.module.scriptForExport.get(gv.name) == def)
							vm.global.removeDynProp(gv.name);
					}
					for (gm in def.globalMethods) {
						if (vm.module.scriptForExport.get(gm.name) == def)
							vm.global.removeDynProp(gm.name);
					}
					for (gg in def.globalGetters) {
						if (vm.module.scriptForExport.get(gg.name) == def)
							vm.global.getters.remove(gg.name);
					}
					for (gs in def.globalSetters) {
						if (vm.module.scriptForExport.get(gs.name) == def)
							vm.global.setters.remove(gs.name);
					}
				}
			}
		}
		for (ic in vm.icTableList) {
			if (ic != null) {
				for (i in 0...ic.vtableIds.length) {
					ic.vtableIds[i] = -1;
					ic.vtableIds2[i] = -1;
					ic.vtableIds3[i] = -1;
					ic.vtableIds4[i] = -1;
					ic.kinds[i] = SwfAvm2Runtime.IC_NONE;
				}
			}
		}
		vm.globalGen++;
	}

	public static inline function fastPeer(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Null<SwfAvm2Object> {
		var p:SwfAvm2Object = cast clip.avm2Peer;
		if (p != null) {
			if (p.runtime == vm && !p.disposed)
				return p;
			return vm.peers.get(clip);
		}
		return vm.hasForeignClipPeer ? vm.peers.get(clip) : null;
	}

	public static inline function bindClipPeerSlot(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, peer:SwfAvm2Object):Void {
		var prev:SwfAvm2Object = cast clip.avm2Peer;
		if (prev != null && prev.runtime != vm) {
			vm.hasForeignClipPeer = true;
			if (prev.runtime != null)
				prev.runtime.hasForeignClipPeer = true;
		}
		clip.avm2Peer = peer;
		vm.peers.set(clip, peer);
	}

	public static inline function unbindClipPeerSlot(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, expected:SwfAvm2Object):Void {
		if (clip.avm2Peer == expected)
			clip.avm2Peer = null;
		vm.peers.remove(clip);
	}

	public static function bindExistingPeerToClip(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, peer:SwfAvm2Object):Void {
		if (peer.clipUid == 0)
			peer.clipUid = vm.nextClipUid++;
		bindClipPeerSlot(vm, clip, peer);
		vm.peersByClipUid.set(peer.clipUid, peer);
		vm.clipsByUid.set(peer.clipUid, clip);
		vm.liveClips++;
	}

	public static function applicationDomainObject(vm:SwfAvm2Runtime):SwfAvm2Record {
		if (vm.appDomainRecord != null)
			return vm.appDomainRecord;
		var rec = new SwfAvm2Record("sys:ApplicationDomain.currentDomain");
		rec.tagTypes(["ApplicationDomain", "flash.system.ApplicationDomain"]);
		vm.registerHostToken("sys:ApplicationDomain.currentDomain", rec);
		rec.values.set("parentDomain", null);
		rec.values.set("getQualifiedDefinitionNames", new SwfAvm2Function(vm, null, null,
			_ -> SwfAvm2UiPeer.SwfAvm2Domain.definitionNames(vm)));
		rec.values.set("hasDefinition", new SwfAvm2Function(vm, null, null, args -> {
			if (args == null || args.length == 0 || args[0] == null)
				return false;
			return vm.hasRegisteredDefinition(SwfAvm2Runtime.avmString(args[0]));
		}));
		rec.values.set("getDefinition", new SwfAvm2Function(vm, null, null, args -> {
			var nm = args == null || args.length == 0 ? "" : SwfAvm2Runtime.avmString(args[0]);
			if (!vm.hasRegisteredDefinition(nm))
				vm.throwAvmError("ReferenceError", 'Variable $nm is not defined.', 1065);
			return vm.definitionByName(nm);
		}));
		rec.read = prop -> prop == "domainMemory" ? vm.domainMemory : null;
		rec.write = (prop, val) -> {
			if (prop == "domainMemory") {
				if (val == null) {
					vm.domainMemory = null;
					return true;
				}
				var ba = Std.downcast(val, SwfAvm2ByteArray);
				if (ba == null)
					vm.throwAvmError("TypeError", "domainMemory must be a ByteArray", 1034);
				if (ba.byteLength < 1024)
					ba.setLength(1024);
				vm.domainMemory = ba;
				return true;
			}
			return false;
		};
		vm.appDomainRecord = rec;
		return rec;
	}

	public static function hasRegisteredDefinition(vm:SwfAvm2Runtime, rawName:String):Bool {
		if (rawName == null || rawName == "")
			return false;
		var norm = StringTools.replace(rawName, "::", ".");
		vm.ensureExportInitialized(norm);
		if (vm.classObjects.exists(norm) || vm.classObjects.exists(rawName) || vm.global.has(norm) || vm.global.has(rawName))
			return true;
		if (vm.assetForName(norm) != null || vm.assetForName(rawName) != null)
			return true;
		return vm.host != null && vm.host.isHostType(norm);
	}

	public static function ensureScriptInitialized(vm:SwfAvm2Runtime, scriptDef:AbcScriptDef):Void {
		if (vm.initializedScripts.exists(scriptDef.scriptGlobalId) || vm.initializingScripts.exists(scriptDef.scriptGlobalId))
			return;
		vm.initializingScripts.set(scriptDef.scriptGlobalId, true);
		for (gv in scriptDef.globalVars)
			if (!vm.global.properties.exists(gv.name))
				vm.global.properties.set(gv.name, gv.defaultValue);
		for (gm in scriptDef.globalMethods)
			vm.global.properties.set(gm.name, vm.global.boundMethodForIndex(gm.unitIndex, gm.methodIndex));
		for (gg in scriptDef.globalGetters) {
			vm.global.getters.set(gg.name, vm.global.boundMethodForIndex(gg.unitIndex, gg.methodIndex));
			vm.global.hasInstanceAccessors = true;
		}
		for (gs in scriptDef.globalSetters) {
			vm.global.setters.set(gs.name, vm.global.boundMethodForIndex(gs.unitIndex, gs.methodIndex));
			vm.global.hasInstanceAccessors = true;
		}
		if (scriptDef.globalVars.length > 0 || scriptDef.globalMethods.length > 0) {
			vm.global.hasDynamicProps = true;
			vm.global.hasMapProps = true;
			@:privateAccess vm.global.markDirty();
		}
		vm.runScript("init", vm.global, 0, () -> vm.executeMethodInUnit(vm.global, scriptDef.unitIndex, scriptDef.methodIndex, []));
		vm.initializingScripts.remove(scriptDef.scriptGlobalId);
		vm.initializedScripts.set(scriptDef.scriptGlobalId, true); @:privateAccess vm.initMetaGen++;
	}

	public static function ensureExportInitialized(vm:SwfAvm2Runtime, localName:String, ?packages:Array<String>):Void {
		var direct = vm.module.scriptForExport.get(localName);
		if (direct != null)
			vm.ensureScriptInitialized(direct);
		if (packages != null) {
			// The index splits qualified names at the final dot. Preserve full
			// string lookup for dynamic property names that contain dots.
			var simple = localName != null && localName.indexOf(".") < 0;
			for (pkg in packages) {
				if (pkg == "")
					continue;
				var s = simple && pkg != null ? vm.module.scriptForPackage(pkg, localName)
					: vm.module.scriptForExport.get('$pkg.$localName');
				if (s != null)
					vm.ensureScriptInitialized(s);
			}
		}
	}

	public static function ensureClassStatics(vm:SwfAvm2Runtime, cls:AbcClassInfo):SwfAvm2Object {
		var existing = vm.classStatics.get(cls.qualifiedName);
		if (existing != null)
			return existing;
		if (cls.superClass != null)
			vm.ensureClassStatics(cls.superClass);
		var container = vm.allocateObject(null, null, cls.qualifiedName, cls, true);
		vm.classStatics.set(cls.qualifiedName, container); @:privateAccess vm.initMetaGen++;
		if (!vm.initializingStatics.exists(cls.qualifiedName) && vm.module.hasMethodBody(cls.unitIndex, cls.cinitMethodIndex)) {
			vm.initializingStatics.set(cls.qualifiedName, true);
			vm.runScript("cinit", container, 0, () -> vm.executeMethodInUnit(container, cls.unitIndex, cls.cinitMethodIndex, []));
			vm.initializingStatics.remove(cls.qualifiedName);
		}
		return container;
	}

	public static function objectFor(vm:SwfAvm2Runtime, clip:Null<SwfMovieClipInstance>):Null<SwfAvm2Object> {
		if (clip == null || @:privateAccess clip.disposed)
			return null;
		var existing = fastPeer(vm, clip);
		if (existing != null)
			return existing;
		return vm.materializeClipPeer(clip);
	}

	public static function rebindRestoredClip(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, savedClipUid:Int):Null<SwfAvm2Object> {
		if (clip == null || savedClipUid <= 0)
			return null;
		var curPeer = fastPeer(vm, clip);
		if (curPeer != null && curPeer.clipUid != savedClipUid) {
			unbindClipPeerSlot(vm, clip, curPeer);
			vm.liveClips--;
			if (curPeer.clipUid > 0) {
				vm.peersByClipUid.remove(curPeer.clipUid);
				vm.clipsByUid.remove(curPeer.clipUid);
			}
			vm.heapObjects.remove(curPeer.objId);
			vm.hostRoots.remove(curPeer.objId);
			if (vm.onPeerDisposed != null)
				vm.onPeerDisposed(curPeer);
			curPeer.dispose();
		}
		vm.clipsByUid.set(savedClipUid, clip);
		var savedPeer = vm.peersByClipUid.get(savedClipUid);
		if (savedPeer != null) {
			if (savedPeer.clip != null && savedPeer.clip != clip && fastPeer(vm, savedPeer.clip) == savedPeer) {
				unbindClipPeerSlot(vm, savedPeer.clip, savedPeer);
				vm.liveClips--;
			}
			savedPeer.clip = clip;
			if (fastPeer(vm, clip) == null)
				vm.liveClips++;
			bindClipPeerSlot(vm, clip, savedPeer);
			if (savedPeer.pendingDisplaySnap != null) {
				SwfAvm2Snapshot.applyClipDisplaySnap(clip, savedPeer.pendingDisplaySnap);
				savedPeer.pendingDisplaySnap = null;
			}
		}
		return savedPeer;
	}

	public static function clipUidFor(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Int {
		var peer = clip == null ? null : fastPeer(vm, clip);
		return peer == null ? 0 : peer.clipUid;
	}

	public static function callIfPresent(vm:SwfAvm2Runtime, peer:SwfAvm2Object, name:String, args:Array<Dynamic>):Void {
		if (peer == null || peer.disposed)
			return;
		var fn = peer.get(name);
		if (fn != null && !SwfAvm2Undefined.is(fn))
			vm.runScript(name, peer, peer.clip == null ? 0 : peer.clip.currentFrame + 1, () -> vm.invokeValue(fn, args));
	}

	public static function hasMethod(vm:SwfAvm2Runtime, peer:SwfAvm2Object, name:String):Bool {
		if (peer == null || peer.disposed || name == null)
			return false;
		if (peer.classInfo != null && !peer.hasDynProp(name)) {
			if (peer.isStaticContainer ? peer.classInfo.staticMethods.exists(name) : (!(peer.clip != null && vm.host != null && vm.host.isDeferredClipMethod(name)) && peer.classInfo.methods.exists(name)))
				return true;
		}
		var value = peer.get(name);
		return Std.isOfType(value, SwfAvm2Function) || Reflect.isFunction(value);
	}

	public static function invokeMethodIfPresent(vm:SwfAvm2Runtime, peer:SwfAvm2Object, name:String, args:Array<Dynamic>):Dynamic {
		if (peer == null || peer.disposed)
			return null;
		if (peer.classInfo != null && !peer.isStaticContainer && !peer.hasDynProp(name)) {
			var mt = peer.classInfo.methods.get(name);
			if (mt != null) {
				var res:Dynamic = null;
				vm.runScript(name, peer, peer.clip == null ? 0 : peer.clip.currentFrame + 1, () -> {
					res = vm.executeMethodInUnit(peer, mt.unitIndex, mt.methodIndex, args);
				});
				return SwfAvm2Undefined.is(res) ? null : res;
			}
		}
		var fn = peer.get(name);
		if (fn == null || SwfAvm2Undefined.is(fn))
			return null;
		var result:Dynamic = null;
		vm.runScript(name, peer, peer.clip == null ? 0 : peer.clip.currentFrame + 1, () -> result = vm.invokeValue(fn, args));
		return SwfAvm2Undefined.is(result) ? null : result;
	}

	public static function onCreate(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Void {
		if (fastPeer(vm, clip) != null)
			return;
		var ownerMovie = clip.movie != null ? clip.movie : vm.movie;
		if (clip.parentClip != null && (ownerMovie == null || !ownerMovie.classSymbols.exists(clip.characterId)))
			return;
		vm.materializeClipPeer(clip);
	}

	public static function materializeClipPeer(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):SwfAvm2Object {
		var existing = fastPeer(vm, clip);
		if (existing != null)
			return existing;
		var ownerMovie = clip.movie != null ? clip.movie : vm.movie;
		var className = ownerMovie == null ? null : ownerMovie.classSymbols.get(clip.characterId);
		if (className != null)
			className = StringTools.trim(className);
		var symbol = clip.characterId == 0 || ownerMovie == null ? null : ownerMovie.symbols.get(clip.characterId);
		var resolvedName = className == null ? (clip.isSimpleButton ? "flash.display.SimpleButton" : "flash.display.MovieClip") : className;
		vm.ensureExportInitialized(resolvedName);
		var clsInfo:Null<AbcClassInfo> = null;
		if (vm.uiContext != null && ownerMovie != null) {
			for (u => m in vm.uiContext.unitMovies) {
				if (m == ownerMovie) {
					var dom = vm.uiContext.unitDomains.get(u);
					if (dom != null) {
						var dc = dom.classes.get(resolvedName);
						if (dc != null && dc.classInfo != null) {
							clsInfo = dc.classInfo;
							break;
						}
					}
				}
			}
		}
		if (clsInfo == null)
			clsInfo = vm.module.classesByName.get(resolvedName);
		var peer = vm.allocateObject(clip, symbol, resolvedName, clsInfo, false);
		if (vm.uiContext != null)
			SwfAvm2UiPeer.ensure(vm.uiContext, peer, SwfAvm2UiPeer.UiPeerKind.PK_CONTAINER);
		peer.clipUid = vm.nextClipUid++;
		bindClipPeerSlot(vm, clip, peer);
		vm.peersByClipUid.set(peer.clipUid, peer);
		vm.clipsByUid.set(peer.clipUid, clip);
		vm.liveClips++;
		if (vm.host != null)
			vm.host.onClipPeerCreated(clip, peer);
		if (clsInfo != null) {
			vm.ensureClassStatics(clsInfo);
			vm.syncTimelineSlots(peer);
			if (vm.module.hasMethodBody(clsInfo.unitIndex, clsInfo.iinitMethodIndex)) {
				vm.runScript("constructor", peer, clip.currentFrame + 1, () -> {
					vm.executeMethodInUnit(peer, clsInfo.unitIndex, clsInfo.iinitMethodIndex, SwfAvm2Runtime.EMPTY_ARGS, null, clsInfo);
				});
			}
		}
		if (vm.onPeerCreated != null && (vm.host == null || clip != vm.host.library))
			vm.runScript("peerInit", peer, clip.currentFrame + 1, () -> vm.onPeerCreated(peer));
		return peer;
	}

	public static function onTimelineFrameApplied(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Void {
		var peer = fastPeer(vm, clip);
		if (peer != null)
			vm.syncTimelineSlots(peer);
	}

	public static function syncTimelineSlots(vm:SwfAvm2Runtime, peer:SwfAvm2Object):Void {
		if (peer == null || peer.disposed || peer.isStaticContainer)
			return;
		var clip = peer.clip;
		var cls = peer.classInfo;
		if (clip == null || cls == null || cls.maxSlotId <= 0)
			return;
		var namedList = clip.namedDisplayNames();
		if (namedList != null) {
			for (i in 0...namedList.length) {
				var slotName = namedList[i];
				var st = cls.slotsByName.get(slotName);
				if (st != null) {
					var sid = st.slotId;
					var cur = peer.getSlot(sid);
					var resolved = peer.namedChild(slotName);
					if (resolved != null && !Std.isOfType(resolved, SwfAvm2DisplayRef) && cur != resolved) {
						if (st.typeName == null || st.typeName == "" || st.typeName == "*" || vm.matchesTypeName(resolved, st.typeName))
							peer.setSlot(sid, resolved);
					}
				}
			}
		}
		var alias = clip.originAlias;
		if (alias != null) {
			var stA = cls.slotsByName.get(alias);
			if (stA != null && (namedList == null || !namedList.contains(alias))) {
				var sidA = stA.slotId;
				var curA = peer.getSlot(sidA);
				var resolvedA = peer.namedChild(alias);
				if (resolvedA != null && !Std.isOfType(resolvedA, SwfAvm2DisplayRef) && curA != resolvedA) {
					if (stA.typeName == null || stA.typeName == "" || stA.typeName == "*" || vm.matchesTypeName(resolvedA, stA.typeName))
						peer.setSlot(sidA, resolvedA);
				}
			}
		}
		var objSlots = cls.getObjectCapableSlots();
		var sTags = peer.slotTags;
		var sObjs = peer.slotObjs;
		var sLen = sTags.length;
		for (i in 0...objSlots.length) {
			var st2 = objSlots[i];
			var sid2 = st2.slotId;
			if (sid2 < sLen && sTags[sid2] == SwfAvm2Value.TAG_OBJ) {
				var rawObj:Dynamic = sObjs[sid2];
				if (Std.isOfType(rawObj, SwfAvm2Object)) {
					var curObj:SwfAvm2Object = cast rawObj;
					if ((curObj.disposed || (curObj.clip != null && @:privateAccess curObj.clip.disposed))
						&& !clip.hasNamedDisplay(st2.name)) {
						peer.setSlot(sid2, null);
					}
				}
			}
		}
	}

	public static function onFrame(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Void {
		var peer = fastPeer(vm, clip);
		if (peer == null)
			return;
		var frame = clip.currentFrame + 1;
		if (peer.frameScripts != null && peer.frameScripts.exists(frame)) {
			var customFn = peer.frameScripts.get(frame);
			if (customFn != null && !SwfAvm2Undefined.is(customFn)) {
				vm.queueTimelineCallback(clip, () -> {
					if (fastPeer(vm, clip) == peer)
						vm.runScript("frame", peer, frame, () -> vm.invokeValue(customFn, SwfAvm2Runtime.EMPTY_ARGS));
				});
			}
			return;
		}
		if (peer.hasDynFrameProp || peer.hasRawMapEntries()) {
			var frameKey = "frame" + frame;
			if (peer.hasDynProp(frameKey)) {
				var fn = peer.getDynProp(frameKey);
				if (fn != null && !SwfAvm2Undefined.is(fn)) {
					vm.queueTimelineCallback(clip, () -> {
						if (fastPeer(vm, clip) == peer)
							vm.runScript("frame", peer, frame, () -> vm.invokeValue(fn, SwfAvm2Runtime.EMPTY_ARGS));
					});
				}
				return;
			}
		}
		if (peer.classInfo != null) {
			var mt = peer.classInfo.frameMethods.get(frame);
			if (mt != null) {
				vm.queueTimelineCallback(clip, () -> {
					if (fastPeer(vm, clip) == peer)
						vm.runScript("frame", peer, frame, () -> vm.executeMethodInUnit(peer, mt.unitIndex, mt.methodIndex, SwfAvm2Runtime.EMPTY_ARGS));
				});
			}
		}
	}

	public static function queueTimelineCallback(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, callback:Void->Void):Void {
		var root = clip;
		while (root.parentClip != null)
			root = root.parentClip;
		var queue = root.scriptQueue ?? vm.frameScriptQueue;
		if (queue == null || !queue.enqueue(clip, clip.currentFrame, callback))
			callback();
	}

	public static function ensureEnterFrameArgs(peer:SwfAvm2Object):Array<Dynamic> {
		var evArgs = peer._enterFrameEventArgs;
		if (evArgs == null) {
			var event = new SwfAvm2Record();
			event.tagTypes(SwfAvm2Runtime.ENTER_FRAME_EVENT_TAGS);
			event.values.set("type", "enterFrame");
			event.values.set("bubbles", false);
			event.values.set("cancelable", false);
			event.values.set("target", peer);
			event.values.set("currentTarget", peer);
			evArgs = [event];
			peer._enterFrameEventArgs = evArgs;
		}
		return evArgs;
	}

	public static function onEnterFrame(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Void {
		if (clip == null)
			return;
		var peer = fastPeer(vm, clip);
		if (peer == null || !peer.hasEnterFrameListeners())
			return;
		var list = peer.enterFrameListeners;
		if (list.length == 1) {
			var single = list[0];
			vm.queueTimelineCallback(clip, () -> {
				if (peer.disposed || !peer.hasEnterFrameListeners())
					return;
				if (peer.enterFrameListeners.contains(single)) {
					var evArgs = SwfAvm2Runtime.ensureEnterFrameArgs(peer);
					vm.runScript("enterFrame", peer, clip.currentFrame + 1, () -> single.listener.call(evArgs));
				}
			});
			return;
		}
		var listeners = list.copy();
		vm.queueTimelineCallback(clip, () -> {
			if (peer.disposed)
				return;
			var evArgs = SwfAvm2Runtime.ensureEnterFrameArgs(peer);
			for (entry in listeners)
				if (peer.enterFrameListeners.contains(entry))
					vm.runScript("enterFrame", peer, clip.currentFrame + 1, () -> entry.listener.call(evArgs));
		});
	}

	public static function onDispose(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance):Void {
		var peer = fastPeer(vm, clip);
		if (peer == null)
			return;
		unbindClipPeerSlot(vm, clip, peer);
		if (peer.clipUid > 0) {
			vm.peersByClipUid.remove(peer.clipUid);
			vm.clipsByUid.remove(peer.clipUid);
		}
		vm.heapObjects.remove(peer.objId);
		vm.hostRoots.remove(peer.objId);
		if (vm.onPeerDisposed != null)
			vm.onPeerDisposed(peer);
		peer.dispose();
		vm.liveClips--;
	}

	public static function dispose(vm:SwfAvm2Runtime):Void {
		if (vm._disposed)
			return;
		vm._disposed = true;
		vm.network.dispose();
		vm.desktop.dispose();
		vm.gameInput.dispose();
		vm.diagnostics.dispose();
		vm.sensors.dispose();
		vm.textRenderer.dispose();
		vm.playback.onExit = null;
		vm.playback.onExit = null;
		for (_ => obj in vm.heapObjects) {
			if (obj != null && !obj.disposed)
				obj.dispose();
		}
		for (_ => st in vm.classStatics) {
			if (st != null && !st.disposed)
				st.dispose();
		}
		if (vm.global != null && !vm.global.disposed)
			vm.global.dispose();
		if (vm.uiContext != null) {
			var uic = vm.uiContext;
			vm.uiContext = null;
			uic.dispose();
		}
		vm.peers.clear();
		vm.peersByClipUid.clear();
		vm.clipsByUid.clear();
		vm.heapObjects.clear();
		vm.hostRoots.clear();
		vm.hostTokens.clear();
		vm.classObjects.clear();
		vm.amfAliases.clear();
		if (vm._disposeCallbacks.length > 0) {
			var cbs = vm._disposeCallbacks.copy();
			vm._disposeCallbacks.resize(0);
			for (cb in cbs) cb();
		}
		vm.classStatics.clear(); @:privateAccess vm.initMetaGen++;
		vm.assetObjects.clear();
		vm.registeredFonts.resize(0);
		vm.gcObjQueue.resize(0);
		vm.gcValQueue.resize(0);
		vm.geomOutBox[0] = null;
		vm.vTags.resize(0);
		vm.vNums.resize(0);
		vm.vObjs.resize(0);
		vm.arenaCap = 0;
		#if hl
		vm.vTagsBytes = null;
		vm.vNumsBytes = null;
		vm.vObjsNative = null;
		vm.jitRetObjBox[0] = null;
		#end
		vm.sVals.resize(0);
		vm.sWith.resize(0);
		vm.scopeCap = 0;
		vm.scopeTop = 0;
		vm.framePool.resize(0);
		vm.current = null;
		vm.retObj = null;
		vm.domainMemory = null;
		vm.appDomainRecord = null;
		vm.jitActiveReceiver = null;
		vm.jitActiveBundle = null;
		vm.jitPendingError = null;
		vm.jitBoundHostFn = null;
		vm.jitActiveArr0 = null;
		vm.jitActiveArr1 = null;
		vm.onPeerCreated = null;
		vm.onPeerDisposed = null;
		vm.onTraceHostRoots = null;
		vm.snapshotHost = null;
		vm.onCaptureHostState = null;
		vm.onRestoreHostState = null;
		vm.onResolveMissingHostToken = null;
		vm.onEncodeHostObject = null;
		vm.frameScriptQueue = null;
		vm.host = null;
		vm.liveClips = 0;
	}

	public static function symbolForClass(vm:SwfAvm2Runtime, className:String):Null<SwfSymbol> {
		if (vm.movie == null)
			return null;
		var directId = vm.movie.symbolClasses.get(className);
		if (directId != null)
			return vm.movie.symbols.get(directId);
		for (id in vm.movie.classSymbols.keys())
			if (vm.movie.classSymbols.get(id) == className)
				return vm.movie.symbols.get(id);
		return null;
	}

	public static function classNameAt(vm:SwfAvm2Runtime, index:Int):String {
		if (vm.module.classesByUnit.length == 0 || index < 0 || index >= vm.module.classesByUnit[0].length)
			return "Object";
		return vm.module.classesByUnit[0][index].qualifiedName;
	}

	public static function instantiateClass(vm:SwfAvm2Runtime, index:Int, args:Array<Dynamic>):SwfAvm2Object {
		var cls = vm.module.classesByUnit.length > 0 && index >= 0 && index < vm.module.classesByUnit[0].length ? vm.module.classesByUnit[0][index] : null;
		if (cls != null)
			return vm.instantiateClassInfo(cls, args);
		var fallback = vm.allocateObject(null, null, "Object");
		if (vm.current == null)
			vm.pinHostObject(fallback);
		return fallback;
	}

	public static function instantiateClassInfo(vm:SwfAvm2Runtime, cls:AbcClassInfo, args:Array<Dynamic>):SwfAvm2Object {
		var pinForHost = vm.current == null;
		vm.ensureClassStatics(cls);
		var ms = vm.uiContext != null ? vm.uiContext.findMovieSymbolForClass(cls) : null;
		var sym = ms != null ? ms.symbol : vm.symbolForClass(cls.qualifiedName);
		var object = vm.allocateObject(null, sym, cls.qualifiedName, cls, false);
		if (pinForHost)
			vm.pinHostObject(object);
		if (vm.uiContext != null) {
			if (ms != null) {
				vm.uiContext.instantiateSymbolDisplay(ms.movie, ms.symbol, object);
			} else if (cls.isSubtypeOf("flash.events.EventDispatcher") || SwfAvm2UiPeer.inferKindForObject(object) != SwfAvm2UiPeer.UiPeerKind.PK_DISPATCHER) {
				SwfAvm2UiPeer.ensure(vm.uiContext, object);
			}
		}
		vm.syncTimelineSlots(object);
		if (vm.module.hasMethodBody(cls.unitIndex, cls.iinitMethodIndex))
			vm.executeMethodInUnit(object, cls.unitIndex, cls.iinitMethodIndex, args, null, cls);
		if (vm.uiContext != null && ms != null && object.clip != null && !@:privateAccess object.clip.disposed && object.clip.currentFrame == 0)
			vm.onFrame(object.clip);
		return object;
	}

	public static function constructValue(vm:SwfAvm2Runtime, constructor:Dynamic, args:Array<Dynamic>):Dynamic {
		if (Std.isOfType(constructor, SwfAvm2Class))
			return (cast constructor : SwfAvm2Class).construct(args);
		if (Std.isOfType(constructor, SwfAvm2Object)) {
			var stObj:SwfAvm2Object = cast constructor;
			if (stObj.isStaticContainer && stObj.classInfo != null)
				return vm.instantiateClassInfo(stObj.classInfo, args);
		}
		if (Std.isOfType(constructor, SwfAvm2VectorType))
			return (cast constructor : SwfAvm2VectorType).construct(args);
		if (Std.isOfType(constructor, SwfAvm2Asset)) {
			var asset:SwfAvm2Asset = cast constructor;
			if (vm.uiContext != null && asset.ownerMovie != null) {
				for (u => m in vm.uiContext.unitMovies) {
					if (m == asset.ownerMovie) {
						var dom = vm.uiContext.unitDomains.get(u);
						if (dom != null) {
							var dc = dom.classes.get(asset.className);
							if (dc != null && dc.classInfo != null)
								return vm.instantiateClassInfo(dc.classInfo, args);
						}
					}
				}
			}
			if (asset.ownerMovie == null || asset.ownerMovie == vm.movie) {
				var cls = vm.module.classesByName.get(asset.className);
				if (cls != null)
					return vm.instantiateClassInfo(cls, args);
			}
			if (asset.symbol != null) {
				var ownerM = asset.ownerMovie != null ? asset.ownerMovie : vm.movie;
				var obj = vm.allocateObject(null, asset.symbol, asset.className, null, false);
				if (vm.uiContext != null && ownerM != null)
					vm.uiContext.instantiateSymbolDisplay(ownerM, asset.symbol, obj);
				return obj;
			}
			return asset;
		}
		if (Std.isOfType(constructor, SwfAvm2Function)) {
			var obj = vm.allocateObject(null, null, "Object");
			(cast constructor : SwfAvm2Function).callWithReceiver(obj, args);
			return obj;
		}
		return vm.invokeValue(constructor, args);
	}

	public static function cloneEvent(vm:SwfAvm2Runtime, ev:SwfAvm2Record):SwfAvm2Record {
		var copy = SwfAvm2UiPeer.makeEventRecord(ev.evType, ev.evBubbles, ev.evCancelable,
			ev.evExtraTags == null ? null : ev.evExtraTags.copy());
		copy.evRuntime = vm;
		var fields = copy.values;
		// Retain payload references but never share dispatch state or closures bound to the original.
		for (key => value in ev.values) {
			if (!fields.exists(key) && key != "target" && key != "currentTarget" && !Std.isOfType(value, SwfAvm2Function))
				fields.set(key, value);
		}
		return copy;
	}

	public static function attachEventRecordMethods(vm:SwfAvm2Runtime, ev:SwfAvm2Record):SwfAvm2Record {
		var rv = @:privateAccess ev._values;
		if (rv == null) {
			rv = new Map();
			@:privateAccess ev._values = rv;
		}
		rv.set("stopPropagation", new SwfAvm2Function(vm, null, null, _ -> {
			if (ev.isEventRecord) ev.evStopProp = true else rv.set("__stopProp", true);
			return null;
		}));
		rv.set("stopImmediatePropagation", new SwfAvm2Function(vm, null, null, _ -> {
			if (ev.isEventRecord) { ev.evStopProp = true; ev.evStopImm = true; }
			else { rv.set("__stopProp", true); rv.set("__stopImm", true); }
			return null;
		}));
		rv.set("preventDefault", new SwfAvm2Function(vm, null, null, _ -> {
			if (ev.isEventRecord) { if (ev.evCancelable) ev.evDefaultPrev = true; }
			else if (SwfAvm2Runtime.truthy(rv.get("cancelable"))) rv.set("__defaultPrev", true);
			return null;
		}));
		rv.set("isDefaultPrevented", new SwfAvm2Function(vm, null, null, _ -> ev.isEventRecord ? ev.evDefaultPrev : SwfAvm2Runtime.truthy(rv.get("__defaultPrev"))));
		rv.set("updateAfterEvent", new SwfAvm2Function(vm, null, null, _ -> null));
		rv.set("clone", new SwfAvm2Function(vm, null, null, _ -> vm.cloneEvent(ev)));
		rv.set("formatToString", new SwfAvm2Function(vm, null, null, args -> {
			var clsName = args != null && args.length > 0 ? SwfAvm2Runtime.avmString(args[0]) : "Event";
			var tStr = ev.isEventRecord ? ev.evType : SwfAvm2Runtime.avmString(rv.get("type") ?? "");
			var bVal = ev.isEventRecord ? ev.evBubbles : SwfAvm2Runtime.truthy(rv.get("bubbles"));
			var cVal = ev.isEventRecord ? ev.evCancelable : SwfAvm2Runtime.truthy(rv.get("cancelable"));
			return '[$clsName type="$tStr" bubbles=$bVal cancelable=$cVal]';
		}));
		rv.set("toString", new SwfAvm2Function(vm, null, null, _ -> {
			var tStr = ev.isEventRecord ? ev.evType : SwfAvm2Runtime.avmString(rv.get("type") ?? "");
			var bVal = ev.isEventRecord ? ev.evBubbles : SwfAvm2Runtime.truthy(rv.get("bubbles"));
			var cVal = ev.isEventRecord ? ev.evCancelable : SwfAvm2Runtime.truthy(rv.get("cancelable"));
			return '[Event type="$tStr" bubbles=$bVal cancelable=$cVal]';
		}));
		return ev;
	}

	public static function constructNative(vm:SwfAvm2Runtime, className:String, args:Array<Dynamic>):Dynamic {
		var binding = SwfAvm2NativeBindings.find(className);
		if (binding != null && binding.factory != null)
			return binding.factory(vm, args != null ? args : []);
		return vm.constructUnbound(className, args);
	}

	public static function constructUnbound(vm:SwfAvm2Runtime, className:String, args:Array<Dynamic>):Dynamic {
		if (StringTools.startsWith(className, "flash.events."))
			return SwfAvm2Events.create(vm, args != null ? args : [], [className.substr("flash.events.".length), className]);
		if (vm.host != null) {
			var value = vm.host.constructHostType(className, args);
			if (value != null) return value;
		}
		var builtin = SwfAvm2Builtins.construct(className, args, vm);
		if (builtin != null) return builtin;
		var record = new SwfAvm2Record();
		record.values.set("type", className);
		return record;
	}

	public static function cleanSwfFontName(raw:Null<String>):String {
		if (raw == null)
			return "SimHei";
		var end = raw.length;
		while (end > 0 && raw.charCodeAt(end - 1) == 0)
			end--;
		var s = StringTools.trim(end < raw.length ? raw.substr(0, end) : raw);
		return s == "" ? "SimHei" : s;
	}

	public static function extractFontMeta(vm:SwfAvm2Runtime, sym:Null<SwfSymbol>):{fontName:String, fontStyle:String} {
		if (sym != null) {
			var overrideName = (sym.displayFontName != null && StringTools.trim(sym.displayFontName) != "")
				? SwfAvm2Runtime.cleanSwfFontName(sym.displayFontName)
				: null;
			switch (sym.definition) {
				case TFont(_, FDFont2(_, d)), TFont(_, FDFont3(d)):
					var style = d.isBold && d.isItalic ? "boldItalic" : (d.isBold ? "bold" : (d.isItalic ? "italic" : "regular"));
					return {fontName: overrideName != null ? overrideName : SwfAvm2Runtime.cleanSwfFontName(d.name), fontStyle: style};
				case TFontInfo(_, FIDFont1(_, _, _, fi)), TFontInfo(_, FIDFont2(_, fi)):
					var style2 = fi.isBold && fi.isItalic ? "boldItalic" : (fi.isBold ? "bold" : (fi.isItalic ? "italic" : "regular"));
					return {fontName: overrideName != null ? overrideName : SwfAvm2Runtime.cleanSwfFontName(fi.name), fontStyle: style2};
				default:
					if (overrideName != null)
						return {fontName: overrideName, fontStyle: "regular"};
			}
		}
		return {fontName: "SimHei", fontStyle: "regular"};
	}

	public static function registerFontClass(vm:SwfAvm2Runtime, fontCls:Dynamic):Void {
		var sym:Null<SwfSymbol> = null;
		if (Std.isOfType(fontCls, SwfAvm2Class)) {
			var c:SwfAvm2Class = cast fontCls;
			sym = c.symbol;
			if (sym == null && c.classInfo != null && vm.uiContext != null) {
				var ms = vm.uiContext.findMovieSymbolForClass(c.classInfo);
				if (ms != null)
					sym = ms.symbol;
			}
		} else if (Std.isOfType(fontCls, SwfAvm2Asset)) {
			sym = (cast fontCls : SwfAvm2Asset).symbol;
		}
		var meta = vm.extractFontMeta(sym);
		if (sym != null && sym.embeddedFontData != null) {
			var fonts = vm.uiContext?.capabilities.fonts;
			if (fonts != null && fonts.registerEmbeddedFont != null)
				fonts.registerEmbeddedFont(sym.embeddedFontData, meta.fontName);
		}
		for (rf in vm.registeredFonts) {
			if (rf.values.get("fontName") == meta.fontName && rf.values.get("fontStyle") == meta.fontStyle)
				return;
		}
		var rec = new SwfAvm2Record();
		rec.tagTypes(["Font", "flash.text.Font"]);
		rec.values.set("fontName", meta.fontName);
		rec.values.set("fontStyle", meta.fontStyle);
		rec.values.set("fontType", "embedded");
		rec.values.set("hasGlyphs",SwfAvm2FontTools.glyphs(vm,sym));
		vm.registeredFonts.push(rec);
	}

	public static function definitionByName(vm:SwfAvm2Runtime, className:String):Dynamic {
		var normalized = StringTools.replace(className, "::", ".");
		var cls = vm.classObjects.get(normalized) ?? vm.classObjects.get(className);
		if (cls != null)
			return cls;
		var nativeAsset = vm.assetForName(normalized) ?? vm.assetForName(className);
		if (nativeAsset != null)
			return nativeAsset;
		return vm.host != null ? vm.host.resolveHostDefinition(className, true) : null;
	}

	public static function addFrameScripts(vm:SwfAvm2Runtime, object:SwfAvm2Object, args:Array<Dynamic>):Void {
		var i = 0;
		var cInfo = object.classInfo;
		while (i + 1 < args.length) {
			var f = Std.int(SwfAvm2Runtime.toNumber(args[i++])) + 1;
			var fn = args[i++];
			if (f < 1)
				continue;
			var mt = cInfo != null ? cInfo.frameMethods.get(f) : null;
			var fnObj = Std.downcast(fn, SwfAvm2Function);
			var isDefaultTrait = mt != null
				&& fnObj != null
				&& fnObj.owner == object
				&& fnObj.builtinId == null
				&& @:privateAccess fnObj.nativeCall == null
				&& fnObj.capturedScopes.length == 0
				&& fnObj.unitIndex == mt.unitIndex
				&& fnObj.methodIndex == mt.methodIndex;
			if (isDefaultTrait) {
				if (object.frameScripts != null && object.frameScripts.exists(f)) {
					object.frameScripts.remove(f); object.frameScriptsGen++;
					object.dirtyGen = vm.bumpDirtyGen();
				}
			} else {
				if (fn == null || SwfAvm2Undefined.is(fn)) {
					if (mt == null) {
						if (object.frameScripts != null && object.frameScripts.exists(f)) {
							object.frameScripts.remove(f); object.frameScriptsGen++;
							object.dirtyGen = vm.bumpDirtyGen();
						}
						continue;
					}
					fn = null;
				} else {
					vm.refMutatedSinceGc = true;
				}
				if (object.frameScripts == null)
					object.frameScripts = new Map();
				object.frameScripts.set(f, fn); object.frameScriptsGen++;
				object.dirtyGen = vm.bumpDirtyGen();
			}
		}
	}

	public static function gotoFrame(vm:SwfAvm2Runtime, clip:SwfMovieClipInstance, args:Array<Dynamic>, play:Bool):Void {
		if (args.length == 0)
			return;
		var target:Dynamic = args[0];
		if (args.length > 1 && args[1] != null && !SwfAvm2Undefined.is(args[1]) && clip.sceneIndex() >= 0) {
			var name = SwfAvm2Builtins.toString(args[1]), scenes = clip.movie.scenes;
			for (i => scene in scenes) if (scene.name == name) {
				var last = i+1 < scenes.length ? scenes[i+1].offset : clip.totalFrames;
				var frame = -1;
				if (Std.isOfType(target,String)) {
					for (j in scene.offset...last) if (clip.movie.frames[j].label == target) { frame = j; break; }
				} else frame = scene.offset + SwfAvm2Builtins.toInt32(target) - 1;
				if (frame < scene.offset || frame >= last) vm.throwAvmError("ArgumentError","Frame not found in scene",2109);
				clip.gotoFrame(frame,play);
				return;
			}
			vm.throwAvmError("ArgumentError","Scene not found",2108);
		}
		if (Std.isOfType(target, String)) {
			var label = Std.string(target);
			var frame = clip.frameForLabel(label);
			if (frame < 0) {
				var parsedIdx = Std.parseInt(StringTools.trim(label));
				if (parsedIdx != null && parsedIdx >= 1 && parsedIdx <= clip.totalFrames)
					frame = parsedIdx - 1;
			}
			if (frame < 0) {
				if (vm.uiContext != null)
					return;
				throw 'Unknown SWF frame label $target';
			}
			clip.gotoFrame(frame, play);
		} else {
			var frame = SwfAvm2Builtins.floatToInt32Fast(SwfAvm2Runtime.toFloat(target)) - 1;
			if (vm.uiContext != null && clip.totalFrames > 0) {
				if (frame < 0) frame = 0;
				else if (frame >= clip.totalFrames) frame = clip.totalFrames - 1;
			}
			if (frame < 0 || frame >= clip.totalFrames) {
				if (vm.uiContext != null)
					return;
				throw 'Invalid SWF frame $target';
			}
			clip.gotoFrame(frame, play);
		}
		if (clip.onPlayback != null)
			clip.onPlayback(clip.currentFrame, play);
	}

	public static function assetForName(vm:SwfAvm2Runtime, property:String):Dynamic {
		var binding = SwfAvm2NativeBindings.find(property);
		if (binding != null || SwfAvm2Runtime.isNativeFallback(property)) {
			var canon = binding == null ? property : binding.qualifiedName;
			var cached = vm.classObjects.get(canon);
			if (cached == null) {
				cached = new SwfAvm2Class(vm, null, canon, null, null, binding);
				vm.classObjects.set(canon, cached);
				if (canon != property && !vm.classObjects.exists(property))
					vm.classObjects.set(property, cached);
			}
			return cached;
		}
		if (vm.movie == null)
			return null;
		var cachedAsset = vm.assetObjects.get(property);
		if (cachedAsset != null)
			return cachedAsset;
		var id:Null<Int> = vm.movie.symbolClasses.get(property);
		if (id == null) {
			for (candidate in vm.movie.classSymbols.keys())
				if (vm.movie.classSymbols[candidate] == property)
					id = candidate;
		}
		if (id == null)
			id = vm.movie.exportedSymbols.get(property);
		if (id == null)
			return null;
		var createdAsset = new SwfAvm2Asset(vm.movie.symbols.get(id), property);
		vm.assetObjects.set(property, createdAsset);
		return createdAsset;
	}

	public static function formatAs3QName(name:String):String {
		if (name == null || name.indexOf("::") >= 0)
			return name;
		var dot = name.lastIndexOf(".");
		if (dot < 0)
			return name;
		return name.substr(0, dot) + "::" + name.substr(dot + 1);
	}

	public static function isNativeFallback(name:String):Bool {
		if (SwfAvm2Builtins.isErrorClassName(name))
			return true;
		if (SwfAvm2Vector.extractElemTypeFromTypeName(name) != null)
			return true;
		return switch (name) {
			case "RegExp", "Date", "Math", "int", "uint", "Number", "String", "Boolean", "Array", "Object", "Class", "Function",
				"JSON", "XML", "XMLList": true;
			default:
				StringTools.startsWith(name, "flash.display.") || StringTools.startsWith(name, "flash.events.")
					|| StringTools.startsWith(name, "flash.text.") || StringTools.startsWith(name, "flash.net.")
					|| StringTools.startsWith(name, "flash.system.") || StringTools.startsWith(name, "flash.media.")
					|| StringTools.startsWith(name, "flash.geom.") || StringTools.startsWith(name, "flash.filters.")
					|| StringTools.startsWith(name, "flash.ui.") || StringTools.startsWith(name, "flashx.textLayout.");
		};
	}
}
