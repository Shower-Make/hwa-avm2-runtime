package swf;

/** Optional script side of the timeline. The renderer does not depend on a VM. */
interface ISwfTimelineRuntime {
	function advanceLogicalClock(deltaSteps:Float):Void;
	function onCreate(clip:SwfMovieClipInstance):Void;
	function onFrame(clip:SwfMovieClipInstance):Void;
	function onEnterFrame(clip:SwfMovieClipInstance):Void;
	function onDispose(clip:SwfMovieClipInstance):Void;
}
