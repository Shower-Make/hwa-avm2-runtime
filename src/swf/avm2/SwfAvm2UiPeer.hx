package swf.avm2;

import display.Affine2D;
import display.DisplayPoint;
import display.IDisplayMeshBackend.MeshBatch;
import display.IDisplayMeshBackend.MeshVertex;
import display.IDisplayNode;
import display.IDisplayNodeTransformSink;
import display.IDisplayObject;
import display.IDisplayTile;
import display.drawable.IImage;
import display.filter.ColorMatrix.ColorMatrixOps;
import display.ui.IDisplayText;
import haxe.ds.ObjectMap;
import haxe.io.Bytes;
import swf.SwfBitmapDecoder.SwfBitmapData;
import swf.SwfLoader;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;
import swf.SwfMovieClipInstance;
import swf.SwfVisualAssets;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.SwfGeometry;
import tools.geom.Bounds;

enum abstract UiPeerKind(Int) to Int {
	var PK_DISPATCHER = 0;
	var PK_DISPLAY = 1;
	var PK_CONTAINER = 2;
	var PK_BITMAP = 3;
	var PK_BITMAP_DATA = 4;
	var PK_TEXT = 5;
	var PK_GRAPHICS = 6;
	var PK_LOADER = 7;
	var PK_LOADER_INFO = 8;
	var PK_URL_LOADER = 9;
	var PK_TIMER = 10;
	var PK_STAGE = 11;
	var PK_SOUND = 12;
	var PK_SOUND_CHANNEL = 13;
}

typedef UiEventListenerEntry = {
	final listener:SwfAvm2Function;
	final useCapture:Bool;
	final priority:Int;
};

typedef UiTimerEntry = {
	final id:Int;
	final delayMs:Float;
	var elapsedMs:Float;
	final repeat:Bool;
	var repeatCount:Int;
	var currentCount:Int;
	var cancelled:Bool;
	final closure:Null<SwfAvm2Function>;
	final args:Array<Dynamic>;
	final timerObj:Null<SwfAvm2Object>;
};

/** Isolated or shared ActionScript 3 `flash.system.ApplicationDomain` runtime representation. */
class SwfAvm2Domain {
	public final runtime:SwfAvm2Runtime;
	public final parent:Null<SwfAvm2Domain>;
	public final classes:Map<String, SwfAvm2Class> = new Map();
	public final assets:Map<String, SwfAvm2Asset> = new Map();
	public final record:SwfAvm2Record;

	public function new(runtime:SwfAvm2Runtime, ?parent:SwfAvm2Domain, ?existingRecord:SwfAvm2Record) {
		this.runtime = runtime;
		this.parent = parent;
		this.record = existingRecord != null ? existingRecord : new SwfAvm2Record();
		this.record.tagTypes(["ApplicationDomain", "flash.system.ApplicationDomain"]);
		this.record.values.set("parentDomain", parent != null ? parent.record : null);
		this.record.values.set("getQualifiedDefinitionNames", new SwfAvm2Function(runtime, null, null,
			_ -> definitionNames(runtime, this)));
		this.record.values.set("hasDefinition", new SwfAvm2Function(runtime, null, null, args -> {
			if (args == null || args.length == 0 || args[0] == null)
				return false;
			return hasDefinition(SwfAvm2Builtins.toString(args[0]));
		}));
		this.record.values.set("getDefinition", new SwfAvm2Function(runtime, null, null, args -> {
			var nm = args == null || args.length == 0 ? "" : SwfAvm2Builtins.toString(args[0]);
			var d = getDefinition(nm);
			if (d == null)
				runtime.throwAvmError("ReferenceError", 'Variable $nm is not defined.', 1065);
			return d;
		}));
	}

	public static function definitionNames(rt:SwfAvm2Runtime, ?domain:SwfAvm2Domain):SwfAvm2Vector {
		var result = new SwfAvm2Vector(rt, "String");
		var seen = new Map<String, Bool>();
		function add(name:String) {
			if (name == null || name == "" || seen.exists(name)) return;
			seen.set(name, true);
			result.setAt(result.getLength(), @:privateAccess SwfAvm2Runtime.formatAs3QName(name));
		}
		var ctx = rt.uiContext;
		if (rt.module != null) for (u in 0...rt.module.units.length) {
			var owner = ctx == null ? null : ctx.unitDomains.get(u) ?? ctx.currentDomain;
			if (owner == domain) rt.module.visitDefinitions(u, add);
		}
		if (domain != null) for (asset in domain.assets) add(asset.className);
		return result;
	}

	public function hasDefinition(rawName:String):Bool {
		return getDefinition(rawName) != null;
	}

	public function getDefinition(rawName:String):Dynamic {
		if (rawName == null || rawName == "")
			return null;
		var norm = StringTools.replace(rawName, "::", ".");
		@:privateAccess runtime.ensureExportInitialized(norm);
		var cls = classes.get(norm) ?? classes.get(rawName);
		if (cls != null)
			return cls;
		var ast = assets.get(norm) ?? assets.get(rawName);
		if (ast != null)
			return ast;
		if (parent != null)
			return parent.getDefinition(rawName);
		return @:privateAccess runtime.definitionByName(rawName);
	}
}

typedef LoadedBranchSwf = {
	var movie:SwfMovie;
	var assets:SwfVisualAssets;
	var domain:SwfAvm2Domain;
	var ownsDomain:Bool;
	var startUnit:Int;
	var endUnit:Int;
	var startScript:Int;
	var endScript:Int;
	var addedClasses:Array<AbcClassInfo>;
	var addedClassObjs:Array<SwfAvm2Class>;
	var addedAssets:Array<{name:String, asset:SwfAvm2Asset}>;
	var rootPeer:Null<SwfAvm2Object>;
	@:optional var stopAndGc:Bool;
	@:optional var _liveEpoch:Int;
};

/** Shared UI & Resource context attached to a Master UI `SwfAvm2Runtime`. */
class SwfAvm2UiContext {
	public final runtime:SwfAvm2Runtime;
	public final displayHost:swf.SwfDisplayHost;
	public final stageRoot:IDisplayObject;
	public final currentDomain:SwfAvm2Domain;
	public final domainByRecord:ObjectMap<SwfAvm2Record, SwfAvm2Domain> = new ObjectMap();
	public final movieAssets:ObjectMap<SwfMovie, SwfVisualAssets> = new ObjectMap();
	public final unitMovies:Map<Int, SwfMovie> = new Map();
	public final unitDomains:Map<Int, SwfAvm2Domain> = new Map();
	public var sharedObjectDirectory:Null<String>;
	public final sharedObjects:Map<String, SwfAvm2Record> = new Map();

	public final capabilities:SwfAvm2HostCapabilities;
	public var onRequestSoftKeyboard:Null<SwfAvm2Object->Bool>;
	public var keyboardStateAccessible = false;
	var documentRoot:Null<SwfAvm2Object>;
	public var isDisposed(default, null):Bool = false;
	final activeBranches:Array<LoadedBranchSwf> = [];
	final detachedBranches:Array<LoadedBranchSwf> = [];
	public final activeSoundChannels:Array<SwfAvm2UiPeer> = [];

	public var stageObj(default, null):SwfAvm2Object;
	public var stageWidth:Float = 800.0;
	public var stageHeight:Float = 600.0;
	public var frameRate:Float = 30.0;
	public var stageQuality:String = "high";
	public var stageScaleMode:String = "showAll";
	public var stageAlign:String = "";
	public var stageDisplayState:String = "normal";
	public var stageFocus:Dynamic = null;
	public var onAccessibilityEvent:Null<(SwfAvm2Object,Int,Int,Bool)->Void>;
	public var onAccessibilityUpdate:Null<Void->Void>;
	public var mouseX:Float = 0.0;
	public var mouseY:Float = 0.0;

	final asyncQueue:Array<{fn:Void->Void, r1:Null<SwfAvm2Object>, r2:Null<SwfAvm2Object>, yieldAfter:Bool}> = [];
	final activeBatchRoots:Array<SwfAvm2Object> = [];
	final timers:Array<UiTimerEntry> = [];
	var nextTimerId:Int = 1;
	public final dirtyBitmaps:Array<SwfAvm2UiPeer> = [];
	public final dirtyTransforms:Array<SwfAvm2UiPeer> = [];
	public final dirtyGraphics:Array<SwfAvm2UiPeer> = [];
	public final queries = new SwfAvm2DisplayQueries();
	public final enterFramePeers:Array<SwfAvm2UiPeer> = [];
	/** Number of registered pointer listeners and SimpleButtons in this UI context. */
	public var pointerInterestCount:Int = 0;

	public inline function flushDirtyTransforms():Void {
		if (dirtyTransforms.length > 0)
			flushDirtyTransformsSlow();
	}

	function flushDirtyTransformsSlow():Void {
		for (i in 0...dirtyTransforms.length) {
			var p = dirtyTransforms[i];
			p.inDirtyTransforms = false;
			if (p.uiTransformDirty)
				p.flushOwnTransform();
		}
		dirtyTransforms.resize(0);
	}

	public inline function flushDirtyGraphics():Void {
		if (dirtyGraphics.length > 0)
			flushDirtyGraphicsSlow();
	}

	function flushDirtyGraphicsSlow():Void {
		for (i in 0...dirtyGraphics.length) {
			var p = dirtyGraphics[i];
			p.inDirtyGraphics = false;
			if (p.gfxMeshDirty)
				p.flushGraphicsMeshNow();
		}
		dirtyGraphics.resize(0);
	}
	final managedTileRefs:ObjectMap<{}, Int> = new ObjectMap();
	final managedTilesByKey:ObjectMap<{}, IDisplayTile> = new ObjectMap();

	public function registerManagedTile(tile:Null<IDisplayTile>):Void {
		if (tile != null) {
			var key:{} = cast tile;
			managedTileRefs.set(key, 1);
			managedTilesByKey.set(key, tile);
		}
	}

	public function retainManagedTile(tile:Null<IDisplayTile>):Void {
		if (tile == null)
			return;
		var key:{} = cast tile;
		var cur = managedTileRefs.get(key);
		if (cur != null)
			managedTileRefs.set(key, cur + 1);
	}

	public function releaseManagedTile(tile:Null<IDisplayTile>):Void {
		if (tile == null)
			return;
		var key:{} = cast tile;
		var cur = managedTileRefs.get(key);
		if (cur == null)
			return;
		if (cur <= 1) {
			managedTileRefs.remove(key);
			managedTilesByKey.remove(key);
			disposeDisplayTile(tile);
		} else {
			managedTileRefs.set(key, cur - 1);
		}
	}
	var enterFrameSerial:Int = 0;
	var inUiClipTick:Bool = false;

	var hoveredObj:Null<SwfAvm2Object> = null;
	var pressedObj:Null<SwfAvm2Object> = null;
	var lastMouseX:Float = -1.0;
	var lastMouseY:Float = -1.0;

	public function new(runtime:SwfAvm2Runtime, ?capabilities:SwfAvm2HostCapabilities, ?stageRoot:IDisplayObject) {
		this.runtime = runtime;
		this.capabilities = capabilities ?? SwfAvm2HostCapabilities.fallback();
		if (this.capabilities.resources == null)
			this.capabilities.resources = SwfAvm2HostCapabilities.fallback().resources;
		this.displayHost = this.capabilities.display ?? new swf.SwfMemoryDisplayHost();
		this.stageRoot = stageRoot ?? displayHost.createRoot();
		sharedObjectDirectory = this.capabilities.resources.savesDirectory();

		var rootRec = runtime.applicationDomainObject();
		this.currentDomain = new SwfAvm2Domain(runtime, null, rootRec);
		domainByRecord.set(rootRec, this.currentDomain);

		if (runtime.movie != null) {
			var masterAssets = new SwfVisualAssets(runtime.movie, displayHost);
			masterAssets.preloadAll();
			movieAssets.set(runtime.movie, masterAssets);
			for (u in 0...runtime.module.units.length) {
				unitMovies.set(u, runtime.movie);
				unitDomains.set(u, currentDomain);
			}
		}

		// Create Stage SwfAvm2Object wrapping stageRoot
		stageObj = @:privateAccess runtime.allocateObject(null, null, "flash.display.Stage", null, false);
		runtime.pinHostObject(stageObj);
		var stgPeer = new SwfAvm2UiPeer(this, stageObj, PK_STAGE, this.stageRoot);
		stageObj.uiPeer = stgPeer;
	}

	public inline function createDisplayRoot(?parent:IDisplayObject):IDisplayObject {
		return displayHost.createRoot(parent);
	}

	public inline function createDisplayImage(?tile:IDisplayTile, ?parent:IDisplayObject):IImage {
		return displayHost.createImage(tile, parent);
	}

	public inline function createDisplayText(?parent:IDisplayObject):IDisplayText {
		return displayHost.createText(parent);
	}

	public inline function createDisplayRgba(width:Int, height:Int, bytes:Bytes, x:Float, y:Float,
			?displayWidth:Float, ?displayHeight:Float):IDisplayTile {
		return displayHost.createRgba(width, height, bytes, x, y, displayWidth, displayHeight);
	}

	public inline function disposeDisplayTile(tile:IDisplayTile):Void {
		displayHost.disposeTile(tile);
	}

	public inline function decodeDisplayImage(bytes:Bytes):Null<display.RasterImage> {
		return displayHost.decodeImage(bytes);
	}

	public inline function swapDisplayDepth(a:IDisplayNode, b:IDisplayNode):Void {
		displayHost.zSwap(a, b);
	}

	public static inline function stripUrlQueryAndHash(rawUrl:String):String {
		return SwfAvm2ResourcePaths.stripQueryAndHash(rawUrl);
	}

	public function normalizeAssetPath(rawUrl:String):String {
		return capabilities.resources.normalizePath(rawUrl);
	}

	public function loadResourceBytes(rawUrl:String):Null<Bytes> {
		if (rawUrl == null || rawUrl == "")
			return null;
		var norm = normalizeAssetPath(rawUrl);
		var b = capabilities.resources.readBytes(norm);
		if (b != null)
			return b;
		var cleanRaw = stripUrlQueryAndHash(rawUrl);
		if (cleanRaw != norm)
			return capabilities.resources.readBytes(cleanRaw);
		return null;
	}

	public inline function hasPendingAsyncWork():Bool {
		return asyncQueue.length > 0;
	}

	public function enqueueAsync(task:Void->Void, ?r1:SwfAvm2Object, ?r2:SwfAvm2Object, yieldAfter:Bool = false):Void {
		if (task != null)
			asyncQueue.push({fn: task, r1: r1, r2: r2, yieldAfter: yieldAfter});
	}

	/** When > 0, each rendered UI tick drains async loader/IO tasks up to this wall-clock budget (ms) so heavy branch SWFs yield between frames. */
	public var progressiveFrameBudgetMs:Float = 0.0;

	public function drainAsyncQueue(maxWaves:Int = 256, budgetMs:Float = 0.0):Void {
		if (runtime.playback.paused) return;
		runtime.network.pump(runtime);
		if (asyncQueue.length == 0)
			return;
		if (budgetMs > 0.0) {
			var startSec = haxe.Timer.stamp();
			var deadlineSec = startSec + (budgetMs * 0.001);
			var executed = 0;
			while (!runtime.playback.paused && asyncQueue.length > 0 && executed < 512) {
				var item = asyncQueue.shift();
				if (item == null)
					break;
				activeBatchRoots.resize(0);
				if (item.r1 != null) activeBatchRoots.push(item.r1);
				if (item.r2 != null) activeBatchRoots.push(item.r2);
				@:privateAccess runtime.runScript("async", stageObj, 0, item.fn);
				activeBatchRoots.resize(0);
				executed++;
				if (item.yieldAfter || haxe.Timer.stamp() >= deadlineSec)
					break;
			}
			return;
		}
		var wave = 0;
		while (!runtime.playback.paused && asyncQueue.length > 0 && wave < maxWaves) {
			wave++;
			var batch = asyncQueue.copy();
			asyncQueue.resize(0);
			activeBatchRoots.resize(0);
			for (item in batch) {
				if (item.r1 != null) activeBatchRoots.push(item.r1);
				if (item.r2 != null) activeBatchRoots.push(item.r2);
			}
			for (index => item in batch) {
				if (runtime.playback.paused) {
					var rest = batch.slice(index).concat(asyncQueue);
					asyncQueue.resize(0);
					for (pending in rest) asyncQueue.push(pending);
					break;
				}
				@:privateAccess runtime.runScript("async", stageObj, 0, item.fn);
			}
			activeBatchRoots.resize(0);
		}
	}

	public function registerTimer(delayMs:Float, repeat:Bool, repeatCount:Int, closure:Null<SwfAvm2Function>, args:Array<Dynamic>,
			?timerObj:SwfAvm2Object):Int {
		var id = nextTimerId++;
		timers.push({
			id: id,
			delayMs: delayMs < 1.0 ? 1.0 : delayMs,
			elapsedMs: 0.0,
			repeat: repeat,
			repeatCount: repeatCount,
			currentCount: 0,
			cancelled: false,
			closure: closure,
			args: args != null ? args : [],
			timerObj: timerObj
		});
		return id;
	}

	public function cancelTimer(id:Int):Void {
		for (t in timers)
			if (t.id == id)
				t.cancelled = true;
	}

	public function cancelTimerObject(timerObj:SwfAvm2Object):Void {
		for (t in timers)
			if (t.timerObj == timerObj)
				t.cancelled = true;
	}

	public function resetTimerObject(timerObj:SwfAvm2Object):Void {
		cancelTimerObject(timerObj);
		if (timerObj != null && timerObj.uiPeer != null)
			timerObj.uiPeer.timerCurrentCount = 0;
	}

	public function traceGcRoots(enqueueVal:Dynamic->Void):Void {
		enqueueVal(stageObj);
		queries.traceRoots(enqueueVal);
		for (item in asyncQueue) {
			if (item.r1 != null) enqueueVal(item.r1);
			if (item.r2 != null) enqueueVal(item.r2);
		}
		for (r in activeBatchRoots) enqueueVal(r);
		if (stageFocus != null)
			enqueueVal(stageFocus);
		if (hoveredObj != null)
			enqueueVal(hoveredObj);
		if (pressedObj != null)
			enqueueVal(pressedObj);
		enqueueVal(currentDomain.record);
		for (_ => c in currentDomain.classes)
			enqueueVal(c);
		for (_ => a in currentDomain.assets)
			enqueueVal(a);
		for (b in activeBranches) {
			if (b.domain != null) {
				enqueueVal(b.domain.record);
				for (_ => c in b.domain.classes)
					enqueueVal(c);
				for (_ => a in b.domain.assets)
					enqueueVal(a);
			}
		}
		for (_ => so in sharedObjects)
			enqueueVal(so);
		for (p in enterFramePeers) {
			if (p != null && p.owner != null && !p.owner.disposed)
				enqueueVal(p.owner);
		}
		for (t in timers) {
			if (!t.cancelled) {
				if (t.closure != null)
					enqueueVal(t.closure);
				if (t.timerObj != null)
					enqueueVal(t.timerObj);
				for (a in t.args)
					enqueueVal(a);
			}
		}
	}

	/** Mount the master SWF's document class or root MovieClip onto `stageObj` and fire `ADDED_TO_STAGE`. */
	public function mountMasterMovie(eagerDrain:Bool = true, ?beforeStageAdd:SwfAvm2Object->Void):Null<SwfAvm2Object> {
		var m = runtime.movie;
		if (m == null)
			return null;
		var docClassName = m.classSymbols.get(0);
		if (docClassName != null)
			docClassName = StringTools.trim(docClassName);
		var cls = docClassName != null ? runtime.module.classesByName.get(docClassName) : null;
		var hasTimeline = m.frames != null && m.frames.length > 0;
		var useTimelineClip = hasTimeline && (cls == null || cls.isSubtypeOf("flash.display.MovieClip") || m.frames.length > 1 || m.frames[0].placements.length > 0);

		var rootObj:Null<SwfAvm2Object> = null;
		if (useTimelineClip) {
			var assets = movieAssets.get(m);
			var clip = new SwfMovieClipInstance(m, displayHost, assets != null ? assets.createLeaf : null, null, null, null, runtime, 0, null, true, null);
			rootObj = @:privateAccess runtime.materializeClipPeer(clip);
			if (rootObj != null) {
				documentRoot = rootObj;
				runtime.pinHostObject(rootObj);
				if (beforeStageAdd != null)
					beforeStageAdd(rootObj);
				stageObj.uiPeer.addChild(rootObj);
				@:privateAccess runtime.runScript("rootTimelineStart", rootObj, 1, () -> @:privateAccess clip.start(true, false));
				if (eagerDrain)
					drainAsyncQueue(64);
			}
			return rootObj;
		}

		if (cls != null)
			rootObj = runtime.instantiateClassInfo(cls, []);
		if (rootObj == null) {
			var assets = movieAssets.get(m);
			var clip = new SwfMovieClipInstance(m, displayHost, assets != null ? assets.createLeaf : null, null, null, null, runtime, 0, null, false, null);
			rootObj = runtime.objectFor(clip);
		}
		if (rootObj != null) {
			documentRoot = rootObj;
			runtime.pinHostObject(rootObj);
			if (beforeStageAdd != null)
				beforeStageAdd(rootObj);
			stageObj.uiPeer.addChild(rootObj);
			if (eagerDrain)
				drainAsyncQueue(64);
		}
		return rootObj;
	}

	/** Load a branch SWF `Bytes` into `targetDomain` (used by `Loader.load` & `Loader.loadBytes`). */
	public function loadBranchSwfBytes(bytes:Bytes, targetDomain:SwfAvm2Domain, ownsDomain:Bool = true):LoadedBranchSwf {
		var subMovie = SwfLoader.load(bytes);
		// Lazy on-demand asset creation for UI branch SWFs: avoids upfront decoding of 600+ bitmaps/shapes (~240 MB VRAM)
		var subAssets = new SwfVisualAssets(subMovie, displayHost);
		movieAssets.set(subMovie, subAssets);

		var appended = runtime.module.appendMovie(subMovie);
		var mergeGlobal = (targetDomain == currentDomain);
		for (u in appended.startUnit...appended.endUnit) {
			unitMovies.set(u, subMovie);
			unitDomains.set(u, targetDomain);
		}

		var addedClassObjs:Array<SwfAvm2Class> = [];
		var addedAssets:Array<{name:String, asset:SwfAvm2Asset}> = [];

		for (cls in appended.newClasses) {
			var sym = symbolForClassInMovie(subMovie, cls.qualifiedName);
			var cObj = new SwfAvm2Class(runtime, cls.classIndex, cls.qualifiedName, sym, cls);
			addedClassObjs.push(cObj);
			targetDomain.classes.set(cls.qualifiedName, cObj);
			if (!targetDomain.classes.exists(cls.localName))
				targetDomain.classes.set(cls.localName, cObj);
			runtime.registerDynamicClass(cls, cObj, mergeGlobal);
		}

		var registerSymbolLinkage = function(rawName:String, id:Int):Void {
			if (rawName == null)
				return;
			var trimmed = StringTools.trim(rawName);
			if (trimmed == "" || targetDomain.classes.exists(trimmed) || targetDomain.assets.exists(trimmed))
				return;
			var sym = id > 0 ? subMovie.symbols.get(id) : null;
			if (sym == null && id == 0) {
				for (_ => candidate in subMovie.symbols) {
					if (candidate != null && candidate.definition.match(TFont(_, _) | TFontInfo(_, _))) {
						sym = candidate;
						break;
					}
				}
			}
			if (sym == null && id > 0) {
				var stubTag = format.swf.Data.SWFTag.TFont(id, format.swf.Data.FontData.FDFont3({
					shiftJIS: false,
					isSmall: false,
					isANSI: false,
					isItalic: false,
					isBold: false,
					language: format.swf.Data.LangCode.LCNone,
					name: trimmed,
					glyphs: [],
					layout: null
				}));
				sym = new SwfSymbol(id, stubTag);
				subMovie.symbols.set(id, sym);
			}
			if (sym != null) {
				var ast = new SwfAvm2Asset(sym, trimmed, subMovie);
				targetDomain.assets.set(trimmed, ast);
				addedAssets.push({name: trimmed, asset: ast});
				runtime.registerDynamicAsset(trimmed, ast, mergeGlobal);
			}
		};

		for (cname => id in subMovie.symbolClasses)
			registerSymbolLinkage(cname, id);
		for (id => cname in subMovie.classSymbols)
			if (id != 0)
				registerSymbolLinkage(cname, id);
		for (ename => id in subMovie.exportedSymbols)
			registerSymbolLinkage(ename, id);

		if (appended.endScript > appended.startScript) {
			for (sIdx in appended.startScript...appended.endScript) {
				var scriptDef = runtime.module.scripts[sIdx];
				if (scriptDef != null)
					@:privateAccess runtime.ensureScriptInitialized(scriptDef);
			}
		}
		// Isolated ApplicationDomains resolve child definitions through their own class table.
		// Keep those exports out of the VM-wide global object so it cannot pin an unloaded branch.
		if (!mergeGlobal) {
			for (cObj in addedClassObjs) {
				if (cObj == null || cObj.classInfo == null)
					continue;
				var globalObj = @:privateAccess runtime.global;
				if (globalObj.get(cObj.classInfo.localName) == cObj)
					globalObj.removeDynProp(cObj.classInfo.localName);
				if (globalObj.get(cObj.classInfo.qualifiedName) == cObj)
					globalObj.removeDynProp(cObj.classInfo.qualifiedName);
			}
		}

		var rootClip:SwfMovieClipInstance = null;
		try {
			rootClip = new SwfMovieClipInstance(subMovie, displayHost, subAssets.createLeaf, null, null, null, runtime, 0, null, false, null);
		} catch (clipErr:Dynamic) {
			trace('[AVM2 Loader] Warning: branch SWF root timeline init failed (${Std.string(clipErr)}), falling back to symbol-only container');
			rootClip = new SwfMovieClipInstance(subMovie, displayHost, subAssets.createLeaf, [], null, null, runtime, 0, null, false, null);
		}
		var rootPeer = runtime.objectFor(rootClip);
		var handle:LoadedBranchSwf = {
			movie: subMovie,
			assets: subAssets,
			domain: targetDomain,
			ownsDomain: ownsDomain && targetDomain != currentDomain,
			startUnit: appended.startUnit,
			endUnit: appended.endUnit,
			startScript: appended.startScript,
			endScript: appended.endScript,
			addedClasses: appended.newClasses,
			addedClassObjs: addedClassObjs,
			addedAssets: addedAssets,
			rootPeer: rootPeer
		};
		activeBranches.push(handle);
		return handle;
	}

	public inline function hasDetachedBranches():Bool {
		return detachedBranches.length > 0;
	}

	public function rootForDefinition(unit:Int):Null<SwfAvm2Object> {
		if (unit < 0 || !unitMovies.exists(unit)) return null;
		for (branch in activeBranches)
			if (unit >= branch.startUnit && unit < branch.endUnit) return branch.rootPeer;
		return unitMovies.get(unit) == runtime.movie ? documentRoot : null;
	}

	public function isDetachedUnit(unitIndex:Int):Bool {
		for (i in 0...detachedBranches.length) {
			var b = detachedBranches[i];
			if (b != null && unitIndex >= b.startUnit && unitIndex < b.endUnit)
				return true;
		}
		return false;
	}

	public function isDetachedClassName(qualifiedName:String):Bool {
		for (i in 0...detachedBranches.length) {
			var b = detachedBranches[i];
			if (b == null)
				continue;
			for (j in 0...b.addedClasses.length) {
				if (b.addedClasses[j].qualifiedName == qualifiedName)
					return true;
			}
		}
		return false;
	}

	function isDomainSharedByActiveBranch(dom:Null<SwfAvm2Domain>):Bool {
		if (dom == null)
			return false;
		for (other in activeBranches) {
			if (other != null && other.domain == dom)
				return true;
		}
		return false;
	}

	function hasActiveTimerInUnits(u0:Int, u1:Int):Bool {
		if (u0 >= u1)
			return false;
		for (t in timers) {
			if (t.cancelled)
				continue;
			if (t.timerObj != null && t.timerObj.classInfo != null && t.timerObj.classInfo.unitIndex >= u0 && t.timerObj.classInfo.unitIndex < u1)
				return true;
			if (t.closure != null && t.closure.unitIndex >= u0 && t.closure.unitIndex < u1)
				return true;
		}
		return false;
	}

	/**
	 * Called during AVM2 GC mark fixpoint: keeps a detached child-domain SWF alive as long as AS3
	 * still holds its `ApplicationDomain` (e.g. `KyoClassLoader._classes[url]`), any class/asset
	 * definition from it, or any live object/closure/frame instantiated from its ABC units.
	 */
	public function promoteLiveDetachedBranches(epoch:Int, enqueueVal:Dynamic->Void):Void {
		for (i in 0...detachedBranches.length) {
			var b = detachedBranches[i];
			if (b == null || b._liveEpoch == epoch)
				continue;
			var live = false;
			if (b.domain != null && b.domain != currentDomain) {
				if (b.domain.record._gcMark == epoch || isDomainSharedByActiveBranch(b.domain))
					live = true;
			}
			if (!live) {
				for (cObj in b.addedClassObjs) {
					if (cObj != null && cObj._gcMark == epoch) {
						live = true;
						break;
					}
				}
			}
			if (!live) {
				for (ea in b.addedAssets) {
					if (ea != null && ea.asset != null && ea.asset._gcMark == epoch) {
						live = true;
						break;
					}
				}
			}
			if (!live && b.startUnit < b.endUnit) {
				if (hasActiveTimerInUnits(b.startUnit, b.endUnit)
					|| runtime.hasStackFrameInUnits(b.startUnit, b.endUnit)
					|| runtime.hasMarkedObjectInUnits(b.startUnit, b.endUnit, epoch)) {
					live = true;
				}
			}
			if (live) {
				b._liveEpoch = epoch;
				if (b.domain != null) {
					enqueueVal(b.domain.record);
					for (_ => c in b.domain.classes)
						enqueueVal(c);
					for (_ => a in b.domain.assets)
						enqueueVal(a);
				}
				for (cObj in b.addedClassObjs)
					if (cObj != null)
						enqueueVal(cObj);
				for (ea in b.addedAssets)
					if (ea != null && ea.asset != null)
						enqueueVal(ea.asset);
				runtime.enqueueClassStaticsForClasses(b.addedClasses, enqueueVal);
			}
		}
	}

	/** Evicts detached child-domain SWFs whose `ApplicationDomain`, classes, assets, and instances are all unreachable. */
	public function reapDeadDetachedBranches(epoch:Int):Int {
		if (detachedBranches.length == 0)
			return 0;
		var deadList:Array<LoadedBranchSwf> = null;
		var writeIdx = 0;
		for (i in 0...detachedBranches.length) {
			var b = detachedBranches[i];
			if (b == null)
				continue;
			if (b._liveEpoch == epoch) {
				detachedBranches[writeIdx++] = b;
			} else {
				if (deadList == null)
					deadList = [];
				deadList.push(b);
			}
		}
		detachedBranches.resize(writeIdx);
		if (deadList == null)
			return 0;
		for (b in deadList) {
			finalizeBranchEviction(b, b.stopAndGc == true);
		}
		return deadList.length;
	}

	function finalizeBranchEviction(branch:LoadedBranchSwf, disposeUnitObjects:Bool):Void {
		var u0 = branch.startUnit;
		var u1 = branch.endUnit;
		if (disposeUnitObjects && u0 < u1) {
			runtime.disposeObjectsFromUnits(u0, u1);
		}
		for (u in u0...u1) {
			unitMovies.remove(u);
			unitDomains.remove(u);
		}
		if (branch.domain != null) {
			var sharedByOther = isDomainSharedByActiveBranch(branch.domain);
			if (!sharedByOther) {
				for (other in detachedBranches) {
					if (other != null && other != branch && other.domain == branch.domain) {
						sharedByOther = true;
						break;
					}
				}
			}
			if (branch.ownsDomain && !sharedByOther && branch.domain != currentDomain) {
				domainByRecord.remove(branch.domain.record);
				branch.domain.classes.clear();
				branch.domain.assets.clear();
			} else {
				for (cObj in branch.addedClassObjs) {
					if (cObj != null && cObj.classInfo != null) {
						if (branch.domain.classes.get(cObj.classInfo.qualifiedName) == cObj)
							branch.domain.classes.remove(cObj.classInfo.qualifiedName);
						if (branch.domain.classes.get(cObj.classInfo.localName) == cObj)
							branch.domain.classes.remove(cObj.classInfo.localName);
					}
				}
				for (ea in branch.addedAssets) {
					if (ea != null && branch.domain.assets.get(ea.name) == ea.asset)
						branch.domain.assets.remove(ea.name);
				}
			}
		}

		runtime.unregisterDynamicBranch(branch.addedClasses, branch.addedClassObjs, branch.addedAssets, branch.startScript, branch.endScript);
		runtime.module.detachAppendedRange(u0, u1, branch.startScript, branch.endScript, branch.addedClasses);

		if (branch.movie != null)
			movieAssets.remove(branch.movie);
		if (branch.assets != null)
			branch.assets.dispose();
	}

	/** Full teardown of a dynamically loaded child SWF (`Loader.unload` / `Loader.unloadAndStop` / context disposal). */
	public function unloadBranchSwf(branch:Null<LoadedBranchSwf>, stopAndGc:Bool, runGcAfter:Bool = true):Void {
		if (branch == null || !activeBranches.remove(branch))
			return;
		var u0 = branch.startUnit;
		var u1 = branch.endUnit;

		// 1. Cancel timers owned by or targeting closures/objects from the unloaded SWF units
		for (t in timers) {
			if (t.cancelled)
				continue;
			var fromBranch = false;
			if (t.timerObj != null) {
				if (t.timerObj == branch.rootPeer)
					fromBranch = true;
				else if (t.timerObj.classInfo != null && t.timerObj.classInfo.unitIndex >= u0 && t.timerObj.classInfo.unitIndex < u1)
					fromBranch = true;
			}
			if (!fromBranch && t.closure != null && t.closure.unitIndex >= u0 && t.closure.unitIndex < u1)
				fromBranch = true;
			if (fromBranch && (stopAndGc || t.timerObj == branch.rootPeer)) {
				t.cancelled = true;
				if (t.timerObj != null && t.timerObj.uiPeer != null)
					t.timerObj.uiPeer.timerRunning = false;
			}
		}

		// 2. Stop active sounds spawned by the branch SWF when unloadAndStop is requested
		if (stopAndGc && activeSoundChannels.length > 0) {
			for (chPeer in activeSoundChannels.copy()) {
				if (chPeer != null && chPeer.originUnitIndex >= u0 && chPeer.originUnitIndex < u1)
					chPeer.stopSoundChannel();
			}
		}

		// 3. Stop & dispose the Loader's own root display container immediately
		if (branch.rootPeer != null) {
			if (hoveredObj == branch.rootPeer) hoveredObj = null;
			if (pressedObj == branch.rootPeer) pressedObj = null;
			if (stageFocus == branch.rootPeer) stageFocus = null;
			var rc = branch.rootPeer.clip;
			if (stopAndGc) {
				if (!branch.rootPeer.disposed)
					branch.rootPeer.dispose();
			}
			if (rc != null && !@:privateAccess rc.disposed)
				rc.dispose();
			branch.rootPeer = null;
		}

		// 4. Child ApplicationDomains may still be held by AS3 class loaders (e.g. KyoClassLoader._classes[url])
		// after Loader.unloadAndStop(true); defer domain/ABC/asset eviction until AVM2 GC proves the domain unreachable.
		if (isDisposed || branch.domain == null || branch.domain == currentDomain) {
			finalizeBranchEviction(branch, stopAndGc);
		} else {
			branch.stopAndGc = stopAndGc;
			branch._liveEpoch = 0;
			detachedBranches.push(branch);
			@:privateAccess runtime.refMutatedSinceGc = true;
		}

		if (runGcAfter && !isDisposed && (stopAndGc || detachedBranches.length > 0)) {
			enqueueAsync(() -> {
				if (!isDisposed)
					@:privateAccess runtime.collectGarbage();
			});
		}
	}

	/** Dispose all UI GPU textures, child SWFs, timers, managed BitmapData tiles, and movie leases. */
	public function stopActiveChannels():Void {
		if (activeSoundChannels.length == 0) return;
		for (channel in activeSoundChannels.copy()) channel.stopSoundChannel();
	}

	public function dispose():Void {
		if (isDisposed)
			return;
		isDisposed = true;

		for (branch in activeBranches.copy())
			unloadBranchSwf(branch, true, false);
		activeBranches.resize(0);
		for (branch in detachedBranches.copy())
			finalizeBranchEviction(branch, true);
		detachedBranches.resize(0);

		for (t in timers)
			t.cancelled = true;
		timers.resize(0);
		asyncQueue.resize(0);
		activeBatchRoots.resize(0);

		stopActiveChannels();

		for (p in dirtyTransforms)
			if (p != null) { p.inDirtyTransforms = false; p.uiTransformDirty = false; }
		dirtyTransforms.resize(0);

		for (p in dirtyGraphics)
			if (p != null) { p.inDirtyGraphics = false; p.gfxMeshDirty = false; }
		dirtyGraphics.resize(0);

		dirtyBitmaps.resize(0);
		enterFramePeers.resize(0);
		queries.clear();
		documentRoot = null;
		onRequestSoftKeyboard = null;

		stageFocus = null;
		onAccessibilityEvent = null;
		onAccessibilityUpdate = null;
		hoveredObj = null;
		pressedObj = null;
		sharedObjects.clear();
		domainByRecord.clear();
		unitMovies.clear();
		unitDomains.clear();

		var orphanTiles:Array<IDisplayTile> = [];
		for (_ => t in managedTilesByKey)
			if (t != null) orphanTiles.push(t);
		managedTileRefs.clear();
		managedTilesByKey.clear();
		for (t in orphanTiles)
			displayHost.disposeTile(t);

		var allAssets:Array<SwfVisualAssets> = [];
		for (_ => a in movieAssets)
			if (a != null) allAssets.push(a);
		movieAssets.clear();
		for (a in allAssets)
			a.dispose();
	}

	public static function symbolForClassInMovie(m:SwfMovie, className:String):Null<SwfSymbol> {
		if (m == null || className == null)
			return null;
		var shortName = className.lastIndexOf(".") >= 0 ? className.substr(className.lastIndexOf(".") + 1) : className;
		var directId = m.symbolClasses.get(className) ?? m.symbolClasses.get(shortName);
		if (directId != null) {
			var directSym = m.symbols.get(directId);
			if (directSym != null)
				return directSym;
		}
		for (id => cname in m.classSymbols) {
			if (cname == null)
				continue;
			var tr = StringTools.trim(cname);
			if (tr == className || tr == shortName)
				return m.symbols.get(id);
		}
		var expId = m.exportedSymbols.get(className) ?? m.exportedSymbols.get(shortName);
		return expId != null ? m.symbols.get(expId) : null;
	}

	public function findMovieSymbolForClass(cls:AbcClassInfo):Null<{movie:SwfMovie, symbol:SwfSymbol}> {
		var uMovie = unitMovies.get(cls.unitIndex);
		if (uMovie != null) {
			var sym = symbolForClassInMovie(uMovie, cls.qualifiedName);
			if (sym != null)
				return {movie: uMovie, symbol: sym};
		}
		for (m => _ in movieAssets) {
			var sym = symbolForClassInMovie(m, cls.qualifiedName);
			if (sym != null)
				return {movie: m, symbol: sym};
		}
		return null;
	}

	public function instantiateSymbolDisplay(ownerMovie:SwfMovie, symbol:SwfSymbol, peer:SwfAvm2Object):Void {
		var assets = movieAssets.get(ownerMovie);
		switch (symbol.definition) {
			case TClip(_, _, _), TButton(_, _, _):
				var clip = SwfMovieClipInstance.fromSymbol(ownerMovie, symbol.characterId, displayHost, assets != null ? assets.createLeaf : null, runtime, true);
				peer.clip = clip;
				@:privateAccess runtime.bindExistingPeerToClip(clip, peer);
				var uiPeer = SwfAvm2UiPeer.ensure(this, peer, PK_CONTAINER);
				uiPeer.bindClipNode(clip.node);
				// Place frame 0 timeline children before constructor; instantiateClassInfo runs iinit then fires frame 1 script
				@:privateAccess clip.start(false, false);
			case TBitsLossless(_), TBitsLossless2(_), TBitsJPEG(_, _):
				var uiPeer = SwfAvm2UiPeer.ensure(this, peer, PK_BITMAP_DATA);
				var bmd = assets != null ? assets.bitmapFor(ownerMovie, symbol.characterId) : null;
				if (bmd != null) {
					uiPeer.initBitmapDataRgba(bmd.width, bmd.height, bmd.rawRGBA().sub(0, bmd.width * bmd.height * 4));
				} else {
					var t = assets != null ? assets.tileFor(symbol) : null;
					var tw = t != null ? Std.int(Math.max(1, t.width)) : 1;
					var th = t != null ? Std.int(Math.max(1, t.height)) : 1;
					uiPeer.initBitmapDataTile(tw, th, t);
				}
			case TShape(_, _):
				var uiPeer = SwfAvm2UiPeer.ensure(this, peer, PK_DISPLAY);
				if (assets != null) {
					var leaf = assets.createLeaf(symbol);
					if (leaf != null)
						uiPeer.containerNode.addChild(leaf);
				}
			default:
		}
	}

	/** Advance one UI frame: drain async loaders, step timers, tick timelines & ENTER_FRAME, flush dirty bitmaps. */
	public function tick(dtSeconds:Float):Void {
		if (runtime.playback.paused) return;
		runtime.advanceLogicalClock(dtSeconds * 60.0);
		drainAsyncQueue(64, progressiveFrameBudgetMs);
		if (runtime.playback.paused) return;

		var dtMs = dtSeconds * 1000.0;
		if (timers.length > 0) {
			var activeTimers = timers.copy();
			for (t in activeTimers) {
				if (runtime.playback.paused) break;
				if (t.cancelled)
					continue;
				t.elapsedMs += dtMs;
				var guard = 0;
				while (!runtime.playback.paused && !t.cancelled && t.elapsedMs >= t.delayMs && guard < 8) {
					guard++;
					t.elapsedMs -= t.delayMs;
					t.currentCount++;
					if (t.timerObj != null && t.timerObj.uiPeer != null) {
						t.timerObj.uiPeer.timerCurrentCount = t.currentCount;
						var ev = SwfAvm2UiPeer.makeEventRecord("timer", false, false);
						t.timerObj.uiPeer.dispatchEventObject(ev);
						if (t.repeatCount > 0 && t.currentCount >= t.repeatCount) {
							t.cancelled = true;
							t.timerObj.uiPeer.timerRunning = false;
							var doneEv = SwfAvm2UiPeer.makeEventRecord("timerComplete", false, false);
							t.timerObj.uiPeer.dispatchEventObject(doneEv);
						}
					} else if (t.closure != null) {
						if (!t.repeat)
							t.cancelled = true;
						@:privateAccess runtime.runScript("timer", stageObj, 0, () -> t.closure.call(t.args));
					}
				}
			}
			var w = 0;
			for (i in 0...timers.length) {
				if (!timers[i].cancelled)
					timers[w++] = timers[i];
			}
			timers.resize(w);
		}

		if (runtime.playback.paused) return;
		// Walk display hierarchy from stageObj: fire ENTER_FRAME on non-clip listeners and tick top-level SwfMovieClipInstances
		enterFrameSerial++;
		inUiClipTick = true;
		try {
			tickDisplaySubtree(stageObj, false);
		} catch (e:Dynamic) {
			inUiClipTick = false;
			throw e;
		}
		inUiClipTick = false;

		// Broadcast ENTER_FRAME to off-stage DisplayObjects with active enterFrame listeners (e.g. GreenSock TweenLite Animation.ticker)
		if (enterFramePeers.length > 0) {
			var snapPeers = enterFramePeers.copy();
			for (p in snapPeers) {
				if (runtime.playback.paused) break;
				if (p == null || p.owner == null || p.owner.disposed || !p.hasDirectListeners("enterFrame"))
					continue;
				if (p.lastEnterFrameSerial != enterFrameSerial) {
					p.lastEnterFrameSerial = enterFrameSerial;
					var ev = SwfAvm2UiPeer.makeEventRecord("enterFrame", false, false);
					p.dispatchDirectOnly(ev, p.owner);
				}
			}
			var ew = 0;
			for (i in 0...enterFramePeers.length) {
				var ep = enterFramePeers[i];
				if (ep != null && ep.owner != null && !ep.owner.disposed && ep.hasDirectListeners("enterFrame"))
					enterFramePeers[ew++] = ep;
			}
			enterFramePeers.resize(ew);
		}

		if (progressiveFrameBudgetMs <= 0.0)
			drainAsyncQueue(32);
		if (runtime.playback.paused) return;
		queries.render();

		if (dirtyTransforms.length > 0)
			flushDirtyTransformsSlow();
		if (dirtyGraphics.length > 0)
			flushDirtyGraphicsSlow();
		if (dirtyBitmaps.length > 0) {
			for (bmPeer in dirtyBitmaps)
				bmPeer.refreshBitmapImage();
			dirtyBitmaps.resize(0);
		}
	}

	function walkPlacedChildDynamicSubtrees(parentClip:SwfMovieClipInstance):Void {
		for (cClip in parentClip.placedChildClips()) {
			var cPeer = SwfAvm2TimelineHost.fastPeer(runtime, cClip);
			if (cPeer != null && !cPeer.disposed && cPeer.uiPeer != null) {
				cPeer.uiPeer.lastEnterFrameSerial = enterFrameSerial;
				if (cPeer.uiPeer.children.length > 0)
					tickDisplaySubtree(cPeer, true);
			}
			walkPlacedChildDynamicSubtrees(cClip);
		}
	}

	function tickDisplaySubtree(obj:SwfAvm2Object, insideTickedClip:Bool):Void {
		if (obj == null || obj.disposed)
			return;
		var peer = obj.uiPeer;
		var hasClip = obj.clip != null && !@:privateAccess obj.clip.disposed;
		if (hasClip && !insideTickedClip) {
			if (peer != null)
				peer.lastEnterFrameSerial = enterFrameSerial;
			// SwfMovieClipInstance.tick() fires runtime.onEnterFrame(clip) + timeline children + frame advance
			@:privateAccess runtime.runScript("clipTick", obj, obj.clip.currentFrame + 1, () -> obj.clip.tick());
		} else if (!hasClip && peer != null && peer.hasDirectListeners("enterFrame")) {
			peer.lastEnterFrameSerial = enterFrameSerial;
			var ev = SwfAvm2UiPeer.makeEventRecord("enterFrame", false, false);
			peer.dispatchDirectOnly(ev, obj);
		}
		if (hasClip) {
			walkPlacedChildDynamicSubtrees(obj.clip);
		}
		if (peer != null && peer.children.length > 0) {
			// A prefix of inert leaves cannot run script or mutate the list. As soon
			// as a child can dispatch, snapshot the rest before invoking it. A handler
			// may remove siblings or add listeners to a previously inert sibling.
			var children = peer.children;
			var first = 0;
			while (first < children.length) {
				var leaf = children[first];
				if (leaf != null && !leaf.disposed && leaf.uiPeer != null && leaf.uiPeer.parentObj == obj
					&& (leaf.clip != null || leaf.uiPeer.children.length != 0 || @:privateAccess leaf.uiPeer._listeners != null))
					break;
				first++;
			}
			if (first == children.length) return;
			var snap = first == 0 ? children.copy() : children.slice(first);
			for (ch in snap) {
				if (ch != null && !ch.disposed && ch.uiPeer != null && ch.uiPeer.parentObj == obj) {
					// Dynamically addChild()-ed children are NOT in clip.placedChildClips(), so always tick them!
					tickDisplaySubtree(ch, false);
				}
			}
		}
	}

	public function updatePointer(mx:Float, my:Float, isDown:Bool, isPressed:Bool, isReleased:Bool, wheelDelta:Float):Void {
		if (runtime.playback.paused) return;
		this.mouseX = mx;
		this.mouseY = my;
		if (pointerInterestCount == 0 && queries.activeDragCount == 0) {
			lastMouseX = mx;
			lastMouseY = my;
			return;
		}
		queries.move(-1, mx, my);
		queries.move(0, mx, my);
		var moved = (mx != lastMouseX || my != lastMouseY);
		lastMouseX = mx;
		lastMouseY = my;

		var hit = hitTestDisplay(stageObj, mx, my);
		if (hit == null)
			hit = stageObj;

		if (hit != hoveredObj) {
			var prev = hoveredObj;
			hoveredObj = hit;
			if (prev != null && !prev.disposed) {
				updateButtonVisual(prev, 0);
				if (!prev.disposed && prev.uiPeer != null)
					prev.uiPeer.dispatchEventObject(makeMouseEvent("mouseOut", true, mx, my, isDown, 0, prev));
				if (!prev.disposed && prev.uiPeer != null)
					prev.uiPeer.dispatchEventObject(makeMouseEvent("rollOut", false, mx, my, isDown, 0, prev));
			}
			if (hit != null && !hit.disposed) {
				updateButtonVisual(hit, isDown ? 2 : 1);
				if (!hit.disposed && hit.uiPeer != null)
					hit.uiPeer.dispatchEventObject(makeMouseEvent("mouseOver", true, mx, my, isDown, 0, hit));
				if (!hit.disposed && hit.uiPeer != null)
					hit.uiPeer.dispatchEventObject(makeMouseEvent("rollOver", false, mx, my, isDown, 0, hit));
			}
		}

		if (moved && hit != null && !hit.disposed && hit.uiPeer != null) {
			hit.uiPeer.dispatchEventObject(makeMouseEvent("mouseMove", true, mx, my, isDown, 0, hit));
			if (isDown) {
				if (!hit.disposed && hit.uiPeer != null)
					hit.uiPeer.dispatchEventObject(makeTouchEvent("touchMove", true, mx, my, hit));
				if (hit != stageObj && (hit.disposed || hit.uiPeer == null || !hit.uiPeer.isOnStage()) && stageObj != null && stageObj.uiPeer != null)
					stageObj.uiPeer.dispatchEventObject(makeTouchEvent("touchMove", false, mx, my, stageObj));
			}
		}

		if (isPressed && hit != null && !hit.disposed) {
			pressedObj = hit;
			stageFocus = hit;
			updateButtonVisual(hit, 2);
			if (!hit.disposed && hit.uiPeer != null)
				hit.uiPeer.dispatchEventObject(makeMouseEvent("mouseDown", true, mx, my, true, 0, hit));
			if (!hit.disposed && hit.uiPeer != null)
				hit.uiPeer.dispatchEventObject(makeTouchEvent("touchBegin", true, mx, my, hit));
		}

		if (isReleased) {
			if (hit != null && !hit.disposed) {
				updateButtonVisual(hit, hit == hoveredObj ? 1 : 0);
				if (!hit.disposed && hit.uiPeer != null)
					hit.uiPeer.dispatchEventObject(makeMouseEvent("mouseUp", true, mx, my, false, 0, hit));
				if (hit != stageObj && (hit.disposed || hit.uiPeer == null || !hit.uiPeer.isOnStage()) && stageObj != null && stageObj.uiPeer != null)
					stageObj.uiPeer.dispatchEventObject(makeMouseEvent("mouseUp", false, mx, my, false, 0, stageObj));
				if (!hit.disposed && hit.uiPeer != null)
					hit.uiPeer.dispatchEventObject(makeTouchEvent("touchEnd", true, mx, my, hit));
				if (hit != stageObj && (hit.disposed || hit.uiPeer == null || !hit.uiPeer.isOnStage()) && stageObj != null && stageObj.uiPeer != null)
					stageObj.uiPeer.dispatchEventObject(makeTouchEvent("touchEnd", false, mx, my, stageObj));
			}
			if (pressedObj != null && !pressedObj.disposed && hit != null) {
				var clickTarget = commonInteractiveTarget(pressedObj, hit);
				if (clickTarget != null && !clickTarget.disposed && clickTarget.uiPeer != null) {
					clickTarget.uiPeer.dispatchEventObject(makeMouseEvent("click", true, mx, my, false, 0, clickTarget));
					if (!clickTarget.disposed && clickTarget.uiPeer != null)
						clickTarget.uiPeer.dispatchEventObject(makeTouchEvent("touchTap", true, mx, my, clickTarget));
				}
			}
			pressedObj = null;
		}

		if (wheelDelta != 0.0 && hit != null && !hit.disposed && hit.uiPeer != null) {
			hit.uiPeer.dispatchEventObject(makeMouseEvent("mouseWheel", true, mx, my, isDown, Std.int(wheelDelta), hit));
		}
	}

	public function dispatchKey(keyCode:Int, isDown:Bool, charCode:Int = 0, shift:Bool = false, ctrl:Bool = false, alt:Bool = false):Void {
		if (runtime.playback.paused) return;
		var target:SwfAvm2Object = Std.downcast(stageFocus, SwfAvm2Object);
		if (target == null || target.disposed || target.uiPeer == null || !target.uiPeer.isOnStage())
			target = stageObj;
		var ev = SwfAvm2UiPeer.makeEventRecord(isDown ? "keyDown" : "keyUp", true, true, ["KeyboardEvent", "flash.events.KeyboardEvent"]);
		ev.values.set("keyCode", keyCode);
		ev.values.set("charCode", charCode != 0 ? charCode : keyCode);
		ev.values.set("keyLocation", 0);
		ev.values.set("shiftKey", shift);
		ev.values.set("ctrlKey", ctrl);
		ev.values.set("altKey", alt);
		target.uiPeer.dispatchEventObject(ev);
	}

	static function updateButtonVisual(obj:Null<SwfAvm2Object>, state:Int):Void {
		var cur = obj;
		while (cur != null) {
			if (cur.clip != null && cur.clip.isSimpleButton) {
				cur.clip.setButtonState(state);
				return;
			}
			cur = cur.uiPeer != null ? cur.uiPeer.parentObj : (cur.clip != null && cur.clip.parentClip != null ? cur.runtime.objectFor(cur.clip.parentClip) : null);
		}
	}

	static function commonInteractiveTarget(a:SwfAvm2Object, b:SwfAvm2Object):Null<SwfAvm2Object> {
		if (a == b)
			return b;
		var ancestorsA:Array<SwfAvm2Object> = [];
		var cur:Null<SwfAvm2Object> = a;
		while (cur != null) {
			ancestorsA.push(cur);
			cur = SwfAvm2UiPeer.parentOf(cur);
		}
		cur = b;
		while (cur != null) {
			if (ancestorsA.indexOf(cur) >= 0)
				return cur;
			cur = SwfAvm2UiPeer.parentOf(cur);
		}
		return null;
	}

	function makeTouchEvent(type:String, bubbles:Bool, sx:Float, sy:Float, target:SwfAvm2Object, touchPointID:Int = 0):SwfAvm2Record {
		flushDirtyTransforms();
		var ev = SwfAvm2UiPeer.makeEventRecord(type, bubbles, false, ["TouchEvent", "flash.events.TouchEvent"]);
		ev.values.set("touchPointID", touchPointID);
		ev.values.set("isPrimaryTouchPoint", touchPointID == 0);
		ev.values.set("stageX", sx);
		ev.values.set("stageY", sy);
		var node = SwfAvm2UiPeer.displayNodeOf(target);
		var loc = node != null ? tryGlobalToLocal(node, sx, sy) : null;
		ev.values.set("localX", loc != null ? loc.x : sx);
		ev.values.set("localY", loc != null ? loc.y : sy);
		ev.values.set("ctrlKey", false);
		ev.values.set("altKey", false);
		ev.values.set("shiftKey", false);
		return ev;
	}

	function makeMouseEvent(type:String, bubbles:Bool, sx:Float, sy:Float, btnDown:Bool, delta:Int, target:SwfAvm2Object):SwfAvm2Record {
		flushDirtyTransforms();
		var ev = SwfAvm2UiPeer.makeEventRecord(type, bubbles, false, ["MouseEvent", "flash.events.MouseEvent"]);
		ev.values.set("stageX", sx);
		ev.values.set("stageY", sy);
		var node = SwfAvm2UiPeer.displayNodeOf(target);
		var loc = node != null ? tryGlobalToLocal(node, sx, sy) : null;
		ev.values.set("localX", loc != null ? loc.x : sx);
		ev.values.set("localY", loc != null ? loc.y : sy);
		ev.values.set("buttonDown", btnDown);
		ev.values.set("delta", delta);
		ev.values.set("ctrlKey", false);
		ev.values.set("altKey", false);
		ev.values.set("shiftKey", false);
		return ev;
	}

	function hitTestDisplay(obj:SwfAvm2Object, sx:Float, sy:Float):Null<SwfAvm2Object> {
		if (dirtyTransforms.length > 0)
			flushDirtyTransformsSlow();
		if (obj == null || obj.disposed)
			return null;
		var peer = obj.uiPeer;
		var node = SwfAvm2UiPeer.displayNodeOf(obj);
		if (node != null && (!node.visible || node.alpha <= 0.001))
			return null;
		if (node != null && (Math.abs(node.scaleX) < 1e-6 || Math.abs(node.scaleY) < 1e-6))
			return null;
		if (peer != null && peer.scrollRect != null) {
			var lp = node != null ? tryGlobalToLocal(node, sx, sy) : {x: sx, y: sy};
			if (lp == null) return null;
			var sr = peer.scrollRect;
			if (lp.x < sr.gx || lp.y < sr.gy || lp.x > sr.gx + sr.gw || lp.y > sr.gy + sr.gh)
				return null;
		}

		var allowChildren = peer == null || peer.mouseChildren;
		var allowSelf = peer == null || peer.mouseEnabled;

		// 1. Check dynamically added children in reverse z-order (when mouseChildren=false, child geometry hits resolve to `obj`)
		if (peer != null && peer.children.length > 0) {
			var i = peer.children.length - 1;
			while (i >= 0) {
				var ch = peer.children[i--];
				var h = hitTestDisplay(ch, sx, sy);
				if (h != null)
					return !allowChildren ? (allowSelf ? obj : null) : h;
			}
		}

		// 2. Check timeline placed child clips in reverse z-order
		if (obj.clip != null && !@:privateAccess obj.clip.disposed) {
			if (!obj.clip.isSimpleButton) {
				var placed = obj.clip.placedChildClips();
				var j = placed.length - 1;
				while (j >= 0) {
					var cClip = placed[j--];
					var cObj = obj.runtime.objectFor(cClip);
					if (cObj != null) {
						SwfAvm2UiPeer.ensure(this, cObj, PK_CONTAINER);
						var h2 = hitTestDisplay(cObj, sx, sy);
						if (h2 != null)
							return !allowChildren ? (allowSelf ? obj : null) : h2;
					}
				}
			}
			if (allowSelf && obj != stageObj) {
				var b = obj.clip.sceneBounds();
				if (b != null && !b.isEmpty() && sx >= b.xMin && sx <= b.xMax && sy >= b.yMin && sy <= b.yMax)
					return obj;
			}
		}

		// 3. Check Bitmap / TextField / Graphics own bounds
		if (allowSelf && peer != null && obj != stageObj) {
			if (peer.kind == PK_BITMAP && obj.clip == null && peer.children.length == 0 && @:privateAccess peer.gfxBounds == null) {
				var data = peer.bitmapDataObj != null ? peer.bitmapDataObj.uiPeer : null;
				if (data == null || node == null || data.bmdWidth <= 0 || data.bmdHeight <= 0)
					return null;
				var point = tryGlobalToLocal(node, sx, sy);
				return point != null && point.x >= 0 && point.x <= data.bmdWidth && point.y >= 0 && point.y <= data.bmdHeight
					? obj : null;
			}
			var lb = peer.localContentBounds();
			if (lb != null && !lb.isEmpty() && node != null) {
				var lp2 = tryGlobalToLocal(node, sx, sy);
				if (lp2 != null && lp2.x >= lb.xMin && lp2.x <= lb.xMax && lp2.y >= lb.yMin && lp2.y <= lb.yMax)
					return obj;
			}
		}
		return null;
	}

	static final pointerLocalScratch = {x: 0.0, y: 0.0};

	static function tryGlobalToLocal(node:IDisplayNode, sx:Float, sy:Float):Null<{x:Float, y:Float}> {
		var fast:Null<IDisplayNodeTransformSink> = Std.isOfType(node, IDisplayNodeTransformSink) ? cast node : null;
		if (fast != null)
			return fast.globalToLocalInto(sx, sy, pointerLocalScratch) ? pointerLocalScratch : null;
		try {
			var p = node.globalToLocal(sx, sy);
			if (p == null || !Math.isFinite(p.x) || !Math.isFinite(p.y))
				return null;
			pointerLocalScratch.x = p.x;
			pointerLocalScratch.y = p.y;
			return pointerLocalScratch;
		} catch (_:Dynamic) {
			return null;
		}
	}
}

/**
 * Lazy Flash Display / EventDispatcher / Graphics / BitmapData / TextField / Loader / URLLoader / Timer peer
 * attached only to UI `SwfAvm2Object`s (fighter rollback objects keep `uiPeer == null`).
 */
class SwfAvm2UiPeer {
	public var ctx:Null<SwfAvm2UiContext>;
	public final owner:SwfAvm2Object;
	public var kind:UiPeerKind;

	public var containerNode:Null<IDisplayObject> = null;
	public var leafNode:Null<IDisplayNode> = null;
	var ownsContainerNode:Bool = false;
	public var parentObj:Null<SwfAvm2Object> = null;
	public final children:Array<SwfAvm2Object> = [];
	public var lastEnterFrameSerial:Int = 0;

	public var instName:String = "";
	public var buttonMode:Bool = false;
	var accessibility:SwfAvm2Accessibility;
	public var useHandCursor:Bool = true;
	public var mouseEnabled:Bool = true;
	public var mouseChildren:Bool = true;
	public var tabEnabled:Bool = false;
	public var tabChildren:Bool = true;
	public var doubleClickEnabled:Bool = false;
	public var cacheAsBitmap:Bool = false;
	public var maskObj:Null<SwfAvm2Object> = null;
	public var scrollRect:Null<SwfAvm2Record> = null;
	var scrollOffsetX:Float = 0.0;
	var scrollOffsetY:Float = 0.0;
	public var soundTransformRec:Null<SwfAvm2Record> = null;
	public var transformRec:Null<SwfAvm2Record> = null;
	public var colorTransformRec:Null<SwfAvm2Record> = null;
	public var loaderInfoObj:Null<SwfAvm2Object> = null;

	// Fast unboxed DisplayObject transform state (for pure AS3 DisplayObjects without timeline clip/existingNode)
	public var useFastUiTransform:Bool = false;
	public var uiX:Float = 0.0;
	public var uiY:Float = 0.0;
	public var uiScaleX:Float = 1.0;
	public var uiScaleY:Float = 1.0;
	public var uiRotationDeg:Float = 0.0;
	public var uiAlpha:Float = 1.0;
	public var uiVisible:Bool = true;
	public var uiTransformDirty:Bool = false;
	public var inDirtyTransforms:Bool = false;
	public var cachedRotDeg:Float = 0.0;
	public var cachedCos:Float = 1.0;
	public var cachedSin:Float = 0.0;
	public var hasOwnStageListeners:Bool = false;
	public var subtreeStageListeners:Int = 0;

	// Graphics peer state
	static final _scratchBounds:Bounds = new Bounds();
	var graphicsObj:Null<SwfAvm2Object> = null;
	var graphicsMeshNode:Null<IDisplayNode> = null;
	public var gfxMeshDirty:Bool = false;
	public var inDirtyGraphics:Bool = false;
	var _methodCache:Null<Map<String, SwfAvm2Function>> = null;
	final graphicsBatches:Array<MeshBatch> = [];
	final gfxBitmapRefs:Array<SwfAvm2Object> = [];
	var gfxFillActive:Bool = false;
	var gfxFillColor:Int = 0x000000;
	var gfxFillAlpha:Float = 1.0;
	var shaderFill:Null<SwfAvm2Record>;
	var gfxFillTile:Null<IDisplayTile> = null;
	var gfxFillBitmapObj:Null<SwfAvm2Object> = null;
	var lineFill:Null<SwfAvm2Record>;
	var gfxLineThickness:Float = 0.0;
	var gfxLineColor:Int = 0x000000;
	var gfxLineAlpha:Float = 0.0;
	var gfxPenX:Float = 0.0;
	var gfxPenY:Float = 0.0;
	var gfxBounds:Null<Bounds> = null;

	// Bitmap & BitmapData state
	public var bitmapImage:Null<IImage> = null;
	public var bitmapOverlayText:Null<IDisplayText> = null;
	public var bitmapDataObj:Null<SwfAvm2Object> = null;
	public var bitmapSmoothing:Bool = false;
	var retainedBitmapTile:Null<IDisplayTile> = null;
	public var bmdWidth:Int = 0;
	public var bmdHeight:Int = 0;
	public var bmdTransparent:Bool = true;
	public var bmdRgba:Null<Bytes> = null;
	public var bmdTile:Null<IDisplayTile> = null;
	public var bmdTileDirty:Bool = false;
	var bitmapLocked:Bool = false;
	var bitmapPending:Bool = false;
	public var bmdDrawnText:Null<{text:String, color:Int, size:Float, align:String, width:Float, height:Float, wordWrap:Bool, tx:Float, ty:Float}> = null;
	public var bmdTextGlow:Null<{color:Int, radius:Float, alpha:Float}> = null;
	public final bitmapUsers:Array<SwfAvm2UiPeer> = [];

	// TextField state
	public var displayText:Null<IDisplayText> = null;
	public var layoutLine:Null<SwfAvm2TextLine>;
	var textLines:SwfAvm2TextLines;
	function layoutLines():SwfAvm2TextLines {
		if (textLines == null) textLines = new SwfAvm2TextLines(this);
		return textLines;
	}
	public var defaultTextFormatRec:Null<SwfAvm2Record> = null;
	public var currentTextFormatRec:Null<SwfAvm2Record> = null;
	public var tfAutoSize:String = "none";
	public var tfType:String = "dynamic";
	public var tfMultiline:Bool = false;
	public var tfSelectable:Bool = false;
	public var tfBorder:Bool = false;
	public var tfBorderColor:Int = 0x000000;
	public var tfBackground:Bool = false;
	public var tfBackgroundColor:Int = 0xFFFFFF;
	public var tfEmbedFonts:Bool = false;
	public var selectionStart:Int = 0;
	var selectionEnd:Int = 0;
	var tfPlainText:String = "";
	var tfTextColor:Int = 0xFFFFFF;
	var tfWordWrap:Bool = false;
	var tfHtmlText:String = "";
	var inlineImages:Null<Map<String,SwfAvm2Object>>;

	// Loader & LoaderInfo & URLLoader state
	public var loaderContent:Dynamic = null;
	public var loaderAppDomain:Null<SwfAvm2Record> = null;
	public var loaderBytes:Null<SwfAvm2ByteArray> = null;
	public var loaderBytesLoaded:Int = 0;
	public var loaderBytesTotal:Int = 0;
	public var loaderUrl:String = "";
	public var loaderWidth:Float = 800.0;
	public var loaderHeight:Float = 600.0;
	public var uncaughtErrorEventsObj:Null<SwfAvm2Object> = null;
	public var urlDataFormat:String = "text";
	public var urlData:Dynamic = null;
	var transfer:SwfAvm2UrlTransfer;
	var loadedBranch:Null<LoadedBranchSwf> = null;
	var loadedBitmapDataObj:Null<SwfAvm2Object> = null;
	var _unloadingLoader:Bool = false;

	// Timer state
	public var timerDelay:Float = 100.0;
	public var timerRepeatCount:Int = 0;
	public var timerCurrentCount:Int = 0;
	public var timerRunning:Bool = false;

	// Sound state
	public var soundUrl:String = "";
	var pcm:Null<SwfAvm2Pcm>;
	public var soundVolume:Float = 1.0;
	public var soundStopFn:Null<Void->Void> = null;
	public var originUnitIndex:Int = -1;

	public function stopSoundChannel():Void {
		if (ctx != null)
			ctx.activeSoundChannels.remove(this);
		if (soundStopFn != null) {
			var fn = soundStopFn;
			soundStopFn = null;
			fn();
		}
	}

	// Timeline named EditText / Shape wrappers cache
	var _namedUiWrappers:Null<Map<String, SwfAvm2Object>> = null;

	// Unified EventDispatcher table + 1-entry inline listener list cache
	var _listeners:Null<Map<String, Array<UiEventListenerEntry>>> = null;
	var pointerListenerCount:Int = 0;
	var pointerButtonCounted:Bool = false;
	var _listenerMutGen:Int = 0;
	var _cachedEvType:String = "";
	var _cachedEvList:Null<Array<UiEventListenerEntry>> = null;
	var _cachedEvGen:Int = -1;
	var _hasEventRecordMethodsAttached:Bool = false;

	static var nextAutoInstId:Int = 1;

	public function new(ctx:Null<SwfAvm2UiContext>, owner:SwfAvm2Object, kind:UiPeerKind, ?existingNode:IDisplayNode) {
		this.ctx = ctx;
		this.owner = owner;
		this.kind = kind;
		this.pointerButtonCounted = owner != null && owner.clip != null && owner.clip.isSimpleButton;
		if (ctx != null && pointerButtonCounted) ctx.pointerInterestCount++;
		if (kind == PK_URL_LOADER) transfer = new SwfAvm2UrlTransfer(this, false);
		var autoId = (owner != null && owner.runtime != null) ? owner.runtime.nextUiInstId++ : nextAutoInstId++;
		this.instName = 'instance$autoId';
		if (owner.clip != null) {
			this.containerNode = owner.clip.node;
			if (owner.clip.placedName != null)
				this.instName = owner.clip.placedName;
		} else if (existingNode != null) {
			var asObj = Std.downcast(existingNode, IDisplayObject);
			if (asObj != null)
				this.containerNode = asObj;
			else
				this.leafNode = existingNode;
		} else if (kind == PK_CONTAINER || kind == PK_DISPLAY || kind == PK_BITMAP || kind == PK_TEXT || kind == PK_LOADER) {
			this.useFastUiTransform = true;
			if (ctx != null) {
				this.containerNode = ctx.createDisplayRoot();
				this.ownsContainerNode = this.containerNode != null;
			if (kind == PK_TEXT) {
				this.displayText = ctx.createDisplayText(this.containerNode);
				if (this.displayText != null) {
					this.displayText.fieldWidth = 100.0;
					this.displayText.fieldHeight = 24.0;
					this.displayText.fontSize = 14.0;
					this.displayText.textColor = 0xFFFFFF;
				}
				} else if (kind == PK_BITMAP) {
					this.bitmapImage = ctx.createDisplayImage(null, this.containerNode);
				}
			}
		}
		owner.refreshIcGuardKey();
		#if hl
		if (owner.jitHdr != null)
			owner.refreshJitHeader();
		#end
	}

	function adjustSubtreeStageListeners(delta:Int):Void {
		if (delta == 0)
			return;
		var cur:Null<SwfAvm2UiPeer> = this;
		var guard = 0;
		while (cur != null && guard++ < 128) {
			cur.subtreeStageListeners += delta;
			if (cur.subtreeStageListeners < 0)
				cur.subtreeStageListeners = 0;
			cur = cur.parentObj != null ? cur.parentObj.uiPeer : null;
		}
	}

	inline function syncOwnStageListenersFlag():Void {
		var nowHas = hasDirectListeners("addedToStage") || hasDirectListeners("removedFromStage");
		if (nowHas != hasOwnStageListeners) {
			hasOwnStageListeners = nowHas;
			adjustSubtreeStageListeners(nowHas ? 1 : -1);
		}
	}

	public function attachContext(newCtx:SwfAvm2UiContext):Void {
		if (newCtx == null || this.ctx == newCtx)
			return;
		this.ctx = newCtx;
		newCtx.pointerInterestCount += pointerListenerCount;
		if (pointerButtonCounted) newCtx.pointerInterestCount++;
		if (owner._nativeFnCache != null)
			owner._nativeFnCache.clear();
		if (_methodCache != null)
			_methodCache.clear();
		if (owner.clip == null && this.containerNode == null && this.leafNode == null
			&& (kind == PK_CONTAINER || kind == PK_DISPLAY || kind == PK_BITMAP || kind == PK_TEXT || kind == PK_LOADER)) {
			this.containerNode = newCtx.createDisplayRoot();
			this.ownsContainerNode = this.containerNode != null;
			if (kind == PK_TEXT) {
				this.displayText = newCtx.createDisplayText(this.containerNode);
				if (this.displayText != null) {
					this.displayText.fieldWidth = 100.0;
					this.displayText.fieldHeight = 24.0;
					this.displayText.fontSize = 14.0;
					this.displayText.textColor = 0xFFFFFF;
				}
			} else if (kind == PK_BITMAP) {
				this.bitmapImage = newCtx.createDisplayImage(null, this.containerNode);
			}
		}
		if (useFastUiTransform && uiTransformDirty && !inDirtyTransforms) {
			inDirtyTransforms = true;
			newCtx.dirtyTransforms.push(this);
		}
		if (gfxMeshDirty && !inDirtyGraphics) {
			inDirtyGraphics = true;
			newCtx.dirtyGraphics.push(this);
		}
		if (hasDirectListeners("enterFrame") && !newCtx.enterFramePeers.contains(this))
			newCtx.enterFramePeers.push(this);
		if (hasDirectListeners("render") && !newCtx.queries.renderPeers.contains(this))
			newCtx.queries.renderPeers.push(this);
	}

	public static function ensure(ctx:Null<SwfAvm2UiContext>, obj:SwfAvm2Object, defaultKind:UiPeerKind = PK_DISPATCHER):SwfAvm2UiPeer {
		var activeCtx = ctx != null ? ctx : (obj != null && obj.runtime != null ? obj.runtime.uiContext : null);
		if (obj.uiPeer != null) {
			if (activeCtx != null && obj.uiPeer.ctx == null)
				obj.uiPeer.attachContext(activeCtx);
			return obj.uiPeer;
		}
		var inferred = inferKindForObject(obj, defaultKind);
		var p = new SwfAvm2UiPeer(activeCtx, obj, inferred);
		obj.uiPeer = p;
		return p;
	}

	public static function inferKindForObject(obj:SwfAvm2Object, fallback:UiPeerKind = PK_DISPATCHER):UiPeerKind {
		if (obj.clip != null)
			return PK_CONTAINER;
		var cn = obj.className;
		if (cn == "flash.display.Stage" || cn == "Stage")
			return PK_STAGE;
		if (cn == "flash.display.Loader" || cn == "Loader" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.display.Loader")))
			return PK_LOADER;
		if (cn == "flash.display.LoaderInfo" || cn == "LoaderInfo")
			return PK_LOADER_INFO;
		if (cn == "flash.display.Bitmap" || cn == "Bitmap" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.display.Bitmap")))
			return PK_BITMAP;
		if (cn == "flash.display.BitmapData" || cn == "BitmapData" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.display.BitmapData")))
			return PK_BITMAP_DATA;
		if (cn == "flash.text.TextField" || cn == "TextField" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.text.TextField")))
			return PK_TEXT;
		if (cn == "flash.display.Graphics" || cn == "Graphics")
			return PK_GRAPHICS;
		if (cn == "flash.display.Shape" || cn == "Shape" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.display.Shape")))
			return PK_DISPLAY;
		if (cn == "flash.display.Sprite" || cn == "Sprite" || cn == "flash.display.MovieClip" || cn == "MovieClip"
			|| cn == "flash.display.SimpleButton" || cn == "SimpleButton" || cn == "flash.display.DisplayObjectContainer"
			|| (obj.classInfo != null && (obj.classInfo.isSubtypeOf("flash.display.DisplayObjectContainer") || obj.classInfo.isSubtypeOf("flash.display.SimpleButton"))))
			return PK_CONTAINER;
		if (cn == "flash.net.URLStream" || cn == "URLStream" || cn == "flash.net.URLLoader" || cn == "URLLoader" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.net.URLLoader")))
			return PK_URL_LOADER;
		if (cn == "flash.utils.Timer" || cn == "Timer" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.utils.Timer")))
			return PK_TIMER;
		if (cn == "flash.media.Sound" || cn == "Sound" || (obj.classInfo != null && obj.classInfo.isSubtypeOf("flash.media.Sound")))
			return PK_SOUND;
		if (cn == "flash.media.SoundChannel" || cn == "SoundChannel")
			return PK_SOUND_CHANNEL;
		return fallback;
	}

	public function bindClipNode(node:IDisplayObject):Void {
		useFastUiTransform = false;
		uiTransformDirty = false;
		if (ownsContainerNode && containerNode != null && containerNode != node)
			containerNode.dispose();
		ownsContainerNode = false;
		containerNode = node;
	}

	public inline function markUiTransformDirty():Void {
		uiTransformDirty = true;
		if (ctx != null && !inDirtyTransforms) {
			inDirtyTransforms = true;
			ctx.dirtyTransforms.push(this);
		}
	}

	public function flushOwnTransform():Void {
		if (!uiTransformDirty)
			return;
		uiTransformDirty = false;
		if (!useFastUiTransform)
			return;
		var node:IDisplayNode = containerNode != null ? containerNode : leafNode;
		if (node == null)
			return;
		node.scaleX = uiScaleX;
		node.scaleY = uiScaleY;
		if (scrollRect != null) {
			scrollOffsetX = -scrollRect.gx * uiScaleX;
			scrollOffsetY = -scrollRect.gy * uiScaleY;
			node.setScrollRect(scrollRect.gx, scrollRect.gy, scrollRect.gw, scrollRect.gh);
		} else if (scrollOffsetX != 0.0 || scrollOffsetY != 0.0) {
			scrollOffsetX = 0.0;
			scrollOffsetY = 0.0;
			node.clearScrollRect();
		}
		node.x = uiX + scrollOffsetX;
		node.y = uiY + scrollOffsetY;
		node.rotation = uiRotationDeg * (Math.PI / 180.0);
		node.alpha = uiAlpha;
		node.visible = uiVisible;
	}

	public static inline function displayNodeOf(obj:Null<SwfAvm2Object>):Null<IDisplayNode> {
		if (obj == null || obj.disposed)
			return null;
		if (obj.clip != null)
			return obj.clip.node;
		if (obj.uiPeer != null)
			return obj.uiPeer.containerNode != null ? obj.uiPeer.containerNode : obj.uiPeer.leafNode;
		return null;
	}

	public static function parentOf(obj:Null<SwfAvm2Object>):Null<SwfAvm2Object> {
		if (obj == null)
			return null;
		if (obj.uiPeer != null && obj.uiPeer.parentObj != null)
			return obj.uiPeer.parentObj;
		if (obj.clip != null && obj.clip.parentClip != null)
			return obj.runtime.objectFor(obj.clip.parentClip);
		return null;
	}

	public function isOnStage():Bool {
		if (ctx == null)
			return false;
		var cur:Null<SwfAvm2Object> = owner;
		var guard = 0;
		while (cur != null && guard++ < 128) {
			if (cur == ctx.stageObj)
				return true;
			cur = parentOf(cur);
		}
		return false;
	}

	public function isDisplayPeer():Bool {
		return kind == PK_STAGE || kind == PK_CONTAINER || kind == PK_DISPLAY || kind == PK_BITMAP || kind == PK_TEXT || kind == PK_LOADER || owner.clip != null;
	}

	// ---- BitmapData RGBA & Tile management ----

	public function initBitmapDataBlank(w:Int, h:Int, transparent:Bool = true, fillColor:Int = 0xFFFFFFFF):Void {
		bmdWidth = w < 1 ? 1 : (w > 4096 ? 4096 : w);
		bmdHeight = h < 1 ? 1 : (h > 4096 ? 4096 : h);
		bmdTransparent = transparent;
		var total = bmdWidth * bmdHeight * 4;
		bmdRgba = Bytes.alloc(total);
		var a = transparent ? ((fillColor >>> 24) & 0xFF) : 0xFF;
		var r = (fillColor >>> 16) & 0xFF;
		var g = (fillColor >>> 8) & 0xFF;
		var b = fillColor & 0xFF;
		if (r != 0 || g != 0 || b != 0 || a != 0) {
			var i = 0;
			while (i < total) {
				bmdRgba.set(i, r);
				bmdRgba.set(i + 1, g);
				bmdRgba.set(i + 2, b);
				bmdRgba.set(i + 3, a);
				i += 4;
			}
		}
		bmdTileDirty = true;
	}

	public function initBitmapDataRgba(w:Int, h:Int, rgba:Bytes):Void {
		bmdWidth = w < 1 ? 1 : w;
		bmdHeight = h < 1 ? 1 : h;
		bmdTransparent = true;
		bmdRgba = rgba;
		bmdTileDirty = true;
	}

	public function initBitmapDataTile(w:Int, h:Int, tile:Null<IDisplayTile>):Void {
		bmdWidth = w < 1 ? 1 : w;
		bmdHeight = h < 1 ? 1 : h;
		bmdTransparent = true;
		bmdTile = tile;
		bmdTileDirty = false;
	}

	public function getBitmapDataTile():Null<IDisplayTile> {
		if (ctx == null)
			return bmdTile;
		if ((bmdTile == null || bmdTileDirty) && bmdRgba != null && bmdWidth > 0 && bmdHeight > 0) {
			if (bmdTile != null)
				ctx.releaseManagedTile(bmdTile);
			bmdTile = ctx.createDisplayRgba(bmdWidth, bmdHeight, bmdRgba, 0, 0, bmdWidth, bmdHeight);
			ctx.registerManagedTile(bmdTile);
			bmdTileDirty = false;
		}
		return bmdTile;
	}

	function notifyBitmapUsers():Void {
		if (bitmapLocked) { bitmapPending = true; return; }
		bitmapPending = false;
		bmdTileDirty = true;
		if (ctx == null)
			return;
		for (u in bitmapUsers) {
			if (ctx.dirtyBitmaps.indexOf(u) < 0)
				ctx.dirtyBitmaps.push(u);
		}
	}

	public function setBitmapDataObject(newBmd:Null<SwfAvm2Object>):Void {
		if (bitmapDataObj != null && bitmapDataObj.uiPeer != null)
			bitmapDataObj.uiPeer.bitmapUsers.remove(this);
		bitmapDataObj = newBmd;
		if (newBmd != null && newBmd.uiPeer != null) {
			if (newBmd.uiPeer.bitmapUsers.indexOf(this) < 0)
				newBmd.uiPeer.bitmapUsers.push(this);
		}
		refreshBitmapImage();
	}

	public function refreshBitmapImage():Void {
		if (ctx == null || containerNode == null)
			return;
		var bmdPeer = (bitmapDataObj != null) ? bitmapDataObj.uiPeer : null;
		var tile = bmdPeer != null ? bmdPeer.getBitmapDataTile() : null;
		if (tile != retainedBitmapTile) {
			if (tile != null)
				ctx.retainManagedTile(tile);
			var prevTile = retainedBitmapTile;
			retainedBitmapTile = tile;
			if (prevTile != null)
				ctx.releaseManagedTile(prevTile);
		}
		if (bitmapImage == null)
			bitmapImage = ctx.createDisplayImage(tile, containerNode);
		else
			bitmapImage.setTile(tile);
		if (bitmapImage != null)
			bitmapImage.setSmooth(bitmapSmoothing);
		if (bmdPeer != null && bmdPeer.bmdDrawnText != null && bmdPeer.bmdDrawnText.text != "") {
			var dt = bmdPeer.bmdDrawnText;
			if (bitmapOverlayText == null)
				bitmapOverlayText = ctx.createDisplayText(containerNode);
			if (bitmapOverlayText != null) {
				bitmapOverlayText.fontSize = dt.size;
				bitmapOverlayText.textColor = dt.color;
				bitmapOverlayText.align = dt.align;
				bitmapOverlayText.fieldWidth = dt.width;
				bitmapOverlayText.fieldHeight = dt.height;
				bitmapOverlayText.wordWrap = dt.wordWrap;
				bitmapOverlayText.text = dt.text;
				bitmapOverlayText.node.x = dt.tx;
				bitmapOverlayText.node.y = dt.ty;
				if (bmdPeer.bmdTextGlow != null)
					bitmapOverlayText.setGlow(bmdPeer.bmdTextGlow.color, bmdPeer.bmdTextGlow.radius, bmdPeer.bmdTextGlow.alpha);
				else
					bitmapOverlayText.clearFilters();
			}
		} else if (bitmapOverlayText != null) {
			bitmapOverlayText.dispose();
			bitmapOverlayText = null;
		}
	}

	// ---- DisplayObjectContainer child management ----

	public function addChild(child:SwfAvm2Object):SwfAvm2Object {
		return addChildAt(child, children.length);
	}

	public function addChildAt(child:SwfAvm2Object, index:Int):SwfAvm2Object {
		if (child == null) return null;
		// Keep parent chains acyclic for hit testing, dragging and timeline walks.
		var ancestor = owner;
		while (ancestor != null) {
			if (ancestor == child) owner.runtime.throwAvmError("ArgumentError", "Cannot attach a display ancestor", 2024);
			ancestor = parentOf(ancestor);
		}
		var childPeer = ensure(ctx, child, PK_DISPLAY);
		var wasSameParent = (childPeer.parentObj == owner);
		if (wasSameParent) {
			var existingIdx = children.indexOf(child);
			if (existingIdx >= 0) {
				children.splice(existingIdx, 1);
				if (index > children.length)
					index = children.length;
			} else {
				detachChildInternal(child, false);
			}
		} else if (childPeer.parentObj != null && childPeer.parentObj.uiPeer != null) {
			childPeer.parentObj.uiPeer.detachChildInternal(child, true);
		} else if (child.clip != null && child.clip.parentClip != null) {
			var pClip = child.clip.parentClip;
			if (child.clip.placedName != null)
				pClip.takeNamedClip(child.clip.placedName);
			else
				child.clip.node.remove();
		}
		var clamped = index < 0 ? 0 : (index > children.length ? children.length : index);
		if (clamped == children.length)
			children.push(child);
		else
			children.insert(clamped, child);
		childPeer.parentObj = owner;
		if (!wasSameParent && childPeer.subtreeStageListeners > 0)
			adjustSubtreeStageListeners(childPeer.subtreeStageListeners);

		var cNode = displayNodeOf(child);
		if (containerNode != null && cNode != null) {
			if (wasSameParent)
				cNode.remove();
			if (clamped == children.length - 1) {
				containerNode.addChild(cNode);
			} else {
				var domIdx = containerNode.numChildren;
				var nextSibling = children[clamped + 1];
				var nextNode = displayNodeOf(nextSibling);
				if (nextNode != null) {
					var foundIdx = containerNode.getChildIndex(nextNode);
					if (foundIdx >= 0)
						domIdx = foundIdx;
				}
				containerNode.addChildAt(cNode, domIdx);
			}
		}

		if (!wasSameParent) {
			var rt = owner.runtime;
			if (rt.hasUiAddedRemovedListeners)
				childPeer.dispatchEventObject(makeEventRecord("added", true, false));
			if (rt.hasUiStagePresenceListeners && (childPeer.subtreeStageListeners > 0 || child.clip != null) && isOnStage())
				dispatchStagePresenceRecursive(child, true);
		}
		return child;
	}

	function detachChildAtKnownIndex(idx:Int, fireStageRemoved:Bool):SwfAvm2Object {
		var child = children[idx];
		var childPeer = child != null ? child.uiPeer : null;
		if (fireStageRemoved && childPeer != null) {
			var rt = owner.runtime;
			if (rt.hasUiAddedRemovedListeners)
				childPeer.dispatchEventObject(makeEventRecord("removed", true, false));
			if (rt.hasUiStagePresenceListeners && (childPeer.subtreeStageListeners > 0 || child.clip != null) && isOnStage())
				dispatchStagePresenceRecursive(child, false);
		}
		if (childPeer != null && childPeer.subtreeStageListeners > 0)
			adjustSubtreeStageListeners(-childPeer.subtreeStageListeners);
		children.splice(idx, 1);
		if (childPeer != null)
			childPeer.parentObj = null;
		var cNode = displayNodeOf(child);
		if (cNode != null)
			cNode.remove();
		return child;
	}

	function detachChildInternal(child:SwfAvm2Object, fireStageRemoved:Bool):Bool {
		var idx = children.indexOf(child);
		if (idx < 0) {
			// Check if child is a timeline-placed child of owner.clip!
			if (owner.clip != null && child.clip != null && child.clip.parentClip == owner.clip) {
				if (fireStageRemoved && isOnStage() && child.uiPeer != null)
					dispatchStagePresenceRecursive(child, false);
				if (child.clip.placedName != null)
					owner.clip.takeNamedClip(child.clip.placedName);
				else
					child.clip.node.remove();
				return true;
			}
			if (owner.clip != null && child.uiPeer != null && child.uiPeer.instName != "") {
				if (owner.clip.removeNamedTimelineChild(child.uiPeer.instName, false)) {
					if (fireStageRemoved) {
						child.uiPeer.dispatchEventObject(makeEventRecord("removed", true, false));
						if (isOnStage())
							dispatchStagePresenceRecursive(child, false);
					}
					if (child.uiPeer.subtreeStageListeners > 0)
						adjustSubtreeStageListeners(-child.uiPeer.subtreeStageListeners);
					child.uiPeer.parentObj = null;
					return true;
				}
			}
			return false;
		}
		detachChildAtKnownIndex(idx, fireStageRemoved);
		return true;
	}

	public function removeChild(child:Dynamic):Dynamic {
		if (child == null)
			return null;
		if (Std.isOfType(child, SwfAvm2DisplayRef) && owner.clip != null) {
			var nm = SwfAvm2Builtins.toString((cast child : SwfAvm2DisplayRef).values.get("name"));
			owner.clip.removeNamedTimelineChild(nm);
			return child;
		}
		var cObj = Std.downcast(child, SwfAvm2Object);
		if (cObj != null)
			detachChildInternal(cObj, true);
		return child;
	}

	public function removeChildAt(index:Int):Null<SwfAvm2Object> {
		if (owner.clip == null) {
			if (index < 0 || index >= children.length)
				return null;
			return detachChildAtKnownIndex(index, true);
		}
		var ch = getChildAt(index);
		if (ch != null)
			removeChild(ch);
		return ch;
	}

	public function removeChildren(beginIdx:Int = 0, endIdx:Int = 0x7FFFFFFF):Void {
		if (beginIdx < 0)
			beginIdx = 0;
		var last = endIdx >= children.length ? children.length - 1 : endIdx;
		var i = last;
		while (i >= beginIdx) {
			removeChild(children[i]);
			i--;
		}
	}

	public function getChildCount():Int {
		var timelineCount = (owner.clip != null) ? owner.clip.placedChildClips().length : 0;
		return timelineCount + children.length;
	}

	public function getChildAt(index:Int):Null<SwfAvm2Object> {
		if (index < 0)
			return null;
		if (owner.clip != null) {
			var placed = owner.clip.placedChildClips();
			if (index < placed.length)
				return owner.runtime.objectFor(placed[index]);
			index -= placed.length;
		}
		return index < children.length ? children[index] : null;
	}

	public function getChildByName(name:String):Dynamic {
		for (ch in children) {
			if (ch != null && ch.uiPeer != null && ch.uiPeer.instName == name)
				return ch;
		}
		if (owner.clip != null && owner.clip.hasNamedDisplay(name))
			return owner.namedChild(name);
		return null;
	}

	function dispatchStagePresenceRecursive(obj:SwfAvm2Object, added:Bool):Void {
		if (obj == null || obj.disposed || !obj.runtime.hasUiStagePresenceListeners)
			return;
		var evName = added ? "addedToStage" : "removedFromStage";
		if (obj.uiPeer != null) {
			if (obj.uiPeer.hasDirectListeners(evName)) {
				var ev = makeEventRecord(evName, false, false);
				obj.uiPeer.dispatchDirectOnly(ev, obj);
			}
			if (obj.uiPeer.children.length > 0) {
				var snap = obj.uiPeer.children.copy();
				for (ch in snap)
					dispatchStagePresenceRecursive(ch, added);
			}
		}
		if (obj.clip != null && !@:privateAccess obj.clip.disposed) {
			for (cClip in obj.clip.placedChildClips()) {
				var cPeer = SwfAvm2TimelineHost.fastPeer(obj.runtime, cClip);
				if (cPeer != null)
					dispatchStagePresenceRecursive(cPeer, added);
			}
		}
	}

	/** Wrap a SWF timeline named `DefineEditText` or `TShape` in a persistent AS3 `TextField` / `Shape` `SwfAvm2Object`. */
	public function namedTimelineWrapper(name:String):Null<SwfAvm2Object> {
		if (owner.clip == null || ctx == null)
			return null;
		if (_namedUiWrappers == null)
			_namedUiWrappers = new Map();
		var editTxt = owner.clip.getNamedEditText(name);
		if (editTxt != null) {
			var existing = _namedUiWrappers.get(name);
			if (existing != null && !existing.disposed && existing.uiPeer != null && existing.uiPeer.displayText == editTxt)
				return existing;
			var tfObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.text.TextField", null, false);
			var cNode = owner.clip.getNamedNode(name);
			var tfPeer = new SwfAvm2UiPeer(ctx, tfObj, PK_TEXT, cNode);
			tfPeer.displayText = editTxt;
			tfPeer.instName = name;
			tfPeer.parentObj = owner;
			tfObj.uiPeer = tfPeer;
			_namedUiWrappers.set(name, tfObj);
			return tfObj;
		}
		var nNode = owner.clip.getNamedNode(name);
		if (nNode != null) {
			var existing2 = _namedUiWrappers.get(name);
			if (existing2 != null && !existing2.disposed && displayNodeOf(existing2) == nNode)
				return existing2;
			var shObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.Shape", null, false);
			var shPeer = new SwfAvm2UiPeer(ctx, shObj, PK_DISPLAY, nNode);
			shPeer.instName = name;
			shPeer.parentObj = owner;
			shObj.uiPeer = shPeer;
			_namedUiWrappers.set(name, shObj);
			return shObj;
		}
		return null;
	}

	// ---- EventDispatcher implementation ----

	public static function makeEventRecord(type:String, bubbles:Bool = false, cancelable:Bool = false, ?extraTags:Array<String>):SwfAvm2Record {
		var rec = new SwfAvm2Record();
		rec.isEventRecord = true;
		rec.evType = type != null ? type : "";
		rec.evBubbles = bubbles;
		rec.evCancelable = cancelable;
		rec.evPhase = 2;
		rec.evExtraTags = extraTags;
		return rec;
	}

	public function addEventListener(type:String, listener:SwfAvm2Function, useCapture:Bool = false, priority:Int = 0):Void {
		if (type == null || listener == null)
			return;
		if (owner != null && owner.runtime != null) {
			if (type == "added" || type == "removed")
				owner.runtime.hasUiAddedRemovedListeners = true;
			else if (type == "addedToStage" || type == "removedFromStage")
				owner.runtime.hasUiStagePresenceListeners = true;
		}
		var activeCtx = ctx != null ? ctx : (owner != null && owner.runtime != null ? owner.runtime.uiContext : null);
		if (activeCtx != null && ctx == null)
			attachContext(activeCtx);
		if (type == "enterFrame" && activeCtx != null && !activeCtx.enterFramePeers.contains(this))
			activeCtx.enterFramePeers.push(this);
		if (type == "render" && activeCtx != null && isDisplayPeer() && !activeCtx.queries.renderPeers.contains(this))
			activeCtx.queries.renderPeers.push(this);
		var pointerEvent = isPointerEvent(type);
		if (type == "enterFrame" && owner.clip != null) {
			for (entry in owner.enterFrameListeners)
				if (entry.listener == listener || entry.listener.equals(listener))
					return;
			var idx = 0;
			while (idx < owner.enterFrameListeners.length && owner.enterFrameListeners[idx].priority >= priority)
				idx++;
			owner.enterFrameListeners.insert(idx, {listener: listener, priority: priority});
			return;
		}
		if (_listeners == null)
			_listeners = new Map();
		var list = _listeners.get(type);
		if (list == null) {
			list = [];
			_listeners.set(type, list);
		}
		for (e in list) {
			if (e.useCapture == useCapture && (e.listener == listener || e.listener.equals(listener)))
				return;
		}
		var pos = 0;
		while (pos < list.length && list[pos].priority >= priority)
			pos++;
		list.insert(pos, {listener: listener, useCapture: useCapture, priority: priority});
		_listenerMutGen++;
		if (pointerEvent) {
			pointerListenerCount++;
			if (ctx != null) ctx.pointerInterestCount++;
		}
		if (type == "addedToStage" || type == "removedFromStage")
			syncOwnStageListenersFlag();
	}

	public function removeEventListener(type:String, listener:SwfAvm2Function, useCapture:Bool = false):Void {
		if (type == null || listener == null)
			return;
		if (type == "enterFrame" && owner.clip != null && owner.hasEnterFrameListeners()) {
			for (entry in owner.enterFrameListeners.copy()) {
				if (entry.listener == listener || entry.listener.equals(listener))
					owner.enterFrameListeners.remove(entry);
			}
		}
		if (_listeners == null)
			return;
		var list = _listeners.get(type);
		if (list == null)
			return;
		for (e in list.copy()) {
			if (e.useCapture == useCapture && (e.listener == listener || e.listener.equals(listener))) {
				list.remove(e);
				_listenerMutGen++;
				if (isPointerEvent(type)) {
					pointerListenerCount--;
					if (ctx != null) ctx.pointerInterestCount--;
				}
			}
		}
		if (type == "render" && list.length == 0 && ctx != null) ctx.queries.renderPeers.remove(this);
		if (type == "addedToStage" || type == "removedFromStage")
			syncOwnStageListenersFlag();
	}

	static inline function isPointerEvent(type:String):Bool {
		return switch (type) {
			case "mouseMove", "mouseDown", "mouseUp", "mouseOver", "mouseOut", "mouseWheel",
				"rollOver", "rollOut", "click", "touchBegin", "touchMove", "touchEnd", "touchTap": true;
			default: false;
		}
	}

	public function hasDirectListeners(type:String):Bool {
		if (type == "enterFrame" && owner.clip != null && owner.hasEnterFrameListeners())
			return true;
		if (_listeners == null)
			return false;
		var list = _listeners.get(type);
		return list != null && list.length > 0;
	}

	/** Ruffle-style zero-allocation direct unboxed Event record dispatch (no StringMap, no closure, no runScript when already inside VM). */
	public function dispatchDirectEventRecord(rec:SwfAvm2Record):Bool {
		var evType = rec.evType;
		if (evType == "")
			return false;
		if (rec.evRuntime == null)
			rec.evRuntime = owner.runtime;
		rec.evTarget = owner;
		rec.evPhase = 2;
		rec.evStopProp = false;
		rec.evStopImm = false;
		rec.evDefaultPrev = false;

		dispatchRecordOnTarget(rec, owner);

		if (rec.evBubbles && !rec.evStopProp) {
			var anc = parentOf(owner);
			var guard = 0;
			while (anc != null && guard++ < 64) {
				if (anc.uiPeer != null && anc.uiPeer.hasDirectListeners(evType)) {
					rec.evPhase = 3;
					anc.uiPeer.dispatchRecordOnTarget(rec, anc);
					if (rec.evStopProp)
						break;
				}
				anc = parentOf(anc);
			}
		}
		return !rec.evDefaultPrev;
	}

	function dispatchRecordOnTarget(rec:SwfAvm2Record, currentTarget:SwfAvm2Object):Void {
		var evType = rec.evType;
		rec.evCurrentTarget = currentTarget;
		if (rec.hasRawValues()) {
			var rv = rec.rawValues();
			rv.set("target", rec.evTarget);
			rv.set("currentTarget", currentTarget);
			rv.set("eventPhase", rec.evPhase);
		}
		var rt = owner.runtime;
		var inVm = (@:privateAccess rt.current != null);
		if (evType == "enterFrame" && owner.clip != null && owner.hasEnterFrameListeners()) {
			for (entry in owner.enterFrameListeners.copy()) {
				if (inVm)
					rt.dispatchListener1InVm(entry.listener, rec);
				else
					@:privateAccess rt.runScript('event:$evType', owner, 0, () -> rt.callFunction1Direct(entry.listener, rec));
			}
		}
		if (_listeners == null)
			return;
		var list:Null<Array<UiEventListenerEntry>>;
		if (_cachedEvGen == _listenerMutGen && _cachedEvType == evType) {
			list = _cachedEvList;
		} else {
			list = _listeners.get(evType);
			_cachedEvType = evType;
			_cachedEvList = list;
			_cachedEvGen = _listenerMutGen;
		}
		if (list == null || list.length == 0)
			return;
		var startGen = _listenerMutGen;
		var len = list.length;
		var idx = 0;
		while (idx < len) {
			if (_listenerMutGen != startGen) {
				var remSnap = list.slice(idx);
				for (entry in remSnap) {
					if (entry.useCapture || !list.contains(entry))
						continue;
					if (inVm)
						rt.dispatchListener1InVm(entry.listener, rec);
					else
						@:privateAccess rt.runScript('event:$evType', owner, 0, () -> rt.callFunction1Direct(entry.listener, rec));
					if (rec.evStopImm)
						break;
				}
				break;
			}
			var entry = list[idx++];
			if (entry.useCapture)
				continue;
			if (inVm)
				rt.dispatchListener1InVm(entry.listener, rec);
			else
				@:privateAccess rt.runScript('event:$evType', owner, 0, () -> rt.callFunction1Direct(entry.listener, rec));
			if (rec.evStopImm)
				break;
		}
	}

	public function dispatchEventObject(ev:Dynamic):Bool {
		if (ev == null || SwfAvm2Undefined.is(ev))
			return false;
		if (Std.isOfType(ev, SwfAvm2Record)) {
			var recFast:SwfAvm2Record = cast ev;
			if (recFast.isEventRecord)
				return dispatchDirectEventRecord(recFast);
			if (!recFast.values.exists("preventDefault"))
				@:privateAccess owner.runtime.attachEventRecordMethods(recFast);
		}
		var evType = extractEventString(ev, "type");
		if (evType == "")
			return false;
		var bubbles = extractEventBool(ev, "bubbles");
		writeEventField(ev, "target", owner);
		writeEventField(ev, "__stopProp", false);
		writeEventField(ev, "__stopImm", false);

		// Target phase
		writeEventField(ev, "eventPhase", 2);
		dispatchDirectOnly(ev, owner);

		// Bubbling phase
		if (bubbles && !extractEventBool(ev, "__stopProp")) {
			var anc = parentOf(owner);
			var guard = 0;
			while (anc != null && guard++ < 64) {
				if (anc.uiPeer != null && anc.uiPeer.hasDirectListeners(evType)) {
					writeEventField(ev, "eventPhase", 3);
					anc.uiPeer.dispatchDirectOnly(ev, anc, false);
					if (extractEventBool(ev, "__stopProp"))
						break;
				}
				anc = parentOf(anc);
			}
		}
		return !extractEventBool(ev, "__defaultPrev");
	}

	public function dispatchDirectOnly(ev:Dynamic, currentTarget:SwfAvm2Object, resetTarget:Bool = false):Void {
		if (Std.isOfType(ev, SwfAvm2Record)) {
			var recD:SwfAvm2Record = cast ev;
			if (recD.isEventRecord) {
				if (recD.evRuntime == null)
					recD.evRuntime = owner.runtime;
				if (resetTarget || recD.evTarget == null)
					recD.evTarget = currentTarget;
				dispatchRecordOnTarget(recD, currentTarget);
				return;
			}
			if (!recD.values.exists("preventDefault"))
				@:privateAccess owner.runtime.attachEventRecordMethods(recD);
		}
		var evType = extractEventString(ev, "type");
		if (resetTarget)
			writeEventField(ev, "target", currentTarget);
		writeEventField(ev, "currentTarget", currentTarget);

		var rt = owner.runtime;
		var inVm = (@:privateAccess rt.current != null);
		if (evType == "enterFrame" && owner.clip != null && owner.hasEnterFrameListeners()) {
			for (entry in owner.enterFrameListeners.copy()) {
				if (inVm)
					rt.dispatchListener1InVm(entry.listener, ev);
				else
					@:privateAccess rt.runScript('event:$evType', owner, 0, () -> entry.listener.call([ev]));
			}
		}
		if (_listeners == null)
			return;
		var list:Null<Array<UiEventListenerEntry>>;
		if (_cachedEvGen == _listenerMutGen && _cachedEvType == evType) {
			list = _cachedEvList;
		} else {
			list = _listeners.get(evType);
			_cachedEvType = evType;
			_cachedEvList = list;
			_cachedEvGen = _listenerMutGen;
		}
		if (list == null || list.length == 0)
			return;
		var startGen = _listenerMutGen;
		var len = list.length;
		var idx = 0;
		while (idx < len) {
			if (_listenerMutGen != startGen) {
				var remSnap = list.slice(idx);
				for (entry in remSnap) {
					if (entry.useCapture || !list.contains(entry))
						continue;
					if (inVm)
						rt.dispatchListener1InVm(entry.listener, ev);
					else
						@:privateAccess rt.runScript('event:$evType', owner, 0, () -> rt.callFunction1Direct(entry.listener, ev));
					if (extractEventBool(ev, "__stopImm"))
						break;
				}
				break;
			}
			var entry = list[idx++];
			if (entry.useCapture)
				continue;
			if (inVm)
				rt.dispatchListener1InVm(entry.listener, ev);
			else
				@:privateAccess rt.runScript('event:$evType', owner, 0, () -> rt.callFunction1Direct(entry.listener, ev));
			if (extractEventBool(ev, "__stopImm"))
				break;
		}
	}

	static function extractEventString(ev:Dynamic, field:String):String {
		if (Std.isOfType(ev, SwfAvm2Record)) {
			var r:SwfAvm2Record = cast ev;
			if (r.isEventRecord && field == "type") return r.evType;
			return SwfAvm2Builtins.toString(r.values.get(field) ?? "");
		}
		if (Std.isOfType(ev, SwfAvm2Object)) {
			var o:SwfAvm2Object = cast ev;
			if (o.isEventObject && field == "type") return o.evType;
			return SwfAvm2Builtins.toString(o.get(field) ?? "");
		}
		return "";
	}

	static function extractEventBool(ev:Dynamic, field:String):Bool {
		if (Std.isOfType(ev, SwfAvm2Record)) {
			var r:SwfAvm2Record = cast ev;
			if (r.isEventRecord) {
				switch (field) {
					case "bubbles": return r.evBubbles;
					case "cancelable": return r.evCancelable;
					case "__stopProp": return r.evStopProp;
					case "__stopImm": return r.evStopImm;
					case "__defaultPrev": return r.evDefaultPrev;
					default:
				}
			}
			return SwfAvm2Builtins.truthy(r.values.get(field));
		}
		if (Std.isOfType(ev, SwfAvm2Object)) {
			var o:SwfAvm2Object = cast ev;
			if (o.isEventObject) {
				switch (field) {
					case "bubbles": return o.evBubbles;
					case "cancelable": return o.evCancelable;
					case "__stopProp": return o.evStopProp;
					case "__stopImm": return o.evStopImm;
					case "__defaultPrev": return o.evDefaultPrev;
					default:
				}
			}
			return SwfAvm2Builtins.truthy(o.get(field));
		}
		return false;
	}

	static function writeEventField(ev:Dynamic, field:String, val:Dynamic):Void {
		if (Std.isOfType(ev, SwfAvm2Record)) {
			var r:SwfAvm2Record = cast ev;
			if (r.isEventRecord) {
				switch (field) {
					case "target": r.evTarget = val;
					case "currentTarget": r.evCurrentTarget = val;
					case "eventPhase": r.evPhase = Std.int(val);
					case "__stopProp": r.evStopProp = val == true;
					case "__stopImm": r.evStopImm = val == true;
					case "__defaultPrev": r.evDefaultPrev = val == true;
					default:
				}
				if (!r.hasRawValues()) return;
			}
			r.values.set(field, val);
		} else if (Std.isOfType(ev, SwfAvm2Object)) {
			var o:SwfAvm2Object = cast ev;
			if (o.isEventObject) {
				switch (field) {
					case "target": o.evTarget = val; return;
					case "currentTarget": o.evCurrentTarget = val; return;
					case "eventPhase": o.evPhase = Std.int(val); return;
					case "__stopProp": o.evStopProp = val == true; return;
					case "__stopImm": o.evStopImm = val == true; return;
					case "__defaultPrev": o.evDefaultPrev = val == true; return;
					default:
				}
			}
			o.setDynPropBoxed('__ev_$field', val);
		}
	}

	// ---- Bounds & Geometry ----

	function syncScrollRectTransform(node:IDisplayNode):Void {
		var baseNodeX = node.x - scrollOffsetX;
		var baseNodeY = node.y - scrollOffsetY;
		if (scrollRect != null) {
			scrollOffsetX = -scrollRect.gx * node.scaleX;
			scrollOffsetY = -scrollRect.gy * node.scaleY;
			node.setScrollRect(scrollRect.gx, scrollRect.gy, scrollRect.gw, scrollRect.gh);
		} else {
			scrollOffsetX = 0.0;
			scrollOffsetY = 0.0;
			node.clearScrollRect();
		}
		node.x = baseNodeX + scrollOffsetX;
		node.y = baseNodeY + scrollOffsetY;
	}

	public function localContentBounds(includeChildren:Bool = true):Null<Bounds> {
		if (ctx != null && ctx.dirtyTransforms.length > 0)
			ctx.flushDirtyTransforms();
		var res = new Bounds();
		if (owner.clip != null && !@:privateAccess owner.clip.disposed) {
			var cb = owner.clip.localBounds();
			if (cb != null && !cb.isEmpty())
				SwfGeometry.unionInto(res, cb);
		}
		if (kind == PK_BITMAP && bitmapDataObj != null && bitmapDataObj.uiPeer != null) {
			var bw = bitmapDataObj.uiPeer.bmdWidth;
			var bh = bitmapDataObj.uiPeer.bmdHeight;
			if (bw > 0 && bh > 0) {
				if (res.isEmpty()) res.set(0, 0, bw, bh);
				else {
					var b = new Bounds();
					b.set(0, 0, bw, bh);
					SwfGeometry.unionInto(res, b);
				}
			}
		}
		if (kind == PK_TEXT && displayText != null) {
			var tw = displayText.fieldWidth > 0 ? displayText.fieldWidth : displayText.textWidth + 4;
			var th = displayText.fieldHeight > 0 ? displayText.fieldHeight : displayText.textHeight + 4;
			var b = new Bounds();
			b.set(0, 0, Math.max(4, tw), Math.max(4, th));
			SwfGeometry.unionInto(res, b);
		}
		if (gfxBounds != null && !gfxBounds.isEmpty())
			SwfGeometry.unionInto(res, gfxBounds);
		if (includeChildren) for (ch in children) {
			if (ch != null && !ch.disposed && ch.uiPeer != null) {
				var cNode = displayNodeOf(ch);
				if (cNode != null && !cNode.visible)
					continue;
				var cb2 = ch.uiPeer.localContentBounds();
				if (cb2 != null && !cb2.isEmpty()) {
					var cx = cNode != null ? cNode.x : 0.0;
					var cy = cNode != null ? cNode.y : 0.0;
					var sx = cNode != null ? Math.abs(cNode.scaleX) : 1.0;
					var sy = cNode != null ? Math.abs(cNode.scaleY) : 1.0;
					var tb = new Bounds();
					tb.set(cx + cb2.xMin * sx, cy + cb2.yMin * sy, cb2.width * sx, cb2.height * sy);
					SwfGeometry.unionInto(res, tb);
				}
			}
		}
		return res.isEmpty() ? null : res;
	}

	// ---- Vector Graphics (`flash.display.Graphics`) ----

	public function getGraphicsObject():SwfAvm2Object {
		if (graphicsObj != null)
			return graphicsObj;
		graphicsObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.Graphics", null, false);
		var gPeer = new SwfAvm2UiPeer(ctx, graphicsObj, PK_GRAPHICS);
		gPeer.parentObj = owner;
		graphicsObj.uiPeer = gPeer;
		return graphicsObj;
	}

	function pushFillBatch(batch:MeshBatch, ?fillBmdObj:SwfAvm2Object) {
		if (shaderFill == null) pushGraphicsBatch(batch,fillBmdObj);
		else SwfAvm2Shader.paint(this,shaderFill,batch.vertices);
	}

	function pushGraphicsBatch(batch:MeshBatch, ?fillBmdObj:SwfAvm2Object):Void {
		if (ctx != null && batch.tile != null)
			ctx.retainManagedTile(batch.tile);
		if (fillBmdObj != null && gfxBitmapRefs.indexOf(fillBmdObj) < 0)
			gfxBitmapRefs.push(fillBmdObj);
		graphicsBatches.push(batch);
	}

	function clearGraphicsBatches():Void {
		if (ctx != null) {
			for (b in graphicsBatches) {
				if (b.tile != null)
					ctx.releaseManagedTile(b.tile);
			}
		}
		graphicsBatches.resize(0);
		gfxBitmapRefs.resize(0);
	}

	function rebuildGraphicsMesh():Void {
		var targetPeer = kind == PK_GRAPHICS && parentObj != null && parentObj.uiPeer != null ? parentObj.uiPeer : this;
		targetPeer.gfxMeshDirty = true;
		if (targetPeer.ctx != null && !targetPeer.inDirtyGraphics) {
			targetPeer.inDirtyGraphics = true;
			targetPeer.ctx.dirtyGraphics.push(targetPeer);
		}
	}

	public function flushGraphicsMeshNow():Void {
		gfxMeshDirty = false;
		if (ctx == null || containerNode == null)
			return;
		if (graphicsMeshNode != null) {
			graphicsMeshNode.remove();
			graphicsMeshNode.dispose();
			graphicsMeshNode = null;
		}
		var gSrc = graphicsObj != null && graphicsObj.uiPeer != null ? graphicsObj.uiPeer : this;
		if (gSrc.graphicsBatches.length == 0 || ctx.displayHost == null)
			return;
		graphicsMeshNode = ctx.displayHost.createMesh(gSrc.graphicsBatches);
		if (graphicsMeshNode != null)
			containerNode.addChildAt(graphicsMeshNode, 0);
	}

	function expandGfxBounds(x:Float, y:Float, w:Float, h:Float):Void {
		var targetPeer = kind == PK_GRAPHICS && parentObj != null && parentObj.uiPeer != null ? parentObj.uiPeer : this;
		if (targetPeer.gfxBounds == null)
			targetPeer.gfxBounds = new Bounds();
		_scratchBounds.set(w < 0 ? x + w : x, h < 0 ? y + h : y, Math.abs(w), Math.abs(h));
		SwfGeometry.unionInto(targetPeer.gfxBounds, _scratchBounds);
	}

	function addQuadVertices(verts:Array<MeshVertex>, x0:Float, y0:Float, x1:Float, y1:Float, x2:Float, y2:Float, x3:Float, y3:Float, tileW:Float = 1.0,
			tileH:Float = 1.0):Void {
		var invW = tileW > 0 ? 1.0 / tileW : 1.0;
		var invH = tileH > 0 ? 1.0 / tileH : 1.0;
		verts.push({x: x0, y: y0, u: x0 * invW, v: y0 * invH});
		verts.push({x: x1, y: y1, u: x1 * invW, v: y1 * invH});
		verts.push({x: x2, y: y2, u: x2 * invW, v: y2 * invH});
		verts.push({x: x0, y: y0, u: x0 * invW, v: y0 * invH});
		verts.push({x: x2, y: y2, u: x2 * invW, v: y2 * invH});
		verts.push({x: x3, y: y3, u: x3 * invW, v: y3 * invH});
	}

	function pushLineSegment(x0:Float, y0:Float, x1:Float, y1:Float):Void {
		if (gfxLineAlpha <= 0.0 || gfxLineThickness <= 0.0)
			return;
		var dx = x1 - x0;
		var dy = y1 - y0;
		var len = Math.sqrt(dx * dx + dy * dy);
		if (len < 0.001)
			return;
		var hw = gfxLineThickness * 0.5;
		var nx = (-dy / len) * hw;
		var ny = (dx / len) * hw;
		if (lineFill != null) SwfAvm2GraphicsData.segment(this,x0,y0,x1,y1,nx,ny);
		else {
			var verts:Array<MeshVertex> = [];
			addQuadVertices(verts, x0 + nx, y0 + ny, x1 + nx, y1 + ny, x1 - nx, y1 - ny, x0 - nx, y0 - ny);
			graphicsBatches.push({
				vertices: verts,
				color: gfxLineColor & 0xFFFFFF,
				alpha: gfxLineAlpha,
				tile: null,
				repeat: false,
				smooth: true
			});
		}
		expandGfxBounds(Math.min(x0, x1) - hw, Math.min(y0, y1) - hw, Math.abs(dx) + hw * 2, Math.abs(dy) + hw * 2);
		rebuildGraphicsMesh();
	}

	// ---- Property & Method Dispatch from SwfAvm2Object / SwfAvm2Runtime ----

	public function hasProperty(name:String):Bool {
		switch (name) {
			case "addEventListener", "removeEventListener", "dispatchEvent", "hasEventListener", "willTrigger", "toString":
				return true;
			default:
		}
		if (kind == PK_STAGE) {
			return switch (name) {
				case "invalidate", "isFocusInaccessible", "requestSoftKeyboard", "globalToLocal3D", "local3DToGlobal", "getObjectsUnderPoint", "areInaccessibleObjectsUnderPoint", "stopAllMovieClips",
					"stageWidth", "stageHeight", "frameRate", "quality", "scaleMode", "align", "displayState", "focus", "color", "mouseX", "mouseY",
					"stage", "root", "numChildren", "addChild", "addChildAt", "removeChild", "removeChildAt", "removeChildren", "getChildAt",
					"getChildByName", "getChildIndex", "contains":
					true;
				default: false;
			};
		}
		if (kind == PK_BITMAP_DATA) {
			return switch (name) {
				case "width", "height", "transparent", "rect", "copyPixels", "fillRect", "draw", "clone", "dispose", "getPixel", "getPixel32",
					"setPixel", "setPixel32", "lock", "unlock", "colorTransform", "drawWithQuality", "applyFilter", "generateFilterRect",
					"getColorBoundsRect", "getPixels", "setPixels", "copyPixelsToByteArray", "getVector", "setVector", "histogram",
					"encode", "compare", "scroll", "floodFill", "copyChannel", "threshold", "hitTest", "merge":
					true;
				default: false;
			};
		}
		if (kind == PK_GRAPHICS) {
			return switch (name) {
				case "beginShaderFill", "lineShaderStyle", "drawGraphicsData", "readGraphicsData", "lineGradientStyle", "lineBitmapStyle", "clear", "beginFill", "beginGradientFill", "beginBitmapFill", "endFill", "lineStyle", "drawRect", "drawRoundRect",
					"drawRoundRectComplex", "drawCircle", "drawEllipse", "moveTo", "lineTo", "curveTo", "cubicCurveTo", "drawPath", "drawTriangles", "copyFrom":
					true;
				default: false;
			};
		}
		if (kind == PK_LOADER_INFO) {
			return switch (name) {
				case "applicationDomain", "content", "bytes", "bytesLoaded", "bytesTotal", "width", "height", "url", "loaderURL",
					"uncaughtErrorEvents", "loader", "parameters", "actionScriptVersion", "swfVersion", "frameRate":
					true;
				default: false;
			};
		}
		if (kind == PK_URL_LOADER && transfer != null) {
			return transfer.has(name);
		}
		if (kind == PK_TIMER) {
			return switch (name) {
				case "delay", "repeatCount", "currentCount", "running", "start", "stop", "reset":
					true;
				default: false;
			};
		}
		if (kind == PK_SOUND) {
			return switch (name) {
				case "load", "play", "close", "length", "bytesLoaded", "bytesTotal", "url", "loadPCMFromByteArray", "loadCompressedDataFromByteArray", "extract":
					true;
				default: false;
			};
		}
		if (kind == PK_SOUND_CHANNEL) {
			return switch (name) {
				case "stop", "position", "soundTransform", "leftPeak", "rightPeak":
					true;
				default: false;
			};
		}
		if (isDisplayPeer()) {
			switch (name) {
				case "x", "y", "scaleX", "scaleY", "rotation", "alpha", "visible", "width", "height", "name", "parent", "stage", "root", "loaderInfo",
					"accessibilityImplementation", "accessibilityProperties", "mouseX", "mouseY", "buttonMode", "useHandCursor", "mouseEnabled", "mouseChildren", "tabEnabled", "tabChildren",
					"doubleClickEnabled", "cacheAsBitmap", "mask", "scrollRect", "blendMode", "filters", "transform", "soundTransform", "graphics",
					"numChildren", "addChild", "addChildAt", "removeChild", "removeChildAt", "removeChildren", "getChildAt", "getChildByName",
					"getChildIndex", "setChildIndex", "swapChildren", "swapChildrenAt", "contains", "getBounds", "getRect", "localToGlobal",
					"globalToLocal", "hitTestPoint", "hitTestObject", "globalToLocal3D", "local3DToGlobal":
					return true;
				case "requestSoftKeyboard": return kind == PK_CONTAINER || kind == PK_TEXT || kind == PK_LOADER || owner.clip != null;
				case "startDrag", "stopDrag", "startTouchDrag", "stopTouchDrag": return kind == PK_CONTAINER || owner.clip != null;
				case "textSnapshot", "getObjectsUnderPoint", "areInaccessibleObjectsUnderPoint", "stopAllMovieClips" if (kind == PK_CONTAINER || kind == PK_LOADER || owner.clip != null):
					return true;
				default:
			}
			if (kind == PK_BITMAP && (name == "bitmapData" || name == "smoothing" || name == "pixelSnapping"))
				return true;
			if (kind == PK_TEXT) {
				if (SwfAvm2TextLines.has(name)) return true;
				switch (name) {
					case "getXMLText", "insertXMLText", "getImageReference", "text", "htmlText", "textColor", "defaultTextFormat", "getTextFormat", "setTextFormat", "autoSize", "type", "multiline",
						"wordWrap", "selectable", "embedFonts", "border", "borderColor", "background", "backgroundColor", "textWidth", "textHeight",
						"length", "numLines", "scrollV", "maxScrollV", "appendText", "setSelection", "replaceText", "replaceSelectedText", "selectionBeginIndex", "selectionEndIndex", "caretIndex", "antiAliasType", "sharpness", "thickness":
						return true;
					default:
				}
			}
			if (kind == PK_LOADER && (name == "content" || name == "contentLoaderInfo" || name == "load" || name == "loadBytes" || name == "unload"
				|| name == "unloadAndStop" || name == "close"))
				return true;
		}
		return false;
	}

	public function getProperty(name:String, outFound:Array<Bool>):Dynamic {
		outFound[0] = true;
		if (kind == PK_STAGE && ctx != null) {
			switch (name) {
				case "stageWidth": return ctx.stageWidth;
				case "stageHeight": return ctx.stageHeight;
				case "frameRate": return ctx.frameRate;
				case "quality": return ctx.stageQuality;
				case "scaleMode": return ctx.stageScaleMode;
				case "align": return ctx.stageAlign;
				case "displayState": return ctx.stageDisplayState;
				case "focus": return ctx.stageFocus;
				case "color": return 0x000000;
				case "mouseX": return ctx.mouseX;
				case "mouseY": return ctx.mouseY;
				case "stage", "root": return owner;
				case "numChildren": return children.length;
				default:
			}
		}
		if (kind == PK_BITMAP_DATA) {
			switch (name) {
				case "width": return bmdWidth;
				case "height": return bmdHeight;
				case "transparent": return bmdTransparent;
				case "rect": return SwfAvm2Geometry.construct("flash.geom.Rectangle", [0, 0, bmdWidth, bmdHeight]);
				default:
			}
		}
		if (kind == PK_LOADER_INFO) {
			switch (name) {
				case "applicationDomain": return loaderAppDomain != null ? loaderAppDomain : (ctx != null ? ctx.currentDomain.record : owner.runtime.applicationDomainObject());
				case "content": return loaderContent;
				case "bytes": return loaderBytes;
				case "bytesLoaded": return loaderBytesLoaded;
				case "bytesTotal": return loaderBytesTotal;
				case "width": return loaderWidth;
				case "height": return loaderHeight;
				case "url", "loaderURL": return loaderUrl;
				case "frameRate": return ctx != null ? ctx.frameRate : 30.0;
				case "swfVersion": return 15;
				case "actionScriptVersion": return 3;
				case "parameters": return new SwfAvm2Record();
				case "loader": return parentObj;
				case "uncaughtErrorEvents":
					if (uncaughtErrorEventsObj == null) {
						uncaughtErrorEventsObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.events.UncaughtErrorEvents", null, false);
						uncaughtErrorEventsObj.uiPeer = new SwfAvm2UiPeer(ctx, uncaughtErrorEventsObj, PK_DISPATCHER);
					}
					return uncaughtErrorEventsObj;
				default:
			}
		}
		if (kind == PK_URL_LOADER && transfer != null) {
			var value = transfer.get(name);
			if (value != null || (name == "data" && transfer.has(name))) return value;
		}
		if (kind == PK_TIMER) {
			switch (name) {
				case "delay": return timerDelay;
				case "repeatCount": return timerRepeatCount;
				case "currentCount": return timerCurrentCount;
				case "running": return timerRunning;
				default:
			}
		}
		if (kind == PK_SOUND) {
			switch (name) {
				case "url": return soundUrl;
				case "length": return pcm == null ? 1000.0 : pcm.frames * 1000.0 / pcm.rate;
				case "bytesLoaded", "bytesTotal": return pcm == null ? 1024 : pcm.sourceBytes;
				default:
			}
		}
		if (kind == PK_SOUND_CHANNEL) {
			switch (name) {
				case "position": return 0.0;
				case "leftPeak", "rightPeak": return soundVolume;
				case "soundTransform": return ensureSoundTransformRec();
				default:
			}
		}
		if (isDisplayPeer()) {
			var node = displayNodeOf(owner);
			switch (name) {
				case "x":
					if (useFastUiTransform) return uiX;
					if (node == null) return 0.0;
					return node.x - scrollOffsetX + node.getLocalMatrixX();
				case "y":
					if (useFastUiTransform) return uiY;
					if (node == null) return 0.0;
					return node.y - scrollOffsetY + node.getLocalMatrixY();
				case "scaleX": return useFastUiTransform ? uiScaleX : (node != null ? node.scaleX : 1.0);
				case "scaleY": return useFastUiTransform ? uiScaleY : (node != null ? node.scaleY : 1.0);
				case "rotation": return useFastUiTransform ? uiRotationDeg : (node != null ? node.rotation * 180.0 / Math.PI : 0.0);
				case "alpha": return useFastUiTransform ? uiAlpha : (node != null ? node.alpha : 1.0);
				case "visible": return useFastUiTransform ? uiVisible : (node != null ? node.visible : true);
				case "name": return instName;
				case "parent": return parentOf(owner);
				case "stage": return isOnStage() && ctx != null ? ctx.stageObj : null;
				case "root":
					var cur:SwfAvm2Object = owner;
					while (parentOf(cur) != null && (ctx == null || parentOf(cur) != ctx.stageObj))
						cur = parentOf(cur);
					return cur;
				case "loaderInfo":
					return ensureSelfLoaderInfo();
				case "mouseX":
					if (ctx == null) return 0.0;
					ctx.flushDirtyTransforms();
					return node != null ? node.globalToLocal(ctx.mouseX, ctx.mouseY).x : ctx.mouseX;
				case "mouseY":
					if (ctx == null) return 0.0;
					ctx.flushDirtyTransforms();
					return node != null ? node.globalToLocal(ctx.mouseX, ctx.mouseY).y : ctx.mouseY;
				case "width":
					if (kind == PK_TEXT && displayText != null)
						return displayText.fieldWidth > 0 ? displayText.fieldWidth : displayText.textWidth + 4;
					var b = localContentBounds();
					return b == null ? 0.0 : b.width * (node != null ? Math.abs(node.scaleX) : 1.0);
				case "height":
					if (kind == PK_TEXT && displayText != null)
						return displayText.fieldHeight > 0 ? displayText.fieldHeight : displayText.textHeight + 4;
					var b = localContentBounds();
					return b == null ? 0.0 : b.height * (node != null ? Math.abs(node.scaleY) : 1.0);
				case "textSnapshot" if (kind == PK_CONTAINER || kind == PK_LOADER): return SwfAvm2TextSnapshot.capture(owner.runtime,owner.clip);
				case "numChildren": return getChildCount();
				case "accessibilityImplementation": return accessibility;
				case "buttonMode": return buttonMode;
				case "useHandCursor": return useHandCursor;
				case "mouseEnabled": return mouseEnabled;
				case "mouseChildren": return mouseChildren;
				case "tabEnabled": return tabEnabled;
				case "tabChildren": return tabChildren;
				case "doubleClickEnabled": return doubleClickEnabled;
				case "cacheAsBitmap": return cacheAsBitmap;
				case "mask": return maskObj;
				case "scrollRect": return scrollRect;
				case "graphics": return getGraphicsObject();
				case "soundTransform": return ensureSoundTransformRec();
				case "transform": return ensureTransformRec();
				case "blendMode":
					if (owner.clip != null) return owner.clip.getDisplayBlendModeName();
					return node != null ? SwfAvm2DisplayBridge.blendModeName(node.blendMode) : "normal";
				case "filters":
					if (owner.clip != null) return SwfAvm2DisplayBridge.filtersValue(owner.clip.getDisplayFilters());
					return ([] : Array<Dynamic>);
				case "currentLabels":
					var out:Array<Dynamic> = [];
					if (owner.clip != null) {
						var frames = @:privateAccess owner.clip.frames;
						for (fi in 0...frames.length) {
							if (frames[fi].label != null) {
								var fl = new SwfAvm2Record();
								fl.tagTypes(["FrameLabel", "flash.display.FrameLabel"]);
								fl.values.set("name", frames[fi].label);
								fl.values.set("frame", fi + 1);
								out.push(fl);
							}
						}
					}
					return out;
				default:
			}
			if (kind == PK_BITMAP) {
				switch (name) {
					case "bitmapData": return bitmapDataObj;
					case "smoothing": return bitmapSmoothing;
					case "pixelSnapping": return "auto";
					default:
				}
			}
			if (kind == PK_TEXT) {
				var curTxt = displayText != null ? displayText.text : tfPlainText;
				switch (name) {
					case "text": return curTxt;
					case "htmlText": return tfHtmlText != "" ? tfHtmlText : curTxt;
					case "textColor": return displayText != null ? displayText.textColor : tfTextColor;
					case "defaultTextFormat": return ensureDefaultTextFormat();
					case "autoSize": return tfAutoSize;
					case "type": return tfType;
					case "multiline": return tfMultiline;
					case "wordWrap": return displayText != null ? displayText.wordWrap : tfWordWrap;
					case "selectable": return tfSelectable;
					case "embedFonts": return tfEmbedFonts;
					case "border": return tfBorder;
					case "borderColor": return tfBorderColor;
					case "background": return tfBackground;
					case "backgroundColor": return tfBackgroundColor;
					case "textWidth": return displayText != null ? displayText.textWidth : 0.0;
					case "textHeight": return displayText != null ? displayText.textHeight : 0.0;
					case "selectionBeginIndex": return selectionStart;
					case "selectionEndIndex", "caretIndex": return selectionEnd;
					case "length": return curTxt.length;
					case "numLines": return layoutLines().count();
					case "scrollV", "maxScrollV": return 1;
					case "antiAliasType": return "normal";
					case "sharpness", "thickness": return 0.0;
					default:
				}
			}
			if (kind == PK_LOADER) {
				switch (name) {
					case "content": return loaderContent;
					case "contentLoaderInfo": return ensureLoaderInfoObj();
					default:
				}
			}
		}
		if (_methodCache != null) {
			var cm = _methodCache.get(name);
			if (cm != null)
				return cm;
		}
		var m = buildMethod(name);
		if (m != null) {
			if (_methodCache == null)
				_methodCache = new Map();
			_methodCache.set(name, m);
			return m;
		}
		outFound[0] = false;
		return null;
	}

	public function setProperty(name:String, value:Dynamic):Bool {
		if (kind == PK_STAGE && ctx != null) {
			switch (name) {
				case "frameRate": ctx.frameRate = SwfAvm2Builtins.toNumber(value); return true;
				case "quality": ctx.stageQuality = value == null ? "high" : SwfAvm2Builtins.toString(value); return true;
				case "scaleMode": ctx.stageScaleMode = value == null ? "showAll" : SwfAvm2Builtins.toString(value); return true;
				case "align": ctx.stageAlign = value == null ? "" : SwfAvm2Builtins.toString(value); return true;
				case "displayState": ctx.stageDisplayState = value == null ? "normal" : SwfAvm2Builtins.toString(value); return true;
				case "focus": ctx.stageFocus = value; return true;
				case "color": return true;
				default:
			}
		}
		if (kind == PK_URL_LOADER && transfer != null) {
			if (transfer.set(name, value)) return true;
		}
		if (kind == PK_TIMER) {
			switch (name) {
				case "delay": timerDelay = Math.max(1.0, SwfAvm2Builtins.toNumber(value)); return true;
				case "repeatCount": timerRepeatCount = SwfAvm2Builtins.toInt32(value); return true;
				default:
			}
		}
		if (kind == PK_SOUND_CHANNEL && name == "soundTransform") {
			if (Std.isOfType(value, SwfAvm2Record)) {
				soundTransformRec = cast value;
				soundVolume = dynNumOr(soundTransformRec.values.get("volume"), 1.0);
			}
			return true;
		}
		if (isDisplayPeer()) {
			var node = displayNodeOf(owner);
			switch (name) {
				case "x":
					if (useFastUiTransform) {
						uiX = safeNum(value, uiX);
						markUiTransformDirty();
					} else if (node != null) {
						var offset = node.getLocalMatrixX();
						node.x = safeNum(value, node.x - scrollOffsetX) - offset + scrollOffsetX;
					}
					return true;
				case "y":
					if (useFastUiTransform) {
						uiY = safeNum(value, uiY);
						markUiTransformDirty();
					} else if (node != null) {
						var offset = node.getLocalMatrixY();
						node.y = safeNum(value, node.y - scrollOffsetY) - offset + scrollOffsetY;
					}
					return true;
				case "scaleX":
					if (useFastUiTransform) {
						uiScaleX = safeNum(value, uiScaleX);
						markUiTransformDirty();
					} else if (node != null) {
						node.scaleX = safeNum(value, node.scaleX);
						syncScrollRectTransform(node);
					}
					return true;
				case "scaleY":
					if (useFastUiTransform) {
						uiScaleY = safeNum(value, uiScaleY);
						markUiTransformDirty();
					} else if (node != null) {
						node.scaleY = safeNum(value, node.scaleY);
						syncScrollRectTransform(node);
					}
					return true;
				case "rotation":
					if (useFastUiTransform) {
						uiRotationDeg = safeNum(value, 0.0);
						markUiTransformDirty();
					} else if (node != null) {
						node.rotation = safeNum(value, 0.0) * Math.PI / 180.0;
					}
					return true;
				case "alpha":
					if (useFastUiTransform) {
						// Keep boxed writes consistent with the scalar and arena paths.
						var opacity = safeNum(value, uiAlpha);
						uiAlpha = opacity < 0.0 ? 0.0 : (opacity > 1.0 ? 1.0 : opacity);
						markUiTransformDirty();
					} else if (node != null) {
						node.alpha = safeNum(value, node.alpha);
					}
					return true;
				case "visible":
					if (useFastUiTransform) {
						uiVisible = SwfAvm2Builtins.truthy(value);
						markUiTransformDirty();
					} else if (node != null) {
						node.visible = SwfAvm2Builtins.truthy(value);
					}
					return true;
				case "name":
					instName = value == null ? "" : SwfAvm2Builtins.toString(value);
					return true;
				case "width":
					var targetW = Math.max(0.0, safeNum(value, 0.0));
					if (kind == PK_TEXT && displayText != null) {
						displayText.fieldWidth = targetW;
						return true;
					}
					var b = localContentBounds();
					if (b != null && b.width > 0.001) {
						if (useFastUiTransform) {
							uiScaleX = (uiScaleX < 0 ? -1.0 : 1.0) * (targetW / b.width);
							markUiTransformDirty();
						} else if (node != null) {
							node.scaleX = (node.scaleX < 0 ? -1.0 : 1.0) * (targetW / b.width);
						}
					}
					return true;
				case "height":
					var targetH = Math.max(0.0, safeNum(value, 0.0));
					if (kind == PK_TEXT && displayText != null) {
						displayText.fieldHeight = targetH;
						return true;
					}
					var b = localContentBounds();
					if (b != null && b.height > 0.001) {
						if (useFastUiTransform) {
							uiScaleY = (uiScaleY < 0 ? -1.0 : 1.0) * (targetH / b.height);
							markUiTransformDirty();
						} else if (node != null) {
							node.scaleY = (node.scaleY < 0 ? -1.0 : 1.0) * (targetH / b.height);
						}
					}
					return true;
				case "accessibilityImplementation":
					var impl = Std.downcast(value,SwfAvm2Accessibility);
					if (value != null && impl == null) return false;
					if (accessibility != null) accessibility.detach();
					accessibility = impl;
					if (impl != null) {
						if (impl.target != null) impl.target.accessibility = null;
						impl.target = this;
					}
					return true;
				case "buttonMode": buttonMode = SwfAvm2Builtins.truthy(value); return true;
				case "useHandCursor": useHandCursor = SwfAvm2Builtins.truthy(value); return true;
				case "mouseEnabled": mouseEnabled = SwfAvm2Builtins.truthy(value); return true;
				case "mouseChildren": mouseChildren = SwfAvm2Builtins.truthy(value); return true;
				case "tabEnabled": tabEnabled = SwfAvm2Builtins.truthy(value); return true;
				case "tabChildren": tabChildren = SwfAvm2Builtins.truthy(value); return true;
				case "doubleClickEnabled": doubleClickEnabled = SwfAvm2Builtins.truthy(value); return true;
				case "cacheAsBitmap": cacheAsBitmap = SwfAvm2Builtins.truthy(value); return true;
				case "mask":
					maskObj = Std.downcast(value, SwfAvm2Object);
					if (node != null) {
						var mNode = maskObj != null ? displayNodeOf(maskObj) : null;
						node.filters.setClipMasks(mNode != null ? [mNode] : null);
					}
					return true;
				case "scrollRect":
					scrollRect = Std.downcast(value, SwfAvm2Record);
					if (useFastUiTransform) markUiTransformDirty();
					else if (node != null) syncScrollRectTransform(node);
					return true;
				case "soundTransform":
					if (Std.isOfType(value, SwfAvm2Record)) soundTransformRec = cast value;
					return true;
				case "blendMode":
					var bm = value == null || SwfAvm2Undefined.is(value) ? "normal" : SwfAvm2Builtins.toString(value);
					if (owner.clip != null) owner.clip.setDisplayBlendModeName(bm);
					else if (node != null) node.blendMode = SwfAvm2DisplayBridge.blendModeValue(SwfAvm2DisplayBridge.normalizeBlendModeName(bm));
					return true;
				case "filters":
					var specs = SwfAvm2DisplayBridge.filtersValueToSpecs(value);
					if (owner.clip != null) owner.clip.setDisplayFilters(specs);
					else if (node != null) node.filters.setSwfFilters(specs);
					return true;
				default:
			}
			if (kind == PK_BITMAP) {
				switch (name) {
					case "bitmapData":
						setBitmapDataObject(Std.downcast(value, SwfAvm2Object));
						return true;
					case "smoothing":
						bitmapSmoothing = SwfAvm2Builtins.truthy(value);
						if (bitmapImage != null) bitmapImage.setSmooth(bitmapSmoothing);
						return true;
					case "pixelSnapping":
						return true;
					default:
				}
			}
			if (kind == PK_TEXT) {
				switch (name) {
					case "text":
						var s = value == null ? "" : SwfAvm2Builtins.toString(value);
						tfHtmlText = "";
						inlineImages = null;
						selectionStart = selectionEnd = 0;
						if (defaultTextFormatRec != null) {
							mergeTextFormatInto(ensureCurrentTextFormat(), defaultTextFormatRec);
							if (displayText != null) applyTextFormatRecord(defaultTextFormatRec);
						}
						tfPlainText = StringTools.replace(s, "\r\n", "\n");
						if (displayText != null) {
							displayText.text = tfPlainText;
							applyAutoSize();
						}
						return true;
					case "htmlText":
						var hs = value == null ? "" : SwfAvm2Builtins.toString(value);
						selectionStart = selectionEnd = 0;
						tfHtmlText = hs;
						inlineImages = displayText != null ? SwfAvm2RichText.images(this,hs) : null;
						if (defaultTextFormatRec != null) {
							mergeTextFormatInto(ensureCurrentTextFormat(), defaultTextFormatRec);
							if (displayText != null) applyTextFormatRecord(defaultTextFormatRec);
						}
						if (displayText != null) {
							applyHtmlText(hs);
							tfPlainText = displayText.text;
							applyAutoSize();
						} else {
							tfPlainText = hs;
						}
						return true;
					case "textColor":
						tfTextColor = SwfAvm2Builtins.toInt32(value) & 0xFFFFFF;
						if (displayText != null) displayText.textColor = tfTextColor;
						ensureDefaultTextFormat().values.set("color", tfTextColor);
						ensureCurrentTextFormat().values.set("color", tfTextColor);
						return true;
					case "defaultTextFormat":
						if (Std.isOfType(value, SwfAvm2Record)) {
							var srcFmt:SwfAvm2Record = cast value;
							mergeTextFormatInto(ensureDefaultTextFormat(), srcFmt);
							mergeTextFormatInto(ensureCurrentTextFormat(), srcFmt);
							if (displayText != null) applyTextFormatRecord(srcFmt);
						}
						return true;
					case "autoSize":
						tfAutoSize = value == null ? "none" : SwfAvm2Builtins.toString(value);
						if (displayText != null) applyAutoSize();
						return true;
					case "type": tfType = value == null ? "dynamic" : SwfAvm2Builtins.toString(value); return true;
					case "multiline": tfMultiline = SwfAvm2Builtins.truthy(value); return true;
					case "wordWrap":
						tfWordWrap = SwfAvm2Builtins.truthy(value);
						if (displayText != null) displayText.wordWrap = tfWordWrap;
						return true;
					case "selectable": tfSelectable = SwfAvm2Builtins.truthy(value); return true;
					case "embedFonts": tfEmbedFonts = SwfAvm2Builtins.truthy(value); return true;
					case "border": tfBorder = SwfAvm2Builtins.truthy(value); return true;
					case "borderColor": tfBorderColor = SwfAvm2Builtins.toInt32(value); return true;
					case "background": tfBackground = SwfAvm2Builtins.truthy(value); return true;
					case "backgroundColor": tfBackgroundColor = SwfAvm2Builtins.toInt32(value); return true;
					case "antiAliasType", "sharpness", "thickness", "scrollV": return true;
					default:
				}
			}
		}
		return false;
	}

	function applyHtmlText(html:String):Void {
		if (displayText == null)
			return;
		var s = StringTools.replace(html, "<br>", "\n");
		s = StringTools.replace(s, "<br/>", "\n");
		s = StringTools.replace(s, "<br />", "\n");
		s = StringTools.replace(s, "<BR>", "\n");
		s = StringTools.replace(s, "</p>", "\n");
		var colorMatch = ~/color=['"]?#([0-9a-fA-F]{6})['"]?/;
		if (colorMatch.match(s)) {
			var parsedColor = Std.parseInt("0x" + colorMatch.matched(1));
			if (parsedColor != null)
				displayText.textColor = parsedColor;
		}
		var sizeMatch = ~/size=['"]?([0-9]+)['"]?/;
		if (sizeMatch.match(s)) {
			var parsedSize = Std.parseFloat(sizeMatch.matched(1));
			if (!Math.isNaN(parsedSize) && parsedSize > 0)
				displayText.fontSize = parsedSize;
		}
		var tagRe = ~/<[^>]+>/g;
		var plain = tagRe.replace(s, "");
		plain = StringTools.replace(plain, "&lt;", "<");
		plain = StringTools.replace(plain, "&gt;", ">");
		plain = StringTools.replace(plain, "&amp;", "&");
		plain = StringTools.replace(plain, "&quot;", "\"");
		plain = StringTools.replace(plain, "&nbsp;", " ");
		displayText.text = plain;
	}

	function applyAutoSize():Void {
		if (displayText == null || tfAutoSize == "none")
			return;
		displayText.fieldWidth = Math.max(4.0, displayText.textWidth + 6.0);
		displayText.fieldHeight = Math.max(4.0, displayText.textHeight + 4.0);
	}

	function initBaseTextFormatRecord():SwfAvm2Record {
		var rec = constructTextFormat([]);
		rec.values.set("font", "SimHei");
		rec.values.set("size", displayText != null ? displayText.fontSize : 12.0);
		rec.values.set("color", displayText != null ? displayText.textColor : 0x000000);
		rec.values.set("bold", false);
		rec.values.set("italic", false);
		rec.values.set("underline", false);
		rec.values.set("url", "");
		rec.values.set("target", "");
		rec.values.set("align", displayText != null ? displayText.align : "left");
		rec.values.set("leftMargin", 0.0);
		rec.values.set("rightMargin", 0.0);
		rec.values.set("indent", 0.0);
		rec.values.set("leading", 0.0);
		return rec;
	}

	function ensureDefaultTextFormat():SwfAvm2Record {
		if (defaultTextFormatRec == null)
			defaultTextFormatRec = initBaseTextFormatRecord();
		return defaultTextFormatRec;
	}

	function ensureCurrentTextFormat():SwfAvm2Record {
		if (currentTextFormatRec == null) {
			currentTextFormatRec = initBaseTextFormatRecord();
			if (defaultTextFormatRec != null)
				mergeTextFormatInto(currentTextFormatRec, defaultTextFormatRec);
		}
		return currentTextFormatRec;
	}

	static function cloneTextFormatRecord(src:SwfAvm2Record):SwfAvm2Record {
		var c = constructTextFormat([]);
		for (k => v in src.values)
			c.values.set(k, v);
		return c;
	}

	static function mergeTextFormatInto(dst:SwfAvm2Record, src:SwfAvm2Record):Void {
		if (dst == null || src == null)
			return;
		for (k => v in src.values) {
			if (v != null && !SwfAvm2Undefined.is(v))
				dst.values.set(k, v);
		}
	}

	public function applyTextFormatRecord(fmt:SwfAvm2Record):Void {
		if (displayText == null || fmt == null)
			return;
		var sz = fmt.values.get("size");
		if (sz != null && !SwfAvm2Undefined.is(sz)) {
			var fsz = SwfAvm2Builtins.toNumber(sz);
			if (!Math.isNaN(fsz) && fsz > 0)
				displayText.fontSize = fsz;
		}
		var col = fmt.values.get("color");
		if (col != null && !SwfAvm2Undefined.is(col))
			displayText.textColor = SwfAvm2Builtins.toInt32(col) & 0xFFFFFF;
		var al = fmt.values.get("align");
		if (al != null && !SwfAvm2Undefined.is(al))
			displayText.align = SwfAvm2Builtins.toString(al);
		applyAutoSize();
	}

	static inline function hasFmtArg(args:Array<Dynamic>, idx:Int):Bool {
		return args != null && args.length > idx && args[idx] != null && !SwfAvm2Undefined.is(args[idx]);
	}

	public static function constructTextFormat(args:Array<Dynamic>):SwfAvm2Record {
		var rec = new SwfAvm2Record();
		rec.tagTypes(["TextFormat", "flash.text.TextFormat"]);
		rec.values.set("font", hasFmtArg(args, 0) ? SwfAvm2Builtins.toString(args[0]) : null);
		rec.values.set("size", hasFmtArg(args, 1) ? SwfAvm2Builtins.toNumber(args[1]) : null);
		rec.values.set("color", hasFmtArg(args, 2) ? SwfAvm2Builtins.toInt32(args[2]) : null);
		rec.values.set("bold", hasFmtArg(args, 3) ? SwfAvm2Builtins.truthy(args[3]) : null);
		rec.values.set("italic", hasFmtArg(args, 4) ? SwfAvm2Builtins.truthy(args[4]) : null);
		rec.values.set("underline", hasFmtArg(args, 5) ? SwfAvm2Builtins.truthy(args[5]) : null);
		rec.values.set("url", hasFmtArg(args, 6) ? SwfAvm2Builtins.toString(args[6]) : null);
		rec.values.set("target", hasFmtArg(args, 7) ? SwfAvm2Builtins.toString(args[7]) : null);
		rec.values.set("align", hasFmtArg(args, 8) ? SwfAvm2Builtins.toString(args[8]) : null);
		rec.values.set("leftMargin", hasFmtArg(args, 9) ? SwfAvm2Builtins.toNumber(args[9]) : null);
		rec.values.set("rightMargin", hasFmtArg(args, 10) ? SwfAvm2Builtins.toNumber(args[10]) : null);
		rec.values.set("indent", hasFmtArg(args, 11) ? SwfAvm2Builtins.toNumber(args[11]) : null);
		rec.values.set("leading", hasFmtArg(args, 12) ? SwfAvm2Builtins.toNumber(args[12]) : null);
		return rec;
	}

	static inline function dynNumOr(v:Dynamic, fallback:Float):Float {
		if (v == null || SwfAvm2Undefined.is(v))
			return fallback;
		var n = SwfAvm2Builtins.toNumber(v);
		return Math.isNaN(n) ? fallback : n;
	}

	function ensureSoundTransformRec():SwfAvm2Record {
		if (soundTransformRec == null) {
			soundTransformRec = new SwfAvm2Record();
			soundTransformRec.tagTypes(["SoundTransform", "flash.media.SoundTransform"]);
			soundTransformRec.values.set("volume", 1.0);
			soundTransformRec.values.set("pan", 0.0);
		}
		return soundTransformRec;
	}

	function ensureTransformRec():SwfAvm2Record {
		if (transformRec != null)
			return transformRec;
		var rec = new SwfAvm2Record();
		rec.tagTypes(["Transform", "flash.geom.Transform"]);
		rec.values.set("getRelativeMatrix3D", new SwfAvm2Function(owner.runtime, owner, null, a ->
			SwfAvm2DisplayQueries.relative(this, Std.downcast(a[0], SwfAvm2Object))));
		if (colorTransformRec == null)
			colorTransformRec = SwfAvm2Geometry.construct("flash.geom.ColorTransform", []);
		rec.read = prop -> {
			if (prop == "colorTransform")
				return colorTransformRec;
			if (prop == "matrix" || prop == "concatenatedMatrix") {
				var node = displayNodeOf(owner);
				var lm = node != null ? node.getLocalMatrix() : null;
				if (lm != null)
					return SwfAvm2Geometry.construct("flash.geom.Matrix", [lm.a, lm.b, lm.c, lm.d, lm.x, lm.y]);
				return SwfAvm2Geometry.construct("flash.geom.Matrix", [
					node != null ? node.scaleX : 1.0,
					0,
					0,
					node != null ? node.scaleY : 1.0,
					node != null ? node.x : 0.0,
					node != null ? node.y : 0.0
				]);
			}
			return null;
		};
		rec.write = (prop, val) -> {
			if (prop == "colorTransform" && Std.isOfType(val, SwfAvm2Record)) {
				colorTransformRec = cast val;
				var node = displayNodeOf(owner);
				if (node != null) {
					var ct = ColorMatrixOps.fromMulAdd(
						dynNumOr(colorTransformRec.values.get("redMultiplier"), 1.0),
						dynNumOr(colorTransformRec.values.get("greenMultiplier"), 1.0),
						dynNumOr(colorTransformRec.values.get("blueMultiplier"), 1.0),
						dynNumOr(colorTransformRec.values.get("alphaMultiplier"), 1.0),
						dynNumOr(colorTransformRec.values.get("redOffset"), 0.0),
						dynNumOr(colorTransformRec.values.get("greenOffset"), 0.0),
						dynNumOr(colorTransformRec.values.get("blueOffset"), 0.0),
						dynNumOr(colorTransformRec.values.get("alphaOffset"), 0.0)
					);
					node.filters.setColorTransform(ct);
				}
				return true;
			}
			if (prop == "matrix" && Std.isOfType(val, SwfAvm2Record)) {
				var mRec:SwfAvm2Record = cast val;
				var node = displayNodeOf(owner);
				if (node != null) {
					var mat:Affine2D = {
						a: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "a")),
						b: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "b")),
						c: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "c")),
						d: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "d")),
						x: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "tx")),
						y: SwfAvm2Builtins.toNumber(SwfAvm2Geometry.get(mRec, "ty"))
					};
					node.setLocalMatrix(mat);
				}
				return true;
			}
			return false;
		};
		transformRec = rec;
		return rec;
	}

	function ensureSelfLoaderInfo():SwfAvm2Object {
		if (loaderInfoObj != null)
			return loaderInfoObj;
		loaderInfoObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.LoaderInfo", null, false);
		var liPeer = new SwfAvm2UiPeer(ctx, loaderInfoObj, PK_LOADER_INFO);
		liPeer.loaderContent = owner;
		var resolvedDomainRec:Null<SwfAvm2Record> = null;
		if (ctx != null) {
			if (owner.classInfo != null) {
				var uDom = ctx.unitDomains.get(owner.classInfo.unitIndex);
				if (uDom != null)
					resolvedDomainRec = uDom.record;
			}
			if (resolvedDomainRec == null && owner.clip != null) {
				for (b in @:privateAccess ctx.activeBranches) {
					if (b != null && b.movie == owner.clip.movie && b.domain != null) {
						resolvedDomainRec = b.domain.record;
						break;
					}
				}
			}
			if (resolvedDomainRec == null)
				resolvedDomainRec = ctx.currentDomain.record;
		}
		liPeer.loaderAppDomain = resolvedDomainRec != null ? resolvedDomainRec : owner.runtime.applicationDomainObject();
		loaderInfoObj.uiPeer = liPeer;
		return loaderInfoObj;
	}

	public function ensureLoaderInfoObj():SwfAvm2Object {
		if (loaderInfoObj != null)
			return loaderInfoObj;
		loaderInfoObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.LoaderInfo", null, false);
		var liPeer = new SwfAvm2UiPeer(ctx, loaderInfoObj, PK_LOADER_INFO);
		liPeer.parentObj = owner;
		liPeer.loaderAppDomain = ctx != null ? ctx.currentDomain.record : owner.runtime.applicationDomainObject();
		loaderInfoObj.uiPeer = liPeer;
		return loaderInfoObj;
	}

	public function buildMethod(name:String):Null<SwfAvm2Function> {
		var rt = owner.runtime;
		switch (name) {
			case "toString":
				var type = owner.className;
				var shortName = type.substr(type.lastIndexOf(".") + 1);
				return new SwfAvm2Function(rt, owner, null, _ -> '[object $shortName]');
			case "addEventListener":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args != null && args.length >= 2 && args[0] != null) {
						var fn = Std.downcast(args[1], SwfAvm2Function);
						if (fn != null) {
							var cap = args.length > 2 ? SwfAvm2Builtins.truthy(args[2]) : false;
							var prio = args.length > 3 ? SwfAvm2Builtins.toInt32(args[3]) : 0;
							addEventListener(SwfAvm2Builtins.toString(args[0]), fn, cap, prio);
						}
					}
					return null;
				});
			case "removeEventListener":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args != null && args.length >= 2 && args[0] != null) {
						var fn = Std.downcast(args[1], SwfAvm2Function);
						if (fn != null) {
							var cap = args.length > 2 ? SwfAvm2Builtins.truthy(args[2]) : false;
							removeEventListener(SwfAvm2Builtins.toString(args[0]), fn, cap);
						}
					}
					return null;
				});
			case "hasEventListener", "willTrigger":
				return new SwfAvm2Function(rt, owner, null, args -> {
					if (args == null || args.length == 0 || args[0] == null)
						return false;
					var t = SwfAvm2Builtins.toString(args[0]);
					if (hasDirectListeners(t))
						return true;
					if (name == "willTrigger") {
						var p = parentOf(owner);
						while (p != null) {
							if (p.uiPeer != null && p.uiPeer.hasDirectListeners(t))
								return true;
							p = parentOf(p);
						}
					}
					return false;
				});
			case "dispatchEvent":
				return new SwfAvm2Function(rt, owner, null, args -> {
					return args != null && args.length > 0 ? dispatchEventObject(args[0]) : false;
				});
			default:
		}

		if (kind == PK_BITMAP_DATA)
			return SwfAvm2BitmapData.method(this, name);

		if (kind == PK_GRAPHICS) {
			switch (name) {
				case "beginShaderFill", "lineShaderStyle", "drawGraphicsData", "readGraphicsData", "lineGradientStyle", "lineBitmapStyle":
					return SwfAvm2GraphicsData.method(this,name);
				case "clear":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						clearGraphicsBatches();
						lineFill = null;
						gfxFillActive = false;
						gfxFillTile = null;
						shaderFill = null;
						gfxFillBitmapObj = null;
						gfxLineAlpha = 0.0;
						gfxLineThickness = 0.0;
						var targetPeer = parentObj != null && parentObj.uiPeer != null ? parentObj.uiPeer : this;
						targetPeer.gfxBounds = null;
						rebuildGraphicsMesh();
						return null;
					});
				case "beginFill":
					return new SwfAvm2Function(rt, owner, null, args -> {
						gfxFillActive = true;
						gfxFillTile = null;
						shaderFill = null;
						gfxFillBitmapObj = null;
						gfxFillColor = args != null && args.length > 0 ? SwfAvm2Builtins.toInt32(args[0]) & 0xFFFFFF : 0;
						gfxFillAlpha = args != null && args.length > 1 ? SwfAvm2Builtins.toNumber(args[1]) : 1.0;
						return null;
					});
				case "beginGradientFill":
					return new SwfAvm2Function(rt, owner, null, args -> {
						gfxFillActive = true;
						gfxFillTile = null;
						shaderFill = null;
						gfxFillBitmapObj = null;
						var cols = args != null && args.length > 1 && Std.isOfType(args[1], Array) ? (cast args[1] : Array<Dynamic>) : null;
						var alps = args != null && args.length > 2 && Std.isOfType(args[2], Array) ? (cast args[2] : Array<Dynamic>) : null;
						gfxFillColor = cols != null && cols.length > 0 ? SwfAvm2Builtins.toInt32(cols[0]) & 0xFFFFFF : 0;
						gfxFillAlpha = alps != null && alps.length > 0 ? SwfAvm2Builtins.toNumber(alps[0]) : 1.0;
						return null;
					});
				case "beginBitmapFill":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var bmdObj = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						gfxFillTile = bmdObj != null && bmdObj.uiPeer != null ? bmdObj.uiPeer.getBitmapDataTile() : null;
						shaderFill = null;
						gfxFillBitmapObj = gfxFillTile != null ? bmdObj : null;
						gfxFillActive = gfxFillTile != null;
						gfxFillColor = 0xFFFFFF;
						gfxFillAlpha = 1.0;
						return null;
					});
				case "endFill":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						gfxFillActive = false;
						gfxFillTile = null;
						shaderFill = null;
						gfxFillBitmapObj = null;
						return null;
					});
				case "lineStyle":
					return new SwfAvm2Function(rt, owner, null, args -> {
						lineFill = null;
						if (args == null || args.length == 0 || args[0] == null || SwfAvm2Undefined.is(args[0])) {
							gfxLineThickness = 0.0;
							gfxLineAlpha = 0.0;
							return null;
						}
						var th = SwfAvm2Builtins.toNumber(args[0]);
						if (Math.isNaN(th) || th <= 0) {
							gfxLineThickness = 0.0;
							gfxLineAlpha = 0.0;
						} else {
							gfxLineThickness = th;
							gfxLineColor = args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) & 0xFFFFFF : 0;
							gfxLineAlpha = args.length > 2 ? SwfAvm2Builtins.toNumber(args[2]) : 1.0;
						}
						return null;
					});
				case "drawRect", "drawRoundRect", "drawRoundRectComplex":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args == null || args.length < 4)
							return null;
						var rx = SwfAvm2Builtins.toNumber(args[0]);
						var ry = SwfAvm2Builtins.toNumber(args[1]);
						var rw = SwfAvm2Builtins.toNumber(args[2]);
						var rh = SwfAvm2Builtins.toNumber(args[3]);
						if (gfxFillActive && gfxFillAlpha > 0.0 && rw != 0 && rh != 0) {
							var verts:Array<MeshVertex> = [];
							var tw = gfxFillTile != null ? gfxFillTile.width : 1.0;
							var th = gfxFillTile != null ? gfxFillTile.height : 1.0;
							addQuadVertices(verts, rx, ry, rx + rw, ry, rx + rw, ry + rh, rx, ry + rh, tw, th);
							pushFillBatch({
								vertices: verts,
								color: gfxFillColor,
								alpha: gfxFillAlpha,
								tile: gfxFillTile,
								repeat: gfxFillTile != null,
								smooth: true
							}, gfxFillBitmapObj);
						}
						if (gfxLineAlpha > 0.0 && gfxLineThickness > 0.0) {
							pushLineSegment(rx, ry, rx + rw, ry);
							pushLineSegment(rx + rw, ry, rx + rw, ry + rh);
							pushLineSegment(rx + rw, ry + rh, rx, ry + rh);
							pushLineSegment(rx, ry + rh, rx, ry);
						}
						expandGfxBounds(rx, ry, rw, rh);
						rebuildGraphicsMesh();
						return null;
					});
				case "drawCircle", "drawEllipse":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args == null || args.length < 3)
							return null;
						var cx:Float;
						var cy:Float;
						var rx:Float;
						var ry:Float;
						if (name == "drawCircle") {
							cx = SwfAvm2Builtins.toNumber(args[0]);
							cy = SwfAvm2Builtins.toNumber(args[1]);
							rx = Math.abs(SwfAvm2Builtins.toNumber(args[2]));
							ry = rx;
						} else {
							rx = Math.abs(SwfAvm2Builtins.toNumber(args[2])) * 0.5;
							ry = Math.abs(args.length > 3 ? SwfAvm2Builtins.toNumber(args[3]) : rx * 2) * 0.5;
							cx = SwfAvm2Builtins.toNumber(args[0]) + rx;
							cy = SwfAvm2Builtins.toNumber(args[1]) + ry;
						}
						var segs = 20;
						if (gfxFillActive && gfxFillAlpha > 0.0 && rx > 0 && ry > 0) {
							var verts:Array<MeshVertex> = [];
							for (i in 0...segs) {
								var a0 = (i / segs) * Math.PI * 2.0;
								var a1 = ((i + 1) / segs) * Math.PI * 2.0;
								verts.push({x: cx, y: cy, u: 0.5, v: 0.5});
								verts.push({x: cx + Math.cos(a0) * rx, y: cy + Math.sin(a0) * ry, u: 1.0, v: 0.5});
								verts.push({x: cx + Math.cos(a1) * rx, y: cy + Math.sin(a1) * ry, u: 1.0, v: 1.0});
							}
							pushFillBatch({
								vertices: verts,
								color: gfxFillColor,
								alpha: gfxFillAlpha,
								tile: gfxFillTile,
								repeat: false,
								smooth: true
							}, gfxFillBitmapObj);
						}
						expandGfxBounds(cx - rx, cy - ry, rx * 2, ry * 2);
						rebuildGraphicsMesh();
						return null;
					});
				case "moveTo":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args != null && args.length >= 2) {
							gfxPenX = SwfAvm2Builtins.toNumber(args[0]);
							gfxPenY = SwfAvm2Builtins.toNumber(args[1]);
						}
						return null;
					});
				case "lineTo":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args != null && args.length >= 2) {
							var nx = SwfAvm2Builtins.toNumber(args[0]);
							var ny = SwfAvm2Builtins.toNumber(args[1]);
							pushLineSegment(gfxPenX, gfxPenY, nx, ny);
							gfxPenX = nx;
							gfxPenY = ny;
						}
						return null;
					});
				case "curveTo", "cubicCurveTo", "drawPath", "drawTriangles", "copyFrom":
					return new SwfAvm2Function(rt, owner, null, args -> {
						SwfAvm2GraphicsPath.draw(this, name, args);
						return null;
					});
				default:
			}
		}

		if (kind == PK_URL_LOADER && transfer != null) {
			var method = transfer.method(name);
			if (method != null) return method;
		}

		if (kind == PK_TIMER) {
			switch (name) {
				case "start":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						if (!timerRunning && ctx != null) {
							timerRunning = true;
							ctx.registerTimer(timerDelay, true, timerRepeatCount, null, [], owner);
						}
						return null;
					});
				case "stop":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						timerRunning = false;
						if (ctx != null) ctx.cancelTimerObject(owner);
						return null;
					});
				case "reset":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						timerRunning = false;
						timerCurrentCount = 0;
						if (ctx != null) ctx.resetTimerObject(owner);
						return null;
					});
				default:
			}
		}

		if (kind == PK_SOUND) {
			switch (name) {
				case "loadPCMFromByteArray", "loadCompressedDataFromByteArray":
					return new SwfAvm2Function(rt, owner, null, args -> {
						pcm = name == "loadPCMFromByteArray" ? new SwfAvm2Pcm(rt, args) : SwfAvm2Mp3.load(rt,args);
						soundUrl = "";
						return null;
					});
				case "extract":
					return new SwfAvm2Function(rt, owner, null, args -> pcm == null ? 0 : pcm.extract(rt, args));
				case "load":
					return new SwfAvm2Function(rt, owner, null, args -> {
						pcm = null;
						soundUrl = extractUrlFromRequest(args != null && args.length > 0 ? args[0] : null);
						if (ctx != null) {
							this.enqueuePeerAsync(() -> dispatchEventObject(makeEventRecord("complete", false, false)));
						}
						return null;
					});
				case "play":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var loops = args != null && args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) : 0;
						var st = args != null && args.length > 2 ? Std.downcast(args[2], SwfAvm2Record) : null;
						var vol = st != null ? dynNumOr(st.values.get("volume"), 1.0) : 1.0;
						var stopHandle:Null<Void->Void> = null;
						if (ctx != null && pcm != null && ctx.capabilities.media != null)
							stopHandle = ctx.capabilities.media.playPcm(pcm, args != null && args.length > 0 ? SwfAvm2Builtins.toNumber(args[0]) : 0., loops, vol);
						else if (ctx != null && soundUrl != "" && ctx.capabilities.media != null)
							stopHandle = ctx.capabilities.media.playSound(ctx.normalizeAssetPath(soundUrl), loops, vol);
						var chObj = @:privateAccess rt.allocateObject(null, null, "flash.media.SoundChannel", null, false);
						var chPeer = new SwfAvm2UiPeer(ctx, chObj, PK_SOUND_CHANNEL);
						chPeer.soundVolume = vol;
						chPeer.soundUrl = soundUrl;
						chPeer.soundStopFn = stopHandle;
						chPeer.originUnitIndex = rt.currentCallerUnitIndex();
						if (st != null) chPeer.soundTransformRec = st;
						chObj.uiPeer = chPeer;
						if (ctx != null && stopHandle != null) {
							if (ctx.activeSoundChannels.length >= 64) {
								var w = 0;
								for (i in 0...ctx.activeSoundChannels.length) {
									var c = ctx.activeSoundChannels[i];
									if (c != null && c.owner != null && !c.owner.disposed && c.soundStopFn != null)
										ctx.activeSoundChannels[w++] = c;
								}
								ctx.activeSoundChannels.resize(w);
							}
							ctx.activeSoundChannels.push(chPeer);
						}
						return chObj;
					});
				case "close":
					return new SwfAvm2Function(rt, owner, null, _ -> null);
				default:
			}
		}

		if (kind == PK_SOUND_CHANNEL && name == "stop") {
			return new SwfAvm2Function(rt, owner, null, _ -> {
				stopSoundChannel();
				return null;
			});
		}

		if (kind == PK_LOADER) {
			switch (name) {
				case "load":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var url = extractUrlFromRequest(args != null && args.length > 0 ? args[0] : null);
						var lc = args != null && args.length > 1 ? Std.downcast(args[1], SwfAvm2Record) : null;
						startLoaderUrl(url, lc);
						return null;
					});
				case "loadBytes":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var ba = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2ByteArray) : null;
						var lc = args != null && args.length > 1 ? Std.downcast(args[1], SwfAvm2Record) : null;
						startLoaderBytes(ba, lc, "");
						return null;
					});
				case "unload":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						unloadCurrentLoaderContent(false, true, false);
						return null;
					});
				case "unloadAndStop":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var runGc = args == null || args.length == 0 || SwfAvm2Builtins.truthy(args[0]);
						unloadCurrentLoaderContent(true, true, runGc);
						return null;
					});
				case "close":
					return new SwfAvm2Function(rt, owner, null, _ -> {
						unloadCurrentLoaderContent(false, false, false);
						return null;
					});
				default:
			}
		}

		if (kind == PK_TEXT && displayText != null) {
			if (SwfAvm2TextLines.has(name))
				return new SwfAvm2Function(rt, owner, null, args -> layoutLines().query(name,args));
			switch (name) {
				case "getXMLText", "insertXMLText", "getImageReference":
					return new SwfAvm2Function(rt, owner, null, a -> SwfAvm2RichText.query(this,name,a));
				case "getTextFormat":
					return new SwfAvm2Function(rt, owner, null, _ -> cloneTextFormatRecord(ensureCurrentTextFormat()));
				case "setTextFormat":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var fmt = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
						if (fmt != null) {
							mergeTextFormatInto(ensureCurrentTextFormat(), fmt);
							applyTextFormatRecord(fmt);
						}
						return null;
					});
				case "appendText":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args != null && args.length > 0 && args[0] != null) {
							tfHtmlText = "";
							inlineImages = null;
							displayText.text = displayText.text + SwfAvm2Builtins.toString(args[0]);
							applyAutoSize();
						}
						return null;
					});
				case "setSelection", "replaceText", "replaceSelectedText":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var text = displayText.text;
						var selected = name == "replaceSelectedText";
						var first = selected ? selectionStart : SwfAvm2Builtins.toInt32(args[0]);
						var last = selected ? selectionEnd : SwfAvm2Builtins.toInt32(args[1]);
						first = Std.int(Math.max(0, Math.min(text.length, first)));
						last = Std.int(Math.max(first, Math.min(text.length, last)));
						if (name == "setSelection") {
							selectionStart = first;
							selectionEnd = last;
						} else {
							var added = SwfAvm2Builtins.toString(args[selected ? 0 : 2]);
							tfHtmlText = "";
							inlineImages = null;
							displayText.text = text.substring(0, first) + added + text.substr(last);
							selectionStart = selectionEnd = first + added.length;
							applyAutoSize();
						}
						return null;
					});
				default:
			}
		}

		if (isDisplayPeer()) {
			switch (name) {
				case "addChild":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var ch = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						return ch != null ? (addChild(ch) : Dynamic) : (args != null && args.length > 0 ? args[0] : null);
					});
				case "addChildAt":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var ch = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						var idx = args != null && args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) : children.length;
						return ch != null ? (addChildAt(ch, idx) : Dynamic) : (args != null && args.length > 0 ? args[0] : null);
					});
				case "removeChild":
					return new SwfAvm2Function(rt, owner, null, args -> args != null && args.length > 0 ? removeChild(args[0]) : null);
				case "removeChildAt":
					return new SwfAvm2Function(rt, owner, null, args -> args != null && args.length > 0 ? removeChildAt(SwfAvm2Builtins.toInt32(args[0])) : null);
				case "removeChildren":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var b = args != null && args.length > 0 ? SwfAvm2Builtins.toInt32(args[0]) : 0;
						var e = args != null && args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) : 0x7FFFFFFF;
						removeChildren(b, e);
						return null;
					});
				case "getChildAt":
					return new SwfAvm2Function(rt, owner, null, args -> args != null && args.length > 0 ? getChildAt(SwfAvm2Builtins.toInt32(args[0])) : null);
				case "getChildByName":
					return new SwfAvm2Function(rt, owner, null, args -> args != null && args.length > 0 ? getChildByName(SwfAvm2Builtins.toString(args[0])) : null);
				case "getChildIndex":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var ch = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						if (ch == null) return -1;
						var timelineCount = 0;
						if (owner.clip != null) {
							var placed = owner.clip.placedChildClips();
							timelineCount = placed.length;
							for (i in 0...placed.length)
								if (ch.clip == placed[i]) return i;
						}
						var di = children.indexOf(ch);
						return di >= 0 ? timelineCount + di : -1;
					});
				case "setChildIndex":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var ch = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						var idx = args != null && args.length > 1 ? SwfAvm2Builtins.toInt32(args[1]) : 0;
						if (ch != null && children.indexOf(ch) >= 0)
							addChildAt(ch, idx);
						return null;
					});
				case "swapChildren":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args != null && args.length >= 2) {
							var a = Std.downcast(args[0], SwfAvm2Object);
							var b = Std.downcast(args[1], SwfAvm2Object);
							var ia = a != null ? children.indexOf(a) : -1;
							var ib = b != null ? children.indexOf(b) : -1;
							if (ia >= 0 && ib >= 0 && ia != ib) {
								children[ia] = b;
								children[ib] = a;
								if (ctx != null) {
									if (ia < ib)
										ctx.swapDisplayDepth(displayNodeOf(a), displayNodeOf(b));
									else
										ctx.swapDisplayDepth(displayNodeOf(b), displayNodeOf(a));
								}
							}
						}
						return null;
					});
				case "swapChildrenAt":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args != null && args.length >= 2) {
							var i0 = SwfAvm2Builtins.toInt32(args[0]);
							var i1 = SwfAvm2Builtins.toInt32(args[1]);
							var a = getChildAt(i0);
							var b = getChildAt(i1);
							if (a != null && b != null && i0 != i1) {
								children[i0] = b;
								children[i1] = a;
								if (ctx != null) {
									if (i0 < i1)
										ctx.swapDisplayDepth(displayNodeOf(a), displayNodeOf(b));
									else
										ctx.swapDisplayDepth(displayNodeOf(b), displayNodeOf(a));
								}
							}
						}
						return null;
					});
				case "contains":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var cur = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						var guard = 0;
						while (cur != null && guard++ < 64) {
							if (cur == owner) return true;
							cur = parentOf(cur);
						}
						return false;
					});
				case "getBounds", "getRect":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var targetSpace = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
						var lb = localContentBounds();
						if (lb == null || lb.isEmpty())
							return SwfAvm2Geometry.construct("flash.geom.Rectangle", [0, 0, 0, 0]);
						if (targetSpace == null || targetSpace == owner)
							return SwfAvm2Geometry.construct("flash.geom.Rectangle", [lb.xMin, lb.yMin, lb.width, lb.height]);
						var myNode = displayNodeOf(owner);
						var tgtNode = displayNodeOf(targetSpace);
						if (myNode != null && tgtNode != null) {
							var g0 = myNode.localToGlobal(lb.xMin, lb.yMin);
							var g1 = myNode.localToGlobal(lb.xMax, lb.yMax);
							var l0 = tgtNode.globalToLocal(g0.x, g0.y);
							var l1 = tgtNode.globalToLocal(g1.x, g1.y);
							var minX = Math.min(l0.x, l1.x);
							var minY = Math.min(l0.y, l1.y);
							return SwfAvm2Geometry.construct("flash.geom.Rectangle", [minX, minY, Math.abs(l1.x - l0.x), Math.abs(l1.y - l0.y)]);
						}
						return SwfAvm2Geometry.construct("flash.geom.Rectangle", [lb.xMin, lb.yMin, lb.width, lb.height]);
					});
				case "localToGlobal":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var pt = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
						return localToGlobalFast(pt, true);
					});
				case "globalToLocal":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var pt = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
						return globalToLocalFast(pt, true);
					});
				case "hitTestObject":
					return new SwfAvm2Function(rt, owner, null, args -> {
						var other = Std.downcast(args[0], SwfAvm2Object);
						if (other == null || other.uiPeer == null) return false;
						if (ctx != null && ctx.dirtyTransforms.length > 0) ctx.flushDirtyTransforms();
						var a = globalBounds(owner), b = globalBounds(other);
						return a != null && b != null && a.intersects(b);
					});
				case "hitTestPoint":
					return new SwfAvm2Function(rt, owner, null, args -> {
						if (args == null || args.length < 2) return false;
						if (ctx != null && ctx.dirtyTransforms.length > 0) ctx.flushDirtyTransforms();
						var gx = SwfAvm2Builtins.toNumber(args[0]);
						var gy = SwfAvm2Builtins.toNumber(args[1]);
						var lb = localContentBounds();
						var node = displayNodeOf(owner);
						if (lb == null || node == null) return false;
						var lp = node.globalToLocal(gx, gy);
						return lp.x >= lb.xMin && lp.x <= lb.xMax && lp.y >= lb.yMin && lp.y <= lb.yMax;
					});
				case "requestSoftKeyboard" if (hasProperty(name)):
					return new SwfAvm2Function(rt, owner, null, _ ->
						ctx != null && ctx.onRequestSoftKeyboard != null && isOnStage() && ctx.onRequestSoftKeyboard(owner));
				case "invalidate", "isFocusInaccessible" if (kind == PK_STAGE):
					return SwfAvm2DisplayQueries.method(this, name);
				case "startDrag", "stopDrag", "startTouchDrag", "stopTouchDrag", "getObjectsUnderPoint",
					"areInaccessibleObjectsUnderPoint", "stopAllMovieClips", "globalToLocal3D", "local3DToGlobal" if (hasProperty(name)):
					return SwfAvm2DisplayQueries.method(this, name);
				default:
			}
		}
		return null;
	}

	function globalBounds(obj:SwfAvm2Object):Null<Bounds> {
		var local = obj.uiPeer.localContentBounds();
		var node = displayNodeOf(obj);
		if (local == null || local.isEmpty() || node == null) return null;
		var result = new Bounds();
		for (x in [local.xMin,local.xMax]) for (y in [local.yMin,local.yMax]) {
			var pt = node.localToGlobal(x,y);
			result.xMin = Math.min(result.xMin,pt.x);
			result.xMax = Math.max(result.xMax,pt.x);
			result.yMin = Math.min(result.yMin,pt.y);
			result.yMax = Math.max(result.yMax,pt.y);
		}
		return result;
	}

	// ---- Zero-Boxing Direct Arena Fast-Path Entrypoints (`IC_UI_CALL`) ----

	public function localToGlobalFast(pt:Null<SwfAvm2Record>, wantReturn:Bool):Null<SwfAvm2Record> {
		if (!wantReturn)
			return null;
		var px0 = pt != null ? pt.gx : 0.0;
		var py0 = pt != null ? pt.gy : 0.0;
		if (owner.clip == null && scrollRect == null) {
			var px = px0;
			var py = py0;
			var cur:Null<SwfAvm2UiPeer> = this;
			var fastOk = true;
			var guard = 0;
			while (cur != null && guard++ < 64) {
				if (cur.owner.clip != null || cur.scrollRect != null) {
					fastOk = false;
					break;
				}
				if (cur.useFastUiTransform) {
					var rot = cur.uiRotationDeg;
					var cos:Float;
					var sin:Float;
					if (rot == 0.0) {
						cos = 1.0;
						sin = 0.0;
					} else {
						if (rot != cur.cachedRotDeg) {
							cur.cachedRotDeg = rot;
							var rad = rot * (Math.PI / 180.0);
							cur.cachedCos = Math.cos(rad);
							cur.cachedSin = Math.sin(rad);
						}
						cos = cur.cachedCos;
						sin = cur.cachedSin;
					}
					var sx = cur.uiScaleX;
					var sy = cur.uiScaleY;
					var nx = px * (sx * cos) - py * (sy * sin) + cur.uiX;
					var ny = px * (sx * sin) + py * (sy * cos) + cur.uiY;
					px = nx;
					py = ny;
				} else if (cur.kind == PK_STAGE) {
					var stg = cur.containerNode;
					if (stg != null && (stg.x != 0.0 || stg.y != 0.0 || stg.scaleX != 1.0 || stg.scaleY != 1.0 || stg.rotation != 0.0)) {
						var sp = stg.localToGlobal(px, py);
						px = sp.x;
						py = sp.y;
					}
					return SwfAvm2Geometry.point(px, py);
				} else {
					fastOk = false;
					break;
				}
				if (cur.parentObj == null)
					return SwfAvm2Geometry.point(px, py);
				cur = cur.parentObj.uiPeer;
				if (cur == null) {
					fastOk = false;
					break;
				}
			}
			if (fastOk && guard <= 64)
				return SwfAvm2Geometry.point(px, py);
		}
		if (ctx != null && ctx.dirtyTransforms.length > 0)
			ctx.flushDirtyTransforms();
		var node = displayNodeOf(owner);
		if (node == null)
			return SwfAvm2Geometry.point(px0, py0);
		var gp = node.localToGlobal(px0, py0);
		return SwfAvm2Geometry.point(gp.x, gp.y);
	}

	public function globalToLocalFast(pt:Null<SwfAvm2Record>, wantReturn:Bool):Null<SwfAvm2Record> {
		if (!wantReturn)
			return null;
		var px0 = pt != null ? pt.gx : 0.0;
		var py0 = pt != null ? pt.gy : 0.0;
		if (owner.clip == null && scrollRect == null) {
			var a = 1.0;
			var b = 0.0;
			var c = 0.0;
			var d = 1.0;
			var tx = 0.0;
			var ty = 0.0;
			var cur:Null<SwfAvm2UiPeer> = this;
			var guard = 0;
			while (cur != null && guard++ < 64) {
				if (cur.owner.clip != null || cur.scrollRect != null)
					break;
				if (cur.useFastUiTransform) {
					var rot = cur.uiRotationDeg;
					var cos:Float;
					var sin:Float;
					if (rot == 0.0) {
						cos = 1.0;
						sin = 0.0;
					} else {
						if (rot != cur.cachedRotDeg) {
							cur.cachedRotDeg = rot;
							var rad = rot * (Math.PI / 180.0);
							cur.cachedCos = Math.cos(rad);
							cur.cachedSin = Math.sin(rad);
						}
						cos = cur.cachedCos;
						sin = cur.cachedSin;
					}
					var pa = cur.uiScaleX * cos;
					var pb = cur.uiScaleX * sin;
					var pc = -cur.uiScaleY * sin;
					var pd = cur.uiScaleY * cos;
					var na = pa * a + pc * b;
					var nb = pb * a + pd * b;
					var nc = pa * c + pc * d;
					var nd = pb * c + pd * d;
					var ntx = pa * tx + pc * ty + cur.uiX;
					var nty = pb * tx + pd * ty + cur.uiY;
					a = na; b = nb; c = nc; d = nd; tx = ntx; ty = nty;
				} else if (cur.kind == PK_STAGE) {
					var stg = cur.containerNode;
					var gx = px0;
					var gy = py0;
					if (stg != null && (stg.x != 0.0 || stg.y != 0.0 || stg.scaleX != 1.0 || stg.scaleY != 1.0 || stg.rotation != 0.0)) {
						var slp = stg.globalToLocal(gx, gy);
						gx = slp.x;
						gy = slp.y;
					}
					var det = a * d - b * c;
					if (Math.abs(det) > 1e-12) {
						var inv = 1.0 / det;
						var dx = gx - tx;
						var dy = gy - ty;
						return SwfAvm2Geometry.point((d * dx - c * dy) * inv, (-b * dx + a * dy) * inv);
					}
					break;
				} else {
					break;
				}
				if (cur.parentObj == null) {
					var det = a * d - b * c;
					if (Math.abs(det) > 1e-12) {
						var inv = 1.0 / det;
						var dx = px0 - tx;
						var dy = py0 - ty;
						return SwfAvm2Geometry.point((d * dx - c * dy) * inv, (-b * dx + a * dy) * inv);
					}
					break;
				}
				cur = cur.parentObj.uiPeer;
			}
		}
		if (ctx != null && ctx.dirtyTransforms.length > 0)
			ctx.flushDirtyTransforms();
		var node = displayNodeOf(owner);
		if (node == null)
			return SwfAvm2Geometry.point(px0, py0);
		var lp = node.globalToLocal(px0, py0);
		return SwfAvm2Geometry.point(lp.x, lp.y);
	}

	public function gfxClearFast():Void {
		lineFill = null;
		clearGraphicsBatches();
		gfxFillActive = false;
		gfxFillTile = null;
		shaderFill = null;
		gfxFillBitmapObj = null;
		gfxLineThickness = 0.0;
		gfxLineAlpha = 0.0;
		gfxPenX = 0.0;
		gfxPenY = 0.0;
		var targetPeer = kind == PK_GRAPHICS && parentObj != null && parentObj.uiPeer != null ? parentObj.uiPeer : this;
		targetPeer.gfxBounds = null;
		rebuildGraphicsMesh();
	}

	public inline function gfxBeginFillFast(color:Int, alpha:Float):Void {
		gfxFillActive = true;
		gfxFillTile = null;
		shaderFill = null;
		gfxFillBitmapObj = null;
		gfxFillColor = color & 0xFFFFFF;
		gfxFillAlpha = alpha;
	}

	public inline function gfxEndFillFast():Void {
		gfxFillActive = false;
		gfxFillTile = null;
		shaderFill = null;
		gfxFillBitmapObj = null;
	}

	public inline function gfxLineStyleFast(clearLine:Bool, th:Float, color:Int, alpha:Float):Void {
		lineFill = null;
		if (clearLine || Math.isNaN(th) || th <= 0.0) {
			gfxLineThickness = 0.0;
			gfxLineAlpha = 0.0;
		} else {
			gfxLineThickness = th;
			gfxLineColor = color & 0xFFFFFF;
			gfxLineAlpha = alpha;
		}
	}

	public function gfxDrawRectFast(rx:Float, ry:Float, rw:Float, rh:Float):Void {
		if (gfxFillActive && gfxFillAlpha > 0.0 && rw != 0.0 && rh != 0.0) {
			var verts:Array<MeshVertex> = [];
			var tw = gfxFillTile != null ? gfxFillTile.width : 1.0;
			var th = gfxFillTile != null ? gfxFillTile.height : 1.0;
			addQuadVertices(verts, rx, ry, rx + rw, ry, rx + rw, ry + rh, rx, ry + rh, tw, th);
			pushFillBatch({
				vertices: verts,
				color: gfxFillColor,
				alpha: gfxFillAlpha,
				tile: gfxFillTile,
				repeat: gfxFillTile != null,
				smooth: true
			}, gfxFillBitmapObj);
		}
		if (gfxLineAlpha > 0.0 && gfxLineThickness > 0.0) {
			pushLineSegment(rx, ry, rx + rw, ry);
			pushLineSegment(rx + rw, ry, rx + rw, ry + rh);
			pushLineSegment(rx + rw, ry + rh, rx, ry + rh);
			pushLineSegment(rx, ry + rh, rx, ry);
		}
		expandGfxBounds(rx, ry, rw, rh);
		rebuildGraphicsMesh();
	}

	public function gfxDrawCircleFast(cx:Float, cy:Float, rIn:Float):Void {
		var rx = Math.abs(rIn);
		var segs = 20;
		if (gfxFillActive && gfxFillAlpha > 0.0 && rx > 0.0) {
			var verts:Array<MeshVertex> = [];
			for (i in 0...segs) {
				var a0 = (i / segs) * Math.PI * 2.0;
				var a1 = ((i + 1) / segs) * Math.PI * 2.0;
				verts.push({x: cx, y: cy, u: 0.5, v: 0.5});
				verts.push({x: cx + Math.cos(a0) * rx, y: cy + Math.sin(a0) * rx, u: 1.0, v: 0.5});
				verts.push({x: cx + Math.cos(a1) * rx, y: cy + Math.sin(a1) * rx, u: 1.0, v: 1.0});
			}
			pushFillBatch({
				vertices: verts,
				color: gfxFillColor,
				alpha: gfxFillAlpha,
				tile: gfxFillTile,
				repeat: false,
				smooth: true
			}, gfxFillBitmapObj);
		}
		expandGfxBounds(cx - rx, cy - rx, rx * 2.0, rx * 2.0);
		rebuildGraphicsMesh();
	}

	public inline function gfxMoveToFast(x:Float, y:Float):Void {
		gfxPenX = x;
		gfxPenY = y;
	}

	public inline function gfxLineToFast(nx:Float, ny:Float):Void {
		pushLineSegment(gfxPenX, gfxPenY, nx, ny);
		gfxPenX = nx;
		gfxPenY = ny;
	}

	// ---- URLLoader & Loader Execution ----

	public static function extractUrlFromRequest(req:Dynamic):String {
		if (req == null || SwfAvm2Undefined.is(req))
			return "";
		if (Std.isOfType(req, String))
			return cast req;
		if (Std.isOfType(req, SwfAvm2Record))
			return SwfAvm2Builtins.toString((cast req : SwfAvm2Record).values.get("url") ?? "");
		if (Std.isOfType(req, SwfAvm2Object))
			return SwfAvm2Builtins.toString((cast req : SwfAvm2Object).get("url") ?? "");
		return SwfAvm2Builtins.toString(req);
	}

	public function startUrlRequest(request:Dynamic):Void {
		if (transfer == null) transfer = new SwfAvm2UrlTransfer(this, false);
		transfer.load(SwfAvm2Http.url(request), Std.downcast(request,SwfAvm2Record));
	}

	public function initUrlStream():Void {
		transfer = new SwfAvm2UrlTransfer(this, true);
	}

	public function startUrlLoad(rawUrl:String):Void {
		if (transfer == null) transfer = new SwfAvm2UrlTransfer(this, false);
		transfer.load(rawUrl);
	}

	function enqueuePeerAsync(fn:Void->Void, yieldAfter:Bool = false):Void {
		if (ctx != null)
			ctx.enqueueAsync(fn, owner, loaderInfoObj, yieldAfter);
	}

	function resolveTargetDomain(lc:Null<SwfAvm2Record>):{domain:SwfAvm2Domain, ownsDomain:Bool} {
		if (ctx == null)
			return null;
		if (lc != null) {
			var ad = Std.downcast(lc.values.get("applicationDomain"), SwfAvm2Record);
			if (ad != null) {
				var existing = ctx.domainByRecord.get(ad);
				if (existing != null)
					return {domain: existing, ownsDomain: false};
			}
		}
		var childDom = new SwfAvm2Domain(owner.runtime, ctx.currentDomain);
		ctx.domainByRecord.set(childDom.record, childDom);
		return {domain: childDom, ownsDomain: true};
	}

	function unloadCurrentLoaderContent(stopAndGc:Bool, fireUnloadEvent:Bool, runGcAfter:Bool):Void {
		if (_unloadingLoader)
			return;
		var hasAnything = loadedBranch != null || loaderContent != null || loadedBitmapDataObj != null;
		if (!hasAnything)
			return;
		_unloadingLoader = true;

		var branch = loadedBranch;
		loadedBranch = null;
		var contentObj = Std.downcast(loaderContent, SwfAvm2Object);
		var bmdObj = loadedBitmapDataObj;
		loadedBitmapDataObj = null;
		loaderContent = null;

		var liPeer = loaderInfoObj != null ? loaderInfoObj.uiPeer : null;
		if (liPeer != null) {
			liPeer.loaderContent = null;
			liPeer.loaderBytes = null;
			liPeer.loaderAppDomain = null;
			liPeer.loaderBytesLoaded = 0;
			liPeer.loaderBytesTotal = 0;
		}

		if (fireUnloadEvent && loaderInfoObj != null && !loaderInfoObj.disposed && liPeer != null) {
			try {
				liPeer.dispatchEventObject(makeEventRecord("unload", false, false));
			} catch (_:Dynamic) {}
		}

		if (contentObj != null && !contentObj.disposed) {
			if (contentObj.uiPeer != null && contentObj.uiPeer.parentObj == owner)
				removeChild(contentObj);
		}

		if (branch != null && ctx != null) {
			ctx.unloadBranchSwf(branch, stopAndGc, runGcAfter);
		}

		if (bmdObj != null && ctx != null && ctx.isDisposed) {
			if (contentObj != null && !contentObj.disposed)
				contentObj.dispose();
			if (!bmdObj.disposed)
				bmdObj.dispose();
		} else if (bmdObj != null && stopAndGc && runGcAfter && ctx != null && !ctx.isDisposed) {
			// Match native Flash Loader.unloadAndStop: detach loader references without
			// prematurely disposing Bitmap/BitmapData that AS3 callers (e.g. BitmapAssetLoader)
			// still retain; let AVM2 GC reap them once unreachable.
			try {
				ctx.runtime.collectGarbage();
			} catch (_:Dynamic) {}
		}

		_unloadingLoader = false;
	}

	function startLoaderUrl(rawUrl:String, lc:Null<SwfAvm2Record>):Void {
		if (ctx == null)
			return;
		var liObj = ensureLoaderInfoObj();
		var liPeer = liObj.uiPeer;
		liPeer.loaderUrl = rawUrl;
		var bytes = ctx.loadResourceBytes(rawUrl);
		if (bytes == null) {
			trace('[AVM2 Loader] Resource not found: $rawUrl');
			this.enqueuePeerAsync(() -> {
				var errEv = makeEventRecord("ioError", false, false, ["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				errEv.values.set("text", 'Loader resource not found: $rawUrl');
				liPeer.dispatchEventObject(errEv);
			});
			return;
		}
		var ba = new SwfAvm2ByteArray(owner.runtime, bytes.length);
		@:privateAccess ba.data = bytes.sub(0, bytes.length);
		@:privateAccess ba.byteLength = bytes.length;
		ba.position = 0;
		startLoaderBytes(ba, lc, rawUrl);
	}

	function startLoaderBytes(ba:Null<SwfAvm2ByteArray>, lc:Null<SwfAvm2Record>, rawUrl:String):Void {
		if (ctx == null)
			return;
		var liObj = ensureLoaderInfoObj();
		var liPeer = liObj.uiPeer;
		liPeer.loaderUrl = rawUrl;
		if (ba == null || ba.byteLength < 4) {
			this.enqueuePeerAsync(() -> {
				var errEv = makeEventRecord("ioError", false, false, ["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				errEv.values.set("text", "Empty bytes in Loader.loadBytes");
				liPeer.dispatchEventObject(errEv);
			});
			return;
		}
		var rawBytes = @:privateAccess ba.data.sub(0, ba.byteLength);
		liPeer.loaderBytes = ba;
		liPeer.loaderBytesLoaded = rawBytes.length;
		liPeer.loaderBytesTotal = rawBytes.length;

		var b0 = rawBytes.get(0);
		var b1 = rawBytes.get(1);
		var b2 = rawBytes.get(2);
		var isSwf = (b0 == "F".code || b0 == "C".code || b0 == "Z".code) && b1 == "W".code && b2 == "S".code;

		this.enqueuePeerAsync(() -> {
			if (owner.disposed || ctx == null || ctx.isDisposed)
				return;
			try {
				if (loadedBranch != null || loaderContent != null || loadedBitmapDataObj != null)
					unloadCurrentLoaderContent(true, true, false);

				if (isSwf) {
					var domInfo = resolveTargetDomain(lc);
					var loaded = ctx.loadBranchSwfBytes(rawBytes, domInfo.domain, domInfo.ownsDomain);
					loadedBranch = loaded;
					loaderContent = loaded.rootPeer;
					liPeer.loaderContent = loaded.rootPeer;
					liPeer.loaderAppDomain = domInfo.domain.record;
					liPeer.loaderWidth = loaded.movie.header != null ? loaded.movie.header.width : 800;
					liPeer.loaderHeight = loaded.movie.header != null ? loaded.movie.header.height : 600;
					if (loaded.rootPeer != null) {
						SwfAvm2UiPeer.ensure(ctx, loaded.rootPeer, PK_CONTAINER).loaderInfoObj = liObj;
						addChild(loaded.rootPeer);
					}
				} else {
					var decoded = ctx.decodeDisplayImage(rawBytes);
					var w = decoded != null ? decoded.width : 32;
					var h = decoded != null ? decoded.height : 32;
					var rgba = decoded != null ? decoded.rgba : Bytes.alloc(w * h * 4);
					var bmdObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.BitmapData", null, false);
					var bmdPeer = new SwfAvm2UiPeer(ctx, bmdObj, PK_BITMAP_DATA);
					bmdPeer.initBitmapDataRgba(w, h, rgba);
					bmdObj.uiPeer = bmdPeer;

					var bmpObj = @:privateAccess owner.runtime.allocateObject(null, null, "flash.display.Bitmap", null, false);
					var bmpPeer = new SwfAvm2UiPeer(ctx, bmpObj, PK_BITMAP);
					bmpObj.uiPeer = bmpPeer;
					bmpPeer.setBitmapDataObject(bmdObj);
					bmpPeer.loaderInfoObj = liObj;

					loadedBitmapDataObj = bmdObj;
					loaderContent = bmpObj;
					liPeer.loaderContent = bmpObj;
					liPeer.loaderWidth = w;
					liPeer.loaderHeight = h;
					addChild(bmpObj);
				}

				var progEv = makeEventRecord("progress", false, false, ["ProgressEvent", "flash.events.ProgressEvent"]);
				progEv.values.set("bytesLoaded", rawBytes.length);
				progEv.values.set("bytesTotal", rawBytes.length);
				liPeer.dispatchEventObject(progEv);
				liPeer.dispatchEventObject(makeEventRecord("init", false, false));
				liPeer.dispatchEventObject(makeEventRecord("complete", false, false));
			} catch (loadErr:Dynamic) {
				trace('[AVM2 Loader] Failed to load "$rawUrl": ${Std.string(loadErr)}\n' + haxe.CallStack.toString(haxe.CallStack.exceptionStack()));
				var errEv = makeEventRecord("ioError", false, false, ["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				errEv.values.set("text", '$rawUrl: ${Std.string(loadErr)}');
				liPeer.dispatchEventObject(errEv);
			}
		}, isSwf);
	}

	public static function sharedObjectFilePath(rawName:String):String
		return SwfAvm2SharedObject.filePath(rawName);

	public static function getSharedObject(runtime:SwfAvm2Runtime, name:String):SwfAvm2Record
		return SwfAvm2SharedObject.getLocal(runtime,name);

	// ---- GC traversal for UI peer fields ----

	public function traceRefs(enqueueVal:Dynamic->Void):Void {
		if (parentObj != null)
			enqueueVal(parentObj);
		for (ch in children)
			enqueueVal(ch);
		if (maskObj != null)
			enqueueVal(maskObj);
		if (scrollRect != null)
			enqueueVal(scrollRect);
		if (inlineImages != null) for (img in inlineImages) enqueueVal(img);
		if (lineFill != null) enqueueVal(lineFill);
		if (shaderFill != null) enqueueVal(shaderFill);
		if (accessibility != null) enqueueVal(accessibility);
		if (layoutLine != null) layoutLine.traceRoots(enqueueVal);
		if (soundTransformRec != null)
			enqueueVal(soundTransformRec);
		if (transformRec != null)
			enqueueVal(transformRec);
		if (colorTransformRec != null)
			enqueueVal(colorTransformRec);
		if (graphicsObj != null)
			enqueueVal(graphicsObj);
		if (gfxFillBitmapObj != null)
			enqueueVal(gfxFillBitmapObj);
		for (bmdRef in gfxBitmapRefs)
			enqueueVal(bmdRef);
		if (bitmapDataObj != null)
			enqueueVal(bitmapDataObj);
		if (defaultTextFormatRec != null)
			enqueueVal(defaultTextFormatRec);
		if (currentTextFormatRec != null)
			enqueueVal(currentTextFormatRec);
		if (loaderInfoObj != null)
			enqueueVal(loaderInfoObj);
		if (loaderContent != null)
			enqueueVal(loaderContent);
		if (loaderAppDomain != null)
			enqueueVal(loaderAppDomain);
		if (loaderBytes != null)
			enqueueVal(loaderBytes);
		if (loadedBitmapDataObj != null)
			enqueueVal(loadedBitmapDataObj);
		if (uncaughtErrorEventsObj != null)
			enqueueVal(uncaughtErrorEventsObj);
		if (urlData != null)
			enqueueVal(urlData);
		if (_namedUiWrappers != null) {
			for (_ => w in _namedUiWrappers)
				enqueueVal(w);
		}
		if (_listeners != null) {
			for (_ => list in _listeners)
				for (e in list)
					enqueueVal(e.listener);
		}
	}

	public function dispose():Void {
		if (transfer != null) transfer.cancel();
		if (accessibility != null) accessibility.detach();
		accessibility = null;
		if (textLines != null) textLines.dispose();
		uiTransformDirty = false;
		gfxMeshDirty = false;
		if (kind == PK_LOADER && (loadedBranch != null || loaderContent != null || loadedBitmapDataObj != null)) {
			unloadCurrentLoaderContent(true, false, false);
		}
		if (kind == PK_TIMER && ctx != null) {
			timerRunning = false;
			ctx.cancelTimerObject(owner);
		}
		soundStopFn = null;
		pcm = null;
		layoutLine = null;
		inlineImages = null;
		owner.runtime.gameInput.removeObserver(this);
		owner.runtime.sensors.remove(this);
		if (ctx != null) {
			ctx.enterFramePeers.remove(this);
			ctx.queries.remove(this);
			ctx.dirtyBitmaps.remove(this);
			ctx.activeSoundChannels.remove(this);
			if (inDirtyTransforms) {
				inDirtyTransforms = false;
				ctx.dirtyTransforms.remove(this);
			}
			if (inDirtyGraphics) {
				inDirtyGraphics = false;
				ctx.dirtyGraphics.remove(this);
			}
		}
		if (bitmapDataObj != null && bitmapDataObj.uiPeer != null)
			bitmapDataObj.uiPeer.bitmapUsers.remove(this);
		bitmapUsers.resize(0);
		if (ctx != null) {
			ctx.pointerInterestCount -= pointerListenerCount;
			if (pointerButtonCounted) ctx.pointerInterestCount--;
		}
		pointerListenerCount = 0;
		pointerButtonCounted = false;
		if (_listeners != null)
			_listeners.clear();
		_cachedEvList = null;
		_cachedEvGen = -1;
		if (_namedUiWrappers != null)
			_namedUiWrappers.clear();
		children.resize(0);
		parentObj = null;
		if (bitmapOverlayText != null) {
			bitmapOverlayText.dispose();
			bitmapOverlayText = null;
		}
		clearGraphicsBatches();
		gfxFillTile = null;
		shaderFill = null;
		lineFill = null;
		gfxFillBitmapObj = null;
		if (graphicsMeshNode != null) {
			graphicsMeshNode.remove();
			graphicsMeshNode.dispose();
			graphicsMeshNode = null;
		}
		if (retainedBitmapTile != null && ctx != null) {
			ctx.releaseManagedTile(retainedBitmapTile);
			retainedBitmapTile = null;
		}
		bitmapImage = null;
		displayText = null;
		if (bmdTile != null && ctx != null) {
			ctx.releaseManagedTile(bmdTile);
			bmdTile = null;
		}
		bmdRgba = null;
		if (ownsContainerNode && containerNode != null) {
			ownsContainerNode = false;
			var cn = containerNode;
			containerNode = null;
			cn.remove();
			cn.dispose();
		} else {
			containerNode = null;
			leafNode = null;
		}
	}

	static function safeNum(v:Dynamic, fallback:Float):Float {
		var n = SwfAvm2Builtins.toNumber(v);
		return Math.isNaN(n) ? fallback : n;
	}
}

