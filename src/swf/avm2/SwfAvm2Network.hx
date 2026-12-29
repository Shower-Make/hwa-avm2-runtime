package swf.avm2;

import haxe.io.Bytes;
import haxe.io.Error;
import haxe.io.Eof;

#if sys
import sys.net.Host;
import sys.net.Socket;
#end

private typedef SocketWatch = {
	final listeners:Map<String, Array<SwfAvm2Function>>;
	final step:Void->Void;
	final close:Void->Void;
}

/**
 * Network boundary for AVM2 native records.
 *
 * The runtime keeps AVM2 dispatch and object allocation in SwfAvm2Runtime. This
 * class owns the mutable TCP state so the large runtime does not also have to
 * own socket buffers, listener lists and host I/O policy.
 */
class SwfAvm2Network {
	final sockets:Array<SocketWatch> = [];
	var pumping = false;
	public final connections:Map<SwfAvm2Object,SwfAvm2NetConnection> = [];
	public final localChannels:Map<String,SwfAvm2LocalConnection> = [];
	public final streams:Array<SwfAvm2Object> = [];
	public final allowedDomains:Array<String> = [];
	public final allowedInsecureDomains:Array<String> = [];
	public final policyFiles:Array<String> = [];
	public var imeComposition:String = "";
	public var primordialWorker:Null<SwfAvm2Object> = null;
	public final workers:Array<SwfAvm2Object> = [];
	public var workerDomain:Null<SwfAvm2Record> = null;
	public final httpJobs:Array<SwfAvm2Http.AsyncHttpJob> = [];
	/** The host can assign an origin before constructing connections for a document. */
	public var localDomain = "localhost";
	public var localSecure = false;

	public function new() {}

	/** Pump once per host event pass. A callback may close or reconnect its socket. */
	public function pump(runtime:SwfAvm2Runtime):Void {
		if (pumping || (sockets.length == 0 && httpJobs.length == 0)) return;
		pumping = true;
		SwfAvm2Http.pumpJobs(runtime, httpJobs);
		for (watch in sockets.copy()) {
			if (sockets.contains(watch))
				@:privateAccess runtime.runScript("socket", null, 0, watch.step);
		}
		pumping = false;
	}

	public function traceGcRoots(enqueue:Dynamic->Void):Void {
		for (s in streams) enqueue(s);
		if (primordialWorker != null) enqueue(primordialWorker);
		for (w in workers) enqueue(w);
		if (workerDomain != null) enqueue(workerDomain);
		for (j in httpJobs) if (j.owner != null) enqueue(j.owner);
		for (nc in connections) nc.trace(enqueue);
		for (channel in localChannels) enqueue(channel.owner);
		for (watch in sockets)
			for (callbacks in watch.listeners)
				for (fn in callbacks) enqueue(fn);
	}

	public function dispose():Void {
		SwfAvm2Http.disposeJobs(httpJobs);
		streams.resize(0);
		workers.resize(0);
		primordialWorker = null;
		workerDomain = null;
		connections.clear();
		localChannels.clear();
		for (watch in sockets.copy()) watch.close();
	}

	public static function encodeVariables(uv:SwfAvm2Record):String {
		var keys = [for (k in uv.values.keys()) if (k != SwfAvm2Record.TYPES_TAG && k != "decode" && k != "toString") k];
		keys.sort(Reflect.compare);
		return keys.map(k -> StringTools.urlEncode(k) + "=" + StringTools.urlEncode(SwfAvm2Builtins.toString(uv.values.get(k)))).join("&");
	}

	public static function createSocketRecord(runtime:SwfAvm2Runtime, xml:Bool = false):SwfAvm2Record {
		var socket = new SwfAvm2Record();
		var kind = xml ? "XMLSocket" : "Socket";
		socket.values.set("type", kind);
		socket.tagTypes([kind, "flash.net." + kind, "EventDispatcher", "flash.events.EventDispatcher"]);
		var input = new SwfAvm2ByteArray(runtime);
		var output = new SwfAvm2ByteArray(runtime);
		socket.values.set("__socketInput", input);
		socket.values.set("__socketOutput", output);
		socket.values.set("connected", false);
		socket.values.set("bytesPending", 0);
		socket.values.set("timeout", 20000.0);
		socket.values.set("endian", "bigEndian");
		socket.values.set("objectEncoding", 3);

		#if sys
		var tcp:Socket = null;
		var scratch:Bytes = null;
		#end
		var listeners:Map<String, Array<SwfAvm2Function>> = new Map();
		var watch:SocketWatch = null;

		function arg(args:Array<Dynamic>, index:Int, fallback:Dynamic):Dynamic
			return args != null && index >= 0 && index < args.length && args[index] != null ? args[index] : fallback;

		function truthy(v:Dynamic):Bool {
			if (v == null || SwfAvm2Undefined.is(v)) return false;
			if (Std.isOfType(v, Bool)) return cast v;
			if (Std.isOfType(v, Int)) return (cast v:Int) != 0;
			if (Std.isOfType(v, Float)) {
				var n:Float = cast v;
				return n != 0.0 && !Math.isNaN(n);
			}
			return true;
		}

		function dispatch(type:String, ?extra:Map<String, Dynamic>):Void {
			var arr = listeners.get(type);
			if (arr == null || arr.length == 0) return;
			var tags = switch (type) {
				case "socketData": ["ProgressEvent", "flash.events.ProgressEvent"];
				case "data": ["DataEvent", "flash.events.DataEvent", "TextEvent", "flash.events.TextEvent"];
				case "ioError": ["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"];
				default: null;
			};
			var ev = SwfAvm2UiPeer.makeEventRecord(type, false, false, tags);
			ev.evRuntime = runtime;
			ev.evTarget = ev.evCurrentTarget = socket;
			if (extra != null) for (k => v in extra) ev.values.set(k, v);
			for (fn in arr.copy()) {
				fn.call([ev]);
				if (ev.evStopImm) break;
			}
		}

		function syncEndian():Void {
			var little = socket.values.get("endian") == "littleEndian";
			input.littleEndian = little;
			output.littleEndian = little;
			input.objectEncoding = output.objectEncoding = SwfAvm2Builtins.toInt32(socket.values.get("objectEncoding"));
		}

		function setConnected(value:Bool):Void {
			socket.values.set("connected", value);
			socket.values.set("bytesPending", output.byteLength);
		}

		function syncAvailable():Void
			socket.values.set("bytesAvailable", input.byteLength - input.position);

		function fail(message:String, code:Int = 2031):Void {
			if (runtime != null)
				runtime.throwAvmError("IOError", message, code);
			else
				throw message;
		}

		function disconnect():Void {
			if (watch != null) {
				runtime.network.sockets.remove(watch);
				watch = null;
			}
			#if sys
			if (tcp != null) {
				try tcp.close() catch (_:Dynamic) {}
				tcp = null;
			}
			#end
			output.clear();
			setConnected(false);
		}

		function poll():Int {
			#if sys
			if (tcp == null || !truthy(socket.values.get("connected"))) return 0;
			// Limit each pass to one read, so data is delivered before a subsequent EOF.
			if (scratch == null) scratch = Bytes.alloc(8192);
			var n:Int;
			try {
				n = tcp.input.readBytes(scratch, 0, scratch.length);
			} catch (_:Eof) {
				disconnect();
				dispatch("close");
				return 0;
			} catch (e:Dynamic) {
				if (e == Error.Blocked) return 0;
				disconnect();
				dispatch("ioError", ["text" => "Socket read failed: " + Std.string(e)]);
				return 0;
			}
			if (n <= 0) return 0;
			if (input.position > 0) {
				input.byteLength -= input.position;
				if (input.byteLength > 0) input.data.blit(0, input.data, input.position, input.byteLength);
				input.position = 0;
			}
			if (xml) {
				// A message may span several TCP reads, even inside a UTF-8 character.
				var active = tcp;
				var start = 0;
				for (i in 0...n) {
					if (scratch.get(i) != 0) continue;
					input.ensureCapacity(input.byteLength + i - start);
					input.data.blit(input.byteLength, scratch, start, i - start);
					var text = input.data.getString(0, input.byteLength + i - start);
					input.clear();
					start = i + 1;
					dispatch("data", ["data" => text, "text" => text]);
					if (tcp != active) return n;
				}
				if (start < n) {
					input.ensureCapacity(input.byteLength + n - start);
					input.data.blit(input.byteLength, scratch, start, n - start);
					input.byteLength += n - start;
				}
				return n;
			}
			input.ensureCapacity(input.byteLength + n);
			input.data.blit(input.byteLength, scratch, 0, n);
			input.byteLength += n;
			syncAvailable();
			dispatch("socketData", ["bytesLoaded" => n, "bytesTotal" => 0]);
			return n;
			#else
			return 0;
			#end
		}

		function flush():Void {
			if (!truthy(socket.values.get("connected"))) fail("Socket is not connected.");
			#if sys
			if (tcp == null) fail("Socket backend is unavailable.");
			var bytes = output.toExactBytes();
			var sent = 0;
			try {
				while (sent < bytes.length) {
					var n = tcp.output.writeBytes(bytes, sent, bytes.length - sent);
					if (n <= 0) break;
					sent += n;
				}
				tcp.output.flush();
			} catch (e:Error) {
				if (e != Error.Blocked) fail("Socket write failed: " + Std.string(e));
			} catch (e:Dynamic) {
				fail("Socket write failed: " + Std.string(e));
			}
			if (sent > 0) {
				if (sent == bytes.length) output.clear();
				else {
					var rest = new SwfAvm2ByteArray(runtime, bytes.length - sent);
					rest.data.blit(0, bytes, sent, bytes.length - sent);
					rest.byteLength = bytes.length - sent;
					rest.position = 0;
					output.clear();
					output.writeBytes(rest);
				}
			}
			#end
			socket.values.set("bytesPending", output.byteLength);
		}

		function read(name:String, args:Array<Dynamic>):Dynamic {
			if (watch == null && input.position == input.byteLength) poll();
			syncEndian();
			var result:Dynamic = switch (name) {
				case "readBoolean": input.readBoolean();
				case "readByte": input.readByte();
				case "readUnsignedByte": input.readUnsignedByte();
				case "readShort": input.readShort();
				case "readUnsignedShort": input.readUnsignedShort();
				case "readInt": input.readInt();
				case "readUnsignedInt": input.readUnsignedInt();
				case "readFloat": input.readFloat();
				case "readDouble": input.readDouble();
				case "readUTF": input.readUTF();
				case "readUTFBytes": input.readUTFBytes(Std.int(arg(args, 0, 0)));
				case "readMultiByte": input.readMultiByte(Std.int(arg(args, 0, 0)), Std.string(arg(args, 1, "utf-8")));
				case "readObject": SwfAvm2Amf.readObject(input);
				case "readBytes":
					var dest = arg(args, 0, null);
					if (Std.isOfType(dest, SwfAvm2ByteArray)) input.readBytes(cast dest, Std.int(arg(args, 1, 0)), Std.int(arg(args, 2, 0)));
					null;
				default: null;
			};
			syncAvailable();
			return result;
		}

		function write(name:String, args:Array<Dynamic>):Dynamic {
			if (!truthy(socket.values.get("connected"))) fail("Socket is not connected.");
			syncEndian();
			var value:Dynamic = null;
			if (args != null && args.length > 0) value = args[0];
			if (value == null) value = 0;
			switch (name) {
				case "writeBoolean": output.writeBoolean(truthy(value));
				case "writeByte": output.writeByte(Std.int(value));
				case "writeShort": output.writeShort(Std.int(value));
				case "writeInt", "writeUnsignedInt": output.writeInt(Std.int(value));
				case "writeFloat": output.writeFloat(Std.parseFloat(Std.string(value)));
				case "writeDouble": output.writeDouble(Std.parseFloat(Std.string(value)));
				case "writeUTF": output.writeUTF(Std.string(value));
				case "writeUTFBytes": output.writeUTFBytes(Std.string(value));
				case "writeMultiByte": output.writeMultiByte(Std.string(value), Std.string(arg(args, 1, "utf-8")));
				case "writeBytes":
					if (Std.isOfType(value, SwfAvm2ByteArray)) output.writeBytes(cast value, Std.int(arg(args, 1, 0)), Std.int(arg(args, 2, 0)));
				case "writeObject": SwfAvm2Amf.writeObject(output, value);
				default:
			}
			socket.values.set("bytesPending", output.byteLength);
			return null;
		}

		function readFunction(name:String):SwfAvm2Function
			return new SwfAvm2Function(runtime, null, null, args -> read(name, args));
		function writeFunction(name:String):SwfAvm2Function
			return new SwfAvm2Function(runtime, null, null, args -> write(name, args));
		if (xml) {
			socket.values.set("send", new SwfAvm2Function(runtime, null, null, args -> {
				if (!truthy(socket.values.get("connected"))) fail("XMLSocket is not connected.");
				var payload = Bytes.ofString(SwfAvm2Builtins.toString(args[0]));
				output.ensureCapacity(output.position + payload.length + 1);
				output.data.blit(output.position, payload, 0, payload.length);
				output.position += payload.length;
				output.byteLength = output.position;
				output.writeByte(0);
				flush();
				null;
			}));
		} else {
			for (name in ["readBoolean", "readByte", "readUnsignedByte", "readShort", "readUnsignedShort", "readInt", "readUnsignedInt", "readFloat", "readDouble", "readUTF", "readUTFBytes", "readMultiByte", "readBytes", "readObject"])
				socket.values.set(name, readFunction(name));
			for (name in ["writeBoolean", "writeByte", "writeShort", "writeInt", "writeUnsignedInt", "writeFloat", "writeDouble", "writeUTF", "writeUTFBytes", "writeMultiByte", "writeBytes", "writeObject"])
				socket.values.set(name, writeFunction(name));
			socket.values.set("flush", new SwfAvm2Function(runtime, null, null, _ -> { flush(); null; }));
		}

		socket.values.set("connect", new SwfAvm2Function(runtime, null, null, args -> {
			var hostName = Std.string(arg(args, 0, "localhost"));
			var port = Std.int(arg(args, 1, 0));
			#if sys
			disconnect();
			input.clear();
			syncAvailable();
			var error:String = null;
			try {
				tcp = new Socket();
				tcp.setTimeout(Math.max(0.1, Std.parseFloat(Std.string(socket.values.get("timeout"))) / 1000.0));
				tcp.connect(new Host(hostName), port);
				tcp.setBlocking(false);
				setConnected(true);
			} catch (e:Dynamic) {
				disconnect();
				error = 'Unable to connect to $hostName:$port: ${Std.string(e)}';
			}
			if (runtime != null && runtime.uiContext != null) {
				var pending = true;
				watch = {
					listeners: listeners,
					close: disconnect,
					step: () -> {
						if (pending) {
							pending = false;
							if (error != null) {
								disconnect();
								dispatch("ioError", ["text" => error]);
							} else dispatch("connect");
						} else {
							if (output.byteLength > 0) flush();
							poll();
						}
					}
				};
				runtime.network.sockets.push(watch);
			} else {
				if (error != null) fail(error);
				dispatch("connect");
			}
			#else
			fail("Socket TCP backend is unavailable on this target.");
			#end
			return null;
		}));
		socket.values.set("close", new SwfAvm2Function(runtime, null, null, _ -> {
			// Local close cancels delivery. Event.CLOSE is for remote EOF only.
			disconnect();
			input.clear();
			syncAvailable();
			null;
		}));
		socket.values.set("poll", new SwfAvm2Function(runtime, null, null, _ -> poll()));
		socket.values.set("addEventListener", new SwfAvm2Function(runtime, null, null, args -> {
			var type = Std.string(arg(args, 0, ""));
			var fn = Std.downcast(arg(args, 1, null), SwfAvm2Function);
			if (fn != null) {
				var arr = listeners.get(type);
				if (arr == null) { arr = []; listeners.set(type, arr); }
				if (arr.indexOf(fn) < 0) arr.push(fn);
			}
			null;
		}));
		socket.values.set("removeEventListener", new SwfAvm2Function(runtime, null, null, args -> {
			var arr = listeners.get(Std.string(arg(args, 0, "")));
			var fn = Std.downcast(arg(args, 1, null), SwfAvm2Function);
			if (arr != null && fn != null) arr.remove(fn);
			null;
		}));
		socket.values.set("hasEventListener", new SwfAvm2Function(runtime, null, null, args -> {
			var arr = listeners.get(Std.string(arg(args, 0, "")));
			return arr != null && arr.length > 0;
		}));
		socket.values.set("bytesAvailable", 0);
		return socket;
	}

	public static function fetchUrl(url:String, onBytes:Bytes->Void, onError:String->Void):Void
		SwfAvm2Http.fetch(url,null,onBytes,onError);
}
