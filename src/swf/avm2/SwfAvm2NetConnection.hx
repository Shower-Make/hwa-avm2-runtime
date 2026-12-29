package swf.avm2;

import swf.avm2.SwfAvm2ByteArray as Buffer;
import swf.avm2.SwfAvm2Builtins as AS;

@:avm2Aliases("flash.net","ObjectEncoding")
@:avm2String("flash.events.NetStatusEvent.NET_STATUS","netStatus")
@:avm2String("flash.events.SyncEvent.SYNC","sync")
class SwfAvm2NetConnection {
	public final owner:SwfAvm2Object;
	final rt:SwfAvm2Runtime;
	final pending:Map<Int,SwfAvm2Record> = [];
	final remoting = new SwfAvm2Remoting();
	public final shared:Map<String,SwfAvm2RemoteShared> = [];
	public var rtmp(default,null):SwfAvm2Rtmp;
	public var uri(default,null):String;
	public var connected(default,null) = false;
	var generation = 0;
	var transaction = 0;

	@:avm2Getter("flash.net.ObjectEncoding.AMF0")
	public static function zero(rt:SwfAvm2Runtime):Int return 0;

	@:avm2Getter("flash.net.ObjectEncoding.AMF3")
	@:avm2Getter("flash.net.ObjectEncoding.DEFAULT")
	@:avm2Getter("flash.net.NetConnection.defaultObjectEncoding")
	public static function three(rt:SwfAvm2Runtime):Int return 3;

	@:avm2Event("NetStatusEvent")
	public static function netEvent(m:Map<String,Dynamic>,a:Array<Dynamic>) m.set("info",a[3]);

	@:avm2Event("SyncEvent")
	public static function syncEvent(m:Map<String,Dynamic>,a:Array<Dynamic>) m.set("changeList",a[3]);

	@:avm2Factory("flash.net.Responder")
	public static function responder(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var result = new SwfAvm2Record().tagTypes(["Responder","flash.net.Responder"]);
		result.values.set("result",a[0]);
		result.values.set("status",a[1]);
		return result;
	}

	@:avm2Peer("flash.net.NetConnection","PK_DISPATCHER")
	public static function create(p:SwfAvm2UiPeer,a:Array<Dynamic>) new SwfAvm2NetConnection(p.owner);

	function new(obj:SwfAvm2Object) {
		owner = obj;
		rt = obj.runtime;
		obj.setDynPropBoxed("client",obj);
		obj.setDynPropBoxed("connected",false);
		obj.setDynPropBoxed("uri",null);
		obj.setDynPropBoxed("objectEncoding",3);
		obj.setDynPropBoxed("connect",new SwfAvm2Function(rt,obj,null,connect));
		obj.setDynPropBoxed("call",new SwfAvm2Function(rt,obj,null,call));
		obj.setDynPropBoxed("addHeader",new SwfAvm2Function(rt,obj,null,a -> {
			remoting.header(rt,AS.toString(a[0]),AS.truthy(a[1]),a[2]);
			return null;
		}));
		obj.setDynPropBoxed("close",new SwfAvm2Function(rt,obj,null,_ -> {
			if (rt.network.connections.exists(owner)) disconnect("Closed");
			return null;
		}));
	}

	public function trace(enqueue:Dynamic->Void) {
		enqueue(owner);
		for (r in pending) enqueue(r);
		for (r in shared) enqueue(r);
	}

	public static function info(code:String,error:Bool):SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.values.set("code",code);
		r.values.set("level",error ? "error" : "status");
		return r;
	}

	function status(code:String,error:Bool = false) {
		if (owner.disposed || !owner.uiPeer.hasDirectListeners("netStatus")) return;
		owner.uiPeer.dispatchEventObject(rt.constructNative("flash.events.NetStatusEvent",["netStatus",false,false,info(code,error)]));
	}

	function disconnect(reason:String) {
		generation++;
		rt.network.connections.remove(owner);
		if (rtmp != null) rtmp.close();
		rtmp = null;
		pending.clear();
		for (r in shared) r.detach();
		shared.clear();
		connected = false;
		owner.setDynPropBoxed("connected",false);
		status("NetConnection.Connect."+reason,reason != "Closed");
	}

	function success() {
		connected = true;
		owner.setDynPropBoxed("connected",true);
		status("NetConnection.Connect.Success");
	}

	function connect(a:Array<Dynamic>):Dynamic {
		if (rt.uiContext == null) rt.throwAvmError("Error","NetConnection requires an event loop",2015);
		var url = a[0] == null ? null : AS.toString(a[0]);
		var re = ~/^rtmp:\/\/([a-zA-Z0-9._-]+)(?::([0-9]{1,5}))?\/([^\r\n#]+)$/i;
		var tcp = url != null && re.match(url);
		if (url != null && !tcp && !~/^https?:\/\/[a-zA-Z0-9._-]+(:[0-9]+)?(\/[^\r\n]*)?$/i.match(url))
			rt.throwAvmError("ArgumentError","Unsupported NetConnection URL",2004);
		var host = tcp ? re.matched(1) : null;
		var port = tcp && re.matched(2) != null ? Std.parseInt(re.matched(2)) : 1935;
		if (port == 0 || port > 65535) rt.throwAvmError("ArgumentError","Invalid port",2004);
		var command:Buffer = null;
		if (tcp) {
			var props = new SwfAvm2Record();
			props.values.set("app",re.matched(3));
			props.values.set("tcUrl",url);
			props.values.set("flashVer","WIN 32,0,0,0");
			props.values.set("objectEncoding",0);
			command = encode("connect",1,props,a.slice(1));
		}
		if (rt.network.connections.exists(owner)) disconnect("Closed");
		var token = ++generation;
		uri = url;
		transaction = tcp ? 1 : 0;
		owner.setDynPropBoxed("uri",uri);
		rt.network.connections.set(owner,this);
		if (!tcp) {
			rt.uiContext.enqueueAsync(() -> {
				if (generation == token) success();
			},owner);
		} else {
			rtmp = new SwfAvm2Rtmp(rt,() -> rtmp.send(20,command),(kind,body) -> {
				rt.uiContext.enqueueAsync(() -> {
					if (token == generation) receive(kind,body);
				},owner);
			},() -> disconnect(connected ? "Closed" : "Failed"));
			rtmp.connect(host,port);
		}
		return null;
	}

	function encode(method:String,id:Int,command:Dynamic,args:Array<Dynamic>):Buffer {
		var b = new Buffer(rt), amf = new SwfAvm2Amf0(b);
		amf.write(method);
		amf.write(id);
		amf.write(command);
		for (v in args) amf.write(v);
		if (b.byteLength > 4194304) rt.throwAvmError("RangeError","RTMP command too large",2006);
		return b;
	}

	function call(a:Array<Dynamic>):Dynamic {
		if (!rt.network.connections.exists(owner) || uri == null || (rtmp != null && !connected))
			rt.throwAvmError("ArgumentError","No active remote connection",2126);
		var handler = Std.downcast(a[1],SwfAvm2Record);
		if (a[1] != null && (handler == null || !handler.matchesTaggedType("Responder")))
			rt.throwAvmError("TypeError","Expected a Responder",1034);
		var id = ++transaction, key = AS.toString(a[0]), args = a.slice(2), token = generation;
		if (rtmp != null) rtmp.send(20,encode(key,id,null,args));
		else {
			var packet = remoting.encode(rt,key,id,args,AS.toInt32(owner.get("objectEncoding")) == 0 ? 0 : 3);
			rt.uiContext.enqueueAsync(() -> {
				if (generation != token) return;
				var req = new SwfAvm2Record();
				req.values.set("method","POST");
				req.values.set("contentType","application/x-amf");
				req.values.set("data",packet);
				function failed() respond(id,false,info("NetConnection.Call.Failed",true));
				SwfAvm2Http.fetch(uri,req,bytes -> {
					var result;
					try result = SwfAvm2Remoting.decode(bytes,id) catch (_:Dynamic) return failed();
					respond(id,result.ok,result.value);
				},_ -> failed());
			},owner);
		}
		if (handler != null) pending.set(id,handler);
		return null;
	}

	function respond(id:Int,ok:Bool,value:Dynamic) {
		var r = pending.get(id);
		pending.remove(id);
		var fn = r == null ? null : Std.downcast(r.values.get(ok ? "result" : "status"),SwfAvm2Function);
		if (fn != null) fn.call([value]);
		else if (!ok) status("NetConnection.Call.Failed",true);
	}

	function receive(kind:Int,b:Buffer) {
		var method:String, id:Int, result:Dynamic;
		try {
			if (kind == 19) {
				var so = shared.get(b.readUTF());
				if (so != null) so.receive(b);
				return;
			}
			var amf = new SwfAvm2Amf0(b);
			method = AS.toString(amf.read());
			if (method != "_result" && method != "_error") return;
			id = AS.toInt32(amf.read());
			amf.read();
			result = amf.read();
		} catch (_:Dynamic) return disconnect("Failed");
		if (!connected && id == 1) {
			var rec = Std.downcast(result,SwfAvm2Record);
			if (method == "_result" && rec != null && rec.values.get("code") == "NetConnection.Connect.Success") success();
			else disconnect("Rejected");
		} else if (pending.exists(id)) respond(id,method == "_result",result);
	}
}
