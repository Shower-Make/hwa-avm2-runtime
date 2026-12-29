package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAbcModule.AbcClassInfo;

/** AS3 debug helpers use VM traits only. No reflection into host objects or native closures. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2Sampler {
	@:avm2Factory("Namespace")
	public static function namespaceFactory(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var prefix:Dynamic = "";
		var uri:Dynamic = "";
		if (a != null && a.length == 1) {
			var v = a[0];
			var rec = Std.downcast(v, SwfAvm2Record);
			if (rec != null && rec.matchesTaggedType("Namespace")) {
				prefix = rec.values.get("prefix");
				uri = rec.values.get("uri");
			} else if (rec != null && rec.matchesTaggedType("QName")) {
				uri = rec.values.get("uri") ?? "";
				prefix = uri == "" ? "" : SwfAvm2Undefined.VALUE;
			} else {
				uri = v == null || SwfAvm2Undefined.is(v) ? "" : AS.toString(v);
				prefix = uri == "" ? "" : SwfAvm2Undefined.VALUE;
			}
		} else if (a != null && a.length >= 2) {
			var pRaw = a[0];
			var uRaw = a[1];
			uri = AS.toString(uRaw);
			prefix = (pRaw == null || SwfAvm2Undefined.is(pRaw)) ? SwfAvm2Undefined.VALUE : AS.toString(pRaw);
			if (uri == "" && prefix != "" && !SwfAvm2Undefined.is(prefix))
				rt.throwAvmError("TypeError", "Illegal prefix for empty namespace URI", 1098);
		}
		var ns = new SwfAvm2Record().tagTypes(["Namespace"]);
		ns.values.set("prefix", prefix);
		ns.values.set("uri", AS.toString(uri));
		return ns;
	}

	@:avm2Method("Namespace.toString")
	@:avm2Method("Namespace.valueOf")
	public static function namespaceValue(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, _ -> AS.toString(r.values.get("uri")));
	}

	@:avm2Factory("QName")
	public static function qname(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var name:Dynamic = a.length > 0 ? a[a.length-1] : "", uri:Dynamic = a.length > 1 ? a[0] : "";
		var ns0 = a.length > 1 ? Std.downcast(a[0], SwfAvm2Record) : null;
		if (ns0 != null && ns0.matchesTaggedType("Namespace")) uri = ns0.values.get("uri");
		var copy = Std.downcast(name,SwfAvm2Record);
		if (copy != null && copy.matchesTaggedType("QName")) {
			name = copy.values.get("localName");
			if (a.length == 1) uri = copy.values.get("uri");
		}
		var q = new SwfAvm2Record().tagTypes(["QName"]);
		q.values.set("uri",uri == null ? null : AS.toString(uri));
		q.values.set("localName",AS.toString(name));
		return q;
	}

	@:avm2Method("QName.toString")
	public static function display(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var uri = r.values.get("uri");
			return (uri == null ? "*::" : uri == "" ? "" : AS.toString(uri)+"::")+AS.toString(r.values.get("localName"));
		});
	}

	@:avm2Factory("flash.sampler.StackFrame")
	public static function frame(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["StackFrame","flash.sampler.StackFrame"]);
		r.values.set("name",a.length > 0 ? a[0] : "");
		r.values.set("scriptID",a.length > 1 ? a[1] : 0);
		r.values.set("line",0);
		r.values.set("file",null);
		return r;
	}

	@:avm2Method("flash.sampler.StackFrame.toString")
	public static function print(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var file = r.values.get("file");
			return AS.toString(r.values.get("name")) + "()" + (file == null || file == "" ? "" :
				"["+AS.toString(file)+":"+AS.toString(r.values.get("line"))+"]");
		});
	}

	@:avm2Function("flash.sampler.clearSamples")
	public static function clear(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.clear();
		return null;
	}
	@:avm2Function("flash.sampler.startSampling")
	public static function start(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.sampling = true;
		rt.diagnostics.update();
		return null;
	}
	@:avm2Function("flash.sampler.pauseSampling")
	public static function pause(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.sampling = false;
		rt.diagnostics.update();
		return null;
	}
	@:avm2Function("flash.sampler.stopSampling")
	public static function stop(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		pause(rt,a);
		return clear(rt,a);
	}
	@:avm2Function("flash.sampler.sampleInternalAllocs",1)
	public static function allocs(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.internal = AS.truthy(a[0]);
		rt.diagnostics.update();
		return null;
	}
	@:avm2Function("flash.sampler.setSamplerCallback",1)
	public static function callback(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.callback = Std.downcast(a[0],SwfAvm2Function);
		return null;
	}
	@:avm2Function("flash.sampler.getSampleCount")
	public static function count(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int return rt.diagnostics.samples.length;

	@:avm2Function("flash.sampler.getSamples")
	public static function samples(rt:SwfAvm2Runtime,a:Array<Dynamic>):Array<Dynamic> return cast rt.diagnostics.samples.copy();

	@:avm2Function("flash.sampler.getSavedThis",1)
	public static function receiver(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var fn = Std.downcast(a[0],SwfAvm2Function);
		return fn == null || fn.runtime != rt ? null : fn.owner;
	}

	@:avm2Function("flash.sampler.getLexicalScopes",1)
	public static function scopes(rt:SwfAvm2Runtime,a:Array<Dynamic>):Array<Dynamic> {
		var fn = Std.downcast(a[0],SwfAvm2Function);
		if (fn == null || fn.runtime != rt) return null;
		return [for (entry in fn.capturedScopes) entry.value];
	}

	static function info(obj:Dynamic):AbcClassInfo {
		if (Std.isOfType(obj,SwfAvm2Class)) return (cast obj:SwfAvm2Class).classInfo;
		if (Std.isOfType(obj,SwfAvm2Object)) return (cast obj:SwfAvm2Object).classInfo;
		return null;
	}

	static function calls(rt:SwfAvm2Runtime,a:Array<Dynamic>,kind:Int):Int {
		var c = info(a[0]);
		if (c == null) return -1;
		var q = Std.downcast(a[1],SwfAvm2Record);
		var name = q == null ? AS.toString(a[1]) : AS.toString(q.values.get("localName"));
		var stat = Std.isOfType(a[0],SwfAvm2Class);
		var methods = switch kind {
			case 1: stat ? c.staticGetters : c.getters;
			case 2: stat ? c.staticSetters : c.setters;
			default: stat ? c.staticMethods : c.methods;
		}
		var mt = methods.get(name);
		if (mt == null) return -1;
		var body = rt.module.getDecodedBody(mt.unitIndex,mt.methodIndex);
		if (body == null) return -1;
		return rt.diagnostics.counts.get(body.globalBodyId) ?? 0;
	}

	@:avm2Function("flash.sampler.getInvocationCount",2)
	public static function methods(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int return calls(rt,a,0);
	@:avm2Function("flash.sampler.getGetterInvocationCount",2)
	public static function getters(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int return calls(rt,a,1);
	@:avm2Function("flash.sampler.getSetterInvocationCount",2)
	public static function setters(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int return calls(rt,a,2);
	@:avm2Function("flash.sampler.isGetterSetter",2)
	public static function accessor(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool return calls(rt,a,1) >= 0 || calls(rt,a,2) >= 0;

	@:avm2Function("flash.sampler.getMemberNames",1)
	public static function names(rt:SwfAvm2Runtime,a:Array<Dynamic>):Array<Dynamic> {
		var all:Map<String,Bool> = [], c = info(a[0]);
		if (c != null) {
			var stat = Std.isOfType(a[0],SwfAvm2Class) && !(a.length > 1 && AS.truthy(a[1]));
			for (map in (stat ? [c.staticMethods,c.staticGetters,c.staticSetters] : [c.methods,c.getters,c.setters]))
				for (k in map.keys()) all.set(k,true);
			for (k in (stat ? c.staticSlotsByName : c.slotsByName).keys()) all.set(k,true);
		}
		if (Std.isOfType(a[0],SwfAvm2Object)) for (k in (cast a[0]:SwfAvm2Object).dynPropKeys()) all.set(k,true);
		if (Std.isOfType(a[0],SwfAvm2Record)) for (k in (cast a[0]:SwfAvm2Record).values.keys())
			if (k != SwfAvm2Record.TYPES_TAG) all.set(k,true);
		var sorted = [for (k in all.keys()) k];
		sorted.sort(Reflect.compare);
		return [for (k in sorted) rt.constructNative("QName",[k])];
	}

	/** Haxe strings expose no shared backing substring. Report the owned string. */
	@:avm2Function("flash.sampler.getMasterString",1)
	public static function master(rt:SwfAvm2Runtime,a:Array<Dynamic>):String return a[0] == null ? null : AS.toString(a[0]);

	/** Estimate the shallow VM payload. Never walk arbitrary user object graphs. */
	@:avm2Function("flash.sampler.getSize",1)
	public static function size(rt:SwfAvm2Runtime,a:Array<Dynamic>):Float {
		var v = a[0];
		if (v == null || SwfAvm2Undefined.is(v)) return 0.;
		if (Std.isOfType(v,String)) return 2.*(cast v:String).length;
		if (Std.isOfType(v,SwfAvm2ByteArray)) return (cast v:SwfAvm2ByteArray).byteLength;
		if (Std.isOfType(v,Array)) return 8.*(cast v:Array<Dynamic>).length;
		if (Std.isOfType(v,SwfAvm2Vector)) {
			var vec:SwfAvm2Vector = cast v;
			return (vec.elementTypeName == "int" || vec.elementTypeName == "uint" ? 4. : 8.)*vec.getLength();
		}
		if (Std.isOfType(v,SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast v;
			return 16.+20.*(obj.dynTags.length+obj.slotTags.length);
		}
		if (Std.isOfType(v,SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast v;
			return 16.+20.*(rec.hasRawValues() ? Lambda.count(rec.rawValues()) : rec.shape.propCount);
		}
		return Std.isOfType(v,Int) || Std.isOfType(v,Bool) ? 4. : 8.;
	}
}
