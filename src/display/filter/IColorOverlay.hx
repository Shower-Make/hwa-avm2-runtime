package display.filter;

/**
	全屏纯色叠加层（用于命中闪光、暗屏等效果）的引擎无关接口。
	业务侧只调 setColor / resize / visible / alpha；渲染细节由后端实现。

	不支持的后端可以在工厂里返回 null，调用方需 null 检查。
*/
interface IColorOverlay {
	/** 显示 / 隐藏。 */
	var visible(default, set):Bool;

	/** 透明度 0-1。 */
	var alpha(default, set):Float;

	/** 设置颜色（0xRRGGBB）和最大不透明度。 */
	function setColor(color:Int, alphaMax:Float):Void;

	/** 调整覆盖尺寸（随视口变化调用）。 */
	function resize(w:Float, h:Float):Void;

	/** 从场景移除并释放资源。 */
	function dispose():Void;
}
