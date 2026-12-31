package swf.avm2;

/** Generic dynamic record used by the AVM2 value layer and host adapters. */
class SwfAvm2Record {
	public static inline var TYPES_TAG:String = "__avm2Types";

	public static inline var GEOM_NONE:Int = 0;
	public static inline var GEOM_POINT:Int = 1;
	public static inline var GEOM_RECT:Int = 2;
	public static inline var GEOM_MATRIX:Int = 3;

	static var nextRecordIcId:Int = 1;

	var _values:Null<Map<String, Dynamic>> = null;
	public var values(get, never):Map<String, Dynamic>;
	function get_values():Map<String, Dynamic> {
		if (_values == null)
			_values = new Map();
		if (shape != null && shape.propCount > 0)
			materializeShapeToValues();
		if (isEventRecord)
			syncEventToValues();
		return _values;
	}

	public inline function hasRawValues():Bool
		return _values != null;

	public inline function rawValues():Null<Map<String, Dynamic>>
		return _values;

	/**
	 * HL `HVIRTUAL`-style in-object unboxed slot storage (`s0..s3`) + lazy overflow (`ext*`)
	 * for AS3 `{}` object literals (`NEW_OBJECT`). 1..4-property literals allocate in a single
	 * `hl_alloc_obj` call with zero auxiliary Array allocations.
	 */
	public var shape:SwfAvm2Shape = SwfAvm2Shape.ROOT;
	public var s0Tag:Int = 0;
	public var s1Tag:Int = 0;
	public var s2Tag:Int = 0;
	public var s3Tag:Int = 0;
	public var s0Num:Float = 0.0;
	public var s1Num:Float = 0.0;
	public var s2Num:Float = 0.0;
	public var s3Num:Float = 0.0;
	public var s0Obj:Dynamic = null;
	public var s1Obj:Dynamic = null;
	public var s2Obj:Dynamic = null;
	public var s3Obj:Dynamic = null;
	public var extTags:Null<Array<Int>> = null;
	public var extNums:Null<Array<Float>> = null;
	public var extObjs:Null<Array<Dynamic>> = null;

	/** Ruffle-style Event struct fields (`flash.events.Event` & native subclasses), lazily allocated off hot `{}` records. */
	public var isEventRecord:Bool = false;
	var _ev:Null<Avm2RecEventData> = null;
	inline function ensureEv():Avm2RecEventData {
		if (_ev == null) _ev = new Avm2RecEventData();
		return _ev;
	}
	public var evType(get, set):String;
	inline function get_evType():String return _ev != null ? _ev.evType : "";
	inline function set_evType(v:String):String { ensureEv().evType = v; return v; }
	public var evBubbles(get, set):Bool;
	inline function get_evBubbles():Bool return _ev != null && _ev.evBubbles;
	inline function set_evBubbles(v:Bool):Bool { ensureEv().evBubbles = v; return v; }
	public var evCancelable(get, set):Bool;
	inline function get_evCancelable():Bool return _ev != null && _ev.evCancelable;
	inline function set_evCancelable(v:Bool):Bool { ensureEv().evCancelable = v; return v; }
	public var evPhase(get, set):Int;
	inline function get_evPhase():Int return _ev != null ? _ev.evPhase : 2;
	inline function set_evPhase(v:Int):Int { ensureEv().evPhase = v; return v; }
	public var evStopProp(get, set):Bool;
	inline function get_evStopProp():Bool return _ev != null && _ev.evStopProp;
	inline function set_evStopProp(v:Bool):Bool { ensureEv().evStopProp = v; return v; }
	public var evStopImm(get, set):Bool;
	inline function get_evStopImm():Bool return _ev != null && _ev.evStopImm;
	inline function set_evStopImm(v:Bool):Bool { ensureEv().evStopImm = v; return v; }
	public var evDefaultPrev(get, set):Bool;
	inline function get_evDefaultPrev():Bool return _ev != null && _ev.evDefaultPrev;
	inline function set_evDefaultPrev(v:Bool):Bool { ensureEv().evDefaultPrev = v; return v; }
	public var evTarget(get, set):Dynamic;
	inline function get_evTarget():Dynamic return _ev != null ? _ev.evTarget : null;
	inline function set_evTarget(v:Dynamic):Dynamic { ensureEv().evTarget = v; return v; }
	public var evCurrentTarget(get, set):Dynamic;
	inline function get_evCurrentTarget():Dynamic return _ev != null ? _ev.evCurrentTarget : null;
	inline function set_evCurrentTarget(v:Dynamic):Dynamic { ensureEv().evCurrentTarget = v; return v; }
	public var evExtraTags(get, set):Null<Array<String>>;
	inline function get_evExtraTags():Null<Array<String>> return _ev != null ? _ev.evExtraTags : null;
	inline function set_evExtraTags(v:Null<Array<String>>):Null<Array<String>> { if (v != null || _ev != null) ensureEv().evExtraTags = v; return v; }
	public var evRuntime(get, set):Null<SwfAvm2Runtime>;
	inline function get_evRuntime():Null<SwfAvm2Runtime> return _ev != null ? _ev.evRuntime : null;
	inline function set_evRuntime(v:Null<SwfAvm2Runtime>):Null<SwfAvm2Runtime> { if (v != null || _ev != null) ensureEv().evRuntime = v; return v; }

	/** Subclasses may hold AVM values outside the ordinary slot and property maps. */
	public function traceContents(enqueue:Dynamic->Void):Void {}

	public var controllerHost:Null<ISwfAvm2Host>;
	public var read:Null<String->Dynamic>;
	public var write:Null<(String, Dynamic)->Bool>;

	/** O(1) inline-cache guard ID & lazily allocated cold host/controller metadata. */
	public final recordIcId:Int;
	@:keep var _meta:Null<Avm2RecColdMeta> = null;
	inline function ensureMeta():Avm2RecColdMeta {
		if (_meta == null) _meta = new Avm2RecColdMeta();
		return _meta;
	}

	/** Unboxed scalar fast-path storage for flash.geom.Point / Rectangle / Matrix records. */
	public var geomKind:Int = GEOM_NONE;
	public var gx:Float = 0.0;
	public var gy:Float = 0.0;
	public var gw:Float = 0.0;
	public var gh:Float = 0.0;
	public var gtx(get, set):Float;
	inline function get_gtx():Float return _meta != null ? _meta.gtx : 0.0;
	inline function set_gtx(v:Float):Float { if (v != 0.0 || _meta != null) ensureMeta().gtx = v; return v; }
	public var gty(get, set):Float;
	inline function get_gty():Float return _meta != null ? _meta.gty : 0.0;
	inline function set_gty(v:Float):Float { if (v != 0.0 || _meta != null) ensureMeta().gty = v; return v; }

	public inline function scrubPooledInlineSlots():Void {
		s0Tag = 0; s1Tag = 0; s2Tag = 0; s3Tag = 0;
		s0Obj = null; s1Obj = null; s2Obj = null; s3Obj = null;
	}

	/** Sandbox heap identity & host-proxy isolation token for whole-VM rollback snapshots. */
	public var dirtyGen:Int = 0;
	public var objId(get, set):Int;
	inline function get_objId():Int return _meta != null ? _meta.objId : 0;
	inline function set_objId(v:Int):Int { if (v != 0 || _meta != null) ensureMeta().objId = v; return v; }
	public var hostToken(get, set):Null<String>;
	inline function get_hostToken():Null<String> return _meta != null ? _meta.hostToken : null;
	inline function set_hostToken(v:Null<String>):Null<String> { if (v != null || _meta != null) ensureMeta().hostToken = v; return v; }
	public var instanceOfTypeName(get, set):Null<String>;
	inline function get_instanceOfTypeName():Null<String> return _meta != null ? _meta.instanceOfTypeName : null;
	inline function set_instanceOfTypeName(v:Null<String>):Null<String> { if (v != null || _meta != null) ensureMeta().instanceOfTypeName = v; return v; }

	/** O(1) epoch stamps for zero-allocation GC marking and snapshot deduplication. */
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(?hostToken:String) {
		if (hostToken != null)
			this.hostToken = hostToken;
		this.recordIcId = nextRecordIcId++;
		if (this.shape == null)
			this.shape = SwfAvm2Shape.ROOT;
	}

	public inline function canUseShapeFastPath():Bool {
		return !isEventRecord && geomKind == GEOM_NONE && _values == null && controllerHost == null && read == null && write == null && shape != null && shape.shapeId >= 0;
	}

	public inline function hasOwnPropFast(name:String):Bool {
		return _values != null ? _values.exists(name) : (shape != null && shape.has(name));
	}

	public function peekPropBoxed(name:String):Dynamic {
		if (_values != null)
			return _values.get(name);
		if (shape != null && shape.propCount > 0) {
			var sl = shape.getSlot(name);
			if (sl >= 0)
				return boxSlotValue(getShapeTag(sl), getShapeNum(sl), getShapeObj(sl));
		}
		return null;
	}

	public inline function getShapeSlotBoxed(slot:Int):Dynamic {
		return boxSlotValue(getShapeTag(slot), getShapeNum(slot), getShapeObj(slot));
	}

	public function setShapePropBoxed(name:String, value:Dynamic):Int {
		if (SwfAvm2Undefined.is(value))
			return setShapePropUnboxed(name, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
		if (value == null)
			return setShapePropUnboxed(name, SwfAvm2Value.TAG_NULL, 0.0, null);
		if (Std.isOfType(value, Bool))
			return setShapePropUnboxed(name, SwfAvm2Value.TAG_BOOL, (cast value : Bool) ? 1.0 : 0.0, null);
		if (Std.isOfType(value, Int))
			return setShapePropUnboxed(name, SwfAvm2Value.TAG_INT, ((cast value : Int) : Float), null);
		if (Std.isOfType(value, Float))
			return setShapePropUnboxed(name, SwfAvm2Value.TAG_FLOAT, (cast value : Float), null);
		return setShapePropUnboxed(name, SwfAvm2Value.TAG_OBJ, 0.0, value);
	}

	public inline function getShapeTag(slot:Int):Int {
		return slot < 2 ? (slot == 0 ? s0Tag : s1Tag) : (slot < 4 ? (slot == 2 ? s2Tag : s3Tag) : extTags[slot - 4]);
	}

	public inline function getShapeNum(slot:Int):Float {
		return slot < 2 ? (slot == 0 ? s0Num : s1Num) : (slot < 4 ? (slot == 2 ? s2Num : s3Num) : extNums[slot - 4]);
	}

	public inline function getShapeObj(slot:Int):Dynamic {
		return slot < 2 ? (slot == 0 ? s0Obj : s1Obj) : (slot < 4 ? (slot == 2 ? s2Obj : s3Obj) : extObjs[slot - 4]);
	}

	public inline function readShapeSlotToArena(slot:Int, vTags:Array<Int>, vNums:Array<Float>, vObjs:Array<Dynamic>, dst:Int):Void {
		if (slot < 2) {
			if (slot == 0) {
				var t0 = s0Tag;
				vTags[dst] = t0;
				vNums[dst] = s0Num;
				vObjs[dst] = t0 == SwfAvm2Value.TAG_OBJ ? s0Obj : null;
			} else {
				var t1 = s1Tag;
				vTags[dst] = t1;
				vNums[dst] = s1Num;
				vObjs[dst] = t1 == SwfAvm2Value.TAG_OBJ ? s1Obj : null;
			}
		} else if (slot < 4) {
			if (slot == 2) {
				var t2 = s2Tag;
				vTags[dst] = t2;
				vNums[dst] = s2Num;
				vObjs[dst] = t2 == SwfAvm2Value.TAG_OBJ ? s2Obj : null;
			} else {
				var t3 = s3Tag;
				vTags[dst] = t3;
				vNums[dst] = s3Num;
				vObjs[dst] = t3 == SwfAvm2Value.TAG_OBJ ? s3Obj : null;
			}
		} else {
			var ei = slot - 4;
			var te = extTags[ei];
			vTags[dst] = te;
			vNums[dst] = extNums[ei];
			vObjs[dst] = te == SwfAvm2Value.TAG_OBJ ? extObjs[ei] : null;
		}
	}

	public inline function ensureShapeCapacity(count:Int):Void {
		if (count > 4) {
			var need = count - 4;
			if (extTags == null) {
				extTags = [];
				extNums = [];
				extObjs = [];
			}
			if (extTags.length < need) {
				extTags.resize(need);
				extNums.resize(need);
				extObjs.resize(need);
				#if hl SwfAvm2Array.ensureBoxed(extObjs); #end
			}
		}
	}

	public inline function setShapeSlotUnboxed(slot:Int, tag:Int, num:Float, obj:Dynamic):Void {
		var cleanObj:Dynamic = tag == SwfAvm2Value.TAG_OBJ ? obj : null;
		if (slot < 2) {
			if (slot == 0) {
				s0Tag = tag;
				s0Num = num;
				s0Obj = cleanObj;
			} else {
				s1Tag = tag;
				s1Num = num;
				s1Obj = cleanObj;
			}
		} else if (slot < 4) {
			if (slot == 2) {
				s2Tag = tag;
				s2Num = num;
				s2Obj = cleanObj;
			} else {
				s3Tag = tag;
				s3Num = num;
				s3Obj = cleanObj;
			}
		} else {
			var ei = slot - 4;
			if (extTags == null || extTags.length <= ei)
				ensureShapeCapacity(slot + 1);
			extTags[ei] = tag;
			extNums[ei] = num;
			extObjs[ei] = cleanObj;
		}
	}

	static inline function boxSlotValue(tag:Int, num:Float, obj:Dynamic):Dynamic {
		return switch (tag) {
			case SwfAvm2Value.TAG_UNDEFINED: SwfAvm2Undefined.VALUE;
			case SwfAvm2Value.TAG_NULL: null;
			case SwfAvm2Value.TAG_BOOL: num != 0.0;
			case SwfAvm2Value.TAG_INT: Std.int(num);
			case SwfAvm2Value.TAG_FLOAT: num;
			default: obj;
		};
	}

	public function clearAllProperties():Void {
		s0Tag = 0; s1Tag = 0; s2Tag = 0; s3Tag = 0;
		s0Num = 0.0; s1Num = 0.0; s2Num = 0.0; s3Num = 0.0;
		s0Obj = null; s1Obj = null; s2Obj = null; s3Obj = null;
		if (extTags != null) {
			extTags.resize(0);
			extNums.resize(0);
			extObjs.resize(0);
		}
		if (_values != null)
			_values.clear();
		shape = _values != null ? SwfAvm2Shape.DICT_MODE : SwfAvm2Shape.ROOT;
	}

	public function materializeShapeToValues():Void {
		if (_values == null)
			_values = new Map();
		var count = shape.propCount;
		var names = shape.propNames;
		for (i in 0...count)
			_values.set(names[i], boxSlotValue(getShapeTag(i), getShapeNum(i), getShapeObj(i)));
		s0Obj = null;
		s1Obj = null;
		s2Obj = null;
		s3Obj = null;
		if (extTags != null) {
			extTags.resize(0);
			extNums.resize(0);
			extObjs.resize(0);
		}
		shape = SwfAvm2Shape.DICT_MODE;
	}

	public function setShapePropUnboxed(name:String, tag:Int, num:Float, obj:Dynamic):Int {
		if (!canUseShapeFastPath()) {
			values.set(name, boxSlotValue(tag, num, obj));
			return -1;
		}
		var slot = shape.getSlot(name);
		if (slot >= 0) {
			setShapeSlotUnboxed(slot, tag, num, obj);
			return slot;
		}
		var next = shape.transition(name);
		if (next.isDictMode()) {
			materializeShapeToValues();
			_values.set(name, boxSlotValue(tag, num, obj));
			return -1;
		}
		shape = next;
		slot = next.propCount - 1;
		ensureShapeCapacity(slot + 1);
		setShapeSlotUnboxed(slot, tag, num, obj);
		return slot;
	}

	public function syncEventToValues():Void {
		if (!isEventRecord)
			return;
		if (_values == null)
			_values = new Map();
		if (!_values.exists(TYPES_TAG)) {
			var tags:Array<String> = ["Event", "flash.events.Event"];
			if (evExtraTags != null)
				for (t in evExtraTags)
					tags.push(t);
			_values.set(TYPES_TAG, tags);
		}
		_values.set("type", evType);
		_values.set("bubbles", evBubbles);
		_values.set("cancelable", evCancelable);
		_values.set("eventPhase", evPhase);
		if (evTarget != null || _values.exists("target"))
			_values.set("target", evTarget);
		if (evCurrentTarget != null || _values.exists("currentTarget"))
			_values.set("currentTarget", evCurrentTarget);
		_values.set("__stopProp", evStopProp);
		_values.set("__stopImm", evStopImm);
		_values.set("__defaultPrev", evDefaultPrev);
		if (evRuntime != null && !_values.exists("preventDefault"))
			@:privateAccess evRuntime.attachEventRecordMethods(this);
	}

	public function hydrateEventFromValues(?rt:SwfAvm2Runtime):Void {
		if (_values == null)
			return;
		if (matchesTaggedType("flash.events.Event")) {
			isEventRecord = true;
			evRuntime = rt;
			var tv = _values.get("type");
			evType = tv != null ? SwfAvm2Builtins.toString(tv) : "";
			evBubbles = SwfAvm2Builtins.truthy(_values.get("bubbles"));
			evCancelable = SwfAvm2Builtins.truthy(_values.get("cancelable"));
			var ep = _values.get("eventPhase");
			evPhase = ep != null ? SwfAvm2Builtins.toInt32(ep) : 2;
			evTarget = _values.get("target");
			evCurrentTarget = _values.get("currentTarget");
			evStopProp = SwfAvm2Builtins.truthy(_values.get("__stopProp"));
			evStopImm = SwfAvm2Builtins.truthy(_values.get("__stopImm"));
			evDefaultPrev = SwfAvm2Builtins.truthy(_values.get("__defaultPrev"));
		}
	}

	public function resolveControllerCallback(name:String):Null<Array<Dynamic>->Dynamic> {
		if (controllerHost == null)
			return null;
		var m = ensureMeta();
		if (m.ctrlCallbackHost != controllerHost) {
			m.ctrlCallbackHost = controllerHost;
			m.ctrlCallbacks = new Map();
		} else if (m.ctrlCallbacks != null) {
			var cached = m.ctrlCallbacks.get(name);
			if (cached != null)
				return cached;
		}
		var cb = controllerHost.controllerCallback(this, name);
		if (cb != null) {
			if (m.ctrlCallbacks == null)
				m.ctrlCallbacks = new Map();
			m.ctrlCallbacks.set(name, cb);
		}
		return cb;
	}

	public function tagTypes(types:Array<String>):SwfAvm2Record {
		values.set(TYPES_TAG, types);
		return this;
	}

	public function matchesTaggedType(normalizedTarget:String):Bool {
		if (isEventRecord) {
			if (normalizedTarget == "Event" || normalizedTarget == "flash.events.Event")
				return true;
			if (evExtraTags != null) {
				for (t in evExtraTags)
					if (t == normalizedTarget)
						return true;
			}
		}
		if (_values == null)
			return false;
		var raw = _values.get(TYPES_TAG);
		if (raw != null && Std.isOfType(raw, Array)) {
			var list:Array<Dynamic> = cast raw;
			for (item in list) {
				if (Std.string(item) == normalizedTarget)
					return true;
			}
		}
		return false;
	}

	public function primaryQualifiedTypeName():Null<String> {
		if (geomKind == GEOM_POINT)
			return "flash.geom.Point";
		if (geomKind == GEOM_RECT)
			return "flash.geom.Rectangle";
		if (geomKind == GEOM_MATRIX)
			return "flash.geom.Matrix";
		if (isEventRecord) {
			if (evExtraTags != null && evExtraTags.length > 0)
				return evExtraTags[evExtraTags.length - 1];
			return "flash.events.Event";
		}
		if (_values == null)
			return null;
		var raw = _values.get(TYPES_TAG);
		if (raw != null && Std.isOfType(raw, Array)) {
			var list:Array<Dynamic> = cast raw;
			if (list.length > 1)
				return Std.string(list[1]);
			if (list.length == 1)
				return Std.string(list[0]);
		}
		return null;
	}
}

private class Avm2RecEventData {
	public var evType:String = "";
	public var evBubbles:Bool = false;
	public var evCancelable:Bool = false;
	public var evPhase:Int = 2;
	public var evStopProp:Bool = false;
	public var evStopImm:Bool = false;
	public var evDefaultPrev:Bool = false;
	public var evTarget:Dynamic = null;
	public var evCurrentTarget:Dynamic = null;
	public var evExtraTags:Null<Array<String>> = null;
	public var evRuntime:Null<SwfAvm2Runtime> = null;
	public inline function new() {}
}

private class Avm2RecColdMeta {
	public var gtx:Float = 0.0;
	public var gty:Float = 0.0;
	public var objId:Int = 0;
	public var hostToken:Null<String> = null;
	public var instanceOfTypeName:Null<String> = null;
	public var ctrlCallbacks:Null<Map<String, Array<Dynamic>->Dynamic>> = null;
	public var ctrlCallbackHost:Null<ISwfAvm2Host> = null;
	public inline function new() {}
}
