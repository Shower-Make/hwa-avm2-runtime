package swf.avm2.jit;

/**
 * Shared global mailbox resolved via HashLink's built-in `std@sys_resolve_type` when loading
 * runtime-generated `.hl` JIT modules. Contains zero instance fields/methods so `check_same_obj`
 * matches structurally in O(1).
 */
@:keep
class SwfHlJitMailbox {
	public static var exportedEntry:Dynamic = null;
}
