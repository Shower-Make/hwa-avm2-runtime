package tools;

import display.IDisplayResourceProvider;
import haxe.io.Bytes;
import haxe.io.Path;

/**
 * 全局统一资源相对路径规范化与文件系统定位工具（BVN `assets/` 目录格式）。
 *
 * 默认资源包集中在导出目录 `bin/hl/jit/assets/`（同时自动兼容当前工作目录 `./assets`、
 * 可执行文件同级 `<exeDir>/assets` 及 `bin/hl/c/HWA.exe` 共享 `../jit/assets`）。
 */
class AssetPaths {
	public static inline var ROOT_DIR:String = "assets";
	public static inline var BIN_JIT_DIR:String = "bin/hl/jit";
	public static inline var BIN_JIT_ASSETS_DIR:String = "bin/hl/jit/assets";
	public static inline var LEGACY_RES_DIR:String = "res";

	static var cachedRootDir:Null<String> = null;

	#if (sys && !macro)
	static function executableDir():Null<String> {
		try {
			var prog = Sys.programPath();
			if (prog != null && prog != "") {
				var d = Path.directory(StringTools.replace(prog, "\\", "/"));
				if (d != null && d != "")
					return d;
			}
		} catch (_:Dynamic) {}
		return null;
	}
	#end

	/** 动态定位运行时 `assets` 资源根目录，严禁在二进制中硬编码编译机绝对路径。 */
	public static function resolveRootDir():String {
		#if (sys || macro)
		if (cachedRootDir != null && sys.FileSystem.exists(cachedRootDir) && sys.FileSystem.isDirectory(cachedRootDir))
			return cachedRootDir;

		var candidates:Array<String> = [
			ROOT_DIR,
			"../jit/" + ROOT_DIR,
			BIN_JIT_ASSETS_DIR
		];

		#if !macro
		var exeDir = executableDir();
		if (exeDir != null) {
			candidates.insert(1, exeDir + "/" + ROOT_DIR);
			candidates.insert(3, Path.normalize(exeDir + "/../jit/" + ROOT_DIR));
			candidates.push(Path.normalize(exeDir + "/" + BIN_JIT_ASSETS_DIR));
			candidates.push(Path.normalize(exeDir + "/../../../" + BIN_JIT_ASSETS_DIR));
		}
		#end

		for (cand in candidates) {
			if (cand != null && cand != "" && sys.FileSystem.exists(cand) && sys.FileSystem.isDirectory(cand)) {
				cachedRootDir = cand;
				return cand;
			}
		}
		#end
		return ROOT_DIR;
	}

	/** 动态定位存档目录（默认与激活的 `assets/` 同级，如 `bin/hl/jit/saves`）。 */
	public static function resolveSavesDir():String {
		#if (sys || macro)
		var root = resolveRootDir();
		var parent = Path.directory(StringTools.replace(root, "\\", "/"));
		if (parent != null && parent != "" && parent != ".")
			return parent + "/saves";
		#end
		return "saves";
	}

	public static inline function invalidateCache():Void {
		cachedRootDir = null;
	}

	/** 剥离 URL 查询串与锚点，统一反斜杠为正斜杠。 */
	public static function stripQueryAndHash(rawUrl:String):String {
		if (rawUrl == null)
			return "";
		var p = StringTools.trim(StringTools.replace(rawUrl, "\\", "/"));
		var qIdx = p.indexOf("?");
		if (qIdx >= 0)
			p = p.substr(0, qIdx);
		var hIdx = p.indexOf("#");
		if (hIdx >= 0)
			p = p.substr(0, hIdx);
		return StringTools.trim(p);
	}

	/** 判断是否为带盘符的 Windows 绝对路径（如 `C:/...`）。 */
	public static inline function hasDrivePrefix(path:String):Bool {
		if (path == null || path.length < 2 || path.charCodeAt(1) != ":".code)
			return false;
		var c = path.charCodeAt(0);
		return (c >= "A".code && c <= "Z".code) || (c >= "a".code && c <= "z".code);
	}

	/**
	 * 将任意相对路径归一化为相对于 `assets/` 资源根的标准无前缀相对路径（如 `"ui/title.swf"`）。
	 */
	public static function normalize(rawPath:String):String {
		var p = stripQueryAndHash(rawPath);
		if (p == "")
			return "";
		if (hasDrivePrefix(p))
			return p;

		while (StringTools.startsWith(p, "./"))
			p = p.substr(2);
		while (StringTools.startsWith(p, "/"))
			p = p.substr(1);

		if (p.indexOf("//") >= 0 || p.indexOf("/.") >= 0 || StringTools.startsWith(p, "../")) {
			var parts = p.split("/");
			var stack:Array<String> = [];
			for (seg in parts) {
				if (seg == "" || seg == ".")
					continue;
				if (seg == "..") {
					if (stack.length > 0)
						stack.pop();
				} else {
					stack.push(seg);
				}
			}
			p = stack.join("/");
		}

		var changed = true;
		while (changed) {
			changed = false;
			if (p == "assets" || p == "res" || p == "bin/hl/jit/assets") {
				p = "";
			} else if (StringTools.startsWith(p, "bin/hl/jit/assets/")) {
				p = p.substr(18);
				changed = true;
			} else if (StringTools.startsWith(p, "res/assets/")) {
				p = p.substr(11);
				changed = true;
			} else if (StringTools.startsWith(p, "assets/assets/")) {
				p = p.substr(14);
				changed = true;
			} else if (StringTools.startsWith(p, "assets/")) {
				p = p.substr(7);
				changed = true;
			} else if (StringTools.startsWith(p, "res/")) {
				p = p.substr(4);
				changed = true;
			}
		}

		if (p == "fonts") {
			p = "font";
		} else if (StringTools.startsWith(p, "fonts/")) {
			p = "font/" + p.substr(6);
		} else if (p == "Main/effect") {
			p = "effect";
		} else if (StringTools.startsWith(p, "Main/effect/")) {
			p = "effect/" + p.substr(12);
		} else if (p == "Main/snd") {
			p = "sounds";
		} else if (StringTools.startsWith(p, "Main/snd/")) {
			p = "sounds/" + p.substr(9);
		}

		return p;
	}

	/** 归一化目录相对路径（去除末尾 `/`）。 */
	public static function normalizeDir(rawDir:String):String {
		var p = normalize(rawDir);
		while (StringTools.endsWith(p, "/"))
			p = p.substr(0, p.length - 1);
		return p;
	}

	/**
	 * 转换为宿主操作系统文件系统路径（基于 `resolveRootDir()`），
	 * 供 MiniaudioHX、TrueType 字库或原生文件 IO 直接读取。
	 */
	public static function toFsPath(rawPath:String):String {
		var cleanRaw = stripQueryAndHash(rawPath);
		var activeRoot = resolveRootDir();
		if (cleanRaw == "")
			return activeRoot;
		if (hasDrivePrefix(cleanRaw))
			return cleanRaw;

		var rel = normalize(cleanRaw);
		var primary = rel == "" ? activeRoot : (activeRoot + "/" + rel);

		#if (sys || macro)
		if (sys.FileSystem.exists(primary))
			return primary;
		if (StringTools.startsWith(cleanRaw, "/") && sys.FileSystem.exists(cleanRaw))
			return cleanRaw;
		if (rel != "") {
			var fallbacks = [
				ROOT_DIR + "/" + rel,
				BIN_JIT_ASSETS_DIR + "/" + rel,
				"../jit/" + ROOT_DIR + "/" + rel,
				LEGACY_RES_DIR + "/" + rel
			];
			for (cand in fallbacks) {
				if (sys.FileSystem.exists(cand))
					return cand;
			}
		}
		if (cleanRaw != primary && sys.FileSystem.exists(cleanRaw))
			return cleanRaw;
		#end

		return primary;
	}

	/** 统一通过 `IDisplayResourceProvider`（优先）或本地文件系统读取二进制资源。 */
	public static function readBytes(rawPath:String, ?provider:IDisplayResourceProvider):Null<Bytes> {
		if (rawPath == null || rawPath == "")
			return null;
		var rel = normalize(rawPath);
		if (provider != null && rel != "" && !hasDrivePrefix(rel)) {
			if (provider.exists(rel)) {
				var b = provider.loadBytes(rel);
				if (b != null)
					return b;
			}
		}
		#if sys
		var fsPath = toFsPath(rawPath);
		if (sys.FileSystem.exists(fsPath) && !sys.FileSystem.isDirectory(fsPath))
			return sys.io.File.getBytes(fsPath);
		#end
		return null;
	}
}
