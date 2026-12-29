package display.map;

import display.map.IMapLayerData;
import display.map.MapRenderTypes.MapBackgroundData;

/** Engine-neutral map content needed by a renderer. Implementations may expose source data lazily. */
interface IMapRenderData {
	var projectDir(get, never):String;
	var backgroundColor(get, never):Int;
	var backgroundImage(get, never):Null<MapBackgroundData>;
	var layers(get, never):Array<IMapLayerData>;
}
