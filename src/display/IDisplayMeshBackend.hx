package display;

typedef MeshVertex = {x:Float, y:Float, u:Float, v:Float};

typedef MeshBatch = {
	var vertices:Array<MeshVertex>;
	var color:Int;
	var alpha:Float;
	var tile:Null<IDisplayTile>;
	var repeat:Bool;
	@:optional var smooth:Bool;
}

/** Optional renderer for triangle lists. Callers can rasterize to an image when absent. */
interface IDisplayMeshBackend {
	function createMesh(batches:Array<MeshBatch>):IDisplayNode;
}
