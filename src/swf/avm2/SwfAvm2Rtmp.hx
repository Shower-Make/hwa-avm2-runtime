package swf.avm2;

import swf.avm2.SwfAvm2ByteArray as Buffer;

private typedef ChunkStream = {
	var length:Int;
	var kind:Int;
	var extended:Bool;
	var body:Buffer;
}

/** Plain RTMP v3, simple handshake, no media streaming. TCP polling belongs to SwfAvm2Network. */
class SwfAvm2Rtmp {
	static inline var LIMIT = 4 * 1024 * 1024;
	final socket:SwfAvm2Record;
	final input:Buffer;
	final streams:Map<Int,ChunkStream> = [];
	final ready:Void->Void;
	final message:(Int,Buffer)->Void;
	final ended:Void->Void;
	var chunk = 128;
	var active = true;
	var handshake = true;
	var buffered = 0;
	var streamCount = 0;
	var received = 0;
	var acknowledged = 0;
	var window = 0;

	public function new(rt:SwfAvm2Runtime,ready:Void->Void,message:(Int,Buffer)->Void,ended:Void->Void) {
		this.ready = ready;
		this.message = message;
		this.ended = ended;
		socket = SwfAvm2Network.createSocketRecord(rt);
		input = socket.values.get("__socketInput");
		function listen(type:String,fn:Void->Void) {
			call("addEventListener",[type,new SwfAvm2Function(rt,null,null,_ -> {
				if (active) {
					try fn() catch (_:Dynamic) if (active) ended();
				}
				return null;
			})]);
		}
		listen("close",ended);
		listen("ioError",ended);
		listen("connect",() -> {
			var b = new Buffer();
			b.writeByte(3);
			b.writeInt(Std.int(haxe.Timer.stamp()*1000));
			b.writeInt(0);
			for (_ in 0...1528) b.writeByte(Std.random(256));
			transmit(b);
		});
		listen("socketData",receive);
	}

	function call(key:String,args:Array<Dynamic>) (cast socket.values.get(key):SwfAvm2Function).call(args);

	public function connect(host:String,port:Int) call("connect",[host,port]);

	public function close() {
		active = false;
		call("close",[]);
		streams.clear();
	}

	function transmit(b:Buffer) {
		call("writeBytes",[b]);
		call("flush",[]);
	}

	public function send(kind:Int,data:Buffer) {
		if (!active || data.byteLength > LIMIT) throw "Invalid RTMP message";
		var b = new Buffer(), id = kind < 8 ? 2 : 3;
		b.writeByte(id);
		b.writeByte(0);
		b.writeShort(0);
		b.writeByte(data.byteLength >> 16);
		b.writeShort(data.byteLength);
		b.writeByte(kind);
		b.writeInt(0);
		var i = 0;
		while (i < data.byteLength) {
			if (i > 0) b.writeByte(192 | id);
			b.writeBytes(data,i,128);
			i += 128;
		}
		transmit(b);
	}

	function receive() {
		if (handshake) {
			if (input.byteLength < 3073) return;
			if (input.readUnsignedByte() != 3) throw "Expected RTMP v3";
			var echo = new Buffer();
			input.readBytes(echo,0,1536);
			input.position += 1536;
			transmit(echo);
			handshake = false;
			ready();
		}
		while (active && input.position < input.byteLength) {
			var start = input.position;
			if (!nextChunk()) {
				input.position = start;
				break;
			}
			received += input.position-start;
		}
		if (active && window > 0 && received-acknowledged >= window) {
			acknowledged = received;
			var ack = new Buffer();
			ack.writeInt(received);
			send(3,ack);
		}
	}

	// Commit a new chunk only once the entire header and payload have arrived.
	function nextChunk():Bool {
		var b = input, first = b.readUnsignedByte(), fmt = first >> 6, id = first & 63;
		if (id < 2) {
			if (b.byteLength-b.position < id+1) return false;
			id = 64+b.readUnsignedByte()+(id == 1 ? b.readUnsignedByte()*256 : 0);
		}
		var s = streams.get(id);
		if (fmt != 0 && s == null) throw "Missing RTMP chunk header";
		if (fmt != 3 && s != null && s.body != null) throw "Incomplete RTMP message";
		var size = switch fmt { case 0: 11; case 1: 7; case 2: 3; default: 0; };
		if (b.byteLength-b.position < size) return false;
		var extended = fmt == 3 ? s.extended : ((b.readUnsignedByte()<<16) | b.readUnsignedShort()) == 0xffffff;
		var length = fmt >= 2 ? s.length : (b.readUnsignedByte()<<16) | b.readUnsignedShort();
		var kind = fmt >= 2 ? s.kind : b.readUnsignedByte();
		if (fmt == 0) b.position += 4;
		if (extended) {
			if (b.byteLength-b.position < 4) return false;
			b.position += 4;
		}
		if (length > LIMIT) throw "RTMP message too large";
		var offset = s == null || s.body == null ? 0 : s.body.byteLength;
		var n = Std.int(Math.min(chunk,length-offset));
		if (b.byteLength-b.position < n) return false;
		if (s == null) {
			if (++streamCount > 64) throw "Too many RTMP chunk streams";
			s = {length:0,kind:0,extended:false,body:null};
			streams.set(id,s);
		}
		s.length = length;
		s.kind = kind;
		s.extended = extended;
		if (s.body == null) s.body = new Buffer();
		buffered += n;
		if (buffered > LIMIT) throw "Too much buffered RTMP data";
		if (n > 0) b.readBytes(s.body,offset,n);
		if (s.body.byteLength == length) {
			var body = s.body;
			s.body = null;
			buffered -= length;
			switch kind {
				case 1:
					chunk = body.readInt();
					if (chunk <= 0 || chunk > LIMIT) throw "Invalid RTMP chunk size";
				case 4:
					if (body.readUnsignedShort() == 6) {
						var reply = new Buffer();
						reply.writeShort(7);
						reply.writeInt(body.readInt());
						send(4,reply);
					}
				case 5: window = body.readInt();
				case 19,20: message(kind,body);
				default:
			}
		}
		return true;
	}
}
