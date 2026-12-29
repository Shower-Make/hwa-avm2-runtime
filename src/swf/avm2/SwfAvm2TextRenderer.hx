package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

typedef SwfCsmEntry = {fontSize:Float,insideCutoff:Float,outsideCutoff:Float};

/** Preserve validated anti-aliasing tables and forward them to a capable text backend. */
@:avm2Aliases("flash.text","TextRenderer","TextColorType","FontStyle")
@:avm2String("flash.text.TextColorType.DARK_COLOR","dark")
@:avm2String("flash.text.TextColorType.LIGHT_COLOR","light")
@:avm2String("flash.text.FontStyle.REGULAR","regular")
@:avm2String("flash.text.FontStyle.BOLD","bold")
@:avm2String("flash.text.FontStyle.ITALIC","italic")
@:avm2String("flash.text.FontStyle.BOLD_ITALIC","boldItalic")
class SwfAvm2TextRenderer {
	final tables:Map<String,Array<SwfCsmEntry>> = [];
	public var onTable:Null<(String,String,String,Array<SwfCsmEntry>)->Void>;
	public function new() {}
	public function dispose() {
		tables.clear();
		onTable = null;
	}

	public function lookup(font:String,style:String,color:String):Array<SwfCsmEntry> {
		var table = tables.get(font+"\n"+style+"\n"+color);
		return table == null ? [] : [for (e in table) {fontSize:e.fontSize,insideCutoff:e.insideCutoff,outsideCutoff:e.outsideCutoff}];
	}

	@:avm2Factory("flash.text.CSMSettings")
	public static function settings(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["CSMSettings","flash.text.CSMSettings"]);
		for (i => k in ["fontSize","insideCutoff","outsideCutoff"]) r.values.set(k,i < a.length ? AS.toNumber(a[i]) : 0.);
		return r;
	}

	@:avm2Static("flash.text.TextRenderer.setAdvancedAntiAliasingTable")
	public static function setTable(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var font = AS.toString(a[0]), style = AS.toString(a[1]), color = AS.toString(a[2]);
		var entries = Std.downcast(a[3],Array);
		if (font == "" || !["regular","bold","italic","boldItalic"].contains(style) || !["dark","light"].contains(color)
			|| entries == null || entries.length == 0 || entries.length > 256) rt.throwAvmError("ArgumentError","Invalid text rendering table",2004);
		var table:Array<SwfCsmEntry> = [], prev = 0.;
		for (item in entries) {
			var r = Std.downcast(item,SwfAvm2Record);
			if (r == null || !r.matchesTaggedType("CSMSettings")) rt.throwAvmError("TypeError","Expected CSMSettings",1034);
			var size = AS.toNumber(r.values.get("fontSize")), inside = AS.toNumber(r.values.get("insideCutoff")), outside = AS.toNumber(r.values.get("outsideCutoff"));
			if (size <= prev || !Math.isFinite(size) || !Math.isFinite(inside) || !Math.isFinite(outside))
				rt.throwAvmError("ArgumentError","Expected increasing font sizes",2004);
			table.push({fontSize:size,insideCutoff:inside,outsideCutoff:outside});
			prev = size;
		}
		var backend = rt.textRenderer;
		backend.tables.set(font+"\n"+style+"\n"+color,table);
		if (backend.onTable != null) backend.onTable(font,style,color,backend.lookup(font,style,color));
		return null;
	}
}
