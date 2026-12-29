package display.drawable;

/**
 * 可由外部时间轴驱动的 drawable。实现可以是预烘焙的单体动画，也可以在后端内部组合渲染对象；
 * node 只暴露 IDisplayNode，组合结构不能借此获得对外添加子节点的容器 API。
 * 帧脚本由逻辑时间轴执行；renderFrame 只同步画面，不能触发战斗逻辑。
 */
interface IFrameDisplay extends IDrawable {
	function setDisplayScale(x:Float, y:Float):Void;
	function renderFrame(frameIndex:Int):Void;
}
