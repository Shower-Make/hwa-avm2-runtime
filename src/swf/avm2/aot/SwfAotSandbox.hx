package swf.avm2.aot;

import swf.avm2.SwfAvm2Builtins;
import swf.avm2.SwfAvm2Runtime;

/** Deterministic sandbox trap thrown when an AOT-compiled SWF exceeds instruction gas or recursion depth. */
class SwfAotSandboxException {
	public final kind:String;
	public final message:String;

	public function new(kind:String, message:String) {
		this.kind = kind;
		this.message = message;
	}

	public function toString():String
		return '[SwfAotSandbox:$kind] $message';
}

typedef SwfAotObjectSnap = {
	final objId:Int;
	final className:String;
	final fields:Dynamic;
	final dynProps:Null<Array<{k:String, v:Dynamic}>>;
};

typedef SwfAotVmSnapshot = {
	final rngLow:Int;
	final rngHigh:Int;
	final logicalTick:Int;
	final nextObjId:Int;
	final objects:Array<SwfAotObjectSnap>;
};

/**
 * Per-fighter isolated execution sandbox for AOT-transpiled AVM2 bytecode.
 * Guarantees:
 * - Zero shared mutable static state across fighter instances (mirror matches use separate contexts)
 * - Deterministic amortized instruction gas metering & call-depth limiting (prevents infinite loops in MOD SWFs)
 * - Sub-microsecond whole-VM struct snapshot capture & restoration for Rollback Netcode
 */
class SwfAotSandboxContext {
	public static inline var DEFAULT_GAS_LIMIT:Int = 200000;
	public static inline var MAX_CALL_DEPTH:Int = 64;

	public var gas:Int = DEFAULT_GAS_LIMIT;
	public var callDepth:Int = 0;

	public var rngLow:Int;
	public var rngHigh:Int;
	public var logicalTick:Int = 0;
	public var nextObjId:Int = 1;

	/** Dense heap table for this fighter VM (`objId -> SwfAotObject`). */
	public final heap:Array<Null<SwfAotObject>> = [null];

	/** Per-sandbox isolated class static containers (`qualifiedClassName -> SwfAotObject`). */
	public final statics:Map<String, SwfAotObject> = new Map();

	/** Optional hybrid interpreter fallback for dynamic DisplayObject / stage reflection. */
	public var fallbackVm:Null<SwfAvm2Runtime> = null;

	public final traceLog:Array<String> = [];
	public var silentTrace:Bool = false;

	public function new(seed:Int = 0x5A17B05E, ?fallbackVm:SwfAvm2Runtime) {
		this.rngLow = seed ^ 0x13579BDF;
		this.rngHigh = (seed << 3) ^ 0x2468ACE1;
		if (this.rngLow == 0 && this.rngHigh == 0)
			this.rngLow = 1;
		this.fallbackVm = fallbackVm;
	}

	public inline function resetGas(limit:Int = DEFAULT_GAS_LIMIT):Void {
		this.gas = limit;
		this.callDepth = 0;
	}

	public function trapGas():Void {
		throw new SwfAotSandboxException("GAS_LIMIT", "AOT sandbox instruction limit exceeded");
	}

	public function trapDepth():Void {
		this.callDepth = 0;
		throw new SwfAotSandboxException("DEPTH_LIMIT", "AOT sandbox call depth limit exceeded");
	}

	public function registerObject(obj:SwfAotObject):Int {
		var id = nextObjId++;
		obj.objId = id;
		if (id >= heap.length)
			heap.resize(id + 1);
		heap[id] = obj;
		return id;
	}

	/** Deterministic xorshift64* PRNG isolated per fighter sandbox (matches rollback determinism). */
	public function nextRandom():Float {
		var x0 = rngLow;
		var x1 = rngHigh;
		x1 ^= (x1 << 12) | (x0 >>> 20);
		x0 ^= (x0 << 12);
		x0 ^= (x0 >>> 25) | (x1 << 7);
		x1 ^= (x1 >>> 25);
		x1 ^= (x1 << 27) | (x0 >>> 5);
		x0 ^= (x0 << 27);
		rngLow = x0;
		rngHigh = x1;
		var u = (x1 >>> 1) & 0x7FFFFFFF;
		return (u : Float) / 2147483648.0;
	}

	public inline function getTimer():Int
		return logicalTick * 16;

	public function traceValue(msg:Dynamic):Void {
		var s = Std.string(msg);
		traceLog.push(s);
		if (!silentTrace)
			Sys.println('[AOT-TRACE] $s');
	}

	/** Whole-VM deterministic rollback snapshot using generated zero-reflection struct copiers. */
	public function captureSnapshot():SwfAotVmSnapshot {
		var snaps:Array<SwfAotObjectSnap> = [];
		for (i in 1...nextObjId) {
			var obj = i < heap.length ? heap[i] : null;
			if (obj == null)
				continue;
			var dynList:Null<Array<{k:String, v:Dynamic}>> = null;
			if (obj.hasDynProps) {
				dynList = [];
				for (k => v in obj.dynProps)
					dynList.push({k: k, v: v});
			}
			snaps.push({
				objId: obj.objId,
				className: obj.aotClassName,
				fields: obj.captureFields(),
				dynProps: dynList
			});
		}
		return {
			rngLow: rngLow,
			rngHigh: rngHigh,
			logicalTick: logicalTick,
			nextObjId: nextObjId,
			objects: snaps
		};
	}

	public function restoreSnapshot(snap:SwfAotVmSnapshot):Void {
		rngLow = snap.rngLow;
		rngHigh = snap.rngHigh;
		logicalTick = snap.logicalTick;
		for (i in (snap.nextObjId)...heap.length)
			heap[i] = null;
		nextObjId = snap.nextObjId;
		for (os in snap.objects) {
			var obj = os.objId < heap.length ? heap[os.objId] : null;
			if (obj == null)
				continue;
			obj.restoreFields(os.fields);
			if (obj.hasDynProps || os.dynProps != null) {
				obj.dynProps.clear();
				if (os.dynProps != null && os.dynProps.length > 0) {
					for (p in os.dynProps)
						obj.dynProps.set(p.k, p.v);
					obj.hasDynProps = true;
				} else {
					obj.hasDynProps = false;
				}
			}
		}
	}

	public function getPropDynamic(target:Dynamic, name:String):Dynamic {
		if (target == null)
			throw new SwfAotSandboxException("TYPE_ERROR", 'Cannot read $name on null');
		if (Std.isOfType(target, SwfAotObject))
			return (cast target : SwfAotObject).getPropDyn(name);
		return Reflect.getProperty(target, name);
	}

	public function setPropDynamic(target:Dynamic, name:String, value:Dynamic):Void {
		if (target == null)
			throw new SwfAotSandboxException("TYPE_ERROR", 'Cannot write $name on null');
		if (Std.isOfType(target, SwfAotObject)) {
			(cast target : SwfAotObject).setPropDyn(name, value);
			return;
		}
		Reflect.setProperty(target, name, value);
	}

	public function callPropDynamic(target:Dynamic, name:String, args:Array<Dynamic>):Dynamic {
		if (target == null)
			throw new SwfAotSandboxException("TYPE_ERROR", 'Cannot call $name on null');
		if (Std.isOfType(target, SwfAotObject))
			return (cast target : SwfAotObject).callPropDyn(name, args);
		var fn = Reflect.field(target, name);
		if (Reflect.isFunction(fn))
			return Reflect.callMethod(target, fn, args);
		return null;
	}

	public static inline function toInt32(v:Dynamic):Int
		return SwfAvm2Builtins.toInt32(v);

	public static inline function toNumber(v:Dynamic):Float
		return SwfAvm2Builtins.toNumber(v);

	public static inline function toBool(v:Dynamic):Bool
		return SwfAvm2Builtins.truthy(v);
}

/** Base class for every AOT-compiled AS3 class inside an isolated fighter sandbox. */
class SwfAotObject {
	public final ctx:SwfAotSandboxContext;
	public final aotClassName:String;
	public var objId:Int = 0;
	public final dynProps:Map<String, Dynamic> = new Map();
	public var hasDynProps:Bool = false;

	public function new(ctx:SwfAotSandboxContext, aotClassName:String) {
		this.ctx = ctx;
		this.aotClassName = aotClassName;
		ctx.registerObject(this);
	}

	public function captureFields():Dynamic
		return null;

	public function restoreFields(state:Dynamic):Void {}

	public function getPropDyn(name:String):Dynamic
		return hasDynProps ? dynProps.get(name) : null;

	public function setPropDyn(name:String, value:Dynamic):Void {
		dynProps.set(name, value);
		hasDynProps = true;
	}

	public function callPropDyn(name:String, args:Array<Dynamic>):Dynamic {
		if (hasDynProps) {
			var fn = dynProps.get(name);
			if (Reflect.isFunction(fn))
				return Reflect.callMethod(null, fn, args);
		}
		throw new SwfAotSandboxException("METHOD_NOT_FOUND", 'Unknown method $name on $aotClassName');
	}
}
