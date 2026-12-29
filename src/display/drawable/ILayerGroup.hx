package display.drawable;

import display.IDisplayNode;
import display.IDisplayObject;

/**
 * 图层组接口：可包含多个子渲染对象的容器，继承IDrawable的所有能力。
 *
 * 提供统一的滤镜/变换控制，可以像操作单个drawable一样操作整个图层组。
 * container 提供项目级显示树的子节点能力；node 仍按 IDrawable 叶节点视图暴露。
 * 实现类需要：
 * - 管理子对象列表
 * - 将滤镜操作传递到所有子对象或容器本身
 * - 支持层次化的渲染树
 */
interface ILayerGroup extends IDrawable {
	/** 普通容器节点，允许将其他 drawable 挂载到组内。 */
	var container(get, never):IDisplayObject;
	/** 添加子对象到图层组 */
	function add(child:IDrawable):Void;

	/** 从图层组移除子对象 */
	function removeDrawable(child:IDrawable):Void;

	/** 移除所有子对象 */
	function removeAll():Void;

	/** 获取所有子对象（只读副本） */
	function getChildObjects():Array<IDrawable>;

	/** 子对象数量 */
	function childCount():Int;

	/**
	 * 批量应用滤镜到所有子对象。
	 *
	 * 示例:
	 * ```haxe
	 * layerGroup.applyFilterToAll(function(child) {
	 *     child.setBlur(5.0);
	 * });
	 * ```
	 */
	function applyFilterToAll(filterFunc:IDrawable->Void):Void;

	/**
	 * 批量设置所有子对象的alpha值。
	 * 注意：会覆盖子对象原有的alpha，不是相乘。
	 */
	function setChildrenAlpha(alpha:Float):Void;

	/**
	 * 批量设置所有子对象的可见性。
	 */
	function setChildrenVisible(visible:Bool):Void;
}
