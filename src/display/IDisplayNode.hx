package display;
import display.filter.INodeFilters;

/**
 * 项目自己的显示节点契约：变换、坐标、滤镜与生命周期。
 * 不提供子节点操作；只有 IDisplayObject 表示可挂载子节点的普通容器。
 */
interface IDisplayNode {
	var x(get, set):Float;
	var y(get, set):Float;
	var scaleX(get, set):Float;
	var scaleY(get, set):Float;
	/** 旋转，单位为弧度。 */
	var rotation(get, set):Float;
	var alpha(get, set):Float;
	var visible(get, set):Bool;
	var blendMode(get, set):BlendMode;
	var parent(get, never):IDisplayObject;
	var filters(get, never):INodeFilters;
	/** Current local affine transform copy; null means the decomposed properties are active. */
	function getLocalMatrix():Null<Affine2D>;
	/** Reads the local affine translation without allocating a matrix copy. */
	function getLocalMatrixX():Float;
	function getLocalMatrixY():Float;
	/** Sets a complete local affine transform; null restores x/y/scale/rotation behavior. */
	function setLocalMatrix(matrix:Null<Affine2D>):Void;
	function setScale(v:Float):Void;
	/** Applies a local-space scissor rectangle (used by Flash `DisplayObject.scrollRect`). */
	function setScrollRect(x:Float, y:Float, width:Float, height:Float):Void;
	/** Clears any active `scrollRect` scissor rectangle on this node. */
	function clearScrollRect():Void;

	function localToGlobal(x:Float, y:Float):DisplayPoint;
	function globalToLocal(x:Float, y:Float):DisplayPoint;
	/** 只从父节点摘除，不销毁自身，可再次挂载。 */
	function remove():Void;
	/** 清理此节点的后端资源与滤镜；容器实现可递归清理子树。drawable 自身资源由 IDrawable.dispose 管理。 */
	function dispose():Void;
}
