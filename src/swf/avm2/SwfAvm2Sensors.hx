package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Host-pushed samples. Availability and permission are explicit, separate from subscription. */
@:avm2String("flash.events.AccelerometerEvent.UPDATE","update")
@:avm2String("flash.events.GeolocationEvent.UPDATE","update")
class SwfAvm2Sensors {
	final watchers:Array<{peer:SwfAvm2UiPeer,geo:Bool,delay:Float,next:Float}> = [];
	final supported = [false,false];
	final permitted = [false,false];

	public function new() {}

	public function setAvailable(geo:Bool,available:Bool,allowed:Bool) {
		var i = geo ? 1 : 0;
		supported[i] = available;
		permitted[i] = available && allowed;
		for (w in watchers.copy()) if (w.geo == geo && !w.peer.owner.disposed) {
			w.next = 0;
			var obj = w.peer.owner;
			if (obj.get("muted") != !permitted[i]) {
				obj.setDynPropBoxed("muted",!permitted[i]);
				w.peer.dispatchEventObject(obj.runtime.constructNative("flash.events.StatusEvent",
					["status",false,false,(geo ? "Geolocation." : "Accelerometer.")+(permitted[i] ? "Unmuted" : "Muted"),"status"]));
			}
		}
	}

	public function push(geo:Bool,time:Float,values:Array<Float>) {
		if (!permitted[geo ? 1 : 0] || !Math.isFinite(time) || values.length != (geo ? 7 : 3)) return;
		for (w in watchers.copy()) {
			if (w.geo != geo || time < w.next || w.peer.owner.disposed || !w.peer.hasDirectListeners("update")) continue;
			var rt = w.peer.owner.runtime;
			if (rt.playback.paused) continue;
			w.next = time+w.delay;
			var a:Array<Dynamic> = ["update",false,false];
			if (!geo) a.push(time);
			for (v in values) a.push(v);
			if (geo) a.push(time);
			w.peer.dispatchEventObject(rt.constructNative(geo ? "flash.events.GeolocationEvent" : "flash.events.AccelerometerEvent",a));
		}
	}

	public function traceRoots(enqueue:Dynamic->Void) {
		for (w in watchers) if (!w.peer.owner.disposed && (w.peer.hasDirectListeners("update") || w.peer.hasDirectListeners("status")))
			enqueue(w.peer.owner);
	}

	public function remove(p:SwfAvm2UiPeer) {
		for (w in watchers) if (w.peer == p) { watchers.remove(w); break; }
	}

	public function dispose() watchers.resize(0);

	function subscribe(p:SwfAvm2UiPeer,geo:Bool) {
		var w = {peer:p,geo:geo,delay:0.,next:0.};
		watchers.push(w);
		p.owner.setDynPropBoxed("muted",!permitted[geo ? 1 : 0]);
		var rt = p.owner.runtime;
		p.owner.setDynPropBoxed("setRequestedUpdateInterval",new SwfAvm2Function(rt,p.owner,null,a -> {
			var delay = AS.toNumber(a[0]);
			if (delay < 0 || !Math.isFinite(delay)) rt.throwAvmError("RangeError","Invalid sensor interval",2006);
			w.delay = delay;
			w.next = 0;
			return null;
		}));
	}

	@:avm2Getter("flash.sensors.Accelerometer.isSupported")
	public static function hasAcceleration(rt:SwfAvm2Runtime):Bool return rt.sensors.supported[0];
	@:avm2Getter("flash.sensors.Geolocation.isSupported")
	public static function hasLocation(rt:SwfAvm2Runtime):Bool return rt.sensors.supported[1];

	@:avm2Peer("flash.sensors.Accelerometer","PK_DISPATCHER")
	public static function accelerometer(p:SwfAvm2UiPeer,a:Array<Dynamic>) p.owner.runtime.sensors.subscribe(p,false);
	@:avm2Peer("flash.sensors.Geolocation","PK_DISPATCHER")
	public static function location(p:SwfAvm2UiPeer,a:Array<Dynamic>) p.owner.runtime.sensors.subscribe(p,true);

	@:avm2Event("AccelerometerEvent")
	public static function accelerometerEvent(m:Map<String,Dynamic>,a:Array<Dynamic>) {
		for (i => k in ["timestamp","accelerationX","accelerationY","accelerationZ"]) m.set(k,a.length > i+3 ? AS.toNumber(a[i+3]) : 0.);
	}
	@:avm2Event("GeolocationEvent")
	public static function locationEvent(m:Map<String,Dynamic>,a:Array<Dynamic>) {
		for (i => k in ["latitude","longitude","altitude","horizontalAccuracy","verticalAccuracy","speed","heading","timestamp"])
			m.set(k,a.length > i+3 ? AS.toNumber(a[i+3]) : 0.);
	}
}
