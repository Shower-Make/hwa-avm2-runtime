package swf.avm2;

/** Platform-neutral URL cleanup for the default resource host. */
class SwfAvm2ResourcePaths {
	public static function stripQueryAndHash(rawPath:String):String {
		if (rawPath == null) return "";
		var path = StringTools.trim(StringTools.replace(rawPath, "\\", "/"));
		var query = path.indexOf("?");
		if (query >= 0) path = path.substr(0, query);
		var hash = path.indexOf("#");
		if (hash >= 0) path = path.substr(0, hash);
		return StringTools.trim(path);
	}

	public static function normalize(rawPath:String):String {
		var path = stripQueryAndHash(rawPath);
		if (path == "") return "";
		while (StringTools.startsWith(path, "./")) path = path.substr(2);
		var absolute = StringTools.startsWith(path, "/");
		var drive = path.length > 1 && path.charCodeAt(1) == ":".code;
		if (absolute || drive) return path;
		var parts = path.split("/");
		var stack:Array<String> = [];
		for (part in parts) {
			if (part == "" || part == ".") continue;
			if (part == "..") {
				if (stack.length > 0) stack.pop();
			} else stack.push(part);
		}
		return stack.join("/");
	}
}
