package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** In-process LocalConnection. Capture origins at construction, never from writable AS3 fields. */
@:avm2String("flash.events.StatusEvent.STATUS","status")
class SwfAvm2LocalConnection {
	public final owner:SwfAvm2Object;
	final rt:SwfAvm2Runtime;
	final domain:String;
	final secure:Bool;
	final allowed:Map<String,Bool> = [];
	var key:Null<String>;

	@:avm2Event("StatusEvent")
	public static function status(fields:Map<String,Dynamic>,a:Array<Dynamic>) {
		fields.set("code",a.length > 3 ? AS.toString(a[3]) : "");
		fields.set("level",a.length > 4 ? AS.toString(a[4]) : "");
	}

	@:avm2Getter("flash.net.LocalConnection.isSupported")
	public static function supported(rt:SwfAvm2Runtime):Bool return rt.uiContext != null;

	@:avm2Peer("flash.net.LocalConnection","PK_DISPATCHER")
	public static function create(p:SwfAvm2UiPeer,a:Array<Dynamic>) {
		new SwfAvm2LocalConnection(p.owner);
	}

	function new(obj:SwfAvm2Object) {
		owner = obj;
		rt = obj.runtime;
		domain = rt.network.localDomain.toLowerCase();
		secure = rt.network.localSecure;
		obj.setDynPropBoxed("client",obj);
		obj.setDynPropBoxed("domain",domain);
		obj.setDynPropBoxed("connect",new SwfAvm2Function(rt,obj,null,connect));
		obj.setDynPropBoxed("close",new SwfAvm2Function(rt,obj,null,close));
		obj.setDynPropBoxed("send",new SwfAvm2Function(rt,obj,null,send));
		obj.setDynPropBoxed("allowDomain",new SwfAvm2Function(rt,obj,null,a -> allow(a,false)));
		obj.setDynPropBoxed("allowInsecureDomain",new SwfAvm2Function(rt,obj,null,a -> allow(a,true)));
	}

	function allow(a:Array<Dynamic>,insecure:Bool):Dynamic {
		for (v in a) {
			if (!Std.isOfType(v,String)) rt.throwAvmError("TypeError","Expected a domain name",1034);
			var name = AS.toString(v).toLowerCase();
			if (!allowed.exists(name) || insecure) allowed.set(name,insecure);
		}
		return null;
	}

	function accepts(sender:SwfAvm2LocalConnection):Bool {
		if (secure && !sender.secure) return allowed.get(sender.domain) == true || allowed.get("*") == true;
		return domain == sender.domain || allowed.exists(sender.domain) || allowed.exists("*");
	}

	function address(name:String):String
		return StringTools.startsWith(name,"_") || name.indexOf(":") >= 0 ? name : domain + ":" + name;

	function connect(a:Array<Dynamic>):Dynamic {
		var name = a[0] == null ? "" : AS.toString(a[0]);
		if (name == "" || name.indexOf(":") >= 0) rt.throwAvmError("ArgumentError","Invalid connection name",2004);
		var channel = address(name), previous = rt.network.localChannels.get(channel);
		if (key != null || (previous != null && !previous.owner.disposed))
			rt.throwAvmError("ArgumentError","LocalConnection name already in use",2082);
		key = channel;
		rt.network.localChannels.set(key,this);
		return null;
	}

	function close(a:Array<Dynamic>):Dynamic {
		if (key == null) rt.throwAvmError("ArgumentError","LocalConnection is not connected",2083);
		if (rt.network.localChannels.get(key) == this) rt.network.localChannels.remove(key);
		key = null;
		return null;
	}

	function send(a:Array<Dynamic>):Dynamic {
		var name = a[0] == null ? "" : AS.toString(a[0]), method = a[1] == null ? "" : AS.toString(a[1]);
		if (name == "" || method == "" || ["send","connect","close","allowDomain","allowInsecureDomain",
			"client","domain","isPerUser","constructor","prototype","__proto__"].contains(method))
			rt.throwAvmError("ArgumentError","Invalid LocalConnection target",2004);
		if (rt.uiContext == null) rt.throwAvmError("Error","LocalConnection requires an event loop",2015);
		var wire = new SwfAvm2ByteArray(rt);
		SwfAvm2Amf.writeObject(wire,a.slice(2));
		if (wire.byteLength > 40960) rt.throwAvmError("ArgumentError","LocalConnection message exceeds 40 KiB",2084);
		wire.position = 0;
		var channel = address(name), target = rt.network.localChannels.get(channel);
		rt.uiContext.enqueueAsync(() -> {
			if (owner.disposed) return;
			var success = false;
			if (target != null && !target.owner.disposed && rt.network.localChannels.get(channel) == target && target.accepts(this)) {
				var client = target.owner.get("client");
				if (Std.isOfType(client,SwfAvm2Object) || Std.isOfType(client,SwfAvm2Record)) {
					var fn = Std.downcast(@:privateAccess rt.getProperty(client,method),SwfAvm2Function);
					if (fn != null) {
						fn.call(cast SwfAvm2Amf.readObject(wire));
						success = true;
					}
				}
			}
			if (!owner.disposed && owner.uiPeer.hasDirectListeners("status"))
				owner.uiPeer.dispatchEventObject(rt.constructNative("flash.events.StatusEvent",
					["status",false,false,"",success ? "status" : "error"]));
		},owner,target == null ? null : target.owner);
		return null;
	}
}
