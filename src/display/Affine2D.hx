package display;

/**
 * 引擎无关的 2D 仿射变换矩阵，字段名与 h2d.Matrix 保持一致：
 *   | a  c  x |
 *   | b  d  y |
 *   | 0  0  1 |
 *
 * 与渲染引擎的矩阵类型完全独立；后端按此结构读取和写入变换。
 */
typedef Affine2D = {
	var a:Float;
	var b:Float;
	var c:Float;
	var d:Float;
	var x:Float;
	var y:Float;
}
