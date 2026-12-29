package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** One input registry per runtime. A host feeds a coherent sample for each device. */
@:avm2String("flash.events.GameInputEvent.DEVICE_ADDED","deviceAdded")
@:avm2String("flash.events.GameInputEvent.DEVICE_REMOVED","deviceRemoved")
@:avm2String("flash.events.GameInputEvent.DEVICE_UNUSABLE","deviceUnusable")
@:avm2Peer("flash.ui.GameInputControl","PK_DISPATCHER")
class SwfAvm2GameInput {
	final devices:Array<InputDevice> = [];
	final observers:Array<SwfAvm2UiPeer> = [];
	public final cursors:Map<String, SwfAvm2Record> = [];
	public var onCursor:Null<(String,Null<SwfAvm2Record>)->Void>;
	public var supported = false;

	public function new() {}

	public function traceRoots(enqueue:Dynamic->Void) {
		for (d in devices) enqueue(d);
		for (c in cursors) enqueue(c);
		for (p in observers) if (!p.owner.disposed && (p.hasDirectListeners("deviceAdded") ||
			p.hasDirectListeners("deviceRemoved") || p.hasDirectListeners("deviceUnusable"))) enqueue(p.owner);
	}

	public function dispose() {
		for (d in devices) d.stop();
		observers.resize(0);
		devices.resize(0);
		cursors.clear();
		onCursor = null;
	}

	public function removeObserver(p:SwfAvm2UiPeer) {
		if (observers.length > 0) observers.remove(p);
	}

	@:avm2Event("GameInputEvent")
	public static function event(fields:Map<String,Dynamic>,a:Array<Dynamic>) {
		fields.set("device",a.length > 3 ? a[3] : null);
	}

	@:avm2Peer("flash.ui.GameInput","PK_DISPATCHER")
	public static function listen(p:SwfAvm2UiPeer, a:Array<Dynamic>) {
		var hub = p.owner.runtime.gameInput;
		if (!hub.observers.contains(p)) hub.observers.push(p);
		if (p.ctx != null) for (d in hub.devices.copy()) p.ctx.enqueueAsync(() -> {
			if (!p.owner.disposed && hub.devices.contains(d)) deliver(p,"deviceAdded",d);
		},p.owner);
	}

	static function deliver(p:SwfAvm2UiPeer, type:String, device:InputDevice) {
		if (p.owner.disposed || !p.hasDirectListeners(type)) return;
		p.dispatchEventObject(p.owner.runtime.constructNative("flash.events.GameInputEvent",[type,false,false,device]));
	}

	public function connect(rt:SwfAvm2Runtime, id:String, name:String, axes:Array<String>, buttons:Array<String>):Void {
		if (id == "" || axes.length+buttons.length > 1024) throw "Invalid controller";
		for (d in devices) if (d.values.get("id") == id) throw "Controller already registered";
		var ids = axes.concat(buttons), seen:Map<String,Bool> = [];
		for (key in ids) {
			if (key == "" || seen.exists(key)) throw "Invalid control ID";
			seen.set(key,true);
		}
		var d:InputDevice = rt.constructNative("flash.ui.GameInputDevice",[]);
		d.values.set("id",id);
		d.values.set("name",name);
		for (i => key in ids) {
			var ctrl:SwfAvm2Object = rt.constructNative("flash.ui.GameInputControl",[]);
			ctrl.setDynPropBoxed("id",key);
			ctrl.setDynPropBoxed("minValue",i < axes.length ? -1.0 : 0.0);
			ctrl.setDynPropBoxed("maxValue",1.0);
			ctrl.setDynPropBoxed("value",0.0);
			ctrl.setDynPropBoxed("device",d);
			d.controls.push(ctrl);
		}
		d.values.set("numControls",d.controls.length);
		supported = true;
		devices.push(d);
		for (p in observers.copy()) deliver(p,"deviceAdded",d);
	}

	public function disconnect(id:String):Bool {
		for (d in devices) if (d.values.get("id") == id) {
			devices.remove(d);
			d.values.set("enabled",false);
			d.stop();
			for (p in observers.copy()) deliver(p,"deviceRemoved",d);
			return true;
		}
		return false;
	}

	public function sample(id:String, values:Array<Float>, milliseconds:Float):Void {
		for (d in devices) if (d.values.get("id") == id && AS.truthy(d.values.get("enabled"))) {
			if (values.length != d.controls.length) throw "Controller sample length mismatch";
			var changed = [];
			for (i => c in d.controls) {
				var v = Math.max(AS.toNumber(c.get("minValue")),Math.min(1.,values[i]));
				if (Math.isFinite(v) && v != c.get("value")) {
					c.setDynPropBoxed("value",v);
					changed.push(c);
				}
			}
			d.record(milliseconds);
			for (c in changed) if (c.uiPeer.hasDirectListeners("change"))
				c.uiPeer.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("change",false,false));
		}
	}

	@:avm2Getter("flash.ui.GameInput.numDevices")
	public static function count(rt:SwfAvm2Runtime):Dynamic return rt.gameInput.devices.length;

	@:avm2Getter("flash.ui.GameInput.isSupported")
	public static function available(rt:SwfAvm2Runtime):Dynamic return rt.gameInput.supported;

	@:avm2Static("flash.ui.GameInput.getDeviceAt")
	public static function at(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var i = AS.toInt32(a[0]);
		if (i < 0 || i >= rt.gameInput.devices.length) rt.throwAvmError("RangeError","Invalid device index",2006);
		return rt.gameInput.devices[i];
	}

	@:avm2Getter("flash.ui.GameInputDevice.MAX_BUFFER_SIZE")
	public static function maxBuffer(rt:SwfAvm2Runtime):Dynamic return InputDevice.LIMIT;

	@:avm2Factory("flash.ui.GameInputDevice")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record return new InputDevice();

	@:avm2Method("flash.ui.GameInputDevice.getControlAt",0)
	@:avm2Method("flash.ui.GameInputDevice.startCachingSamples",1)
	@:avm2Method("flash.ui.GameInputDevice.stopCachingSamples",2)
	@:avm2Method("flash.ui.GameInputDevice.getCachedSamples",3)
	public static function bind(rt:SwfAvm2Runtime,r:SwfAvm2Record,op:Int):SwfAvm2Function {
		var d:InputDevice = cast r;
		return new SwfAvm2Function(rt,null,null,function(a):Dynamic {
			switch op {
				case 0:
					var i = AS.toInt32(a[0]);
					if (i < 0 || i >= d.controls.length) rt.throwAvmError("RangeError","Invalid control index",2006);
					return d.controls[i];
				case 1: d.start(rt,AS.toInt32(a[0]),Std.downcast(a[1],SwfAvm2Vector));
				case 2: d.stop();
				case 3: return d.readSamples(rt,Std.downcast(a[0],SwfAvm2ByteArray),a.length > 1 && AS.truthy(a[1]));
			}
			return null;
		});
	}

	@:avm2Factory("flash.ui.MouseCursorData")
	public static function cursor(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["MouseCursorData","flash.ui.MouseCursorData"]);
		r.values.set("data",null);
		r.values.set("hotSpot",SwfAvm2Geometry.point(0,0));
		r.values.set("frameRate",0.);
		return r;
	}

	@:avm2Static("flash.ui.Mouse.registerCursor")
	public static function register(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var name = AS.toString(a[0]), r = Std.downcast(a[1],SwfAvm2Record);
		var frames = r == null ? null : Std.downcast(r.values.get("data"),SwfAvm2Vector);
		if (name == "" || frames == null || frames.getLength() == 0)
			rt.throwAvmError("ArgumentError","Missing cursor frames",2004);
		for (item in frames.items) {
			var obj = Std.downcast(item,SwfAvm2Object);
			if (obj == null || obj.uiPeer == null || obj.uiPeer.bmdWidth <= 0 || obj.uiPeer.bmdWidth > 32 ||
				obj.uiPeer.bmdHeight <= 0 || obj.uiPeer.bmdHeight > 32)
				rt.throwAvmError("ArgumentError","Expected cursor bitmap up to 32x32",2004);
		}
		rt.gameInput.cursors.set(name,r);
		if (rt.gameInput.onCursor != null) rt.gameInput.onCursor(name,r);
		return null;
	}

	@:avm2Static("flash.ui.Mouse.unregisterCursor")
	public static function unregister(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var name = AS.toString(a[0]);
		if (rt.gameInput.cursors.remove(name) && rt.gameInput.onCursor != null) rt.gameInput.onCursor(name,null);
		return null;
	}
}

private class InputDevice extends SwfAvm2Record {
	public static inline var LIMIT = 32000;
	public final controls:Array<SwfAvm2Object> = [];
	var selected:Array<SwfAvm2Object> = [];
	var buffer:Array<Float> = [];
	var capacity = 0;
	var head = 0;
	var count = 0;
	var active = false;
	var next = 0.;

	public function new() {
		super();
		tagTypes(["GameInputDevice","flash.ui.GameInputDevice"]);
		values.set("enabled",false);
		values.set("sampleInterval",0);
		values.set("numControls",0);
		values.set("name","");
		values.set("id","");
	}

	override public function traceContents(enqueue:Dynamic->Void) {
		for (c in controls) enqueue(c);
	}

	public function start(rt:SwfAvm2Runtime,n:Int,ids:SwfAvm2Vector) {
		if (ids == null || ids.getLength() < 1 || n < 1 || n > LIMIT/(4*ids.getLength()))
			rt.throwAvmError("RangeError","Invalid sample capacity",2006);
		var byId:Map<String,SwfAvm2Object> = [];
		for (c in controls) byId.set(AS.toString(c.get("id")),c);
		var picked = [];
		for (id in ids.items) {
			var c = byId.get(AS.toString(id));
			if (c == null) rt.throwAvmError("ArgumentError","Unknown control",2004);
			picked.push(c);
		}
		selected = picked;
		capacity = n;
		buffer = [];
		buffer.resize(n*selected.length);
		head = count = 0;
		next = 0.;
		active = true;
	}

	public function stop() active = false;

	public function record(time:Float) {
		if (!active || time < next) return;
		var index = ((head+count)%capacity)*selected.length;
		for (c in selected) buffer[index++] = AS.toNumber(c.get("value"));
		if (count < capacity) count++; else head = (head+1)%capacity;
		next = time + Math.max(0,AS.toInt32(values.get("sampleInterval")));
	}

	public function readSamples(rt:SwfAvm2Runtime,dest:SwfAvm2ByteArray,append:Bool):Int {
		if (dest == null) rt.throwAvmError("TypeError","Expected output buffer",2007);
		var start = append ? dest.byteLength : 0;
		dest.ensureCapacity(start + 4*count*selected.length);
		if (!append) dest.clear();
		dest.position = start;
		for (i in 0...count) {
			var base = ((head+i)%capacity)*selected.length;
			for (j in 0...selected.length) dest.writeFloat(buffer[base+j]);
		}
		var n = count;
		count = head = 0;
		return n;
	}
}
