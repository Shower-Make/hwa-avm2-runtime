package display;

/**
	业务侧的混合模式。后端通过映射或合成实现 Flash 常用模式。

	为什么用 `enum abstract Int` 而不是普通 enum：
	- 存进 EffectVO 时按 Int 存，Reflect.setField / haxe.Json 都能过一手；
	- 快照 / 配置 JSON 里就是一个整数字段，反序列化不用注册特殊解码；
	- to Int / from Int 隐式转换让业务代码可以直接 `if (mode == BlendMode.Add)` 判断，
	  又能塞进 `Array<Dynamic>` / `Map<String, Dynamic>` 之类的松散容器。

	`fromConfigString` 覆盖 LDtk / Animate 配置里可能出现的字符串写法：
	- 短名：`"normal" / "add" / "multiply" / ...`
	- Flash 8 前缀写法：`"_NORMAL" / "_ADD" / ...`
	- overlay / hardlight / difference 回退到 Alpha。
*/
enum abstract BlendMode(Int) to Int from Int {
	var Alpha    = 0;
	var None     = 1;
	var Add      = 2;
	var Multiply = 3;
	var Screen   = 4;
	var Sub      = 5;
	var Erase    = 6;
	var Max      = 7;
	var Min      = 8;
	var Invert   = 9;

	/**
		把配置里的字符串（大小写 / 有无 `_` 前缀不敏感）转成本枚举。识别不到的
		写法回落到 `Alpha`（旧版 EffectVO 的行为一致）。
	*/
	public static function fromConfigString(s:String):BlendMode {
		if (s == null || s == "") return Alpha;
		// 去 `_` 前缀 + 全部大写，得到规范键
		var k = s.charAt(0) == "_" ? s.substr(1) : s;
		k = k.toUpperCase();
		return switch k {
			case "NORMAL", "ALPHA":       Alpha;
			case "NONE":                   None;
			case "ADD":                    Add;
			case "MULTIPLY":               Multiply;
			case "SCREEN":                 Screen;
			case "SUB", "SUBTRACT":        Sub;
			case "ERASE":                  Erase;
			case "MAX", "LIGHTEN":         Max;
			case "MIN", "DARKEN":          Min;
			case "INVERT":                 Invert;
			// Flash 8 有但 h2d 没直接对应，历史行为是走 Alpha 兜底
			case "OVERLAY", "HARDLIGHT",
			     "DIFFERENCE":             Alpha;
			default:                       Alpha;
		}
	}
}
