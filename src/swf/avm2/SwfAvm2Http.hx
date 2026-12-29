package swf.avm2;

import haxe.io.Bytes;
import swf.avm2.SwfAvm2Builtins as AS;

/** HTTP transport shared by URLLoader, URLStream and sendToURL. Only follow same-origin redirects. */

typedef AsyncHttpJob = {
	var cancelled:Bool;
	var finished:Bool;
	var fireAndForget:Bool;
	var startedAt:Float;
	var deadline:Float;
	var status:Int;
	var okBytes:Null<Bytes>;
	var errMsg:Null<String>;
	var effectiveUrl:Null<String>;
	var reqRecord:Null<SwfAvm2UrlRequest>;
	var owner:Null<SwfAvm2Object>;
	final done:Bytes->Void;
	final error:String->Void;
}

class SwfAvm2Http {
	#if (sys && target.threaded)
	static final _inflightLock = new sys.thread.Mutex();
	static final _inflight:Array<AsyncHttpJob> = [];
	#end
	public static function url(request:Dynamic):String {
		var value = SwfAvm2UiPeer.extractUrlFromRequest(request);
		var req = Std.downcast(request,SwfAvm2Record);
		if (req == null) return value;
		var hash = value.indexOf("#");
		if (hash >= 0) value = value.substr(0,hash);
		if (!post(req)) {
			var data = req.values.get("data"), vars = Std.downcast(data,SwfAvm2Record);
			var query = vars != null && vars.matchesTaggedType("URLVariables") ? SwfAvm2Network.encodeVariables(vars)
				: Std.isOfType(data,String) ? AS.toString(data) : "";
			if (query != "") value += (value.indexOf("?") < 0 ? "?" : "&") + query;
		}
		return value;
	}

	public static function post(req:SwfAvm2Record):Bool
		return req != null && AS.toString(req.values.get("method")).toUpperCase() == "POST";

	static function origin(s:String):String {
		var re = ~/^https?:\/\/[a-z0-9._-]+(:[0-9]+)?(?=[\/?#]|$)/i;
		return re.match(s) ? re.matched(0) : "";
	}

	static function resolve(base:String,location:String):Null<String> {
		var root = origin(base);
		if (root == "" || location == "" || ~/[\r\n\\]/.match(location) || StringTools.startsWith(location,"//")) return null;
		var hash = location.indexOf("#");
		if (hash >= 0) location = location.substr(0,hash);
		if (location.charAt(0) == "/") return root + location;
		if (~/^[a-z][a-z0-9+.-]*:/i.match(location))
			return origin(location).toLowerCase() == root.toLowerCase() ? location : null;
		var path = base.split("?")[0];
		if (location.charAt(0) == "?") return path+location;
		return (path.length == root.length ? root+"/" : path.substring(0,path.lastIndexOf("/")+1)) + location;
	}

	@:avm2Method("flash.net.URLRequest.useRedirectedURL")
	public static function reuse(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,a -> {
			var source = Std.downcast(a[0],SwfAvm2UrlRequest);
			if (source == null) rt.throwAvmError("TypeError","Expected a URLRequest",2007);
			if (source.effectiveUrl == null) return null;
			var value = source.effectiveUrl;
			if (a.length < 2 || !AS.truthy(a[1])) {
				var current = AS.toString(r.values.get("url")), root = origin(current);
				var path = current.substr(root.length);
				value = origin(value)+(StringTools.startsWith(path,"/") ? "" : "/")+path;
			}
			if (a.length >= 4 && a[2] != null && a[3] != null)
				value = @:privateAccess AS.stringReplace(value,a[2],AS.toString(a[3]));
			r.values.set("url",value);
			return null;
		});
	}

	@:avm2Function("flash.net.sendToURL",1)
	public static function send(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var req = Std.downcast(a[0],SwfAvm2UrlRequest);
		if (req == null) rt.throwAvmError("TypeError","Expected a URLRequest",2007);
		var address = url(req);
		if (origin(address) == "") rt.throwAvmError("ArgumentError","Expected an HTTP URL",2004);
		fetchAsync(rt,address,req,_ -> {},_ -> {},null,true);
		return null;
	}


	public static function fetchAsync(rt:Null<SwfAvm2Runtime>, address:String, req:Null<SwfAvm2Record>,
			done:Bytes->Void, error:String->Void, ?owner:SwfAvm2Object, fireAndForget:Bool = false):Null<AsyncHttpJob> {
		#if (sys && target.threaded)
		if (rt == null || rt.uiContext == null) {
			fetch(address, req, done, error);
			return null;
		}
		var record = Std.downcast(req, SwfAvm2UrlRequest);
		if (record != null) record.effectiveUrl = null;
		var sending = post(req);
		var follow = req != null && AS.truthy(req.values.get("followRedirects"));
		var idleMs = req != null && req.values.exists("idleTimeout") && req.values.get("idleTimeout") != null
			? AS.toNumber(req.values.get("idleTimeout")) : 15000.0;
		if (!(idleMs > 0.0)) idleMs = 15000.0;
		var contentType = "";
		var postBytes:Null<Bytes> = null;
		var postText:Null<String> = null;
		if (sending && req != null) {
			var data = req.values.get("data");
			var ba = Std.downcast(data, SwfAvm2ByteArray);
			var vars = Std.downcast(data, SwfAvm2Record);
			contentType = AS.toString(req.values.get("contentType"));
			if (ba != null) postBytes = ba.toExactBytes();
			else postText = vars != null && vars.matchesTaggedType("URLVariables")
				? SwfAvm2Network.encodeVariables(vars) : (data == null ? "" : AS.toString(data));
		}
		var now = haxe.Timer.stamp();
		var job:AsyncHttpJob = {
			cancelled: false,
			finished: false,
			fireAndForget: fireAndForget,
			startedAt: now,
			deadline: now + idleMs * 0.001,
			status: 0,
			okBytes: null,
			errMsg: null,
			effectiveUrl: null,
			reqRecord: record,
			owner: owner,
			done: done,
			error: error
		};
		rt.network.httpJobs.push(job);
		_inflightLock.acquire();
		_inflight.push(job);
		_inflightLock.release();
		var timeoutSec = Math.max(0.05, idleMs * 0.001);
		function transfer():Void {
			var curAddr = address;
			var curSending = sending;
			for (i in 0...6) {
				if (i > 0 && isCancelled(job)) { return; }
				if (~/[\r\n]/.match(curAddr)) { job.errMsg = "Invalid request URL"; return; }
				var http = new haxe.Http(curAddr), st = 0, body:Bytes = null, failed:String = null;
				http.cnxTimeout = timeoutSec;
				http.onStatus = n -> st = n;
				http.onBytes = b -> body = b;
				http.onError = m -> failed = m;
				if (curSending) {
					if (~/[\r\n]/.match(contentType)) { job.errMsg = "Invalid content type"; return; }
					http.setHeader("Content-Type", contentType);
					if (postBytes != null) http.setPostBytes(postBytes);
					else http.setPostData(postText != null ? postText : "");
				}
				inline function normErr(msg:String):String
					return (msg == "Blocked" || msg == "TimedOut") ? "HTTP request timed out" : msg;
				try http.request(curSending) catch (e:Dynamic) { job.errMsg = normErr(Std.string(e)); return; }
				if (isCancelled(job)) { return; }
				job.status = st;
				if (failed != null) { job.errMsg = normErr(failed); return; }
				if (![301,302,303,307,308].contains(st) || !follow) {
					if (i != 0) job.effectiveUrl = curAddr;
					job.okBytes = body;
					return;
				}
				if (i == 5) { job.errMsg = "Too many HTTP redirects"; return; }
				var location = "";
				for (k => v in http.responseHeaders) if (k.toLowerCase() == "location") location = StringTools.trim(v);
				var next = resolve(curAddr, location);
				if (next == null) { job.errMsg = "Invalid or cross-origin HTTP redirect"; return; }
				curAddr = next;
				if (st != 307 && st != 308) curSending = false;
			}
		}
		// Publish the result and unregister the worker together on every exit,
		// including failures before the HTTP client has started.
		function finish():Void {
			_inflightLock.acquire();
			if (job.cancelled) job.okBytes = null;
			job.finished = true;
			_inflight.remove(job);
			_inflightLock.release();
		}
		try {
			sys.thread.Thread.create(() -> {
				try transfer() catch (e:Dynamic) job.errMsg = Std.string(e);
				finish();
			});
		} catch (e:Dynamic) {
			job.errMsg = Std.string(e);
			finish();
		}
		return job;
		#else
		fetch(address, req, done, error);
		return null;
		#end
	}

	// The VM owns the delivery queue. Only the cancellation and completion
	// flags cross threads. Never hold the lock over I/O or a script callback.
	static function isCancelled(job:AsyncHttpJob):Bool {
		#if (sys && target.threaded)
		_inflightLock.acquire();
		#end
		var value = job.cancelled;
		#if (sys && target.threaded)
		_inflightLock.release();
		#end
		return value;
	}

	static function isFinished(job:AsyncHttpJob):Bool {
		#if (sys && target.threaded)
		_inflightLock.acquire();
		#end
		var value = job.finished;
		#if (sys && target.threaded)
		_inflightLock.release();
		#end
		return value;
	}

	public static function cancel(job:AsyncHttpJob):Void {
		#if (sys && target.threaded)
		_inflightLock.acquire();
		#end
		job.cancelled = true;
		if (job.finished) job.okBytes = null;
		#if (sys && target.threaded)
		_inflightLock.release();
		#end
	}

	public static function pumpJobs(rt:SwfAvm2Runtime, jobs:Array<AsyncHttpJob>):Void {
		if (jobs.length == 0) return;
		var now = haxe.Timer.stamp();
		var i = 0;
		var blockedByFastPending = false;
		while (i < jobs.length) {
			var j = jobs[i];
			if (j.cancelled) {
				jobs.splice(i, 1);
				continue;
			}
			var ready = isFinished(j);
			if (!ready && now >= j.deadline) {
				cancel(j);
				jobs.splice(i, 1);
				@:privateAccess rt.runScript("httpTimeout", null, 0, () -> j.error("HTTP request timed out"));
				continue;
			}
			if (!ready) {
				// Preserve deterministic FIFO order for sub-15ms bursts while letting fast jobs bypass slow (>15ms) requests.
				if (now - j.startedAt < 0.015)
					blockedByFastPending = true;
				i++;
				continue;
			}
			if (blockedByFastPending) {
				i++;
				continue;
			}
			jobs.splice(i, 1);
			if (j.effectiveUrl != null && j.reqRecord != null)
				j.reqRecord.effectiveUrl = j.effectiveUrl;
			if (j.errMsg != null)
				@:privateAccess rt.runScript("httpErr", null, 0, () -> j.error(j.errMsg));
			else {
				var bytes = j.okBytes;
				j.okBytes = null;
				@:privateAccess rt.runScript("httpOk", null, 0, () -> j.done(bytes));
			}
		}
	}

	public static function disposeJobs(jobs:Array<AsyncHttpJob>):Void {
		var deadline = haxe.Timer.stamp() + 0.12;
		// Only drain this VM's workers. A slow worker unregisters itself even
		// when its VM was closed or a timeout removed it from the queue.
		for (j in jobs) if (!j.fireAndForget) cancel(j);
		for (j in jobs) {
			while (!isFinished(j) && haxe.Timer.stamp() < deadline) Sys.sleep(0.001);
			if (j.fireAndForget) cancel(j);
		}
		jobs.resize(0);
	}

	public static function fetch(address:String,req:SwfAvm2Record,done:Bytes->Void,error:String->Void) {
		#if sys
		var record = Std.downcast(req,SwfAvm2UrlRequest);
		if (record != null) record.effectiveUrl = null;
		var sending = post(req);
		for (i in 0...6) {
			if (~/[\r\n]/.match(address)) return error("Invalid request URL");
			var http = new haxe.Http(address), status = 0, body:Bytes = null, failed:String = null;
			http.onStatus = n -> status = n;
			http.onBytes = bytes -> body = bytes;
			http.onError = msg -> failed = msg;
			if (sending) {
				var data = req.values.get("data"), bytes = Std.downcast(data,SwfAvm2ByteArray), vars = Std.downcast(data,SwfAvm2Record);
				var type = AS.toString(req.values.get("contentType"));
				if (~/[\r\n]/.match(type)) return error("Invalid content type");
				http.setHeader("Content-Type",type);
				if (bytes != null) http.setPostBytes(bytes.toExactBytes());
				else http.setPostData(vars != null && vars.matchesTaggedType("URLVariables") ?
					SwfAvm2Network.encodeVariables(vars) : data == null ? "" : AS.toString(data));
			}
			try http.request(sending) catch (e:Dynamic) return error(Std.string(e));
			if (failed != null) return error(failed);
			if (![301,302,303,307,308].contains(status) || req == null || !AS.truthy(req.values.get("followRedirects"))) {
				if (i != 0 && record != null) record.effectiveUrl = address;
				return done(body);
			}
			if (i == 5) return error("Too many HTTP redirects");
			var location = "";
			for (key => value in http.responseHeaders) if (key.toLowerCase() == "location") location = StringTools.trim(value);
			var next = resolve(address,location);
			if (next == null) return error("Invalid or cross-origin HTTP redirect");
			address = next;
			if (status != 307 && status != 308) sending = false;
		}
		#else
		error("HTTP backend is unavailable on this target.");
		#end
	}
}

class SwfAvm2UrlRequest extends SwfAvm2Record {
	public var effectiveUrl:Null<String>;
	public function new() {
		super();
		tagTypes(["URLRequest","flash.net.URLRequest"]);
	}
}
