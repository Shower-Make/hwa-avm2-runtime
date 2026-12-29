package display.ui;

import display.IDisplayNode;

/** Alpha-mask contract. The backend decides how mask pixels are sampled. */
interface IAlphaMask {
	var node(get, never):IDisplayNode;
	function applyTo(target:IDisplayNode):Void;
	function setSmooth(enabled:Bool):Void;
	function dispose():Void;
}
