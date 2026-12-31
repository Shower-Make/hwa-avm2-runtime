package swf;
import display.Affine2D;
import display.BlendMode;
import display.MatrixOps;
import format.swf.Data.BlendMode as SwfBlendMode;
import haxe.ds.ObjectMap;
import swf.avm2.SwfAvm2DisplayBridge;
import swf.avm2.SwfAvm2Runtime;
import swf.SwfGeometry;
import tools.geom.Bounds;

import swf.SwfDisplayHost.SwfTimelineDisplay;
import display.IDisplayNode;
import display.IDisplayObject;
import display.ui.IDisplayText;
import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfFilterSpecOps;
import swf.SwfModel.SwfFrame;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;
import swf.SwfModel.SwfSoundEvent;

/** Stateful MovieClip / SimpleButton instance backed by the project's engine-neutral display tree. */
class SwfMovieClipInstance {
	static final EMPTY_ADDED:Array<SwfMovieClipInstance> = [];
	static final EMPTY_FILTERS:Array<SwfFilterSpec> = [];
	static final EMPTY_NESTED:Array<{depth:Int, state:ClipState}> = [];

	static final scratchStalePool:Array<Array<Int>> = [];
	static final childrenMapPool:Array<Map<Int, SwfTimelineChild>> = [];
	static final EMPTY_DISPOSED_CHILDREN:Map<Int, SwfTimelineChild> = new Map();

	static final labelIndexCache:ObjectMap<Array<SwfFrame>, Map<String, Int>> = new ObjectMap();

	public static function evictMovieCache(movie:SwfMovie):Void {
		if (movie == null) return;
		if (movie.frames != null)
			labelIndexCache.remove(movie.frames);
		if (movie.symbols != null) {
			for (sym in movie.symbols) {
				if (sym != null && sym.frames != null)
					labelIndexCache.remove(sym.frames);
			}
		}
	}

	public var node(default, null):IDisplayObject;
	public var currentFrame(default, null):Int = 0;
	public var playing(default, null):Bool = true;
	public var isSimpleButton(default, null):Bool = false;
	public var placedName:Null<String> = null;
	public var totalFrames(get, never):Int;
	public final movie:SwfMovie;
	public final characterId:Int;
	public final runtimeRef:Null<ISwfTimelineRuntime>;
	public var parentClip(default, null):Null<SwfMovieClipInstance>;
	public var avm2Peer:Null<Dynamic> = null;
	public var scriptQueue:Null<ISwfFrameScriptQueue>;
	public var onPlayback:Null<(Int, Bool)->Void>;
	public var onSound:Null<SwfSoundEvent->Void>;
	public var deferSound:Null<(Void->Void)->Void>;
	public var scenePlacement:Null<Void->Affine2D>;
	public var originAlias:Null<String>;
	var transferred:Map<Int, Int>;

	final backend:SwfTimelineDisplay;
	final createLeaf:Null<SwfSymbol->IDisplayNode>;
	final runtime:Null<ISwfTimelineRuntime>;
	final avm2:Null<SwfAvm2Runtime>;
	final frames:Array<SwfFrame>;
	final selfSymbol:Null<SwfSymbol>;
	var children:Map<Int, SwfTimelineChild>;
	var childCount = 0;
	var _named:Null<Map<String, SwfTimelineChild>> = null;
	var _namedKeys:Null<Array<String>> = null;
	public inline function namedDisplayNames():Null<Array<String>> return _namedKeys;
	var masks:SwfMaskStack;
	var initialized = false;
	var disposed = false;
	var entering = false;
	var transitions = 0;
	var pendingFrame = -1;
	var frameSerial = 0;
	public var revision(default, null):Int = 0;

	function invalidate():Void {
		revision++;
		if (parentClip != null) parentClip.invalidate();
	}
	var authoredBlendMode:Null<SwfBlendMode>;
	var authoredFilters:Null<Array<SwfFilterSpec>>;
	var scriptBlendMode:Null<BlendMode>;
	var scriptBlendModeName:Null<String>;
	var scriptFilters:Null<Array<SwfFilterSpec>>;
	var scriptFiltersSet = false;

	public function new(movie:SwfMovie, backend:SwfTimelineDisplay, ?createLeaf:SwfSymbol->IDisplayNode,
			?framesOverride:Array<SwfFrame>, ?nodeOverride:IDisplayObject, ?ancestryOverride:Array<SwfSymbol>,
			?runtime:ISwfTimelineRuntime, characterId:Int = 0, ?parentClip:SwfMovieClipInstance,
			deferStartup:Bool = false, ?selfSymbolOverride:SwfSymbol) {
		this.movie = movie;
		this.frames = framesOverride != null ? framesOverride : (movie == null ? [] : movie.frames);
		this.backend = backend;
		this.createLeaf = createLeaf;
		this.runtime = runtime;
		this.avm2 = Std.downcast(runtime, SwfAvm2Runtime);
		this.runtimeRef = runtime;
		this.characterId = characterId;
		this.parentClip = parentClip;
		this.selfSymbol = selfSymbolOverride != null
			? selfSymbolOverride
			: (ancestryOverride != null && ancestryOverride.length > 0 ? ancestryOverride[ancestryOverride.length - 1] : null);
		if (this.selfSymbol != null && this.selfSymbol.isButton) {
			this.isSimpleButton = true;
			this.playing = false;
		}
		this.children = childrenMapPool.length > 0 ? childrenMapPool.pop() : new Map();
		this.node = nodeOverride == null
			? (backend.createRoot())
			: nodeOverride;
		if (parentClip == null && !deferStartup) {
			try start() catch (error:Dynamic) {
				dispose();
				throw error;
			}
		}
	}

	public static function fromSymbol(movie:SwfMovie, id:Int, backend:SwfTimelineDisplay,
			?createLeaf:SwfSymbol->IDisplayNode, ?runtime:ISwfTimelineRuntime, deferStartup:Bool = false):SwfMovieClipInstance {
		var resolved = resolveSymbol(movie, id);
		if (resolved == null || !(resolved.symbol.definition.match(TClip(_, _, _)) || resolved.symbol.definition.match(TButton(_, _, _))))
			throw 'SWF character $id is not a MovieClip or SimpleButton';
		return new SwfMovieClipInstance(resolved.movie, backend, createLeaf, resolved.symbol.frames,
			null, null, runtime, resolved.symbol.characterId, null, deferStartup, resolved.symbol);
	}

	function hasAncestorSymbol(sym:SwfSymbol):Bool {
		var cur:SwfMovieClipInstance = this;
		while (cur != null) {
			if (cur.selfSymbol == sym) return true;
			cur = cur.parentClip;
		}
		return false;
	}

	inline function get_totalFrames():Int return frames.length;

	public function sceneIndex():Int {
		if (movie == null || characterId != 0 || movie.scenes.length == 0) return -1;
		var i = movie.scenes.length - 1;
		while (i >= 0 && movie.scenes[i].offset > currentFrame) i--;
		return i;
	}

	public function stepScene(delta:Int):Void {
		var current = sceneIndex();
		if (current < 0) return;
		var index = current + delta;
		if (index >= 0 && index < movie.scenes.length) gotoFrame(movie.scenes[index].offset,true);
	}

	public function currentFrameLabel():Null<String>
		return frames.length == 0 ? null : frames[currentFrame].label;

	public function currentLabel():Null<String> {
		var index = frames.length == 0 ? -1 : currentFrame;
		while (index >= 0) {
			var label = frames[index--].label;
			if (label != null) return label;
		}
		return null;
	}

	public function frameForLabel(label:String):Int {
		if (label == null || frames.length == 0) return -1;
		var map = labelIndexCache.get(frames);
		if (map == null) {
			map = new Map<String, Int>();
			for (i in 0...frames.length) {
				var lbl = frames[i].label;
				if (lbl != null && !map.exists(lbl))
					map.set(lbl, i);
			}
			labelIndexCache.set(frames, map);
		}
		var idx = map.get(label);
		return idx == null ? -1 : idx;
	}

	public function getNamedClip(name:String):Null<SwfMovieClipInstance> {
		if (_named == null) return null;
		var child = _named.get(name);
		return child == null ? null : child.clip;
	}

	public function getNamedEditText(name:String):Null<IDisplayText> {
		if (_named == null) return null;
		var child = _named.get(name);
		return child == null ? null : child.editText;
	}

	public function getNamedNode(name:String):Null<IDisplayNode> {
		if (_named == null) return null;
		var child = _named.get(name);
		return child == null ? null : child.node;
	}

	/** Ordered list of currently placed nested MovieClips/SimpleButtons (depth-sorted). */
	public function placedChildClips():Array<SwfMovieClipInstance> {
		var out:Array<SwfMovieClipInstance> = [];
		if (frames.length == 0) return out;
		for (placement in frames[currentFrame].placements) {
			var child = children.get(placement.depth);
			if (child != null && child.clip != null && !child.clip.disposed)
				out.push(child.clip);
		}
		return out;
	}

	/** Static text on this timeline only, in display depth order. */
	public function visitStaticText(visit:(swf.SwfModel.SwfStaticRun,Affine2D)->Void):Void {
		if (disposed || frames.length == 0) return;
		for (placement in frames[currentFrame].placements) {
			var child = children.get(placement.depth);
			if (child == null || child.symbol == null || child.symbol.staticRuns == null) continue;
			var local = MatrixOps.localOf(child.node);
			for (run in child.symbol.staticRuns) visit(run,MatrixOps.multiply(run.matrix,local));
		}
	}

	/** Local untransformed bounding box of this clip's placed children. */
	public function localBounds():Null<Bounds> {
		return geometry({a: 1, b: 0, c: 0, d: 1, x: 0, y: 0});
	}

	public function sceneMatrix():Affine2D {
		var local = MatrixOps.localOf(node);
		if (parentClip != null) return MatrixOps.multiply(local, parentClip.sceneMatrix());
		return scenePlacement == null ? local : MatrixOps.multiply(local, scenePlacement());
	}

	public function sceneBounds(?childName:String):Null<Bounds> {
		var matrix = sceneMatrix();
		if (childName == null) return geometry(matrix);
		if (childName == originAlias && (_named == null || !_named.exists(childName))) {
			var origin = new Bounds();
			origin.set(matrix.x, matrix.y, 0, 0);
			return origin;
		}
		return namedGeometry(childName, matrix);
	}

	/** Authoring order and live bounds are exposed separately so a host can filter placements first. */
	public inline function currentPlacements():haxe.ds.ReadOnlyArray<swf.SwfModel.SwfPlacement>
		return frames.length == 0 ? [] : frames[currentFrame].placements;

	public function placementGeometry(depth:Int, matrix:Affine2D):Null<Bounds> {
		var child = children.get(depth);
		if (child == null) return null;
		var local = child.node.getLocalMatrix();
		var m = local == null ? matrix : MatrixOps.multiply(local, matrix);
		return child.clip != null ? child.clip.geometry(m) : SwfGeometry.symbolTransformedBounds(movie, child.symbol.characterId, m);
	}

	public function namedGeometry(name:String, matrix:Affine2D):Null<Bounds> {
		if (_named == null) return null;
		var child = _named.get(name);
		if (child == null) return null;
		var local = MatrixOps.localOf(child.node);
		var transform = MatrixOps.multiply(local, matrix);
		if (child.clip != null) return child.clip.geometry(transform);
		return SwfGeometry.symbolTransformedBounds(movie, child.symbol.characterId, transform);
	}

	public function geometry(matrix:Affine2D, ?preferred:String):Null<Bounds> {
		if (isSimpleButton && selfSymbol != null && selfSymbol.buttonHitPlacements != null && preferred == null) {
			var btnRes = new Bounds();
			for (hp in selfSymbol.buttonHitPlacements) {
				var hm = MatrixOps.multiply(hp.transform, matrix);
				var hb = SwfGeometry.symbolTransformedBounds(movie, hp.characterId, hm);
				if (hb != null && !hb.isEmpty())
					SwfGeometry.unionInto(btnRes, hb);
			}
			if (!btnRes.isEmpty()) return btnRes;
		}
		var selected = (preferred == null || _named == null) ? null : _named.get(preferred);
		var result = new Bounds();
		for (child in children) {
			if (selected != null && child != selected) continue;
			var m = MatrixOps.multiply(MatrixOps.localOf(child.node), matrix);
			var b = child.clip == null ? SwfGeometry.symbolTransformedBounds(movie, child.symbol.characterId, m)
				: child.clip.geometry(m);
			if (b == null || b.isEmpty()) continue;
			SwfGeometry.unionInto(result, b);
		}
		return result.isEmpty() ? null : result;
	}

	public function takeNamedClip(name:String, ?destination:IDisplayObject):Null<SwfMovieClipInstance> {
		if (_named == null) return null;
		var child = _named.get(name);
		if (child == null || child.clip == null) return null;
		for (depth => item in children) if (item == child) {
			if (transferred == null) transferred = [];
			transferred.set(depth, child.instanceId);
			if (children.remove(depth)) childCount--;
			_named.remove(name);
			if (_namedKeys != null) _namedKeys.remove(name);
			var takenClip = child.clip;
			if (destination != null) destination.addChild(child.node);
			else child.node.remove();
			takenClip.onSound = soundRoot().onSound;
			takenClip.parentClip = null;
			child.releaseTransferredWrapper();
			invalidate();
			return takenClip;
		}
		return null;
	}

	/** Hide/remove a named timeline child (whether clip, editText, or shape) when AS3 calls removeChild(namedRef). */
	public function removeNamedTimelineChild(name:String, disposeChild:Bool = true):Bool {
		if (_named == null) return false;
		var child = _named.get(name);
		if (child == null) return false;
		for (depth => item in children) if (item == child) {
			if (transferred == null) transferred = [];
			transferred.set(depth, child.instanceId);
			if (children.remove(depth)) childCount--;
			_named.remove(name);
			if (_namedKeys != null) _namedKeys.remove(name);
			if (disposeChild) {
				child.dispose();
			} else {
				if (child.node != null) child.node.remove();
				if (child.clip != null) child.clip.parentClip = null;
				child.releaseTransferredWrapper();
			}
			invalidate();
			return true;
		}
		return false;
	}

	public function captureTimeline():ClipState {
		var nested:Array<{depth:Int, state:ClipState}> = null;
		for (depth => child in children) if (child.clip != null) {
			if (nested == null) nested = [];
			nested.push({depth:depth, state:child.clip.captureTimeline()});
		}
		var uid = avm2 != null ? avm2.clipUidFor(this) : 0;
		return {frame:currentFrame, playing:playing, nested:nested ?? EMPTY_NESTED, transferred:transferred?.copy(), clipUid:uid};
	}

	public function restoreTimeline(state:ClipState):Void {
		var rebuild = !initialized || transferred != null || state.transferred != null || currentFrame != state.frame;
		initialized = true;
		transferred = state.transferred?.copy();
		if (rebuild) enterFrame(state.frame, false, false, false);
		playing = state.playing;
		if (state.clipUid != null && state.clipUid > 0)
			avm2?.rebindRestoredClip(this, state.clipUid);
		for (item in state.nested) children.get(item.depth)?.clip?.restoreTimeline(item.state);
	}

	public function captureScriptDisplayOverrides():{scriptBlendModeName:Null<String>, scriptFilters:Null<Array<SwfFilterSpec>>} {
		return {
			scriptBlendModeName: scriptBlendModeName,
			scriptFilters: scriptFiltersSet ? SwfFilterSpecOps.copyList(scriptFilters) : null
		};
	}

	public function restoreScriptDisplayOverrides(blendName:Null<String>, filters:Null<Array<SwfFilterSpec>>):Void {
		if (blendName != null) {
			setDisplayBlendModeName(blendName);
		} else {
			scriptBlendMode = null;
			scriptBlendModeName = null;
			SwfDisplayEffects.applyBlend(node, authoredBlendMode);
		}
		if (filters != null) {
			setDisplayFilters(filters);
		} else {
			scriptFiltersSet = false;
			scriptFilters = null;
			node.filters.setSwfFilters(authoredFilters == null ? EMPTY_FILTERS : authoredFilters);
		}
	}

	public function getNamedCharacterId(name:String):Int {
		if (_named == null) return -1;
		var child = _named.get(name);
		return child == null ? -1 : child.symbol.characterId;
	}

	public function hasNamedDisplay(name:String):Bool
		return (_named != null && _named.exists(name)) || (originAlias != null && name == originAlias);

	public function getNamedTransform(name:String):Null<Affine2D> {
		if (_named == null) return null;
		var child = _named.get(name);
		return child == null ? null : child.node.getLocalMatrix();
	}

	public function findFirstByCharacterId(id:Int):Null<SwfMovieClipInstance> {
		if (characterId == id) return this;
		for (child in children) {
			if (child.clip == null) continue;
			var found = child.clip.findFirstByCharacterId(id);
			if (found != null) return found;
		}
		return null;
	}

	function start(fireFrameScript:Bool = true, notifyCreate:Bool = true):Void {
		if (initialized || disposed) return;
		initialized = true;
		enterFrame(0, true, fireFrameScript, notifyCreate);
	}

	function tickPlacedChildClips():Void {
		if (frames.length == 0 || childCount == 0) return;
		var placements = frames[currentFrame].placements;
		// Snapshot references before callbacks can remove or replace siblings.
		var first:SwfMovieClipInstance = null;
		var childClips:Array<SwfMovieClipInstance> = null;
		for (placement in placements) {
			var child = children.get(placement.depth);
			if (child != null && child.clip != null) {
				if (first == null) first = child.clip;
				else {
					if (childClips == null) childClips = [];
					childClips.push(child.clip);
				}
			}
		}
		if (first != null && first.parentClip == this && !first.disposed) first.tick();
		if (childClips != null) {
			for (clip in childClips) if (clip != null && clip.parentClip == this && !clip.disposed) clip.tick();
		}
	}

	public function tick():Void {
		ensureAlive();
		if (parentClip == null)
			runtime?.advanceLogicalClock(1.0);
		var serial = frameSerial;
		runtime?.onEnterFrame(this);
		tickPlacedChildClips();
		if (!disposed && !isSimpleButton && playing && frames.length > 1 && serial == frameSerial)
			enterFrame((currentFrame + 1) % frames.length);
	}

	public function tickNestedTimelines():Void {
		ensureAlive();
		runtime?.onEnterFrame(this);
		tickPlacedChildClips();
	}

	public function tickEnterFrame():Void runtime?.onEnterFrame(this);

	public function replayCurrentFrameScripts():Void {
		ensureAlive();
		if (runtime != null && frames.length != 0) runtime.onFrame(this);
		for (child in children) if (child.clip != null && !child.clip.disposed)
			child.clip.replayCurrentFrameScripts();
	}

	public function startTimeline():Void {
		ensureAlive();
		start();
	}

	/** Switch a TButton instance to state 0 (up), 1 (over), or 2 (down). */
	public function setButtonState(stateIdx:Int):Void {
		if (disposed || !isSimpleButton || frames.length == 0) return;
		var clamped = stateIdx < 0 ? 0 : (stateIdx >= frames.length ? frames.length - 1 : stateIdx);
		if (clamped != currentFrame)
			enterFrame(clamped, false, false, false);
	}

	public function gotoFrame(index:Int, play:Bool = false):Void {
		ensureAlive();
		if (frames.length == 0) {
			currentFrame = 0;
			playing = play;
			return;
		}
		playing = isSimpleButton ? false : play;
		var target = ((index % frames.length) + frames.length) % frames.length;
		if (entering && target != currentFrame && transitions >= 64) {
			playing = false;
			pendingFrame = -1;
			throw 'SWF frame jump limit exceeded on character $characterId';
		}
		if (entering) pendingFrame = target;
		else if (target != currentFrame) enterFrame(target);
	}

	public function restoreFrame(index:Int):Void {
		ensureAlive();
		if (frames.length == 0) { currentFrame = 0; return; }
		var target = ((index % frames.length) + frames.length) % frames.length;
		playing = false;
		if (target != currentFrame) enterFrame(target, false, false);
	}

	public function play():Void {
		ensureAlive();
		if (isSimpleButton) return;
		playing = true;
		if (onPlayback != null) onPlayback(currentFrame, true);
	}

	public function stop():Void {
		ensureAlive();
		playing = false;
		if (onPlayback != null) onPlayback(currentFrame, false);
	}

	public function getDisplayBlendMode():BlendMode return node.blendMode;

	public function setDisplayBlendMode(value:BlendMode):Void {
		ensureAlive();
		scriptBlendMode = value;
		scriptBlendModeName = SwfAvm2DisplayBridge.blendModeName(value);
		node.blendMode = value;
	}

	public function setDisplayBlendModeName(value:String):Void {
		ensureAlive();
		scriptBlendModeName = SwfAvm2DisplayBridge.normalizeBlendModeName(value);
		scriptBlendMode = SwfAvm2DisplayBridge.blendModeValue(scriptBlendModeName);
		node.blendMode = scriptBlendMode;
	}

	public function getDisplayBlendModeName():String
		return scriptBlendModeName != null
			? scriptBlendModeName
			: SwfAvm2DisplayBridge.flashBlendModeName(authoredBlendMode);

	public function getDisplayFilters():Array<SwfFilterSpec>
		return SwfFilterSpecOps.copyList(scriptFiltersSet ? scriptFilters : authoredFilters);

	public function setDisplayFilters(filters:Array<SwfFilterSpec>):Void {
		ensureAlive();
		scriptFiltersSet = true;
		scriptFilters = SwfFilterSpecOps.copyList(filters);
		if (scriptFilters == null) scriptFilters = [];
		node.filters.setSwfFilters(scriptFilters);
	}

	function applyTimelineEffects(blendMode:Null<SwfBlendMode>, filters:Null<Array<SwfFilterSpec>>):Void {
		if (authoredBlendMode != blendMode) {
			authoredBlendMode = blendMode;
			if (scriptBlendMode == null) SwfDisplayEffects.applyBlend(node, blendMode);
		} else if (scriptBlendMode == null && blendMode != null) {
			SwfDisplayEffects.applyBlend(node, blendMode);
		}
		var hasNewFilters = filters != null && filters.length > 0;
		var hadOldFilters = authoredFilters != null && authoredFilters.length > 0;
		if (hasNewFilters || hadOldFilters) {
			authoredFilters = hasNewFilters ? SwfFilterSpecOps.copyList(filters) : null;
			if (!scriptFiltersSet) node.filters.setSwfFilters(hasNewFilters ? filters : EMPTY_FILTERS);
		}
	}

	function soundRoot():SwfMovieClipInstance {
		var root = this;
		while (root.parentClip != null) root = root.parentClip;
		return root;
	}

	function dispatchSound(event:SwfSoundEvent):Void {
		var root = soundRoot();
		if (root.onSound == null) return;
		if (root.deferSound == null) {
			root.onSound(event);
			return;
		}
		root.deferSound(() -> {
			var output = soundRoot().onSound;
			if (output != null) output(event);
		});
	}

	function enterFrame(index:Int, first:Bool = false, fireFrameScript:Bool = true, notifyCreate:Bool = true):Void {
		entering = true;
		try {
			transitions = 0;
			do {
				transitions++;
				pendingFrame = -1;
				currentFrame = index;
				frameSerial++;
				invalidate();
				var added = frames.length == 0 ? EMPTY_ADDED : applyFrame(index);
				if (first && notifyCreate && runtime != null) runtime.onCreate(this);
				first = false;
				for (clip in added) clip.start(true, true);
				if (avm2 != null && !disposed)
					avm2.onTimelineFrameApplied(this);
				if (fireFrameScript && !disposed && frames.length != 0) {
					for (sound in frames[index].sounds) dispatchSound(sound);
					if (runtime != null) runtime.onFrame(this);
				}
				index = pendingFrame;
			} while (!disposed && index >= 0 && index != currentFrame);
		} catch (error:Dynamic) {
			entering = false;
			pendingFrame = -1;
			throw error;
		}
		entering = false;
		pendingFrame = -1;
	}

	// Snapshot stale depths in the existing map order before disposal callbacks run.
	function removeStaleChildren():Void {
		var staleDepths:Array<Int> = scratchStalePool.length > 0 ? scratchStalePool.pop() : [];
		for (depth in children.keys())
			if (children.get(depth).seenFrame != frameSerial)
				staleDepths.push(depth);
		for (depth in staleDepths) {
			var stale = children.get(depth);
			if (stale != null) stale.dispose();
			if (children.remove(depth)) childCount--;
		}
		staleDepths.resize(0);
		if (scratchStalePool.length < 32) scratchStalePool.push(staleDepths);
	}

	function applyFrame(index:Int):Array<SwfMovieClipInstance> {
		var frame = frames[index];
		var added:Array<SwfMovieClipInstance> = null;
		if (_named != null) _named.clear();
		if (_namedKeys != null) _namedKeys.resize(0);

		// Mark surviving depths in place. Stable frames need neither a temporary
		// presence map nor IntMap.keys(), which allocates a snapshot on HashLink.
		var unseen = childCount;
		var retained:Map<Int, Int> = null;
		if (unseen > 0 || transferred != null) {
			for (placement in frame.placements) {
				if (transferred != null && transferred.get(placement.depth) == placement.instanceId) {
					if (retained == null) retained = [];
					retained.set(placement.depth, placement.instanceId);
				} else if (unseen > 0) {
					var old = children.get(placement.depth);
					if (old != null && old.seenFrame != frameSerial) {
						old.seenFrame = frameSerial;
						unseen--;
						if (unseen == 0 && transferred == null) break;
					}
				}
			}
			transferred = retained;
			if (unseen > 0) removeStaleChildren();
		}

		var displayIndex = 0;
		var usedMask = false;
		if (masks != null) masks.begin();
		for (placement in frame.placements) {
			if (retained != null && retained.get(placement.depth) == placement.instanceId) continue;
			var resMovie = movie;
			var resSym = movie == null ? null : movie.symbols.get(placement.characterId);
			if (resSym == null && movie != null) {
				var imp = movie.importedSymbols.get(placement.characterId);
				if (imp != null && imp.library != null && imp.externalCharacterId != null) {
					resMovie = imp.library;
					resSym = resMovie.symbols.get(imp.externalCharacterId);
				}
			}
			if (resSym == null) {
				var unresolved = children.get(placement.depth);
				if (unresolved != null) {
					unresolved.dispose();
					if (children.remove(placement.depth)) childCount--;
				}
				continue;
			}

			var child = children.get(placement.depth);
			if (child == null || child.symbol != resSym || child.instanceId != placement.instanceId) {
				if (child != null) child.dispose();
				child = createChild(resMovie, resSym, placement.instanceId);
				if (!children.exists(placement.depth)) childCount++;
				child.seenFrame = frameSerial;
				children.set(placement.depth, child);
				if (child.clip != null) {
					if (added == null) added = [];
					added.push(child.clip);
				}
			}
			if (child.clip != null && placement.instanceName != null)
				child.clip.placedName = placement.instanceName;
			var isMask = placement.clipDepth != null && placement.clipDepth > placement.depth;
			if (isMask) {
				usedMask = true;
				if (masks == null) {
					masks = new SwfMaskStack(node, backend);
					masks.begin(displayIndex);
				}
			}
			if (masks != null) masks.add(placement, child.node);
			else {
				if (node.getChildAt(displayIndex) != child.node) node.addChildAt(child.node, displayIndex);
				displayIndex++;
			}
			child.node.setLocalMatrix(placement.transform);
			child.node.alpha = placement.alpha;
			if (placement.visible != null) child.node.visible = placement.visible;
			var pFilters = placement.filters;
			if (child.clip != null) {
				child.clip.applyTimelineEffects(placement.blendMode, pFilters);
			} else {
				var hasPFilters = pFilters != null && pFilters.length > 0;
				if (child.authoredBlend != placement.blendMode) {
					SwfDisplayEffects.applyBlend(child.node, placement.blendMode);
					child.authoredBlend = placement.blendMode;
				}
				var hadCFilters = child.authoredFilters != null && child.authoredFilters.length > 0;
				if (!child.filtersInitialized) {
					if (hasPFilters || pFilters != null)
						child.node.filters.setSwfFilters(hasPFilters ? pFilters : EMPTY_FILTERS);
					child.authoredFilters = hasPFilters ? SwfFilterSpecOps.copyList(pFilters) : null;
					child.filtersInitialized = true;
				} else if ((hasPFilters || hadCFilters) && !SwfFilterSpecOps.equalsLists(child.authoredFilters, pFilters)) {
					child.node.filters.setSwfFilters(hasPFilters ? pFilters : EMPTY_FILTERS);
					child.authoredFilters = hasPFilters ? SwfFilterSpecOps.copyList(pFilters) : null;
				}
			}
			child.node.filters.setColorTransform(isMask ? null : placement.colorTransform);
			if (placement.instanceName != null) {
				if (_named == null) _named = new Map();
				if (_namedKeys == null) _namedKeys = [];
				else if (_named.exists(placement.instanceName)) _namedKeys.remove(placement.instanceName);
				_namedKeys.push(placement.instanceName);
				_named.set(placement.instanceName, child);
			}
		}

		if (masks != null) {
			masks.finish();
			// finish disposed all stale groups. Future unmasked frames can
			// place directly until another clipDepth range appears.
			if (!usedMask) masks = null;
		}
		return added ?? EMPTY_ADDED;
	}

	function createChild(symbolMovie:SwfMovie, symbol:SwfSymbol, instanceId:Int):SwfTimelineChild {
		var displayNode:IDisplayNode;
		var nested:SwfMovieClipInstance = null;
		var editText:IDisplayText = null;
		if (symbol.editText != null) {
			var def = symbol.editText;
			var container = backend.createRoot();
			editText = backend.createText(container);
			if (editText != null) {
				editText.node.x = def.x;
				editText.node.y = def.y;
				editText.node.alpha = def.alpha;
				editText.fieldWidth = def.width;
				editText.fieldHeight = def.height;
				editText.fontSize = def.fontSize;
				editText.textColor = def.textColor;
				editText.align = def.align;
				editText.wordWrap = def.wordWrap;
				editText.text = def.initialText;
			}
			displayNode = container;
		} else {
			switch (symbol.definition) {
				case TClip(_, _, _), TButton(_, _, _):
					var container = backend.createRoot();
					displayNode = container;
					if (!hasAncestorSymbol(symbol)) {
						nested = new SwfMovieClipInstance(symbolMovie, backend, createLeaf, symbol.frames,
							container, null, runtime, symbol.characterId, this, false, symbol);
					}
				default:
					displayNode = createLeaf == null ? null : createLeaf(symbol);
					if (displayNode == null) displayNode = backend.createRoot();
			}
		}
		return SwfTimelineChild.acquire(symbol, displayNode, nested, editText, instanceId);
	}

	static function resolveSymbol(movie:SwfMovie, characterId:Int):Null<{movie:SwfMovie, symbol:SwfSymbol}> {
		if (movie == null) return null;
		var symbol = movie.symbols.get(characterId);
		if (symbol != null) return {movie: movie, symbol: symbol};
		var imported = movie.importedSymbols.get(characterId);
		if (imported == null || imported.library == null || imported.externalCharacterId == null) return null;
		symbol = imported.library.symbols.get(imported.externalCharacterId);
		return symbol == null ? null : {movie: imported.library, symbol: symbol};
	}

	public function dispose():Void {
		if (disposed) return;
		disposed = true;
		var ch = children;
		children = EMPTY_DISPOSED_CHILDREN;
		childCount = 0;
		for (child in ch) child.dispose();
		ch.clear();
		if (ch != EMPTY_DISPOSED_CHILDREN && childrenMapPool.length < 256)
			childrenMapPool.push(ch);
		if (_named != null) {
			_named.clear();
			_named = null;
		}
		_namedKeys = null;
		if (masks != null) {
			masks.dispose();
			masks = null;
		}
		transferred = null;
		parentClip = null;
		scenePlacement = null;
		scriptQueue = null;
		onPlayback = null;
		onSound = null;
		deferSound = null;
		if (runtime != null) runtime.onDispose(this);
		avm2Peer = null;
		node.dispose();
	}

	function ensureAlive():Void {
		if (disposed) throw "SWF MovieClip instance has been disposed";
	}
}

typedef ClipState = {
	var frame:Int;
	var playing:Bool;
	var nested:Array<{depth:Int, state:ClipState}>;
	var transferred:Null<Map<Int, Int>>;
	@:optional var clipUid:Int;
}

private class SwfTimelineChild {
	static final pool:Array<SwfTimelineChild> = [];

	public var symbol:SwfSymbol;
	public var node:IDisplayNode;
	public var clip:Null<SwfMovieClipInstance>;
	public var editText:Null<IDisplayText>;
	public var instanceId:Int;
	public var seenFrame:Int;
	public var authoredBlend:Null<SwfBlendMode>;
	public var authoredFilters:Null<Array<SwfFilterSpec>>;
	public var filtersInitialized = false;

	function new(symbol:SwfSymbol, node:IDisplayNode,
			clip:Null<SwfMovieClipInstance>, editText:Null<IDisplayText>, instanceId:Int) {
		this.symbol = symbol;
		this.node = node;
		this.clip = clip;
		this.editText = editText;
		this.instanceId = instanceId;
	}

	public static inline function acquire(symbol:SwfSymbol, node:IDisplayNode,
			clip:Null<SwfMovieClipInstance>, editText:Null<IDisplayText>, instanceId:Int):SwfTimelineChild {
		if (pool.length > 0) {
			var item = pool.pop();
			item.symbol = symbol;
			item.node = node;
			item.clip = clip;
			item.editText = editText;
			item.instanceId = instanceId;
			item.authoredBlend = null;
			item.authoredFilters = null;
			item.filtersInitialized = false;
			return item;
		}
		return new SwfTimelineChild(symbol, node, clip, editText, instanceId);
	}

	public function releaseTransferredWrapper():Void {
		symbol = null;
		node = null;
		clip = null;
		editText = null;
		authoredBlend = null;
		authoredFilters = null;
		filtersInitialized = false;
		if (pool.length < 512) pool.push(this);
	}

	public function dispose():Void {
		if (clip != null) clip.dispose();
		else {
			if (editText != null) editText.dispose();
			if (node != null) node.dispose();
		}
		releaseTransferredWrapper();
	}
}

