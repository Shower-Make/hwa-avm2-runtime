package display.layer;

/**
 * 纯抽象图层节点声明（与具体游戏业务、相机、地图、UI 或特效概念完全解耦）。
 *
 * 仅描述树形拓扑关系（`id` / `parent`）、自由字符串标签（`tags`）与基础显示属性（`visible` / `alpha`）。
 * 同一父节点下的声明顺序即为自下而上的初始 z 序。
 */
typedef LayerNodeSpec = {
	var id:String;
	@:optional var parent:String;
	@:optional var tags:Array<String>;
	@:optional var name:String;
	@:optional var visible:Bool;
	@:optional var alpha:Float;
}
