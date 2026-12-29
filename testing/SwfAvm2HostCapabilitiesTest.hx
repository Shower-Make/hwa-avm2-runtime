package;

import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;
import swf.avm2.SwfAvm2ResourcePaths;

class SwfAvm2HostCapabilitiesTest {
	static function main():Void {
		var runtime = new SwfAvm2Runtime(null);
		var context = new SwfAvm2UiContext(runtime);
		if (context.stageObj == null || context.displayHost == null)
			throw "headless display fallback was not initialized";
		var node = context.displayHost.createRoot(null);
		if (node == null) throw "headless display host did not create a root";
		node.dispose();
		if (SwfAvm2ResourcePaths.normalize("./folder/../movie.swf?rev=1#frame") != "movie.swf")
			throw "default resource path normalization mismatch";
		context.dispose();
		Sys.println("[PASS] optional host capabilities provide a stable headless display fallback");
	}
}
