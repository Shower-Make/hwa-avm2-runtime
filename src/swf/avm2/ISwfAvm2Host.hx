package swf.avm2;

import swf.SwfMovieClipInstance;

/** Game-agnostic host extension hooks exposed to the sandboxed AVM2 virtual machine. */
interface ISwfAvm2Host {
	var library(default, null):SwfMovieClipInstance;
	function onHostAttached(runtime:SwfAvm2Runtime):Void;
	function onClipPeerCreated(clip:SwfMovieClipInstance, peer:SwfAvm2Object):Void;
	function isDeferredClipMethod(name:String):Bool;
	function isDynamicLibraryFallbackBlocked(name:String):Bool;
	function isWatchedSlotProperty(name:String):Bool;
	function isHostType(typeName:String):Bool;
	function matchesHostType(value:Dynamic, typeName:String):Bool;
	function resolveHostDefinition(typeName:String, allowFallbackStub:Bool):Dynamic;
	function constructHostType(typeName:String, args:Array<Dynamic>):Dynamic;
	function resolveLibraryMethod(object:SwfAvm2Object, name:String):Null<Array<Dynamic>->Dynamic>;
	function callback(object:SwfAvm2Object, name:String):Null<Array<Dynamic>->Dynamic>;
	function controllerCallback(controller:SwfAvm2Record, name:String):Null<Array<Dynamic>->Dynamic>;
	function controllerPropertyGet(controller:SwfAvm2Record, name:String):{handled:Bool, value:Dynamic};
	function controllerPropertySet(controller:SwfAvm2Record, name:String, value:Dynamic):Bool;
	function propertySet(object:SwfAvm2Object, name:String, value:Dynamic):Void;
}

/** Opt in only when propertySet has no effects for unwatched, non-library writes. */
interface ISwfFilteredPropertyHost extends ISwfAvm2Host {}
