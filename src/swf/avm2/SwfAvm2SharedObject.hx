package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import tools.AssetPaths;
import haxe.io.Bytes;

/** Existing JSON save format. Bulk operations are restricted to records opened by this context. */
class SwfAvm2SharedObject extends SwfAvm2Record {
	final data = new SwfAvm2Record();
	final path:String;
	final dirty:Map<String,Bool> = [];
	var queued = false;
	var written = false;

	public static function filePath(rawName:String,?root:String):String {
		var safe = rawName == null || rawName == "" ? "default" : rawName;
		var name = ~/[^a-zA-Z0-9_.-]/g.replace(safe,"_");
		name = ~/^\.+/.replace(name,"");
		if (name == "") name = "default";
		return (root ?? AssetPaths.resolveSavesDir())+"/"+name+".json";
	}

	static function local(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool {
		var address = a.length > 0 && a[0] != null ? AS.toString(a[0]) : "";
		return address == "" || address == "/" || address == "file:///" || address == rt.network.localDomain;
	}

	@:avm2Static("flash.net.SharedObject.getDiskUsage")
	public static function usage(rt:SwfAvm2Runtime,a:Array<Dynamic>):Float {
		var bytes = 0.;
		#if sys
		var ctx = rt.uiContext;
		if (ctx != null && local(rt,a)) {
			var seen:Map<String,Bool> = [];
			for (item in ctx.sharedObjects) {
				var rec = Std.downcast(item,SwfAvm2SharedObject);
				if (rec == null || seen.exists(rec.path)) continue;
				seen.set(rec.path,true);
				try if (!sys.FileSystem.isDirectory(rec.path)) bytes += sys.FileSystem.stat(rec.path).size catch (_:Dynamic) {}
			}
		}
		#end
		return bytes;
	}

	@:avm2Static("flash.net.SharedObject.deleteAll")
	public static function deleteAll(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int {
		var errors = 0, ctx = rt.uiContext;
		if (ctx != null && local(rt,a)) for (item in ctx.sharedObjects) {
			var rec = Std.downcast(item,SwfAvm2SharedObject);
			// A query or getLocal alone must never authorize removing an existing user save.
			if (rec != null && rec.written && !rec.erase()) errors++;
		}
		return errors;
	}

	public static function getLocal(rt:SwfAvm2Runtime,name:String):SwfAvm2Record {
		var ctx = rt.uiContext;
		if (ctx != null && ctx.sharedObjects.exists(name)) return ctx.sharedObjects.get(name);
		var so = new SwfAvm2SharedObject(rt,filePath(name,ctx == null ? null : ctx.sharedObjectDirectory));
		if (ctx != null) ctx.sharedObjects.set(name,so);
		return so;
	}

	function new(rt:SwfAvm2Runtime,file:String) {
		super();
		path = file;
		tagTypes(["SharedObject","flash.net.SharedObject"]);
		#if sys
		try {
			if (!sys.FileSystem.exists(path) && sys.FileSystem.exists(path+".previous") && !sys.FileSystem.isDirectory(path+".previous"))
				sys.FileSystem.rename(path+".previous",path);
			if (sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path)) {
				var old = Std.downcast(SwfAvm2Json.parse(sys.io.File.getContent(path)),SwfAvm2Record);
				if (old != null) for (k => v in old.values) if (k != SwfAvm2Record.TYPES_TAG) data.values.set(k,v);
			}
		} catch (err:Dynamic) trace("SharedObject read failed "+Std.string(err));
		#end
		values.set("data",data);
		for (key in ["connect","send"]) values.set(key,new SwfAvm2Function(rt,null,null,_ -> {
			rt.throwAvmError("Error","Remote operation on a local SharedObject",2126);
			return null;
		}));
		read = key -> key == "size" ? Bytes.ofString(SwfAvm2Json.stringify(data,2)).length : null;
		values.set("setProperty",new SwfAvm2Function(rt,null,null,a -> {
			data.values.set(AS.toString(a[0]),a.length > 1 ? a[1] : null);
			return null;
		}));
		values.set("setDirty",new SwfAvm2Function(rt,null,null,a -> {
			var key = AS.toString(a[0]);
			dirty.set(key,true);
			if (!queued && rt.uiContext != null) {
				queued = true;
				rt.uiContext.enqueueAsync(() -> {
					queued = false;
					if (dirty.iterator().hasNext()) flush();
				});
			}
			return null;
		}));
		values.set("flush",new SwfAvm2Function(rt,null,null,_ -> flush()));
		values.set("clear",new SwfAvm2Function(rt,null,null,_ -> { erase(); return null; }));
		values.set("close",new SwfAvm2Function(rt,null,null,_ -> {
			if (dirty.iterator().hasNext()) flush();
			return null;
		}));
	}

	function erase():Bool {
		#if sys
		try {
			if (sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path)) sys.FileSystem.deleteFile(path);
		} catch (_:Dynamic) return false;
		#end
		dirty.clear();
		data.values.clear();
		written = false;
		return true;
	}

	function flush():String {
		#if sys
		try {
			var dir = haxe.io.Path.directory(path);
			if (!sys.FileSystem.exists(dir)) sys.FileSystem.createDirectory(dir);
			var json = SwfAvm2Json.stringify(data,2);
			var tmp = path+".tmp", backup = path+".previous";
			sys.io.File.saveContent(tmp,json);
			if (sys.FileSystem.exists(path)) {
				// HashLink on Windows cannot rename over an existing file.
				if (sys.FileSystem.isDirectory(path) || sys.FileSystem.exists(backup)) return "pending";
				sys.FileSystem.rename(path,backup);
				try sys.FileSystem.rename(tmp,path) catch (e:Dynamic) {
					sys.FileSystem.rename(backup,path);
					throw e;
				}
				sys.FileSystem.deleteFile(backup);
			} else sys.FileSystem.rename(tmp,path);
			dirty.clear();
			written = true;
			return "flushed";
		} catch (err:Dynamic) trace("SharedObject write failed "+Std.string(err));
		#end
		return "pending";
	}
}
