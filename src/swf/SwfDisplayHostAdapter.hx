package swf;

import display.IDisplayBackend;
import display.IDisplayMeshBackend;
import display.IDisplayNode;
import display.IDisplayObject;
import display.IDisplayTile;
import display.IDisplayTileFactory;
import haxe.io.Bytes;

/** Temporary adapter for applications that still expose the legacy display interfaces. */
class SwfDisplayHostAdapter {
	public static function fromLegacy(backend:IDisplayBackend, tileFactory:IDisplayTileFactory):SwfDisplayHost {
		return {
			createRoot: function(parent:Null<IDisplayObject>) return backend.createRoot(parent),
			createImage: function(tile:Null<IDisplayTile>, parent:Null<IDisplayObject>) return backend.createImage(tile, parent),
			createText: function(parent:Null<IDisplayObject>) return backend.createText(parent),
			createRgba: function(width:Int, height:Int, bytes:Bytes, x:Float, y:Float, displayWidth:Null<Float>, displayHeight:Null<Float>)
				return tileFactory.createRgba(width, height, bytes, x, y, displayWidth, displayHeight),
			disposeTile: tile -> tileFactory.disposeTile(tile),
			decodeImage: bytes -> backend.decodeImage(bytes),
			zSwap: (a, b) -> backend.zSwap(a, b),
			createMesh: batches -> Std.isOfType(backend, IDisplayMeshBackend)
				? (cast backend : IDisplayMeshBackend).createMesh(batches)
				: null,
			assetWorkProgress: () -> backend.assetWorkProgress()
		};
	}
}
