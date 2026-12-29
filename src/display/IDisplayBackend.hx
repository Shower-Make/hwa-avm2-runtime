package display;
import display.layer.ILayerRegistry;
import display.layer.LayerNodeSpec;
import display.map.IMapRenderData;
import display.IDisplayResourceProvider;
import display.drawable.IImage;
import display.ui.IAlphaMask;
import display.ui.IDisplayText;
import display.drawable.IFrameDisplay;

import display.drawable.IBatchAnimation;
import display.filter.IColorOverlay;
import display.filter.INodeFilters;
import display.drawable.ILayerGroup;
import display.FrameHitboxData;
import haxe.io.Bytes;

/**
 * 引擎后端工厂接口——DisplayMod / Effect / FighterFactory / SwfEngine 通过 Display.backend
 * 拿到这里的实现来构造一切引擎相关的对象，不再直接 new HeapsXxx。
 */
interface IDisplayBackend {
	function wrapRoot(raw:Any):IDisplayObject;
	function createRoot(?parent:IDisplayObject):IDisplayObject;
	function createClipRoot(?parent:IDisplayObject):IDisplayObject;
	function createImage(?tile:IDisplayTile, ?parent:IDisplayObject):IImage;
	function createText(?parent:IDisplayObject):IDisplayText;
	function createTileFactory():Null<IDisplayTileFactory>;
	function decodeImage(bytes:Bytes):Null<RasterImage>;
	function assetWorkProgress():Void;
	function createAlphaMask(mask:IDisplayNode):IAlphaMask;
	function createFrameDisplay(data:IAnimateData, ?parent:IDisplayObject):IFrameDisplay;
	function extractHitboxes(data:IAnimateData, fallbackW:Float, fallbackH:Float):Map<Int, FrameHitboxData>;
	function createSpace(configPath:String):IAnimSpace;
	function createLayerRegistry(parent:IDisplayObject, ?spec:Array<LayerNodeSpec>):ILayerRegistry;
	function zSwap(a:IDisplayNode, b:IDisplayNode):Void;
	function createDebugDraw(parent:IDisplayObject):IDebugDraw;
	function createResourceProvider():IDisplayResourceProvider;
	function createMapView(map:IMapRenderData, resources:IDisplayResourceProvider, layers:ILayerRegistry,
		bgLayer:IDisplayObject):IMapView;
	function createBatchAnimation(parent:IDisplayObject):IBatchAnimation;
	function createColorOverlay(parent:IDisplayObject):IColorOverlay;
	function createNodeFilters(target:IDisplayNode):INodeFilters;
	function createLayerGroup(?parent:IDisplayObject):ILayerGroup;
	function registerEmbeddedFontBytes(bytes:Bytes, ?nameHint:String):Bool;
}
