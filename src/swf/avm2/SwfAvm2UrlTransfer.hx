package swf.avm2;

import haxe.io.Bytes;

/** Shared URLLoader/URLStream delivery. The current transport returns a complete response.
 * A new request or close invalidates queued callbacks, including reentrant event delivery. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2UrlTransfer {
	final peer:SwfAvm2UiPeer;
	final input:Null<SwfAvm2ByteArray>;
	var generation = 0;
	var connected = false;
	var activeJob:Null<SwfAvm2Http.AsyncHttpJob> = null;
	var mirror:SwfAvm2UrlTransfer;

	@:avm2Peer("flash.media.AVURLLoader","PK_URL_LOADER")
	public static function avLoader(p:SwfAvm2UiPeer,a:Array<Dynamic>) {
		var stream:SwfAvm2Object = p.owner.runtime.constructNative("flash.media.AVURLStream",[]);
		p.owner.setDynPropBoxed("stream",stream);
		p.transfer.mirror = stream.uiPeer.transfer;
		if (a.length > 0 && a[0] != null) p.startUrlRequest(a[0]);
	}

	@:avm2Peer("flash.media.AVURLStream","PK_URL_LOADER")
	public static function avStream(p:SwfAvm2UiPeer,a:Array<Dynamic>) p.initUrlStream();

	public function new(peer:SwfAvm2UiPeer, stream:Bool) {
		this.peer = peer;
		input = stream ? new SwfAvm2ByteArray(peer.owner.runtime) : null;
		if (stream) peer.urlData = input;
	}

	static function readable(name:String):Bool {
		return switch (name) {
			case "readBoolean", "readByte", "readBytes", "readDouble", "readFloat", "readInt", "readMultiByte", "readObject",
				"readShort", "readUTF", "readUTFBytes", "readUnsignedByte", "readUnsignedShort", "readUnsignedInt": true;
			default: false;
		}
	}

	public function has(name:String):Bool {
		if (name == "load" || name == "close") return true;
		if (input == null) return name == "data" || name == "dataFormat" || name == "bytesLoaded" || name == "bytesTotal";
		return name == "connected" || name == "bytesAvailable" || name == "endian" || name == "objectEncoding"
			|| name == "stop" || readable(name);
	}

	public function get(name:String):Dynamic {
		if (input != null) return switch (name) {
			case "connected": connected;
			case "bytesAvailable", "endian", "objectEncoding": input.getProperty(peer.owner.runtime, name);
			default: null;
		}
		return switch (name) {
			case "data": peer.urlData;
			case "dataFormat": peer.urlDataFormat;
			case "bytesLoaded": peer.loaderBytesLoaded;
			case "bytesTotal": peer.loaderBytesTotal;
			default: null;
		}
	}

	public function set(name:String, value:Dynamic):Bool {
		if (input != null) {
			if (name != "endian" && name != "objectEncoding") return false;
			if (name == "endian" && value != "littleEndian" && value != "bigEndian")
				peer.owner.runtime.throwAvmError("ArgumentError", "Invalid endian", 2008);
			return input.setProperty(name, value);
		}
		if (name == "dataFormat") peer.urlDataFormat = value == null ? "text" : SwfAvm2Builtins.toString(value);
		else if (name == "data") peer.urlData = value;
		else return false;
		return true;
	}

	public function method(name:String):Null<SwfAvm2Function> {
		var rt = peer.owner.runtime;
		if (input != null && readable(name))
			return cast input.getProperty(rt, name);
		if (name == "load") return new SwfAvm2Function(rt, peer.owner, null, args -> {
			peer.startUrlRequest(args != null && args.length > 0 ? args[0] : null);
			return null;
		});
		if (name == "close" || (input != null && name == "stop"))
			return new SwfAvm2Function(rt, peer.owner, null, _ -> { cancel(); return null; });
		return null;
	}

	public function cancel():Void {
		generation++;
		connected = false;
		cancelActive();
	}

	function cancelActive():Void {
		if (activeJob != null) SwfAvm2Http.cancel(activeJob);
		activeJob = null;
	}

	public function load(url:String, ?req:SwfAvm2Record):Void {
		if (peer.ctx == null) return;
		cancelActive();
		var id = ++generation;
		peer.loaderBytesLoaded = peer.loaderBytesTotal = 0;
		if (mirror != null) mirror.input.clear();
		if (input != null) {
			input.clear();
			connected = false;
		}
		function error(message:String):Void {
			if (generation != id) return;
			activeJob = null;
			peer.enqueuePeerAsync(() -> {
				if (generation != id) return;
				connected = false;
				var ev = SwfAvm2UiPeer.makeEventRecord("ioError", false, false,
					["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				ev.values.set("text", message);
				peer.dispatchEventObject(ev);
			});
		}
		function complete(bytes:Bytes):Void {
			if (id != generation) return;
			activeJob = null;
			if (bytes == null) return error("HTTP request returned no data");
			if ((input != null || mirror != null || peer.urlDataFormat == "binary") && bytes.length > SwfAvm2ByteArray.MAX_BYTEARRAY_LEN)
				return error("Binary response exceeds ByteArray limit");
			var rt = peer.owner.runtime;
			if (input == null) {
				peer.urlData = switch (peer.urlDataFormat) {
					case "binary": SwfAvm2ByteArray.fromBytes(rt, bytes);
					case "variables": rt.constructNative("flash.net.URLVariables", [bytes.getString(0, bytes.length)]);
					default: bytes.getString(0, bytes.length);
				};
			}
			peer.loaderBytesLoaded = peer.loaderBytesTotal = bytes.length;
			peer.enqueuePeerAsync(() -> {
				if (generation != id) return;
				if (input != null) {
					connected = true;
					peer.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("open", false, false));
					if (generation != id) return;
					input.ensureCapacity(bytes.length);
					input.data.blit(0, bytes, 0, bytes.length);
					input.byteLength = bytes.length;
				}
				if (mirror != null && !mirror.peer.owner.disposed) {
					mirror.input.ensureCapacity(bytes.length);
					mirror.input.data.blit(0,bytes,0,bytes.length);
					mirror.input.byteLength = bytes.length;
				}
				var ev = SwfAvm2UiPeer.makeEventRecord("progress", false, false, ["ProgressEvent", "flash.events.ProgressEvent"]);
				ev.values.set("bytesLoaded", bytes.length);
				ev.values.set("bytesTotal", bytes.length);
				peer.dispatchEventObject(ev);
				if (generation != id) return;
				connected = false;
				peer.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("complete", false, false));
			});
		}
		var bytes = SwfAvm2Http.post(req) ? null : peer.ctx.loadResourceBytes(url);
		if (bytes != null) complete(bytes);
		else if (StringTools.startsWith(url, "http://") || StringTools.startsWith(url, "https://"))
			activeJob = SwfAvm2Http.fetchAsync(peer.owner.runtime, url, req, complete, error, peer.owner);
		else error('Resource not found: $url');
	}
}
