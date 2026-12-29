package display;

import display.BlendMode;

/**
 * 引擎无关的动画数据查询接口。
 *
 * 内部帧存储（bakedFrames / tiles / library）对上层隐藏；
 * 渲染由 IAnimation 负责，数据查询只暴露 display 层真正需要的信息。
 *
 * Frame / tile 存储对业务层隐藏；后端实现封装引擎专属解析数据。
 */
interface IAnimateData {
	/** 动画帧率，通常 24 或 30。 */
	var frameRate(get, never):Float;

	/** 总烘焙帧数（即 bakedFrames.length）。 */
	var frameCount(get, never):Int;

	/** 是否存在该标签。 */
	function hasLabel(name:String):Bool;

	/**
	 * 返回标签对应的起始帧号；标签不存在时返回 0。
	 * 等效于旧 ParsedAnimateData.getFrameByLabel。
	 */
	function frameOfLabel(name:String):Int;

	/**
	 * 遍历所有标签的帧号（值，非 key）。
	 * 旧 `for (lblFrame in animData.labels.iterator())` 的替换品。
	 */
	function labelFrames():Iterator<Int>;

	/** Override the blend mode of every drawable element in this animation. */
	function applyBlendMode(mode:BlendMode):Void;

}
