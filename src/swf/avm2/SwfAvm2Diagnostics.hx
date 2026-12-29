package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Per-VM telemetry sink and bounded samples of ABC dispatch. Never invoke AS3 on an incomplete VM frame. */
@:avm2Aliases("flash.profiler","Telemetry")
@:avm2Aliases("flash.trace","Trace")
@:avm2Aliases("flash.sampler","Sample","NewObjectSample")
@:access(swf.avm2.SwfAvm2Runtime)
@:allow(swf.avm2.SwfAvm2Sampler)
class SwfAvm2Diagnostics {
	static inline var LIMIT = 2048;
	public var watchAllocations(default,null) = false;
	public var watchMethods(default,null) = false;
	public var onMetric:Null<(String,Dynamic,Null<Float>)->Void>;
	public var onTrace:Null<String->Void>;
	final commands:Map<String,SwfAvm2Function> = [];
	final counts:Map<Int,Int> = [];
	final samples:Array<SwfAvm2Record> = [];
	var sampling = false;
	var internal = false;
	var notified = false;
	var callback:SwfAvm2Function;
	var listener:SwfAvm2Function;
	var pending = 0;
	var inCallback = false;
	var fileLevel = 0;
	var listenerLevel = 0;
	final start = haxe.Timer.stamp();

	public function new() {}

	function update() {
		watchMethods = sampling || fileLevel > 0 || (listenerLevel > 0 && listener != null);
		watchAllocations = sampling && internal && samples.length < LIMIT;
	}

	function clear() {
		samples.resize(0);
		counts.clear();
		notified = false;
		update();
	}

	public function dispose() {
		onTrace = null;
		onMetric = null;
		listener = callback = null;
		sampling = false;
		fileLevel = listenerLevel = 0;
		commands.clear();
		clear();
	}

	public function traceRoots(enqueue:Dynamic->Void) {
		if (listener != null) enqueue(listener);
		if (callback != null) enqueue(callback);
		for (handler in commands) enqueue(handler);
		for (sample in samples) enqueue(sample);
	}

	public function command(name:String,value:Dynamic):Bool {
		var fn = commands.get(name);
		if (fn == null) return false;
		fn.call([value]);
		return true;
	}

	@:avm2Getter("flash.profiler.Telemetry.connected")
	public static function connected(rt:SwfAvm2Runtime):Bool return rt.diagnostics.onMetric != null;

	@:avm2Getter("flash.profiler.Telemetry.spanMarker")
	public static function marker(rt:SwfAvm2Runtime):Float return (haxe.Timer.stamp()-rt.diagnostics.start)*1000000.;

	@:avm2Static("flash.profiler.Telemetry.sendMetric")
	public static function metric(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		if (connected(rt)) rt.diagnostics.onMetric(AS.toString(a[0]),a[1],null);
		return null;
	}

	@:avm2Static("flash.profiler.Telemetry.sendSpanMetric")
	public static function span(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		if (connected(rt)) rt.diagnostics.onMetric(AS.toString(a[0]),a.length > 2 ? a[2] : null,Math.max(0.,marker(rt)-AS.toNumber(a[1])));
		return null;
	}

	@:avm2Static("flash.profiler.Telemetry.registerCommandHandler")
	public static function register(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool {
		var name = AS.toString(a[0]), fn = Std.downcast(a[1],SwfAvm2Function);
		if (fn == null || name == "" || rt.diagnostics.commands.exists(name)) return false;
		rt.diagnostics.commands.set(name,fn);
		return true;
	}

	@:avm2Static("flash.profiler.Telemetry.unregisterCommandHandler")
	public static function remove(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool return rt.diagnostics.commands.remove(AS.toString(a[0]));

	@:avm2Getter("flash.trace.Trace.OFF")
	public static function traceOFF(rt:SwfAvm2Runtime):Int return 0;
	@:avm2Getter("flash.trace.Trace.METHODS")
	public static function traceMETHODS(rt:SwfAvm2Runtime):Int return 1;
	@:avm2Getter("flash.trace.Trace.METHODS_WITH_ARGS")
	public static function traceMETHODS_WITH_ARGS(rt:SwfAvm2Runtime):Int return 2;
	@:avm2Getter("flash.trace.Trace.METHODS_AND_LINES")
	public static function traceMETHODS_AND_LINES(rt:SwfAvm2Runtime):Int return 3;
	@:avm2Getter("flash.trace.Trace.METHODS_AND_LINES_WITH_ARGS")
	public static function traceMETHODS_AND_LINES_WITH_ARGS(rt:SwfAvm2Runtime):Int return 4;
	@:avm2Getter("flash.trace.Trace.FILE")
	public static function traceFILE(rt:SwfAvm2Runtime):Int return 1;
	@:avm2Getter("flash.trace.Trace.LISTENER")
	public static function traceLISTENER(rt:SwfAvm2Runtime):Int return 2;

	@:avm2Static("flash.trace.Trace.getLevel")
	public static function getLevel(rt:SwfAvm2Runtime,a:Array<Dynamic>):Int
		return a.length > 0 && AS.toInt32(a[0]) == 1 ? rt.diagnostics.fileLevel : rt.diagnostics.listenerLevel;

	@:avm2Static("flash.trace.Trace.setLevel")
	public static function setLevel(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var n = AS.toInt32(a[0]), target = a.length > 1 ? AS.toInt32(a[1]) : 2, d = rt.diagnostics;
		if (n < 0 || n > 4 || (target != 1 && target != 2)) rt.throwAvmError("ArgumentError","Invalid trace level or target",2004);
		if (target == 1) d.fileLevel = n; else d.listenerLevel = n;
		d.update();
		return null;
	}

	@:avm2Static("flash.trace.Trace.getListener")
	public static function getListener(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic return rt.diagnostics.listener;

	@:avm2Static("flash.trace.Trace.setListener")
	public static function setListener(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		rt.diagnostics.listener = Std.downcast(a[0],SwfAvm2Function);
		rt.diagnostics.update();
		return null;
	}

	function notify(rt:SwfAvm2Runtime,fn:SwfAvm2Function,args:Array<Dynamic>,isSample:Bool) {
		if (rt.uiContext == null || pending >= 256 || inCallback) return;
		pending++;
		rt.uiContext.enqueueAsync(() -> {
			pending--;
			if ((isSample ? callback : listener) != fn) return;
			inCallback = true;
			try fn.call(args) catch (error:Dynamic) {
				inCallback = false;
				throw error;
			}
			inCallback = false;
		},fn.owner);
	}

	function sample(rt:SwfAvm2Runtime,unit:Int,name:String,?obj:SwfAvm2Object) {
		var row = new SwfAvm2Record(), stack:Array<Dynamic> = [];
		if (name != null) stack.push(rt.constructNative("flash.sampler.StackFrame",[name,unit]));
		var f = rt.current;
		while (f != null && stack.length < 16) {
			stack.push(rt.constructNative("flash.sampler.StackFrame",[rt.module.methodName(f.unitIndex,f.bodyIndex),f.unitIndex]));
			f = f.previous;
		}
		row.tagTypes(obj == null ? ["Sample","flash.sampler.Sample"] :
			["NewObjectSample","flash.sampler.NewObjectSample","Sample","flash.sampler.Sample"]);
		row.values.set("time",marker(rt));
		row.values.set("stack",stack);
		if (obj != null) {
			row.values.set("id",obj.objId);
			row.values.set("type",rt.classObjects.get(obj.className));
			row.values.set("size",SwfAvm2Sampler.size(rt,[obj]));
		}
		samples.push(row);
		if (!notified && callback != null && samples.length >= (LIMIT*3 >> 2)) {
			notified = true;
			notify(rt,callback,[],true);
		}
		if (samples.length >= LIMIT) update();
	}

	public function allocated(rt:SwfAvm2Runtime,obj:SwfAvm2Object) {
		if (!inCallback) sample(rt,0,null,obj);
	}

	public function enter(rt:SwfAvm2Runtime,unit:Int,method:Int,id:Int,base:Int,n:Int) {
		if (inCallback) return;
		if (sampling) counts.set(id,(counts.get(id) ?? 0)+1);
		var tracing = fileLevel > 0 || (listenerLevel > 0 && listener != null);
		if (!tracing && samples.length >= LIMIT) return;
		var name = rt.module.methodName(unit,method);
		if (sampling && samples.length < LIMIT) sample(rt,unit,name);
		if (!tracing) return;
		var args = "";
		if (listenerLevel == 2 || listenerLevel == 4 || fileLevel == 2 || fileLevel == 4) {
			var parts = [];
			for (i in 0...(n > 16 ? 16 : n)) {
				var v = rt.boxAt(base+i);
				parts.push(v == null || Std.isOfType(v,String) || Std.isOfType(v,Float) || Std.isOfType(v,Bool)
					? AS.toString(v).substr(0,128) : "[object]");
			}
			args = parts.join(",");
		}
		if (fileLevel > 0) {
			var line = name + "(" + (fileLevel == 2 || fileLevel == 4 ? args : "") + ")";
			if (onTrace != null) onTrace(line); else trace(line);
		}
		if (listener != null && listenerLevel > 0)
			notify(rt,listener,["",0,name,listenerLevel == 2 || listenerLevel == 4 ? args : ""],false);
	}
}
