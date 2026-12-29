package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2ByteArray as Buffer;

/** Flash media bindings: SoundMixer spectrum, Video, StageVideo, Camera, Microphone, AVSource, and AVStream. */
@:access(swf.avm2.SwfAvm2Runtime)
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2MediaDevices {
	// --- SoundMixer extensions ---
	@:avm2Static("flash.media.SoundMixer.areSoundsInaccessible")
	public static function areSoundsInaccessible(_:SwfAvm2Runtime, _:Array<Dynamic>):Bool return false;

	@:avm2Static("flash.media.SoundMixer.computeSpectrum")
	public static function computeSpectrum(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		var out = a != null && a.length > 0 ? Std.downcast(a[0], Buffer) : null;
		if (out == null) rt.throwAvmError("TypeError", "computeSpectrum requires a non-null ByteArray", 2007);
		out.clear();
		// 512 IEEE-754 floats (256 left + 256 right) = 2048 bytes, position reset to 0 per Flash spec.
		for (_ in 0...512) out.writeFloat(0.0);
		out.position = 0;
		return null;
	}

	// --- Video & StageVideo ---
	@:avm2Peer("flash.media.Video", "PK_DISPLAY")
	public static function createVideo(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var w = a != null && a.length > 0 && a[0] != null ? AS.toInt32(a[0]) : 320;
		var h = a != null && a.length > 1 && a[1] != null ? AS.toInt32(a[1]) : 240;
		obj.setDynPropBoxed("videoWidth", w);
		obj.setDynPropBoxed("videoHeight", h);
		obj.setDynPropBoxed("deblocking", 0);
		obj.setDynPropBoxed("smoothing", false);
		obj.setDynPropBoxed("attachNetStream", new SwfAvm2Function(rt, obj, null, args -> {
			var stream = args != null && args.length > 0 ? args[0] : null;
			obj.setDynPropBoxed("__stream", stream);
			if (rt.uiContext != null && rt.uiContext.capabilities.video != null)
				rt.uiContext.capabilities.video.attachStream(p, stream);
			return null;
		}));
		obj.setDynPropBoxed("attachCamera", new SwfAvm2Function(rt, obj, null, args -> {
			var cam = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
			obj.setDynPropBoxed("__camera", cam);
			if (cam != null) {
				obj.setDynPropBoxed("videoWidth", AS.toInt32(cam.get("width")));
				obj.setDynPropBoxed("videoHeight", AS.toInt32(cam.get("height")));
			}
			return null;
		}));
		obj.setDynPropBoxed("clear", new SwfAvm2Function(rt, obj, null, _ -> {
			obj.setDynPropBoxed("__stream", null);
			obj.setDynPropBoxed("__camera", null);
			if (rt.uiContext != null && rt.uiContext.capabilities.video != null)
				rt.uiContext.capabilities.video.clearStream(p);
			return null;
		}));
	}

	@:avm2Peer("flash.media.StageVideo", "PK_DISPATCHER")
	public static function createStageVideo(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		obj.setDynPropBoxed("videoWidth", 0);
		obj.setDynPropBoxed("videoHeight", 0);
		obj.setDynPropBoxed("depth", 0);
		obj.setDynPropBoxed("attachNetStream", new SwfAvm2Function(rt, obj, null, args -> {
			var stream = args != null && args.length > 0 ? args[0] : null;
			obj.setDynPropBoxed("__stream", stream);
			if (rt.uiContext != null && rt.uiContext.capabilities.video != null)
				rt.uiContext.capabilities.video.attachStream(p, stream);
			return null;
		}));
		obj.setDynPropBoxed("attachCamera", new SwfAvm2Function(rt, obj, null, args -> {
			obj.setDynPropBoxed("__camera", args != null && args.length > 0 ? args[0] : null);
			return null;
		}));
		obj.setDynPropBoxed("attachAVStream", new SwfAvm2Function(rt, obj, null, args -> {
			var stream = args != null && args.length > 0 ? args[0] : null;
			obj.setDynPropBoxed("__avStream", stream);
			if (rt.uiContext != null && rt.uiContext.capabilities.video != null)
				rt.uiContext.capabilities.video.attachStream(p, stream);
			return null;
		}));
	}

	// --- Camera ---
	@:avm2Getter("flash.media.Camera.isSupported")
	@:avm2Getter("flash.media.Microphone.isSupported")
	public static function mediaDeviceSupported(_:SwfAvm2Runtime):Bool return false;

	@:avm2Getter("flash.media.Camera.names")
	@:avm2Getter("flash.media.Microphone.names")
	public static function emptyDeviceNames(_:SwfAvm2Runtime):Array<Dynamic> return [];

	@:avm2Static("flash.media.Camera.getCamera")
	public static function getCamera(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Peer("flash.media.Camera", "PK_DISPATCHER")
	public static function createCamera(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		obj.setDynPropBoxed("width", 160);
		obj.setDynPropBoxed("height", 120);
		obj.setDynPropBoxed("fps", 15.0);
		obj.setDynPropBoxed("bandwidth", 16384);
		obj.setDynPropBoxed("quality", 0);
		obj.setDynPropBoxed("motionLevel", 50);
		obj.setDynPropBoxed("motionTimeout", 2000);
		obj.setDynPropBoxed("loopback", false);
		obj.setDynPropBoxed("keyFrameInterval", 15);
		obj.setDynPropBoxed("muted", true);
		obj.setDynPropBoxed("name", "HeadlessCamera");

		function bind(name:String, fn:Array<Dynamic>->Dynamic):Void
			obj.setDynPropBoxed(name, new SwfAvm2Function(rt, obj, null, fn));

		bind("setMode", args -> {
			if (args != null && args.length > 0 && args[0] != null) obj.setDynPropBoxed("width", Math.max(1, AS.toInt32(args[0])));
			if (args != null && args.length > 1 && args[1] != null) obj.setDynPropBoxed("height", Math.max(1, AS.toInt32(args[1])));
			if (args != null && args.length > 2 && args[2] != null) obj.setDynPropBoxed("fps", Math.max(0.0, AS.toNumber(args[2])));
			return null;
		});
		bind("setQuality", args -> {
			if (args != null && args.length > 0) obj.setDynPropBoxed("bandwidth", Math.max(0, AS.toInt32(args[0])));
			if (args != null && args.length > 1) obj.setDynPropBoxed("quality", Math.max(0, Math.min(100, AS.toInt32(args[1]))));
			return null;
		});
		bind("setMotionLevel", args -> {
			if (args != null && args.length > 0) obj.setDynPropBoxed("motionLevel", Math.max(0, Math.min(100, AS.toInt32(args[0]))));
			if (args != null && args.length > 1) obj.setDynPropBoxed("motionTimeout", Math.max(0, AS.toInt32(args[1])));
			return null;
		});
		bind("setLoopback", args -> {
			obj.setDynPropBoxed("loopback", args != null && args.length > 0 && AS.truthy(args[0]));
			return null;
		});
		bind("setKeyFrameInterval", args -> {
			if (args != null && args.length > 0) obj.setDynPropBoxed("keyFrameInterval", Math.max(1, Math.min(48, AS.toInt32(args[0]))));
			return null;
		});
		bind("setCursor", args -> {
			obj.setDynPropBoxed("cursor", args != null && args.length > 0 && AS.truthy(args[0]));
			return null;
		});
		bind("drawToBitmapData", args -> {
			var bmd = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
			if (bmd == null || bmd.uiPeer == null) rt.throwAvmError("TypeError", "Expected BitmapData", 2007);
			return null;
		});
		bind("copyToByteArray", args -> {
			var rect = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
			var dst = args != null && args.length > 1 ? Std.downcast(args[1], Buffer) : null;
			if (rect == null || dst == null) rt.throwAvmError("TypeError", "Expected Rectangle and ByteArray", 2007);
			var rw = Math.max(0, AS.toInt32(rect.values.get("width")));
			var rh = Math.max(0, AS.toInt32(rect.values.get("height")));
			var bytesNeeded = Std.int(rw * rh * 4);
			for (_ in 0...bytesNeeded) dst.writeByte(0);
			return null;
		});
		bind("copyToVector", args -> {
			var rect = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
			var vec = args != null && args.length > 1 ? Std.downcast(args[1], SwfAvm2Vector) : null;
			if (rect == null || vec == null) rt.throwAvmError("TypeError", "Expected Rectangle and Vector.<uint>", 2007);
			var rw = Math.max(0, AS.toInt32(rect.values.get("width")));
			var rh = Math.max(0, AS.toInt32(rect.values.get("height")));
			var pixels = Std.int(rw * rh);
			for (i in 0...pixels) vec.setAt(i, 0);
			return null;
		});
	}

	// --- Microphone ---
	@:avm2Static("flash.media.Microphone.getMicrophone")
	@:avm2Static("flash.media.Microphone.getEnhancedMicrophone")
	public static function getMicrophone(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Peer("flash.media.Microphone", "PK_DISPATCHER")
	public static function createMicrophone(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		obj.setDynPropBoxed("gain", 50.0);
		obj.setDynPropBoxed("rate", 8);
		obj.setDynPropBoxed("silenceLevel", 10.0);
		obj.setDynPropBoxed("silenceTimeout", 2000);
		obj.setDynPropBoxed("useEchoSuppression", false);
		obj.setDynPropBoxed("loopback", false);
		obj.setDynPropBoxed("muted", true);

		obj.setDynPropBoxed("setLoopBack", new SwfAvm2Function(rt, obj, null, args -> {
			obj.setDynPropBoxed("loopback", args == null || args.length == 0 || AS.truthy(args[0]));
			return null;
		}));
		obj.setDynPropBoxed("setSilenceLevel", new SwfAvm2Function(rt, obj, null, args -> {
			if (args != null && args.length > 0) obj.setDynPropBoxed("silenceLevel", Math.max(0.0, Math.min(100.0, AS.toNumber(args[0]))));
			if (args != null && args.length > 1) obj.setDynPropBoxed("silenceTimeout", Math.max(0, AS.toInt32(args[1])));
			return null;
		}));
		obj.setDynPropBoxed("setUseEchoSuppression", new SwfAvm2Function(rt, obj, null, args -> {
			obj.setDynPropBoxed("useEchoSuppression", args != null && args.length > 0 && AS.truthy(args[0]));
			return null;
		}));
	}

	// --- AVSource & AVStream ---
	@:avm2Peer("flash.media.AVSource", "PK_DISPATCHER")
	public static function createAVSource(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var rt = p.owner.runtime;
		p.owner.setDynPropBoxed("disposed", false);
		p.owner.setDynPropBoxed("dispose", new SwfAvm2Function(rt, p.owner, null, _ -> {
			p.owner.setDynPropBoxed("disposed", true);
			return null;
		}));
	}

	@:avm2Peer("flash.media.AVStream", "PK_DISPATCHER")
	public static function createAVStream(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var time = 0.0;
		var speed = 1.0;

		obj.setDynPropBoxed("source", a != null && a.length > 0 ? a[0] : null);
		obj.setDynPropBoxed("time", 0.0);
		obj.setDynPropBoxed("playState", "idle");

		function ok(status:String = "success"):SwfAvm2Record {
			var res = new SwfAvm2Record().tagTypes(["AVResult", "flash.media.AVResult"]);
			res.values.set("result", 0);
			res.values.set("status", status);
			return res;
		}
		function bind(name:String, fn:Array<Dynamic>->Dynamic):Void
			obj.setDynPropBoxed(name, new SwfAvm2Function(rt, obj, null, fn));

		bind("play", _ -> { obj.setDynPropBoxed("playState", "playing"); ok(); });
		bind("pause", _ -> { obj.setDynPropBoxed("playState", "paused"); ok(); });
		bind("resume", _ -> { obj.setDynPropBoxed("playState", "playing"); ok(); });
		bind("seek", args -> {
			time = args != null && args.length > 0 ? Math.max(0.0, AS.toNumber(args[0])) : 0.0;
			obj.setDynPropBoxed("time", time);
			ok();
		});
		bind("seekToKeyFrame", args -> {
			time = args != null && args.length > 0 ? Math.max(0.0, AS.toNumber(args[0])) : 0.0;
			obj.setDynPropBoxed("time", time);
			ok();
		});
		bind("seekToLivePoint", _ -> ok());
		bind("seekToLocalTime", args -> {
			time = args != null && args.length > 1 ? Math.max(0.0, AS.toNumber(args[1])) : 0.0;
			obj.setDynPropBoxed("time", time);
			ok();
		});
		bind("fastForward", args -> {
			speed = args != null && args.length > 0 ? Math.max(1.0, AS.toNumber(args[0])) : 2.0;
			obj.setDynPropBoxed("playSpeed", speed);
			ok();
		});
		bind("rewind", args -> {
			speed = -(args != null && args.length > 0 ? Math.max(1.0, AS.toNumber(args[0])) : 2.0);
			obj.setDynPropBoxed("playSpeed", speed);
			ok();
		});
		bind("setPlaySpeed", args -> {
			speed = args != null && args.length > 0 ? AS.toNumber(args[0]) : 1.0;
			obj.setDynPropBoxed("playSpeed", speed);
			return null;
		});
		bind("step", args -> {
			var frames = args != null && args.length > 0 ? AS.toInt32(args[0]) : 1;
			time = Math.max(0.0, time + frames / 60.0);
			obj.setDynPropBoxed("time", time);
			ok();
		});
		bind("dispose", _ -> {
			obj.setDynPropBoxed("playState", "disposed");
			return null;
		});
	}
}
