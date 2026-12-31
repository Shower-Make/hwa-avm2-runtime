package swf.avm2;

import haxe.io.Bytes;
import swf.SwfDisplayHost;

/** Resource operations supplied by an AVM2 host. */
typedef SwfAvm2ResourceHost = {
	function normalizePath(rawPath:String):String;
	function readBytes(path:String):Null<Bytes>;
	function readText(path:String):Null<String>;
	function exists(path:String):Bool;
	function isDirectory(path:String):Bool;
	function fileSize(path:String):Null<Int>;
	function moveFile(source:String, destination:String):Bool;
	function deleteFile(path:String):Bool;
	function writeTextAtomic(path:String, text:String):Bool;
	function savesDirectory():Null<String>;
	/** Optional binary-safe counterparts used by AIR FileStream. */
	@:optional function writeBytesAtomic(path:String, bytes:Bytes):Bool;
	@:optional function listDirectory(path:String):Array<String>;
	@:optional function createDirectory(path:String):Bool;
	@:optional function deleteDirectory(path:String, recursive:Bool):Bool;
};

/** Audio operations supplied by an AVM2 host. */
typedef SwfAvm2MediaHost = {
	function playPcm(pcm:SwfAvm2Pcm, start:Float, loops:Int, volume:Float):Null<Void->Void>;
	function playSound(path:String, loops:Int, volume:Float):Null<Void->Void>;
	function stopAllSounds():Void;
	@:optional function hasMultiChannelAudio(type:String):Bool;
};

/** Optional font lookup supplied by a platform host. */
typedef SwfAvm2FontHost = {
	function hasDeviceFont(name:String, style:String):Bool;
	@:optional function registerEmbeddedFont(bytes:Bytes, name:String):Bool;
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
	public var display:Null<SwfDisplayHost>;
	public var resources:Null<SwfAvm2ResourceHost>;
	public var media:Null<SwfAvm2MediaHost>;
	public var fonts:Null<SwfAvm2FontHost>;
	public var video:Null<SwfAvm2VideoHost>;

	public function new(?resources:SwfAvm2ResourceHost, ?media:SwfAvm2MediaHost, ?fonts:SwfAvm2FontHost,
			?video:SwfAvm2VideoHost, ?display:SwfDisplayHost) {
		this.display = display;
		this.resources = resources;
		this.media = media;
		this.fonts = fonts;
		this.video = video;
	}

	public static function fallback(?readBytes:String->Null<Bytes>):SwfAvm2HostCapabilities {
		return new SwfAvm2HostCapabilities({
			normalizePath: raw -> SwfAvm2ResourcePaths.normalize(raw),
			readBytes: path -> readBytes == null ? null : readBytes(path),
			readText: path -> {
				#if sys
				try return sys.io.File.getContent(path) catch (_:Dynamic) return null;
				#else
				return null;
				#end
			},
			exists: path -> {
				#if sys
				return sys.FileSystem.exists(path);
				#else
				return false;
				#end
			},
			isDirectory: path -> {
				#if sys
				return sys.FileSystem.exists(path) && sys.FileSystem.isDirectory(path);
				#else
				return false;
				#end
			},
			fileSize: path -> {
				#if sys
				try {
					if (sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path))
						return sys.FileSystem.stat(path).size;
				} catch (_:Dynamic) {}
				return null;
				#else
				return null;
				#end
			},
			moveFile: (source, destination) -> {
				#if sys
				try {
					sys.FileSystem.rename(source, destination);
					return true;
				} catch (_:Dynamic) return false;
				#else
				return false;
				#end
			},
			deleteFile: path -> {
				#if sys
				try {
					if (sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path)) sys.FileSystem.deleteFile(path);
					return true;
				} catch (_:Dynamic) return false;
				#else
				return true;
				#end
			},
			writeTextAtomic: (path, text) -> writeTextAtomic(path, text),
			writeBytesAtomic: (path, bytes) -> writeBytesAtomic(path, bytes),
			listDirectory: path -> {
				#if sys
				try return sys.FileSystem.readDirectory(path) catch (_:Dynamic) return [];
				#else
				return [];
				#end
			},
			createDirectory: path -> {
				#if sys
				try {
					if (!sys.FileSystem.exists(path)) sys.FileSystem.createDirectory(path);
					return sys.FileSystem.exists(path) && sys.FileSystem.isDirectory(path);
				} catch (_:Dynamic) return false;
				#else
				return false;
				#end
			},
			deleteDirectory: (path, recursive) -> {
				#if sys
				if (recursive) return false;
				try {
					if (!sys.FileSystem.exists(path)) return true;
					if (!sys.FileSystem.isDirectory(path) || sys.FileSystem.readDirectory(path).length != 0) return false;
					sys.FileSystem.deleteDirectory(path);
					return true;
				} catch (_:Dynamic) return false;
				#else
				return !recursive;
				#end
			},
			savesDirectory: () -> "saves"
		});

	}

	static function writeTextAtomic(path:String, text:String):Bool {
		return writeBytesAtomic(path, Bytes.ofString(text));
	}

	static function writeBytesAtomic(path:String, bytes:Bytes):Bool {
		#if sys
		try {
			var dir = haxe.io.Path.directory(path);
			if (!sys.FileSystem.exists(dir)) sys.FileSystem.createDirectory(dir);
			var tmp = path + ".tmp";
			var backup = path + ".previous";
			sys.io.File.saveBytes(tmp, bytes);
			if (sys.FileSystem.exists(path)) {
				if (sys.FileSystem.isDirectory(path) || sys.FileSystem.exists(backup)) return false;
				sys.FileSystem.rename(path, backup);
				try sys.FileSystem.rename(tmp, path) catch (error:Dynamic) {
					sys.FileSystem.rename(backup, path);
					throw error;
				}
				sys.FileSystem.deleteFile(backup);
			} else {
				sys.FileSystem.rename(tmp, path);
			}
			return true;
		} catch (_:Dynamic) return false;
		#else
		return false;
		#end
	}
}
