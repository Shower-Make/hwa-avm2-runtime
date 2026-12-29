package swf.avm2;

import swf.avm2.SwfAvm2ByteArray as Buffer;
import swf.avm2.SwfAvm2Builtins as AS;

/** A server-owned RTMP shared object. It never opens a local save or writes to disk. */
class SwfAvm2RemoteShared extends SwfAvm2Record {
	final rt:SwfAvm2Runtime;
	final name:String;
	final path:String;
	final persistent:Bool;
	final secure:Bool;
	final data = new SwfAvm2Record();
	final listeners:Map<String,Array<SwfAvm2Function>> = [];
	var version = 0;
	var connection:SwfAvm2NetConnection;

	@:avm2Static("flash.net.SharedObject.getRemote")
	public static function remote(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var name = a[0] == null ? "" : AS.toString(a[0]);
		if (name == "" || ~/[\x00-\x20~%&\\;:"',<>?#]/.match(name))
			rt.throwAvmError("ArgumentError","Invalid shared object name",2004);
		return new SwfAvm2RemoteShared(rt,name,a[1] == null ? null : AS.toString(a[1]),AS.truthy(a[2]),AS.truthy(a[3]));
	}

	function new(runtime:SwfAvm2Runtime,key:String,address:String,persist:Bool,encrypted:Bool) {
		super();
		rt = runtime;
		name = key;
		path = address;
		persistent = persist;
		secure = encrypted;
		tagTypes(["SharedObject","flash.net.SharedObject","EventDispatcher","flash.events.EventDispatcher",
			"IEventDispatcher","flash.events.IEventDispatcher"]);
		values.set("data",data);
		values.set("client",this);
		values.set("size",0);
		function bind(k:String,f:Array<Dynamic>->Dynamic) values.set(k,new SwfAvm2Function(rt,null,null,f));
		bind("connect",connect);
		bind("send",send);
		bind("close",_ -> {
			if (connection != null) {
				publish(2);
				connection.shared.remove(name);
				detach();
			}
			return null;
		});
		bind("flush",_ -> {
			rt.throwAvmError("Error","Remote data is stored by the server",2015);
			return null;
		});
		bind("setProperty",a -> update(a,false));
		bind("setDirty",a -> update(a,true));
		bind("clear",_ -> {
			for (key in [for (k in data.values.keys()) k]) update([key,null],false);
			return null;
		});
		bind("addEventListener",a -> {
			var type = AS.toString(a[0]), fn = Std.downcast(a[1],SwfAvm2Function);
			if (fn != null && !AS.truthy(a[2])) {
				if (!listeners.exists(type)) listeners.set(type,[]);
				var group = listeners.get(type);
				if (!Lambda.exists(group,f -> f.equals(fn))) group.push(fn);
			}
			return null;
		});
		bind("removeEventListener",a -> {
			var group = listeners.get(AS.toString(a[0])), fn = Std.downcast(a[1],SwfAvm2Function);
			if (group != null && fn != null && !AS.truthy(a[2])) for (f in group) if (f.equals(fn)) {
				group.remove(f);
				break;
			}
			return null;
		});
		for (key in ["hasEventListener","willTrigger"]) bind(key,a -> {
			var group = listeners.get(AS.toString(a[0]));
			return group != null && group.length != 0;
		});
		bind("dispatchEvent",a -> dispatch(cast a[0]));
	}

	override public function traceContents(enqueue:Dynamic->Void) {
		for (group in listeners) for (fn in group) enqueue(fn);
		if (connection != null) enqueue(connection.owner);
	}

	function dispatch(event:SwfAvm2Record):Bool {
		var group = listeners.get(event.evType);
		if (group != null) {
			event.evTarget = event.evCurrentTarget = this;
			for (fn in group.copy()) {
				fn.call([event]);
				if (event.evStopImm) break;
			}
		}
		return !event.evDefaultPrev;
	}

	function connect(a:Array<Dynamic>):Dynamic {
		var obj = Std.downcast(a[0],SwfAvm2Object);
		var nc = obj == null ? null : rt.network.connections.get(obj);
		if (secure || nc == null || !nc.connected || nc.rtmp == null || connection != null ||
			nc.shared.exists(name) || (path != null && path != "" && path != nc.uri)) return false;
		connection = nc;
		version = 0;
		nc.shared.set(name,this);
		publish(1);
		return true;
	}

	public function detach() {
		connection = null;
		data.values.clear();
	}

	function publish(kind:Int,?payload:Buffer) {
		if (connection == null) rt.throwAvmError("Error","SharedObject is not connected",2126);
		var b = new Buffer(rt);
		b.writeUTF(name);
		b.writeInt(version);
		b.writeInt(persistent ? 2 : 0);
		b.writeInt(0);
		b.writeByte(kind);
		b.writeInt(payload == null ? 0 : payload.byteLength);
		if (payload != null) b.writeBytes(payload);
		if (b.byteLength > 4194304) rt.throwAvmError("RangeError","SharedObject message too large",2006);
		connection.rtmp.send(19,b);
	}

	function send(a:Array<Dynamic>):Dynamic {
		if (a[0] == null || !Std.isOfType(a[0],String)) rt.throwAvmError("ArgumentError","Expected a method name",2004);
		var payload = new Buffer(rt), amf = new SwfAvm2Amf0(payload);
		for (v in a) amf.write(v);
		publish(6,payload);
		return null;
	}

	function update(a:Array<Dynamic>,dirty:Bool):Dynamic {
		var key = AS.toString(a[0]);
		if (key == "" || key == SwfAvm2Record.TYPES_TAG) rt.throwAvmError("ArgumentError","Invalid shared key",2004);
		var payload = new Buffer(rt), value = dirty ? data.values.get(key) : a[1];
		payload.writeUTF(key);
		if (value == null) {
			publish(10,payload);
			data.values.remove(key);
		} else {
			new SwfAvm2Amf0(payload).write(value);
			publish(3,payload);
			data.values.set(key,value);
		}
		return null;
	}

	// Only public ActionScript methods or explicit ActionScript function values can receive network messages.
	function invoke(method:String,args:Array<Dynamic>) {
		var client = values.get("client"), rec = Std.downcast(client,SwfAvm2Record), obj = Std.downcast(client,SwfAvm2Object);
		var value:Dynamic = null;
		if (rec != null) value = rec.values.get(method);
		else if (obj != null && !obj.disposed) {
			var trait = obj.classInfo == null ? null : obj.classInfo.methods.get(method);
			if (trait != null && trait.isPublic == true) value = @:privateAccess obj.boundMethodFor(trait);
			else value = obj.getDynProp(method);
		}
		var fn = Std.downcast(value,SwfAvm2Function);
		if (fn != null && fn.methodIndex != null) fn.callWithAnyReceiver(client,args);
	}

	public function receive(b:Buffer) {
		version = b.readInt();
		b.readInt();
		b.readInt();
		var changes:Array<Dynamic> = [], nc = connection;
		function change(code:String,?key:String) {
			var entry = new SwfAvm2Record();
			entry.values.set("code",code);
			entry.values.set("name",key);
			entry.values.set("oldValue",key == null ? null : data.values.get(key));
			changes.push(entry);
		}
		var initial = false;
		while (b.position < b.byteLength && connection == nc) {
			var kind = b.readUnsignedByte(), size = b.readInt();
			if (size < 0 || size > b.byteLength-b.position) throw "Invalid shared object event length";
			var body = new Buffer();
			if (size > 0) b.readBytes(body,0,size);
			var amf = new SwfAvm2Amf0(body);
			switch kind {
				case 4,5,9:
					while (body.position < size) {
						var key = body.readUTF();
						if (key == SwfAvm2Record.TYPES_TAG) throw "Invalid shared object key";
						change(kind == 4 ? "change" : kind == 5 ? "success" : "delete",key);
						if (kind == 4) data.values.set(key,amf.read());
						if (kind == 9) data.values.remove(key);
					}
				case 6:
					var method = AS.toString(amf.read()), args = [];
					while (body.position < size) args.push(amf.read());
					invoke(method,args);
				case 7:
					var code = body.readUTF(), level = body.readUTF();
					dispatch(rt.constructNative("flash.events.NetStatusEvent",["netStatus",false,false,SwfAvm2NetConnection.info(code,level == "error")]));
				case 8:
					change("clear");
					data.values.clear();
				case 11: initial = true;
				default: throw "Unsupported shared object event";
			}
			if (body.position != size) throw "Unexpected shared object payload";
		}
		if (connection == nc && (initial || changes.length > 0))
			dispatch(rt.constructNative("flash.events.SyncEvent",["sync",false,false,changes]));
	}
}
