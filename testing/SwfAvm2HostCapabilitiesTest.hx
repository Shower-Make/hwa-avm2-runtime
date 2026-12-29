package;

import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2ByteArray;
import swf.avm2.SwfAvm2Snapshot.Avm2VmSnapshot;
import swf.avm2.SwfAvm2SnapshotHost.SwfAvm2ResourceBinding;
import swf.avm2.SwfAvm2HostCapabilities;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;
import swf.avm2.SwfAvm2ResourcePaths;

@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2HostCapabilitiesTest {
	static function call(obj:SwfAvm2Object, name:String, args:Array<Dynamic>):Dynamic {
		return (cast obj.get(name):SwfAvm2Function).call(args);
	}

	static function testRollback():Void {
		var runtime = new SwfAvm2Runtime(null);
		var display = new swf.SwfMemoryDisplayHost();
		var stops = 0;
		var caps = new SwfAvm2HostCapabilities();
		caps.display = display;
		caps.media = {
			playPcm: (_, _, _, _) -> () -> { stops++; },
			playSound: (_, _, _) -> null,
			stopAllSounds: () -> {}
		};
		var ctx = new SwfAvm2UiContext(runtime, caps);
		runtime.attachUiContext(ctx);
		if (ctx.stageObj.uiPeer.containerNode != ctx.stageRoot) throw "Stage did not use host root";
		var bmd:SwfAvm2Object = runtime.constructNative("flash.display.BitmapData", [2, 1, true, 0xFF112233]);
		var bmp:SwfAvm2Object = runtime.constructNative("flash.display.Bitmap", [bmd]);
		var sound:SwfAvm2Object = runtime.constructNative("flash.media.Sound", []);
		runtime.pinHostObject(bmp);
		runtime.pinHostObject(sound);
		var input = SwfAvm2ByteArray.fromBytes(runtime, haxe.io.Bytes.ofHex("00004000"));
		call(sound, "loadPCMFromByteArray", [input, 2, "short", false, 44100]);
		var output = new SwfAvm2ByteArray(runtime);
		if (call(sound, "extract", [output, 1]) != 1) throw "Missing PCM";
		var channel:SwfAvm2Object = call(sound, "play", []);
		runtime.pinHostObject(channel);
		var restores = 0;
		var bindings:Array<SwfAvm2ResourceBinding> = [
			{owner: channel, kind: "audio", key: "sample"},
			{owner: bmp, kind: "texture", key: "atlas"}
		];
		runtime.snapshotHost = {
			captureResources: () -> bindings,
			restoreResources: entries -> {
				restores++;
				if (entries.length == 0) return;
				if (entries.length != 2 || entries[0].owner != bmp || entries[0].key != "atlas"
					|| entries[1].owner != channel || entries[1].kind != "audio")
					throw "Host resource identity mismatch";
				if (bmp.uiPeer.bitmapDataObj != bmd || bmd.uiPeer.bmdRgba.get(0) != 0x11)
					throw "Host callback ran before BitmapData restoration";
			}
		};
		var snap:Avm2VmSnapshot = haxe.Unserializer.run(haxe.Serializer.run(runtime.captureSnapshot()));
		bindings.resize(0);
		bmd.uiPeer.bmdRgba.set(0, 255);
		channel.uiPeer.soundVolume = 0.1;
		call(sound, "extract", [output, 1]);
		var invalid:Avm2VmSnapshot = haxe.Unserializer.run(haxe.Serializer.run(snap));
		Reflect.setField(invalid.hostResources, "version", 10);
		var rejected = false;
		try runtime.restoreSnapshot(invalid) catch (_:Dynamic) rejected = true;
		if (!rejected || restores != 0 || stops != 0 || bmd.uiPeer.bmdRgba.get(0) != 255)
			throw "Invalid schema must fail before side effects";
		for (_ in 0...2) {
			runtime.restoreSnapshot(snap);
			if (channel.uiPeer.soundVolume != 1.0 || stops != 1 || ctx.activeSoundChannels.length != 0)
				throw "Stale audio handle or channel state";
			if (call(sound, "extract", [output, 2]) != 1) throw "PCM cursor rollback";
		}
		runtime.restoreSnapshot(runtime.captureSnapshot());
		if (restores != 3) throw "Empty restore should release host bindings";
		var other = new SwfAvm2Runtime(null);
		bindings.push({owner: other.globalObject(), kind: "audio", key: "foreign"});
		rejected = false;
		try runtime.captureSnapshot() catch (_:Dynamic) rejected = true;
		if (!rejected) throw "Cross-VM resource binding accepted";
		other.dispose();
		runtime.dispose();
		Sys.println("[PASS] host resource serialization, restore order, PCM, repeated rollback and validation");
	}

	static function main():Void {
		var runtime = new SwfAvm2Runtime(null);
		var context = new SwfAvm2UiContext(runtime);
		if (context.stageObj == null || context.displayHost == null || context.stageObj.uiPeer.containerNode != context.stageRoot)
			throw "headless display fallback was not initialized";
		var node = context.displayHost.createRoot(null);
		if (node == null) throw "headless display host did not create a root";
		node.dispose();
		if (SwfAvm2ResourcePaths.normalize("./folder/../movie.swf?rev=1#frame") != "movie.swf")
			throw "default resource path normalization mismatch";
		context.dispose();
		runtime.dispose();
		testRollback();
		Sys.println("[PASS] optional host capabilities provide a stable headless display fallback");
	}
}
