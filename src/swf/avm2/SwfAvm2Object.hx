package swf.avm2;

import swf.SwfModel.SwfSymbol;
import swf.SwfMovieClipInstance;
import swf.avm2.SwfAvm2Snapshot.Avm2ClipDisplaySnap;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.AbcMethodTrait;
#if hl
import hl.Bytes as HlBytes;
import hl.NativeArray;
import hl.types.ArrayDyn;
import hl.types.ArrayObj;
import swf.avm2.jit.SwfSljitNative;
#end

/**
 * Dynamic or trait-backed object visible to the sandboxed AVM2 runtime.
 * Fixed slots use contiguous unboxed parallel arrays (`slotTags:Array<Int>`, `slotNums:Array<Float>`, `slotObjs:Array<Dynamic>`)
 * so HashLink stores all Boolean, int, uint, and Number slots in raw C int* / double* memory with zero boxing.
 * Secondary maps (`properties`, `getters`, `setters`, `boundMethodCache`, `namedShapes`, `enterFrameListeners`)
 * are lazily allocated on first write so typical objects & MovieClip peers allocate zero unused StringMaps.
 */
class SwfAvm2Object {
	public final runtime:SwfAvm2Runtime;
	public var clip(default, set):Null<SwfMovieClipInstance>;
	public final symbol:Null<SwfSymbol>;

	/**
	 * Packed 32-bit O(1) inline-cache guard key (`-1` when slow-path checks are required):
	 * - `0x00000001..0x00003FFE`: pure class instance (`clip == null && uiPeer == null && shape.propCount == 0`), equals `classInfo.vtableId`.
	 * - `0x00004001..0x00007FFE`: class statics with an empty shape, `0x4000 | vtableId`.
	 * - `0x10000000..0x1FFFFFFF`: UI peer instance (`clip == null && uiPeer != null && shape.propCount == 0`), `(0x10000000 | (vt << 5) | uiPeer.kind)`.
	 * - `0x20000000..0x2FFFFFFF`: pure dynamic shape object (`clip == null && uiPeer == null && classInfo == null && shape.shapeId > 0`).
	 * - `0x40000000..0x5FFFFFFF`: dynamic class instance with hidden-class shape (`(0x40000000 | (vt << 16) | shape.shapeId)`).
	 */
	public var icGuardKey:Int = -1;
	/** Packed single-int guard key `[0x00010000..0x0FFFBFFF]` for non-UI MovieClip instances (`-1` otherwise). */
	public var clipGuardKey:Int = -1;

	var _properties:Null<Map<String, Dynamic>> = null;
	public var properties(get, never):Map<String, Dynamic>;
	inline function get_properties():Map<String, Dynamic> {
		if (_properties == null) _properties = new Map();
		return _properties;
	}

	public var shape(default, set):SwfAvm2Shape = SwfAvm2Shape.ROOT;
	public final dynTags:Array<Int> = [];
	public final dynNums:Array<Float> = [];
	public final dynObjs:Array<Dynamic> = [];
	public var hasMapProps(default, set):Bool = false;

	var _getters:Null<Map<String, SwfAvm2Function>> = null;
	public var getters(get, never):Map<String, SwfAvm2Function>;
	inline function get_getters():Map<String, SwfAvm2Function> {
		if (_getters == null) _getters = new Map();
		return _getters;
	}

	var _setters:Null<Map<String, SwfAvm2Function>> = null;
	public var setters(get, never):Map<String, SwfAvm2Function>;
	inline function get_setters():Map<String, SwfAvm2Function> {
		if (_setters == null) _setters = new Map();
		return _setters;
	}

	public inline function rawGetters():Null<Map<String, SwfAvm2Function>> return _getters;
	public inline function rawSetters():Null<Map<String, SwfAvm2Function>> return _setters;
	public function clearInstanceAccessors():Void {
		if (_getters != null) _getters.clear();
		if (_setters != null) _setters.clear();
		hasInstanceAccessors = false;
		#if hl
		if (jitHdr != null)
			refreshJitHeader();
		#end
	}

	public var hasDynamicProps:Bool = false;
	public var hasDynFrameProp:Bool = false;
	public var hasInstanceAccessors(default, set):Bool = false;
	public var _enterFrameEventArgs:Null<Array<Dynamic>> = null;

	/** Zero-boxing parallel fixed-slot storage (`ArrayBytes_Int` & `ArrayBytes_Float` on HashLink). */
	public final slotTags:Array<Int> = [];
	public final slotNums:Array<Float> = [];
	public final slotObjs:Array<Dynamic> = [];

	var _enterFrameListeners:Null<Array<{listener:SwfAvm2Function, priority:Int}>> = null;
	public var enterFrameListeners(get, never):Array<{listener:SwfAvm2Function, priority:Int}>;
	inline function get_enterFrameListeners():Array<{listener:SwfAvm2Function, priority:Int}> {
		if (_enterFrameListeners == null) _enterFrameListeners = [];
		return _enterFrameListeners;
	}

	public inline function hasEnterFrameListeners():Bool
		return _enterFrameListeners != null && _enterFrameListeners.length > 0;

	public inline function hasRawMapEntries():Bool
		return _properties != null;

	public var classInfo(default, set):Null<AbcClassInfo>;
	public final isStaticContainer:Bool;

	public var slotNames:Null<Map<Int, String>> = null;
	public var nameSlots:Null<Map<String, Int>> = null;
	public var actGuardId:Int = 0;
	public var actIntSlotMask:Int = 0;

	public var isEventObject:Bool = false;
	public var evType:String = "";
	public var evBubbles:Bool = false;
	public var evCancelable:Bool = false;
	public var evPhase:Int = 2;
	public var evStopProp:Bool = false;
	public var evStopImm:Bool = false;
	public var evDefaultPrev:Bool = false;
	public var evTarget:Dynamic = null;
	public var evCurrentTarget:Dynamic = null;

	public var objId:Int = 0;
	public var clipUid:Int = 0;
	public var dirtyGen:Int = 0;
	public var _gcMark:Int = 0;
	public var _snapValidEpoch:Int = 0;
	public var frameScripts:Null<Map<Int, Dynamic>> = null;
	public var frameScriptsGen:Int = 1;
	public var namedSlotsGen:Int = 1;
	public var _cachedNamedSlotsSnap:Dynamic = null;
	public var _cachedNamedSlotsGen:Int = -1;
	var _cachedFsGen:Int = -1;
	var _cachedFsSnap:Null<Dynamic> = null;
	public var _cachedSnap:Null<SwfAvm2Snapshot.Avm2ObjectSnap> = null;
	public var _cachedSnapGen:Int = -1;
	public var _cachedSnapPure:Bool = false;
	public var pendingDisplaySnap:Null<Avm2ClipDisplaySnap> = null;

	var _boundMethodCache:Null<Map<String, SwfAvm2Function>> = null;
	var _namedShapes:Null<Map<String, SwfAvm2DisplayRef>> = null;
	public var _nativeFnCache:Null<Map<String, SwfAvm2Function>> = null;

	public var uiPeer(default, set):Null<SwfAvm2UiPeer> = null;
	#if hl
	public var jitHdr:Null<HlBytes> = null;
	#end
	static final _uiFoundBox:Array<Bool> = [false];

	public var sceneParent:Null<Void->Dynamic>;
	public var className(default, null):String;
	public var disposed(default, null):Bool = false;

	inline function set_clip(v:Null<SwfMovieClipInstance>):Null<SwfMovieClipInstance> {
		this.clip = v;
		if (v != null) {
			if (uiPeer != null)
				uiPeer.bindClipNode(v.node);
			invalidateJitHeader();
		}
		refreshIcGuardKey();
		return v;
	}

	inline function set_shape(v:SwfAvm2Shape):SwfAvm2Shape {
		this.shape = v;
		refreshIcGuardKey();
		return v;
	}

	inline function set_hasMapProps(v:Bool):Bool {
		this.hasMapProps = v;
		if (v)
			invalidateJitHeader();
		refreshIcGuardKey();
		return v;
	}

	inline function set_hasInstanceAccessors(v:Bool):Bool {
		this.hasInstanceAccessors = v;
		if (v)
			invalidateJitHeader();
		refreshIcGuardKey();
		return v;
	}

	inline function set_classInfo(v:Null<AbcClassInfo>):Null<AbcClassInfo> {
		this.classInfo = v;
		refreshIcGuardKey();
		#if hl
		if (v != null && jitHdr == null)
			ensureJitHeader();
		else if (jitHdr != null)
			refreshJitHeader();
		#end
		return v;
	}

	inline function set_uiPeer(v:Null<SwfAvm2UiPeer>):Null<SwfAvm2UiPeer> {
		this.uiPeer = v;
		refreshIcGuardKey();
		return v;
	}

	public inline function refreshIcGuardKey():Void {
		if (disposed || hasMapProps || hasInstanceAccessors || nameSlots != null || shape == null) {
			icGuardKey = -1;
			clipGuardKey = -1;
			return;
		}
		if (isStaticContainer) {
			clipGuardKey = -1;
			// Leave shaped statics to property lookup, including dynamic method overrides.
			var vt = classInfo != null ? classInfo.vtableId : 0;
			icGuardKey = clip == null && uiPeer == null && shape.propCount == 0
				&& vt > 0 && vt <= SwfAbcModule.MAX_GLOBAL_VTABLE_ID ? 0x4000 | vt : -1;
			return;
		}
		if (clip != null) {
			icGuardKey = -1;
			var shC = shape.shapeId;
			var vtC = classInfo != null ? classInfo.vtableId : 0;
			var peerOk = uiPeer == null || uiPeer.kind == PK_CONTAINER || uiPeer.kind == PK_DISPLAY || uiPeer.kind == PK_DISPATCHER;
			var peerBits = uiPeer == null ? 0 : (((uiPeer.kind : Int) & 7) + 1);
			clipGuardKey = (peerOk && vtC >= 0 && vtC < 0xFFA && shC >= 0 && shC < 0x1000)
				? (((vtC + 4) << 16) | (peerBits << 12) | shC) : -1;
			return;
		}
		clipGuardKey = -1;
		if (false) {
		} else if (uiPeer == null) {
			if (shape.propCount == 0) {
				icGuardKey = classInfo != null ? classInfo.vtableId : 0x20000000;
			} else if (shape.shapeId > 0) {
				if (classInfo == null) {
					icGuardKey = shape.shapeId < 0x10000000 ? 0x20000000 | shape.shapeId : -1;
				} else if (classInfo.vtableId > 0 && classInfo.vtableId < 0x2000 && shape.shapeId < 0xFFFF) {
					// WholeJIT property sites also use 0x60000000+ for record guards.
					icGuardKey = 0x40000000 | (classInfo.vtableId << 16) | shape.shapeId;
				} else {
					icGuardKey = -1;
				}
			} else {
				icGuardKey = -1;
			}
		} else if (shape.propCount == 0) {
			var vt = classInfo != null ? classInfo.vtableId : 0;
			icGuardKey = (vt >= 0 && vt < 0x007FFFFF) ? (0x10000000 | (vt << 5) | ((uiPeer.kind : Int) & 0x1F)) : -1;
		} else if (classInfo != null && classInfo.isSealed && shape.shapeId > 0 && shape.shapeId < 0xFFF && classInfo.vtableId > 0 && classInfo.vtableId < 0x7FF) {
			icGuardKey = 0x30000000 | (classInfo.vtableId << 17) | (shape.shapeId << 5) | ((uiPeer.kind : Int) & 0x1F);
		} else {
			icGuardKey = -1;
		}
	}

	public function new(runtime:SwfAvm2Runtime, ?clip:SwfMovieClipInstance, ?symbol:SwfSymbol, className:String = "Object",
			?classInfo:AbcClassInfo, isStaticContainer:Bool = false) {
		this.runtime = runtime;
		this.symbol = symbol;
		this.className = className;
		this.isStaticContainer = isStaticContainer;
		this.clip = clip;
		this.classInfo = classInfo;
		refreshIcGuardKey();
		initSlotDefaults();
		#if hl
		if (classInfo != null)
			ensureJitHeader();
		#end
	}

	public inline function invalidateJitHeader():Void {
		#if hl
		if (jitHdr != null) {
			jitHdr.setI32(0, -1);
			if (disposed || hasMapProps || hasInstanceAccessors || nameSlots != null)
				jitHdr.setI32(36, -1);
		}
		#end
	}

	public inline function syncJitDirty():Void {
		#if hl
		if (jitHdr != null && jitHdr.getI32(4) != 0) {
			jitHdr.setI32(4, 0);
			markDirty();
		}
		#end
	}

	#if hl
	public inline function rawSlotObjsNative():Null<NativeArray<Dynamic>> {
		SwfAvm2Array.ensureBoxed(slotObjs);
		var ad:ArrayDyn = cast slotObjs;
		var ao:ArrayObj<Dynamic> = Std.downcast(@:privateAccess ad.array, ArrayObj);
		return ao != null ? @:privateAccess ao.array : null;
	}

	public inline function rawDynObjsNative():Null<NativeArray<Dynamic>> {
		if (dynObjs.length == 0) return null;
		SwfAvm2Array.ensureBoxed(dynObjs);
		var ad:ArrayDyn = cast dynObjs;
		var ao:ArrayObj<Dynamic> = Std.downcast(@:privateAccess ad.array, ArrayObj);
		return ao != null ? @:privateAccess ao.array : null;
	}

	public function ensureJitHeader():HlBytes {
		if (jitHdr == null) {
			jitHdr = new HlBytes(80);
			SwfSljitNative.ensureCalibrated(this, jitHdr);
		}
		refreshJitHeader();
		return jitHdr;
	}

	public function refreshJitHeader():Void {
		if (jitHdr == null)
			return;
		var vt = (classInfo != null && !isStaticContainer && !hasDynamicProps && !hasInstanceAccessors
			&& nameSlots == null && clip == null && !disposed) ? classInfo.vtableId : -1;
		var len = slotTags.length;
		if (len == 0) {
			ensureSlotCapacity(0);
			len = slotTags.length;
		}
		var wholeVt = (classInfo != null && !hasMapProps && !hasInstanceAccessors
			&& nameSlots == null && !disposed) ? (isStaticContainer ? (0x4000 | classInfo.vtableId) : classInfo.vtableId) : -1;
		var flags = (clip != null ? 1 : 0) | (uiPeer != null ? 2 : 0) | (isDynamicObject() ? 4 : 0)
			| ((hasMapProps || hasInstanceAccessors || nameSlots != null) ? 8 : 0);
		var shId = shape != null ? shape.shapeId : -1;
		var dLen = dynTags.length;
		SwfSljitNative.fillObjHeaderExt(
			jitHdr, vt, HlBytes.getArray(slotTags), HlBytes.getArray(slotNums), rawSlotObjsNative(), len,
			wholeVt, flags, shId, dLen,
			dLen > 0 ? HlBytes.getArray(dynTags) : null,
			dLen > 0 ? HlBytes.getArray(dynNums) : null,
			rawDynObjsNative()
		);
	}
	#end

	public inline function isDynamicObject():Bool {
		return classInfo == null || !classInfo.isSealed || clip != null || isStaticContainer;
	}

	public inline function isMovieClipType():Bool {
		return clip != null || className == "flash.display.MovieClip" || className == "MovieClip"
			|| (classInfo != null && classInfo.isSubtypeOf("flash.display.MovieClip"));
	}

	public inline function isFontType():Bool {
		return className == "flash.text.Font" || className == "Font"
			|| (classInfo != null && classInfo.isSubtypeOf("flash.text.Font"))
			|| (symbol != null && symbol.definition.match(TFont(_, _) | TFontInfo(_, _)));
	}

	function ensureSlotCapacity(slotId:Int):Void {
		var cur = slotTags.length;
		if (slotId < cur)
			return;
		var target = slotId + 1;
		slotTags.resize(target);
		slotNums.resize(target);
		slotObjs.resize(target);
		for (i in cur...target) {
			slotTags[i] = SwfAvm2Value.TAG_UNSET;
			slotNums[i] = 0.0;
			slotObjs[i] = null;
		}
		#if hl
		if (jitHdr != null)
			refreshJitHeader();
		#end
	}

	public function clearNamedSlots():Void {
		if (slotNames == null && nameSlots == null)
			return;
		slotNames = null;
		nameSlots = null;
		namedSlotsGen++;
		_cachedNamedSlotsSnap = null;
		_cachedNamedSlotsGen = -1;
		refreshIcGuardKey();
		#if hl
		if (jitHdr != null)
			refreshJitHeader();
		#end
	}

	public function bindNamedSlots(mapping:Map<Int, String>):Void {
		invalidateJitHeader();
		namedSlotsGen++;
		_cachedNamedSlotsSnap = null;
		_cachedNamedSlotsGen = -1;
		slotNames = new Map();
		nameSlots = new Map();
		refreshIcGuardKey();
		var maxId = 0;
		for (sid => nm in mapping) {
			slotNames.set(sid, nm);
			nameSlots.set(nm, sid);
			if (sid > maxId)
				maxId = sid;
		}
		if (maxId > 0)
			ensureSlotCapacity(maxId);
	}

	public function initSlotDefaults():Void {
		if (classInfo == null)
			return;
		var dTags = isStaticContainer ? classInfo.staticSlotDefTags : classInfo.slotDefTags;
		var dNums = isStaticContainer ? classInfo.staticSlotDefNums : classInfo.slotDefNums;
		var dObjs = isStaticContainer ? classInfo.staticSlotDefObjs : classInfo.slotDefObjs;
		var len = dTags.length;
		if (len == 0)
			return;
		ensureSlotCapacity(len - 1);
		for (i in 1...len) {
			if (slotTags[i] == SwfAvm2Value.TAG_UNSET && dTags[i] != SwfAvm2Value.TAG_UNSET) {
				slotTags[i] = dTags[i];
				slotNums[i] = dNums[i];
				slotObjs[i] = dObjs[i];
			}
		}
	}

	public inline function clearSlots():Void {
		for (i in 0...slotTags.length) {
			slotTags[i] = SwfAvm2Value.TAG_UNSET;
			slotNums[i] = 0.0;
			slotObjs[i] = null;
		}
	}

	inline function markDirty():Void {
		if (runtime != null) {
			dirtyGen = runtime.bumpDirtyGen();
			if (this == @:privateAccess runtime.global)
				@:privateAccess runtime.globalGen++;
		}
	}

	inline function markRefMutated():Void {
		if (runtime != null)
			@:privateAccess runtime.refMutatedSinceGc = true;
	}

	/** Zero-boxing unboxed slot write used directly by the VM arena & 1-Slot Inline Cache. */
	public function setSlotUnboxed(slotId:Int, tag:Int, num:Float, obj:Dynamic):Void {
		if (slotId < 0)
			return;
		markDirty();
		if (slotId >= slotTags.length)
			ensureSlotCapacity(slotId);
		if (classInfo != null) {
			var codes = isStaticContainer ? classInfo.staticSlotTypeCodes : classInfo.slotTypeCodes;
			if (slotId < codes.length) {
				var tc = codes[slotId];
				switch (tc) {
					case SwfAvm2Value.TYPE_ANY:
						if (slotTags[slotId] == SwfAvm2Value.TAG_OBJ || tag == SwfAvm2Value.TAG_OBJ) markRefMutated();
						slotTags[slotId] = tag;
						slotNums[slotId] = num;
						slotObjs[slotId] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
						return;
					case SwfAvm2Value.TYPE_INT:
						slotTags[slotId] = SwfAvm2Value.TAG_INT;
						slotNums[slotId] = tag == SwfAvm2Value.TAG_INT ? num : ((tag == SwfAvm2Value.TAG_FLOAT ? floatToInt32(num)
							: (tag == SwfAvm2Value.TAG_BOOL ? Std.int(num) : (tag == SwfAvm2Value.TAG_OBJ ? SwfAvm2Builtins.toInt32(obj) : 0))) : Float);
						slotObjs[slotId] = null;
						return;
					case SwfAvm2Value.TYPE_NUMBER:
						var fv = (tag == SwfAvm2Value.TAG_FLOAT || tag == SwfAvm2Value.TAG_INT || tag == SwfAvm2Value.TAG_BOOL) ? num
							: (tag == SwfAvm2Value.TAG_NULL ? 0.0 : (tag == SwfAvm2Value.TAG_UNDEFINED ? Math.NaN : SwfAvm2Builtins.toNumber(obj)));
						slotTags[slotId] = SwfAvm2Value.TAG_FLOAT;
						slotNums[slotId] = fv;
						slotObjs[slotId] = null;
						return;
					case SwfAvm2Value.TYPE_BOOL:
						var bv = switch (tag) {
							case SwfAvm2Value.TAG_BOOL, SwfAvm2Value.TAG_INT: num != 0.0;
							case SwfAvm2Value.TAG_FLOAT: num != 0.0 && !Math.isNaN(num);
							case SwfAvm2Value.TAG_NULL, SwfAvm2Value.TAG_UNDEFINED, SwfAvm2Value.TAG_UNSET: false;
							default: SwfAvm2Builtins.truthy(obj);
						};
						slotTags[slotId] = SwfAvm2Value.TAG_BOOL;
						slotNums[slotId] = bv ? 1.0 : 0.0;
						slotObjs[slotId] = null;
						return;
					case SwfAvm2Value.TYPE_UINT:
						var uv = (tag == SwfAvm2Value.TAG_INT && num >= 0.0) ? num
							: SwfAvm2Builtins.toUInt(boxSlotValue(tag, num, obj));
						slotTags[slotId] = SwfAvm2Value.TAG_FLOAT;
						slotNums[slotId] = uv;
						slotObjs[slotId] = null;
						return;
					case SwfAvm2Value.TYPE_OBJECT:
						markRefMutated();
						if (tag == SwfAvm2Value.TAG_UNDEFINED) {
							slotTags[slotId] = SwfAvm2Value.TAG_NULL;
							slotNums[slotId] = 0.0;
							slotObjs[slotId] = null;
						} else {
							slotTags[slotId] = tag;
							slotNums[slotId] = num;
							slotObjs[slotId] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
						}
						return;
					case SwfAvm2Value.TYPE_STRING:
						if (tag == SwfAvm2Value.TAG_NULL || tag == SwfAvm2Value.TAG_UNDEFINED) {
							slotTags[slotId] = SwfAvm2Value.TAG_NULL;
							slotNums[slotId] = 0.0;
							slotObjs[slotId] = null;
						} else {
							var s = (tag == SwfAvm2Value.TAG_OBJ && Std.isOfType(obj, String)) ? (cast obj : String)
								: SwfAvm2Builtins.toString(boxSlotValue(tag, num, obj));
							slotTags[slotId] = SwfAvm2Value.TAG_OBJ;
							slotNums[slotId] = 0.0;
							slotObjs[slotId] = s;
						}
						return;
					default:
						markRefMutated();
						var tNames = isStaticContainer ? classInfo.staticSlotTypeNames : classInfo.slotTypeNames;
						var coerced = runtime != null ? runtime.coerceToTypeName(boxSlotValue(tag, num, obj), tNames[slotId]) : boxSlotValue(tag, num, obj);
						writeBoxedRaw(slotId, coerced);
						return;
				}
			}
		}
		if (slotTags[slotId] == SwfAvm2Value.TAG_OBJ || tag == SwfAvm2Value.TAG_OBJ) markRefMutated();
		slotTags[slotId] = tag;
		slotNums[slotId] = num;
		slotObjs[slotId] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
	}

	static inline function floatToInt32(n:Float):Int {
		return SwfAvm2Builtins.floatToInt32Fast(n);
	}

	static function boxSlotValue(tag:Int, num:Float, obj:Dynamic):Dynamic {
		return switch (tag) {
			case SwfAvm2Value.TAG_UNDEFINED, SwfAvm2Value.TAG_UNSET: (SwfAvm2Undefined.VALUE : Dynamic);
			case SwfAvm2Value.TAG_NULL: (null : Dynamic);
			case SwfAvm2Value.TAG_BOOL: ((num != 0.0) : Dynamic);
			case SwfAvm2Value.TAG_INT: (Std.int(num) : Dynamic);
			case SwfAvm2Value.TAG_FLOAT: (num : Dynamic);
			default: obj;
		};
	}

	function writeBoxedRaw(slotId:Int, value:Dynamic):Void {
		if (SwfAvm2Undefined.is(value)) {
			slotTags[slotId] = SwfAvm2Value.TAG_UNDEFINED;
			slotNums[slotId] = 0.0;
			slotObjs[slotId] = null;
		} else if (value == null) {
			slotTags[slotId] = SwfAvm2Value.TAG_NULL;
			slotNums[slotId] = 0.0;
			slotObjs[slotId] = null;
		} else if (Std.isOfType(value, Bool)) {
			slotTags[slotId] = SwfAvm2Value.TAG_BOOL;
			slotNums[slotId] = (cast value : Bool) ? 1.0 : 0.0;
			slotObjs[slotId] = null;
		} else if (Std.isOfType(value, Int)) {
			slotTags[slotId] = SwfAvm2Value.TAG_INT;
			slotNums[slotId] = ((cast value : Int) : Float);
			slotObjs[slotId] = null;
		} else if (Std.isOfType(value, Float)) {
			slotTags[slotId] = SwfAvm2Value.TAG_FLOAT;
			slotNums[slotId] = (cast value : Float);
			slotObjs[slotId] = null;
		} else {
			slotTags[slotId] = SwfAvm2Value.TAG_OBJ;
			slotNums[slotId] = 0.0;
			slotObjs[slotId] = value;
		}
	}

	public function setSlot(slotId:Int, value:Dynamic):Void {
		if (SwfAvm2Undefined.is(value))
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
		else if (value == null)
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_NULL, 0.0, null);
		else if (Std.isOfType(value, Bool))
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_BOOL, (cast value : Bool) ? 1.0 : 0.0, null);
		else if (Std.isOfType(value, Int))
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_INT, ((cast value : Int) : Float), null);
		else if (Std.isOfType(value, Float))
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_FLOAT, (cast value : Float), null);
		else
			setSlotUnboxed(slotId, SwfAvm2Value.TAG_OBJ, 0.0, value);
	}

	public function getSlot(slotId:Int):Dynamic {
		if (slotId >= 0 && slotId < slotTags.length) {
			var t = slotTags[slotId];
			if (t != SwfAvm2Value.TAG_UNSET)
				return boxSlotValue(t, slotNums[slotId], slotObjs[slotId]);
		}
		if (classInfo != null) {
			var st = isStaticContainer ? classInfo.staticSlotsById.get(slotId) : classInfo.slotsById.get(slotId);
			if (st != null)
				return st.defaultValue;
		}
		return SwfAvm2Undefined.VALUE;
	}

	@:allow(swf.avm2) inline function isDeferredHostMethod(name:String):Bool {
		return runtime.host != null && runtime.host.isDeferredClipMethod(name);
	}

	public inline function hasDynProp(name:String):Bool {
		return shape.has(name) || (_properties != null && _properties.exists(name));
	}

	public inline function hasInstanceSetter(name:String):Bool {
		return hasInstanceAccessors && _setters != null && _setters.exists(name);
	}

	public inline function hasInstanceGetter(name:String):Bool {
		return hasInstanceAccessors && _getters != null && _getters.exists(name);
	}

	public inline function getDynSlotBoxed(dIdx:Int):Dynamic {
		return boxSlotValue(dynTags[dIdx], dynNums[dIdx], dynObjs[dIdx]);
	}

	public function getDynProp(name:String):Dynamic {
		var dIdx = shape.getSlot(name);
		if (dIdx >= 0)
			return boxSlotValue(dynTags[dIdx], dynNums[dIdx], dynObjs[dIdx]);
		return _properties != null ? _properties.get(name) : null;
	}

	public inline function setDynSlotUnboxed(dIdx:Int, tag:Int, num:Float, obj:Dynamic):Void {
		markDirty();
		if (dynTags[dIdx] == SwfAvm2Value.TAG_OBJ || tag == SwfAvm2Value.TAG_OBJ)
			markRefMutated();
		dynTags[dIdx] = tag;
		dynNums[dIdx] = num;
		dynObjs[dIdx] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
	}

	public function setDynPropUnboxed(name:String, tag:Int, num:Float, obj:Dynamic):Int {
		markDirty();
		hasDynamicProps = true; invalidateJitHeader();
		if (!hasDynFrameProp && name != null && name.length > 5 && StringTools.startsWith(name, "frame"))
			hasDynFrameProp = true;
		if (!shape.isDictMode() && (_properties == null || !_properties.exists(name))) {
			var dIdx = shape.getSlot(name);
			if (dIdx >= 0) {
				if (dynTags[dIdx] == SwfAvm2Value.TAG_OBJ || tag == SwfAvm2Value.TAG_OBJ)
					markRefMutated();
				dynTags[dIdx] = tag;
				dynNums[dIdx] = num;
				dynObjs[dIdx] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
				return dIdx;
			}
			var nextShape = shape.transition(name);
			if (!nextShape.isDictMode()) {
				var nIdx = nextShape.propCount - 1;
				if (nIdx >= dynTags.length) {
					dynTags.resize(nIdx + 1);
					dynNums.resize(nIdx + 1);
					dynObjs.resize(nIdx + 1);
					#if hl SwfAvm2Array.ensureBoxed(dynObjs); #end
				}
				if (tag == SwfAvm2Value.TAG_OBJ)
					markRefMutated();
				dynTags[nIdx] = tag;
				dynNums[nIdx] = num;
				dynObjs[nIdx] = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
				shape = nextShape;
				#if hl if (jitHdr != null) refreshJitHeader(); #end
				return nIdx;
			}
			demoteShapeToMap();
		}
		markRefMutated();
		hasMapProps = true;
		properties.set(name, boxSlotValue(tag, num, obj));
		return -1;
	}

	public function setDynPropBoxed(name:String, value:Dynamic):Void {
		if (SwfAvm2Undefined.is(value))
			setDynPropUnboxed(name, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
		else if (value == null)
			setDynPropUnboxed(name, SwfAvm2Value.TAG_NULL, 0.0, null);
		else if (Std.isOfType(value, Bool))
			setDynPropUnboxed(name, SwfAvm2Value.TAG_BOOL, (cast value : Bool) ? 1.0 : 0.0, null);
		else if (Std.isOfType(value, Int))
			setDynPropUnboxed(name, SwfAvm2Value.TAG_INT, ((cast value : Int) : Float), null);
		else if (Std.isOfType(value, Float))
			setDynPropUnboxed(name, SwfAvm2Value.TAG_FLOAT, (cast value : Float), null);
		else
			setDynPropUnboxed(name, SwfAvm2Value.TAG_OBJ, 0.0, value);
	}

	public function demoteShapeToMap():Void {
		if (shape.propCount > 0) {
			var pMap = properties;
			for (i in 0...shape.propCount) {
				pMap.set(shape.propNames[i], boxSlotValue(dynTags[i], dynNums[i], dynObjs[i]));
				dynObjs[i] = null;
			}
			hasMapProps = true;
		}
		shape = SwfAvm2Shape.DICT_MODE;
		#if hl if (jitHdr != null) refreshJitHeader(); #end
	}

	public function clearDynProps():Void {
		for (i in 0...shape.propCount)
			dynObjs[i] = null;
		if (_properties != null)
			_properties.clear();
		hasDynamicProps = false;
		hasDynFrameProp = false;
		hasMapProps = false;
		shape = SwfAvm2Shape.ROOT;
		#if hl
		if (jitHdr != null)
			refreshJitHeader();
		#end
	}

	public function removeDynProp(name:String):Bool {
		if (shape.has(name))
			demoteShapeToMap();
		if (_properties == null)
			return false;
		markDirty();
		return _properties.remove(name);
	}

	public function dynPropKeys():Array<String> {
		var keys:Array<String> = shape.propCount > 0 ? shape.propNames.copy() : [];
		if (_properties != null) {
			for (k in _properties.keys())
				if (!shape.has(k))
					keys.push(k);
		}
		return keys;
	}

	public function materializeBoundMethod(name:String):Void {
		if (classInfo == null || isStaticContainer || name == null)
			return;
		var mt = classInfo.methods.get(name);
		if (mt != null && !hasDynProp(name))
			setDynPropBoxed(name, boundMethodFor(mt));
	}

	public function has(name:String):Bool {
		if (hasDynProp(name) || hasInstanceGetter(name) || hasInstanceSetter(name))
			return true;
		if (nameSlots != null && nameSlots.exists(name))
			return true;
		if (classInfo != null) {
			if (isStaticContainer) {
				if (classInfo.staticSlotsByName.exists(name) || classInfo.staticGetters.exists(name)
					|| classInfo.staticSetters.exists(name) || classInfo.staticMethods.exists(name))
					return true;
			} else {
				if (classInfo.slotsByName.exists(name) || classInfo.getters.exists(name) || classInfo.setters.exists(name)
					|| (classInfo.methods.exists(name) && !(clip != null && isDeferredHostMethod(name))))
					return true;
			}
		}
		if (uiPeer != null && uiPeer.hasProperty(name))
			return true;
		if (!isStaticContainer && isFontType() && (name == "fontName" || name == "fontStyle" || name == "fontType" || name == "hasGlyphs"))
			return true;
		if (!isStaticContainer && (name == "nextScene" || name == "prevScene") && isMovieClipType()) return true;
		if (clip == null && !isStaticContainer && isMovieClipType()) {
			switch (name) {
				case "currentFrame", "totalFrames", "framesLoaded", "currentLabel", "currentFrameLabel", "currentLabels", "isPlaying", "play", "stop", "nextFrame", "prevFrame", "gotoAndPlay", "gotoAndStop", "addFrameScript":
					return true;
				default:
			}
		}
		if (classInfo != null && !isStaticContainer && classInfo.isSubtypeOf("flash.events.Event")) {
			switch (name) {
				case "type", "bubbles", "cancelable", "target", "currentTarget", "eventPhase", "stopPropagation", "stopImmediatePropagation",
					"preventDefault", "isDefaultPrevented":
					return true;
				default:
			}
		}
		return (clip != null
			&& (clip.hasNamedDisplay(name) || name == "blendMode" || name == "filters" || name == "x" || name == "y" || name == "scaleX"
				|| name == "scaleY" || name == "rotation" || name == "alpha" || name == "visible" || name == "parent" || name == "root"
				|| name == "textSnapshot" || name == "numChildren" || name == "currentFrame" || name == "totalFrames" || name == "framesLoaded" || name == "currentLabel"
				|| name == "currentFrameLabel" || name == "isPlaying"))
			|| name == "parent";
	}

	public function get(name:String):Dynamic {
		if (nameSlots != null) {
			var sid = nameSlots.get(name);
			if (sid != null)
				return getSlot(sid);
		}
		if (hasInstanceAccessors && _getters != null) {
			var getter = _getters.get(name);
			if (getter != null)
				return getter.call([]);
		}
		if (classInfo != null) {
			var slotTrait = isStaticContainer ? classInfo.staticSlotsByName.get(name) : classInfo.slotsByName.get(name);
			if (slotTrait != null) {
				var sv:Dynamic = getSlot(slotTrait.slotId);
				if (sv != null || clip == null || (!clip.hasNamedDisplay(name) && !(runtime.host != null && runtime.host.isDynamicLibraryFallbackBlocked(name))))
					return sv;
			}

			var vGetter = isStaticContainer ? classInfo.staticGetters.get(name) : classInfo.getters.get(name);
			if (vGetter != null)
				return runtime.executeMethodInUnit(this, vGetter.unitIndex, vGetter.methodIndex, []);
		}
		var dIdx = shape.getSlot(name);
		if (dIdx >= 0)
			return boxSlotValue(dynTags[dIdx], dynNums[dIdx], dynObjs[dIdx]);
		if (_properties != null && _properties.exists(name))
			return _properties.get(name);
		if (classInfo != null) {
			var vMethod = isStaticContainer ? classInfo.staticMethods.get(name) : ((clip != null && isDeferredHostMethod(name)) ? null : classInfo.methods.get(name));
			if (vMethod != null)
				return boundMethodFor(vMethod);
		}

		if (clip != null) {
			switch (name) {
				case "x": return clip.node.x + clip.node.getLocalMatrixX();
				case "y": return clip.node.y + clip.node.getLocalMatrixY();
				case "scaleX": return clip.node.scaleX;
				case "scaleY": return clip.node.scaleY;
				case "rotation": return clip.node.rotation * 180 / Math.PI;
				case "alpha": return clip.node.alpha;
				case "visible": return clip.node.visible;
				case "textSnapshot": return SwfAvm2TextSnapshot.capture(runtime,clip);
				case "numChildren": return uiPeer != null ? uiPeer.getChildCount() : clip.node.numChildren;
				case "currentFrame": return clip.currentFrame + 1;
				case "totalFrames", "framesLoaded": return clip.totalFrames;
				case "currentFrameLabel": return clip.currentFrameLabel();
				case "currentLabel": return clip.currentLabel();
				case "isPlaying": return clip.playing;
				case "parent":
					if (clip.parentClip != null)
						return runtime.objectFor(clip.parentClip);
					if (uiPeer != null && uiPeer.parentObj != null)
						return uiPeer.parentObj;
					return sceneParent == null ? null : sceneParent();
				case "root":
					if (uiPeer != null) {
						_uiFoundBox[0] = false;
						var ur = uiPeer.getProperty("root", _uiFoundBox);
						if (_uiFoundBox[0]) return ur;
					}
					var root = clip;
					while (root.parentClip != null)
						root = root.parentClip;
					return runtime.objectFor(root);
				case "blendMode": return clip.getDisplayBlendModeName();
				case "filters": return SwfAvm2DisplayBridge.filtersValue(clip.getDisplayFilters());
				default:
					if (clip.hasNamedDisplay(name))
						return namedChild(name);
			}
		}
		if (uiPeer != null) {
			_uiFoundBox[0] = false;
			var uv = uiPeer.getProperty(name, _uiFoundBox);
			if (_uiFoundBox[0])
				return uv;
		}
		if (!isStaticContainer && isFontType()) {
			switch (name) {
				case "fontName": return @:privateAccess runtime.extractFontMeta(symbol).fontName;
				case "fontStyle": return @:privateAccess runtime.extractFontMeta(symbol).fontStyle;
				case "fontType": return "embedded";
				default:
			}
		}
		if (clip == null && !isStaticContainer && isMovieClipType()) {
			switch (name) {
				case "currentFrame", "totalFrames", "framesLoaded": return 1;
				case "currentLabel", "currentFrameLabel": return null;
				case "currentLabels": return ([] : Array<Dynamic>);
				case "isPlaying": return false;
				default:
			}
		}
		if (isEventObject || (classInfo != null && !isStaticContainer && classInfo.isSubtypeOf("flash.events.Event"))) {
			switch (name) {
				case "type":
					if (isEventObject) return evType;
					var tv:Dynamic = getDynProp("__ev_type");
					return (tv == null || SwfAvm2Undefined.is(tv)) ? "" : SwfAvm2Builtins.toString(tv);
				case "bubbles": return isEventObject ? evBubbles : SwfAvm2Builtins.truthy(getDynProp("__ev_bubbles"));
				case "cancelable": return isEventObject ? evCancelable : SwfAvm2Builtins.truthy(getDynProp("__ev_cancelable"));
				case "target": return isEventObject ? evTarget : getDynProp("__ev_target");
				case "currentTarget": return isEventObject ? evCurrentTarget : getDynProp("__ev_currentTarget");
				case "eventPhase":
					if (isEventObject) return evPhase;
					var ep:Dynamic = getDynProp("__ev_eventPhase");
					return (ep == null || SwfAvm2Undefined.is(ep)) ? 2 : SwfAvm2Builtins.toInt32(ep);
				case "stopPropagation":
					return new SwfAvm2Function(runtime, this, null, _ -> {
						if (isEventObject) evStopProp = true else setDynPropBoxed("__ev___stopProp", true);
						return null;
					});
				case "stopImmediatePropagation":
					return new SwfAvm2Function(runtime, this, null, _ -> {
						if (isEventObject) { evStopProp = true; evStopImm = true; } else {
							setDynPropBoxed("__ev___stopProp", true);
							setDynPropBoxed("__ev___stopImm", true);
						}
						return null;
					});
				case "preventDefault":
					return new SwfAvm2Function(runtime, this, null, _ -> {
						if (isEventObject) {
							if (evCancelable) evDefaultPrev = true;
						} else if (SwfAvm2Builtins.truthy(getDynProp("__ev_cancelable"))) {
							setDynPropBoxed("__ev___defaultPrev", true);
						}
						return null;
					});
				case "isDefaultPrevented":
					return new SwfAvm2Function(runtime, this, null, _ -> isEventObject ? evDefaultPrev : SwfAvm2Builtins.truthy(getDynProp("__ev___defaultPrev")));
				default:
			}
		}
		return null;
	}

	function boundMethodFor(trait:AbcMethodTrait):SwfAvm2Function {
		return boundMethodForIndex(trait.unitIndex, trait.methodIndex);
	}

	public function boundMethodForIndex(unitIndex:Int, methodIndex:Int):SwfAvm2Function {
		var key = '$unitIndex:$methodIndex';
		if (_boundMethodCache == null)
			_boundMethodCache = new Map();
		else {
			var cached = _boundMethodCache.get(key);
			if (cached != null)
				return cached;
		}
		var fn = new SwfAvm2Function(runtime, this, methodIndex, null, unitIndex);
		_boundMethodCache.set(key, fn);
		return fn;
	}

	public function namedChild(name:String):Dynamic {
		if (disposed || clip == null || !clip.hasNamedDisplay(name))
			return null;
		var child = clip.getNamedClip(name);
		var resolved:Dynamic = null;
		if (child != null) {
			resolved = runtime.objectFor(child);
		} else if (runtime != null && runtime.uiContext != null) {
			resolved = SwfAvm2UiPeer.ensure(runtime.uiContext, this, SwfAvm2UiPeer.UiPeerKind.PK_CONTAINER).namedTimelineWrapper(name);
		}
		if (resolved != null) {
			if (!isStaticContainer && classInfo != null) {
				var st = classInfo.slotsByName.get(name);
				if (st != null && getSlot(st.slotId) == null)
					setSlot(st.slotId, resolved);
			}
			return resolved;
		}
		if (_namedShapes == null)
			_namedShapes = new Map();
		var reference = _namedShapes.get(name);
		if (reference == null) {
			reference = new SwfAvm2DisplayRef(runtime, () -> disposed || clip == null ? null : clip.sceneBounds(name));
			reference.ownerObjId = objId;
			reference.shapeName = name;
			reference.values.set("name", name);
			reference.read = property -> property == "parent" && !disposed && clip != null && clip.hasNamedDisplay(name) ? this : null;
			_namedShapes.set(name, reference);
		}
		return reference;
	}

	public function set(name:String, value:Dynamic):Void {
		markDirty();
		if (nameSlots != null) {
			var sid = nameSlots.get(name);
			if (sid != null) {
				setSlot(sid, value);
				return;
			}
		}
		if (hasInstanceAccessors && _setters != null) {
			var setter = _setters.get(name);
			if (setter != null) {
				setter.call([value]);
				return;
			}
		}
		if (classInfo != null) {
			var vSetter = isStaticContainer ? classInfo.staticSetters.get(name) : classInfo.setters.get(name);
			if (vSetter != null) {
				runtime.executeMethodInUnit(this, vSetter.unitIndex, vSetter.methodIndex, [value]);
				return;
			}
			var slotTrait = isStaticContainer ? classInfo.staticSlotsByName.get(name) : classInfo.slotsByName.get(name);
			if (slotTrait != null) {
				setSlot(slotTrait.slotId, value);
				return;
			}
		}
		if (uiPeer != null && uiPeer.setProperty(name, value))
			return;
		if (clip != null) {
			switch (name) {
				case "x":
					clip.node.x = number(value, get("x")) - clip.node.getLocalMatrixX();
					return;
				case "y":
					clip.node.y = number(value, get("y")) - clip.node.getLocalMatrixY();
					return;
				case "scaleX":
					clip.node.scaleX = number(value, clip.node.scaleX);
					return;
				case "scaleY":
					clip.node.scaleY = number(value, clip.node.scaleY);
					return;
				case "rotation":
					clip.node.rotation = number(value, get("rotation")) * Math.PI / 180;
					return;
				case "alpha":
					clip.node.alpha = number(value, clip.node.alpha);
					return;
				case "visible":
					clip.node.visible = SwfAvm2Builtins.truthy(value);
					return;
				case "blendMode":
					clip.setDisplayBlendModeName(value == null || SwfAvm2Undefined.is(value) ? "normal" : Std.string(value));
					return;
				case "filters":
					clip.setDisplayFilters(SwfAvm2DisplayBridge.filtersValueToSpecs(value));
					return;
				default:
			}
		}
		setDynPropBoxed(name, value);
	}

	function number(value:Dynamic, fallback:Float):Float {
		if (value == null || SwfAvm2Undefined.is(value))
			return fallback;
		if (Std.isOfType(value, Float))
			return Math.isNaN(cast value) ? fallback : (cast value : Float);
		if (Std.isOfType(value, Int))
			return ((cast value : Int) : Float);
		var parsed = Std.parseFloat(Std.string(value));
		return Math.isNaN(parsed) ? fallback : parsed;
	}

	public function dispose():Void {
		if (disposed)
			return;
		disposed = true;
		invalidateJitHeader();
		icGuardKey = -1;
		clipGuardKey = -1;
		if (_enterFrameListeners != null) _enterFrameListeners.resize(0);
		if (_boundMethodCache != null) _boundMethodCache.clear();
		if (_namedShapes != null) _namedShapes.clear();
		if (_nativeFnCache != null) _nativeFnCache.clear();
		if (_properties != null) _properties.clear();
		if (_getters != null) _getters.clear();
		if (_setters != null) _setters.clear();
		if (frameScripts != null) {
			frameScripts.clear();
			frameScripts = null;
			frameScriptsGen++;
			_cachedFsSnap = null;
		}
		shape = SwfAvm2Shape.ROOT;
		dynTags.resize(0);
		dynNums.resize(0);
		dynObjs.resize(0);
		hasDynamicProps = false;
		hasDynFrameProp = false;
		hasMapProps = false;
		hasInstanceAccessors = false;
		_enterFrameEventArgs = null;
		evTarget = null;
		evCurrentTarget = null;
		_cachedSnap = null;
		pendingDisplaySnap = null;
		slotNames = null;
		nameSlots = null;
		var ownedUiClip = (runtime != null && runtime.uiContext != null && clip != null && !@:privateAccess clip.disposed && clip.parentClip == null) ? clip : null;
		if (uiPeer != null) {
			uiPeer.dispose();
			uiPeer = null;
		}
		sceneParent = null;
		if (clip != null && clip.avm2Peer == this)
			clip.avm2Peer = null;
		clip = null;
		if (ownedUiClip != null && !@:privateAccess ownedUiClip.disposed) {
			ownedUiClip.dispose();
		}
		slotTags.resize(0);
		slotNums.resize(0);
		slotObjs.resize(0);
	}
}
