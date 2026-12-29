package display;
import tools.geom.Bounds;


/**
	引擎无关的调试可视化接口。业务侧持有一份 IDebugDraw，帧首 beginFrame() 清屏，
	之后 push 形状；具体渲染由后端实现（HeapsDebugDraw 用 h2d.Graphics）。

	现在只有两个原语，覆盖 Battle.drawDebugBoxes 实际用到的情形：
	  - fillRect  —— 绘制提交的矩形和相交区域，填充色和描边色相同
	  - cross     —— 零尺寸 bodyBox 的十字标记

	颜色是 0xRRGGBB 24 bit 整数，跟 heaps 的调色板对齐；换后端时后端自己翻译。
*/
interface IDebugDraw {
	/** 帧起点：清空上一帧的绘制。 */
	function beginFrame():Void;

	/** 填充矩形 + 同色描边。alpha 只作用于填充；描边不透明。 */
	function fillRect(bounds:Bounds, color:Int, alpha:Float, lineWidth:Float = 1):Void;

	/** 十字标记，用于零尺寸盒子。size 是十字每条腿的长度。 */
	function cross(x:Float, y:Float, size:Float, color:Int, lineWidth:Float = 2):Void;

	/** 从图层摘掉、释放引擎资源。 */
	function dispose():Void;
}
