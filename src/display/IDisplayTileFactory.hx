package display;

import haxe.io.Bytes;

/** Uploads in-memory images independently of file-backed resources. */
interface IDisplayTileFactory {
	/** Create an owned tile from tightly packed, straight RGBA pixels, with a local drawing offset. */
	function createRgba(width:Int, height:Int, bytes:Bytes, x:Float, y:Float,
		?displayWidth:Float, ?displayHeight:Float):IDisplayTile;

	/** Release an owned tile after all image nodes using it have been disposed. */
	function disposeTile(tile:IDisplayTile):Void;
}
