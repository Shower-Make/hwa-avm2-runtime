package display.map;

/** Small value records shared by map data adapters and render backends. */
typedef MapRenderTileData = {
	var sourceX:Int;
	var sourceY:Int;
	var x:Int;
	var y:Int;
	var alpha:Float;
	var flip:Int;
}

typedef MapIntGridTileData = {
	var value:Int;
	var tilesetUid:Int;
	var x:Int;
	var y:Int;
	var width:Int;
	var height:Int;
}

typedef MapBackgroundData = {
	var path:String;
	var fallbackRelPath:String;
	var ?cropRect:Array<Float>;
	var ?topLeftPx:Array<Int>;
	var ?scale:Array<Float>;
}
