package swf.avm2;

import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;

/** Pre-allocated reusable call-frame descriptor pointing into the VM's shared unboxed arena. */
@:noCompletion
class SwfAvm2Frame {
	static final EMPTY_OUTER:Array<SwfAvm2ScopeEntry> = [];
	#if hl
	public var mixedContext:Null<swf.avm2.jit.SwfMixedJit.MixedInvocation>;
	#end

	public final depth:Int;
	public var previous:Null<SwfAvm2Frame> = null;
	public var receiver:SwfAvm2Object = null;
	public var unitIndex:Int = 0;
	public var bodyIndex:Int = 0;
	public var boundSuper:Null<AbcClassInfo> = null;
	public var regBase:Int = 0;
	public var regCount:Int = 0;
	public var stackBase:Int = 0;
	public var sp:Int = 0;
	public var scopeBase:Int = 0;
	public var curPc:Int = 0;
	public var offset:Int = 0;
	public var op:Int = -1;
	public var opFlag:Int = 0;
	public var outerScopes:Array<SwfAvm2ScopeEntry> = EMPTY_OUTER;

	public var grownPendingTag:Int = 0;
	public var grownPendingNum:Float = 0.0;
	public var grownPendingObj:Dynamic = null;

	public function new(depth:Int) {
		this.depth = depth;
	}

	public inline function reset(receiver:SwfAvm2Object, previous:Null<SwfAvm2Frame>, unitIndex:Int, bodyIndex:Int, regBase:Int, regCount:Int, stackBase:Int,
			scopeBase:Int, capturedScopes:Null<Array<SwfAvm2ScopeEntry>>, boundSuper:Null<AbcClassInfo>):Void {
		this.receiver = receiver;
		this.previous = previous;
		this.unitIndex = unitIndex;
		this.bodyIndex = bodyIndex;
		this.regBase = regBase;
		this.regCount = regCount;
		this.stackBase = stackBase;
		this.sp = stackBase;
		this.scopeBase = scopeBase;
		this.boundSuper = boundSuper;
		this.curPc = 0;
		this.offset = 0;
		this.op = -1;
		this.opFlag = 0;
		this.outerScopes = (capturedScopes != null && capturedScopes.length > 0) ? capturedScopes : EMPTY_OUTER;
	}
}
