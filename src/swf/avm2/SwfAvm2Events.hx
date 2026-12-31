package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

private typedef Payload = (Map<String, Dynamic>, Array<Dynamic>)->Void;

/** An event factory knows the payload layout before the event is constructed. */
@:access(swf.avm2.SwfAvm2Runtime)
@:avm2Event("Event")
@:avm2Event("TimerEvent")
@:avm2Event("FocusEvent")
@:avm2Event("UncaughtErrorEvent")
@:avm2Event("UncaughtErrorEvents")
class SwfAvm2Events {
	public static function create(rt:SwfAvm2Runtime, args:Array<Dynamic>, tags:Null<Array<String>>, ?payload:Payload):SwfAvm2Record {
		var event = SwfAvm2UiPeer.makeEventRecord(
			args.length > 0 && args[0] != null ? AS.toString(args[0]) : "",
			args.length > 1 && AS.truthy(args[1]), args.length > 2 && AS.truthy(args[2]), tags);
		// Populate the map before enabling lazy event method installation.
		if (payload != null) payload(event.values, args);
		event.evRuntime = rt;
		return rt.attachEventRecordMethods(event);
	}

	@:avm2Event("TextEvent")
	public static function text(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("text", args.length > 3 && args[3] != null ? AS.toString(args[3]) : "");
	}

	@:avm2Event("DataEvent", "TextEvent")
	public static function data(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		text(fields, args);
		fields.set("data", fields.get("text"));
	}

	@:avm2Event("InvokeEvent", "Event")
	public static function invoke(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("arguments", args.length > 3 && args[3] != null ? args[3] : []);
		fields.set("currentDirectory", args.length > 4 ? args[4] : null);
		fields.set("reason", args.length > 5 && args[5] != null ? AS.toString(args[5]) : "standardArguments");
	}

	@:avm2Event("ErrorEvent", "TextEvent")
	@:avm2Event("IOErrorEvent", "ErrorEvent")
	@:avm2Event("SecurityErrorEvent", "ErrorEvent")
	public static function error(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		text(fields, args);
		fields.set("errorID", args.length > 4 ? AS.toInt32(args[4]) : 0);
	}

	@:avm2Event("ProgressEvent")
	public static function progress(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("bytesLoaded", args.length > 3 ? AS.toNumber(args[3]) : 0.0);
		fields.set("bytesTotal", args.length > 4 ? AS.toNumber(args[4]) : 0.0);
	}

	@:avm2Event("KeyboardEvent")
	public static function keyboard(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("charCode", args.length > 3 ? AS.toInt32(args[3]) : 0);
		fields.set("keyCode", args.length > 4 ? AS.toInt32(args[4]) : 0);
		fields.set("keyLocation", args.length > 5 ? AS.toInt32(args[5]) : 0);
		fields.set("ctrlKey", args.length > 6 ? AS.truthy(args[6]) : false);
		fields.set("altKey", args.length > 7 ? AS.truthy(args[7]) : false);
		fields.set("shiftKey", args.length > 8 ? AS.truthy(args[8]) : false);
	}

	@:avm2Event("TouchEvent")
	public static function touch(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("touchPointID", args.length > 3 ? AS.toInt32(args[3]) : 0);
		fields.set("isPrimaryTouchPoint", args.length > 4 ? AS.truthy(args[4]) : false);
		fields.set("localX", args.length > 5 ? AS.toNumber(args[5]) : 0.0);
		fields.set("localY", args.length > 6 ? AS.toNumber(args[6]) : 0.0);
		fields.set("sizeX", args.length > 7 ? AS.toNumber(args[7]) : 0.0);
		fields.set("sizeY", args.length > 8 ? AS.toNumber(args[8]) : 0.0);
		fields.set("pressure", args.length > 9 ? AS.toNumber(args[9]) : 1.0);
		fields.set("relatedObject", args.length > 10 ? args[10] : null);
		fields.set("ctrlKey", args.length > 11 ? AS.truthy(args[11]) : false);
		fields.set("altKey", args.length > 12 ? AS.truthy(args[12]) : false);
		fields.set("shiftKey", args.length > 13 ? AS.truthy(args[13]) : false);
	}

	@:avm2Event("MouseEvent")
	public static function mouse(fields:Map<String, Dynamic>, args:Array<Dynamic>):Void {
		fields.set("localX", args.length > 3 ? AS.toNumber(args[3]) : 0.0);
		fields.set("localY", args.length > 4 ? AS.toNumber(args[4]) : 0.0);
		fields.set("relatedObject", args.length > 5 ? args[5] : null);
		fields.set("ctrlKey", args.length > 6 ? AS.truthy(args[6]) : false);
		fields.set("altKey", args.length > 7 ? AS.truthy(args[7]) : false);
		fields.set("shiftKey", args.length > 8 ? AS.truthy(args[8]) : false);
		fields.set("buttonDown", args.length > 9 ? AS.truthy(args[9]) : false);
		fields.set("delta", args.length > 10 ? AS.toInt32(args[10]) : 0);
	}
}
