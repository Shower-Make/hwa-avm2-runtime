package display.drawable;

import display.IDisplayTile;

/**
 * 静态图片渲染对象：一张贴片，有变换 / 滤镜 / 生命周期（继承 IDrawable）。
 * heaps 侧 = Image（h2d.Bitmap 包装）。
 */
interface IImage extends IDrawable {
	/** 设置（或替换）静态贴片；传 null 清空。 */
	function setTile(tile:IDisplayTile):Void;

	/** 设置双线性平滑采样（对应 Flash Bitmap.smoothing）。 */
	function setSmooth(smooth:Bool):Void;
}
