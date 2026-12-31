package;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2HostCapabilities;
import swf.avm2.SwfAvm2HostCapabilities.SwfAvm2ResourceHost;
import swf.avm2.SwfAvm2PropertyOps;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;

class SwfAvm2FileStreamTest {
	static function call(record:SwfAvm2Record, name:String, args:Array<Dynamic>):Dynamic {
		var fn = Std.downcast(record.values.get(name), SwfAvm2Function);
		if (fn == null) throw 'Missing $name';
		return fn.call(args);
	}

	static function main():Void {
		var files:Map<String, Bytes> = [];
		var directories:Map<String, Bool> = ["root" => true];
		var resources:SwfAvm2ResourceHost = {
			normalizePath: path -> swf.avm2.SwfAvm2ResourcePaths.normalize(path),
			readBytes: path -> files.get(path),
			readText: path -> files.exists(path) ? files.get(path).toString() : null,
			exists: path -> files.exists(path) || directories.exists(path),
			isDirectory: path -> directories.exists(path),
			fileSize: path -> files.exists(path) ? files.get(path).length : null,
			moveFile: (source, destination) -> {
				var content = files.get(source);
				if (content == null) false else { files.set(destination, content); files.remove(source); true; }
			},
			deleteFile: path -> { files.remove(path); true; },
			writeTextAtomic: (path, text) -> { files.set(path, Bytes.ofString(text)); true; },
			savesDirectory: () -> "root/saves",
			writeBytesAtomic: (path, content) -> { files.set(path, content.sub(0, content.length)); true; },
			listDirectory: path -> {
				var prefix = path == "" ? "" : path + "/";
				var result:Array<String> = [];
				function add(path:String):Void {
					if (!StringTools.startsWith(path, prefix)) return;
					var rest = path.substr(prefix.length);
					if (rest != "") {
						var name = rest.split("/")[0];
						if (!result.contains(name)) result.push(name);
					}
				}
				for (name in files.keys()) add(name);
				for (name in directories.keys()) add(name);
				return result;
			},
			createDirectory: path -> { directories.set(path, true); true; },
			deleteDirectory: (path, recursive) -> {
				if (recursive) return false;
				for (name in files.keys()) if (StringTools.startsWith(name, path + "/")) return false;
				for (name in directories.keys()) if (name != path && StringTools.startsWith(name, path + "/")) return false;
				directories.remove(path);
				true;
			}
		};

		var runtime = new SwfAvm2Runtime(null);
		var context = new SwfAvm2UiContext(runtime, new SwfAvm2HostCapabilities(resources));
		runtime.attachUiContext(context);
		files.set("root/input.dat", Bytes.ofHex("7f01"));

		var folder:SwfAvm2Record = runtime.constructNative("flash.filesystem.File", ["root"]);
		var input:SwfAvm2Record = runtime.constructNative("flash.filesystem.File", ["root/input.dat"]);
		if (SwfAvm2PropertyOps.getProperty(runtime, input, "exists") != true || input.values.get("name") != "input.dat") throw "File basics failed";
		if ((cast input.values.get("parent") : SwfAvm2Record).values.get("nativePath") != "root") throw "File.parent failed";
		var entries:Array<Dynamic> = call(folder, "getDirectoryListing", []);
		var foundInput = false;
		for (entry in entries) {
			var listed = Std.downcast(entry, SwfAvm2Record);
			if (listed != null && listed.values.get("nativePath") == "root/input.dat") foundInput = true;
		}
		if (!foundInput) throw "File.getDirectoryListing omitted an existing child";
		var created:SwfAvm2Record = call(folder, "resolvePath", ["new"]);
		call(created, "createDirectory", []);
		if (!directories.exists("root/new")) throw "File.createDirectory did not use the resource host";
		call(created, "deleteDirectory", []);
		if (directories.exists("root/new")) throw "File.deleteDirectory did not use the resource host";

		var reader:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileStream", []);
		call(reader, "open", [input, "read"]);
		if (call(reader, "readUnsignedByte", []) != 0x7f || reader.values.get("bytesAvailable") != 1)
			throw "FileStream byte reads or bytesAvailable failed";
		if (call(reader, "readUnsignedByte", []) != 1) throw "FileStream second byte read failed";
		call(reader, "close", []);
		if (reader.values.get("isOpen") != false) throw "FileStream.close did not clear isOpen";

		var output:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileStream", []);
		var outputFile:SwfAvm2Record = runtime.constructNative("flash.filesystem.File", ["root/output.dat"]);
		call(output, "open", [outputFile, "write"]);
		output.write("endian", "littleEndian");
		call(output, "writeInt", [0x12345678]);
		call(output, "writeUTFBytes", ["OK"]);
		call(output, "close", []);
		if (files.get("root/output.dat").toHex() != "785634124f4b") throw "FileStream binary writes did not persist exactly";
		if (SwfAvm2PropertyOps.getProperty(runtime, outputFile, "exists") != true
			|| SwfAvm2PropertyOps.getProperty(runtime, outputFile, "size") != 6) throw "File metadata did not reflect a completed write";

		var append:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileStream", []);
		call(append, "open", [outputFile, "append"]);
		if (append.values.get("position") != 6.0) throw "FileStream append position was not at EOF";
		call(append, "writeByte", [0xff]);
		call(append, "close", []);
		if (files.get("root/output.dat").toHex() != "785634124f4bff") throw "FileStream append did not preserve existing bytes";

		var objectWriter:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileStream", []);
		var objectFile:SwfAvm2Record = runtime.constructNative("flash.filesystem.File", ["root/object.amf"]);
		call(objectWriter, "open", [objectFile, "write"]);
		call(objectWriter, "writeObject", ["saved value"]);
		call(objectWriter, "close", []);
		var objectReader:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileStream", []);
		call(objectReader, "open", [objectFile, "read"]);
		if (call(objectReader, "readObject", []) != "saved value") throw "FileStream AMF object roundtrip failed";
		call(objectReader, "close", []);

		context.dispose();
		runtime.dispose();
		var fallbackRuntime = new SwfAvm2Runtime(null);
		var appDirectory:SwfAvm2Record = fallbackRuntime.constructNative("flash.filesystem.File", ["."]);
		if (SwfAvm2PropertyOps.getProperty(fallbackRuntime, appDirectory, "exists") != true
			|| SwfAvm2PropertyOps.getProperty(fallbackRuntime, appDirectory, "isDirectory") != true)
			throw "File.applicationDirectory fallback did not represent the current directory";
		fallbackRuntime.dispose();
		Sys.println("[PASS] AIR File path/listing and binary FileStream read/write/append semantics");
	}
}
