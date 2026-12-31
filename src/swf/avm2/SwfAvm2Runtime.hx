package swf.avm2;

import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.ISwfAvm2Host.ISwfFilteredPropertyHost;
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

/**
 * Pure-Haxe Zero-Boxing Sandboxed AVM2 Virtual Machine.
 *
 * Uses a pre-allocated dual-track unboxed value arena (`vTags:Array<Int>`, `vNums:Array<Float>`, `vObjs:Array<Dynamic>`),
 * flat 4-Int stride bytecode tapes, unboxed parallel object slot arrays, 1-Slot Inline Caching for both slots and VTable
 * methods, reusable ArenaFrame pools (zero per-call CallFrame/Array allocations), strict per-fighter heap isolation,
 * and microsecond-grade whole-VM deterministic rollback snapshots.
 */
class SwfAvm2Runtime implements ISwfTimelineRuntime {
	static var nextRuntimeUid:Int = 1;
	public final runtimeUid:Int = nextRuntimeUid++;
	public final movie:SwfMovie;
	public final module:SwfAbcModule;
	public var abc(get, never):Null<ABCData>;

	inline function get_abc():Null<ABCData>
		return module != null && module.units.length > 0 && module.units[0] != null ? module.units[0].abc : null;

	public var host(default, null):Null<ISwfAvm2Host>;
	public var hostIsFiltered(default, null):Bool = false;
	public var hasForeignClipPeer:Bool = false;
	public var uiContext(default, null):Null<SwfAvm2UiContext> = null;
	public final playback = new SwfAvm2Playback();
	public final sensors = new SwfAvm2Sensors();
	public final textRenderer = new SwfAvm2TextRenderer();
	public final diagnostics = new SwfAvm2Diagnostics();
	public final gameInput = new SwfAvm2GameInput();
	public final desktop = new SwfAvm2Desktop();
	public final network = new SwfAvm2Network();

	public function attachUiContext(ctx:SwfAvm2UiContext):Void {
		this.uiContext = ctx;
		globalGen++;
	}

	public inline function registerDynamicClass(cls:AbcClassInfo, cObj:SwfAvm2Class, mergeGlobal:Bool):Void
		SwfAvm2TimelineHost.registerDynamicClass(this, cls, cObj, mergeGlobal);

	public inline function registerDynamicAsset(name:String, ast:SwfAvm2Asset, mergeGlobal:Bool):Void
		SwfAvm2TimelineHost.registerDynamicAsset(this, name, ast, mergeGlobal);

	public inline function currentCallerUnitIndex():Int {
		return current != null ? current.unitIndex : -1;
	}

	public inline function hasStackFrameInUnits(startUnit:Int, endUnit:Int):Bool
		return SwfAvm2TimelineHost.hasStackFrameInUnits(this, startUnit, endUnit);

	public inline function hasMarkedObjectInUnits(startUnit:Int, endUnit:Int, epoch:Int):Bool
		return SwfAvm2TimelineHost.hasMarkedObjectInUnits(this, startUnit, endUnit, epoch);

	public inline function enqueueClassStaticsForClasses(classes:Null<Array<AbcClassInfo>>, enqueueVal:Dynamic->Void):Void
		SwfAvm2TimelineHost.enqueueClassStaticsForClasses(this, classes, enqueueVal);

	public inline function disposeObjectsFromUnits(startUnit:Int, endUnit:Int):Void
		SwfAvm2TimelineHost.disposeObjectsFromUnits(this, startUnit, endUnit);

	public inline function unregisterDynamicBranch(
		addedClasses:Null<Array<AbcClassInfo>>,
		addedClassObjs:Null<Array<SwfAvm2Class>>,
		addedAssets:Null<Array<{name:String, asset:SwfAvm2Asset}>>,
		startScript:Int,
		endScript:Int
	):Void
		SwfAvm2TimelineHost.unregisterDynamicBranch(this, addedClasses, addedClassObjs, addedAssets, startScript, endScript);

	inline function bindExistingPeerToClip(clip:SwfMovieClipInstance, peer:SwfAvm2Object):Void
		SwfAvm2TimelineHost.bindExistingPeerToClip(this, clip, peer);
	public var frameScriptQueue:Null<ISwfFrameScriptQueue>;
	public var onPeerCreated:Null<SwfAvm2Object->Void> = null;
	public var onPeerDisposed:Null<SwfAvm2Object->Void> = null;
	public var liveClips(default, null):Int = 0;

	final peers:ObjectMap<SwfMovieClipInstance, SwfAvm2Object> = new ObjectMap();
	final peersByClipUid:Map<Int, SwfAvm2Object> = new Map();
	final clipsByUid:Map<Int, SwfMovieClipInstance> = new Map();
	final heapObjects:Map<Int, SwfAvm2Object> = new Map();
	public final amfAliases:Map<String, String> = new Map();

	public function aliasForClass(name:String):String {
		for (alias => className in amfAliases)
			if (name == className) return alias;
		return "";
	}

	final classObjects:Map<String, SwfAvm2Class> = new Map();
	public final classesWithPrototypes:Array<SwfAvm2Class> = [];
	final classStatics:Map<String, SwfAvm2Object> = new Map();
	final initializingStatics:Map<String, Bool> = new Map();
	final initializedScripts:Map<Int, Bool> = new Map();
	var initMetaGen:Int = 1;
	var _snapInitGen:Int = -1;
	var _snapScriptsCache:Null<Array<Int>> = null;
	var _snapStaticsCache:Null<Array<String>> = null;
	final initializingScripts:Map<Int, Bool> = new Map();
	final hostTokens:Map<String, Dynamic> = new Map();
	final hostRoots:Map<Int, SwfAvm2Object> = new Map();
	public var snapshotHost:Null<SwfAvm2SnapshotHost>;
	public var onTraceHostRoots:Null<(Dynamic->Void)->Void> = null;
	public var onCaptureHostState:Null<(Dynamic->SwfAvm2Snapshot.Avm2SnapVal)->Dynamic> = null;
	public var onRestoreHostState:Null<(Dynamic, SwfAvm2Snapshot.Avm2SnapVal->Dynamic)->Void> = null;
	public var onResolveMissingHostToken:Null<String->Dynamic> = null;
	public var onEncodeHostObject:Null<Dynamic->Null<String>> = null;
	var allocsSinceGc:Int = 0;
	var refMutatedSinceGc:Bool = true;
	static var nextGcEpoch:Int = 1;
	final gcObjQueue:Array<SwfAvm2Object> = [];
	final gcValQueue:Array<Dynamic> = [];
	final geomOutBox:Array<Dynamic> = [null];
	public var domainMemory:Null<SwfAvm2ByteArray> = null;
	var appDomainRecord:Null<SwfAvm2Record> = null;
	final icTableList:Array<Null<BodyIcTable>> = [];

	/** Pre-allocated Zero-Boxing Dual-Track Value & Scope Arena (`ArrayBytes_Int` & `ArrayBytes_Float` on HashLink). */
	var vTags:Array<Int> = [];
	var vNums:Array<Float> = [];
	var vObjs:Array<Dynamic> = [];
	var arenaCap:Int = 0;

	var sVals:Array<Dynamic> = [];
	var sWith:Array<Int> = [];
	var scopeCap:Int = 0;
	var scopeTop:Int = 0;

	/** Unboxed return register between bytecode frames. */
	var retTag:Int = SwfAvm2Value.TAG_NULL;
	var retNum:Float = 0.0;
	var retObj:Dynamic = null;

	final framePool:Array<ArenaFrame> = [];
	var current:Null<ArenaFrame> = null;

	final global:SwfAvm2Object;
	var remaining:Int = 0;
	var logCount = 0;
	final reported:Map<String, Bool> = [];

	var rngLow:Int;
	var rngHigh:Int;
	var logicalTick:Int = 0;
	var logicalTickRemainder:Float = 0.0;
	var nextObjId:Int = 1;
	var nextClipUid:Int = 1;
	public var nextUiInstId:Int = 1;
	var dirtyCounter:Int = 1;

	public var errorCount(default, null) = 0;
	public var lastError(default, null):Null<String>;
	public final errors:Array<String> = [];
	public var warningCount(default, null) = 0;
	public var lastWarning(default, null):Null<String>;
	public final warnings:Array<String> = [];

	static inline var INSTRUCTION_LIMIT = 100000;
	static inline var DEPTH_LIMIT = 64;
	static inline var MAX_DIAGNOSTIC_LOG = 128;
	var _disposed:Bool = false;
	static final EMPTY_ARGS:Array<Dynamic> = [];
	public static var defaultJitEnabled:Bool = true;
	public var instructionLimit:Int = INSTRUCTION_LIMIT;
	public var totalInstructionsExecuted:Int = 0;
	// Direct inline-cache calls skip the per-method entry counters.
	public var jitPicEntries(default, null):Int = 0;
	// Counts only calls routed through executeArenaMethod, excluding direct PIC/closure calls.
	public var arenaEntries(default, null):Int = 0;
	public var mixedSparseClipSkips(default, null):Int = 0;
	public var controllerProbes(default, null):Int = 0;
	public var controllerHits(default, null):Int = 0;
	public var clipReadHits(default, null):Int = 0;
	public var clipWriteHits(default, null):Int = 0;
	public var clipDynamicWriteHits(default, null):Int = 0;
	public var clipCallHits(default, null):Int = 0;
	public var jitEnabled:Bool;
	public var globalGen:Int = 1;
	public var hasUiAddedRemovedListeners:Bool = false;
	public var hasUiStagePresenceListeners:Bool = false;
	final assetObjects:Map<String, SwfAvm2Asset> = new Map();
	final registeredFonts:Array<SwfAvm2Record> = [];
	final jitGasRef:Array<Int> = [0, 0, 0];
	var jitActiveReceiver:Null<SwfAvm2Object> = null;
	var jitActiveBundle:Null<SwfClassJitBundle> = null;
	var jitPendingError:Dynamic = null;
	var jitBoundHostFn:Null<(Int, Int, Float, Float) -> Float> = null;
	var jitActiveArr0:Null<Array<Dynamic>> = null;
	var jitActiveArr1:Null<Array<Dynamic>> = null;
	#if hl
	final jitVmState:HlBytes = new HlBytes(64);
	final jitRetObjBox:NativeArray<Dynamic> = new NativeArray<Dynamic>(1);
	var vTagsBytes:Null<HlBytes> = null;
	var vNumsBytes:Null<HlBytes> = null;
	var vObjsNative:Null<NativeArray<Dynamic>> = null;
	#end
	static inline var IC_NONE = 0;
	static inline var IC_SLOT = 1;
	static inline var IC_METHOD = 2;
	static inline final IC_SCOPE_THIS = 3;
	static inline final IC_DYN_SHAPE = 5;
	static inline final IC_CLIP_PROP = 6;
	static inline final IC_GLOBAL_VAL = 7;
	static inline final IC_CLIP_CALL = 8;
	static inline final IC_MATH_CALL = 9;
	static inline final IC_REC_CTRL_CALL = 10;
	static inline final IC_UI_PROP = 11;
	static inline final IC_UI_CALL = 12;
	static inline final IC_SUPER_METHOD = 13;
	static inline final IC_COERCE_CLS = 14;
	static inline final IC_FIND_GLOBAL = 15;
	static inline final IC_CLASS_CAST = 16;
	static inline final IC_RECORD_PROP = 17;
	static inline final IC_OUTER_ACT_SLOT = 18;
	static inline final IC_REC_SHAPE = 19;
	static inline final IC_FUNC_APPLY = 20;
	static inline final IC_CLIP_DYNAMIC_WRITE = 21;
	static inline final IC_NEW_OBJ_SHAPE = 22;
	static inline final IC_LATE_DYN_SHAPE = 23;
	static inline final IC_LATE_SLOT = 24;
	static inline final IC_LATE_REC_SHAPE = 25;

	static inline final RPROP_GX = 1;
	static inline final RPROP_GY = 2;
	static inline final RPROP_GW = 3;
	static inline final RPROP_GH = 4;
	static inline final RPROP_RIGHT = 5;
	static inline final RPROP_BOTTOM = 6;

	#if hl
	var _picResolvedJid:Int = -1;
	#end

	static inline final MCALL_ABS = 1;
	static inline final MCALL_MIN = 2;
	static inline final MCALL_MAX = 3;
	static inline final MCALL_FLOOR = 4;
	static inline final MCALL_CEIL = 5;
	static inline final MCALL_ROUND = 6;
	static inline final MCALL_SQRT = 7;
	static inline final MCALL_SIN = 8;
	static inline final MCALL_COS = 9;
	static inline final MCALL_TAN = 10;
	static inline final MCALL_ATAN2 = 11;
	static inline final MCALL_POW = 12;
	static inline final MCALL_RANDOM = 13;

	public function new(movie:SwfMovie, ?sharedModule:SwfAbcModule, rngSeed:Int = 0x5A17C0DE, deferScriptInit:Bool = false) {
		this.jitEnabled = defaultJitEnabled;
		this.movie = movie;
		this.rngLow = rngSeed != 0 ? rngSeed : 0x5A17C0DE;
		this.rngHigh = (rngSeed ^ 0x4F1BBCDC) != 0 ? (rngSeed ^ 0x4F1BBCDC) : 0x9E3779B9;

		ensureArenaCapacity(4096);
		ensureScopeCapacity(512);
		for (d in 0...(DEPTH_LIMIT + 4))
			framePool.push(new ArenaFrame(d + 1));

		this.module = sharedModule != null ? sharedModule : SwfAbcModule.forMovie(movie);

		this.global = allocateObject(null, null, "global", null, false);
		global.set("NaN", Math.NaN);
		global.set("Infinity", Math.POSITIVE_INFINITY);
		global.set("undefined", SwfAvm2Undefined.VALUE);
		for (name in ["isNaN", "isFinite", "parseFloat", "parseInt", "encodeURI", "decodeURI", "encodeURIComponent", "decodeURIComponent", "isXMLName"])
			global.set(name, SwfAvm2Builtins.staticMethod("global", name, this));
		global.set("trace", rebuildBuiltinFunction(null, "global:trace"));
		for (name in ["escape", "unescape"])
			global.set(name, rebuildBuiltinFunction(null, "global:" + name));
		for (name in SwfAvm2NativeBindings.packageFunctions)
			global.set(name, rebuildBuiltinFunction(null, "global:" + name));
		global.set("JSON", new SwfAvm2Class(this, null, "JSON", null));
		global.set("XML", new SwfAvm2Class(this, null, "XML", null));
		global.set("XMLList", new SwfAvm2Class(this, null, "XMLList", null));

		for (err in module.parseErrors)
			reportError("DoABC", null, 0, err);

		for (unitClasses in module.classesByUnit) {
			for (cls in unitClasses) {
				var cObj = new SwfAvm2Class(this, cls.classIndex, cls.qualifiedName, symbolForClass(cls.qualifiedName), cls);
				classObjects.set(cls.qualifiedName, cObj);
				if (!classObjects.exists(cls.localName))
					classObjects.set(cls.localName, cObj);
			}
		}

		if (!deferScriptInit)
			initAllScripts();
	}

	public function initAllScripts():Void {
		for (scriptDef in module.scripts)
			ensureScriptInitialized(scriptDef);
	}

	function ensureArenaCapacity(needed:Int):Void {
		if (needed <= arenaCap)
			return;
		var nextCap = arenaCap == 0 ? 4096 : arenaCap;
		while (nextCap < needed)
			nextCap = nextCap << 1;
		vTags.resize(nextCap);
		vNums.resize(nextCap);
		vObjs.resize(nextCap);
		for (i in arenaCap...nextCap) {
			vTags[i] = SwfAvm2Value.TAG_UNDEFINED;
			vNums[i] = 0.0;
			vObjs[i] = null;
		}
		arenaCap = nextCap;
		#if hl
		vTagsBytes = HlBytes.getArray(vTags);
		vNumsBytes = HlBytes.getArray(vNums);
		var ad:ArrayDyn = cast vObjs;
		var ao:ArrayObj<Dynamic> = Std.downcast(@:privateAccess ad.array, ArrayObj);
		vObjsNative = ao != null ? @:privateAccess ao.array : null;
		#end
	}

	function ensureScopeCapacity(needed:Int):Void {
		if (needed <= scopeCap)
			return;
		var nextCap = scopeCap == 0 ? 512 : scopeCap;
		while (nextCap < needed)
			nextCap = nextCap << 1;
		sVals.resize(nextCap);
		sWith.resize(nextCap);
		for (i in scopeCap...nextCap) {
			sVals[i] = null;
			sWith[i] = 0;
		}
		scopeCap = nextCap;
	}

	public inline function globalObject():SwfAvm2Object
		return global;

	public inline function bumpDirtyGen():Int
		return ++dirtyCounter;

	public function nextRandom():Float {
		var s1L = rngLow;
		var s1H = rngHigh;
		var s0L = s1H;
		var s0H = s1L;
		s1L ^= (s1L << 23);
		s1H ^= (s1H << 23) | (s1L >>> 9);
		var nL = s1L ^ s0L ^ (s1L >>> 17) ^ (s0L >>> 26);
		var nH = s1H ^ s0H ^ (s1H >>> 17) ^ (s0H >>> 26);
		if (nL == 0 && nH == 0)
			nL = 1;
		rngLow = nL;
		rngHigh = nH;
		var u32 = ((nL + nH) >>> 0);
		var unsignedVal:Float = u32 < 0 ? (u32 : Float) + 4294967296.0 : (u32 : Float);
		return unsignedVal / 4294967296.0;
	}

	public function advanceLogicalClock(deltaSteps:Float):Void {
		if (deltaSteps <= 0)
			return;
		if (uiContext != null && @:privateAccess uiContext.inUiClipTick)
			return;
		logicalTickRemainder += deltaSteps;
		var whole = Math.floor(logicalTickRemainder);
		if (whole > 0) {
			logicalTick += whole;
			logicalTickRemainder -= whole;
		}
	}

	public function pinHostObject(obj:Null<SwfAvm2Object>):Null<SwfAvm2Object> {
		if (obj != null && obj.objId > 0 && !obj.disposed)
			hostRoots.set(obj.objId, obj);
		return obj;
	}

	public function unpinHostObject(obj:Null<SwfAvm2Object>):Void {
		if (obj != null && obj.objId > 0) {
			hostRoots.remove(obj.objId);
			refMutatedSinceGc = true;
		}
	}

	public function collectGarbage():Int
		return SwfAvm2GarbageCollector.collect(this);

	function scrubDisposedIcRefs():Void {
		for (tbl in icTableList) {
			if (tbl == null) continue;
			var kinds = tbl.kinds;
			var objs = tbl.cachedObjs;
			for (i in 0...kinds.length) {
				var k = kinds[i];
				if ((k == IC_GLOBAL_VAL || k == IC_FIND_GLOBAL) && objs[i] != null && Std.isOfType(objs[i], SwfAvm2Object)
					&& (cast objs[i] : SwfAvm2Object).disposed) {
					kinds[i] = IC_NONE;
					objs[i] = null;
				}
			}
		}
	}

	function invalidateSnapshotSensitiveIcs():Void {
		globalGen++;
		for (tbl in icTableList) {
			if (tbl == null) continue;
			var kinds = tbl.kinds;
			var objs = tbl.cachedObjs;
			var fns = tbl.cachedFns;
			for (i in 0...kinds.length) {
				var k = kinds[i];
				if (k == IC_GLOBAL_VAL || k == IC_REC_CTRL_CALL || k == IC_FIND_GLOBAL || k == IC_CLASS_CAST) {
					kinds[i] = IC_NONE;
					objs[i] = null;
					fns[i] = null;
				}
			}
		}
	}

	public function captureSnapshot():Avm2VmSnapshot {
		if (current == null && (allocsSinceGc > 0 || refMutatedSinceGc))
			collectGarbage();
		return SwfAvm2Snapshot.capture(this);
	}

	public function restoreSnapshot(snapshot:Avm2VmSnapshot):Void
		SwfAvm2Snapshot.restore(this, snapshot);

	public function registerHostToken(token:String, target:Dynamic):Void {
		hostTokens.set(token, target);
		if (Std.isOfType(target, SwfAvm2Record))
			(cast target : SwfAvm2Record).hostToken = token;
	}

	public function unregisterHostToken(token:String):Void {
		if (token != null)
			hostTokens.remove(token);
	}

	final _disposeCallbacks:Array<Void->Void> = [];

	public function addDisposeCallback(cb:Void->Void):Void {
		if (cb != null && !_disposed && _disposeCallbacks.indexOf(cb) < 0)
			_disposeCallbacks.push(cb);
	}

	function resolveHostToken(token:String):Dynamic {
		var hit = hostTokens.get(token);
		if (hit != null || onResolveMissingHostToken == null)
			return hit;
		return onResolveMissingHostToken(token);
	}

	function allocateObject(?clip:SwfMovieClipInstance, ?symbol:SwfSymbol, className:String = "Object", ?classInfo:AbcClassInfo,
			isStaticContainer:Bool = false):SwfAvm2Object {
		var info = classInfo != null ? classInfo : (module != null ? module.classesByName.get(className) : null);
		var obj = new SwfAvm2Object(this, clip, symbol, className, info, isStaticContainer);
		obj.objId = nextObjId++;
		obj.dirtyGen = bumpDirtyGen();
		heapObjects.set(obj.objId, obj);
		allocsSinceGc++;
		if (diagnostics.watchAllocations) diagnostics.allocated(this,obj);
		return obj;
	}

	public function throwAvmError(errorClass:String, message:String, id:Int = 0):Void {
		throw new Avm2ThrownBox(makeError(errorClass, message, id));
	}

	public inline function methodParamCount(unitIndex:Int, methodIndex:Int):Int {
		return module != null ? module.methodParamCount(unitIndex, methodIndex) : 0;
	}

	public static inline function strictEqualsPublic(a:Dynamic, b:Dynamic):Bool {
		return strictEquals(a, b);
	}

	function ensureDomainMemory():SwfAvm2ByteArray {
		if (domainMemory == null) {
			domainMemory = new SwfAvm2ByteArray(this, 1024);
			domainMemory.setLength(1024);
		}
		return domainMemory;
	}

	public inline function applicationDomainObject():SwfAvm2Record
		return SwfAvm2TimelineHost.applicationDomainObject(this);

	inline function hasRegisteredDefinition(rawName:String):Bool
		return SwfAvm2TimelineHost.hasRegisteredDefinition(this, rawName);

	inline function ensureScriptInitialized(scriptDef:AbcScriptDef):Void
		SwfAvm2TimelineHost.ensureScriptInitialized(this, scriptDef);

	inline function ensureExportInitialized(localName:String, ?packages:Array<String>):Void
		SwfAvm2TimelineHost.ensureExportInitialized(this, localName, packages);

	public inline function ensureClassStatics(cls:AbcClassInfo):SwfAvm2Object
		return SwfAvm2TimelineHost.ensureClassStatics(this, cls);

	function runScript(phase:String, peer:SwfAvm2Object, frame:Int, run:Void->Void):Void {
		try
			run()
		catch (error:Dynamic)
			reportError(phase, peer, frame, unwrapThrown(error));
	}

	function reportError(phase:String, peer:SwfAvm2Object, frame:Int, error:Dynamic):Void {
		errorCount++;
		var clip = peer == null ? null : peer.clip;
		var context = peer == null ? "" : " " + peer.className;
		if (clip != null)
			context += ' symbol=${clip.characterId} frame=$frame';
		lastError = '[AVM2] $phase$context $error';
		if (errors.length < MAX_DIAGNOSTIC_LOG)
			errors.push(lastError);
		logOnce(lastError);
	}

	public function warn(message:String):Void {
		var where = current == null ? "" : location(current);
		lastWarning = '[AVM2] $where $message';
		warningCount++;
		if (warnings.length < MAX_DIAGNOSTIC_LOG)
			warnings.push(lastWarning);
		logOnce(lastWarning);
	}

	function logOnce(message:String):Void {
		if (logCount >= 64 || reported.exists(message))
			return;
		reported.set(message, true);
		logCount++;
		trace(message);
	}

	function location(frame:ArenaFrame):String {
		var method = module.methodName(frame.unitIndex, frame.bodyIndex);
		var opStr = frame.op < 0 ? "decode" : Avm2Op.legacyName(frame.op, frame.opFlag);
		return '$method offset=${frame.offset} op=$opStr';
	}

	public function attachHost(host:ISwfAvm2Host):Void {
		this.host = host;
		this.hostIsFiltered = host != null && Std.isOfType(host, ISwfFilteredPropertyHost);
		globalGen++;
		for (ic in icTableList) {
			if (ic != null) {
				for (i in 0...ic.vtableIds.length) {
					ic.vtableIds[i] = -1;
					ic.vtableIds2[i] = -1;
					ic.vtableIds3[i] = -1;
					ic.vtableIds4[i] = -1;
					ic.kinds[i] = IC_NONE;
				}
			}
		}
		if (host != null)
			host.onHostAttached(this);
	}

	public inline function objectFor(clip:Null<SwfMovieClipInstance>):Null<SwfAvm2Object>
		return SwfAvm2TimelineHost.objectFor(this, clip);

	public inline function rebindRestoredClip(clip:SwfMovieClipInstance, savedClipUid:Int):Null<SwfAvm2Object>
		return SwfAvm2TimelineHost.rebindRestoredClip(this, clip, savedClipUid);

	public inline function rebindClipUid(clip:SwfMovieClipInstance, clipUid:Int):Null<SwfAvm2Object>
		return rebindRestoredClip(clip, clipUid);

	public inline function clipUidFor(clip:SwfMovieClipInstance):Int
		return SwfAvm2TimelineHost.clipUidFor(this, clip);

	public inline function callIfPresent(peer:SwfAvm2Object, name:String, args:Array<Dynamic>):Void
		SwfAvm2TimelineHost.callIfPresent(this, peer, name, args);

	public inline function hasMethod(peer:SwfAvm2Object, name:String):Bool
		return SwfAvm2TimelineHost.hasMethod(this, peer, name);

	public inline function invokeMethodIfPresent(peer:SwfAvm2Object, name:String, args:Array<Dynamic>):Dynamic
		return SwfAvm2TimelineHost.invokeMethodIfPresent(this, peer, name, args);

	public inline function onCreate(clip:SwfMovieClipInstance):Void
		SwfAvm2TimelineHost.onCreate(this, clip);

	inline function materializeClipPeer(clip:SwfMovieClipInstance):SwfAvm2Object
		return SwfAvm2TimelineHost.materializeClipPeer(this, clip);

	public inline function onTimelineFrameApplied(clip:SwfMovieClipInstance):Void
		SwfAvm2TimelineHost.onTimelineFrameApplied(this, clip);

	public inline function syncTimelineSlots(peer:SwfAvm2Object):Void
		SwfAvm2TimelineHost.syncTimelineSlots(this, peer);

	public inline function onFrame(clip:SwfMovieClipInstance):Void
		SwfAvm2TimelineHost.onFrame(this, clip);

	inline function queueTimelineCallback(clip:SwfMovieClipInstance, callback:Void->Void):Void
		SwfAvm2TimelineHost.queueTimelineCallback(this, clip, callback);

	static final ENTER_FRAME_EVENT_TAGS:Array<String> = ["Event", "flash.events.Event"];

	static inline function ensureEnterFrameArgs(peer:SwfAvm2Object):Array<Dynamic>
		return SwfAvm2TimelineHost.ensureEnterFrameArgs(peer);

	public inline function onEnterFrame(clip:SwfMovieClipInstance):Void
		SwfAvm2TimelineHost.onEnterFrame(this, clip);

	public inline function onDispose(clip:SwfMovieClipInstance):Void
		SwfAvm2TimelineHost.onDispose(this, clip);

	public inline function dispose():Void
		SwfAvm2TimelineHost.dispose(this);

	public function executeMethod(receiver:SwfAvm2Object, methodIndex:Int, args:Array<Dynamic>):Dynamic {
		var unitIdx = 0;
		if (!module.hasMethodBody(0, methodIndex)) {
			for (u in 1...module.units.length)
				if (module.hasMethodBody(u, methodIndex)) {
					unitIdx = u;
					break;
				}
		}
		return executeMethodInUnit(receiver, unitIdx, methodIndex, args);
	}

	/** Host/external entrypoint: unboxes `args` once onto the arena, executes 0-boxing tape, and boxes return value at boundary. */
	public function executeMethodInUnit(receiver:SwfAvm2Object, unitIndex:Int, methodIndex:Int, args:Array<Dynamic>, ?outerScopes:Array<Dynamic>,
			?boundSuper:AbcClassInfo):Dynamic {
		var argLen = args == null ? 0 : args.length;
		var argStart = current == null ? 0 : current.sp;
		if (argLen > 0) {
			ensureArenaCapacity(argStart + argLen + 16);
			for (i in 0...argLen)
				writeBoxedAt(argStart + i, args[i]);
			if (current != null)
				current.sp = argStart + argLen;
		}
		var normOuter:Null<Array<SwfAvm2ScopeEntry>> = (outerScopes == null || outerScopes.length == 0) ? null
			: (Std.isOfType(outerScopes[0], SwfAvm2ScopeEntry) ? cast outerScopes : SwfAvm2Function.normalizeScopes(outerScopes));
		executeArenaMethod(receiver, unitIndex, methodIndex, argStart, argLen, normOuter, boundSuper);
		if (current != null)
			current.sp = argStart;
		var result:Dynamic = retTag == SwfAvm2Value.TAG_UNDEFINED ? null : boxFromValues(retTag, retNum, retObj);
		if (current == null) {
			retTag = SwfAvm2Value.TAG_NULL;
			retNum = 0.0;
			retObj = null;
		}
		return result;
	}

	/** Zero-allocation single-arg closure call directly on the shared Arena (used by EventDispatcher). */
	public function callFunction1Direct(fn:SwfAvm2Function, arg0:Dynamic):Dynamic {
		if (fn == null)
			return null;
		if (@:privateAccess fn.nativeCall != null)
			return @:privateAccess fn.nativeCall([arg0]);
		if (fn.methodIndex == null)
			return SwfAvm2Undefined.VALUE;
		var target = fn.owner != null ? fn.owner : global;
		var argStart = current == null ? 0 : current.sp;
		ensureArenaCapacity(argStart + 16);
		writeBoxedAt(argStart, arg0);
		if (current != null)
			current.sp = argStart + 1;
		executeArenaMethod(target, fn.unitIndex, fn.methodIndex, argStart, 1, fn.capturedScopes, null, false);
		if (current != null)
			current.sp = argStart;
		var result:Dynamic = retTag == SwfAvm2Value.TAG_UNDEFINED ? null : boxFromValues(retTag, retNum, retObj);
		if (current == null) {
			retTag = SwfAvm2Value.TAG_NULL;
			retNum = 0.0;
			retObj = null;
		}
		return result;
	}

	/** Ruffle-style zero-boxing in-VM EventDispatcher listener invocation (with direct native SLJIT fast path). */
	public function dispatchListener1InVm(fn:SwfAvm2Function, evObj:Dynamic):Void {
		if (fn == null)
			return;
		if (@:privateAccess fn.nativeCall != null) {
			@:privateAccess fn.nativeCall([evObj]);
			return;
		}
		var mIdx = fn.methodIndex;
		if (mIdx == null)
			return;
		var ownerObj = fn.owner;
		var curFrame = current;
		var argStart = curFrame == null ? 0 : curFrame.sp;
		#if hl
		if (ownerObj != null && fn.capturedScopes.length == 0 && jitEnabled && jitCallDepth == 0 && curFrame != null) {
			var gkL = ownerObj.icGuardKey;
			if (gkL > 0) {
				var sljH = fn._sljitHandle;
				if (fn._sljitJid == -2) {
					var clsL = ownerObj.classInfo;
					if (clsL != null) {
						sljH = resolveDirectSljitForPic(ownerObj, clsL, fn.unitIndex, mIdx, 1, curFrame.depth);
						fn._sljitHandle = sljH;
						fn._sljitJid = _picResolvedJid;
						fn._sljitGuardKey = ownerObj.icGuardKey;
						gkL = fn._sljitGuardKey;
					} else {
						fn._sljitJid = -1;
					}
				}
				if (sljH != null && fn._sljitGuardKey == gkL) {
					if (argStart + 2 >= arenaCap)
						ensureArenaCapacity(argStart + 16);
					vTags[argStart] = evObj != null ? SwfAvm2Value.TAG_OBJ : SwfAvm2Value.TAG_NULL;
					vNums[argStart] = 0.0;
					vObjs[argStart] = evObj;
					var hdrL = ownerObj.jitHdr != null ? ownerObj.jitHdr : ownerObj.ensureJitHeader();
					var startGasL = remaining;
					jitVmState.setI32(0, startGasL);
					var rcL = SwfSljitNative.rawInvokePicFast(
						sljH, fn._sljitJid, ownerObj, hdrL, jitVmState,
						vTagsBytes, vNumsBytes, vObjsNative,
						argStart, -2, 0, (curFrame.depth & 0xFF) << 8
					);
					vObjs[argStart] = null;
					if (rcL >= 0) {
						jitPicEntries++;
						var endGasL = jitVmState.getI32(0);
						if (startGasL > endGasL)
							totalInstructionsExecuted += (startGasL - endGasL);
						remaining = endGasL;
						if (rcL != 0) {
							if ((rcL & 4) != 0) { hdrL.setI32(4, 0); ownerObj.dirtyGen = ++dirtyCounter; }
							if ((rcL & 2) != 0) { refMutatedSinceGc = true; ++dirtyCounter; }
							if ((rcL & 0x100) != 0) raiseJitTrap(rcL & 0xFF, curFrame.depth);
						}
						return;
					}
				}
			}
		}
		#end
		var target = ownerObj != null ? ownerObj : global;
		if (argStart + 16 >= arenaCap)
			ensureArenaCapacity(argStart + 16);
		if (evObj == null) {
			vTags[argStart] = SwfAvm2Value.TAG_NULL;
			vNums[argStart] = 0.0;
			vObjs[argStart] = null;
		} else {
			vTags[argStart] = SwfAvm2Value.TAG_OBJ;
			vNums[argStart] = 0.0;
			vObjs[argStart] = evObj;
		}
		if (curFrame != null)
			curFrame.sp = argStart + 1;
		var lBody = fn._cachedBody != null ? fn._cachedBody : (fn._cachedBody = module.getDecodedBody(fn.unitIndex, mIdx));
		executeArenaMethod(target, fn.unitIndex, mIdx, argStart, 1, fn.capturedScopes, null, curFrame != null, lBody);
		vObjs[argStart] = null;
		if (curFrame != null)
			curFrame.sp = argStart;
	}

	function unwindFramesTo(targetFrame:Null<ArenaFrame>, targetScopeTop:Int, error:Dynamic):Void {
		var f = current;
		var box:Null<Avm2ThrownBox> = Std.isOfType(error, Avm2ThrownBox) ? cast error : null;
		while (f != null && f != targetFrame) {
			var fBody = module.getDecodedBody(f.unitIndex, f.bodyIndex);
			if (fBody != null && f.curPc >= 0 && f.curPc < fBody.opCount) {
				f.offset = fBody.offsets[f.curPc];
				f.op = fBody.tape[f.curPc << 2];
				f.opFlag = fBody.tape[(f.curPc << 2) + 3];
			}
			if (box != null && (f.depth <= 4 || f.depth >= DEPTH_LIMIT))
				box.tracePrefix = '${location(f)} ' + box.tracePrefix;
			f = f.previous;
		}
		for (si in targetScopeTop...scopeTop) {
			sVals[si] = null;
			sWith[si] = 0;
		}
		scopeTop = targetScopeTop;
		current = targetFrame;
	}

	/** Zero-boxing internal VM-to-VM call taking arguments directly from `[argBase .. argBase + nargs)` in `vTags/vNums/vObjs`. */
	function executeArenaMethod(receiver:SwfAvm2Object, unitIndex:Int, methodIndex:Int, argBase:Int, nargs:Int, ?outerScopes:Array<SwfAvm2ScopeEntry>,
			?boundSuper:AbcClassInfo, isDirectVmCall:Bool = false, ?preResolvedBody:Avm2DecodedBody):Void {
		var body = preResolvedBody != null ? preResolvedBody : module.getDecodedBody(unitIndex, methodIndex);
		if (body == null) {
			if (unitIndex >= 0 && unitIndex < module.units.length) {
				var u = module.units[unitIndex];
				if (u == null || (methodIndex >= 0 && methodIndex < u.abc.methodTypes.length)) {
					retTag = u == null ? SwfAvm2Value.TAG_UNDEFINED : SwfAvm2Value.TAG_NULL;
					retNum = 0.0;
					retObj = null;
					return;
				}
			}
			throw 'ABC method body $methodIndex is not available';
		}

		var previous = current;
		var depthIdx = previous == null ? 0 : previous.depth;
		if (previous == null)
			remaining = instructionLimit;
		else if (depthIdx >= DEPTH_LIMIT)
			throw new Avm2VmTrap("call depth limit exceeded");

		arenaEntries++;
		if (diagnostics.watchMethods) diagnostics.enter(this,unitIndex,methodIndex,body.globalBodyId,argBase,nargs);
		var activeReceiver = receiver != null ? receiver : global;
		var activeSuper = boundSuper != null ? boundSuper : activeReceiver.classInfo;
		var activeCls = activeReceiver.classInfo;
		#if hl
		var objectHostSlot = -1;
		#end

		if (jitEnabled && body.jitSlotIndex != -1 && activeCls != null
			&& (!activeCls.jitCompiled || activeCls.jitModule != null || activeCls.auxJitModule != null)
			&& (boundSuper == null || boundSuper == activeCls)
			&& (outerScopes == null || outerScopes.length == 0)
			&& (activeReceiver.isStaticContainer
				? (activeCls.cinitMethodIndex != methodIndex || activeCls.unitIndex != unitIndex)
				: (!activeReceiver.hasInstanceAccessors && (!activeReceiver.hasDynamicProps || activeCls.isSealed)
					&& activeReceiver.nameSlots == null))) {
			if (body.handlers.length > 0 || body.needsRest || body.needsArguments) {
				body.jitSlotIndex = -1;
			} else {
				var isLargeUnitT = unitIndex >= 0 && unitIndex < module.units.length && module.units[unitIndex] != null && module.units[unitIndex].abc.functions.length > 256;
				if (!activeCls.jitCompiled && (!isLargeUnitT && (host == null || !activeCls.isSubtypeOf("flash.display.DisplayObject") || body.mixedHeat >= 8)
					|| (isLargeUnitT && !activeCls.hasFrameMethods && !activeReceiver.isStaticContainer && ++body.mixedHeat >= 16))) {
					#if hl
					if (!activeReceiver.isStaticContainer) activeReceiver.ensureJitHeader();
					#end
					SwfAbcToHlJit.compileClass(module, activeCls);
				}
				var bundle = activeReceiver.isStaticContainer ? activeCls.auxJitModule : activeCls.jitModule;
				var jid = bundle != null ? bundle.getJitSlot(body.globalBodyId) : -1;
				if (jid < 0 && !activeReceiver.isStaticContainer && activeCls.auxJitModule != null) {
					bundle = activeCls.auxJitModule;
					jid = bundle.getJitSlot(body.globalBodyId);
				}
				if (jid >= 0 && bundle.methods[jid].isStaticEntry != activeReceiver.isStaticContainer)
					jid = -1;
				if (jid >= 0) {
					var rm = bundle.methods[jid];
					var pCount = rm.paramKinds.length;
					#if hl
					if (rm.canBindObjectHost && bundle.isSljitNative && nargs == pCount && host == null)
						objectHostSlot = jid;
					// Zero-Copy, Zero-setjmp Direct SLJIT Fast-Path (handles scalar + JObj + cross-object ROP_CALL_OBJ!)
					if (bundle.isSljitNative && bundle.sljitHandle != null && !activeReceiver.isStaticContainer && nargs == pCount && jitCallDepth == 0
						&& !rm.hasVecOps && !rm.hasHostOps && !rm.usesDomainMemory && !bundle.usesDomainMemory
						&& (!rm.hasInlinedLeaf || depthIdx < DEPTH_LIMIT - 1)) {
						if (activeReceiver.slotTags.length <= activeCls.maxSlotId)
							@:privateAccess activeReceiver.ensureSlotCapacity(activeCls.maxSlotId);
						var thisHdr = activeReceiver.jitHdr != null ? activeReceiver.jitHdr : activeReceiver.ensureJitHeader();
						var startGas = remaining;
						jitVmState.setI32(0, startGas);
						jitVmState.setI32(4, depthIdx);
						jitVmState.setI32(8, 0);
						jitVmState.setI32(32, 0);
						var fastTag = SwfSljitNative.rawInvokeBundleObj(
							bundle.sljitHandle, jid, activeReceiver, thisHdr, jitVmState,
							vTagsBytes, vNumsBytes, vObjsNative, argBase, jitRetObjBox,
							jitVmState, jitVmState, jitVmState, null
						);
						if (fastTag >= 0) {
							rm.entries++;
							var endGas = jitVmState.getI32(0);
							if (startGas > endGas)
								totalInstructionsExecuted += (startGas - endGas);
							remaining = endGas;
							if (bundle.writesAnySlot[jid]) {
								activeReceiver.dirtyGen = ++dirtyCounter;
								if (host != null && rm.writtenSlotIds.length > 0)
									SwfJitHost.syncSlots(this, activeReceiver, activeCls, rm.writtenSlotIds);
							}
							if (jitVmState.getI32(32) != 0) {
								refMutatedSinceGc = true;
								++dirtyCounter;
							}
							var fastTrap = jitVmState.getI32(8);
							if (fastTrap != 0)
								raiseJitTrap(fastTrap, depthIdx);
							retTag = fastTag;
							if (fastTag == SwfAvm2Value.TAG_OBJ) {
								retNum = 0.0;
								retObj = jitRetObjBox[0];
								jitRetObjBox[0] = null;
							} else {
								retNum = jitVmState.getF64(16);
								retObj = null;
							}
							if (previous == null && allocsSinceGc >= 512)
								collectGarbage();
							return;
						}
					}
					#end
					if (!rm.usesObjRegs && nargs >= body.optStartParam && nargs <= pCount && (!rm.hasInlinedLeaf || depthIdx < DEPTH_LIMIT - 1)) {
						var jitArgBase = previous == null ? (argBase + nargs) : previous.sp;
						if (jitArgBase < argBase + nargs)
							jitArgBase = argBase + nargs;
						ensureArenaCapacity(jitArgBase + pCount + 8);
						var pCodes = body.paramTypeCodes;
						var pKinds = rm.paramKinds;
						for (i in 0...pCount) {
							var dst = jitArgBase + i;
							var pk = pKinds[i];
							if (pk == JitValKind.JVecInt || pk == JitValKind.JVecFloat || pk == JitValKind.JArrayInt) {
								if (i < nargs) {
									var srcV = argBase + i;
									var stV = vTags[srcV];
									if (stV == SwfAvm2Value.TAG_NULL || stV == SwfAvm2Value.TAG_UNDEFINED) {
										vObjs[dst] = null;
									} else if (pk == JitValKind.JArrayInt) {
										vObjs[dst] = stV == SwfAvm2Value.TAG_OBJ ? vObjs[srcV] : coerceToTypeName(boxAt(srcV), body.paramTypeNames[i]);
									} else if (stV == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[srcV], SwfAvm2Vector)
										&& (cast vObjs[srcV] : SwfAvm2Vector).isIntVec == (pk == JitValKind.JVecInt)
										&& (pk == JitValKind.JVecInt || (cast vObjs[srcV] : SwfAvm2Vector).isFloatVec)) {
										vObjs[dst] = vObjs[srcV];
									} else {
										vObjs[dst] = coerceToTypeName(boxAt(srcV), body.paramTypeNames[i]);
									}
								} else {
									vObjs[dst] = null;
								}
								continue;
							}
							var tc = pCodes[i];
							if (i < nargs) {
								var src = argBase + i;
								var st = vTags[src];
								switch (tc) {
									case SwfAvm2Value.TYPE_INT:
										vNums[dst] = st == SwfAvm2Value.TAG_INT ? vNums[src] : (intAt(src) : Float);
									case SwfAvm2Value.TYPE_UINT:
										vNums[dst] = (st == SwfAvm2Value.TAG_INT && vNums[src] >= 0.0) ? vNums[src] : SwfAvm2Builtins.toUInt(boxAt(src));
									case SwfAvm2Value.TYPE_BOOL:
										vNums[dst] = (st == SwfAvm2Value.TAG_BOOL ? (vNums[src] != 0.0) : boolAt(src)) ? 1.0 : 0.0;
									default:
										vNums[dst] = (st == SwfAvm2Value.TAG_FLOAT || st == SwfAvm2Value.TAG_INT) ? vNums[src] : numAt(src);
								}
							} else {
								var oi = i - body.optStartParam;
								var ot = body.optTags[oi];
								var on = body.optNums[oi];
								var oo = body.optObjs[oi];
								switch (tc) {
									case SwfAvm2Value.TYPE_INT:
										vNums[dst] = ot == SwfAvm2Value.TAG_INT ? on : (toInt32(boxFromValues(ot, on, oo)) : Float);
									case SwfAvm2Value.TYPE_UINT:
										vNums[dst] = (ot == SwfAvm2Value.TAG_INT && on >= 0.0) ? on : SwfAvm2Builtins.toUInt(boxFromValues(ot, on, oo));
									case SwfAvm2Value.TYPE_BOOL:
										vNums[dst] = (ot == SwfAvm2Value.TAG_BOOL ? (on != 0.0) : truthy(boxFromValues(ot, on, oo))) ? 1.0 : 0.0;
									default:
										vNums[dst] = (ot == SwfAvm2Value.TAG_FLOAT || ot == SwfAvm2Value.TAG_INT) ? on : toNumber(boxFromValues(ot, on, oo));
								}
							}
						}
						if (SwfJitHost.tryRun(this, activeReceiver, activeCls, bundle, jid, jitArgBase, depthIdx)) {
							rm.entries++;
							if (previous == null && allocsSinceGc >= 512)
								collectGarbage();
							return;
						}
					}
				}
			}
		}

		#if hl
		var dispatchCls = boundSuper != null ? boundSuper : activeCls;
		var probedMixedMod:Null<swf.avm2.jit.SwfMixedJit> = null;
		var probedMixedSlot:Int = -2;
		var skipMixedFallback:Bool = body.mixedHeat == -0x3FFFFFFF && dispatchCls != null && dispatchCls.mixedJitModule == null && body.lazyWholePlan == null;
		var isCinitEntry = activeReceiver.isStaticContainer && dispatchCls != null
			&& dispatchCls.cinitMethodIndex == methodIndex && dispatchCls.unitIndex == unitIndex;
		if (!skipMixedFallback && jitEnabled && SwfAbcToHlJit.enableMixedJit && swf.avm2.jit.SwfMixedJit.enableRegions
			&& !isCinitEntry && objectHostSlot < 0
			&& (outerScopes == null || outerScopes.length == 0)) {
			var wPlan:Null<swf.avm2.jit.SwfMixedJit.MixedPlan> = null;
			var isLargeUnitM = (unitIndex >= 0 && unitIndex < module.units.length && module.units[unitIndex] != null && module.units[unitIndex].abc.functions.length > 256) || frameScriptQueue != null;
			if (dispatchCls != null) {
				if (!dispatchCls.mixedCompiled && !dispatchCls.hasFrameMethods && !isLargeUnitM) {
					if ((host == null && ((activeReceiver.clip == null && dispatchCls.totalTraitMethodCount() <= 64) || dispatchCls.totalTraitMethodCount() <= 16))
						|| (host != null && dispatchCls.totalTraitMethodCount() <= 4 && ++body.mixedHeat >= 2))
						SwfAbcToHlJit.compileClassMixed(module, dispatchCls);
				}
				var mMod = dispatchCls.mixedJitModule;
				if (mMod != null) {
					var mIdxSlot = mMod.bundle.getJitSlot(body.globalBodyId);
					if (dispatchCls == activeCls) {
						probedMixedMod = mMod;
						probedMixedSlot = mIdxSlot;
					}
					if (mIdxSlot >= 0) {
						var cand = mMod.plans[mIdxSlot];
						if (cand.isStatic == activeReceiver.isStaticContainer) wPlan = cand;
					}
				}
				if (wPlan == null) {
					if (body.lazyWholePlan != null) {
						var lp:swf.avm2.jit.SwfMixedJit.MixedPlan = cast body.lazyWholePlan;
						if (lp.isStatic == activeReceiver.isStaticContainer && lp.wholeCompiled != null && lp.wholeCompiled.cls == dispatchCls)
							wPlan = lp;
					} else if (body.mixedHeat >= 0 && ++body.mixedHeat >= (!isLargeUnitM ? 2 : 8)) {
						var isIinit = !activeReceiver.isStaticContainer
							&& dispatchCls.iinitMethodIndex == methodIndex && dispatchCls.unitIndex == unitIndex;
						if ((host != null || activeReceiver.clip != null) && (isLargeUnitM || dispatchCls.hasFrameMethods)
							&& !swf.avm2.jit.SwfMixedJit.isProfitableLazyClipEntry(body, isIinit)) {
							body.mixedHeat = -0x3FFFFFFF;
							skipMixedFallback = dispatchCls.mixedJitModule == null;
						} else {
							wPlan = swf.avm2.jit.SwfMixedJit.getOrCompileLazyWhole(module, dispatchCls, body, activeReceiver.isStaticContainer, isIinit);
						}
					}
				}
			} else if (unitIndex >= 0 && unitIndex < module.units.length) {
				var uEnt = module.units[unitIndex];
				if (uEnt != null) {
					if (!uEnt.unitMixedCompiled && ((!isLargeUnitM && host == null) || (body.mixedHeat >= 0 && ++body.mixedHeat >= 8)))
						SwfAbcToHlJit.compileUnit(module, unitIndex);
					if (uEnt.unitMixedJit != null) {
						var uIdxSlot = uEnt.unitMixedJit.bundle.getJitSlot(body.globalBodyId);
						if (uIdxSlot >= 0) wPlan = uEnt.unitMixedJit.plans[uIdxSlot];
					}
				}
			}
			if (wPlan != null && wPlan.wholeCompiled != null) {
				if (swf.avm2.jit.SwfWholeJit.tryInvokeDirect(this, activeReceiver, wPlan, argBase, nargs, depthIdx)) {
					if (previous == null && allocsSinceGc >= 512)
						collectGarbage();
					return;
				}
			}
		}
		if (jitEnabled && body.activationJitState >= 0 && (outerScopes == null || outerScopes.length == 0)
			&& (boundSuper == null || boundSuper == activeCls) && jitCallDepth == 0
			&& swf.avm2.jit.SwfActivationJit.tryInvokeArena(this, activeReceiver, unitIndex, methodIndex, body, argBase, nargs)) {
			if (previous == null && allocsSinceGc >= 512)
				collectGarbage();
			return;
		}
		#end

		var regBase = previous == null ? (argBase + nargs) : previous.sp;
		if (regBase < argBase + nargs)
			regBase = argBase + nargs;
		var extraSigReg = (body.needsRest || body.needsArguments) ? 1 : 0;
		var minFormalRegs = body.paramCount + 1 + extraSigReg;
		var minCallRegs = (nargs + 1) > minFormalRegs ? (nargs + 1) : minFormalRegs;
		var regCount = body.numRegs > minCallRegs ? body.numRegs : minCallRegs;
		var stackBase = regBase + regCount;
		ensureArenaCapacity(stackBase + body.maxStack + 64);

		// Register 0 = receiver
		vTags[regBase] = SwfAvm2Value.TAG_OBJ;
		vNums[regBase] = 0.0;
		vObjs[regBase] = activeReceiver;

		var fastBound = false;
		if (!body.hasComplexSig && nargs >= body.paramCount) {
			for (i in 0...nargs) {
				var src = argBase + i;
				var dst = regBase + 1 + i;
				vTags[dst] = vTags[src];
				vNums[dst] = vNums[src];
				vObjs[dst] = vObjs[src];
			}
			fastBound = true;
		} else if (nargs == body.paramCount && !body.needsRest && !body.needsArguments) {
			if (!body.paramClassesResolved) {
				body.paramClassesResolved = true;
				body.paramTargetClasses.resize(nargs);
				for (pi in 0...nargs)
					body.paramTargetClasses[pi] = body.paramTypeCodes[pi] == SwfAvm2Value.TYPE_CUSTOM ? module.classesByName.get(body.paramTypeNames[pi]) : null;
			}
			var pCodesF = body.paramTypeCodes;
			var pClassesF = body.paramTargetClasses;
			var allOk = true;
			for (i in 0...nargs) {
				var src = argBase + i;
				var dst = regBase + 1 + i;
				var st = vTags[src];
				var tc = pCodesF[i];
				if (tc == SwfAvm2Value.TYPE_ANY || (tc == SwfAvm2Value.TYPE_OBJECT && st != SwfAvm2Value.TAG_UNDEFINED)
					|| (tc == SwfAvm2Value.TYPE_INT && st == SwfAvm2Value.TAG_INT)
					|| (tc == SwfAvm2Value.TYPE_NUMBER && st == SwfAvm2Value.TAG_FLOAT)
					|| (tc == SwfAvm2Value.TYPE_BOOL && st == SwfAvm2Value.TAG_BOOL)) {
					vTags[dst] = st; vNums[dst] = vNums[src]; vObjs[dst] = vObjs[src];
				} else if (st == SwfAvm2Value.TAG_NULL && tc >= SwfAvm2Value.TYPE_STRING) {
					vTags[dst] = SwfAvm2Value.TAG_NULL; vNums[dst] = 0.0; vObjs[dst] = null;
				} else if (tc == SwfAvm2Value.TYPE_STRING && st == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[src], String)) {
					vTags[dst] = SwfAvm2Value.TAG_OBJ; vNums[dst] = 0.0; vObjs[dst] = vObjs[src];
				} else if (tc == SwfAvm2Value.TYPE_CUSTOM && st == SwfAvm2Value.TAG_OBJ) {
					var expC = pClassesF[i];
					var rawArg:Dynamic = vObjs[src];
					if (expC != null && Std.isOfType(rawArg, SwfAvm2Object) && ((cast rawArg : SwfAvm2Object).classInfo == expC
						|| ((cast rawArg : SwfAvm2Object).classInfo != null && (cast rawArg : SwfAvm2Object).classInfo.isSubtypeOfClass(expC)))) {
						vTags[dst] = SwfAvm2Value.TAG_OBJ; vNums[dst] = 0.0; vObjs[dst] = rawArg;
					} else {
						allOk = false;
						break;
					}
				} else {
					allOk = false;
					break;
				}
			}
			if (allOk)
				fastBound = true;
		}
		if (fastBound) {
			for (r in (1 + nargs)...regCount) {
				var dst = regBase + r;
				vTags[dst] = SwfAvm2Value.TAG_UNDEFINED;
				vNums[dst] = 0.0;
				vObjs[dst] = null;
			}
		} else {
			SwfAvm2Arguments.bind(this, body, argBase, nargs, regBase, regCount);
		}

		var savedScopeTop = scopeTop;
		var frame = framePool[depthIdx];
		frame.reset(activeReceiver, previous, unitIndex, methodIndex, regBase, regCount, stackBase, savedScopeTop, outerScopes, activeSuper);
		current = frame;

		#if hl
		var mixed:Null<swf.avm2.jit.SwfMixedJit> = null;
		if (!skipMixedFallback && jitEnabled && SwfAbcToHlJit.enableMixedJit && activeCls != null
			&& (boundSuper == null || boundSuper == activeCls) && frame.outerScopes.length == 0) {
			if (!activeCls.mixedCompiled && body.mixedHeat >= 0) {
				var isLargeUnitF = (unitIndex >= 0 && unitIndex < module.units.length && module.units[unitIndex] != null && module.units[unitIndex].abc.functions.length > 256) || frameScriptQueue != null;
				if (!isLargeUnitF && activeReceiver.clip == null && host == null) {
					SwfAbcToHlJit.compileClassMixed(module, activeCls);
					probedMixedSlot = -2;
				} else if (!isLargeUnitF && !activeCls.hasFrameMethods && activeCls.totalTraitMethodCount() <= 64 && ++body.mixedHeat >= 16) {
					SwfAbcToHlJit.compileClassMixed(module, activeCls);
					probedMixedSlot = -2;
				}
			}
			mixed = activeCls.mixedJitModule;
		}
		var mixedSlot = mixed == null ? -1 : (mixed == probedMixedMod && probedMixedSlot != -2 ? probedMixedSlot : mixed.bundle.getJitSlot(body.globalBodyId));
		if (mixedSlot >= 0) {
			var mPlan = mixed.plans[mixedSlot];
			if (mPlan.isStatic != activeReceiver.isStaticContainer) {
				mixedSlot = -1;
			} else if ((activeReceiver.clip != null && mPlan.regionOps * 3 < body.opCount)
				|| (host != null && mPlan.regionOps == 0)) {
				mixedSparseClipSkips++;
				mixedSlot = -1;
			}
		}
		if (mixedSlot < 0 && jitEnabled && SwfAbcToHlJit.enableMixedJit
			&& (activeCls == null || frame.outerScopes.length > 0)
			&& (boundSuper == null || boundSuper == activeCls)
			&& !activeReceiver.isStaticContainer && unitIndex >= 0 && unitIndex < module.units.length) {
			var uEntry = module.units[unitIndex];
			if (uEntry != null) {
				var isLargeUnitU = uEntry.abc.functions.length > 256 || frameScriptQueue != null;
				if (!uEntry.unitMixedCompiled && !isLargeUnitU
					&& ((activeReceiver.clip == null && host == null) || ++body.mixedHeat >= 16))
					SwfAbcToHlJit.compileUnit(module, unitIndex);
				if (uEntry.unitMixedJit != null) {
					var uSlot = uEntry.unitMixedJit.bundle.getJitSlot(body.globalBodyId);
					if (uSlot >= 0) {
						var uPlan = uEntry.unitMixedJit.plans[uSlot];
						if ((activeReceiver.clip != null && uPlan.regionOps * 3 < body.opCount)
							|| (host != null && uPlan.regionOps == 0)) {
							mixedSparseClipSkips++;
						} else {
							mixed = uEntry.unitMixedJit;
							mixedSlot = uSlot;
						}
					}
				}
			}
		}
		#end
		if (isDirectVmCall && previous != null) {
			#if hl
			if (objectHostSlot >= 0)
				SwfJitHost.runBound(this, activeReceiver, activeCls, objectHostSlot, body, depthIdx);
			else if (mixedSlot >= 0)
				mixed.run(this, mixedSlot);
			else
			#end
			executeTape(frame, body, true);
		} else {
			try {
				#if hl
				if (objectHostSlot >= 0)
					SwfJitHost.runBound(this, activeReceiver, activeCls, objectHostSlot, body, depthIdx);
				else if (mixedSlot >= 0)
					mixed.run(this, mixedSlot);
				else
				#end
				executeTape(frame, body, false);
			} catch (error:Dynamic) {
				var topDepth = current != null ? current.depth : frame.depth;
				unwindFramesTo(previous, savedScopeTop, error);
				if (Std.isOfType(error, Avm2VmTrap)) {
					if (previous != null)
						throw error;
					throw '${location(frame)} ${(cast error : Avm2VmTrap).message}';
				}
				if (Std.isOfType(error, Avm2ThrownBox))
					throw error;
				if (topDepth > 4 && topDepth < DEPTH_LIMIT)
					throw error;
				throw '${location(frame)} $error';
			}
		}

		for (si in savedScopeTop...scopeTop) {
			sVals[si] = null;
			sWith[si] = 0;
		}
		scopeTop = savedScopeTop;
		current = previous;
		if (previous == null && allocsSinceGc >= 512)
			collectGarbage();
	}


	function getJitHostCallback():(Int, Int, Float, Float) -> Float {
		if (jitBoundHostFn == null)
			jitBoundHostFn = SwfJitHost.callback.bind(this);
		return jitBoundHostFn;
	}

	var jitCallDepth:Int = 0;
	var jitActiveMethodId:Int = -1;
	var jitLastSyncedGas:Int = 0;
	var jitActiveGasRef:Null<Array<Int>> = null;
	var jitActiveVec0:Null<SwfAvm2Vector> = null;
	var jitActiveVec1:Null<SwfAvm2Vector> = null;
	#if hl
	var jitActiveVmState:Null<HlBytes> = null;
	var wholeActiveDepth:Int = 0;
	var wholeVmStates:Null<Array<HlBytes>> = null;
	var wholeShadowMetas:Null<Array<HlBytes>> = null;
	var wholeGcObjsByDepth:Null<Array<Null<NativeArray<Dynamic>>>> = null;
	var wholeActiveGroups:Null<Array<Null<Array<swf.avm2.jit.SwfWholeJit.WholeMethodCompiled>>>> = null;
	var wholeEntryFrames:Null<Array<Null<ArenaFrame>>> = null;
	var wholeEntryArgEnds:Null<Array<Int>> = null;
	var wholeLastSyncedGas:Null<Array<Int>> = null;
	var wholePendingErrors:Null<Array<Dynamic>> = null;
	var wholeBoundSlowFn:Null<(Int, Int, Int, Int) -> Int> = null;

	inline function ensureWholeBuffers():Void {
		if (wholeGcObjsByDepth == null)
			initWholeBuffers();
	}

	public static inline var MAX_WHOLE_DEPTH:Int = 16;
	// Mirror the root buffer layout in avm2_whole_prims.h (WholeJIT ABI 3).
	public static inline var WHOLE_ROOT_SLOTS:Int = 8192;
	public static inline var WHOLE_ROOT_STRIDE:Int = WHOLE_ROOT_SLOTS * 2;
	public static inline var WHOLE_SIO_STRIDE:Int = 256;
	public static inline var WHOLE_DEPTH_OBJ_CAP:Int = WHOLE_SIO_STRIDE + WHOLE_ROOT_STRIDE;

	inline function ensureWholeDepthObjs(wDepth:Int):NativeArray<Dynamic> {
		if (wholeGcObjsByDepth == null)
			initWholeBuffers();
		var arr = wholeGcObjsByDepth[wDepth];
		if (arr == null) {
			arr = new NativeArray<Dynamic>(WHOLE_DEPTH_OBJ_CAP);
			wholeGcObjsByDepth[wDepth] = arr;
			var st = new HlBytes(512);
			st.fill(0, 512, 0);
			st.setI32(36, wDepth);
			st.setI32(108, wDepth);
			st.setI32(96, runtimeUid);
			wholeVmStates[wDepth] = st;
			wholeShadowMetas[wDepth] = new HlBytes(72 * 12);
		}
		return arr;
	}

	function initWholeBuffers():Void {
		wholeVmStates = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		wholeShadowMetas = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		wholeGcObjsByDepth = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		wholeActiveGroups = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		wholeEntryFrames = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		wholeEntryArgEnds = [for (_ in 0...MAX_WHOLE_DEPTH) 0];
		wholeLastSyncedGas = [for (_ in 0...MAX_WHOLE_DEPTH) 0];
		wholePendingErrors = [for (_ in 0...MAX_WHOLE_DEPTH) null];
		if (wholeBoundSlowFn == null)
			wholeBoundSlowFn = swf.avm2.jit.SwfWholeJit.slowCallback.bind(this);
	}

	function getWholeSlowCallback():(Int, Int, Int, Int) -> Int {
		if (wholeBoundSlowFn == null)
			wholeBoundSlowFn = swf.avm2.jit.SwfWholeJit.slowCallback.bind(this);
		return wholeBoundSlowFn;
	}
	#end

	inline function throwAt(index:Int):Void {
		throw new Avm2ThrownBox(boxAt(index), true);
	}

	function raiseJitTrap(trapCode:Int, depthIdx:Int):Void {
		switch (trapCode) {
			case 1:
				if (depthIdx > 0) throw new Avm2VmTrap("instruction limit exceeded");
				throw "instruction limit exceeded";
			case 2:
				if (depthIdx > 0) throw new Avm2VmTrap("call depth limit exceeded");
				throw "call depth limit exceeded";
			case 3:
				throwAvmError("RangeError", "Domain memory access out of bounds", 1506);
			case 4:
				throwAvmError("TypeError", "Cannot access a property or method of a null object reference.", 1009);
			case 5:
				throwAvmError("RangeError", "The Vector index is out of range.", 1125);
			case 6:
				var err = jitPendingError;
				jitPendingError = null;
				if (err != null) throw err;
			default:
		}
	}

	/** Instantiate a class by qualified or local AS3 name directly from the loaded SWF/ABC module. */
	public function instantiateByName(className:String, ?args:Array<Dynamic>):Null<SwfAvm2Object> {
		var cls = module != null ? module.classesByName.get(className) : null;
		if (cls == null)
			return null;
		return instantiateClassInfo(cls, args != null ? args : []);
	}

	/** Zero-boxing host-to-VM scalar call helpers (avoid Array<Dynamic> allocation on hot host loops). */
	public function callMethodInt0(peer:SwfAvm2Object, methodIndex:Int):Int {
		var unitIdx = peer.classInfo != null ? peer.classInfo.unitIndex : 0;
		var argStart = current == null ? 0 : current.sp;
		executeArenaMethod(peer, unitIdx, methodIndex, argStart, 0);
		return SwfAvm2Builtins.floatToInt32Fast(retNum);
	}

	public function callMethodInt1(peer:SwfAvm2Object, methodIndex:Int, a0:Int):Int {
		var unitIdx = peer.classInfo != null ? peer.classInfo.unitIndex : 0;
		var argStart = current == null ? 0 : current.sp;
		ensureArenaCapacity(argStart + 8);
		vTags[argStart] = SwfAvm2Value.TAG_INT;
		vNums[argStart] = (a0 : Float);
		executeArenaMethod(peer, unitIdx, methodIndex, argStart, 1);
		return SwfAvm2Builtins.floatToInt32Fast(retNum);
	}

	public function callMethodFloat1(peer:SwfAvm2Object, methodIndex:Int, a0:Float):Float {
		var unitIdx = peer.classInfo != null ? peer.classInfo.unitIndex : 0;
		var argStart = current == null ? 0 : current.sp;
		ensureArenaCapacity(argStart + 8);
		vTags[argStart] = SwfAvm2Value.TAG_FLOAT;
		vNums[argStart] = a0;
		executeArenaMethod(peer, unitIdx, methodIndex, argStart, 1);
		return retNum;
	}

	inline function icTableFor(body:Avm2DecodedBody):BodyIcTable {
		var gid = body.globalBodyId;
		var tbl = gid < icTableList.length ? icTableList[gid] : null;
		if (tbl == null) {
			if (gid >= icTableList.length)
				icTableList.resize(gid + 1);
			tbl = new BodyIcTable(body.icCount);
			icTableList[gid] = tbl;
		}
		return tbl;
	}

	inline function writeBoxedAt(idx:Int, v:Dynamic):Void {
		if (v == null) {
			vTags[idx] = SwfAvm2Value.TAG_NULL;
			vNums[idx] = 0.0;
			vObjs[idx] = null;
		} else if (Std.isOfType(v, Int)) {
			vTags[idx] = SwfAvm2Value.TAG_INT;
			vNums[idx] = ((cast v : Int) : Float);
			vObjs[idx] = null;
		} else if (Std.isOfType(v, Float)) {
			vTags[idx] = SwfAvm2Value.TAG_FLOAT;
			vNums[idx] = (cast v : Float);
			vObjs[idx] = null;
		} else if (Std.isOfType(v, Bool)) {
			vTags[idx] = SwfAvm2Value.TAG_BOOL;
			vNums[idx] = (cast v : Bool) ? 1.0 : 0.0;
			vObjs[idx] = null;
		} else if (SwfAvm2Undefined.is(v)) {
			vTags[idx] = SwfAvm2Value.TAG_UNDEFINED;
			vNums[idx] = 0.0;
			vObjs[idx] = null;
		} else {
			vTags[idx] = SwfAvm2Value.TAG_OBJ;
			vNums[idx] = 0.0;
			vObjs[idx] = v;
		}
	}

	inline function setRetFromBoxed(v:Dynamic):Void {
		if (SwfAvm2Undefined.is(v)) {
			retTag = SwfAvm2Value.TAG_UNDEFINED;
			retNum = 0.0;
			retObj = null;
		} else if (v == null) {
			retTag = SwfAvm2Value.TAG_NULL;
			retNum = 0.0;
			retObj = null;
		} else if (Std.isOfType(v, Bool)) {
			retTag = SwfAvm2Value.TAG_BOOL;
			retNum = (cast v : Bool) ? 1.0 : 0.0;
			retObj = null;
		} else if (Std.isOfType(v, Int)) {
			retTag = SwfAvm2Value.TAG_INT;
			retNum = ((cast v : Int) : Float);
			retObj = null;
		} else if (Std.isOfType(v, Float)) {
			retTag = SwfAvm2Value.TAG_FLOAT;
			retNum = (cast v : Float);
			retObj = null;
		} else {
			retTag = SwfAvm2Value.TAG_OBJ;
			retNum = 0.0;
			retObj = v;
		}
	}

	static function boxFromValues(tag:Int, num:Float, obj:Dynamic):Dynamic {
		return switch (tag) {
			case SwfAvm2Value.TAG_UNDEFINED, SwfAvm2Value.TAG_UNSET: (SwfAvm2Undefined.VALUE : Dynamic);
			case SwfAvm2Value.TAG_NULL: (null : Dynamic);
			case SwfAvm2Value.TAG_BOOL: ((num != 0.0) : Dynamic);
			case SwfAvm2Value.TAG_INT: (Std.int(num) : Dynamic);
			case SwfAvm2Value.TAG_FLOAT: (num : Dynamic);
			default: obj;
		};
	}

	inline function boxAt(idx:Int):Dynamic
		return boxFromValues(vTags[idx], vNums[idx], vObjs[idx]);

	inline function isGlobalVal(v:Dynamic):Bool
		return Std.isOfType(v, SwfAvm2Object) && (cast v : SwfAvm2Object) == global;

	inline function numAt(idx:Int):Float {
		var t = vTags[idx];
		if (t == SwfAvm2Value.TAG_INT || t == SwfAvm2Value.TAG_FLOAT || t == SwfAvm2Value.TAG_BOOL)
			return vNums[idx];
		if (t == SwfAvm2Value.TAG_NULL)
			return 0.0;
		if (t == SwfAvm2Value.TAG_UNDEFINED || t == SwfAvm2Value.TAG_UNSET)
			return Math.NaN;
		return SwfAvm2Builtins.toNumber(vObjs[idx]);
	}

	inline function intAt(idx:Int):Int {
		var t = vTags[idx];
		if (t == SwfAvm2Value.TAG_INT || t == SwfAvm2Value.TAG_BOOL)
			return Std.int(vNums[idx]);
		if (t == SwfAvm2Value.TAG_NULL || t == SwfAvm2Value.TAG_UNDEFINED || t == SwfAvm2Value.TAG_UNSET)
			return 0;
		if (t == SwfAvm2Value.TAG_FLOAT)
			return floatToInt32Fast(vNums[idx]);
		return SwfAvm2Builtins.toInt32(vObjs[idx]);
	}

	inline function boolAt(idx:Int):Bool {
		var t = vTags[idx];
		if (t == SwfAvm2Value.TAG_BOOL || t == SwfAvm2Value.TAG_INT)
			return vNums[idx] != 0.0;
		if (t == SwfAvm2Value.TAG_FLOAT) {
			var f = vNums[idx];
			return f != 0.0 && !Math.isNaN(f);
		}
		if (t == SwfAvm2Value.TAG_NULL || t == SwfAvm2Value.TAG_UNDEFINED || t == SwfAvm2Value.TAG_UNSET)
			return false;
		return SwfAvm2Builtins.truthy(vObjs[idx]);
	}

	inline function stringAt(idx:Int):String {
		var t = vTags[idx];
		if (t == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[idx], String))
			return cast vObjs[idx];
		if (t == SwfAvm2Value.TAG_INT)
			return Std.string(Std.int(vNums[idx]));
		if (t == SwfAvm2Value.TAG_FLOAT)
			return Std.string(vNums[idx]);
		if (t == SwfAvm2Value.TAG_BOOL)
			return vNums[idx] != 0.0 ? "true" : "false";
		if (t == SwfAvm2Value.TAG_NULL)
			return "null";
		if (t == SwfAvm2Value.TAG_UNDEFINED || t == SwfAvm2Value.TAG_UNSET)
			return "undefined";
		return SwfAvm2Builtins.toString(vObjs[idx]);
	}

	static var _noInlineShiftFence:Bool = false;

	static function safeShl32(a:Int, b:Int):Int {
		if (_noInlineShiftFence) return 0;
		return a << (b & 31);
	}

	static function safeShr32(a:Int, b:Int):Int {
		if (_noInlineShiftFence) return 0;
		return a >> (b & 31);
	}

	static function safeUshr32(a:Int, b:Int):Int {
		if (_noInlineShiftFence) return 0;
		return a >>> (b & 31);
	}

	static inline function floatToInt32Fast(n:Float):Int {
		return SwfAvm2Builtins.floatToInt32Fast(n);
	}

	/**
	 * Zero-Boxing Flat Tape Interpreter Loop.
	 * All scalar operations stay strictly inside `vTags` (`int*`) and `vNums` (`double*`).
	 */
	inline function executeTape(frame:ArenaFrame, body:Avm2DecodedBody, allowNoTry:Bool = false):Void {
		if (allowNoTry && body.handlers.length == 0) {
			if (frame.outerScopes.length > 0 && body.opCount <= 32)
				SwfAvm2ClosureTape.execute(this, frame, body);
			else
				executeTapeCore(frame, body, 0, frame.stackBase);
		} else {
			executeTapeWithTrap(frame, body);
		}
	}

	inline function canFastBindShortClosure(body:Avm2DecodedBody, argBase:Int, nargs:Int):Bool {
		if (body == null || body.opCount > 32 || nargs != body.paramCount || body.handlers.length != 0
			|| body.needsRest || body.needsArguments)
			return false;
		if (body.isAllAnyOrObjSig) {
			var okObj = true;
			if (body.hasComplexSig) {
				for (i in 0...nargs)
					if (body.paramTypeCodes[i] == SwfAvm2Value.TYPE_OBJECT && vTags[argBase + i] == SwfAvm2Value.TAG_UNDEFINED) {
						okObj = false;
						break;
					}
			}
			return okObj;
		}
		var pCodes = body.paramTypeCodes;
		var ok = true;
		for (i in 0...nargs) {
			var tc = pCodes[i];
			var st = vTags[argBase + i];
			var match = switch (tc) {
				case SwfAvm2Value.TYPE_ANY: true;
				case SwfAvm2Value.TYPE_OBJECT: st != SwfAvm2Value.TAG_UNDEFINED;
				case SwfAvm2Value.TYPE_INT: st == SwfAvm2Value.TAG_INT;
				case SwfAvm2Value.TYPE_NUMBER: st == SwfAvm2Value.TAG_FLOAT;
				case SwfAvm2Value.TYPE_BOOL: st == SwfAvm2Value.TAG_BOOL;
				default: false;
			};
			if (!match) {
				ok = false;
				break;
			}
		}
		return ok;
	}

	function callShortClosureDirect(activeReceiver:SwfAvm2Object, fn:SwfAvm2Function, body:Avm2DecodedBody, argBase:Int, nargs:Int):Void {
		#if hl
		if (swf.avm2.jit.SwfClosureJit.tryInvokeArena(this, fn, body, argBase, nargs, -1))
			return;
		#end
		var previous = current;
		var depthIdx = previous.depth;
		if (depthIdx >= DEPTH_LIMIT)
			throw new Avm2VmTrap("call depth limit exceeded");
		var regBase = previous.sp;
		if (regBase < argBase + nargs)
			regBase = argBase + nargs;
		var regCount = body.numRegs > (nargs + 1) ? body.numRegs : (nargs + 1);
		var stackBase = regBase + regCount;
		if (stackBase + body.maxStack + 16 >= arenaCap)
			ensureArenaCapacity(stackBase + body.maxStack + 64);
		var vTags = this.vTags;
		var vNums = this.vNums;
		var vObjs = this.vObjs;
		vTags[regBase] = SwfAvm2Value.TAG_OBJ;
		vNums[regBase] = 0.0;
		vObjs[regBase] = activeReceiver;
		if (nargs == 2) {
			vTags[regBase + 1] = vTags[argBase]; vNums[regBase + 1] = vNums[argBase]; vObjs[regBase + 1] = vObjs[argBase];
			vTags[regBase + 2] = vTags[argBase + 1]; vNums[regBase + 2] = vNums[argBase + 1]; vObjs[regBase + 2] = vObjs[argBase + 1];
		} else if (nargs == 1) {
			vTags[regBase + 1] = vTags[argBase]; vNums[regBase + 1] = vNums[argBase]; vObjs[regBase + 1] = vObjs[argBase];
		} else {
			for (i in 0...nargs) {
				var src = argBase + i;
				var dst = regBase + 1 + i;
				vTags[dst] = vTags[src]; vNums[dst] = vNums[src]; vObjs[dst] = vObjs[src];
			}
		}
		for (r in (1 + nargs)...regCount) {
			var dst = regBase + r;
			vTags[dst] = SwfAvm2Value.TAG_UNDEFINED;
			vNums[dst] = 0.0;
			vObjs[dst] = null;
		}
		var savedScopeTop = scopeTop;
		var frame = framePool[depthIdx];
		frame.reset(activeReceiver, previous, fn.unitIndex, fn.methodIndex, regBase, regCount, stackBase, savedScopeTop, fn.capturedScopes, activeReceiver.classInfo);
		current = frame;
		SwfAvm2ClosureTape.execute(this, frame, body);
		if (scopeTop > savedScopeTop) {
			for (si in savedScopeTop...scopeTop) {
				sVals[si] = null;
				sWith[si] = 0;
			}
			scopeTop = savedScopeTop;
		}
		current = previous;
	}

	/** Restore the catch stack once, after leaving either execution backend. */
	function enterHandler(frame:ArenaFrame, body:Avm2DecodedBody, err:Dynamic):Int {
		if (Std.isOfType(err, Avm2VmTrap))
			throw err;
		unwindFramesTo(frame, frame.scopeBase, err);
		var curPc = frame.curPc;
		if (curPc >= 0 && curPc < body.opCount) {
			frame.offset = body.offsets[curPc];
			frame.op = body.tape[curPc << 2];
			frame.opFlag = body.tape[(curPc << 2) + 3];
		}
		var thrownVal = wrapExceptionValue(err);
		for (h in body.handlers) {
			if (curPc >= h.startPc && curPc < h.endPc
				&& (h.catchTypeName == "*" || h.catchTypeName == "Object" || matchesTypeName(thrownVal, h.catchTypeName))) {
				writeBoxedAt(frame.stackBase, thrownVal);
				frame.sp = frame.stackBase + 1;
				return h.targetPc;
			}
		}
		if (Std.isOfType(err, Avm2ThrownBox)) throw err;
		throw new Avm2ThrownBox(thrownVal);
	}

	function executeTapeWithTrap(frame:ArenaFrame, body:Avm2DecodedBody, resumePc:Int = -1):Void {
		var pc = resumePc < 0 ? 0 : resumePc;
		var resumeSp = resumePc < 0 ? frame.stackBase : frame.sp;
		while (pc < body.opCount) {
			try {
				executeTapeCore(frame, body, pc, resumeSp);
				return;
			} catch (err:Dynamic) {
				pc = enterHandler(frame, body, err);
				resumeSp = frame.sp;
			}
		}
	}


	#if hl
	inline function resolveDirectSljitForPic(obj:SwfAvm2Object, cls:AbcClassInfo, unitIndex:Int, methodIndex:Int, nargs:Int, depthIdx:Int):Null<HlBytes>
		return SwfAvm2TapeExecutor.resolveDirectSljitForPic(this, obj, cls, unitIndex, methodIndex, nargs, depthIdx);
	#end

	static inline function classifyRecordReadProp(geomKind:Int, propName:String):Int
		return SwfAvm2TapeExecutor.classifyRecordReadProp(geomKind, propName);

	static inline function classifyRecordWriteProp(geomKind:Int, propName:String):Int
		return SwfAvm2TapeExecutor.classifyRecordWriteProp(geomKind, propName);

	inline function readRecordIcToArena(rec:SwfAvm2Record, code:Int, dstIdx:Int):Void
		SwfAvm2TapeExecutor.readRecordIcToArena(this, rec, code, dstIdx);

	inline function writeRecordIcScalar(rec:SwfAvm2Record, code:Int, fVal:Float):Void
		SwfAvm2TapeExecutor.writeRecordIcScalar(this, rec, code, fVal);

	inline function tryWriteUiPropScalarFast(peer:SwfAvm2UiPeer, code:Int, fVal:Float):Bool
		return SwfAvm2TapeExecutor.tryWriteUiPropScalarFast(this, peer, code, fVal);

	inline function writeFastObjElemAt(dstIdx:Int, elem:Dynamic):Void
		SwfAvm2TapeExecutor.writeFastObjElemAt(this, dstIdx, elem);

	inline function executeTapeCore(frame:ArenaFrame, body:Avm2DecodedBody, startPc:Int, startSp:Int):Void
		SwfAvm2TapeExecutor.executeTapeCore(this, frame, body, startPc, startSp);

	inline function growFrameRegisters(frame:ArenaFrame, newRegCount:Int, maxStack:Int):Void
		SwfAvm2TapeExecutor.growFrameRegisters(this, frame, newRegCount, maxStack);

	var runtimePopAdjustedSp:Int = 0;

	inline function popRuntimeNameFromArena(curSp:Int, nk:ResolvedNameKind):String
		return SwfAvm2TapeExecutor.popRuntimeNameFromArena(this, curSp, nk);

	function popBoxedArgs(argBase:Int, count:Int):Array<Dynamic> {
		if (count == 0)
			return EMPTY_ARGS;
		var args:Array<Dynamic> = [];
		args.resize(count);
		for (i in 0...count)
			args[i] = boxAt(argBase + i);
		return args;
	}

	inline function tryWriteRecordUnboxed(rec:SwfAvm2Record, propName:String, vIdx:Int):Bool
		return SwfAvm2TypeOps.tryWriteRecordUnboxed(this, rec, propName, vIdx);

	// FIND_PROP can leave a global PropertyRef below an argument whose
	// evaluation mutates the global. Re-check the actual binding at CALL_PROP.
	inline function tryGlobalCast(receiver:Dynamic, name:String, dst:Int, keep:Bool):Bool
		return SwfAvm2TypeOps.tryGlobalCast(this, receiver, name, dst, keep);

	inline function tryExecClassCastFromArena(cls:SwfAvm2Class, argIdx:Int, dstIdx:Int, pushRes:Bool):Bool
		return SwfAvm2TypeOps.tryExecClassCastFromArena(this, cls, argIdx, dstIdx, pushRes);

	inline function tryReadRecordUnboxed(rec:SwfAvm2Record, propName:String, dstIdx:Int):Bool
		return SwfAvm2TypeOps.tryReadRecordUnboxed(this, rec, propName, dstIdx);

	static inline function classifyMathCall(name:String):Int
		return SwfAvm2TypeOps.classifyMathCall(name);

	inline function tryExecMathCallFromArena(code:Int, argBase:Int, nargs:Int, dstIdx:Int, pushRes:Bool):Bool
		return SwfAvm2TypeOps.tryExecMathCallFromArena(this, code, argBase, nargs, dstIdx, pushRes);

	inline function lessThanAt(aIdx:Int, bIdx:Int):Bool {
		var ta = vTags[aIdx];
		var tb = vTags[bIdx];
		if ((ta == SwfAvm2Value.TAG_INT || ta == SwfAvm2Value.TAG_FLOAT)
			&& (tb == SwfAvm2Value.TAG_INT || tb == SwfAvm2Value.TAG_FLOAT)) {
			var la = vNums[aIdx];
			var rb = vNums[bIdx];
			return !Math.isNaN(la) && !Math.isNaN(rb) && la < rb;
		}
		if (ta == SwfAvm2Value.TAG_OBJ && tb == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[aIdx], String) && Std.isOfType(vObjs[bIdx], String))
			return (cast vObjs[aIdx] : String) < (cast vObjs[bIdx] : String);
		var l = numAt(aIdx);
		var r = numAt(bIdx);
		return !Math.isNaN(l) && !Math.isNaN(r) && l < r;
	}

	inline function lessEqualAt(aIdx:Int, bIdx:Int):Bool {
		var ta = vTags[aIdx];
		var tb = vTags[bIdx];
		if ((ta == SwfAvm2Value.TAG_INT || ta == SwfAvm2Value.TAG_FLOAT)
			&& (tb == SwfAvm2Value.TAG_INT || tb == SwfAvm2Value.TAG_FLOAT)) {
			var la = vNums[aIdx];
			var rb = vNums[bIdx];
			return !Math.isNaN(la) && !Math.isNaN(rb) && la <= rb;
		}
		if (ta == SwfAvm2Value.TAG_OBJ && tb == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[aIdx], String) && Std.isOfType(vObjs[bIdx], String))
			return (cast vObjs[aIdx] : String) <= (cast vObjs[bIdx] : String);
		var l = numAt(aIdx);
		var r = numAt(bIdx);
		return !Math.isNaN(l) && !Math.isNaN(r) && l <= r;
	}

	inline function strictEqAt(aIdx:Int, bIdx:Int):Bool {
		var ta = vTags[aIdx];
		var tb = vTags[bIdx];
		if ((ta == SwfAvm2Value.TAG_INT || ta == SwfAvm2Value.TAG_FLOAT)
			&& (tb == SwfAvm2Value.TAG_INT || tb == SwfAvm2Value.TAG_FLOAT))
			return vNums[aIdx] == vNums[bIdx];
		if (ta != tb)
			return false;
		return switch (ta) {
			case SwfAvm2Value.TAG_UNDEFINED, SwfAvm2Value.TAG_UNSET, SwfAvm2Value.TAG_NULL: true;
			case SwfAvm2Value.TAG_BOOL: (vNums[aIdx] != 0.0) == (vNums[bIdx] != 0.0);
			default: strictEquals(vObjs[aIdx], vObjs[bIdx]);
		};
	}

	inline function looseEqAt(aIdx:Int, bIdx:Int):Bool {
		var ta = vTags[aIdx];
		var tb = vTags[bIdx];
		if ((ta == SwfAvm2Value.TAG_INT || ta == SwfAvm2Value.TAG_FLOAT)
			&& (tb == SwfAvm2Value.TAG_INT || tb == SwfAvm2Value.TAG_FLOAT))
			return vNums[aIdx] == vNums[bIdx];
		var aNull = (ta == SwfAvm2Value.TAG_NULL || ta == SwfAvm2Value.TAG_UNDEFINED || ta == SwfAvm2Value.TAG_UNSET);
		var bNull = (tb == SwfAvm2Value.TAG_NULL || tb == SwfAvm2Value.TAG_UNDEFINED || tb == SwfAvm2Value.TAG_UNSET);
		if (aNull || bNull)
			return aNull && bNull;
		if (ta == SwfAvm2Value.TAG_BOOL && tb == SwfAvm2Value.TAG_BOOL)
			return (vNums[aIdx] != 0.0) == (vNums[bIdx] != 0.0);
		return looseEquals(boxAt(aIdx), boxAt(bIdx));
	}

	inline function wrapExceptionValue(err:Dynamic):Dynamic
		return SwfAvm2TypeOps.wrapExceptionValue(this, err);

	inline function unwrapThrown(err:Dynamic):String
		return SwfAvm2TypeOps.unwrapThrown(this, err);

	inline function makeError(errorClass:String, message:String, id:Int):SwfAvm2Record
		return SwfAvm2TypeOps.makeError(this, errorClass, message, id);

	static inline function packagesOf(nk:ResolvedNameKind):Null<Array<String>>
		return SwfAvm2TypeOps.packagesOf(nk);

	// Flex also emits getglobalscope + getslot for script traits. Use the
	// current ABC unit's name map for both encodings of a global slot.
	inline function readSlotAt(obj:Null<SwfAvm2Object>, unit:Int, slot:Int, dst:Int):Void
		SwfAvm2TypeOps.readSlotAt(this, obj, unit, slot, dst);

	inline function writeSlotAt(obj:Null<SwfAvm2Object>, unit:Int, slot:Int, src:Int):Void
		SwfAvm2TypeOps.writeSlotAt(this, obj, unit, slot, src);

	inline function slotGlobalName(unitIndex:Int, slot:Int):Null<String>
		return SwfAvm2TypeOps.slotGlobalName(this, unitIndex, slot);

	inline function runtimeTypeObjectToName(typeObj:Dynamic):String
		return SwfAvm2TypeOps.runtimeTypeObjectToName(this, typeObj);

	inline function toPrimitiveValue(v:Dynamic):Dynamic
		return SwfAvm2TypeOps.toPrimitiveValue(this, v);

	inline function addDynamicObjects(lhs:Dynamic, rhs:Dynamic):Dynamic
		return SwfAvm2TypeOps.addDynamicObjects(this, lhs, rhs);

	inline function enumerableCount(target:Dynamic):Int
		return SwfAvm2PropertyOps.enumerableCount(target);

	inline function enumerableKeys(target:Dynamic):Null<Array<String>>
		return SwfAvm2PropertyOps.enumerableKeys(target);

	inline function deleteProperty(target:Dynamic, property:String):Bool
		return SwfAvm2PropertyOps.deleteProperty(this, target, property);

	inline function hasProperty(target:Dynamic, property:String):Bool
		return SwfAvm2PropertyOps.hasProperty(this, target, property);

	inline function typeOf(value:Dynamic):String
		return SwfAvm2TypeOps.typeOf(this, value);

	public inline function coerceToTypeName(value:Dynamic, rawTypeName:String):Dynamic
		return SwfAvm2TypeOps.coerceToTypeName(this, value, rawTypeName);

	public inline function matchesTypeName(value:Dynamic, rawTypeName:String):Bool
		return SwfAvm2TypeOps.matchesTypeName(this, value, rawTypeName);

	inline function isInstanceOf(value:Dynamic, constructor:Dynamic):Bool
		return SwfAvm2TypeOps.isInstanceOf(this, value, constructor);

	static function avmString(value:Dynamic):String
		return SwfAvm2Builtins.toString(value);

	static function toNumber(value:Dynamic):Float
		return SwfAvm2Builtins.toNumber(value);

	static function toInt32(value:Dynamic):Int
		return SwfAvm2Builtins.toInt32(value);

	static function toUInt32(value:Dynamic):Float
		return SwfAvm2Builtins.toUInt(value);

	static inline function strictEquals(a:Dynamic, b:Dynamic):Bool
		return SwfAvm2TypeOps.strictEquals(a, b);

	static inline function looseEquals(a:Dynamic, b:Dynamic):Bool
		return SwfAvm2TypeOps.looseEquals(a, b);

	static inline function typeOfValue(value:Dynamic):String
		return SwfAvm2TypeOps.typeOfValue(value);

	inline function invokeSuperMethodBoxed(frame:ArenaFrame, recv:SwfAvm2Object, propName:String, args:Array<Dynamic>):Dynamic
		return SwfAvm2CallOps.invokeSuperMethodBoxed(this, frame, recv, propName, args);

	inline function readSuperProperty(frame:ArenaFrame, recv:SwfAvm2Object, propName:String):Dynamic
		return SwfAvm2CallOps.readSuperProperty(this, frame, recv, propName);

	inline function writeSuperProperty(frame:ArenaFrame, recv:SwfAvm2Object, propName:String, val:Dynamic):Void
		SwfAvm2CallOps.writeSuperProperty(this, frame, recv, propName, val);

	inline function callBoxedProperty(target:Dynamic, property:String, packages:Null<Array<String>>, args:Array<Dynamic>):Dynamic
		return SwfAvm2CallOps.callBoxedProperty(this, target, property, packages, args);

	inline function callResolvedProperty(target:Dynamic, property:String, value:Dynamic, args:Array<Dynamic>):Dynamic
		return SwfAvm2CallOps.callResolvedProperty(this, target, property, value, args);

	inline function scopeReference(holder:Dynamic, name:String, packages:Null<Array<String>>):Dynamic
		return SwfAvm2PropertyOps.scopeReference(this, holder, name, packages);

	inline function propertyConstructor(holder:Dynamic, nk:ResolvedNameKind, name:String, packages:Null<Array<String>>):Dynamic
		return SwfAvm2PropertyOps.propertyConstructor(this, holder, nk, name, packages);

	inline function findScopeHolder(frame:ArenaFrame, property:String, packages:Null<Array<String>>, strict:Bool):Dynamic
		return SwfAvm2PropertyOps.findScopeHolder(this, frame, property, packages, strict);

	inline function resolveLex(frame:ArenaFrame, nk:ResolvedNameKind, allowNull:Bool):Dynamic
		return SwfAvm2PropertyOps.resolveLex(this, frame, nk, allowNull);

	inline function resolveClassOrAsset(property:String, ?packages:Null<Array<String>>):Dynamic
		return SwfAvm2PropertyOps.resolveClassOrAsset(this, property, packages);

	public inline function symbolForClass(className:String):Null<SwfSymbol>
		return SwfAvm2TimelineHost.symbolForClass(this, className);

	public inline function classNameAt(index:Int):String
		return SwfAvm2TimelineHost.classNameAt(this, index);

	public inline function instantiateClass(index:Int, args:Array<Dynamic>):SwfAvm2Object
		return SwfAvm2TimelineHost.instantiateClass(this, index, args);

	public inline function instantiateClassInfo(cls:AbcClassInfo, args:Array<Dynamic>):SwfAvm2Object
		return SwfAvm2TimelineHost.instantiateClassInfo(this, cls, args);

	inline function constructValue(constructor:Dynamic, args:Array<Dynamic>):Dynamic
		return SwfAvm2TimelineHost.constructValue(this, constructor, args);

	inline function cloneEvent(ev:SwfAvm2Record):SwfAvm2Record
		return SwfAvm2TimelineHost.cloneEvent(this, ev);

	inline function attachEventRecordMethods(ev:SwfAvm2Record):SwfAvm2Record
		return SwfAvm2TimelineHost.attachEventRecordMethods(this, ev);

	/** For direct host callers. ABC class objects cache the factory when linked. */
	public inline function constructNative(className:String, args:Array<Dynamic>):Dynamic
		return SwfAvm2TimelineHost.constructNative(this, className, args);

	@:allow(swf.avm2.SwfAvm2Class)
	inline function constructUnbound(className:String, args:Array<Dynamic>):Dynamic
		return SwfAvm2TimelineHost.constructUnbound(this, className, args);

	static function argument(args:Array<Dynamic>, index:Int, fallback:Dynamic):Dynamic
		return args != null && index < args.length && args[index] != null && !SwfAvm2Undefined.is(args[index]) ? args[index] : fallback;

	inline function getPropertyWithPackages(target:Dynamic, property:String, packages:Null<Array<String>>):Dynamic
		return SwfAvm2PropertyOps.getPropertyWithPackages(this, target, property, packages);

	inline function getProperty(target:Dynamic, property:String):Dynamic
		return SwfAvm2PropertyOps.getProperty(this, target, property);

	inline function setProperty(target:Dynamic, property:String, value:Dynamic):Void
		SwfAvm2PropertyOps.setProperty(this, target, property, value);

	inline function rebuildBuiltinFunction(owner:Null<SwfAvm2Object>, builtinId:String):SwfAvm2Function
		return SwfAvm2CallOps.rebuildBuiltinFunction(this, owner, builtinId);

	inline function nativeMethod(object:SwfAvm2Object, property:String):Dynamic
		return SwfAvm2CallOps.nativeMethod(this, object, property);

	static inline function cleanSwfFontName(raw:Null<String>):String
		return SwfAvm2TimelineHost.cleanSwfFontName(raw);

	inline function extractFontMeta(sym:Null<SwfSymbol>):{fontName:String, fontStyle:String}
		return SwfAvm2TimelineHost.extractFontMeta(this, sym);

	inline function registerFontClass(fontCls:Dynamic):Void
		SwfAvm2TimelineHost.registerFontClass(this, fontCls);

	inline function definitionByName(className:String):Dynamic
		return SwfAvm2TimelineHost.definitionByName(this, className);

	inline function addFrameScripts(object:SwfAvm2Object, args:Array<Dynamic>):Void
		SwfAvm2TimelineHost.addFrameScripts(this, object, args);

	inline function gotoFrame(clip:SwfMovieClipInstance, args:Array<Dynamic>, play:Bool):Void
		SwfAvm2TimelineHost.gotoFrame(this, clip, args, play);

	inline function assetForName(property:String):Dynamic
		return SwfAvm2TimelineHost.assetForName(this, property);

	static inline function formatAs3QName(name:String):String
		return SwfAvm2TimelineHost.formatAs3QName(name);

	static inline function isNativeClass(name:String):Bool
		return SwfAvm2NativeBindings.find(name) != null || isNativeFallback(name);

	static inline function isNativeFallback(name:String):Bool
		return SwfAvm2TimelineHost.isNativeFallback(name);

	inline function invokeValue(value:Dynamic, args:Array<Dynamic>):Dynamic
		return SwfAvm2CallOps.invokeValue(value, args);

	static function asObject(value:Dynamic):SwfAvm2Object
		return Std.isOfType(value, SwfAvm2Object) ? cast value : null;

	static function truthy(value:Dynamic):Bool
		return SwfAvm2Builtins.truthy(value);

	static function toFloat(value:Dynamic):Float {
		var n = toNumber(value);
		return Math.isNaN(n) ? 0 : n;
	}
}

/** Unboxed flat per-body 2-Way Polymorphic Inline Cache arrays (`ArrayBytes_Int` on HashLink 鈥?zero heap objects per IC slot). */
@:allow(swf.avm2) class BodyIcTable {
	public final vtableIds:Array<Int> = [];
	public final kinds:Array<Int> = [];
	public final targets:Array<Int> = [];
	public final units:Array<Int> = [];
	public final watched:Array<Int> = [];
	public final vtableIds2:Array<Int> = [];
	public final targets2:Array<Int> = [];
	public final units2:Array<Int> = [];
	public final vtableIds3:Array<Int> = [];
	public final targets3:Array<Int> = [];
	public final units3:Array<Int> = [];
	public final vtableIds4:Array<Int> = [];
	public final targets4:Array<Int> = [];
	public final units4:Array<Int> = [];
	public final cachedTags:Array<Int> = [];
	public final cachedNums:Array<Float> = [];
	public final cachedObjs:Array<Dynamic> = [];
	public final cachedFns:Array<Null<Array<Dynamic>->Dynamic>> = [];
	public final bodies1:Array<Null<Avm2DecodedBody>> = [];
	public final bodies2:Array<Null<Avm2DecodedBody>> = [];
	public final bodies3:Array<Null<Avm2DecodedBody>> = [];
	public final bodies4:Array<Null<Avm2DecodedBody>> = [];
	#if hl
	public final sljit1:Array<Null<HlBytes>> = [];
	public final jid1:Array<Int> = [];
	public final sljit2:Array<Null<HlBytes>> = [];
	public final jid2:Array<Int> = [];
	public final sljit3:Array<Null<HlBytes>> = [];
	public final jid3:Array<Int> = [];
	public final sljit4:Array<Null<HlBytes>> = [];
	public final jid4:Array<Int> = [];
	#end

	public function new(count:Int) {
		vtableIds.resize(count);
		kinds.resize(count);
		targets.resize(count);
		units.resize(count);
		watched.resize(count);
		vtableIds2.resize(count);
		targets2.resize(count);
		units2.resize(count);
		vtableIds3.resize(count);
		targets3.resize(count);
		units3.resize(count);
		vtableIds4.resize(count);
		targets4.resize(count);
		units4.resize(count);
		cachedTags.resize(count);
		cachedNums.resize(count);
		cachedObjs.resize(count);
		cachedFns.resize(count);
		bodies1.resize(count);
		bodies2.resize(count);
		bodies3.resize(count);
		bodies4.resize(count);
		#if hl
		sljit1.resize(count); jid1.resize(count);
		sljit2.resize(count); jid2.resize(count);
		sljit3.resize(count); jid3.resize(count);
		sljit4.resize(count); jid4.resize(count);
		#end
		for (i in 0...count) {
			vtableIds[i] = 0;
			kinds[i] = 0;
			targets[i] = 0;
			units[i] = 0;
			watched[i] = 0;
			vtableIds2[i] = 0;
			targets2[i] = 0;
			units2[i] = 0;
			vtableIds3[i] = 0;
			targets3[i] = 0;
			units3[i] = 0;
			vtableIds4[i] = 0;
			targets4[i] = 0;
			units4[i] = 0;
			cachedTags[i] = 0;
			cachedNums[i] = 0.0;
			cachedObjs[i] = null;
			cachedFns[i] = null;
			bodies1[i] = null;
			bodies2[i] = null;
			bodies3[i] = null;
			bodies4[i] = null;
			#if hl
			sljit1[i] = null; jid1[i] = -1;
			sljit2[i] = null; jid2[i] = -1;
			sljit3[i] = null; jid3[i] = -1;
			sljit4[i] = null; jid4[i] = -1;
			#end
		}
	}
}

@:allow(swf.avm2) class Avm2VmTrap {
	public final message:String;

	public function new(message:String) {
		this.message = message;
	}
}

@:allow(swf.avm2) class Avm2ThrownBox {
	public final value:Dynamic;
	public final explicitThrow:Bool;
	public var tracePrefix:String = "";

	public function new(value:Dynamic, explicitThrow:Bool = false) {
		this.value = value;
		this.explicitThrow = explicitThrow;
	}

	public function toString():String {
		if (Std.isOfType(value, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast value;
			if (rec.values.exists("__errorClass")) {
				var nm = Std.string(rec.values.get("name"));
				var m = Std.string(rec.values.get("message"));
				return tracePrefix + (nm == "Error" ? m : (nm + ": " + m));
			}
		}
		return tracePrefix + Std.string(value);
	}
}

