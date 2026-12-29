package display;

import tools.IResourceProvider;

/** Resource provider capabilities required by visual renderers. */
interface IDisplayResourceProvider extends IResourceProvider {
	/** Load an image resource as a backend-owned display tile. */
	function loadImage(path:String):IDisplayTile;

	/** Return a backend-owned cropped tile view. */
	function cropTile(tile:IDisplayTile, x:Float, y:Float, width:Float, height:Float):IDisplayTile;

	/** Create a solid-color display tile, used as a missing-image fallback. */
	function createColorTile(color:Int, width:Int, height:Int):IDisplayTile;
}
