package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Flash system security/IME/workers, concurrent mutex/condition, printing, and display AVM1Movie/AVLoader/Stage3D bindings. */
@:access(swf.avm2.SwfAvm2Runtime)
@:access(swf.avm2.SwfAvm2UiPeer)
@:avm2Aliases("flash.system", "Security", "IME")
class SwfAvm2SystemConcurrency {
	// --- flash.system.Security ---
	@:avm2Getter("flash.system.Security.sandboxType")
	public static function sandboxType(_:SwfAvm2Runtime):String return "remote";

	@:avm2Getter("flash.system.Security.pageDomain")
	public static function pageDomain(rt:SwfAvm2Runtime):String return rt.network.localDomain;

	@:avm2Static("flash.system.Security.allowDomain")
	public static function allowDomain(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		if (a != null) for (v in a) if (v != null) {
			var d = AS.toString(v);
			if (!rt.network.allowedDomains.contains(d)) rt.network.allowedDomains.push(d);
		}
		return null;
	}

	@:avm2Static("flash.system.Security.allowInsecureDomain")
	public static function allowInsecureDomain(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		if (a != null) for (v in a) if (v != null) {
			var d = AS.toString(v);
			if (!rt.network.allowedInsecureDomains.contains(d)) rt.network.allowedInsecureDomains.push(d);
		}
		return null;
	}

	@:avm2Static("flash.system.Security.loadPolicyFile")
	public static function loadPolicyFile(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		if (a != null && a.length > 0 && a[0] != null) {
			var url = AS.toString(a[0]);
			if (!rt.network.policyFiles.contains(url)) rt.network.policyFiles.push(url);
		}
		return null;
	}

	@:avm2Static("flash.system.Security.showSettings")
	public static function showSettings(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	// --- flash.system.IME ---
	@:avm2Getter("flash.system.IME.enabled")
	@:avm2Getter("flash.system.IME.isSupported")
	public static function imeFalse(_:SwfAvm2Runtime):Bool return false;

	@:avm2Getter("flash.system.IME.conversionMode")
	public static function imeMode(_:SwfAvm2Runtime):String return "ALPHANUMERIC_HALF";

	@:avm2Static("flash.system.IME.compositionAbandoned")
	public static function imeAbandoned(rt:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic {
		rt.network.imeComposition = "";
		return null;
	}

	@:avm2Static("flash.system.IME.compositionSelectionChanged")
	public static function imeSelectionChanged(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Static("flash.system.IME.doConversion")
	public static function imeDoConversion(_:SwfAvm2Runtime, _:Array<Dynamic>):Dynamic return null;

	@:avm2Static("flash.system.IME.setCompositionString")
	public static function imeSetComposition(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		rt.network.imeComposition = a != null && a.length > 0 && a[0] != null ? AS.toString(a[0]) : "";
		return null;
	}

	// --- flash.system.MessageChannel ---
	@:avm2Peer("flash.system.MessageChannel", "PK_DISPATCHER")
	public static function createMessageChannel(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var queue:Array<Dynamic> = [];
		var closed = false;

		obj.setDynPropBoxed("state", "open");
		obj.setDynPropBoxed("messageAvailable", false);

		obj.setDynPropBoxed("send", new SwfAvm2Function(rt, obj, null, args -> {
			if (closed) rt.throwAvmError("IOError", "MessageChannel is closed", 2030);
			var val = args != null && args.length > 0 ? args[0] : null;
			queue.push(val);
			obj.setDynPropBoxed("messageAvailable", true);
			if (p.hasDirectListeners("channelMessage"))
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("channelMessage", false, false));
			return null;
		}));
		obj.setDynPropBoxed("receive", new SwfAvm2Function(rt, obj, null, _ -> {
			if (queue.length == 0) return null;
			var val = queue.shift();
			obj.setDynPropBoxed("messageAvailable", queue.length > 0);
			return val;
		}));
		obj.setDynPropBoxed("close", new SwfAvm2Function(rt, obj, null, _ -> {
			closed = true;
			obj.setDynPropBoxed("state", "closed");
			return null;
		}));
	}

	// --- flash.system.Worker & WorkerDomain ---
	@:avm2Getter("flash.system.Worker.isSupported")
	@:avm2Getter("flash.system.WorkerDomain.isSupported")
	// The primordial worker and local message queues do not run a second VM.
	public static function workerSupported(_:SwfAvm2Runtime):Bool return false;

	@:avm2Getter("flash.system.Worker.current")
	public static function currentWorker(rt:SwfAvm2Runtime):SwfAvm2Object {
		if (rt.network.primordialWorker == null || rt.network.primordialWorker.disposed) {
			var w:SwfAvm2Object = rt.constructNative("flash.system.Worker", []);
			w.setDynPropBoxed("isPrimordial", true);
			w.setDynPropBoxed("state", "running");
			rt.network.primordialWorker = w;
			if (!rt.network.workers.contains(w)) rt.network.workers.push(w);
		}
		return rt.network.primordialWorker;
	}

	@:avm2Peer("flash.system.Worker", "PK_DISPATCHER")
	public static function createWorker(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var sharedProps = new Map<String, Dynamic>();

		obj.setDynPropBoxed("isPrimordial", false);
		obj.setDynPropBoxed("state", "new");

		obj.setDynPropBoxed("setSharedProperty", new SwfAvm2Function(rt, obj, null, args -> {
			if (args == null || args.length == 0 || args[0] == null)
				rt.throwAvmError("ArgumentError", "Shared property key cannot be null", 2007);
			var key = AS.toString(args[0]);
			var val = args.length > 1 ? args[1] : SwfAvm2Undefined.VALUE;
			if (SwfAvm2Undefined.is(val)) sharedProps.remove(key);
			else sharedProps.set(key, val);
			return null;
		}));
		obj.setDynPropBoxed("getSharedProperty", new SwfAvm2Function(rt, obj, null, args -> {
			if (args == null || args.length == 0 || args[0] == null) return SwfAvm2Undefined.VALUE;
			var key = AS.toString(args[0]);
			return sharedProps.exists(key) ? sharedProps.get(key) : SwfAvm2Undefined.VALUE;
		}));
		obj.setDynPropBoxed("createMessageChannel", new SwfAvm2Function(rt, obj, null, args -> {
			var recv = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Object) : null;
			if (recv == null) rt.throwAvmError("ArgumentError", "Receiver Worker must be non-null", 2007);
			return rt.constructNative("flash.system.MessageChannel", []);
		}));
		obj.setDynPropBoxed("start", new SwfAvm2Function(rt, obj, null, _ -> {
			if (obj.get("isPrimordial") == true)
				rt.throwAvmError("IllegalOperationError", "Cannot start primordial worker", 3716);
			rt.throwAvmError("IllegalOperationError", "Background workers are unavailable on this host", 2012);
			return null;
		}));
		obj.setDynPropBoxed("terminate", new SwfAvm2Function(rt, obj, null, _ -> {
			if (obj.get("isPrimordial") == true) return false;
			var wasRunning = obj.get("state") == "running";
			obj.setDynPropBoxed("state", "terminated");
			rt.network.workers.remove(obj);
			if (wasRunning && p.hasDirectListeners("workerState"))
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("workerState", false, false));
			return wasRunning;
		}));
	}

	@:avm2Getter("flash.system.WorkerDomain.current")
	public static function currentWorkerDomain(rt:SwfAvm2Runtime):SwfAvm2Record {
		if (rt.network.workerDomain == null)
			rt.network.workerDomain = rt.constructNative("flash.system.WorkerDomain", []);
		return rt.network.workerDomain;
	}

	@:avm2Factory("flash.system.WorkerDomain")
	public static function workerDomainFactory(rt:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Record {
		currentWorker(rt);
		return new SwfAvm2Record().tagTypes(["WorkerDomain", "flash.system.WorkerDomain"]);
	}

	@:avm2Method("flash.system.WorkerDomain.createWorker")
	public static function wdCreateWorker(rt:SwfAvm2Runtime, _:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, args -> {
			var swfBytes = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2ByteArray) : null;
			if (swfBytes == null) rt.throwAvmError("ArgumentError", "WorkerDomain.createWorker expects ByteArray", 2007);
			var w:SwfAvm2Object = rt.constructNative("flash.system.Worker", []);
			w.setDynPropBoxed("__swfLength", swfBytes.byteLength);
			return w;
		});
	}

	@:avm2Method("flash.system.WorkerDomain.listWorkers")
	public static function wdListWorkers(rt:SwfAvm2Runtime, _:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt, null, null, _ -> {
			currentWorker(rt);
			var alive = [for (w in rt.network.workers) if (w != null && !w.disposed && w.get("state") == "running") w];
			var vec = new SwfAvm2Vector(rt, "flash.system.Worker", alive.length, false);
			for (i in 0...alive.length) vec.setAt(i, alive[i]);
			return vec;
		});
	}

	@:avm2Peer("flash.system.SystemUpdater", "PK_DISPATCHER")
	public static function createSystemUpdater(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var rt = p.owner.runtime;
		var active = false;
		p.owner.setDynPropBoxed("update", new SwfAvm2Function(rt, p.owner, null, _ -> {
			active = true;
			p.enqueuePeerAsync(() -> {
				if (!active || p.owner.disposed) return;
				active = false;
				p.dispatchEventObject(SwfAvm2UiPeer.makeEventRecord("cancel", false, false));
			});
			return null;
		}));
		p.owner.setDynPropBoxed("cancel", new SwfAvm2Function(rt, p.owner, null, _ -> {
			active = false;
			return null;
		}));
	}

	// --- flash.concurrent.Mutex & Condition ---
	@:avm2Getter("flash.concurrent.Mutex.isSupported")
	@:avm2Getter("flash.concurrent.Condition.isSupported")
	public static function concurrencySupported(_:SwfAvm2Runtime):Bool return false;

	@:avm2Factory("flash.concurrent.Mutex")
	public static function mutexFactory(_:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["Mutex", "flash.concurrent.Mutex"]);
		r.values.set("__depth", 0);
		return r;
	}

	@:avm2Method("flash.concurrent.Mutex.lock")
	public static function mutexLock(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			r.values.set("__depth", AS.toInt32(r.values.get("__depth")) + 1);
			return null;
		});

	@:avm2Method("flash.concurrent.Mutex.tryLock")
	public static function mutexTryLock(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			r.values.set("__depth", AS.toInt32(r.values.get("__depth")) + 1);
			return true;
		});

	@:avm2Method("flash.concurrent.Mutex.unlock")
	public static function mutexUnlock(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			var d = AS.toInt32(r.values.get("__depth"));
			if (d <= 0) rt.throwAvmError("IllegalOperationError", "Mutex is not locked", 1520);
			r.values.set("__depth", d - 1);
			return null;
		});

	@:avm2Factory("flash.concurrent.Condition")
	public static function conditionFactory(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record {
		var mtx = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Record) : null;
		if (mtx == null) mtx = mutexFactory(rt, []);
		else if (!mtx.matchesTaggedType("Mutex"))
			rt.throwAvmError("TypeError", "Condition requires a Mutex", 1034);
		var r = new SwfAvm2Record().tagTypes(["Condition", "flash.concurrent.Condition"]);
		r.values.set("mutex", mtx);
		r.values.set("__signals", 0);
		return r;
	}

	@:avm2Method("flash.concurrent.Condition.wait")
	public static function condWait(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, a -> {
			var mtx = Std.downcast(r.values.get("mutex"), SwfAvm2Record);
			if (mtx == null || AS.toInt32(mtx.values.get("__depth")) <= 0)
				rt.throwAvmError("IllegalOperationError", "Condition.wait requires locked Mutex", 1520);
			// There is no concurrent notifier. Never report a successful wake-up
			// or block the VM thread waiting for one.
			return false;
		});

	@:avm2Method("flash.concurrent.Condition.notify")
	public static function condNotify(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			r.values.set("__signals", AS.toInt32(r.values.get("__signals")) + 1);
			return null;
		});

	@:avm2Method("flash.concurrent.Condition.notifyAll")
	public static function condNotifyAll(rt:SwfAvm2Runtime, r:SwfAvm2Record):SwfAvm2Function
		return new SwfAvm2Function(rt, null, null, _ -> {
			r.values.set("__signals", AS.toInt32(r.values.get("__signals")) + 1);
			return null;
		});

	// --- flash.printing.PrintJob ---
	@:avm2Getter("flash.printing.PrintJob.isSupported")
	public static function printSupported(_:SwfAvm2Runtime):Bool return false;

	@:avm2Peer("flash.printing.PrintJob", "PK_DISPATCHER")
	public static function createPrintJob(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var started = false;
		var pages = 0;

		obj.setDynPropBoxed("pageWidth", 576);
		obj.setDynPropBoxed("pageHeight", 756);
		obj.setDynPropBoxed("paperWidth", 612);
		obj.setDynPropBoxed("paperHeight", 792);
		obj.setDynPropBoxed("orientation", "portrait");

		obj.setDynPropBoxed("start", new SwfAvm2Function(rt, obj, null, _ -> {
			started = true;
			pages = 0;
			return true;
		}));
		obj.setDynPropBoxed("addPage", new SwfAvm2Function(rt, obj, null, args -> {
			if (!started) rt.throwAvmError("Error", "PrintJob.start must be called before addPage", 2057);
			if (args == null || args.length == 0 || args[0] == null)
				rt.throwAvmError("TypeError", "PrintJob.addPage requires Sprite", 2007);
			pages++;
			obj.setDynPropBoxed("pagesAdded", pages);
			return null;
		}));
		obj.setDynPropBoxed("send", new SwfAvm2Function(rt, obj, null, _ -> {
			started = false;
			return null;
		}));
	}

	// --- flash.display.AVLoader, AVM1Movie, Stage3D ---
	@:avm2Peer("flash.display.AVLoader", "PK_LOADER")
	public static function createAVLoader(_:SwfAvm2UiPeer, _:Array<Dynamic>):Void {}

	@:avm2Peer("flash.display.AVM1Movie", "PK_DISPLAY")
	public static function createAVM1Movie(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		var callbacks = new Map<String, SwfAvm2Function>();
		obj.setDynPropBoxed("addCallback", new SwfAvm2Function(rt, obj, null, args -> {
			if (args != null && args.length >= 2 && args[0] != null) {
				var name = AS.toString(args[0]);
				var fn = Std.downcast(args[1], SwfAvm2Function);
				if (fn == null) callbacks.remove(name);
				else callbacks.set(name, fn);
			}
			return null;
		}));
		obj.setDynPropBoxed("call", new SwfAvm2Function(rt, obj, null, args -> {
			if (args == null || args.length == 0 || args[0] == null) return null;
			var fn = callbacks.get(AS.toString(args[0]));
			return fn != null ? fn.call(args.slice(1)) : null;
		}));
	}

	@:avm2Peer("flash.display.Stage3D", "PK_DISPATCHER")
	public static function createStage3D(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		var obj = p.owner;
		var rt = obj.runtime;
		obj.setDynPropBoxed("x", 0.0);
		obj.setDynPropBoxed("y", 0.0);
		obj.setDynPropBoxed("visible", true);
		obj.setDynPropBoxed("context3D", null);

		function failAsync():Dynamic {
			p.enqueuePeerAsync(() -> {
				if (obj.disposed) return;
				var ev = SwfAvm2UiPeer.makeEventRecord("error", false, false, ["ErrorEvent", "flash.events.ErrorEvent"]);
				ev.values.set("text", "Context3D not available in headless 2D backend");
				ev.values.set("errorID", 3702);
				p.dispatchEventObject(ev);
			});
			return null;
		}
		obj.setDynPropBoxed("requestContext3D", new SwfAvm2Function(rt, obj, null, _ -> failAsync()));
		obj.setDynPropBoxed("requestContext3DMatchingProfiles", new SwfAvm2Function(rt, obj, null, _ -> failAsync()));
	}
}
