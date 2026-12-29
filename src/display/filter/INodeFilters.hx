package display.filter;
import display.IDisplayNode;

/**
	节点滤镜集：挂在某个 `IDisplayNode`（实体 rootNode / 地图层节点 / battle 容器 /
	任意图层）上的一组可叠加滤镜。取代"一次只能挂单层 blur、
	会被 h2d.Object.filter 单引用覆盖"的方案。

	- 语义引擎无关：模糊 / 发光 / 内建后处理效果 / 清空 / 释放。
	- 工厂 `IDisplayBackend.createNodeFilters`；不支持的后端允许返回 null，调用方 null 兜底。

	heaps 后端内部用 `h2d.Group` 组合多个子滤镜，规避单引用覆盖问题；
	子滤镜对象跨 set 调用复用（只改参数不重建）。
*/
interface INodeFilters {
	/** Replace the inherited SWF clip-depth mask stack for this display node. */
	function setClipMasks(masks:Array<IDisplayNode>):Void;

	/** Apply a timeline ColorTransform after the authored SWF filter chain. */
	function setColorTransform(matrix:Null<ColorMatrix>):Void;

	/** Replace only the authored SWF filter chain; host-owned filters remain intact. */
	function setSwfFilters(filters:Array<SwfFilterSpec>):Void;

	/** 设置模糊半径（像素）。<= 0 移除模糊。 */
	function setBlur(radius:Float):Void;

	/** 设置外发光：颜色 0xRRGGBB、半径（像素）、透明度 0-1、压印强度、质量（迭代次数）。alpha <= 0 或 radius <= 0 移除发光。 */
	function setGlow(color:Int, radius:Float, alpha:Float, strength:Float = 1.0, quality:Int = 2):Void;

	/**
	 * 应用一个引擎无关的内建效果；替换当前效果链，但保留 blur / glow。
	 */
	function setScreenEffect(effect:ScreenEffect):Void;

	/** 追加一个内建效果到当前效果链，不清除已有滤镜或效果。 */
	function addScreenEffect(effect:ScreenEffect):Void;

	/** 清空全部滤镜（等价 target.filter = null）。 */
	function clear():Void;

	/** 摘掉滤镜并释放引用；之后本对象不可用。 */
	function dispose():Void;
}
