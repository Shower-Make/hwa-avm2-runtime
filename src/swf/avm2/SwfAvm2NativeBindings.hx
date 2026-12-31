package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2UiPeer.UiPeerKind;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2Domain;

typedef NativeFactory = (SwfAvm2Runtime, Array<Dynamic>) -> Dynamic;
typedef NativeSuper = (SwfAvm2Object, Array<Dynamic>) -> Void;
private typedef PeerInit = (SwfAvm2UiPeer, Array<Dynamic>) -> Void;
private typedef RecordFactory = (SwfAvm2Runtime, Array<Dynamic>) -> SwfAvm2Record;
private typedef MethodBinder = (SwfAvm2Runtime, SwfAvm2Record) -> SwfAvm2Function;

/** Process-wide descriptors contain no VM state. Each linked AS3 class keeps its factory. */
@:access(swf.avm2.SwfAvm2Runtime)
@:avm2Aliases("flash.display", "DisplayObject", "InteractiveObject", "DisplayObjectContainer", "Graphics", "Stage", "LoaderInfo",
	"BlendMode", "StageScaleMode", "StageAlign", "StageDisplayState", "StageQuality", "PixelSnapping", "IBitmapDrawable",
	"FrameLabel", "BitmapDataChannel", "GraphicsPathCommand", "GraphicsPathWinding", "TriangleCulling", "IGraphicsPath", "IGraphicsData")
@:avm2Aliases("flash.geom", "Transform", "Utils3D", "Orientation3D")
@:avm2Aliases("flash.events", "IEventDispatcher")
@:avm2Aliases("flash.filters", "BitmapFilterQuality")
@:avm2Aliases("flash.text", "TextFormatAlign", "TextFieldAutoSize", "TextFieldType", "AntiAliasType")
@:avm2Aliases("flash.net", "URLRequestMethod", "URLLoaderDataFormat", "SharedObject")
@:avm2Aliases("flash.system", "SecurityDomain", "Capabilities", "System")
@:avm2Aliases("flash.media", "SoundChannel", "SoundMixer")
@:avm2Aliases("flash.ui", "Keyboard", "Mouse")
@:avm2Aliases("flash.utils", "Dictionary", "ByteArray", "Endian", "IDataInput", "IDataOutput")
@:avm2Aliases("__AS3__.vec", "Vector")
@:avm2Peer("flash.events.EventDispatcher", "PK_DISPATCHER")
@:avm2Peer("flash.display.Sprite", "PK_CONTAINER")
@:avm2Peer("flash.display.MovieClip", "PK_CONTAINER")
@:avm2Peer("flash.display.SimpleButton", "PK_CONTAINER")
@:avm2Peer("flash.display.Shape", "PK_DISPLAY")
@:avm2Peer("flash.display.Loader", "PK_LOADER")
@:avm2Peer("flash.text.TextField", "PK_TEXT")
@:build(swf.avm2.macros.NativeBindingBuilder.build([
	"swf.avm2.SwfAvm2Events", "swf.avm2.SwfAvm2Filters", "swf.avm2.SwfAvm2Geometry",
	"swf.avm2.SwfAvm2GraphicsPath", "swf.avm2.SwfAvm2StyleSheet", "swf.avm2.SwfAvm2XmlNode",
	"swf.avm2.SwfAvm2Globals", "swf.avm2.SwfAvm2Desktop", "swf.avm2.SwfAvm2ContextMenu",
	"swf.avm2.SwfAvm2Locales", "swf.avm2.SwfAvm2NumberFormats", "swf.avm2.SwfAvm2TextElements",
	"swf.avm2.SwfAvm2DateFormatter",
	"swf.avm2.SwfAvm2Orientation",
	"swf.avm2.SwfAvm2GameInput",
	"swf.avm2.SwfAvm2Playback",
	"swf.avm2.SwfAvm2FontTools",
	"swf.avm2.SwfAvm2TextBlock", "swf.avm2.SwfAvm2TextLine",
	"swf.avm2.SwfAvm2GraphicsData",
	"swf.avm2.SwfAvm2LocalConnection", "swf.avm2.SwfAvm2VideoSettings",
	"swf.avm2.SwfAvm2TextSnapshot",
	"swf.avm2.SwfAvm2Diagnostics", "swf.avm2.SwfAvm2Sampler",
	"swf.avm2.SwfAvm2Http",
	"swf.avm2.SwfAvm2SharedObject",
	"swf.avm2.SwfAvm2Accessibility",
	"swf.avm2.SwfAvm2Sensors", "swf.avm2.SwfAvm2TextRenderer",
	"swf.avm2.SwfAvm2UrlTransfer",
	"swf.avm2.SwfAvm2Shader",
	"swf.avm2.SwfAvm2NetConnection", "swf.avm2.SwfAvm2RemoteShared",
	"swf.avm2.SwfAvm2NetStreams", "swf.avm2.SwfAvm2SystemConcurrency", "swf.avm2.SwfAvm2MediaDevices",
	"swf.avm2.SwfAvm2Air"
]))
class SwfAvm2NativeBindings {
	/** IDs are dense within this build. Persistent snapshots continue to use names. */
	public final id:Int;
	public final qualifiedName:String;
	public final factory:Null<NativeFactory>;
	final peerKind:Null<UiPeerKind>;
	final init:Null<PeerInit>;
	public final getters:Null<Map<String, SwfAvm2Runtime->Dynamic>>;
	final statics:Null<Map<String, SwfAvm2Runtime->Dynamic>>;

	public function resolveStatic(name:String, rt:SwfAvm2Runtime):Dynamic {
		if (statics == null) return null;
		var getter = statics.get(name);
		return getter == null ? null : getter(rt);
	}

	function new(id:Int, name:String, factory:Null<NativeFactory>, kind:Null<UiPeerKind>, init:Null<PeerInit>,
			statics:Null<Map<String, SwfAvm2Runtime->Dynamic>>, getters:Null<Map<String, SwfAvm2Runtime->Dynamic>>) {
		this.id = id;
		this.statics = statics;
		this.getters = getters;
		qualifiedName = name;
		peerKind = kind;
		this.init = init;
		this.factory = kind == null ? factory : createPeer;
	}

	static function withHost(name:String, factory:NativeFactory):NativeFactory {
		return (rt, a) -> {
			if (rt != null && rt.host != null) {
				var value = rt.host.constructHostType(name, a);
				if (value != null) return value;
			}
			return factory(rt, a);
		};
	}

	/** Share method definitions across instances, caching each closure on its receiver. */
	static function withMethods(make:RecordFactory, methods:Map<String, MethodBinder>):NativeFactory {
		return (rt, args) -> {
			var record = make(rt, args);
			var fallback = record.read;
			record.read = function(name:String):Dynamic {
				var bind = methods.get(name);
				if (bind == null) return fallback == null ? null : fallback(name);
				var fn = bind(rt, record);
				record.values.set(name, fn);
				return fn;
			};
			return record;
		};
	}

	public static inline function byId(id:Int):Null<SwfAvm2NativeBindings> {
		return id >= 0 && id < descriptors.length ? descriptors[id] : null;
	}

	public static function packageFunction(id:String, rt:SwfAvm2Runtime):Null<SwfAvm2Function> {
		var build = packageFactories.get(id);
		return build == null ? null : build(rt);
	}

	public static inline function find(name:String):Null<SwfAvm2NativeBindings> {
		return names.get(name);
	}

	static inline function present(args:Array<Dynamic>):Bool
		return args.length > 0 && args[0] != null && !SwfAvm2Undefined.is(args[0]);

	function createPeer(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Object {
		var obj = rt.allocateObject(null, null, qualifiedName);
		var peer = new SwfAvm2UiPeer(rt.uiContext, obj, peerKind);
		obj.uiPeer = peer;
		if (init != null) init(peer, args);
		return obj;
	}

	public static function resolveSuper(raw:Null<String>):Null<NativeSuper> {
		if (raw == null) return null;
		var name = raw.indexOf("::") < 0 ? raw : StringTools.replace(raw, "::", ".");
		var entry = find(name);
		if (entry != null && entry.peerKind != null) return entry.initPeer;
		if (entry != null) name = entry.qualifiedName;
		if (StringTools.startsWith(name, "flash.events.") && name != "flash.events.IEventDispatcher")
			return initEvent;
		if (StringTools.startsWith(name, "flash.display.")) return initDisplay;
		return null;
	}

	/** A subclass may already own a timeline or a more specific display peer. */
	function initPeer(recv:SwfAvm2Object, args:Array<Dynamic>):Void {
		var peer = SwfAvm2UiPeer.ensure(recv.runtime.uiContext, recv, peerKind);
		if (init != null) init(peer, args);
	}

	static function initDisplay(recv:SwfAvm2Object, _:Array<Dynamic>):Void {
		SwfAvm2UiPeer.ensure(recv.runtime.uiContext, recv);
	}

	static function initEvent(recv:SwfAvm2Object, args:Array<Dynamic>):Void {
		recv.isEventObject = true;
		recv.evType = present(args) ? AS.toString(args[0]) : "";
		recv.evBubbles = args.length > 1 && AS.truthy(args[1]);
		recv.evCancelable = args.length > 2 && AS.truthy(args[2]);
		recv.evPhase = 2;
	}

	@:avm2Peer("flash.display.BitmapData", "PK_BITMAP_DATA")
	static function bitmapData(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		if (p.bmdWidth != 0 && p.bmdHeight != 0) return;
		p.initBitmapDataBlank(a.length > 0 ? AS.toInt32(a[0]) : 1, a.length > 1 ? AS.toInt32(a[1]) : 1,
			a.length <= 2 || AS.truthy(a[2]), a.length > 3 ? AS.toInt32(a[3]) : 0xFFFFFFFF);
	}

	@:avm2Peer("flash.display.Bitmap", "PK_BITMAP")
	static function bitmap(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		if (a.length > 0 && Std.isOfType(a[0], SwfAvm2Object)) p.setBitmapDataObject(cast a[0]);
		if (a.length > 2) p.setProperty("smoothing", a[2]);
	}

	@:avm2Peer("flash.utils.Timer", "PK_TIMER")
	static function timer(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		if (a.length > 0) p.timerDelay = Math.max(1.0, AS.toNumber(a[0]));
		if (a.length > 1) p.timerRepeatCount = AS.toInt32(a[1]);
	}

	@:avm2Peer("flash.net.URLLoader", "PK_URL_LOADER")
	static function urlLoader(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		if (present(a)) p.startUrlRequest(a[0]);
	}

	@:avm2Peer("flash.net.URLStream", "PK_URL_LOADER")
	static function urlStream(p:SwfAvm2UiPeer, _:Array<Dynamic>):Void {
		p.initUrlStream();
	}

	@:avm2Peer("flash.media.Sound", "PK_SOUND")
	static function sound(p:SwfAvm2UiPeer, a:Array<Dynamic>):Void {
		if (present(a)) p.soundUrl = SwfAvm2UiPeer.extractUrlFromRequest(a[0]);
	}

	@:avm2Factory("flash.text.Font")
	static function font(rt:SwfAvm2Runtime, _:Array<Dynamic>):SwfAvm2Object
		return rt.allocateObject(null, null, "flash.text.Font");

	@:avm2Factory("flash.text.TextFormat")
	static function textFormat(_:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return SwfAvm2UiPeer.constructTextFormat(args);

	@:avm2Factory("flash.net.Socket")
	static function tcpSocket(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record
		return socket(rt, a, false);

	@:avm2Factory("flash.net.XMLSocket")
	static function xmlSocket(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2Record
		return socket(rt, a, true);

	static function socket(rt:SwfAvm2Runtime, a:Array<Dynamic>, xml:Bool):SwfAvm2Record {
		var rec = SwfAvm2Network.createSocketRecord(rt, xml);
		if (present(a)) (cast rec.values.get("connect"):SwfAvm2Function).call(a);
		return rec;
	}

	@:avm2Factory("flash.display.PNGEncoderOptions")
	static function pngOptions(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var png = new SwfAvm2Record();
		png.tagTypes(["PNGEncoderOptions", "flash.display.PNGEncoderOptions"]);
		png.values.set("fastCompression", args.length > 0 && AS.truthy(args[0]));
		return png;
	}

	@:avm2Factory("flash.media.SoundTransform")
	static function soundTransform(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var st = new SwfAvm2Record();
		st.tagTypes(["SoundTransform", "flash.media.SoundTransform"]);
		st.values.set("volume", args.length > 0 && args[0] != null ? AS.toNumber(args[0]) : 1.0);
		st.values.set("pan", args.length > 1 && args[1] != null ? AS.toNumber(args[1]) : 0.0);
		return st;
	}

	@:avm2Static("flash.ui.Keyboard.isAccessible")
	static function keyboardAccessible(rt:SwfAvm2Runtime, a:Array<Dynamic>):Bool {
		return rt.uiContext != null && rt.uiContext.keyboardStateAccessible;
	}

	@:avm2Static("flash.system.Capabilities.hasMultiChannelAudio")
	static function multiChannel(rt:SwfAvm2Runtime, a:Array<Dynamic>):Bool {
		var ui = rt.uiContext;
		var media = ui != null ? ui.capabilities.media : null;
		return media != null && media.hasMultiChannelAudio != null && a.length > 0 && media.hasMultiChannelAudio(AS.toString(a[0]));
	}

	@:avm2Static("flash.display.LoaderInfo.getLoaderInfoByDefinition")
	static function loaderByDefinition(rt:SwfAvm2Runtime, a:Array<Dynamic>):Dynamic {
		if (rt.uiContext == null || a.length == 0 || a[0] == null) return null;
		var cls = Std.downcast(a[0], SwfAvm2Class), obj = Std.downcast(a[0], SwfAvm2Object), fn = Std.downcast(a[0], SwfAvm2Function);
		var info = cls != null && cls.runtime == rt ? cls.classInfo : obj != null && obj.runtime == rt ? obj.classInfo : null;
		var unit = info != null ? info.unitIndex : fn != null && fn.runtime == rt && fn.methodIndex != null ? fn.unitIndex : -1;
		var root = rt.uiContext.rootForDefinition(unit);
		return root != null && !root.disposed ? root.get("loaderInfo") : null;
	}

	@:avm2Factory("flash.errors.DRMManagerError")
	static function drmError(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r:SwfAvm2Record = AS.construct("Error",a,rt);
		r.values.set("__errorClass","DRMManagerError");
		r.values.set("name","DRMManagerError");
		r.values.set("subErrorID",a.length > 2 ? AS.toInt32(a[2]) : 0);
		return r.tagTypes(["DRMManagerError","flash.errors.DRMManagerError"]);
	}

	@:avm2Method("flash.errors.DRMManagerError.toString")
	static function errorString(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var msg = AS.toString(r.values.get("message"));
			return "DRMManagerError" + (msg == "" ? "" : ": "+msg);
		});
	}

	@:avm2Factory("flash.security.X500DistinguishedName")
	static function distinguishedName(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["X500DistinguishedName","flash.security.X500DistinguishedName"]);
		for (k in ["countryName","stateOrProvinceName","localityName","organizationName","organizationalUnitName","commonName"])
			r.values.set(k,null);
		return r;
	}

	@:avm2Method("flash.security.X500DistinguishedName.toString")
	static function nameString(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var values = [], tags = ["C","S","L","O","OU","CN"];
			for (i => field in ["countryName","stateOrProvinceName","localityName","organizationName","organizationalUnitName","commonName"])
				values.push(tags[i]+"="+AS.toString(r.values.get(field)));
			return values.join(",");
		});
	}

	@:avm2Factory("flash.net.URLRequest")
	static function request(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var req = new SwfAvm2Http.SwfAvm2UrlRequest();
		req.values.set("url", args.length > 0 && args[0] != null ? AS.toString(args[0]) : "");
		req.values.set("method", "GET");
		req.values.set("data", null);
		req.values.set("contentType", "application/x-www-form-urlencoded");
		req.values.set("requestHeaders", []);
		req.values.set("authenticate", false);
		req.values.set("cacheResponse", true);
		req.values.set("followRedirects", true);
		req.values.set("manageCookies", true);
		req.values.set("useCache", true);
		req.values.set("idleTimeout", 0.0);
		return req;
	}

	@:avm2Factory("flash.net.URLVariables")
	static function variables(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var uv = new SwfAvm2Record();
		uv.tagTypes(["URLVariables", "flash.net.URLVariables"]);
		uv.values.set("decode", new SwfAvm2Function(rt, null, null, args -> {
			var text = args.length > 0 ? AS.toString(args[0]) : "";
			for (part in text.split("&")) {
				if (part == "") continue;
				var eq = part.indexOf("=");
				var key = eq < 0 ? part : part.substr(0, eq);
				var val = eq < 0 ? "" : part.substr(eq + 1);
				uv.values.set(StringTools.urlDecode(key.split("+").join(" ")), StringTools.urlDecode(val.split("+").join(" ")));
			}
			null;
		}));
		uv.values.set("toString", new SwfAvm2Function(rt, null, null, _ -> SwfAvm2Network.encodeVariables(uv)));
		if (args.length > 0 && args[0] != null && !SwfAvm2Undefined.is(args[0]))
			(cast uv.values.get("decode") : SwfAvm2Function).call([args[0]]);
		return uv;
	}

	@:avm2Factory("flash.system.LoaderContext")
	static function loaderContext(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var lc = new SwfAvm2Record();
		lc.tagTypes(["LoaderContext", "flash.system.LoaderContext"]);
		lc.values.set("checkPolicyFile", args.length > 0 ? AS.truthy(args[0]) : false);
		lc.values.set("applicationDomain", args.length > 1 ? args[1] : null);
		lc.values.set("securityDomain", args.length > 2 ? args[2] : null);
		lc.values.set("allowCodeImport", true);
		return lc;
	}

	@:avm2Factory("flash.system.ApplicationDomain")
	static function domain(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var parentRec = args.length > 0 ? Std.downcast(args[0], SwfAvm2Record) : null;
		if (rt.uiContext != null) {
			var pDom = parentRec != null ? rt.uiContext.domainByRecord.get(parentRec) : null;
			var dom = new SwfAvm2Domain(rt, pDom);
			rt.uiContext.domainByRecord.set(dom.record, dom);
			return dom.record;
		}
		var child = new SwfAvm2Domain(rt);
		child.record.values.set("parentDomain", parentRec);
		return child.record;
	}
}
