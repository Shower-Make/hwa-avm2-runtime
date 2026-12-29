package swf.avm2;

import swf.SwfModel.SwfSymbol;
import display.font.TrueTypeRasterizer.TrueTypeFace;
import swf.avm2.SwfAvm2Builtins as AS;

@:access(swf.avm2.SwfAvm2Runtime)
@:avm2Aliases("flash.text.engine","FontMetrics","FontLookup","FontWeight","FontPosture","TextRotation","TextBaseline","LineJustification")
@:avm2String("flash.text.engine.FontLookup.DEVICE","device")
@:avm2String("flash.text.engine.FontLookup.EMBEDDED_CFF","embeddedCFF")
@:avm2String("flash.text.engine.FontWeight.NORMAL","normal")
@:avm2String("flash.text.engine.FontWeight.BOLD","bold")
@:avm2String("flash.text.engine.FontPosture.NORMAL","normal")
@:avm2String("flash.text.engine.FontPosture.ITALIC","italic")
@:avm2String("flash.text.engine.TextRotation.ROTATE_0","rotate0")
@:avm2String("flash.text.engine.TextRotation.AUTO","auto")
@:avm2String("flash.text.engine.TextBaseline.ROMAN","roman")
@:avm2String("flash.text.engine.TextBaseline.ASCENT","ascent")
@:avm2String("flash.text.engine.TextBaseline.DESCENT","descent")
@:avm2String("flash.text.engine.LineJustification.UNJUSTIFIED","unjustified")
class SwfAvm2FontTools {
	public static function glyphs(rt:SwfAvm2Runtime,sym:SwfSymbol):SwfAvm2Function {
		var codes:Map<Int,Bool> = null, face:TrueTypeFace = null;
		return new SwfAvm2Function(rt,null,null,a -> {
			if (a.length == 0 || a[0] == null) rt.throwAvmError("TypeError","Missing glyph string",2007);
			var text = AS.toString(a[0]);
			if (codes == null) {
				codes = [];
				if (sym != null) {
					if (sym.embeddedFontData != null) face = TrueTypeFace.fromBytes(sym.embeddedFontData);
					switch (sym.definition) {
						case TFont(_, FDFont2(_,d)), TFont(_, FDFont3(d)):
							for (g in d.glyphs) codes.set(g.charCode,true);
						case TFontInfo(_, FIDFont1(_,_,_,fi)), TFontInfo(_, FIDFont2(_,fi)):
							for (cp in fi.codeTable) codes.set(cp,true);
						default:
					}
				}
			}
			var chars = new haxe.iterators.StringIteratorUnicode(text);
			for (cp in chars) if (!codes.exists(cp) && (face == null || face.getGlyphIndex(cp) == 0)) return false;
			return true;
		});
	}

	static function embedded(rt:SwfAvm2Runtime,name:String,style:String):Bool {
		for (f in rt.registeredFonts)
			if (AS.toString(f.values.get("fontName")).toLowerCase() == name && f.values.get("fontStyle") == style) return true;
		if (rt.movie != null) for (sym in rt.movie.symbols) {
			if (!sym.definition.match(TFont(_,_) | TFontInfo(_,_))) continue;
			var meta = rt.extractFontMeta(sym);
			if (meta.fontName.toLowerCase() == name && meta.fontStyle == style) return true;
		}
		return false;
	}

	@:avm2Static("flash.text.TextField.isFontCompatible")
	public static function compatible(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool {
		var name = AS.toString(a[0]).toLowerCase(), style = a.length > 1 ? AS.toString(a[1]) : "regular";
		return embedded(rt,name,style) || device(rt,name,style);
	}

	static function device(rt:SwfAvm2Runtime,name:String,style:String):Bool {
		if (!["regular","bold","italic","boldItalic"].contains(style)) return false;
		if (["_sans","_serif","_typewriter"].contains(name)) return true;
		if (rt.uiContext == null) return false;
		if (rt.uiContext.capabilities.fonts != null)
			return rt.uiContext.capabilities.fonts.hasDeviceFont(name, style);
		return rt.uiContext.onDeviceFont != null && rt.uiContext.onDeviceFont(name, style);
	}

	static function fontStyle(a:Array<Dynamic>):String {
		var bold = a.length > 1 && a[1] == "bold", italic = a.length > 2 && a[2] == "italic";
		return bold ? (italic ? "boldItalic" : "bold") : italic ? "italic" : "regular";
	}

	@:avm2Static("flash.text.engine.FontDescription.isDeviceFontCompatible")
	public static function isDevice(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool
		return device(rt,AS.toString(a[0]).toLowerCase(),fontStyle(a));

	@:avm2Static("flash.text.engine.FontDescription.isFontCompatible")
	public static function isEmbedded(rt:SwfAvm2Runtime,a:Array<Dynamic>):Bool
		return embedded(rt,AS.toString(a[0]).toLowerCase(),fontStyle(a));

	static function fields(name:String, a:Array<Dynamic>, keys:Array<String>, defaults:Array<Dynamic>, derived:Bool = false):SwfAvm2Record {
		var tags = [name,"flash.text.engine."+name];
		if (derived) tags.push("flash.text.engine.TextJustifier");
		var r = new SwfAvm2Record().tagTypes(tags);
		for (i => key in keys) r.values.set(key,i < a.length && a[i] != null ? a[i] : defaults[i]);
		return r;
	}

	@:avm2Factory("flash.text.engine.FontDescription")
	public static function description(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		return fields("FontDescription",a,["fontName","fontWeight","fontPosture","fontLookup","renderingMode","cffHinting","locked"],
			["_serif","normal","normal","device","cff","horizontalStem",false]);
	}

	@:avm2Factory("flash.text.engine.ElementFormat")
	public static function format(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		return fields("ElementFormat",a,["fontDescription","fontSize","color","alpha","textRotation","dominantBaseline","alignmentBaseline",
			"baselineShift","kerning","trackingRight","trackingLeft","locale","breakOpportunity","digitCase","digitWidth","ligatureLevel","typographicCase","locked"],
			[a.length > 0 && a[0] != null ? null : rt.constructNative("flash.text.engine.FontDescription",[]),12.,0,1.,"auto","roman",
				"useDominantBaseline",0.,"on",0.,0.,"en","auto","default","default","common","default",false]);
	}

	@:avm2Factory("flash.text.engine.TextJustifier")
	public static function justifier(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		return fields("TextJustifier",a,["locale","lineJustification"],["en","unjustified"]);
	}

	@:avm2Factory("flash.text.engine.SpaceJustifier")
	public static function space(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		return fields("SpaceJustifier",a,["locale","lineJustification","letterSpacing","minimumSpacing","optimumSpacing","maximumSpacing"],
			["en","unjustified",false,0.5,1.,1.5],true);
	}

	@:avm2Factory("flash.text.engine.EastAsianJustifier")
	public static function east(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		return fields("EastAsianJustifier",a,["locale","lineJustification","justificationStyle","composeTrailingIdeographicSpaces"],
			["ja","allButLast","pushInKinsoku",false],true);
	}

	@:avm2Static("flash.text.engine.TextJustifier.getJustifierForLocale")
	public static function forLocale(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var locale = AS.toString(a[0]);
		if (locale.length < 2) rt.throwAvmError("ArgumentError","Invalid locale",2004);
		var asian = ["ja","ko","zh"].contains(locale.substr(0,2).toLowerCase());
		return rt.constructNative("flash.text.engine."+(asian ? "EastAsianJustifier" : "SpaceJustifier"),[locale]);
	}

	static function copy(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Record {
		var out:SwfAvm2Record = rt.constructNative(r.primaryQualifiedTypeName(),[]);
		for (k => v in r.values) if (k != "locked" && k != SwfAvm2Record.TYPES_TAG && !Std.isOfType(v,SwfAvm2Function)) {
			if (k == "fontDescription" && r.primaryQualifiedTypeName() == "flash.text.engine.ElementFormat" && v != null) {
				var desc = Std.downcast(v,SwfAvm2Record);
				if (desc == null || desc.primaryQualifiedTypeName() != "flash.text.engine.FontDescription")
					rt.throwAvmError("TypeError","Expected FontDescription",1034);
				out.values.set(k,copy(rt,desc));
			}
			else out.values.set(k,v);
		}
		return out;
	}

	@:avm2Method("flash.text.engine.TextJustifier.clone")
	@:avm2Method("flash.text.engine.SpaceJustifier.clone")
	@:avm2Method("flash.text.engine.EastAsianJustifier.clone")
	@:avm2Method("flash.text.engine.FontDescription.clone")
	@:avm2Method("flash.text.engine.ElementFormat.clone")
	public static function clone(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> copy(rt,r));
	}

	@:avm2Method("flash.text.engine.ElementFormat.getFontMetrics")
	public static function metrics(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var size = AS.toNumber(r.values.get("fontSize"));
			var result = new SwfAvm2Record().tagTypes(["FontMetrics","flash.text.engine.FontMetrics"]);
			var m = result.values;
			m.set("emBox",SwfAvm2Geometry.rectangle(0,-0.8*size,size,size));
			m.set("strikethroughOffset",-size*0.3);
			m.set("strikethroughThickness",size/16);
			m.set("underlineOffset",size*0.1);
			m.set("underlineThickness",size/16);
			m.set("subscriptOffset",size*0.2);
			m.set("subscriptScale",0.65);
			m.set("superscriptOffset",-size*0.35);
			m.set("superscriptScale",0.65);
			return result;
		});
	}
}
