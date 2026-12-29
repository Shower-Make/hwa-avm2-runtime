package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2ByteArray as Buffer;

/** Stateful Flash NetStream, P2P GroupSpecifier/NetGroup, FileReference, NetMonitor, and SecureSocket bindings. */
@:access(swf.avm2.SwfAvm2Runtime)
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2NetStreams {
	@:avm2Factory("flash.net.NetStreamPlayOptions")
	public static function playOptions(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["NetStreamPlayOptions", "flash.net.NetStreamPlayOptions"]);
		r.values.set("streamName", null);
		r.values.set("oldStreamName", null);
		r.values.set("start", -2.0);
		r.values.set("len", -1.0);
		r.values.set("offset", -1.0);
		r.values.set("transition", "reset");
		return r;
	}

	@:avm2Static("flash.net.NetStream.resetDRMVouchers")
	public static function resetDRMVouchers(rt:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Peer("flash.net.NetStream", "PK_DISPATCHER")
	public static function createNetStream(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var nc = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Object) : null;
		var appended = new Buffer(rt);
		var paused = false;
		var playing = false;
		var closed = false;
		var currentTime = 0.0;
		var audioEnabled = true;
		var videoEnabled = true;
		var videoFps = 0.0;

		if (!rt.network.streams.contains(obj))
			rt.network.streams.push(obj);

		obj.setDynPropBoxed("client", obj);
		obj.setDynPropBoxed("connection", nc);
		obj.setDynPropBoxed("bufferTime", 0.1);
		obj.setDynPropBoxed("bufferTimeMax", 0.0);
		obj.setDynPropBoxed("bufferLength", 0.0);
		obj.setDynPropBoxed("bytesLoaded", 0);
		obj.setDynPropBoxed("bytesTotal", 0);
		obj.setDynPropBoxed("currentFPS", 0.0);
		obj.setDynPropBoxed("time", 0.0);
		obj.setDynPropBoxed("liveDelay", 0.0);
		obj.setDynPropBoxed("inBufferSeek", false);
		obj.setDynPropBoxed("backBufferTime", 30.0);
		obj.setDynPropBoxed("backBufferLength", 0.0);
		obj.setDynPropBoxed("objectEncoding", nc != null ? nc.get("objectEncoding") : 3);
		obj.setDynPropBoxed("soundTransform", rt.constructNative("flash.media.SoundTransform", []));

		function emitStatus(code:String, error:Bool = false):Void {
			if (obj.disposed || !p.hasDirectListeners("netStatus")) return;
			p.dispatchEventObject(rt.constructNative("flash.events.NetStatusEvent", [
				"netStatus", false, false, SwfAvm2NetConnection.info(code, error)
			]));
		}

		function bind(name:String, fn:Array<Dynamic>->Dynamic):Void
			obj.setDynPropBoxed(name, new SwfAvm2Function(rt, obj, null, fn));

		function beginPlayback(source:Dynamic, transition:Bool):Void {
			playing = false;
			paused = false;
			currentTime = 0.0;
			appended.clear();
			obj.setDynPropBoxed("time", 0.0);
			obj.setDynPropBoxed("bytesLoaded", 0);
			obj.setDynPropBoxed("bytesTotal", 0);
			obj.setDynPropBoxed("bufferLength", 0.0);
			var name = source == null ? "" : AS.toString(source);
			obj.setDynPropBoxed("streamName", name);
			if (source != null) {
				// A named stream needs a media backend. Do not announce playback
				// just because a name was supplied or the asset exists.
				var remote = name.indexOf("://") >= 0 || nc != null && nc.get("connected") == true;
				var missing = !remote && (p.ctx == null || p.ctx.loadResourceBytes(name) == null);
				emitStatus(missing ? "NetStream.Play.StreamNotFound" : "NetStream.Play.Failed", true);
				return;
			}
			// play(null) opens the in-memory appendBytes input.
			playing = true;
			emitStatus(transition ? "NetStream.Play.Transition" : "NetStream.Play.Reset");
			if (playing && !closed) emitStatus("NetStream.Play.Start");
		}

		bind("play", args -> {
			if (closed) return null;
			if (args != null && args.length > 0 && args[0] == false) {
				playing = false;
				paused = false;
				emitStatus("NetStream.Play.Stop");
				return null;
			}
			beginPlayback(args != null && args.length > 0 ? args[0] : null, false);
			return null;
		});
		bind("play2", args -> {
			if (closed) return null;
			var opts = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
			if (opts == null) rt.throwAvmError("ArgumentError", "Expected NetStreamPlayOptions", 2004);
			beginPlayback(opts.values.get("streamName"), true);
			return null;
		});
		bind("pause", _ -> {
			if (!paused) {
				paused = true;
				emitStatus("NetStream.Pause.Notify");
			}
			return null;
		});
		bind("resume", _ -> {
			if (paused) {
				paused = false;
				emitStatus("NetStream.Unpause.Notify");
			}
			return null;
		});
		bind("togglePause", _ -> {
			paused = !paused;
			emitStatus(paused ? "NetStream.Pause.Notify" : "NetStream.Unpause.Notify");
			return null;
		});
		bind("seek", args -> {
			var off = args != null && args.length > 0 ? Math.max(0.0, AS.toNumber(args[0])) : 0.0;
			currentTime = off;
			obj.setDynPropBoxed("time", currentTime);
			emitStatus("NetStream.Seek.Notify");
			return null;
		});
		bind("step", args -> {
			var frames = args != null && args.length > 0 ? AS.toInt32(args[0]) : 1;
			currentTime = Math.max(0.0, currentTime + frames / 60.0);
			obj.setDynPropBoxed("time", currentTime);
			emitStatus("NetStream.Step.Notify");
			return null;
		});
		bind("appendBytes", args -> {
			var src = args != null && args.length > 0 ? Std.downcast(args[0], Buffer) : null;
			if (src == null) rt.throwAvmError("TypeError", "Expected ByteArray", 2007);
			var avail = src.byteLength - src.position;
			if (avail > 0) {
				var pos = appended.byteLength;
				appended.ensureCapacity(pos + avail);
				appended.data.blit(pos, src.data, src.position, avail);
				appended.byteLength = pos + avail;
				obj.setDynPropBoxed("bytesLoaded", appended.byteLength);
				obj.setDynPropBoxed("bytesTotal", appended.byteLength);
				obj.setDynPropBoxed("bufferLength", appended.byteLength / 32768.0);
			}
			return null;
		});
		bind("appendBytesAction", args -> {
			var act = args != null && args.length > 0 ? AS.toString(args[0]) : "";
			if (act == "resetBegin" || act == "resetSeek") {
				appended.clear();
				obj.setDynPropBoxed("bufferLength", 0.0);
			} else if (act == "endSequence") {
				emitStatus("NetStream.Buffer.Flush");
			}
			return null;
		});
		bind("attach", args -> {
			var nextNc = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
			nc = nextNc;
			obj.setDynPropBoxed("connection", nc);
			return null;
		});
		bind("attachAudio", args -> {
			obj.setDynPropBoxed("attachedAudio", args != null && args.length > 0 ? args[0] : null);
			return null;
		});
		bind("attachCamera", args -> {
			obj.setDynPropBoxed("attachedCamera", args != null && args.length > 0 ? args[0] : null);
			return null;
		});
		bind("receiveAudio", args -> {
			audioEnabled = args == null || args.length == 0 || AS.truthy(args[0]);
			obj.setDynPropBoxed("audioReliable", audioEnabled);
			return null;
		});
		bind("receiveVideo", args -> {
			videoEnabled = args == null || args.length == 0 || AS.truthy(args[0]);
			obj.setDynPropBoxed("videoReliable", videoEnabled);
			return null;
		});
		bind("receiveVideoFPS", args -> {
			videoFps = args != null && args.length > 0 ? Math.max(0.0, AS.toNumber(args[0])) : 0.0;
			obj.setDynPropBoxed("currentFPS", videoFps);
			return null;
		});
		bind("publish", args -> {
			var pubName = args != null && args.length > 0 && args[0] != null && args[0] != false ? AS.toString(args[0]) : "";
			obj.setDynPropBoxed("publishName", pubName);
			emitStatus(pubName == "" ? "NetStream.Publish.Stop" : "NetStream.Publish.Start");
			return null;
		});
		bind("send", args -> {
			if (args == null || args.length == 0 || args[0] == null)
				rt.throwAvmError("ArgumentError", "NetStream.send requires handlerName", 2004);
			var handlerName = AS.toString(args[0]);
			var clientObj:Dynamic = obj.get("client");
			if (clientObj != null) {
				var cb = Std.downcast(rt.getProperty(clientObj, handlerName), SwfAvm2Function);
				if (cb != null) cb.call(args.slice(1));
			}
			return null;
		});
		bind("onPeerConnect", _ -> true);
		bind("close", _ -> {
			var wasPlaying = playing;
			playing = false;
			paused = false;
			rt.network.streams.remove(obj);
			if (wasPlaying) emitStatus("NetStream.Play.Stop");
			return null;
		});
		bind("dispose", _ -> {
			closed = true;
			playing = false;
			paused = false;
			appended.clear();
			rt.network.streams.remove(obj);
			return null;
		});
	}

	@:avm2Peer("flash.net.NetMonitor", "PK_DISPATCHER")
	public static function createNetMonitor(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var rt = p.owner.runtime;
		p.owner.setDynPropBoxed("listStreams", new SwfAvm2Function(rt, p.owner, null, _ -> {
			var alive = [for (s in rt.network.streams) if (s != null && !s.disposed) s];
			var vec = new SwfAvm2Vector(rt, "flash.net.NetStream", alive.length, false);
			for (i in 0...alive.length) vec.setAt(i, alive[i]);
			return vec;
		}));
	}

	// --- GroupSpecifier ---
	@:avm2Factory("flash.net.GroupSpecifier")
	public static function groupSpecifier(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var name = a != null && a.length > 0 ? (a[0] == null ? "" : AS.toString(a[0])) : "default";
		if (name == "") rt.throwAvmError("ArgumentError", "GroupSpecifier requires a non-empty group name", 2004);
		var r = new SwfAvm2Record().tagTypes(["GroupSpecifier", "flash.net.GroupSpecifier"]);
		r.values.set("__groupName", name);
		r.values.set("__unique", "");
		r.values.set("__peers", ([] : Array<String>));
		r.values.set("__multicast", ([] : Array<String>));
		r.values.set("__postAuth", "");
		r.values.set("__pubAuth", "");
		for (flag in ["multicastEnabled", "objectReplicationEnabled", "peerToPeerDisabled", "postingEnabled",
			"routingEnabled", "serverChannelEnabled", "ipMulticastMemberUpdatesEnabled"])
			r.values.set(flag, false);
		r.values.set("minGroupspecVersion", 1);
		return r;
	}

	static function encodeHex(s:String):String {
		var b = haxe.io.Bytes.ofString(s);
		return b.toHex().toUpperCase();
	}

	@:avm2Static("flash.net.GroupSpecifier.encodeBootstrapPeerIDSpec")
	public static function encodePeerSpec(_:SwfAvm2Runtime, a:Array<Dynamic>):String
		return "010b" + encodeHex(a != null && a.length > 0 ? AS.toString(a[0]) : "");

	@:avm2Static("flash.net.GroupSpecifier.encodeIPMulticastAddressSpec")
	public static function encodeMulticastSpec(_:SwfAvm2Runtime, a:Array<Dynamic>):String {
		var addr = a != null && a.length > 0 ? AS.toString(a[0]) : "";
		var port = a != null && a.length > 1 && a[1] != null ? ":" + AS.toString(a[1]) : "";
		var src = a != null && a.length > 2 && a[2] != null ? "@" + AS.toString(a[2]) : "";
		return "010e" + encodeHex(addr + port + src);
	}

	@:avm2Static("flash.net.GroupSpecifier.encodePostingAuthorization")
	public static function encodePostAuth(_:SwfAvm2Runtime, a:Array<Dynamic>):String
		return "0115" + encodeHex(a != null && a.length > 0 ? AS.toString(a[0]) : "");

	@:avm2Static("flash.net.GroupSpecifier.encodePublishAuthorization")
	public static function encodePubAuth(_:SwfAvm2Runtime, a:Array<Dynamic>):String
		return "0113" + encodeHex(a != null && a.length > 0 ? AS.toString(a[0]) : "");

	static function buildGroupSpec(r:SwfAvm2Record, includeAuth:Bool):String {
		var base = "G:" + encodeHex(AS.toString(r.values.get("__groupName")) + AS.toString(r.values.get("__unique")));
		var peers:Array<String> = cast r.values.get("__peers");
		var mcast:Array<String> = cast r.values.get("__multicast");
		if (peers != null && peers.length > 0) base += ":" + peers.join("");
		if (mcast != null && mcast.length > 0) base += ":" + mcast.join("");
		if (includeAuth) base += AS.toString(r.values.get("__postAuth")) + AS.toString(r.values.get("__pubAuth"));
		return base;
	}

	@:avm2Method("flash.net.GroupSpecifier.makeUnique")
	public static function gsMakeUnique(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			r.values.set("__unique", "#" + Std.int(rt.nextRandom() * 1000000000.0));
			return null;
		});

	@:avm2Method("flash.net.GroupSpecifier.addBootstrapPeer")
	public static function gsAddPeer(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, a -> {
			var peers:Array<String> = cast r.values.get("__peers");
			peers.push(encodePeerSpec(rt, a));
			return null;
		});

	@:avm2Method("flash.net.GroupSpecifier.addIPMulticastAddress")
	public static function gsAddMulticast(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, a -> {
			var mcast:Array<String> = cast r.values.get("__multicast");
			mcast.push(encodeMulticastSpec(rt, a));
			return null;
		});

	@:avm2Method("flash.net.GroupSpecifier.setPostingPassword")
	public static function gsPostPwd(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, a -> {
			r.values.set("__postAuth", a != null && a.length > 0 && a[0] != null ? encodePostAuth(rt, a) : "");
			return null;
		});

	@:avm2Method("flash.net.GroupSpecifier.setPublishPassword")
	public static function gsPubPwd(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, a -> {
			r.values.set("__pubAuth", a != null && a.length > 0 && a[0] != null ? encodePubAuth(rt, a) : "");
			return null;
		});

	@:avm2Method("flash.net.GroupSpecifier.authorizations")
	public static function gsAuths(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> AS.toString(r.values.get("__postAuth")) + AS.toString(r.values.get("__pubAuth")));

	@:avm2Method("flash.net.GroupSpecifier.groupspecWithoutAuthorizations")
	public static function gsWithoutAuth(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> buildGroupSpec(r, false));

	@:avm2Method("flash.net.GroupSpecifier.groupspecWithAuthorizations")
	public static function gsWithAuth(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> buildGroupSpec(r, true));

	// --- NetGroup ---
	@:avm2Peer("flash.net.NetGroup", "PK_DISPATCHER")
	public static function createNetGroup(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var neighbors:Array<String> = [];
		var haveSet = new Map<Int, Bool>();
		var wantSet = new Map<Int, Bool>();
		var closed = false;
		var msgSeq = 0;

		obj.setDynPropBoxed("groupspec", a != null && a.length > 1 && a[1] != null ? AS.toString(a[1]) : "");
		obj.setDynPropBoxed("neighborCount", 0);
		obj.setDynPropBoxed("estimatedMemberCount", 1.0);
		obj.setDynPropBoxed("receiveMode", "exact");
		obj.setDynPropBoxed("replicationStrategy", "lowestFirst");
		obj.setDynPropBoxed("localCoverageFrom", "");
		obj.setDynPropBoxed("localCoverageTo", "");

		function bind(name:String, fn:Array<Dynamic>->Dynamic):Void
			obj.setDynPropBoxed(name, new SwfAvm2Function(rt, obj, null, fn));

		function updateRange(target:Map<Int, Bool>, args:Array<Dynamic>, add:Bool):Void {
			var sIdx = args != null && args.length > 0 ? AS.toInt32(args[0]) : 0;
			var eIdx = args != null && args.length > 1 ? AS.toInt32(args[1]) : sIdx;
			if (sIdx < 0 || eIdx < sIdx || eIdx - sIdx > 65536)
				rt.throwAvmError("RangeError", "Invalid NetGroup object index range", 2006);
			for (i in sIdx...(eIdx + 1)) {
				if (add) target.set(i, true);
				else target.remove(i);
			}
		}

		bind("addHaveObjects", args -> { updateRange(haveSet, args, true); null; });
		bind("removeHaveObjects", args -> { updateRange(haveSet, args, false); null; });
		bind("addWantObjects", args -> { updateRange(wantSet, args, true); null; });
		bind("removeWantObjects", args -> { updateRange(wantSet, args, false); null; });
		bind("writeRequestedObject", _ -> null);
		bind("denyRequestedObject", _ -> null);
		bind("addMemberHint", args -> args != null && args.length > 0 && args[0] != null && !closed);
		bind("addNeighbor", args -> {
			if (closed || args == null || args.length == 0 || args[0] == null) return false;
			var pid = AS.toString(args[0]);
			if (!neighbors.contains(pid)) {
				neighbors.push(pid);
				obj.setDynPropBoxed("neighborCount", neighbors.length);
				obj.setDynPropBoxed("estimatedMemberCount", 1.0 + neighbors.length);
			}
			return true;
		});
		bind("convertPeerIDToGroupAddress", args -> {
			var pid = args != null && args.length > 0 ? AS.toString(args[0]) : "";
			return haxe.crypto.Sha256.encode(pid).toUpperCase();
		});
		bind("post", args -> {
			if (closed) return null;
			msgSeq++;
			return haxe.crypto.Sha256.encode('post:$msgSeq:${args != null && args.length > 0 ? AS.toString(args[0]) : ""}').toUpperCase();
		});
		bind("sendToAllNeighbors", _ -> closed ? "noRoute" : (neighbors.length > 0 ? "sent" : "noRoute"));
		bind("sendToNearest", _ -> closed ? "noRoute" : (neighbors.length > 0 ? "sent" : "noRoute"));
		bind("sendToNeighbor", _ -> closed ? "noRoute" : (neighbors.length > 0 ? "sent" : "noRoute"));
		bind("close", _ -> {
			closed = true;
			neighbors.resize(0);
			obj.setDynPropBoxed("neighborCount", 0);
			return null;
		});
	}

	// --- FileReference & FileReferenceList ---
	@:avm2Peer("flash.net.FileReference", "PK_DISPATCHER")
	public static function createFileReference(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var token = 0;

		obj.setDynPropBoxed("name", null);
		obj.setDynPropBoxed("size", 0);
		obj.setDynPropBoxed("type", null);
		obj.setDynPropBoxed("creator", null);
		obj.setDynPropBoxed("data", null);

		function bind(name:String, fn:Array<Dynamic>->Dynamic):Void
			obj.setDynPropBoxed(name, new SwfAvm2Function(rt, obj, null, fn));

		bind("browse", _ -> false);
		bind("cancel", _ -> {
			token++;
			return null;
		});
		bind("save", args -> {
			if (args == null || args.length == 0 || args[0] == null)
				rt.throwAvmError("ArgumentError", "FileReference.save requires non-null data", 2007);
			var raw = args[0];
			var srcBa = Std.downcast(raw, Buffer);
			var outBytes = srcBa != null ? srcBa.toExactBytes() : haxe.io.Bytes.ofString(AS.toString(raw));
			var ba = Buffer.fromBytes(rt, outBytes);
			var fname = args.length > 1 && args[1] != null ? AS.toString(args[1]) : "download.bin";
			obj.setDynPropBoxed("name", fname);
			obj.setDynPropBoxed("size", outBytes.length);
			obj.setDynPropBoxed("data", ba);
			var dot = fname.lastIndexOf(".");
			obj.setDynPropBoxed("type", dot >= 0 ? fname.substr(dot) : null);
			var id = ++token;
			p.enqueuePeerAsync(() -> {
				if (token != id || obj.disposed) return;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("open", false, false));
				if (token != id || obj.disposed) return;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("complete", false, false));
			});
			return null;
		});
		bind("load", _ -> {
			var existing = Std.downcast(obj.get("data"), Buffer);
			if (existing == null) existing = new Buffer(rt);
			obj.setDynPropBoxed("data", existing);
			obj.setDynPropBoxed("size", existing.byteLength);
			var id = ++token;
			p.enqueuePeerAsync(() -> {
				if (token != id || obj.disposed) return;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("open", false, false));
				if (token != id || obj.disposed) return;
				var ev = SwfAvm2UiPeer.makeEventRecord("progress", false, false, ["ProgressEvent", "flash.events.ProgressEvent"]);
				ev.values.set("bytesLoaded", existing.byteLength);
				ev.values.set("bytesTotal", existing.byteLength);
				p.dispatchEventObject(ev);
				if (token != id || obj.disposed) return;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("complete", false, false));
			});
			return null;
		});
		bind("download", args -> {
			var req = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
			if (req == null) rt.throwAvmError("TypeError", "Expected URLRequest", 2007);
			var fname = args.length > 1 && args[1] != null ? AS.toString(args[1]) : "download.bin";
			obj.setDynPropBoxed("name", fname);
			var url = SwfAvm2Http.url(req);
			var id = ++token;
			SwfAvm2Http.fetchAsync(rt, url, req, bytes -> {
				if (token != id || obj.disposed) return;
				var ba = Buffer.fromBytes(rt, bytes);
				obj.setDynPropBoxed("data", ba);
				obj.setDynPropBoxed("size", bytes.length);
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("open", false, false));
				if (token != id || obj.disposed) return;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("complete", false, false));
			}, msg -> {
				if (token != id || obj.disposed) return;
				var ev = SwfAvm2UiPeer.makeEventRecord("ioError", false, false,
					["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				ev.values.set("text", msg);
				p.dispatchEventObject(ev);
			});
			return null;
		});
		bind("upload", args -> {
			var req = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
			if (req == null) rt.throwAvmError("TypeError", "Expected URLRequest", 2007);
			var id = ++token;
			p.enqueuePeerAsync(() -> {
				if (token != id || obj.disposed) return;
				var ev = SwfAvm2UiPeer.makeEventRecord("ioError", false, false,
					["IOErrorEvent", "flash.events.IOErrorEvent", "ErrorEvent", "flash.events.ErrorEvent"]);
				ev.values.set("text", "FileReference.upload has no selected host file");
				p.dispatchEventObject(ev);
			});
			return null;
		});
	}

	@:avm2Peer("flash.net.FileReferenceList", "PK_DISPATCHER")
	public static function createFileReferenceList(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var rt = p.owner.runtime;
		p.owner.setDynPropBoxed("fileList", ([] : Array<Dynamic>));
		p.owner.setDynPropBoxed("browse", new SwfAvm2Function(rt, p.owner, null, _ -> false));
	}

	// --- SecureSocket ---
	@:avm2Factory("flash.net.SecureSocket")
	public static function secureSocket(rt:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Record {
		var rec = SwfAvm2Network.createSocketRecord(rt, false);
		rec.tagTypes(["SecureSocket", "flash.net.SecureSocket", "Socket", "flash.net.Socket",
			"EventDispatcher", "flash.events.EventDispatcher"]);
		rec.values.set("serverCertificateStatus", "unknown");
		rec.values.set("serverCertificate", null);
		var certs:Array<Buffer> = [];
		rec.values.set("addBinaryChainBuildingCertificate", new SwfAvm2Function(rt, null, null, args -> {
			var cert = args != null && args.length > 0 ? Std.downcast(args[0], Buffer) : null;
			if (cert == null) rt.throwAvmError("ArgumentError", "Certificate ByteArray must be non-null", 2007);
			certs.push(cert);
			return null;
		}));
		return rec;
	}
}
