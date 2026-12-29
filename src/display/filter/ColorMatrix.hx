package display.filter;

/**
	4×5 色彩矩阵：`Array<Float>` 长 20，行主序，通道顺序 RGBA。取代旧的
	ColorXform + ColorXforms 双文件方案 —— 颜色变换只走这一条路。

	布局：
	```
	[ Rr Rg Rb Ra Ro ]     R'   Rr Rg Rb Ra Ro     R
	[ Gr Gg Gb Ga Go ]  ×  G' = Gr Gg Gb Ga Go  ×  G
	[ Br Bg Bb Ba Bo ]     B'   Br Bg Bb Ba Bo     B
	[ Ar Ag Ab Aa Ao ]     A'   Ar Ag Ab Aa Ao     A
	                                                1
	```
	即 `chan' = row · [R, G, B, A, 1]ᵀ`。`Ro / Go / Bo / Ao` 是常数偏移列。

	为什么用 `Array<Float>` 而不是结构 typedef 或 h3d.Matrix：
	- 结构 typedef 要写 20 个 var，噪音大且 Reflect 遍历不友好
	- Matrix 是 4×4，缺一列常数偏移，接口层不引入 heaps 类型
	- Array 是最扁平的表示，Json / 快照 / hxsl @param vec[20] 都能直接吃
*/
typedef ColorMatrix = Array<Float>;

/**
	ColorMatrix 的构造 + 组合工具。全静态、纯运算，无引擎依赖。
*/
class ColorMatrixOps {
	/** 恒等矩阵：out = in，颜色不变。 */
	public static inline function identity():ColorMatrix
		return [
			1, 0, 0, 0, 0,
			0, 1, 0, 0, 0,
			0, 0, 1, 0, 0,
			0, 0, 0, 1, 0
		];

	/**
		加法偏移：等效于旧的 `ColorXforms.fromAdd(r, g, b, a)`。DisplayMod 命中闪色
		走这条：给基色叠一个 (hitColorR, hitColorG, hitColorB, 0)。
	*/
	public static inline function fromAdd(r:Float, g:Float, b:Float, a:Float = 0):ColorMatrix
		return [
			1, 0, 0, 0, r,
			0, 1, 0, 0, g,
			0, 0, 1, 0, b,
			0, 0, 0, 1, a
		];

	/**
		Flash ColorTransform 8 参数：`out = in * mul + add`。ColorXform typedef
		本来是这个语义，改用矩阵表达把 mul / add 一次装完。
	*/
	public static inline function fromMulAdd(mulR:Float, mulG:Float, mulB:Float, mulA:Float,
			addR:Float, addG:Float, addB:Float, addA:Float):ColorMatrix
		return [
			mulR, 0,    0,    0,    addR,
			0,    mulG, 0,    0,    addG,
			0,    0,    mulB, 0,    addB,
			0,    0,    0,    mulA, addA
		];

	/**
		Shadow.ColorFadeShader 的矩阵版本。原 shader 逻辑：
		  gray = dot(rgb, [0.299, 0.587, 0.114])
		  target = useSolid ? targetRGB : vec3(gray) * targetRGB
		  rgb' = mix(rgb, target, mixRate)   // = rgb * (1 - mixRate) + target * mixRate
		  a'   = a * targetAlpha

		useSolid=false 时 target 是 (gray * tR, gray * tG, gray * tB)，都是 RGB 的
		线性组合，能压进矩阵行；useSolid=true 时 target 与 in 完全无关，是纯 offset。
		alpha 独立于 RGB，永远走 `a * targetAlpha`。

		参数：
		  color    —— 0xRRGGBB，目标 tint（0-255 × 3）
		  alpha    —— 目标 alpha，最终乘到 in.a 上（1 = 保持原透明度）
		  mixRate  —— 0 = 保原图，1 = 完全用 target 色替换
		  useSolid —— true 走纯色替换；false 走"灰度 × tint"
	*/
	/** 原地写入加法色彩矩阵，零 Array<Float> 分配（供 DisplayMod 命中染色每帧复用）。 */
	public static inline function writeAdd(out:ColorMatrix, r:Float, g:Float, b:Float, a:Float = 0.0):ColorMatrix {
		out[0] = 1; out[1] = 0; out[2] = 0; out[3] = 0; out[4] = r;
		out[5] = 0; out[6] = 1; out[7] = 0; out[8] = 0; out[9] = g;
		out[10] = 0; out[11] = 0; out[12] = 1; out[13] = 0; out[14] = b;
		out[15] = 0; out[16] = 0; out[17] = 0; out[18] = 1; out[19] = a;
		return out;
	}

	/** 原地写入残影渐变矩阵，零 Array<Float> 分配（供 Shadow.updateColor 每帧复用）。 */
	public static function writeColorFade(out:ColorMatrix, color:Int, alpha:Float, mixRate:Float, useSolid:Bool):ColorMatrix {
		var tR = ((color >> 16) & 0xFF) / 255.0;
		var tG = ((color >> 8)  & 0xFF) / 255.0;
		var tB = ( color        & 0xFF) / 255.0;
		var wR = 0.299;
		var wG = 0.587;
		var wB = 0.114;
		var m = 1.0 - mixRate;
		if (useSolid) {
			out[0] = m; out[1] = 0; out[2] = 0; out[3] = 0; out[4] = tR * mixRate;
			out[5] = 0; out[6] = m; out[7] = 0; out[8] = 0; out[9] = tG * mixRate;
			out[10] = 0; out[11] = 0; out[12] = m; out[13] = 0; out[14] = tB * mixRate;
			out[15] = 0; out[16] = 0; out[17] = 0; out[18] = alpha; out[19] = 0;
		} else {
			out[0] = m + mixRate * tR * wR; out[1] = mixRate * tR * wG;     out[2] = mixRate * tR * wB;     out[3] = 0; out[4] = 0;
			out[5] = mixRate * tG * wR;     out[6] = m + mixRate * tG * wG; out[7] = mixRate * tG * wB;     out[8] = 0; out[9] = 0;
			out[10] = mixRate * tB * wR;    out[11] = mixRate * tB * wG;    out[12] = m + mixRate * tB * wB; out[13] = 0; out[14] = 0;
			out[15] = 0;                    out[16] = 0;                    out[17] = 0;                    out[18] = alpha; out[19] = 0;
		}
		return out;
	}

	public static function fromColorFade(color:Int, alpha:Float, mixRate:Float, useSolid:Bool):ColorMatrix {
		var tR = ((color >> 16) & 0xFF) / 255.0;
		var tG = ((color >> 8)  & 0xFF) / 255.0;
		var tB = ( color        & 0xFF) / 255.0;
		// 灰度权重（BT.601 亮度公式）
		var wR = 0.299;
		var wG = 0.587;
		var wB = 0.114;
		var m = 1.0 - mixRate;

		if (useSolid) {
			// target 与源无关：mix(rgb, targetRGB, mixRate) = rgb*(1-m) + target*m
			// = 对 rgb 通道乘 (1-mixRate)，加 target*mixRate（常数偏移列）
			return [
				m, 0, 0, 0, tR * mixRate,
				0, m, 0, 0, tG * mixRate,
				0, 0, m, 0, tB * mixRate,
				0, 0, 0, alpha, 0
			];
		} else {
			// target 是 gray * tint —— gray = wR*R + wG*G + wB*B，
			// 所以 target_R = tR * (wR*R + wG*G + wB*B)，另两个同理。
			// mix 展开：out_R = (1-mixRate)*R + mixRate * tR * (wR*R + wG*G + wB*B)
			//         = R * ((1-mixRate) + mixRate*tR*wR) + G * (mixRate*tR*wG) + B * (mixRate*tR*wB)
			return [
				m + mixRate * tR * wR, mixRate * tR * wG,     mixRate * tR * wB,     0,     0,
				mixRate * tG * wR,     m + mixRate * tG * wG, mixRate * tG * wB,     0,     0,
				mixRate * tB * wR,     mixRate * tB * wG,     m + mixRate * tB * wB, 0,     0,
				0,                     0,                     0,                     alpha, 0
			];
		}
	}
}
