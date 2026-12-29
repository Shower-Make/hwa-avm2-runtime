package swf.avm2;

/**
 * Lightweight ActionScript 3 E4X `XML` & `XMLList` runtime objects backed by Haxe `Xml`,
 * supporting `new XML(str)`, `xml.child`, `xml.@attr`, `xml[i]`, `for each (var node:XML in list)`,
 * `length()`, `children()`, `attributes()`, `name()`, `localName()`, `toXMLString()`, and `describeType()`.
 */
class SwfAvm2Xml {
	public final node:Null<Xml>;
	public final attrName:Null<String>;
	public var attrValue:Null<String>;
	var notificationFn:Null<SwfAvm2Function> = null;
	var declaredNs:Null<Array<SwfAvm2Record>> = null;
	var activeNsUri:String = "";
	var activeNsPrefix:Dynamic = "";
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	static var runtimeSettings:haxe.ds.ObjectMap<SwfAvm2Runtime, Map<String, Dynamic>> = new haxe.ds.ObjectMap();

	public static function captureRuntimeSettings(rt:Null<SwfAvm2Runtime>):Null<{ignoreComments:Bool, ignoreProcessingInstructions:Bool, ignoreWhitespace:Bool, prettyIndent:Int, prettyPrinting:Bool}> {
		if (rt == null) return null;
		var m = runtimeSettings.get(rt);
		if (m == null) return null;
		return {
			ignoreComments: m.exists("ignoreComments") ? m.get("ignoreComments") == true : true,
			ignoreProcessingInstructions: m.exists("ignoreProcessingInstructions") ? m.get("ignoreProcessingInstructions") == true : true,
			ignoreWhitespace: m.exists("ignoreWhitespace") ? m.get("ignoreWhitespace") == true : true,
			prettyIndent: m.exists("prettyIndent") ? Std.int(m.get("prettyIndent")) : 2,
			prettyPrinting: m.exists("prettyPrinting") ? m.get("prettyPrinting") == true : true
		};
	}

	public static function restoreRuntimeSettings(rt:Null<SwfAvm2Runtime>, snap:Null<{ignoreComments:Bool, ignoreProcessingInstructions:Bool, ignoreWhitespace:Bool, prettyIndent:Int, prettyPrinting:Bool}>):Void {
		if (rt == null) return;
		if (snap == null) {
			runtimeSettings.remove(rt);
			return;
		}
		var m = runtimeSettings.get(rt);
		if (m == null) {
			m = new Map<String, Dynamic>();
			runtimeSettings.set(rt, m);
		} else {
			m.clear();
		}
		m.set("ignoreComments", snap.ignoreComments);
		m.set("ignoreProcessingInstructions", snap.ignoreProcessingInstructions);
		m.set("ignoreWhitespace", snap.ignoreWhitespace);
		m.set("prettyIndent", snap.prettyIndent);
		m.set("prettyPrinting", snap.prettyPrinting);
	}

	public static function makeDefaultSettingsRecord():SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.values.set("ignoreComments", true);
		r.values.set("ignoreProcessingInstructions", true);
		r.values.set("ignoreWhitespace", true);
		r.values.set("prettyIndent", 2);
		r.values.set("prettyPrinting", true);
		return r;
	}

	public static function getSettingsRecord(rt:Null<SwfAvm2Runtime>):SwfAvm2Record {
		var base = makeDefaultSettingsRecord();
		if (rt == null) return base;
		var m = runtimeSettings.get(rt);
		if (m != null) for (k => v in m) base.values.set(k, v);
		return base;
	}

	public static function applySettingsRecord(rt:Null<SwfAvm2Runtime>, raw:Dynamic):Void {
		if (rt == null) return;
		if (raw == null || SwfAvm2Undefined.is(raw)) {
			runtimeSettings.remove(rt);
			return;
		}
		var rec = Std.downcast(raw, SwfAvm2Record);
		if (rec == null) return;
		var m = runtimeSettings.get(rt);
		if (m == null) {
			m = new Map<String, Dynamic>();
			runtimeSettings.set(rt, m);
		}
		for (k in ["ignoreComments", "ignoreProcessingInstructions", "ignoreWhitespace"])
			if (rec.values.exists(k)) m.set(k, SwfAvm2Builtins.truthy(rec.values.get(k)));
		if (rec.values.exists("prettyIndent")) m.set("prettyIndent", SwfAvm2Builtins.toInt32(rec.values.get("prettyIndent")));
		if (rec.values.exists("prettyPrinting")) m.set("prettyPrinting", SwfAvm2Builtins.truthy(rec.values.get("prettyPrinting")));
	}

	public function new(?node:Xml, ?attrName:String, ?attrValue:String) {
		this.node = node;
		this.attrName = attrName;
		this.attrValue = attrValue;
	}

	public static function parse(raw:Dynamic):SwfAvm2Xml {
		if (raw == null || SwfAvm2Undefined.is(raw))
			return new SwfAvm2Xml(Xml.createElement("xml"));
		if (Std.isOfType(raw, SwfAvm2Xml))
			return cast raw;
		if (Std.isOfType(raw, SwfAvm2XmlList)) {
			var list:SwfAvm2XmlList = cast raw;
			if (list.items.length == 1)
				return list.items[0];
			var wrap = Xml.createElement("xml");
			for (it in list.items)
				if (it.node != null)
					wrap.addChild(Xml.parse(it.node.toString()).firstElement() ?? Xml.createPCData(it.toValueString()));
			return new SwfAvm2Xml(wrap);
		}
		var text = StringTools.trim(SwfAvm2Builtins.toString(raw));
		if (text.length > 0 && text.charCodeAt(0) == 0xFEFF)
			text = text.substr(1);
		// Strip leading XML declaration <?xml ... ?> if present
		while (StringTools.startsWith(text, "<?")) {
			var endDecl = text.indexOf("?>");
			if (endDecl < 0)
				break;
			text = StringTools.trim(text.substr(endDecl + 2));
		}
		if (text == "")
			return new SwfAvm2Xml(Xml.createPCData(""));
		var doc = Xml.parse(text);
		var firstElem = doc.firstElement();
		if (firstElem != null)
			return new SwfAvm2Xml(firstElem);
		return new SwfAvm2Xml(Xml.createPCData(text));
	}

	static function methodReturnTypeName(runtime:SwfAvm2Runtime, mt:SwfAbcModule.AbcMethodTrait):String {
		if (runtime == null || mt == null || mt.unitIndex < 0 || mt.unitIndex >= runtime.module.units.length || runtime.module.units[mt.unitIndex] == null)
			return "*";
		var abc = runtime.module.units[mt.unitIndex].abc;
		if (mt.methodIndex < 0 || mt.methodIndex >= abc.methodTypes.length)
			return "*";
		var mType = abc.methodTypes[mt.methodIndex];
		if (mType.ret == null)
			return "void";
		if (mType.ret.asInt() == 0)
			return "*";
		return formatQName(SwfAbcModule.qualifiedName(abc, mType.ret, true));
	}

	static function methodFirstParamTypeName(runtime:SwfAvm2Runtime, mt:SwfAbcModule.AbcMethodTrait):String {
		if (runtime == null || mt == null || mt.unitIndex < 0 || mt.unitIndex >= runtime.module.units.length || runtime.module.units[mt.unitIndex] == null)
			return "*";
		var abc = runtime.module.units[mt.unitIndex].abc;
		if (mt.methodIndex < 0 || mt.methodIndex >= abc.methodTypes.length)
			return "*";
		var mType = abc.methodTypes[mt.methodIndex];
		if (mType.args == null || mType.args.length == 0 || mType.args[0] == null || mType.args[0].asInt() == 0)
			return "*";
		return formatQName(SwfAbcModule.qualifiedName(abc, mType.args[0], true));
	}

	static function appendClassTraits(parent:Xml, runtime:SwfAvm2Runtime, cls:SwfAbcModule.AbcClassInfo, isStatic:Bool):Void {
		if (cls == null)
			return;
		if (!isStatic) {
			var seenExt:Map<String, Bool> = new Map();
			var sup = cls.superClass;
			var lastBaseName = cls.superName;
			while (sup != null) {
				var extQ = formatQName(sup.qualifiedName);
				if (!seenExt.exists(extQ)) {
					seenExt.set(extQ, true);
					var extNode = Xml.createElement("extendsClass");
					extNode.set("type", extQ);
					parent.addChild(extNode);
				}
				lastBaseName = sup.superName;
				sup = sup.superClass;
			}
			if (lastBaseName != null && lastBaseName != "") {
				var tailQ = formatQName(lastBaseName);
				if (!seenExt.exists(tailQ)) {
					seenExt.set(tailQ, true);
					var extNode = Xml.createElement("extendsClass");
					extNode.set("type", tailQ);
					parent.addChild(extNode);
				}
			}
			if (cls.qualifiedName != "Object" && !seenExt.exists("Object")) {
				var objExt = Xml.createElement("extendsClass");
				objExt.set("type", "Object");
				parent.addChild(objExt);
			}

			var seenIface:Map<String, Bool> = new Map();
			var curIfaceCls:Null<SwfAbcModule.AbcClassInfo> = cls;
			while (curIfaceCls != null) {
				for (ifName in curIfaceCls.interfaceNames) {
					var ifQ = formatQName(ifName);
					if (!seenIface.exists(ifQ)) {
						seenIface.set(ifQ, true);
						var ifNode = Xml.createElement("implementsInterface");
						ifNode.set("type", ifQ);
						parent.addChild(ifNode);
					}
				}
				curIfaceCls = curIfaceCls.superClass;
			}
		}

		var slotsMap = isStatic ? cls.staticSlotsByName : cls.slotsByName;
		var seenVar:Map<String, Bool> = new Map();
		for (k => st in slotsMap) {
			if (st.isPublic != true || k.indexOf(":") >= 0 || seenVar.exists(st.name))
				continue;
			seenVar.set(st.name, true);
			var vNode = Xml.createElement(st.isConst ? "constant" : "variable");
			vNode.set("name", st.name);
			vNode.set("type", formatQName(st.typeName));
			parent.addChild(vNode);
		}

		var gettersMap = isStatic ? cls.staticGetters : cls.getters;
		var settersMap = isStatic ? cls.staticSetters : cls.setters;
		var seenAcc:Map<String, Bool> = new Map();
		for (k => gt in gettersMap) {
			if (gt.isPublic != true || k.indexOf(":") >= 0 || seenAcc.exists(gt.name))
				continue;
			seenAcc.set(gt.name, true);
			var stPair = settersMap.get(gt.name);
			var hasPublicSetter = stPair != null && stPair.isPublic == true;
			var aNode = Xml.createElement("accessor");
			aNode.set("name", gt.name);
			aNode.set("access", hasPublicSetter ? "readwrite" : "readonly");
			aNode.set("type", methodReturnTypeName(runtime, gt));
			if (gt.declaringClass != null)
				aNode.set("declaredBy", formatQName(gt.declaringClass.qualifiedName));
			parent.addChild(aNode);
		}
		for (k => stt in settersMap) {
			if (stt.isPublic != true || k.indexOf(":") >= 0 || seenAcc.exists(stt.name))
				continue;
			seenAcc.set(stt.name, true);
			var aNode = Xml.createElement("accessor");
			aNode.set("name", stt.name);
			aNode.set("access", "writeonly");
			aNode.set("type", methodFirstParamTypeName(runtime, stt));
			if (stt.declaringClass != null)
				aNode.set("declaredBy", formatQName(stt.declaringClass.qualifiedName));
			parent.addChild(aNode);
		}

		var methodsMap = isStatic ? cls.staticMethods : cls.methods;
		var seenMeth:Map<String, Bool> = new Map();
		for (k => mt in methodsMap) {
			if (mt.isPublic != true || k.indexOf(":") >= 0 || seenMeth.exists(mt.name))
				continue;
			seenMeth.set(mt.name, true);
			var mNode = Xml.createElement("method");
			mNode.set("name", mt.name);
			if (mt.declaringClass != null)
				mNode.set("declaredBy", formatQName(mt.declaringClass.qualifiedName));
			mNode.set("returnType", methodReturnTypeName(runtime, mt));
			if (runtime != null && mt.unitIndex >= 0 && mt.unitIndex < runtime.module.units.length && runtime.module.units[mt.unitIndex] != null) {
				var abc = runtime.module.units[mt.unitIndex].abc;
				if (mt.methodIndex >= 0 && mt.methodIndex < abc.methodTypes.length) {
					var mType = abc.methodTypes[mt.methodIndex];
					var optCount = (mType.extra != null && mType.extra.defaultParameters != null) ? mType.extra.defaultParameters.length : 0;
					var optStart = mType.args.length - optCount;
					for (pIdx in 0...mType.args.length) {
						var pArg = mType.args[pIdx];
						var pTypeName = (pArg == null || pArg.asInt() == 0) ? "*" : formatQName(SwfAbcModule.qualifiedName(abc, pArg, true));
						var pNode = Xml.createElement("parameter");
						pNode.set("index", Std.string(pIdx + 1));
						pNode.set("type", pTypeName);
						pNode.set("optional", pIdx >= optStart ? "true" : "false");
						mNode.addChild(pNode);
					}
				}
			}
			parent.addChild(mNode);
		}
	}

	public static function describeObject(runtime:SwfAvm2Runtime, target:Dynamic):SwfAvm2Xml {
		var root = Xml.createElement("type");
		if (target == null || SwfAvm2Undefined.is(target)) {
			root.set("name", "null");
			return new SwfAvm2Xml(root);
		}
		if (Std.isOfType(target, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast target;
			root.set("name", formatQName(obj.className));
			var cls = obj.classInfo;
			if (cls != null) {
				if (obj.isStaticContainer) {
					root.set("base", "Class");
					root.set("isDynamic", "true");
					root.set("isFinal", "true");
					root.set("isStatic", "true");
					appendClassTraits(root, runtime, cls, true);
					var factory = Xml.createElement("factory");
					factory.set("type", formatQName(cls.qualifiedName));
					appendClassTraits(factory, runtime, cls, false);
					root.addChild(factory);
				} else {
					if (cls.superName != null)
						root.set("base", formatQName(cls.superName));
					root.set("isDynamic", cls.isSealed ? "false" : "true");
					root.set("isFinal", "false");
					root.set("isStatic", "false");
					appendClassTraits(root, runtime, cls, false);
				}
			}
			for (dk in obj.dynPropKeys()) {
				if (StringTools.startsWith(dk, "__ev_"))
					continue;
				var vNode = Xml.createElement("variable");
				vNode.set("name", dk);
				vNode.set("type", "*");
				root.addChild(vNode);
			}
			return new SwfAvm2Xml(root);
		}
		if (Std.isOfType(target, SwfAvm2Class)) {
			var clsObj:SwfAvm2Class = cast target;
			root.set("name", formatQName(clsObj.className));
			root.set("base", "Class");
			root.set("isDynamic", "true");
			root.set("isFinal", "true");
			root.set("isStatic", "true");
			if (clsObj.classInfo != null) {
				var stObj = runtime.ensureClassStatics(clsObj.classInfo);
				return describeObject(runtime, stObj);
			}
			var factory = Xml.createElement("factory");
			factory.set("type", formatQName(clsObj.className));
			root.addChild(factory);
			return new SwfAvm2Xml(root);
		}
		if (Std.isOfType(target, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast target;
			root.set("name", rec.primaryQualifiedTypeName() ?? "Object");
			for (k in rec.values.keys()) {
				if (k == SwfAvm2Record.TYPES_TAG || StringTools.startsWith(k, "__"))
					continue;
				var vNode = Xml.createElement("variable");
				vNode.set("name", k);
				vNode.set("type", "*");
				root.addChild(vNode);
			}
			return new SwfAvm2Xml(root);
		}
		root.set("name", "Object");
		return new SwfAvm2Xml(root);
	}

	static function formatQName(name:String):String {
		if (name == null || name.indexOf("::") >= 0)
			return name;
		var dot = name.lastIndexOf(".");
		return dot < 0 ? name : (name.substr(0, dot) + "::" + name.substr(dot + 1));
	}

	public function toValueString():String {
		if (attrName != null)
			return attrValue ?? "";
		if (node == null)
			return "";
		if (node.nodeType == Xml.PCData || node.nodeType == Xml.CData)
			return node.nodeValue ?? "";
		if (node.nodeType == Xml.Element) {
			var hasChildElem = false;
			var buf = new StringBuf();
			for (ch in node) {
				if (ch.nodeType == Xml.Element) {
					hasChildElem = true;
					break;
				}
				if (ch.nodeType == Xml.PCData || ch.nodeType == Xml.CData)
					buf.add(ch.nodeValue);
			}
			if (!hasChildElem)
				return buf.toString();
			return node.toString();
		}
		return node.toString();
	}

	function insertChildren(value:Dynamic, where:String):SwfAvm2Xml {
		if (attrName != null || node == null || node.nodeType != Xml.Element) return this;
		var pending:Array<Xml> = [];
		function append(v:Dynamic) {
			var item = Std.downcast(v, SwfAvm2Xml);
			if (item != null && item.attrName == null && item.node != null && item.node.nodeType == Xml.Element)
				pending.push(Xml.parse(item.node.toString()).firstElement());
			else
				pending.push(Xml.createPCData(SwfAvm2Builtins.toString(v)));
		}
		if (Std.isOfType(value, SwfAvm2XmlList)) {
			for (item in (cast value : SwfAvm2XmlList).items) append(item);
		} else append(value);
		if (where == "setChildren")
			for (child in [for (c in node) c]) node.removeChild(child);
		for (i in 0...pending.length) {
			if (where == "prependChild") node.insertChild(pending[i], i);
			else node.addChild(pending[i]);
		}
		return this;
	}

	public function getProperty(runtime:SwfAvm2Runtime, prop:String):Dynamic {
		if (prop == "0")
			return this;
		var idx = Std.parseInt(prop);
		if (idx != null && Std.string(idx) == prop)
			return idx == 0 ? this : SwfAvm2Undefined.VALUE;

		if (StringTools.startsWith(prop, "@")) {
			var aName = prop.substr(1);
			if (node == null || node.nodeType != Xml.Element)
				return new SwfAvm2XmlList([]);
			if (aName == "*") {
				var allAttrs:Array<SwfAvm2Xml> = [];
				for (ak in node.attributes())
					allAttrs.push(new SwfAvm2Xml(node, ak, node.get(ak)));
				return new SwfAvm2XmlList(allAttrs);
			}
			var av = node.get(aName);
			return av == null ? new SwfAvm2XmlList([]) : new SwfAvm2XmlList([new SwfAvm2Xml(node, aName, av)]);
		}

		switch (prop) {
			case "toString", "valueOf":
				return new SwfAvm2Function(runtime, null, null, _ -> toValueString());
			case "toXMLString":
				return new SwfAvm2Function(runtime, null, null, _ -> attrName != null ? (attrValue ?? "") : (node == null ? "" : node.toString()));
			case "length":
				return new SwfAvm2Function(runtime, null, null, _ -> 1);
			case "name", "localName":
				return new SwfAvm2Function(runtime, null, null, _ -> attrName != null ? attrName : (node != null && node.nodeType == Xml.Element ? node.nodeName : null));
			case "appendChild", "prependChild", "setChildren":
				return new SwfAvm2Function(runtime, null, null, args -> insertChildren(args[0], prop));
			case "copy":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (attrName != null || node == null) return new SwfAvm2Xml(null, attrName, attrValue);
					return node.nodeType == Xml.Element ? parse(node.toString()) : new SwfAvm2Xml(Xml.createPCData(node.nodeValue));
				});
			case "child":
				return new SwfAvm2Function(runtime, null, null, args -> {
					var nm = SwfAvm2Builtins.toString(args[0]);
					var i = Std.parseInt(nm);
					if (i == null || Std.string(i) != nm) return childElements(nm);
					var found = [];
					if (node != null && node.nodeType == Xml.Element)
						for (ch in node) if (i-- == 0) { found.push(new SwfAvm2Xml(ch)); break; }
					return new SwfAvm2XmlList(found);
				});
			case "descendants":
				return new SwfAvm2Function(runtime, null, null, args -> descendants(args.length == 0 ? "*" : SwfAvm2Builtins.toString(args[0])));
			case "nodeKind":
				return new SwfAvm2Function(runtime, null, null, _ -> attrName != null ? "attribute" :
					node != null && node.nodeType == Xml.Element ? "element" : "text");
			case "children":
				return new SwfAvm2Function(runtime, null, null, _ -> childElements("*"));
			case "elements":
				return new SwfAvm2Function(runtime, null, null, args -> {
					var nm = args != null && args.length > 0 && args[0] != null && !SwfAvm2Undefined.is(args[0]) ? SwfAvm2Builtins.toString(args[0]) : "*";
					return childElements(nm);
				});
			case "attribute":
				return new SwfAvm2Function(runtime, null, null, args -> {
					var nm = args != null && args.length > 0 ? SwfAvm2Builtins.toString(args[0]) : "";
					return getProperty(runtime, "@" + nm);
				});
			case "attributes":
				return new SwfAvm2Function(runtime, null, null, _ -> getProperty(runtime, "@*"));
			case "hasOwnProperty":
				return new SwfAvm2Function(runtime, null, null, args -> {
					var nm = args != null && args.length > 0 ? SwfAvm2Builtins.toString(args[0]) : "";
					if (StringTools.startsWith(nm, "@"))
						return node != null && node.nodeType == Xml.Element && node.exists(nm.substr(1));
					return childElements(nm).items.length > 0;
				});
			case "propertyIsEnumerable":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args == null || args.length == 0) return false;
					return SwfAvm2Builtins.toString(args[0]) == "0";
				});
			case "toJSON":
				return new SwfAvm2Function(runtime, null, null, _ -> "XML");
			case "text":
				return new SwfAvm2Function(runtime, null, null, _ -> textChildren());
			case "comments":
				return new SwfAvm2Function(runtime, null, null, _ -> kindChildren(Xml.Comment));
			case "processingInstructions":
				return new SwfAvm2Function(runtime, null, null, _ -> kindChildren(Xml.ProcessingInstruction));
			case "parent":
				return new SwfAvm2Function(runtime, null, null, _ -> parentXml());
			case "childIndex":
				return new SwfAvm2Function(runtime, null, null, _ -> computeChildIndex());
			case "hasComplexContent":
				return new SwfAvm2Function(runtime, null, null, _ -> checkComplexContent());
			case "hasSimpleContent":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (node != null && (node.nodeType == Xml.Comment || node.nodeType == Xml.ProcessingInstruction)) return false;
					return !checkComplexContent();
				});
			case "contains":
				return new SwfAvm2Function(runtime, null, null, args -> args != null && args.length > 0 && equalsXml(args[0]));
			case "normalize":
				return new SwfAvm2Function(runtime, null, null, _ -> { normalizeNode(); this; });
			case "setName":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args != null && args.length > 0 && node != null && node.nodeType == Xml.Element)
						node.nodeName = SwfAvm2Builtins.toString(args[0]);
					null;
				});
			case "setLocalName":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args != null && args.length > 0 && node != null && node.nodeType == Xml.Element) {
						var local = SwfAvm2Builtins.toString(args[0]);
						var col = node.nodeName.indexOf(":");
						node.nodeName = col >= 0 ? node.nodeName.substr(0, col + 1) + local : local;
					}
					null;
				});
			case "insertChildAfter":
				return new SwfAvm2Function(runtime, null, null, args -> insertRelative(args, true));
			case "insertChildBefore":
				return new SwfAvm2Function(runtime, null, null, args -> insertRelative(args, false));
			case "replace":
				return new SwfAvm2Function(runtime, null, null, args -> replaceChildren(args));
			case "namespace":
				return new SwfAvm2Function(runtime, null, null, args -> resolveNamespace(runtime, args));
			case "addNamespace":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args != null && args.length > 0) {
						var ns = coerceNsRecord(runtime, args[0]);
						if (declaredNs == null) declaredNs = [];
						var uri = SwfAvm2Builtins.toString(ns.values.get("uri"));
						declaredNs = [for (d in declaredNs) if (SwfAvm2Builtins.toString(d.values.get("uri")) != uri) d];
						declaredNs.push(ns);
					}
					this;
				});
			case "removeNamespace":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args != null && args.length > 0 && declaredNs != null) {
						var ns = coerceNsRecord(runtime, args[0]);
						var uri = SwfAvm2Builtins.toString(ns.values.get("uri"));
						if (uri != activeNsUri)
							declaredNs = [for (d in declaredNs) if (SwfAvm2Builtins.toString(d.values.get("uri")) != uri) d];
					}
					this;
				});
			case "setNamespace":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args != null && args.length > 0) {
						var ns = coerceNsRecord(runtime, args[0]);
						activeNsUri = SwfAvm2Builtins.toString(ns.values.get("uri"));
						activeNsPrefix = ns.values.get("prefix");
					}
					null;
				});
			case "namespaceDeclarations":
				return new SwfAvm2Function(runtime, null, null, _ -> declaredNs != null ? declaredNs.copy() : ([] : Array<Dynamic>));
			case "inScopeNamespaces":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					var res:Array<Dynamic> = [SwfAvm2Sampler.namespaceFactory(runtime, [activeNsPrefix == null || SwfAvm2Undefined.is(activeNsPrefix) ? "" : activeNsPrefix, activeNsUri])];
					if (declaredNs != null) for (d in declaredNs) res.push(d);
					res;
				});
			case "notification":
				return new SwfAvm2Function(runtime, null, null, _ -> notificationFn);
			case "setNotification":
				return new SwfAvm2Function(runtime, null, null, args -> {
					notificationFn = args != null && args.length > 0 ? Std.downcast(args[0], SwfAvm2Function) : null;
					null;
				});
			default:
		}
		return childElements(prop);
	}

	public function setProperty(prop:String, value:Dynamic):Bool {
		if (StringTools.startsWith(prop, "@")) {
			if (node != null && node.nodeType == Xml.Element)
				node.set(prop.substr(1), SwfAvm2Builtins.toString(value));
			return true;
		}
		return true;
	}

	public function childElements(name:String):SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		if (node != null && node.nodeType == Xml.Element) {
			for (ch in node.elements()) {
				if (name == "*" || ch.nodeName == name)
					out.push(new SwfAvm2Xml(ch));
			}
		}
		return new SwfAvm2XmlList(out);
	}

	public function descendants(name:String):SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		function walk(n:Xml):Void {
			if (n == null || n.nodeType != Xml.Element)
				return;
			if (StringTools.startsWith(name, "@")) {
				var an = name.substr(1);
				if (an == "*") {
					for (ak in n.attributes())
						out.push(new SwfAvm2Xml(n, ak, n.get(ak)));
				} else if (n.exists(an)) {
					out.push(new SwfAvm2Xml(n, an, n.get(an)));
				}
			}
			for (ch in n.elements()) {
				if (!StringTools.startsWith(name, "@") && (name == "*" || ch.nodeName == name))
					out.push(new SwfAvm2Xml(ch));
				walk(ch);
			}
		}
		if (node != null)
			walk(node);
		return new SwfAvm2XmlList(out);
	}
	public function textChildren():SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		if (node != null && node.nodeType == Xml.Element) {
			for (ch in node)
				if (ch.nodeType == Xml.PCData || ch.nodeType == Xml.CData)
					out.push(new SwfAvm2Xml(ch));
		}
		return new SwfAvm2XmlList(out);
	}

	public function kindChildren(kind:Xml.XmlType):SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		if (node != null && node.nodeType == Xml.Element) {
			for (ch in node)
				if (ch.nodeType == kind)
					out.push(new SwfAvm2Xml(ch));
		}
		return new SwfAvm2XmlList(out);
	}

	public function parentXml():Dynamic {
		if (attrName != null && node != null) return new SwfAvm2Xml(node);
		if (node == null || node.parent == null || node.parent.nodeType == Xml.Document) return SwfAvm2Undefined.VALUE;
		return new SwfAvm2Xml(node.parent);
	}

	public function computeChildIndex():Int {
		if (attrName != null || node == null || node.parent == null || node.parent.nodeType == Xml.Document) return -1;
		var i = 0;
		for (ch in node.parent) {
			if (ch == node) return i;
			i++;
		}
		return -1;
	}

	public function checkComplexContent():Bool {
		if (attrName != null || node == null || node.nodeType != Xml.Element) return false;
		for (ch in node.elements()) return true;
		return false;
	}

	public function equalsXml(other:Dynamic):Bool {
		if (other == this) return true;
		var ox = Std.downcast(other, SwfAvm2Xml);
		if (ox == null) return false;
		if (attrName != null || ox.attrName != null)
			return attrName == ox.attrName && (attrValue ?? "") == (ox.attrValue ?? "");
		if (node == ox.node) return true;
		if (node == null || ox.node == null) return false;
		return node.toString() == ox.node.toString();
	}

	public function normalizeNode():Void {
		if (node == null || node.nodeType != Xml.Element) return;
		var children = [for (c in node) c];
		for (c in children) node.removeChild(c);
		var pendingText:Null<StringBuf> = null;
		for (c in children) {
			if (c.nodeType == Xml.PCData) {
				if (c.nodeValue != "") {
					if (pendingText == null) pendingText = new StringBuf();
					pendingText.add(c.nodeValue);
				}
			} else {
				if (pendingText != null) {
					node.addChild(Xml.createPCData(pendingText.toString()));
					pendingText = null;
				}
				if (c.nodeType == Xml.Element) new SwfAvm2Xml(c).normalizeNode();
				node.addChild(c);
			}
		}
		if (pendingText != null) node.addChild(Xml.createPCData(pendingText.toString()));
	}

	static function toXmlNodes(val:Dynamic):Array<Xml> {
		if (val == null || SwfAvm2Undefined.is(val)) return [];
		if (Std.isOfType(val, SwfAvm2Xml)) {
			var x:SwfAvm2Xml = cast val;
			return x.node != null ? [Xml.parse(x.node.toString()).firstChild() ?? Xml.createPCData(x.toValueString())] : [Xml.createPCData(x.toValueString())];
		}
		if (Std.isOfType(val, SwfAvm2XmlList)) {
			var out:Array<Xml> = [];
			for (it in (cast val : SwfAvm2XmlList).items)
				for (n in toXmlNodes(it)) out.push(n);
			return out;
		}
		var parsed = parse(val);
		return parsed.node != null ? [parsed.node] : [];
	}

	function insertRelative(args:Array<Dynamic>, after:Bool):Dynamic {
		if (node == null || node.nodeType != Xml.Element || args == null || args.length < 2) return SwfAvm2Undefined.VALUE;
		var anchorVal = args[0];
		var newNodes = toXmlNodes(args[1]);
		if (anchorVal == null) {
			if (after) {
				var existing = [for (c in node) c];
				for (c in existing) node.removeChild(c);
				for (n in newNodes) node.addChild(n);
				for (c in existing) node.addChild(c);
			} else {
				for (n in newNodes) node.addChild(n);
			}
			return this;
		}
		var anchor = Std.downcast(anchorVal, SwfAvm2Xml);
		if (anchor == null || anchor.node == null) return SwfAvm2Undefined.VALUE;
		var existing = [for (c in node) c];
		var found = false;
		for (c in existing) if (c == anchor.node || c.toString() == anchor.node.toString()) { found = true; break; }
		if (!found) return SwfAvm2Undefined.VALUE;
		for (c in existing) node.removeChild(c);
		var matched = false;
		for (c in existing) {
			if (!matched && (c == anchor.node || c.toString() == anchor.node.toString())) {
				matched = true;
				if (after) {
					node.addChild(c);
					for (n in newNodes) node.addChild(n);
				} else {
					for (n in newNodes) node.addChild(n);
					node.addChild(c);
				}
			} else {
				node.addChild(c);
			}
		}
		return this;
	}

	function replaceChildren(args:Array<Dynamic>):SwfAvm2Xml {
		if (node == null || node.nodeType != Xml.Element || args == null || args.length < 2) return this;
		var prop = SwfAvm2Builtins.toString(args[0]);
		var newNodes = toXmlNodes(args[1]);
		var idx = Std.parseInt(prop);
		var existing = [for (c in node) c];
		for (c in existing) node.removeChild(c);
		if (idx != null && Std.string(idx) == prop) {
			for (i in 0...existing.length) {
				if (i == idx) for (n in newNodes) node.addChild(n);
				else node.addChild(existing[i]);
			}
			return this;
		}
		var inserted = false;
		for (c in existing) {
			if (prop == "*" || (c.nodeType == Xml.Element && c.nodeName == prop)) {
				if (!inserted) {
					for (n in newNodes) node.addChild(n);
					inserted = true;
				}
			} else {
				node.addChild(c);
			}
		}
		return this;
	}

	static function coerceNsRecord(rt:SwfAvm2Runtime, raw:Dynamic):SwfAvm2Record {
		var rec = Std.downcast(raw, SwfAvm2Record);
		if (rec != null && rec.matchesTaggedType("Namespace")) return rec;
		return SwfAvm2Sampler.namespaceFactory(rt, [raw]);
	}

	function resolveNamespace(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		if (args == null || args.length == 0 || args[0] == null || SwfAvm2Undefined.is(args[0]))
			return SwfAvm2Sampler.namespaceFactory(rt, [activeNsPrefix == null || SwfAvm2Undefined.is(activeNsPrefix) ? "" : activeNsPrefix, activeNsUri]);
		var pref = SwfAvm2Builtins.toString(args[0]);
		if (pref == "" && activeNsUri == "") return SwfAvm2Sampler.namespaceFactory(rt, ["", ""]);
		if (declaredNs != null) {
			for (d in declaredNs)
				if (SwfAvm2Builtins.toString(d.values.get("prefix")) == pref) return d;
		}
		return SwfAvm2Undefined.VALUE;
	}
}

class SwfAvm2XmlList {
	public final items:Array<SwfAvm2Xml>;
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(items:Array<SwfAvm2Xml>) {
		this.items = items;
	}

	public function toValueString():String {
		if (items.length == 0)
			return "";
		if (items.length == 1)
			return items[0].toValueString();
		return [for (it in items) it.attrName != null ? (it.attrValue ?? "") : (it.node == null ? "" : it.node.toString())].join("\n");
	}

	public function getProperty(runtime:SwfAvm2Runtime, prop:String):Dynamic {
		var idx = Std.parseInt(prop);
		if (idx != null && Std.string(idx) == prop)
			return idx >= 0 && idx < items.length ? items[idx] : SwfAvm2Undefined.VALUE;

		switch (prop) {
			case "toString", "valueOf":
				return new SwfAvm2Function(runtime, null, null, _ -> toValueString());
			case "toXMLString":
				return new SwfAvm2Function(runtime, null, null, _ -> [for (it in items) it.node != null ? it.node.toString() : it.toValueString()].join("\n"));
			case "length":
				return new SwfAvm2Function(runtime, null, null, _ -> items.length);
			case "children":
				return new SwfAvm2Function(runtime, null, null, _ -> collectProp(runtime, "*"));
			case "attribute":
				return new SwfAvm2Function(runtime, null, null, args -> {
					var nm = args != null && args.length > 0 ? SwfAvm2Builtins.toString(args[0]) : "";
					return collectProp(runtime, "@" + nm);
				});
			case "attributes":
				return new SwfAvm2Function(runtime, null, null, _ -> collectProp(runtime, "@*"));
			case "copy":
				return new SwfAvm2Function(runtime, null, null, _ -> new SwfAvm2XmlList([
					for (it in items) (cast (cast it.getProperty(runtime, "copy") : SwfAvm2Function).call([]) : SwfAvm2Xml)
				]));
			case "descendants":
				return new SwfAvm2Function(runtime, null, null, args -> descendants(args == null || args.length == 0 || args[0] == null || SwfAvm2Undefined.is(args[0]) ? "*" : SwfAvm2Builtins.toString(args[0])));
			case "text":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					var out:Array<SwfAvm2Xml> = [];
					for (it in items) for (t in it.textChildren().items) out.push(t);
					new SwfAvm2XmlList(out);
				});
			case "comments":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					var out:Array<SwfAvm2Xml> = [];
					for (it in items) for (t in it.kindChildren(Xml.Comment).items) out.push(t);
					new SwfAvm2XmlList(out);
				});
			case "processingInstructions":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					var out:Array<SwfAvm2Xml> = [];
					for (it in items) for (t in it.kindChildren(Xml.ProcessingInstruction).items) out.push(t);
					new SwfAvm2XmlList(out);
				});
			case "contains":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args == null || args.length == 0) return false;
					for (it in items) if (it.equalsXml(args[0])) return true;
					false;
				});
			case "hasComplexContent":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (items.length == 0) return false;
					if (items.length == 1) return items[0].checkComplexContent();
					for (it in items) if (it.node != null && it.node.nodeType == Xml.Element) return true;
					false;
				});
			case "hasSimpleContent":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (items.length == 0) return true;
					if (items.length == 1) return !(items[0].checkComplexContent());
					for (it in items) if (it.node != null && it.node.nodeType == Xml.Element) return false;
					true;
				});
			case "normalize":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					for (it in items) it.normalizeNode();
					this;
				});
			case "parent":
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (items.length == 0) return SwfAvm2Undefined.VALUE;
					var firstParent = items[0].parentXml();
					if (SwfAvm2Undefined.is(firstParent)) return SwfAvm2Undefined.VALUE;
					for (i in 1...items.length) {
						var p = items[i].parentXml();
						if (SwfAvm2Undefined.is(p) || !(cast firstParent : SwfAvm2Xml).equalsXml(p)) return SwfAvm2Undefined.VALUE;
					}
					firstParent;
				});
			case "propertyIsEnumerable":
				return new SwfAvm2Function(runtime, null, null, args -> {
					if (args == null || args.length == 0) return false;
					var s = SwfAvm2Builtins.toString(args[0]);
					var i = Std.parseInt(s);
					i != null && Std.string(i) == s && i >= 0 && i < items.length;
				});
			case "toJSON":
				return new SwfAvm2Function(runtime, null, null, _ -> "XMLList");
			case "addNamespace", "childIndex", "inScopeNamespaces", "insertChildAfter", "insertChildBefore",
				"namespace", "namespaceDeclarations", "removeNamespace", "replace", "setLocalName", "setName", "setNamespace":
				if (items.length == 1) return items[0].getProperty(runtime, prop);
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (runtime != null) runtime.throwAvmError("TypeError", 'The $prop method only works on lists containing one item.', 1086);
					null;
				});
			default:
		}
		if (items.length == 1 && (prop == "name" || prop == "localName" || prop == "hasOwnProperty" || prop == "elements" || prop == "appendChild" || prop == "prependChild" || prop == "setChildren" || prop == "child" || prop == "nodeKind"))
			return items[0].getProperty(runtime, prop);
		return collectProp(runtime, prop);
	}

	function collectProp(runtime:SwfAvm2Runtime, prop:String):SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		for (it in items) {
			var sub = it.getProperty(runtime, prop);
			if (Std.isOfType(sub, SwfAvm2XmlList)) {
				for (s in (cast sub : SwfAvm2XmlList).items)
					out.push(s);
			} else if (Std.isOfType(sub, SwfAvm2Xml)) {
				out.push(cast sub);
			}
		}
		return new SwfAvm2XmlList(out);
	}

	public function descendants(name:String):SwfAvm2XmlList {
		var out:Array<SwfAvm2Xml> = [];
		for (it in items)
			for (d in it.descendants(name).items)
				out.push(d);
		return new SwfAvm2XmlList(out);
	}
}
