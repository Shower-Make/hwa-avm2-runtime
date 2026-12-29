package swf.avm2;

import haxe.io.Bytes;
import tools.AssetPaths;

/** Resource operations supplied by an AVM2 host. */
typedef SwfAvm2ResourceHost = {
	function normalizePath(rawPath:String):String;
	function readBytes(path:String):Null<Bytes>;
	function savesDirectory():Null<String>;
};

/** Audio operations supplied by an AVM2 host. */
typedef SwfAvm2MediaHost = {
	function playPcm(pcm:SwfAvm2Pcm, start:Float, loops:Int, volume:Float):Null<Void->Void>;
	function playSound(path:String, loops:Int, volume:Float):Null<Void->Void>;
	function stopAllSounds():Void;
};

/** Optional font lookup supplied by a platform host. */
typedef SwfAvm2FontHost = {
	function hasDeviceFont(name:String, style:String):Bool;
};

/** Optional video attachment supplied by a platform host. */
typedef SwfAvm2VideoHost = {
	function attachStream(peer:SwfAvm2UiPeer, stream:Dynamic):Void;
	function clearStream(peer:SwfAvm2UiPeer):Void;
};

/**
	 * Optional host capabilities for resources and media.
	 *
	 * AVM2 keeps the API and deterministic fallback behavior. A project can
	 * provide these callbacks without changing the VM or linking a renderer or
	 * audio device into the runtime.
	 */
class SwfAvm2HostCapabilities {
	public var resources:Null<SwfAvm2ResourceHost>;
	public var media:Null<SwfAvm2MediaHost>;
	public var fonts:Null<SwfAvm2FontHost>;
	public var video:Null<SwfAvm2VideoHost>;

	public function new(?resources:SwfAvm2ResourceHost, ?media:SwfAvm2MediaHost, ?fonts:SwfAvm2FontHost,
			?video:SwfAvm2VideoHost) {
		this.resources = resources;
		this.media = media;
		this.fonts = fonts;
		this.video = video;
	}

	public static function fallback(?readBytes:String->Null<Bytes>):SwfAvm2HostCapabilities {
		return new SwfAvm2HostCapabilities({
			normalizePath: raw -> AssetPaths.normalize(raw),
			readBytes: path -> readBytes == null ? null : readBytes(path),
			savesDirectory: () -> AssetPaths.resolveSavesDir()
		});
	}
}
