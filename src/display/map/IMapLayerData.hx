package display.map;

/** Format-neutral layer placement and order in a rendered map scene. */
interface IMapLayerData {
	var name(get, never):String;
	var nodeKey(get, never):String;
	var worldLayer(get, never):Int;
	var isEntityLayer(get, never):Bool;
	var offsetX(get, never):Float;
	var offsetY(get, never):Float;
	var visible(get, never):Bool;
	var parallaxFactorX(get, never):Float;
	var parallaxFactorY(get, never):Float;
}
