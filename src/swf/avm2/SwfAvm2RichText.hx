package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Rich text exchange for the single-format TextField backend. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2RichText {
	static function attr(tag:String, name:String):String {
		var re = new EReg("\\b"+name+"\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))","i");
		return re.match(tag) ? (re.matched(1) ?? re.matched(2) ?? re.matched(3)) : null;
	}

	public static function images(p:SwfAvm2UiPeer, html:String):Map<String,SwfAvm2Object> {
		if (p.ctx == null || html.indexOf("<") < 0) return null;
		var found:Map<String,SwfAvm2Object> = null;
		var tag = ~/<img\b[^>]*>/ig, offset = 0, scanned = 0;
		while (scanned++ < 256 && tag.matchSub(html,offset)) {
			var span = tag.matchedPos(), raw = tag.matched(0);
			offset = span.pos+span.len;
			var id = attr(raw,"id"), source = attr(raw,"src");
			if (id == null || id == "" || source == null || source == "") continue;
			// Use the configured asset reader. HTML never opens a network connection or executes a child SWF.
			if (source.indexOf(":") >= 0 || source.indexOf("..") >= 0 || source.indexOf("\\") >= 0 || source.charAt(0) == "/") continue;
			var bytes = p.ctx.loadResourceBytes(source);
			if (bytes == null || bytes.length < 8 || bytes.length > SwfAvm2ByteArray.MAX_BYTEARRAY_LEN) continue;
			if (bytes.getInt32(0) != 0x474e5089 && bytes.getUInt16(0) != 0xd8ff) continue;
			var obj:SwfAvm2Object = p.owner.runtime.constructNative("flash.display.Loader",[]);
			obj.uiPeer.startLoaderBytes(SwfAvm2ByteArray.fromBytes(p.owner.runtime,bytes),null,source);
			if (found == null) found = [];
			found.set(id,obj);
		}
		return found;
	}

	static function exportRange(p:SwfAvm2UiPeer, text:String):String {
		var root = Xml.createElement("flashrichtext");
		root.set("version","1");
		var format = Xml.createElement("textformat");
		format.set("size",Std.string(p.displayText.fontSize));
		format.set("color","#"+StringTools.hex(p.displayText.textColor,6));
		var node = Xml.createElement("text");
		node.addChild(Xml.createPCData(text));
		format.addChild(node);
		root.addChild(format);
		return root.toString();
	}

	public static function query(p:SwfAvm2UiPeer,name:String,a:Array<Dynamic>):Dynamic {
		if (name == "getImageReference") return p.inlineImages == null ? null : p.inlineImages.get(AS.toString(a[0]));
		var s = p.displayText.text;
		var first = a.length > 0 ? AS.toInt32(a[0]) : 0;
		var end = a.length > 1 ? AS.toInt32(a[1]) : s.length;
		if (end == 0x7fffffff || end == -1) end = s.length;
		if (first < 0 || end < first || end > s.length) p.owner.runtime.throwAvmError("RangeError","Invalid text range",2006);
		if (name == "getXMLText") return exportRange(p,s.substring(first,end));
		var root:Xml = null;
		try root = Xml.parse(AS.toString(a[2])).firstElement() catch (_:Dynamic) {}
		if (root == null || root.nodeName.toLowerCase() != "flashrichtext")
			p.owner.runtime.throwAvmError("ArgumentError","Invalid Flash rich text",2004);
		var out = new StringBuf(), queue = [root], size = 0., color:Null<Int> = null;
		while (queue.length != 0) {
			var node = queue.pop();
			if (node.nodeType == Xml.PCData || node.nodeType == Xml.CData) {
				if (node.parent.nodeName.toLowerCase() == "text") out.add(node.nodeValue);
			} else if (node.nodeType == Xml.Element) {
				if (node.nodeName.toLowerCase() == "textformat") {
					if (node.exists("size")) size = Std.parseFloat(node.get("size"));
					if (node.exists("color")) color = Std.parseInt(node.get("color").split("#").join("0x"));
				}
				var list = [for (child in node) child];
				while (list.length > 0) queue.push(list.pop());
			}
		}
		var added = out.toString();
		p.setProperty("text",s.substring(0,first)+added+s.substr(end));
		if (first == 0 && end == s.length) {
			if (size > 0 && size <= 720) p.displayText.fontSize = size;
			if (color != null) p.setProperty("textColor",color);
		}
		p.selectionStart = p.selectionEnd = first+added.length;
		p.applyAutoSize();
		return null;
	}
}
