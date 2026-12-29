package display;
import haxe.io.Bytes;
import tools.ResourceFile;

/**
 * 引擎无关的动画资源空间接口。
 * 对应当前 flashtoTexture.AnimateManager + AnimResourceSpace 对外暴露的能力：
 * 初始化路径、按元件名查烘焙数据、清理资源。
 *
 * FighterFactory 里 "按 configPath 建 space" 的逻辑通过 IDisplayBackend.createSpace
 * 触发；之后所有数据读取都经由此接口，不再直接碰 AnimResourceSpace / ParsedAnimateData。
 */
interface IAnimSpace {
	/** 初始化主动画 JSON 的路径并预加载原始数据。 */
	function initAnimPath(jsonPath:String):Void;

	/**
	 * 按元件名获取烘焙好的动画数据。
	 * symbolName 为 null 或 "" 时返回根时间轴数据。
	 * 加载失败时返回 null。
	 */
	function getAnim(symbolName:String):IAnimateData;

	/** 检查指定路径在本空间的 Loader 里是否存在。 */
	function existsFile(path:String):Bool;

	/** 读取指定路径的文本内容；文件不存在时返回 null。 */
	function loadText(path:String):String;

	/** Read an opaque binary resource from this animation space. */
	function loadBytes(path:String):Bytes;

	/** List direct children of a resource directory. */
	function listFiles(path:String):Array<ResourceFile>;

	/** 释放本空间的所有资源（textures / tiles / raw data / loader cache）。 */
	function clear():Void;
}
