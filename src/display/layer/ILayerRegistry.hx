package display.layer;

import display.IDisplayObject;

/**
 * 纯抽象层级图层树注册表接口（与具体渲染引擎和具体游戏业务均解耦）。
 *
 * 仅负责树形容器节点的注册、按 ID / 字符串标签查询、父子重挂载、同级 z 序重排与节点销毁。
 */
interface ILayerRegistry {
	/** 注册表挂载的外部根显示容器。 */
	var root(default, null):IDisplayObject;

	/** 按图层 ID 获取容器节点；不存在时返回 null。 */
	function get(id:String):Null<IDisplayObject>;

	/** 判断指定图层 ID 是否已注册。 */
	function has(id:String):Bool;

	/** 获取指定图层的节点声明副本；不存在时返回 null。 */
	function getSpec(id:String):Null<LayerNodeSpec>;

	/** 按自由字符串标签检索匹配的图层节点（按深度优先的当前 z 序返回）。 */
	function getByTag(tag:String):Array<IDisplayObject>;

	/** 获取指定父图层（`null` 或 `""` 表示根）下的直接子图层 ID 列表（自下而上 z 序）。 */
	function getChildIds(?parentId:String):Array<String>;

	/** 动态新增图层节点；若 ID 非法、已存在或指定的父图层尚未注册则返回 false。 */
	function addLayer(spec:LayerNodeSpec):Bool;

	/** 移除指定图层及其整棵子树的所有已注册后代图层并释放显示节点。 */
	function removeLayer(id:String):Bool;

	/** 将已注册图层移动到新的父图层（`null` 或 `""` 表示根），可选指定目标 z 序下标（禁止形成父子环）。 */
	function reparentLayer(id:String, ?newParentId:String, ?index:Int):Bool;

	/** 重排指定父图层（`null` 或 `""` 表示根）下已注册子图层的相对 z 序；未列出的子图层保持原有槽位。 */
	function reorderChildren(parentId:String, orderedIds:Array<String>):Void;

	/** 清空并销毁注册表创建的全部图层节点（不销毁外部传入的 `root` 本身）。 */
	function clear():Void;
}
