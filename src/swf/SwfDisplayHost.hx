package swf;

import display.IDisplayNode;
import display.IDisplayObject;
import display.IDisplayTile;
import display.RasterImage;
import display.IDisplayMeshBackend.MeshBatch;
import display.drawable.IImage;
import display.ui.IDisplayText;
import haxe.io.Bytes;

/** Minimal display surface used by timelines and mask groups. */
typedef SwfTimelineDisplay = {
	function createRoot(?parent:IDisplayObject):IDisplayObject;
	function createText(?parent:IDisplayObject):IDisplayText;
};

/** Rendering and upload operations for a UI context. */
typedef SwfDisplayHost = {
	> SwfTimelineDisplay,
	function createImage(tile:Null<IDisplayTile>, parent:Null<IDisplayObject>):IImage;
	function createRgba(width:Int, height:Int, bytes:Bytes, x:Float, y:Float, displayWidth:Null<Float>, displayHeight:Null<Float>):IDisplayTile;
	function disposeTile(tile:IDisplayTile):Void;
	function decodeImage(bytes:Bytes):Null<RasterImage>;
	function zSwap(a:IDisplayNode, b:IDisplayNode):Void;
	function createMesh(batches:Array<MeshBatch>):IDisplayNode;
	function assetWorkProgress():Void;
};
