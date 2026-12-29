package tools;
import haxe.io.Bytes;

/**
	资源加载的引擎无关抽象层。

	map 的**数据与加载**侧（`MapConfig` 读 config.json、`FightMap` 读 ldtk 工程
	与外置关卡、`LuaRunner.runResource` 读脚本源码）通过这一层拿文本，不再直接
	碰 `hxd.res.Loader` / `Res`。换渲染后端时只要另写一份 provider，本层完全
	不需要动。

	接口刻意最小化：只覆盖"存在检查 + 文本读取 + 缓存清理"三件事 —— map 数据层
	用不到二进制读，就不摆出来。图集纹理 / 背景大图之类的图形资源仍由 view 侧
	backend 自行处理（heaps 后端在 `HeapsResourceProvider.hxLoader` 上暴露底层
	`Loader`，view 直接拿去解码即可）。
*/
interface IResourceProvider {
	/** 该路径下是否存在可读资源。 */
	function exists(path:String):Bool;

	/** 按 UTF-8 读取整个资源文本；找不到 / 读失败时抛异常。 */
	function loadText(path:String):String;

	/** Read an opaque binary resource. Missing resources return null. */
	function loadBytes(path:String):Bytes;

	/** List direct children of a virtual directory; return an empty array if absent. */
	function listFiles(path:String):Array<ResourceFile>;

	/** 释放持有的缓存（例如 heaps 的图集纹理）。dispose 后不应再调用其它方法。 */
	function dispose():Void;
}
