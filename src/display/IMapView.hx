package display;

/**
 * 地图渲染视图契约。地图数据与资源服务由组合根注入，具体实现属于渲染后端。
 *
 * 销毁顺序：先 dispose 视图（释放烘焙目标），再 dispose 地图资源 provider
 * （释放图集源纹理及缓存）。
 */
interface IMapView {
	/** 地图数据准备完成后，绘制背景与瓦片图层。 */
	function build():Void;

	/** 按相机当前世界坐标更新视差偏移。 */
	function applyParallax(cameraX:Float, cameraY:Float):Void;

	/** 释放后端持有的渲染资源；必须早于地图资源 provider 的 dispose。 */
	function dispose():Void;
}
