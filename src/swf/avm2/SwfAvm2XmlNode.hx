package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Legacy flash.xml tree. E4X XML and XMLList use the separate SwfAvm2Xml implementation. */
class SwfAvm2XmlNode extends SwfAvm2Record {
	static inline var MAX_DEPTH = 128;
	final runtime:SwfAvm2Runtime;
	final document:Bool;
	final children:Array<SwfAvm2XmlNode> = [];
	var parent:SwfAvm2XmlNode;

	static final operations:Map<String, (SwfAvm2XmlNode, Array<Dynamic>)->Dynamic> = [
		"appendChild" => (n, a) -> { n.insert(a[0], null); null; },
		"insertBefore" => (n, a) -> { n.insert(a[0], a[1]); null; },
		"removeNode" => (n, _) -> { n.detach(); null; },
		"hasChildNodes" => (n, _) -> n.children.length > 0,
		"cloneNode" => (n, a) -> n.cloneTree(a.length > 0 && AS.truthy(a[0]), 0),
		"getNamespaceForPrefix" => (n, a) -> n.lookup(AS.toString(a[0]), false),
		"getPrefixForNamespace" => (n, a) -> n.lookup(AS.toString(a[0]), true),
		"toString" => (n, _) -> { var out = new StringBuf(); n.serialize(out, 0); out.toString(); }
	];
	static final documentOps:Map<String, (SwfAvm2XmlNode, Array<Dynamic>)->Dynamic> = [
		"createElement" => (n, a) -> new SwfAvm2XmlNode(n.runtime, 1, AS.toString(a[0])),
		"createTextNode" => (n, a) -> new SwfAvm2XmlNode(n.runtime, 3, AS.toString(a[0])),
		"parseXML" => (n, a) -> { n.parse(AS.toString(a[0])); null; }
	];

	@:avm2Factory("flash.xml.XMLNode")
	public static function createNode(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2XmlNode {
		return new SwfAvm2XmlNode(rt, a.length > 0 ? AS.toInt32(a[0]) : 1, a.length > 1 ? AS.toString(a[1]) : "");
	}

	@:avm2Factory("flash.xml.XMLDocument")
	public static function createDocument(rt:SwfAvm2Runtime, a:Array<Dynamic>):SwfAvm2XmlNode {
		var doc = new SwfAvm2XmlNode(rt, 1, null, true);
		if (a.length > 0 && a[0] != null && !SwfAvm2Undefined.is(a[0])) doc.parse(AS.toString(a[0]));
		return doc;
	}

	function new(rt:SwfAvm2Runtime, type:Int, value:String, isDocument:Bool = false) {
		super();
		runtime = rt;
		document = isDocument;
		tagTypes(document ? ["XMLDocument","flash.xml.XMLDocument","XMLNode","flash.xml.XMLNode"] : ["XMLNode","flash.xml.XMLNode"]);
		values.set("nodeType", type);
		values.set("nodeName", type == 1 ? value : null);
		values.set("nodeValue", type == 1 ? null : value);
		values.set("attributes", new SwfAvm2Record());
		if (document) {
			values.set("ignoreWhite", false);
			values.set("xmlDecl", null);
			values.set("docTypeDecl", null);
		}
		read = resolve;
	}

	function resolve(name:String):Dynamic {
		switch (name) {
			case "parentNode": return parent;
			case "childNodes": return children.copy();
			case "firstChild": return children.length == 0 ? null : children[0];
			case "lastChild": return children.length == 0 ? null : children[children.length-1];
			case "previousSibling", "nextSibling":
				if (parent == null) return null;
				var i = parent.children.indexOf(this) + (name == "nextSibling" ? 1 : -1);
				return i >= 0 && i < parent.children.length ? parent.children[i] : null;
			case "prefix", "localName", "namespaceURI":
				var tag:String = values.get("nodeName");
				if (tag == null) return null;
				var colon = tag.indexOf(":");
				var prefix = colon < 0 ? "" : tag.substr(0, colon);
				if (name == "localName") return tag.substr(colon + 1);
				return name == "prefix" ? prefix : lookup(prefix, false) ?? "";
			default:
		}
		var op = operations.get(name);
		if (op == null && document) op = documentOps.get(name);
		if (op == null) return null;
		var fn = new SwfAvm2Function(runtime, null, null, a -> op(this, a));
		values.set(name, fn);
		return fn;
	}

	function attributes():SwfAvm2Record {
		var attrs = Std.downcast(values.get("attributes"), SwfAvm2Record);
		if (attrs == null) values.set("attributes", attrs = new SwfAvm2Record());
		return attrs;
	}

	function lookup(key:String, reverse:Bool):String {
		var node = this;
		var masked = new Map<String, Bool>();
		while (node != null) {
			for (attr => value in node.attributes().values) {
				if (attr != "xmlns" && !StringTools.startsWith(attr, "xmlns:")) continue;
				var prefix = attr == "xmlns" ? "" : attr.substr(6);
				if (masked.exists(prefix)) continue;
				masked.set(prefix, true);
				if (reverse ? value == key : prefix == key) return reverse ? prefix : AS.toString(value);
			}
			node = node.parent;
		}
		return null;
	}

	function detach():Void {
		if (parent != null) parent.children.remove(this);
		parent = null;
	}

	function insert(value:Dynamic, before:Dynamic):Void {
		var child = Std.downcast(value, SwfAvm2XmlNode);
		if (child == null) runtime.throwAvmError("TypeError", "Expected XMLNode", 2007);
		var ref = Std.downcast(before, SwfAvm2XmlNode);
		if (ref != null && (ref.parent != this || ref == child)) return;
		var ancestor = this;
		while (ancestor != null) {
			if (child == ancestor) runtime.throwAvmError("TypeError", "Cyclic XML tree", 1118);
			ancestor = ancestor.parent;
		}
		child.detach();
		child.parent = this;
		if (ref == null) children.push(child); else children.insert(children.indexOf(ref), child);
	}

	function guardDepth(depth:Int):Void {
		if (depth > MAX_DEPTH) runtime.throwAvmError("RangeError", "XML nesting limit exceeded", 1023);
	}

	function cloneTree(deep:Bool, depth:Int):SwfAvm2XmlNode {
		guardDepth(depth);
		var type:Int = values.get("nodeType");
		var copy = new SwfAvm2XmlNode(runtime, type, values.get(type == 1 ? "nodeName" : "nodeValue"), document);
		for (k => v in attributes().values) copy.attributes().values.set(k, v);
		if (deep) for (child in children) copy.insert(child.cloneTree(true, depth+1), null);
		return copy;
	}

	function parse(text:String):Void {
		var xml:Xml;
		try {
			xml = Xml.parse(text);
		} catch (_:Dynamic) {
			runtime.throwAvmError("TypeError", "Malformed XML", 1088);
			return;
		}
		for (child in children) child.parent = null;
		children.resize(0);
		values.set("xmlDecl", null);
		values.set("docTypeDecl", null);
		importChildren(xml, AS.truthy(values.get("ignoreWhite")), 0);
	}

	function importChildren(source:Xml, trim:Bool, depth:Int):Void {
		guardDepth(depth);
		for (part in source) {
			switch (part.nodeType) {
				case Xml.Element:
					var node = new SwfAvm2XmlNode(runtime, 1, part.nodeName);
					for (attr in part.attributes()) node.attributes().values.set(attr, part.get(attr));
					node.importChildren(part, trim, depth+1);
					insert(node, null);
				case Xml.PCData, Xml.CData:
					var text = part.nodeValue;
					if (text != "" && (!trim || StringTools.trim(text) != "")) insert(new SwfAvm2XmlNode(runtime, 3, text), null);
				case Xml.DocType: if (document) values.set("docTypeDecl", part.toString());
				case Xml.ProcessingInstruction: if (document && StringTools.startsWith(part.nodeValue, "xml")) values.set("xmlDecl", part.toString());
				default:
			}
		}
	}

	function serialize(out:StringBuf, depth:Int):Void {
		guardDepth(depth);
		var tag:String = values.get("nodeName");
		if (document) {
			for (key in ["xmlDecl", "docTypeDecl"]) if (values.get(key) != null) out.add(values.get(key));
		} else if (tag == null) {
			out.add(StringTools.htmlEscape(AS.toString(values.get("nodeValue"))));
			return;
		} else {
			out.add("<" + tag);
			for (attr => v in attributes().values) out.add(' $attr="' + StringTools.htmlEscape(AS.toString(v), true) + '"');
			if (children.length == 0) {
				out.add(" />");
				return;
			}
			out.add(">");
		}
		for (child in children) child.serialize(out, depth+1);
		if (!document) out.add("</" + tag + ">");
	}
}
