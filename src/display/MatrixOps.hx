package display;

/**
		纯 Haxe 2D 仿射变换矩阵运算工具。字段布局由 `Affine2D` 定义：
	  | a  c  x |
	  | b  d  y |
	  | 0  0  1 |

	这里只实现 HitboxExtractor 和 AnimateParser 实际用到的最小集：identity / multiply。
	不依赖任何引擎类型，换后端时这个文件保持不变。
*/
class MatrixOps {
	public static function localOf(node:IDisplayNode):Affine2D {
		var m = node.getLocalMatrix() ?? identity();
		var cos = Math.cos(node.rotation), sin = Math.sin(node.rotation);
		return {
			a:(m.a * cos - m.b * sin) * node.scaleX,
			b:(m.a * sin + m.b * cos) * node.scaleX,
			c:(m.c * cos - m.d * sin) * node.scaleY,
			d:(m.c * sin + m.d * cos) * node.scaleY,
			x:m.x + node.x, y:m.y + node.y
		};
	}

	public static inline function identity():Affine2D
		return {a: 1.0, b: 0.0, c: 0.0, d: 1.0, x: 0.0, y: 0.0};

	/**
		out = a × b（行向量约定：先应用 a，再应用 b）。
		合成两个本项目的仿射变换矩阵。

		公式（行向量 × 矩阵）：
		  out.a = a.a*b.a + a.b*b.c
		  out.b = a.a*b.b + a.b*b.d
		  out.c = a.c*b.a + a.d*b.c
		  out.d = a.c*b.b + a.d*b.d
		  out.x = a.x*b.a + a.y*b.c + b.x
		  out.y = a.x*b.b + a.y*b.d + b.y
	*/
	public static inline function multiply(a:Affine2D, b:Affine2D):Affine2D return {
		a: a.a * b.a + a.b * b.c,
		b: a.a * b.b + a.b * b.d,
		c: a.c * b.a + a.d * b.c,
		d: a.c * b.b + a.d * b.d,
		x: a.x * b.a + a.y * b.c + b.x,
		y: a.x * b.b + a.y * b.d + b.y
	};

	public static inline function clone(m:Affine2D):Affine2D
		return {a: m.a, b: m.b, c: m.c, d: m.d, x: m.x, y: m.y};

	public static inline function transform(m:Affine2D, x:Float, y:Float):DisplayPoint
		return {x: x * m.a + y * m.c + m.x, y: x * m.b + y * m.d + m.y};

	public static inline function inverseTransform(m:Affine2D, x:Float, y:Float):DisplayPoint {
		var det = m.a * m.d - m.b * m.c;
		if (det == 0) throw "Cannot invert singular affine matrix";
		x -= m.x;
		y -= m.y;
		return {x: (x * m.d - y * m.c) / det, y: (-x * m.b + y * m.a) / det};
	}
}
