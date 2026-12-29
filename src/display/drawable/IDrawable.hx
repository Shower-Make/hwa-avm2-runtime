package display.drawable;

import display.IDisplayNode;
import display.IDisplayObject;

/**
 * 渲染对象基接口：图片 / 动画 / 批集合动画 的共同抽象（对应 heaps 的 h2d.Drawable 思路）。
 *
 * 变换、父级引用与节点滤镜通过 `node`（IDisplayNode）访问。此契约不使 drawable 成为容器。
 * 后端将实际渲染对象适配成节点，不向业务暴露原生对象。
 */
interface IDrawable {
	/** 渲染对象对应的稳定节点适配器，变换 / 可见性走它。 */
	var node(get, never):IDisplayNode;

	/** 挂到 parent 下（已有 parent 先摘除）。 */
	function attachTo(parent:IDisplayObject):Void;

	/** 从父节点摘除（不销毁，可再次 attachTo）。 */
	function detach():Void;

	/** 全量销毁：释放 GPU 资源并从场景树摘除；之后本对象不可用。 */
	function dispose():Void;

	// ---- 滤镜（统一走 INodeFilters：blur / glow / 自定义 shader，可叠加）----

	function setBlur(radius:Float):Void;
	function setGlow(color:Int, radius:Float, alpha:Float):Void;
	function clearFilters():Void;
}
