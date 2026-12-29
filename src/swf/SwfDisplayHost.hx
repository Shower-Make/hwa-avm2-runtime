package swf;

import display.IDisplayNode;
import display.IDisplayObject;
import display.IDisplayTile;
import display.RasterImage;
import display.IDisplayMeshBackend.MeshBatch;
import display.drawable.IImage;
import display.ui.IDisplayText;
import haxe.io.Bytes;

/** Display operations required by generic SWF timeline and visual asset code. */
typedef SwfDisplayHost = {
	function createRoot(parent:Null<IDisplayObject>):IDisplayObject;
	function createImage(tile:Null<IDisplayTile>, parent:Null<IDisplayObject>):IImage;
	function createText(parent:Null<IDisplayObject>):IDisplayText;
	function createRgba(width:Int, height:Int, bytes:Bytes, x:Float, y:Float, displayWidth:Null<Float>, displayHeight:Null<Float>):IDisplayTile;
	function disposeTile(tile:IDisplayTile):Void;
	function decodeImage(bytes:Bytes):Null<RasterImage>;
	function zSwap(a:IDisplayNode, b:IDisplayNode):Void;
	function createMesh(batches:Array<MeshBatch>):IDisplayNode;
	function assetWorkProgress():Void;
};
