package swf.avm2;

import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;

/**
 * A bound or lexical AVM2 function closure.
 * Bytecode and standard builtin functions carry serializable integer/string descriptors
 * so whole-VM rollback snapshots can capture and restore closures cleanly.
 */
class SwfAvm2Function {
	public final runtime:Null<SwfAvm2Runtime>;
	public final owner:Null<SwfAvm2Object>;
	public final unitIndex:Int;
	public final methodIndex:Null<Int>;
	public final capturedScopes:Array<SwfAvm2ScopeEntry>;
	public final builtinId:Null<String>;
	public final arity:Int;
	final nativeCall:Null<Array<Dynamic>->Dynamic>;
	public var _cachedBody:Null<SwfAbcModule.Avm2DecodedBody> = null;

	#if hl
	/** Cached direct SLJIT native code handle & slot ID for zero-overhead bound listener dispatch. */
	public var _sljitHandle:Null<hl.Bytes> = null;
	public var _sljitJid:Int = -2;
	public var _sljitGuardKey:Int = 0;

	/** Cached native SLJIT lexical closure state (`0` = unprobed, `1` = ready, `-1` = ineligible). */
	public var _closureJitState:Int = 0;
	public var _closureBundle:Null<hl.Bytes> = null;
	public var _closureActObj:Null<SwfAvm2Object> = null;
	public var _closureOuterObj:Null<SwfAvm2Object> = null;
	public var _closureActNumMask:Int = 0;
	public var _closureOuterNumMask:Int = 0;
	/** 64-byte C `Avm2ClosureFastHdr` for direct C-level `SLJIT -> SLJIT` `ROP_CALL_CLOSURE` jumps. */
	public var _closureFastHdr:Null<hl.Bytes> = null;
	#end

	/** O(1) epoch stamps for zero-allocation GC marking and snapshot deduplication. */
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(runtime:Null<SwfAvm2Runtime>, owner:Null<SwfAvm2Object>, methodIndex:Null<Int>,
			nativeCall:Null<Array<Dynamic>->Dynamic>, unitIndex:Int = 0, ?capturedScopes:Array<Dynamic>, ?builtinId:String, arity:Int = -1,
			?preNormalizedScopes:Array<SwfAvm2ScopeEntry>) {
		this.runtime = runtime;
		this.owner = owner;
		this.unitIndex = unitIndex;
		this.methodIndex = methodIndex;
		this.nativeCall = nativeCall;
		this.capturedScopes = preNormalizedScopes != null ? preNormalizedScopes : normalizeScopes(capturedScopes);
		this.builtinId = builtinId;
		if (arity >= 0) {
			this.arity = arity;
		} else if (methodIndex != null && runtime != null) {
			this.arity = runtime.methodParamCount(unitIndex, methodIndex);
		} else {
			this.arity = 0;
		}
	}

	public static function normalizeScopes(raw:Null<Array<Dynamic>>):Array<SwfAvm2ScopeEntry> {
		if (raw == null || raw.length == 0)
			return [];
		var out:Array<SwfAvm2ScopeEntry> = [];
		out.resize(raw.length);
		for (i in 0...raw.length)
			out[i] = toScopeEntry(raw[i]);
		return out;
	}

	public static inline function toScopeEntry(entry:Dynamic):SwfAvm2ScopeEntry {
		if (Std.isOfType(entry, SwfAvm2ScopeEntry))
			return cast entry;
		if (Std.isOfType(entry, SwfAvm2Object) || Std.isOfType(entry, SwfAvm2Record) || Std.isOfType(entry, SwfAvm2Class))
			return new SwfAvm2ScopeEntry(entry, false);
		if (entry != null && Reflect.isObject(entry) && Reflect.hasField(entry, "value"))
			return new SwfAvm2ScopeEntry(Reflect.field(entry, "value"), Reflect.field(entry, "isWith") == true);
		return new SwfAvm2ScopeEntry(entry, false);
	}

	public function call(args:Array<Dynamic>):Dynamic {
		return callWithReceiver(owner, args);
	}

	public function callWithReceiver(receiver:Null<SwfAvm2Object>, args:Array<Dynamic>):Dynamic {
		if (nativeCall != null)
			return nativeCall(args == null ? [] : args);
		if (methodIndex == null || runtime == null)
			return SwfAvm2Undefined.VALUE;
		var target = owner != null ? owner : (receiver != null ? receiver : runtime.globalObject());
		#if hl
		if (capturedScopes.length > 0 && runtime.jitEnabled) {
			var res = swf.avm2.jit.SwfClosureJit.tryCallBoxed(runtime, this, args);
			if (res != swf.avm2.jit.SwfClosureJit.MISS_SENTINEL)
				return res;
		}
		#end
		return runtime.executeMethodInUnit(target, unitIndex, methodIndex, args == null ? [] : args, cast capturedScopes);
	}

	public function callWithAnyReceiver(anyReceiver:Dynamic, args:Array<Dynamic>):Dynamic {
		if (nativeCall != null)
			return nativeCall(args == null ? [] : args);
		if (methodIndex == null || runtime == null)
			return SwfAvm2Undefined.VALUE;
		var recvObj:Null<SwfAvm2Object> = Std.isOfType(anyReceiver, SwfAvm2Object) ? cast anyReceiver : null;
		var target = owner != null ? owner : (recvObj != null ? recvObj : runtime.globalObject());
		#if hl
		if (capturedScopes.length > 0 && runtime.jitEnabled) {
			var res = swf.avm2.jit.SwfClosureJit.tryCallBoxed(runtime, this, args);
			if (res != swf.avm2.jit.SwfClosureJit.MISS_SENTINEL)
				return res;
		}
		#end
		return runtime.executeMethodInUnit(target, unitIndex, methodIndex, args == null ? [] : args, cast capturedScopes);
	}

	/** AS3 bound-method & closure equality (`===`): two bound methods on the same receiver and trait method are strictly equal. */
	public function equals(other:Null<SwfAvm2Function>):Bool {
		if (other == null)
			return false;
		if (this == other)
			return true;
		if (owner != null && other.owner == owner && methodIndex != null && other.methodIndex == methodIndex && unitIndex == other.unitIndex
			&& capturedScopes.length == 0 && other.capturedScopes.length == 0)
			return true;
		if (builtinId != null && builtinId == other.builtinId && owner == other.owner)
			return true;
		return false;
	}
}
