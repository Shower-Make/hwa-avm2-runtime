package display;

/**
 * 全局显示后端入口。Main.init() 里赋值一次，之后整个游戏通过此单例
 * 构造所有显示相关对象，不再直接 new AnimatePlayer / new Object 等。
 *
 * 切引擎时只需在 Main.init() 里换 backend 实现即可，上层代码零改动。
 */
class Display {
	public static var backend:IDisplayBackend;
}
