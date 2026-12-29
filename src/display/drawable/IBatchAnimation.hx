package display.drawable;

import display.IAnimateData;

/**
 * 附带帧的批集合动画渲染器：一次 beginFrame 起手，随后对多份 IAnimateData 各 draw 一次，
 * 所有 draw 合入同一批 GPU 提交（一帧 = 一组 quad 批量提交）。
 * EffectCtrler 用它跑 sysEffects 里几十上百个特效的 fast path。
 */
interface IBatchAnimation extends IDrawable {
	/** 帧起点：清空累积批次。每帧调一次，在所有 draw 之前。 */
	function beginFrame():Void;

	/**
	 * 把 animData 的第 frame 帧画在 (x, y)，旋转 rotation 弧度，X 方向缩放 dirScaleX
	 * （一般传 ±1 表示水平翻转）。多次 drawAnim 累积进本帧的批，beginFrame 前不刷。
	 */
	function drawAnim(animData:IAnimateData, frame:Int, x:Float, y:Float, rotation:Float, dirScaleX:Float):Void;
}
