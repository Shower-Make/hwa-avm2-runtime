package display;

/**
 * 普通显示对象容器。动画、图片等叶显示只实现 IDisplayNode，不能被当作父容器使用。
 * 要将 drawable 挂入树时，应由父 IDisplayObject 执行 addChild(drawable.node)。
 */
interface IDisplayObject extends IDisplayNode {
	var numChildren(get, never):Int;
	function addChild(child:IDisplayNode):Void;
	function addChildAt(child:IDisplayNode, index:Int):Void;
	function removeChild(child:IDisplayNode):Void;
	function getChildAt(index:Int):IDisplayNode;
	function getChildIndex(child:IDisplayNode):Int;
}
