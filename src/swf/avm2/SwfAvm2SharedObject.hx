package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2HostCapabilities.SwfAvm2ResourceHost;
import haxe.io.Bytes;

/** Existing JSON save format. Bulk operations are restricted to records opened by this context. */
class SwfAvm2SharedObject extends SwfAvm2Record {
	final data = new SwfAvm2Record();
	final path:String;
	final resources:SwfAvm2ResourceHost;
	final dirty:Map<String,Bool> = [];
	var queued = false;
	var written = false;

	public static function filePath(rawName:String,?root:String):String {
		var safe = rawName == null || rawName == "" ? "default" : rawName;
		var name = ~/[^a-zA-Z0-9_.-]/g.replace(safe,"_");
		name = ~/^\.+/.replace(name,"");
		if (name == "") name = "default";
		return (root ?? "saves")+"/"+name+".json";
	}

	static function local(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool {
		var address = a.length > 0 && a[0] != null ? AS.toString(a[0]) : "";
		return address == "" || address == "/" || address == "file:///" || address == rt.network.localDomain;
	}

	@:avm2Static("flash.net.SharedObject.getDiskUsage")
	public static function usage(rt:SwfAvm2Runtime,a:Array<Dynamic>):Float {
		var bytes = 0.;
		var ctx = rt.uiContext;
		if (ctx != null && local(rt,a)) {
			var seen:Map<String,Bool> = [];
			for (item in ctx.sharedObjects) {
				var rec = Std.downcast(item,SwfAvm2SharedObject);
				if (rec == null || seen.exists(rec.path)) continue;
				seen.set(rec.path,true);
				var size = rec.resources.fileSize(rec.path);
				if (size != null) bytes += size;
			}
		}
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
		var resources = ctx == null
			? SwfAvm2HostCapabilities.fallback().resources
			: ctx.capabilities.resources;
		var so = new SwfAvm2SharedObject(rt,filePath(name,ctx == null ? null : ctx.sharedObjectDirectory),resources);
		if (ctx != null) ctx.sharedObjects.set(name,so);
		return so;
	}

	function new(rt:SwfAvm2Runtime,file:String,resources:SwfAvm2ResourceHost) {
		super();
		path = file;
		this.resources = resources;
		tagTypes(["SharedObject","flash.net.SharedObject"]);
		try {
			if (!resources.exists(path) && resources.exists(path+".previous") && !resources.isDirectory(path+".previous"))
				resources.moveFile(path+".previous",path);
			if (resources.exists(path) && !resources.isDirectory(path)) {
				var old = Std.downcast(SwfAvm2Json.parse(resources.readText(path)),SwfAvm2Record);
				if (old != null) for (k => v in old.values) if (k != SwfAvm2Record.TYPES_TAG) data.values.set(k,v);
			}
		} catch (err:Dynamic) trace("SharedObject read failed "+Std.string(err));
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
		if (!resources.deleteFile(path)) return false;
		dirty.clear();
		data.values.clear();
		written = false;
		return true;
	}

	function flush():String {
		try {
			var json = SwfAvm2Json.stringify(data,2);
			if (resources.writeTextAtomic(path,json)) {
				dirty.clear();
				written = true;
				return "flushed";
			}
		} catch (err:Dynamic) trace("SharedObject write failed "+Std.string(err));
		return "pending";
	}
}
