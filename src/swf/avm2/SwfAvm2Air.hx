package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2HostCapabilities.SwfAvm2ResourceHost;

/**
 * Small, deterministic AIR compatibility layer for 2D applications.
 *
 * NativeApplication is a per-runtime singleton. File exposes the standard AIR
 * directory objects and safe path operations through the resource capability.
 * It deliberately has no process spawning, native window, or Stage3D behavior.
 */
@:access(swf.avm2.SwfAvm2Runtime)
@:avm2Aliases("flash.filesystem", "FileMode")
@:avm2String("flash.filesystem.FileMode.READ", "read")
@:avm2String("flash.filesystem.FileMode.WRITE", "write")
@:avm2String("flash.filesystem.FileMode.APPEND", "append")
@:avm2String("flash.filesystem.FileMode.UPDATE", "update")
class SwfAvm2Air {
    @:avm2Getter("flash.desktop.NativeApplication.nativeApplication")
    public static function nativeApplication(rt:SwfAvm2Runtime):SwfAvm2Object {
        if (rt.desktop.nativeApplication == null)
            rt.desktop.nativeApplication = rt.constructNative("flash.desktop.NativeApplication", []);
        return rt.desktop.nativeApplication;
    }

    @:avm2Peer("flash.desktop.NativeApplication", "PK_DISPATCHER")
    public static function initNativeApplication(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
        var obj = p.owner;
        var rt = obj.runtime;
        obj.setDynPropBoxed("autoExit", true);
        obj.setDynPropBoxed("executeInBackground", false);
        obj.setDynPropBoxed("startAtLogin", false);
        obj.setDynPropBoxed("activeWindow", null);
        obj.setDynPropBoxed("applicationDescriptor", null);
        obj.setDynPropBoxed("applicationID", "hwa.avm2");
        obj.setDynPropBoxed("publisherID", "");
        obj.setDynPropBoxed("runtimeVersion", "AIR 0");
        obj.setDynPropBoxed("openedWindows", []);
        obj.setDynPropBoxed("icon", null);
        obj.setDynPropBoxed("menu", null);
        obj.setDynPropBoxed("idleThreshold", 0);
        obj.setDynPropBoxed("timeSinceLastUserInput", 0.0);
        obj.setDynPropBoxed("supportsDefaultApplication", false);
        obj.setDynPropBoxed("supportsMenu", false);
        obj.setDynPropBoxed("supportsSystemTrayIcon", false);
        obj.setDynPropBoxed("exit", new SwfAvm2Function(rt, obj, null, args -> {
            rt.playback.requestExit(args != null && args.length > 0 ? AS.toInt32(args[0]) : 0);
            return null;
        }));
        obj.setDynPropBoxed("activate", new SwfAvm2Function(rt, obj, null, _ -> null));
        obj.setDynPropBoxed("clearClipboard", new SwfAvm2Function(rt, obj, null, _ -> {
            var clear = Std.downcast(SwfAvm2Desktop.general(rt).read("clear"), SwfAvm2Function);
            if (clear != null) clear.call([]);
            return null;
        }));
    }

    @:avm2Static("flash.desktop.NativeApplication.exit")
    public static function staticExit(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
        rt.playback.requestExit(args != null && args.length > 0 ? AS.toInt32(args[0]) : 0);
        return null;
    }

    @:avm2Getter("flash.filesystem.File.applicationDirectory")
    public static function applicationDirectory(rt:SwfAvm2Runtime):SwfAvm2Record
        return makeFile(rt, ".");

    @:avm2Getter("flash.filesystem.File.applicationStorageDirectory")
    public static function applicationStorageDirectory(rt:SwfAvm2Runtime):SwfAvm2Record {
        var root = resources(rt).savesDirectory();
        return makeFile(rt, root == null || root == "" ? "saves" : root);
    }

    @:avm2Getter("flash.filesystem.File.documentsDirectory")
    public static function documentsDirectory(rt:SwfAvm2Runtime):SwfAvm2Record
        return makeFile(rt, "documents");

    @:avm2Getter("flash.filesystem.File.desktopDirectory")
    public static function desktopDirectory(rt:SwfAvm2Runtime):SwfAvm2Record
        return makeFile(rt, "desktop");

    @:avm2Getter("flash.filesystem.File.cacheDirectory")
    public static function cacheDirectory(rt:SwfAvm2Runtime):SwfAvm2Record
        return makeFile(rt, "cache");

    @:avm2Static("flash.filesystem.File.getRootDirectories")
    public static function rootDirectories(rt:SwfAvm2Runtime, _:Array<Dynamic>):Array<Dynamic>
        return [applicationDirectory(rt)];

    @:avm2Factory("flash.filesystem.File")
    public static function fileFactory(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
        var path = args != null && args.length > 0 && args[0] != null ? AS.toString(args[0]) : ".";
        return makeFile(rt, path);
    }

    @:avm2Factory("flash.filesystem.FileFilter")
    public static function fileFilterFactory(_:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
        var filter = new SwfAvm2Record();
        filter.tagTypes(["FileFilter", "flash.filesystem.FileFilter"]);
        filter.values.set("description", args != null && args.length > 0 && args[0] != null ? AS.toString(args[0]) : "");
        filter.values.set("extension", args != null && args.length > 1 ? args[1] : null);
        filter.values.set("macType", args != null && args.length > 2 ? args[2] : null);
        return filter;
    }

    @:avm2Factory("flash.filesystem.FileStream")
    public static function fileStreamFactory(rt:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Record
        return new SwfAvm2AirFileStream(rt);

    @:avm2Factory("flash.display.NativeWindowInitOptions")
    public static function nativeWindowOptions(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
        var options = new SwfAvm2Record();
        options.tagTypes(["NativeWindowInitOptions", "flash.display.NativeWindowInitOptions"]);
        options.values.set("systemChrome", args.length > 0 && args[0] != null ? args[0] : "standard");
        options.values.set("type", args.length > 1 && args[1] != null ? args[1] : "normal");
        options.values.set("transparent", args.length > 2 && AS.truthy(args[2]));
        options.values.set("resizable", args.length > 3 ? AS.truthy(args[3]) : true);
        options.values.set("maximizable", args.length > 4 ? AS.truthy(args[4]) : true);
        options.values.set("minimizable", args.length > 5 ? AS.truthy(args[5]) : true);
        options.values.set("renderMode", args.length > 6 && args[6] != null ? args[6] : "auto");
        return options;
    }

    @:avm2Factory("flash.display.NativeWindow")
    public static function nativeWindow(rt:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Record
        return new SwfAvm2HeadlessWindow(rt);

    @:avm2Getter("flash.display.NativeWindow.isSupported")
    public static function nativeWindowSupported(_:SwfAvm2Runtime):Bool return false;

    @:avm2Getter("flash.system.Capabilities.hasAudio")
    public static function hasAudio(rt:SwfAvm2Runtime):Bool
        return rt.uiContext != null && rt.uiContext.capabilities.media != null;

    static function resources(rt:SwfAvm2Runtime):SwfAvm2ResourceHost {
        var provided = rt.uiContext != null ? rt.uiContext.capabilities.resources : null;
        return provided != null ? provided : SwfAvm2HostCapabilities.fallback().resources;
    }

    static function makeFile(rt:SwfAvm2Runtime, raw:String):SwfAvm2Record {
        var fs = resources(rt);
        var source = raw == null || raw == "" ? "." : raw;
        var path = fs.normalizePath(source);
        if (path == "" && (source == "." || source == "./")) path = ".";
        return new SwfAvm2AirFile(rt, path, fs);
    }
}

private class SwfAvm2AirFile extends SwfAvm2Record {
    public final path:String;
    final rt:SwfAvm2Runtime;
    final fs:SwfAvm2ResourceHost;

    public function new(rt:SwfAvm2Runtime, path:String, fs:SwfAvm2ResourceHost) {
        super(); this.rt = rt; this.path = path; this.fs = fs;
        tagTypes(["File", "flash.filesystem.File"]);
        values.set("nativePath", path);
        values.set("url", path.indexOf("://") >= 0 ? path : "file:///" + path);
        values.set("name", haxe.io.Path.withoutDirectory(path));
        values.set("extension", haxe.io.Path.extension(path));
        read = function(name:String):Dynamic {
            return switch (name) {
                case "exists": fs.exists(path);
                case "isDirectory": fs.isDirectory(path);
                case "size": fs.fileSize(path) ?? 0;
                default: null;
            };
        };
        var parentPath = haxe.io.Path.directory(path);
        values.set("parent", parentPath == "" || parentPath == path ? null : make(rt, fs, parentPath));
        values.set("resolvePath", new SwfAvm2Function(rt, null, null, a -> {
            var child = a != null && a.length > 0 ? AS.toString(a[0]) : "";
            var absolute = StringTools.startsWith(child, "/") || (child.length > 1 && child.charAt(1) == ":") || child.indexOf("://") >= 0;
            var full = absolute ? child : (path == "" ? child : path + "/" + child);
            return SwfAvm2AirFile.make(rt, fs, full);
        }));
        values.set("deleteFile", new SwfAvm2Function(rt, null, null, _ -> { fs.deleteFile(path); return null; }));
        values.set("deleteDirectory", new SwfAvm2Function(rt, null, null, a -> {
            if (fs.deleteDirectory != null) fs.deleteDirectory(path, a != null && a.length > 0 && AS.truthy(a[0]));
            return null;
        }));
        values.set("getDirectoryListing", new SwfAvm2Function(rt, null, null, _ -> {
            if (fs.listDirectory == null || !fs.isDirectory(path)) return [];
            return [for (name in fs.listDirectory(path)) make(rt, fs, path + "/" + name)];
        }));
        values.set("createDirectory", new SwfAvm2Function(rt, null, null, _ -> {
            if (fs.createDirectory != null) fs.createDirectory(path);
            return null;
        }));
    }

    public static function make(rt:SwfAvm2Runtime, fs:SwfAvm2ResourceHost, raw:String):SwfAvm2AirFile
        return new SwfAvm2AirFile(rt, fs.normalizePath(raw), fs);
}

private class SwfAvm2AirFileStream extends SwfAvm2Record {
    final rt:SwfAvm2Runtime;
    var bytes:Bytes = Bytes.alloc(0);
    var pos:Int = 0;
    var path:String = "";
    var fs:SwfAvm2ResourceHost;
    var opened:Bool = false;
    var writable:Bool = false;

    public function new(rt:SwfAvm2Runtime) {
        super(); this.rt = rt;
        var provided = rt.uiContext != null ? rt.uiContext.capabilities.resources : null;
        this.fs = provided != null ? provided : SwfAvm2HostCapabilities.fallback().resources;
        tagTypes(["FileStream", "flash.filesystem.FileStream"]);
        values.set("position", 0.0); values.set("endian", "bigEndian"); values.set("objectEncoding", 3);
        values.set("bytesAvailable", 0); values.set("length", 0); values.set("isOpen", false);
        values.set("open", new SwfAvm2Function(rt, null, null, a -> { open(a); return null; }));
        // Hosts without an asynchronous resource service complete openAsync
        // synchronously while retaining the AIR method surface.
        values.set("openAsync", new SwfAvm2Function(rt, null, null, a -> { open(a); return null; }));
        values.set("close", new SwfAvm2Function(rt, null, null, _ -> { close(); return null; }));
        values.set("flush", new SwfAvm2Function(rt, null, null, _ -> { flush(); return null; }));
        for (method in ["readBoolean", "writeBoolean", "readByte", "readUnsignedByte", "writeByte", "readShort", "readUnsignedShort", "writeShort",
                "readInt", "readUnsignedInt", "writeInt", "writeUnsignedInt", "readFloat", "writeFloat", "readDouble", "writeDouble",
                "readUTF", "writeUTF", "readUTFBytes", "writeUTFBytes", "readMultiByte", "writeMultiByte", "readBytes", "writeBytes",
                "readObject", "writeObject"]) {
            var methodName = method;
            values.set(methodName, new SwfAvm2Function(rt, null, null, a -> invoke(methodName, a)));
        }
        read = function(name:String):Dynamic {
            return switch (name) {
                case "position": pos * 1.0;
                case "length": bytes.length * 1.0;
                case "bytesAvailable": Math.max(0, bytes.length - pos);
                case "isOpen": opened;
                default: null;
            };
        };
        write = function(name:String, value:Dynamic):Bool {
            switch (name) {
                case "position": pos = Std.int(Math.max(0, AS.toNumber(value))); sync(); return true;
                case "endian": values.set(name, AS.toString(value)); return true;
                case "objectEncoding": values.set(name, AS.toInt32(value)); return true;
                default: return false;
            }
        };
    }

    function open(a:Array<Dynamic>):Void {
        var file = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2AirFile) : null;
        path = fs.normalizePath(file == null ? (a != null && a.length > 0 ? AS.toString(a[0]) : "") : file.path);
        var mode = a != null && a.length > 1 ? AS.toString(a[1]) : "read";
        if (opened) close();
        if (mode != "read" && mode != "write" && mode != "append" && mode != "update")
            rt.throwAvmError("ArgumentError", "Invalid FileMode", 2008);
        var exists = fs.exists(path) && !fs.isDirectory(path);
        if (mode == "read" && !exists) rt.throwAvmError("IOError", "File does not exist", 2038);
        if ((mode == "read" || mode == "append" || mode == "update") && exists) {
            var contents = fs.readBytes(path);
            if (contents == null) rt.throwAvmError("IOError", "File could not be read", 2038);
            bytes = contents;
        } else {
            bytes = Bytes.alloc(0);
        }
        writable = mode != "read";
        opened = true;
        pos = mode == "append" ? bytes.length : 0;
        sync();
    }
    function invoke(method:String, args:Array<Dynamic>):Dynamic {
        if (!opened) rt.throwAvmError("IllegalOperationError", "FileStream is not open", 2176);
        var ba = SwfAvm2ByteArray.fromBytes(rt, bytes);
        ba.position = pos;
        ba.littleEndian = AS.toString(values.get("endian")) == "littleEndian";
        ba.objectEncoding = AS.toInt32(values.get("objectEncoding"));
        var callArgs = args == null ? [] : args;
        var result:Dynamic;
        if (method == "readObject") result = SwfAvm2Amf.readObject(ba);
        else if (method == "writeObject") {
            SwfAvm2Amf.writeObject(ba, callArgs.length > 0 ? callArgs[0] : null);
            result = null;
        } else {
            var fn = Reflect.field(ba, method);
            if (fn == null) return null;
            result = Reflect.callMethod(ba, fn, callArgs);
        }
        pos = ba.position;
        if (StringTools.startsWith(method, "write"))
            bytes = ba.toExactBytes();
        sync();
        return result;
    }

    function flush():Void {
        if (!opened || !writable || path == "") return;
        var saved = false;
        if (fs.writeBytesAtomic != null) saved = fs.writeBytesAtomic(path, bytes);
        else {
            // Older hosts expose text-only persistence. Never silently corrupt
            // binary data when such a host is used.
            var text = bytes.toString();
            var encoded = Bytes.ofString(text);
            var exact = encoded.length == bytes.length;
            if (exact) for (i in 0...bytes.length) if (encoded.get(i) != bytes.get(i)) { exact = false; break; }
            if (exact) saved = fs.writeTextAtomic(path, text);
        }
        if (!saved) rt.throwAvmError("IOError", "File could not be written", 2038);
    }

    function close():Void {
        if (opened && writable) flush();
        opened = false;
        writable = false;
        sync();
    }

    function sync():Void {
        values.set("position", pos * 1.0);
        values.set("length", bytes.length * 1.0);
        values.set("bytesAvailable", Math.max(0, bytes.length - pos));
        values.set("isOpen", opened);
    }
}

/** AIR window calls remain local and inert in the renderer-neutral runtime. */
private class SwfAvm2HeadlessWindow extends SwfAvm2Record {
    public function new(rt:SwfAvm2Runtime) {
        super();
        tagTypes(["NativeWindow", "flash.display.NativeWindow"]);
        values.set("visible", false);
        values.set("closed", false);
        values.set("active", false);
        values.set("displayState", "normal");
        values.set("title", "");
        values.set("opacity", 1.0);
        values.set("alwaysInFront", false);
        values.set("transparent", false);
        values.set("stage", null);
        values.set("bounds", AS.construct("Rectangle", [0, 0, 0, 0], rt));
        for (name in ["activate", "maximize", "minimize", "restore", "orderToFront", "orderToBack", "startMove", "startResize"])
            values.set(name, new SwfAvm2Function(rt, null, null, _ -> null));
        values.set("close", new SwfAvm2Function(rt, null, null, _ -> {
            values.set("closed", true);
            values.set("visible", false);
            return null;
        }));
    }
}
