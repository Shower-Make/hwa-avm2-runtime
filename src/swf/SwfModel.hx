package swf;
import display.filter.ColorMatrix;
import haxe.io.Bytes;
import haxe.io.BytesInput;

import format.swf.Data.SWFTag;
import format.swf.Data.SWFHeader;
import format.swf.Data.BlendMode;
import display.Affine2D;
import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfFilterSpecOps;

typedef SwfEditTextDef = {
	var characterId:Int;
	var fontId:Int;
	var x:Float;
	var y:Float;
	var width:Float;
	var height:Float;
	var fontSize:Float;
	var textColor:Int;
	var alpha:Float;
	var align:String;
	var wordWrap:Bool;
	var multiline:Bool;
	var readOnly:Bool;
	var isHtml:Bool;
	var variableName:String;
	var initialText:String;
}

/** Preserve character codes and advances alongside the rasterizable outlines. */
typedef SwfStaticRun = {
	var text:String;
	var font:String;
	var color:Int;
	var height:Float;
	var matrix:Affine2D;
	var advances:Array<Float>;
}

class SwfSymbol {
	public var characterId(default, null):Int;
	public var definition(default, null):SWFTag;
	public var frames:Array<SwfFrame>;
	public var isButton:Bool = false;
	public var isStaticText:Bool = false;
	public var staticRuns:Null<Array<SwfStaticRun>>;
	public var buttonHitPlacements:Null<Array<SwfPlacement>> = null;
	public var editText:Null<SwfEditTextDef> = null;
	public var displayFontName:Null<String> = null;
	public var embeddedFontData:Null<Bytes> = null;

	public function new(characterId:Int, definition:SWFTag) {
		this.characterId = characterId;
		this.definition = definition;
		this.frames = [];
	}
}

class SwfPlacement {
	public var depth(default, null):Int;
	public var characterId(default, null):Int;
	public var instanceId(default, null):Int;
	public var instanceName(default, null):Null<String>;
	public var transform(default, null):Affine2D;
	public var alpha(default, null):Float;
	public var visible(default, null):Null<Bool>;
	public var ratio(default, null):Int;
	public var clipDepth(default, null):Null<Int>;
	public var blendMode(default, null):Null<BlendMode>;
	/** null means no filter field was authored; [] means explicitly clear inherited filters. */
	public var filters(default, null):Null<Array<SwfFilterSpec>>;
	/** RGB multipliers/offsets and alpha offset. Alpha multiplier is alpha for renderer/API compatibility. */
	public var colorTransform(default, null):Null<ColorMatrix>;

	public function new(depth:Int, characterId:Int, instanceId:Int, instanceName:Null<String>, transform:Affine2D,
			alpha:Float, ratio:Int, clipDepth:Null<Int>, ?blendMode:BlendMode,
			?filters:Null<Array<SwfFilterSpec>>, ?colorTransform:Null<ColorMatrix>, ?visible:Bool) {
		this.depth = depth;
		this.characterId = characterId;
		this.instanceId = instanceId;
		this.instanceName = instanceName;
		this.transform = transform;
		this.alpha = alpha;
		this.visible = visible;
		this.ratio = ratio;
		this.clipDepth = clipDepth;
		this.blendMode = blendMode;
		this.filters = filters == null ? null : SwfFilterSpecOps.copyList(filters);
		this.colorTransform = colorTransform == null ? null : colorTransform.copy();
	}

	public function copy():SwfPlacement
		return new SwfPlacement(depth, characterId, instanceId, instanceName,
			{a: transform.a, b: transform.b, c: transform.c, d: transform.d, x: transform.x, y: transform.y},
			alpha, ratio, clipDepth, blendMode, filters, colorTransform, visible);
}

/** StartSound and StartSound2 use 44.1 kHz sample positions independent of the source rate. */
class SwfSoundEvent {
	public var soundId:Int;
	public var className:String;
	public var stop:Bool;
	public var noMultiple:Bool;
	public var inPoint:Int;
	public var outPoint:Int;
	public var loops:Int;
	public var volume:Float = 1;

	public function new(data:Bytes, byClass:Bool) {
		var input = new BytesInput(data);
		if (byClass) className = input.readUntil(0);
		else soundId = input.readUInt16();
		var flags = input.readByte();
		stop = flags & 32 != 0;
		noMultiple = flags & 16 != 0;
		inPoint = flags & 1 != 0 ? input.readInt32() : 0;
		outPoint = flags & 2 != 0 ? input.readInt32() : 0;
		loops = flags & 4 != 0 ? input.readUInt16() : 1;
		if (flags & 8 != 0) {
			var count = input.readByte();
			for (i in 0...count) {
				input.readInt32();
				var left = input.readUInt16();
				var right = input.readUInt16();
				if (i == 0) volume = (left + right) / 65536.0;
			}
		}
	}
}

class SwfFrame {
	public var index(default, null):Int;
	public var label(default, null):Null<String>;
	public var placements(default, null):Array<SwfPlacement>;
	public var scripts(default, null):Array<Bytes>;
	public var sounds(default, null):Array<SwfSoundEvent>;

	public function new(index:Int, label:Null<String>, placements:Array<SwfPlacement>, scripts:Array<Bytes>, ?sounds:Array<SwfSoundEvent>) {
		this.index = index;
		this.label = label;
		this.placements = placements;
		this.scripts = scripts;
		this.sounds = sounds ?? [];
	}
}

class SwfScript {
	public var abcBytes(default, null):Bytes;
	public var flags(default, null):Int;
	public var name(default, null):String;
	public function new(abcBytes:Bytes, flags:Int, name:String) {
		this.abcBytes = abcBytes;
		this.flags = flags;
		this.name = name;
	}
}

class SwfLibraryLink {
	public var url(default, null):String;
	public var importedName(default, null):String;
	public var localCharacterId(default, null):Int;
	public function new(url:String, importedName:String, localCharacterId:Int) {
		this.url = url;
		this.importedName = importedName;
		this.localCharacterId = localCharacterId;
	}
}

class SwfImportedSymbol {
	public var link(default, null):SwfLibraryLink;
	public var library(default, null):SwfMovie;
	public var externalCharacterId(default, null):Null<Int>;
	public function new(link:SwfLibraryLink, library:SwfMovie, externalCharacterId:Null<Int>) {
		this.link = link;
		this.library = library;
		this.externalCharacterId = externalCharacterId;
	}
}

class SwfMovie {
	public final scenes:Array<{offset:Int,name:String}> = [];
	public var jpegTables:Null<Bytes>;
	public var header(default, null):SWFHeader;
	public var symbols(default, null):Map<Int, SwfSymbol>;
	public var exportedSymbols(default, null):Map<String, Int>;
	public var classSymbols(default, null):Map<Int, String>;
	public var symbolClasses(default, null):Map<String, Int>;
	public var frames:Array<SwfFrame>;
	public var scripts(default, null):Array<SwfScript>;
	public var libraryLinks(default, null):Array<SwfLibraryLink>;
	public var importedSymbols(default, null):Map<Int, SwfImportedSymbol>;
	public var libraries(default, null):Map<String, SwfMovie>;

	public function new(header:SWFHeader) {
		this.header = header;
		symbols = new Map();
		exportedSymbols = new Map();
		classSymbols = new Map();
		symbolClasses = new Map();
		frames = [];
		scripts = [];
		libraryLinks = [];
		importedSymbols = new Map();
		libraries = new Map();
	}
}
