package display.backend.memory;
import tools.AssetPaths;
import tools.ResourceFile;

import display.IDisplayBackend;
import display.IDisplayNode;
import display.IDisplayObject;
import display.IDisplayResourceProvider;
import display.IDisplayTile;
import display.IDisplayTileFactory;
import display.IDisplayMeshBackend;
import display.IDisplayMeshBackend.MeshBatch;
import display.RasterImage;
import haxe.io.Bytes;
import display.IAnimateData;
import display.IAnimSpace;
import display.FrameHitboxData;
import display.IMapView;
import display.layer.ILayerRegistry;
import display.layer.LayerNodeSpec;
import display.layer.LayerRegistry;
import display.drawable.IFrameDisplay;
import display.drawable.IBatchAnimation;
import display.drawable.IImage;
import display.drawable.ILayerGroup;
import display.filter.IColorOverlay;
import display.filter.INodeFilters;
import display.map.IMapRenderData;
import display.ui.IAlphaMask;
import display.ui.IDisplayText;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/** Headless in-memory backend used to exercise full SWF/AVM2 UI & display contracts without Heaps/SDL. */
class MemoryDisplayBackend implements IDisplayBackend implements IDisplayMeshBackend {
	final baseResDir:String;

	public function new(baseResDir:String = AssetPaths.ROOT_DIR) {
		this.baseResDir = baseResDir;
	}

	public function wrapRoot(raw:Any):IDisplayObject {
		if (raw == null) return null;
		if (!Std.isOfType(raw, MemoryDisplayNode)) throw "Root belongs to another backend";
		return cast raw;
	}

	public function createRoot(?parent:IDisplayObject):IDisplayObject {
		var node = new MemoryDisplayNode();
		if (parent != null) parent.addChild(node);
		return node;
	}

	public function createClipRoot(?parent:IDisplayObject):IDisplayObject
		return createRoot(parent);

	public function createImage(?tile:IDisplayTile, ?parent:IDisplayObject):IImage {
		var img = new MemoryDisplayImage(tile);
		if (parent != null) img.attachTo(parent);
		return img;
	}

	public function createText(?parent:IDisplayObject):IDisplayText {
		var txt = new MemoryDisplayText();
		if (parent != null) txt.attachTo(parent);
		return txt;
	}

	public function createMesh(batches:Array<MeshBatch>):IDisplayNode
		return new MemoryDisplayNode();

	public function createTileFactory():Null<IDisplayTileFactory>
		return new MemoryTileFactory();

	public function decodeImage(bytes:Bytes):Null<RasterImage> {
		if (bytes == null || bytes.length < 24) return null;
		var w = 32;
		var h = 32;
		if (bytes.get(0) == 0x89 && bytes.get(1) == 0x50 && bytes.get(2) == 0x4E && bytes.get(3) == 0x47) {
			w = (bytes.get(16) << 24) | (bytes.get(17) << 16) | (bytes.get(18) << 8) | bytes.get(19);
			h = (bytes.get(20) << 24) | (bytes.get(21) << 16) | (bytes.get(22) << 8) | bytes.get(23);
		} else if (bytes.get(0) == 0xFF && bytes.get(1) == 0xD8) {
			var pos = 2;
			while (pos + 9 < bytes.length) {
				if (bytes.get(pos) != 0xFF) { pos++; continue; }
				var marker = bytes.get(pos + 1);
				if (marker == 0xC0 || marker == 0xC2) {
					h = (bytes.get(pos + 5) << 8) | bytes.get(pos + 6);
					w = (bytes.get(pos + 7) << 8) | bytes.get(pos + 8);
					break;
				}
				if (marker == 0xD8 || marker == 0xD9 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
					pos += 2;
				} else {
					var segLen = (bytes.get(pos + 2) << 8) | bytes.get(pos + 3);
					if (segLen < 2) break;
					pos += 2 + segLen;
				}
			}
		}
		if (w <= 0 || w > 4096) w = 32;
		if (h <= 0 || h > 4096) h = 32;
		return {width: w, height: h, rgba: Bytes.alloc(w * h * 4)};
	}

	public function assetWorkProgress():Void {}

	public function createAlphaMask(mask:IDisplayNode):IAlphaMask
		return null;

	public function createFrameDisplay(data:IAnimateData, ?parent:IDisplayObject):IFrameDisplay
		return null;

	public function extractHitboxes(data:IAnimateData, fallbackW:Float, fallbackH:Float):Map<Int, FrameHitboxData>
		return new Map();

	public function createSpace(configPath:String):IAnimSpace
		return null;

	public function createLayerRegistry(parent:IDisplayObject, ?spec:Array<LayerNodeSpec>):ILayerRegistry
		return LayerRegistry.build(parent, createRoot, spec);

	public function zSwap(a:IDisplayNode, b:IDisplayNode):Void {
		if (a == null || b == null || a.parent == null || a.parent != b.parent) return;
		var parent:IDisplayObject = a.parent;
		var aIndex = parent.getChildIndex(a);
		var bIndex = parent.getChildIndex(b);
		if (aIndex >= 0 && aIndex < bIndex) {
			parent.addChildAt(b, aIndex);
			parent.addChildAt(a, bIndex);
		}
	}

	public function createDebugDraw(parent:IDisplayObject):IDebugDraw
		return null;

	public function createResourceProvider():IDisplayResourceProvider
		return new MemoryDisplayResourceProvider(baseResDir, decodeImage);

	public function createMapView(map:IMapRenderData, resources:IDisplayResourceProvider,
			layers:ILayerRegistry, bgLayer:IDisplayObject):IMapView
		return null;

	public function createBatchAnimation(parent:IDisplayObject):IBatchAnimation
		return null;

	public function createColorOverlay(parent:IDisplayObject):IColorOverlay
		return null;

	public function createNodeFilters(target:IDisplayNode):INodeFilters
		return target == null ? null : target.filters;

	public function createLayerGroup(?parent:IDisplayObject):ILayerGroup
		return null;

	public function registerEmbeddedFontBytes(bytes:Bytes, ?nameHint:String):Bool
		return false;
}

private class MemoryTileFactory implements IDisplayTileFactory {
	public function new() {}
	public function createRgba(width:Int, height:Int, bytes:Bytes, x:Float, y:Float,
			?displayWidth:Float, ?displayHeight:Float):IDisplayTile {
		return new MemoryDisplayTile(displayWidth != null ? displayWidth : width, displayHeight != null ? displayHeight : height);
	}
	public function disposeTile(tile:IDisplayTile):Void {}
}

private class MemoryDisplayImage implements IImage {
	final _node:MemoryDisplayNode = new MemoryDisplayNode();
	public var tile:Null<IDisplayTile>;
	public var smooth:Bool = false;

	public var node(get, never):IDisplayNode;
	inline function get_node():IDisplayNode return _node;

	public function new(?tile:IDisplayTile) {
		this.tile = tile;
	}

	public function setTile(tile:IDisplayTile):Void this.tile = tile;
	public function setSmooth(smooth:Bool):Void this.smooth = smooth;
	public function attachTo(parent:IDisplayObject):Void parent.addChild(_node);
	public function detach():Void _node.remove();
	public function dispose():Void _node.dispose();
	public function setBlur(radius:Float):Void _node.filters.setBlur(radius);
	public function setGlow(color:Int, radius:Float, alpha:Float):Void _node.filters.setGlow(color, radius, alpha);
	public function clearFilters():Void _node.filters.clear();
}

private class MemoryDisplayText implements IDisplayText {
	final _node:MemoryDisplayNode = new MemoryDisplayNode();
	var _text:String = "";
	var _textColor:Int = 0xFFFFFF;
	var _fontSize:Float = 16.0;
	var _align:String = "left";
	var _fieldWidth:Float = 0.0;
	var _fieldHeight:Float = 0.0;
	var _wordWrap:Bool = false;

	public var node(get, never):IDisplayNode;
	inline function get_node():IDisplayNode return _node;

	public var text(get, set):String;
	inline function get_text():String return _text;
	inline function set_text(v:String):String return _text = v == null ? "" : v;

	public var textColor(get, set):Int;
	inline function get_textColor():Int return _textColor;
	inline function set_textColor(v:Int):Int return _textColor = v;

	public var fontSize(get, set):Float;
	inline function get_fontSize():Float return _fontSize;
	inline function set_fontSize(v:Float):Float return _fontSize = v;

	public var align(get, set):String;
	inline function get_align():String return _align;
	inline function set_align(v:String):String return _align = v == null ? "left" : v;

	public var fieldWidth(get, set):Float;
	inline function get_fieldWidth():Float return _fieldWidth;
	inline function set_fieldWidth(v:Float):Float return _fieldWidth = v;

	public var fieldHeight(get, set):Float;
	inline function get_fieldHeight():Float return _fieldHeight;
	inline function set_fieldHeight(v:Float):Float return _fieldHeight = v;

	public var wordWrap(get, set):Bool;
	inline function get_wordWrap():Bool return _wordWrap;
	inline function set_wordWrap(v:Bool):Bool return _wordWrap = v;

	public var textWidth(get, never):Float;
	function get_textWidth():Float return (_text == null ? 0 : _text.length) * (_fontSize * 0.6);

	public var textHeight(get, never):Float;
	function get_textHeight():Float {
		if (_text == null || _text == "") return _fontSize * 1.25;
		var lines = _text.split("\n").length;
		return lines * _fontSize * 1.25;
	}

	public function new() {}
	public function attachTo(parent:IDisplayObject):Void parent.addChild(_node);
	public function detach():Void _node.remove();
	public function dispose():Void _node.dispose();
	public function setBlur(radius:Float):Void _node.filters.setBlur(radius);
	public function setGlow(color:Int, radius:Float, alpha:Float):Void _node.filters.setGlow(color, radius, alpha);
	public function clearFilters():Void _node.filters.clear();
}

private class MemoryDisplayResourceProvider implements IDisplayResourceProvider {
	var disposed = false;
	final baseDir:String;
	final decodeFn:Bytes->Null<RasterImage>;

	public function new(baseDir:String = AssetPaths.ROOT_DIR, ?decodeFn:Bytes->Null<RasterImage>) {
		this.baseDir = baseDir;
		this.decodeFn = decodeFn;
	}

	function resolvePath(path:String):String {
		if (path == null) return baseDir;
		var norm = AssetPaths.normalize(path);
		return norm == "" ? baseDir : (baseDir + "/" + norm);
	}

	public function exists(path:String):Bool {
		ensureAlive();
		#if sys
		var p = resolvePath(path);
		return FileSystem.exists(p);
		#else
		return false;
		#end
	}

	public function loadText(path:String):String {
		ensureAlive();
		#if sys
		var p = resolvePath(path);
		if (FileSystem.exists(p)) return File.getContent(p);
		#end
		throw 'No in-memory text resource: $path';
	}

	public function loadBytes(path:String):Bytes {
		ensureAlive();
		#if sys
		var p = resolvePath(path);
		if (FileSystem.exists(p)) return File.getBytes(p);
		#end
		return null;
	}

	public function listFiles(path:String):Array<ResourceFile> {
		ensureAlive();
		var out:Array<ResourceFile> = [];
		#if sys
		var normDir = AssetPaths.normalizeDir(path);
		var p = normDir == "" ? baseDir : (baseDir + "/" + normDir);
		if (FileSystem.exists(p) && FileSystem.isDirectory(p)) {
			for (entry in FileSystem.readDirectory(p)) {
				var sub = p + "/" + entry;
				var rel = (normDir == "" ? entry : normDir + "/" + entry);
				out.push({name: entry, path: rel, isDirectory: FileSystem.isDirectory(sub)});
			}
		}
		#end
		return out;
	}

	public function loadImage(path:String):IDisplayTile {
		ensureAlive();
		#if sys
		var bytes = loadBytes(path);
		if (bytes != null && decodeFn != null) {
			var info = decodeFn(bytes);
			if (info != null) return new MemoryDisplayTile(info.width, info.height);
		}
		if (bytes != null) return new MemoryDisplayTile(64, 64);
		#end
		return null;
	}

	public function cropTile(tile:IDisplayTile, x:Float, y:Float, width:Float, height:Float):IDisplayTile {
		ensureAlive();
		if (tile == null) return null;
		return new MemoryDisplayTile(width, height);
	}

	public function createColorTile(color:Int, width:Int, height:Int):IDisplayTile {
		ensureAlive();
		return new MemoryDisplayTile(width, height);
	}

	public function dispose():Void disposed = true;

	function ensureAlive():Void {
		if (disposed) throw "Memory display resource provider has been disposed";
	}
}

private class MemoryDisplayTile {
	public var width(default, null):Float;
	public var height(default, null):Float;
	public function new(width:Float, height:Float) {
		this.width = width;
		this.height = height;
	}
}
