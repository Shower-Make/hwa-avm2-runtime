package;

import swf.avm2.SwfAvm2Builtins;
import swf.avm2.SwfAvm2Desktop;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2NativeBindings;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;

class SwfAvm2AirCompatibilityTest {
	static function main():Void {
		var runtime = new SwfAvm2Runtime(null);
		var context = new SwfAvm2UiContext(runtime);
		runtime.attachUiContext(context);

		var appBinding = SwfAvm2NativeBindings.find("flash.desktop.NativeApplication");
		if (appBinding == null || appBinding.getters == null) throw "NativeApplication binding missing";
		var getApp = appBinding.getters.get("nativeApplication");
		var app = getApp(runtime);
		if (app != getApp(runtime)) throw "NativeApplication singleton identity changed";
		var clearClipboard = Std.downcast(app.get("clearClipboard"), SwfAvm2Function);
		if (clearClipboard == null) throw "NativeApplication.clearClipboard binding missing";
		var clipboard = SwfAvm2Desktop.general(runtime);
		var putClipboard = Std.downcast(clipboard.read("setData"), SwfAvm2Function);
		if (putClipboard == null) throw "Clipboard.setData binding missing";
		putClipboard.call(["air:text", "temporary"]);
		clearClipboard.call([]);
		var hasClipboard = Std.downcast(clipboard.read("hasFormat"), SwfAvm2Function);
		if (hasClipboard == null || hasClipboard.call(["air:text"]) != false) throw "NativeApplication.clearClipboard failed";

		for (name in ["avHardwareDisable", "hasAccessibility", "hasAudio", "hasMP3", "hasPrinting", "isEmbedded",
			"localFileReadDisable", "pixelAspectRatio", "screenColor", "screenDPI", "screenResolutionX", "screenResolutionY",
			"supports32BitProcesses", "supports64BitProcesses", "touchscreenType", "languages"]) {
			if (SwfAvm2Builtins.staticValue("flash.system.Capabilities", name, runtime) == null)
				throw 'Capabilities.$name binding missing';
		}
		var capsBinding = SwfAvm2NativeBindings.find("flash.system.Capabilities");
		if (capsBinding == null || capsBinding.getters == null || capsBinding.getters.get("hasAudio")(runtime) != false)
			throw "Capabilities.hasAudio should reflect the unavailable host audio service";
		if (SwfAvm2Builtins.staticValue("flash.system.ApplicationDomain", "MIN_DOMAIN_MEMORY_LENGTH", runtime) != 1024
			|| SwfAvm2Builtins.staticValue("flash.system.ApplicationDomain", "currentDomain", runtime) == null)
			throw "ApplicationDomain static surface missing";

		var timer:swf.avm2.SwfAvm2Object = runtime.constructNative("flash.utils.Timer", [10, 1]);
		var startTimer = Std.downcast(timer.get("start"), SwfAvm2Function);
		if (startTimer == null) throw "Timer.start binding missing";
		startTimer.call([]);
		context.tick(0.01);
		if (timer.uiPeer.timerCurrentCount != 1 || timer.uiPeer.timerRunning) throw "Timer repeat-count behavior failed";

		var invokeBinding = SwfAvm2NativeBindings.find("flash.events.InvokeEvent");
		if (invokeBinding == null || invokeBinding.factory == null) throw "InvokeEvent binding missing";
		var invoke:SwfAvm2Record = cast invokeBinding.factory(runtime, ["invoke", false, false, ["--resume"], null, "standardArguments"]);
		if (invoke.values.get("arguments")[0] != "--resume" || invoke.values.get("currentDirectory") != null
			|| invoke.values.get("reason") != "standardArguments") throw "InvokeEvent fields were not populated";
		var filter:SwfAvm2Record = runtime.constructNative("flash.filesystem.FileFilter", ["Images", "*.png;*.jpg", "PNGfJPEG"]);
		if (filter.values.get("description") != "Images" || filter.values.get("extension") != "*.png;*.jpg"
			|| filter.values.get("macType") != "PNGfJPEG") throw "FileFilter constructor fields were not preserved";

		var options:SwfAvm2Record = runtime.constructNative("flash.display.NativeWindowInitOptions", []);
		if (options.values.get("systemChrome") != "standard") throw "NativeWindowInitOptions defaults are incorrect";
		var windowBinding = SwfAvm2NativeBindings.find("flash.display.NativeWindow");
		if (windowBinding == null || windowBinding.getters == null || windowBinding.getters.get("isSupported")(runtime) != false)
			throw "NativeWindow.isSupported should report the safe headless fallback";
		var window:SwfAvm2Record = runtime.constructNative("flash.display.NativeWindow", [options]);
		if (window.values.get("visible") != false || window.values.get("stage") != null) throw "Headless window should have no visible native surface";
		var closeWindow = Std.downcast(window.values.get("close"), SwfAvm2Function);
		if (closeWindow == null) throw "NativeWindow.close binding missing";
		closeWindow.call([]);
		if (window.values.get("closed") != true) throw "Headless NativeWindow.close did not update state";

		context.dispose();
		runtime.dispose();
		Sys.println("[PASS] NativeApplication/Clipboard, InvokeEvent, FileFilter, Capabilities, ApplicationDomain, Timer, and headless NativeWindow");
	}
}
