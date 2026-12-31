package display;

/** Optional caller-owned output path for hot hit tests. */
interface IDisplayNodeTransformSink {
	function globalToLocalInto(x:Float, y:Float, out:DisplayPoint):Bool;
}
