package swf;
import display.BlendMode as DisplayBlendMode;

import display.IDisplayNode;
import format.swf.Data.BlendMode;

/** Keep Flash values for script readback; choose a renderer mode only at the node boundary. */
class SwfDisplayEffects {
	public static function applyBlend(node:IDisplayNode, mode:Null<BlendMode>):Void {
		node.blendMode = switch (mode) {
			case BScreen: DisplayBlendMode.Screen;
			case BMultiply: DisplayBlendMode.Multiply;
			case BAdd: DisplayBlendMode.Add;
			case BSubtract: DisplayBlendMode.Sub;
			case BErase: DisplayBlendMode.Erase;
			case BLighten: DisplayBlendMode.Max;
			case BDarken: DisplayBlendMode.Min;
			case BInvert: DisplayBlendMode.Invert;
			case null, BNormal: DisplayBlendMode.Alpha;
			// No equivalent destination-sampling or alpha-mask operation in the host API.
			case BLayer, BAlpha, BDifference, BOverlay, BHardLight: DisplayBlendMode.Alpha;
		};
	}
}
