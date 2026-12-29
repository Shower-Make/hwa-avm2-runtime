package display.ui;

import display.drawable.IDrawable;

/**
 * 引擎无关动态文本渲染接口，供 SWF DefineEditText 与 AVM2 flash.text.TextField 使用。
 */
interface IDisplayText extends IDrawable {
	var text(get, set):String;
	var textColor(get, set):Int;
	var fontSize(get, set):Float;
	var align(get, set):String;
	var fieldWidth(get, set):Float;
	var fieldHeight(get, set):Float;
	var wordWrap(get, set):Bool;
	var textWidth(get, never):Float;
	var textHeight(get, never):Float;
}
