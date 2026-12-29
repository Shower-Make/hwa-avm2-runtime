package swf;

/** Optional bridge that schedules AVM2 frame callbacks in the host simulation's frame-end phase. */
interface ISwfFrameScriptQueue {
	function enqueue(clip:SwfMovieClipInstance, frame:Int, callback:Void->Void):Bool;
}
