package display;

import haxe.io.Bytes;

/** An owned buffer of tightly packed, straight-alpha RGBA pixels. */
typedef RasterImage = {
	var width:Int;
	var height:Int;
	var rgba:Bytes;
}
