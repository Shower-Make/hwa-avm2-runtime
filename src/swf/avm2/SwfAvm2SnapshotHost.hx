package swf.avm2;

/** A live association. The VM stores only the owner ID and the two strings. */
typedef SwfAvm2ResourceBinding = {
	final owner:SwfAvm2Object;
	final kind:String;
	final key:String;
};

/** Hosts reconcile the complete list after VM restore, including an empty list. */
typedef SwfAvm2SnapshotHost = {
	function captureResources():Array<SwfAvm2ResourceBinding>;
	function restoreResources(bindings:Array<SwfAvm2ResourceBinding>):Void;
};

typedef Avm2ResourceIdentity = {
	final ownerId:Int;
	final kind:String;
	final key:String;
};

typedef Avm2ResourceSnapshot = {
	final version:Int;
	final entries:Array<Avm2ResourceIdentity>;
};
