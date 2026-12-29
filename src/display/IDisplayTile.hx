package display;

/**
	引擎无关的图像贴片：只暴露业务侧真正会读的 width / height。渲染时后端把它
	`cast` 回自己的原生类型（Heaps 侧就是 h2d.Tile）；跟 Affine2D 一样是**结构化
	typedef**，heaps 的 h2d.Tile 有同名 public 字段（Float），零成本天然满足。

	为什么这两个字段就够：
	  - flashtoTexture.HitboxExtractor 只读 tile.width / tile.height 做包围盒计算；
	  - 别的地方（Shadow / AnimatePlayer 等）本来就把 tile 传进 heaps 的批渲染 API，
	    那一步 cast 回 h2d.Tile 就行，接口不用暴露 heaps 特定的 getTexture / sub 等。

	换后端时后端类只要有 `width` / `height` 两个 Float public 字段，就自然满足。
*/
typedef IDisplayTile = {
	// h2d.Tile 上 width / height 是 (default, null)：字段存值 + 外部只读。
	// 这里必须 1:1 跟着写，否则 Haxe 报 "Inconsistent getter/setter" 让 h2d.Tile
	// 不再满足结构类型。
	var width(default, null):Float;
	var height(default, null):Float;
}
