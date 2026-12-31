package swf.avm2;

import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;

import swf.avm2.SwfAvm2Record;

/** Standard ECMAScript / ActionScript 3 Core Builtins (Object, Array, String, RegExp, Number, int, uint, Boolean, Math, Error, Function, URI). */
class SwfAvm2Builtins {
	public static inline var SORT_CASEINSENSITIVE:Int = 1;
	public static inline var SORT_DESCENDING:Int = 2;
	public static inline var SORT_UNIQUESORT:Int = 4;
	public static inline var SORT_RETURNINDEXEDARRAY:Int = 8;
	public static inline var SORT_NUMERIC:Int = 16;

	public static function isErrorClassName(name:String):Bool {
		return switch (name) {
			case "Error", "TypeError", "ReferenceError", "RangeError", "ArgumentError", "VerifyError", "SecurityError", "SyntaxError",
				"URIError", "EvalError", "DefinitionError", "EOFError", "flash.errors.EOFError", "IOError", "flash.errors.IOError",
				"IllegalOperationError", "flash.errors.IllegalOperationError", "MemoryError", "flash.errors.MemoryError":
				true;
			default:
				false;
		};
	}

	public static function shortErrorClassName(name:String):String {
		var dot = name.lastIndexOf(".");
		var col = name.lastIndexOf(":");
		var cut = dot > col ? dot : col;
		return cut >= 0 ? name.substr(cut + 1) : name;
	}

	public static function construct(name:String, args:Array<Dynamic>, ?runtime:SwfAvm2Runtime):Dynamic {
		var hasArg0 = args != null && args.length > 0;
		var value:Dynamic = hasArg0 ? args[0] : (SwfAvm2Undefined.VALUE : Dynamic);
		if (isErrorClassName(name)) {
			var shortName = shortErrorClassName(name);
			var err = new SwfAvm2Record();
			err.values.set("__errorClass", shortName);
			err.values.set("name", shortName);
			err.values.set("message", !hasArg0 || SwfAvm2Undefined.is(value) ? "" : toString(value));
			err.values.set("errorID", args != null && args.length > 1 ? toInt32(args[1]) : 0);
			return (err : Dynamic);
		}
		switch (name) {
			case "int":
				return (toInt32(value) : Dynamic);
			case "uint":
				return (toUInt(value) : Dynamic);
			case "Number":
				return (!hasArg0 ? 0.0 : toNumber(value) : Dynamic);
			case "String":
				return (!hasArg0 ? "" : toString(value) : Dynamic);
			case "Boolean":
				return (!hasArg0 ? false : truthy(value) : Dynamic);
			case "Object", "Math":
				return (new SwfAvm2Record() : Dynamic);
			case "Array":
				if (args != null && args.length == 1 && (Std.isOfType(value, Int) || Std.isOfType(value, Float))) {
					var numLen = toNumber(value);
					if (!Math.isFinite(numLen) || numLen < 0 || Math.floor(numLen) != numLen) {
						if (runtime != null)
							runtime.throwAvmError("RangeError", 'Array length $value is not a non-negative integer', 1005);
						return ([] : Array<Dynamic>);
					}
					var length = Std.int(Math.min(1000000, numLen));
					return ([for (_ in 0...length) (SwfAvm2Undefined.VALUE : Dynamic)] : Dynamic);
				}
				return (args == null || args.length == 0 ? SwfAvm2Array.allocEmpty() : args.copy() : Dynamic);
			case "RegExp":
				if (hasArg0 && Std.isOfType(value, SwfAvm2RegExp)) {
					var existing:SwfAvm2RegExp = cast value;
					var fl = args.length > 1 && args[1] != null && !SwfAvm2Undefined.is(args[1]) ? toString(args[1]) : existing.flags;
					return (new SwfAvm2RegExp(existing.source, fl) : Dynamic);
				}
				var pat = !hasArg0 || SwfAvm2Undefined.is(value) ? "" : toString(value);
				var fl2 = args != null && args.length > 1 && args[1] != null && !SwfAvm2Undefined.is(args[1]) ? toString(args[1]) : "";
				return (new SwfAvm2RegExp(pat, fl2) : Dynamic);
			case "Date":
				return (new SwfAvm2Date(runtime, args) : Dynamic);
			case "Dictionary", "flash.utils.Dictionary":
				var weak = hasArg0 ? truthy(value) : false;
				return (new SwfAvm2Dictionary(weak) : Dynamic);
			case "ByteArray", "flash.utils.ByteArray":
				return (new SwfAvm2ByteArray(runtime) : Dynamic);
			case "XML":
				return (SwfAvm2Xml.parse(hasArg0 ? value : "") : Dynamic);
			case "XMLList":
				if (hasArg0 && Std.isOfType(value, SwfAvm2XmlList))
					return value;
				if (hasArg0 && Std.isOfType(value, SwfAvm2Xml))
					return (new SwfAvm2XmlList([cast value]) : Dynamic);
				return (new SwfAvm2XmlList(hasArg0 && value != null && !SwfAvm2Undefined.is(value) ? [SwfAvm2Xml.parse(value)] : []) : Dynamic);
			default:
				var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(name);
				if (vecElem != null)
					return (new SwfAvm2VectorType(runtime, vecElem).construct(args) : Dynamic);
				return null;
		}
	}

	public static function errorMessageForCode(code:Int):String {
		return switch (code) {
			case 1006: "value is not a function.";
			case 1009: "Cannot access a property or method of a null object reference.";
			case 1010: "A term is undefined and has no properties.";
			case 1034: "Type Coercion failed: cannot convert %1 to %2.";
			case 1063: "Argument count mismatch on %1. Expected %2, got %3.";
			case 1065: "Variable %1 is not defined.";
			case 1069: "Property %1 not found on %2 and there is no default value.";
			case 1502: "A script has executed for longer than the default timeout period of 15 seconds.";
			case 2004: "One of the parameters is invalid.";
			case 2006: "The supplied index is out of bounds.";
			case 2007: "Parameter %1 must be non-null.";
			case 2008: "Parameter %1 must be one of the accepted values.";
			case 2030: "End of file was encountered.";
			default: 'Error #$code: %1';
		};
	}

	public static function staticMethod(className:String, name:String, ?runtime:SwfAvm2Runtime):Dynamic {
		var key = className + "." + name;
		var call:Array<Dynamic>->Dynamic = switch (key) {
			case "global.isNaN", ".isNaN": a -> Math.isNaN(toNumber(arg(a, 0, SwfAvm2Undefined.VALUE)));
			case "global.isFinite", ".isFinite": a -> Math.isFinite(toNumber(arg(a, 0, SwfAvm2Undefined.VALUE)));
			case "global.parseFloat", ".parseFloat": a -> parseFloatPrefix(toString(arg(a, 0, SwfAvm2Undefined.VALUE)));
			case "global.parseInt", ".parseInt": a -> parseInteger(toString(arg(a, 0, SwfAvm2Undefined.VALUE)), Std.int(toNumber(arg(a, 1, 0))));
			case "global.encodeURI", ".encodeURI": a -> encodeUriImpl(toString(arg(a, 0, "undefined")), false);
			case "global.decodeURI", ".decodeURI": a -> decodeUriImpl(toString(arg(a, 0, "undefined")));
			case "global.encodeURIComponent", ".encodeURIComponent": a -> encodeUriImpl(toString(arg(a, 0, "undefined")), true);
			case "global.decodeURIComponent", ".decodeURIComponent": a -> decodeUriImpl(toString(arg(a, 0, "undefined")));
			case "global.isXMLName", ".isXMLName":
				a -> {
					if (a == null || a.length == 0 || a[0] == null || SwfAvm2Undefined.is(a[0]))
						return false;
					var s = toString(a[0]);
					~/^[A-Za-z_][A-Za-z0-9_.\-]*$/.match(s);
				};
			case "Math.abs", "Number.abs": a -> Math.abs(toNumber(arg(a, 0, 0)));
			case "Math.acos", "Number.acos": a -> Math.acos(toNumber(arg(a, 0, 0)));
			case "Math.asin", "Number.asin": a -> Math.asin(toNumber(arg(a, 0, 0)));
			case "Math.atan", "Number.atan": a -> Math.atan(toNumber(arg(a, 0, 0)));
			case "Math.atan2", "Number.atan2": a -> Math.atan2(toNumber(arg(a, 0, 0)), toNumber(arg(a, 1, 0)));
			case "Math.ceil", "Number.ceil": a -> Math.ceil(toNumber(arg(a, 0, 0)));
			case "Math.cos", "Number.cos": a -> Math.cos(toNumber(arg(a, 0, 0)));
			case "Math.exp", "Number.exp": a -> Math.exp(toNumber(arg(a, 0, 0)));
			case "Math.floor", "Number.floor": a -> Math.floor(toNumber(arg(a, 0, 0)));
			case "Math.log", "Number.log": a -> Math.log(toNumber(arg(a, 0, 0)));
			case "Math.max", "Number.max": a -> extremum(a, true);
			case "Math.min", "Number.min": a -> extremum(a, false);
			case "Math.pow", "Number.pow": a -> Math.pow(toNumber(arg(a, 0, 0)), toNumber(arg(a, 1, 0)));
			case "Math.round", "Number.round": a -> Math.floor(toNumber(arg(a, 0, 0)) + 0.5);
			case "Math.sin", "Number.sin": a -> Math.sin(toNumber(arg(a, 0, 0)));
			case "Math.sqrt", "Number.sqrt": a -> Math.sqrt(toNumber(arg(a, 0, 0)));
			case "Math.tan", "Number.tan": a -> Math.tan(toNumber(arg(a, 0, 0)));
			case "Math.random", "Number.random": _ -> runtime != null ? runtime.nextRandom() : Math.random();
			case "String.fromCharCode":
				a -> {
					if (a == null || a.length == 0)
						return "";
					var buf = new StringBuf();
					for (v in a)
						buf.addChar(toInt32(v) & 0xFFFF);
					buf.toString();
				};
			case "Date.UTC":
				a -> SwfAvm2Date.utcFromComponents(a == null ? [] : a);
			case "Date.parse":
				a -> SwfAvm2Date.parseDateString(toString(arg(a, 0, "")));
			case "Function.createEmptyFunction":
				_ -> new SwfAvm2Function(runtime, null, null, _ -> null, 0, null, "emptyFunction");
			case "Error.getErrorMessage":
				a -> errorMessageForCode(toInt32(arg(a, 0, 0)));
			case "Error.throwError":
				a -> {
					var clsVal:Dynamic = arg(a, 0, null);
					var code = toInt32(arg(a, 1, 0));
					var tmpl = errorMessageForCode(code);
					if (a != null && a.length > 2) {
						for (i in 2...a.length) {
							var rep = toString(a[i]);
							tmpl = StringTools.replace(tmpl, "%" + (i - 1), rep);
							tmpl = StringTools.replace(tmpl, "%s", rep);
						}
					}
					var cls = Std.downcast(clsVal, SwfAvm2Class);
					var errName = cls != null ? cls.className : "Error";
					if (runtime != null) runtime.throwAvmError(errName, tmpl, code);
					throw tmpl;
				};
			case "XML.defaultSettings":
				_ -> SwfAvm2Xml.makeDefaultSettingsRecord();
			case "XML.settings":
				_ -> SwfAvm2Xml.getSettingsRecord(runtime);
			case "XML.setSettings":
				a -> { SwfAvm2Xml.applySettingsRecord(runtime, a != null && a.length > 0 ? a[0] : null); null; };
			case "JSON.parse":
				a -> SwfAvm2Json.parse(toString(arg(a, 0, "null")));
			case "JSON.stringify":
				a -> SwfAvm2Json.stringify(arg(a, 0, null), a != null && a.length > 2 ? a[2] : null);
			default: null;
		};
		if (call != null) return new SwfAvm2Function(runtime, null, null, call, 0, null, 'static:$key');
		// Direct host callers and old snapshot identifiers can still use short class names.
		var binding = SwfAvm2NativeBindings.find(className);
		return binding == null ? null : Std.downcast(binding.resolveStatic(name, runtime), SwfAvm2Function);
	}

	public static function staticValue(className:String, name:String, ?runtime:SwfAvm2Runtime):Dynamic {
		if (className == "Array") {
			return switch (name) {
				case "CASEINSENSITIVE": SORT_CASEINSENSITIVE;
				case "DESCENDING": SORT_DESCENDING;
				case "UNIQUESORT": SORT_UNIQUESORT;
				case "RETURNINDEXEDARRAY": SORT_RETURNINDEXEDARRAY;
				case "NUMERIC": SORT_NUMERIC;
				default: null;
			};
		}
		if (className == "flash.utils.Endian" || className == "Endian") {
			return switch (name) {
				case "BIG_ENDIAN": "bigEndian";
				case "LITTLE_ENDIAN": "littleEndian";
				default: null;
			};
		}
		if (className == "flash.system.ApplicationDomain" || className == "ApplicationDomain") {
			if (name == "currentDomain" && runtime != null)
				return runtime.applicationDomainObject();
			if (name == "MIN_DOMAIN_MEMORY_LENGTH")
				return 1024;
			return null;
		}
		if (className == "flash.events.Event" || className == "Event") {
			return switch (name) {
				case "ENTER_FRAME": "enterFrame";
				case "ADDED_TO_STAGE": "addedToStage";
				case "REMOVED_FROM_STAGE": "removedFromStage";
				case "ADDED": "added";
				case "REMOVED": "removed";
				case "COMPLETE": "complete";
				case "CONNECT": "connect";
				case "INIT": "init";
				case "CHANGE": "change";
				case "RENDER": "render";
				case "ACTIVATE": "activate";
				case "DEACTIVATE": "deactivate";
				default: flashStaticConstant(className, name);
			};
		}
		if (className == "flash.events.KeyboardEvent" || className == "KeyboardEvent") {
			return switch (name) {
				case "KEY_DOWN": "keyDown";
				case "KEY_UP": "keyUp";
				default: null;
			};
		}
		if (className == "flash.events.TouchEvent" || className == "TouchEvent") {
			return switch (name) {
				case "TOUCH_BEGIN": "touchBegin";
				case "TOUCH_END": "touchEnd";
				case "TOUCH_MOVE": "touchMove";
				case "TOUCH_TAP": "touchTap";
				case "TOUCH_OVER": "touchOver";
				case "TOUCH_OUT": "touchOut";
				case "TOUCH_ROLL_OVER": "touchRollOver";
				case "TOUCH_ROLL_OUT": "touchRollOut";
				case "PROXIMITY_BEGIN": "proximityBegin";
				case "PROXIMITY_END": "proximityEnd";
				case "PROXIMITY_MOVE": "proximityMove";
				case "PROXIMITY_OUT": "proximityOut";
				case "PROXIMITY_OVER": "proximityOver";
				case "PROXIMITY_ROLL_OUT": "proximityRollOut";
				case "PROXIMITY_ROLL_OVER": "proximityRollOver";
				default: null;
			};
		}
		if (className == "flash.events.MouseEvent" || className == "MouseEvent") {
			return switch (name) {
				case "CLICK": "click";
				case "DOUBLE_CLICK": "doubleClick";
				case "MOUSE_DOWN": "mouseDown";
				case "MOUSE_UP": "mouseUp";
				case "MOUSE_MOVE": "mouseMove";
				case "MOUSE_OVER": "mouseOver";
				case "MOUSE_OUT": "mouseOut";
				case "ROLL_OVER": "rollOver";
				case "ROLL_OUT": "rollOut";
				case "MOUSE_WHEEL": "mouseWheel";
				default: null;
			};
		}
		if (className == "flash.events.TimerEvent" || className == "TimerEvent") {
			return switch (name) {
				case "TIMER": "timer";
				case "TIMER_COMPLETE": "timerComplete";
				default: null;
			};
		}
		var flashConst = flashStaticConstant(className, name);
		if (flashConst != null)
			return flashConst;
		if (className == "Number") {
			return switch (name) {
				case "NaN": Math.NaN;
				case "POSITIVE_INFINITY": Math.POSITIVE_INFINITY;
				case "NEGATIVE_INFINITY": Math.NEGATIVE_INFINITY;
				case "MAX_VALUE": 1.7976931348623157e+308;
				case "MIN_VALUE": 5e-324;
				default: null;
			};
		}
		if (className == "int") {
			return switch (name) {
				case "MAX_VALUE": 2147483647;
				case "MIN_VALUE": -2147483648;
				default: null;
			};
		}
		if (className == "uint") {
			return switch (name) {
				case "MAX_VALUE": 4294967295.0;
				case "MIN_VALUE": 0;
				default: null;
			};
		}
		if (className != "Math")
			return null;
		return switch (name) {
			case "PI": Math.PI;
			case "E": Math.exp(1);
			case "LN10": Math.log(10);
			case "LN2": Math.log(2);
			case "LOG10E": 1 / Math.log(10);
			case "LOG2E": 1 / Math.log(2);
			case "SQRT1_2": Math.sqrt(0.5);
			case "SQRT2": Math.sqrt(2);
			case "NaN": Math.NaN;
			case "POSITIVE_INFINITY": Math.POSITIVE_INFINITY;
			case "NEGATIVE_INFINITY": Math.NEGATIVE_INFINITY;
			default: null;
		};
	}

	public static function get(runtime:SwfAvm2Runtime, target:Dynamic, property:String):Dynamic {
		if (Std.isOfType(target, SwfAvm2Function)) {
			var fn:SwfAvm2Function = cast target;
			if (property == "length")
				return fn.arity;
			if (property == "call")
				return new SwfAvm2Function(runtime, null, null, args -> {
					var recv = args != null && args.length > 0 ? args[0] : null;
					var rest = args != null && args.length > 1 ? args.slice(1) : [];
					return fn.callWithAnyReceiver(recv, rest);
				});
			if (property == "apply")
				return new SwfAvm2Function(runtime, null, null, args -> {
					var recv = args != null && args.length > 0 ? args[0] : null;
					var arr:Array<Dynamic> = [];
					if (args != null && args.length > 1 && args[1] != null && !SwfAvm2Undefined.is(args[1])) {
						if (Std.isOfType(args[1], Array))
							arr = cast args[1];
						else if (Std.isOfType(args[1], SwfAvm2Vector))
							arr = (cast args[1] : SwfAvm2Vector).items.copy();
					}
					return fn.callWithAnyReceiver(recv, arr);
				});
			if (property == "toString")
				return new SwfAvm2Function(runtime, null, null, _ -> "function Function() {}");
		}
		if (Std.isOfType(target, Bool)) {
			var b:Bool = cast target;
			if (property == "toString")
				return new SwfAvm2Function(runtime, null, null, _ -> b ? "true" : "false");
			if (property == "valueOf")
				return new SwfAvm2Function(runtime, null, null, _ -> b);
		}
		if (Std.isOfType(target, Int) || Std.isOfType(target, Float)) {
			var n:Float = cast target;
			var nm = numberMethod(runtime, n, property);
			if (nm != null)
				return nm;
		}
		if (Std.isOfType(target, String)) {
			var value:String = cast target;
			if (property == "length")
				return value.length;
			var method = stringMethod(runtime, value, property);
			if (method != null)
				return method;
		}
		if (Std.isOfType(target, Array)) {
			var values:Array<Dynamic> = cast target;
			if (property == "length")
				return values.length;
			var index = Std.parseInt(property);
			if (index != null && Std.string(index) == property)
				return index >= 0 && index < values.length ? values[index] : SwfAvm2Undefined.VALUE;
			var method = arrayMethod(runtime, values, property);
			if (method != null)
				return method;
		}
		if (Std.isOfType(target, SwfAvm2Dictionary))
			return (cast target : SwfAvm2Dictionary).builtinMethod(runtime, property);
		if (Std.isOfType(target, SwfAvm2Vector))
			return (cast target : SwfAvm2Vector).getProperty(property);
		if (Std.isOfType(target, SwfAvm2VectorType)) {
			var vt:SwfAvm2VectorType = cast target;
			if (property == "toString")
				return new SwfAvm2Function(runtime, null, null, _ -> '[class Vector.<${vt.elementTypeName}>]');
		}
		if (Std.isOfType(target, SwfAvm2RegExp))
			return (cast target : SwfAvm2RegExp).getProperty(runtime, property);
		if (Std.isOfType(target, SwfAvm2ByteArray))
			return (cast target : SwfAvm2ByteArray).getProperty(runtime, property);
		if (Std.isOfType(target, SwfAvm2Date))
			return (cast target : SwfAvm2Date).getProperty(runtime, property);
		if (Std.isOfType(target, SwfAvm2Xml))
			return (cast target : SwfAvm2Xml).getProperty(runtime, property);
		if (Std.isOfType(target, SwfAvm2XmlList))
			return (cast target : SwfAvm2XmlList).getProperty(runtime, property);
		if (Std.isOfType(target, SwfAvm2Record)) {
			var record:SwfAvm2Record = cast target;
			if (property == "hasOwnProperty" || property == "propertyIsEnumerable")
				return new SwfAvm2Function(runtime, null, null, args -> record.hasOwnPropFast(toString(arg(args, 0, ""))));
			if (property == "setPropertyIsEnumerable")
				return new SwfAvm2Function(runtime, null, null, _ -> SwfAvm2Undefined.VALUE);
			if (property == "isPrototypeOf")
				return new SwfAvm2Function(runtime, null, null, _ -> false);
			if (property == "getStackTrace" && record.hasOwnPropFast("__errorClass"))
				return new SwfAvm2Function(runtime, null, null, _ -> {
					var msg = toString(record.peekPropBoxed("message"));
					var nm = toString(record.peekPropBoxed("name"));
					msg == "" ? nm : '$nm: $msg';
				});
			if (property == "toString")
				return new SwfAvm2Function(runtime, null, null, _ -> {
					if (record.hasOwnPropFast("__errorClass")) {
						var msg = toString(record.peekPropBoxed("message"));
						var nm = toString(record.peekPropBoxed("name"));
						return msg == "" ? nm : '$nm: $msg';
					}
					return "[object Object]";
				});
			if (property == "valueOf")
				return new SwfAvm2Function(runtime, null, null, _ -> record);
		}
		return null;
	}

	public static function set(target:Dynamic, property:String, value:Dynamic):Bool {
		if (Std.isOfType(target, SwfAvm2Vector))
			return (cast target : SwfAvm2Vector).setProperty(property, value);
		if (Std.isOfType(target, SwfAvm2RegExp))
			return (cast target : SwfAvm2RegExp).setProperty(property, value);
		if (Std.isOfType(target, SwfAvm2ByteArray))
			return (cast target : SwfAvm2ByteArray).setProperty(property, value);
		if (Std.isOfType(target, SwfAvm2Date))
			return (cast target : SwfAvm2Date).setProperty(property, value);
		if (Std.isOfType(target, SwfAvm2Xml))
			return (cast target : SwfAvm2Xml).setProperty(property, value);
		if (Std.isOfType(target, SwfAvm2Dictionary)) {
			(cast target : SwfAvm2Dictionary).set(property, value);
			return true;
		}
		if (!Std.isOfType(target, Array))
			return false;
		var values:Array<Dynamic> = cast target;
		SwfAvm2Array.ensureBoxed(values);
		if (property == "length") {
			var length = Std.int(toNumber(value));
			if (length < 0 || length > 1000000)
				throw "Invalid Array length";
			var prev = values.length;
			values.resize(length);
			for (i in prev...length)
				values[i] = SwfAvm2Undefined.VALUE;
			return true;
		}
		var index = Std.parseInt(property);
		if (index == null || index < 0 || Std.string(index) != property)
			return false;
		while (values.length <= index)
			values.push(SwfAvm2Undefined.VALUE);
		values[index] = value;
		return true;
	}

	static function numberMethod(runtime:SwfAvm2Runtime, n:Float, name:String):Dynamic {
		var fn:Array<Dynamic>->Dynamic = switch (name) {
			case "valueOf": _ -> n;
			case "toString", "toLocaleString":
				a -> {
					var radix = a != null && a.length > 0 && !SwfAvm2Undefined.is(a[0]) ? toInt32(a[0]) : 10;
					if (radix == 10)
						return Std.string(n);
					if (radix < 2 || radix > 36) {
						if (runtime != null)
							runtime.throwAvmError("RangeError", 'The radix argument must be between 2 and 36; got $radix.', 1003);
						return Std.string(n);
					}
					formatRadix(n, radix);
				};
			case "toFixed":
				a -> {
					var digits = a != null && a.length > 0 ? toInt32(a[0]) : 0;
					if (digits < 0 || digits > 20) {
						if (runtime != null)
							runtime.throwAvmError("RangeError", "Number.toFixed() digits out of range 0..20", 1002);
						return Std.string(n);
					}
					formatFixed(n, digits);
				};
			case "toExponential":
				a -> {
					var digits = a != null && a.length > 0 && !SwfAvm2Undefined.is(a[0]) ? toInt32(a[0]) : -1;
					if (digits > 20 || (a != null && a.length > 0 && !SwfAvm2Undefined.is(a[0]) && digits < 0)) {
						if (runtime != null)
							runtime.throwAvmError("RangeError", "Number.toExponential() digits out of range", 1002);
						return Std.string(n);
					}
					formatExponential(n, digits < 0 ? 6 : digits);
				};
			case "toPrecision":
				a -> {
					if (a == null || a.length == 0 || SwfAvm2Undefined.is(a[0]))
						return Std.string(n);
					var prec = toInt32(a[0]);
					if (prec < 1 || prec > 21) {
						if (runtime != null)
							runtime.throwAvmError("RangeError", "Number.toPrecision() precision out of range 1..21", 1002);
						return Std.string(n);
					}
					if (!Math.isFinite(n))
						return Std.string(n);
					if (n == 0.0)
						return formatFixed(0.0, prec - 1);
					var exp = Math.floor(Math.log(Math.abs(n)) / Math.log(10));
					if (exp < -6 || exp >= prec)
						return formatExponential(n, prec - 1);
					return formatFixed(n, Std.int(Math.max(0, prec - 1 - exp)));
				};
			default: null;
		};
		return fn == null ? null : new SwfAvm2Function(runtime, null, null, fn);
	}

	static function formatRadix(n:Float, radix:Int):String {
		if (!Math.isFinite(n))
			return Std.string(n);
		var neg = n < 0;
		var absVal = Math.floor(Math.abs(n));
		if (absVal == 0)
			return "0";
		var chars = "0123456789abcdefghijklmnopqrstuvwxyz";
		var out = "";
		while (absVal > 0) {
			var rem = Std.int(absVal % radix);
			out = chars.charAt(rem) + out;
			absVal = Math.floor(absVal / radix);
		}
		return neg ? ('-$out') : out;
	}

	static function formatFixed(n:Float, digits:Int):String {
		if (!Math.isFinite(n))
			return Std.string(n);
		if (digits < 0) digits = 0;
		if (digits > 20) digits = 20;
		var neg = n < 0;
		var absN = Math.abs(n);
		if (absN >= 1e21)
			return Std.string(n);
		var factor = Math.pow(10, digits);
		var intPart = Math.ffloor(absN);
		var fracRounded = Math.ffloor((absN - intPart) * factor + 0.5);
		if (fracRounded >= factor) {
			intPart += 1.0;
			fracRounded -= factor;
		}
		var hasNonZero = intPart > 0.0 || fracRounded > 0.0;
		var signPrefix = (neg && hasNonZero) ? "-" : "";
		var intStr = intPart <= 2147483647.0 ? Std.string(Std.int(intPart)) : formatLargeIntegerFloor(intPart);
		if (digits == 0)
			return signPrefix + intStr;
		var digitsArr:Array<Int> = [];
		var rem = fracRounded;
		for (_ in 0...digits) {
			var next = Math.ffloor(rem / 10.0);
			var d = Std.int(rem - next * 10.0);
			if (d < 0) d = 0; else if (d > 9) d = 9;
			digitsArr.push("0".code + d);
			rem = next;
		}
		var buf = new StringBuf();
		buf.add(signPrefix);
		buf.add(intStr);
		buf.addChar(".".code);
		var k = digitsArr.length - 1;
		while (k >= 0) {
			buf.addChar(digitsArr[k]);
			k--;
		}
		return buf.toString();
	}

	static function formatLargeIntegerFloor(v:Float):String {
		if (v < 1.0) return "0";
		var chars:Array<Int> = [];
		var cur = Math.ffloor(v);
		while (cur >= 1.0) {
			var next = Math.ffloor(cur / 10.0);
			var d = Std.int(cur - next * 10.0);
			if (d < 0) d = 0; else if (d > 9) d = 9;
			chars.push("0".code + d);
			cur = next;
		}
		var buf = new StringBuf();
		var i = chars.length - 1;
		while (i >= 0) {
			buf.addChar(chars[i]);
			i--;
		}
		return buf.toString();
	}

	static function formatExponential(n:Float, digits:Int):String {
		if (!Math.isFinite(n))
			return Std.string(n);
		if (n == 0.0)
			return formatFixed(0.0, digits) + "e+0";
		var neg = n < 0;
		var absN = Math.abs(n);
		var exp = Math.floor(Math.log(absN) / Math.log(10));
		var mant = absN / Math.pow(10, exp);
		var mStr = formatFixed(mant, digits);
		var signStr = exp >= 0 ? "+" : "-";
		return (neg ? "-" : "") + mStr + "e" + signStr + Std.string(Std.int(Math.abs(exp)));
	}

	static function stringMethod(runtime:SwfAvm2Runtime, value:String, name:String):Dynamic {
		var fn:Array<Dynamic>->Dynamic = switch (name) {
			case "toString", "valueOf": _ -> value;
			case "charAt":
				a -> {
					var i = Std.int(toNumber(arg(a, 0, 0)));
					i < 0 || i >= value.length ? "" : value.charAt(i);
				};
			case "charCodeAt":
				a -> {
					var i = Std.int(toNumber(arg(a, 0, 0)));
					i < 0 || i >= value.length ? Math.NaN : value.charCodeAt(i);
				};
			case "indexOf": a -> value.indexOf(toString(arg(a, 0, "undefined")), Std.int(toNumber(arg(a, 1, 0))));
			case "lastIndexOf": a -> value.lastIndexOf(toString(arg(a, 0, "undefined")), a != null && a.length > 1 ? Std.int(toNumber(a[1])) : value.length);
			case "substring": a -> substring(value, Std.int(toNumber(arg(a, 0, 0))), Std.int(toNumber(arg(a, 1, value.length))), false);
			case "substr": a -> substring(value, Std.int(toNumber(arg(a, 0, 0))), Std.int(toNumber(arg(a, 1, value.length))), true);
			case "slice": a -> sliceString(value, Std.int(toNumber(arg(a, 0, 0))), Std.int(toNumber(arg(a, 1, value.length))));
			case "toLowerCase", "toLocaleLowerCase": _ -> value.toLowerCase();
			case "toUpperCase", "toLocaleUpperCase": _ -> value.toUpperCase();
			case "localeCompare":
				a -> {
					var other = toString(arg(a, 0, "undefined"));
					value < other ? -1 : (value > other ? 1 : 0);
				};
			case "split":
				a -> stringSplit(value, arg(a, 0, SwfAvm2Undefined.VALUE), a != null && a.length > 1 && !SwfAvm2Undefined.is(a[1]) ? toInt32(a[1]) : -1);
			case "concat": a -> value + (a == null ? [] : a).map(toString).join("");
			case "search":
				a -> {
					var pat = arg(a, 0, "");
					var re = Std.isOfType(pat, SwfAvm2RegExp) ? (cast pat : SwfAvm2RegExp) : new SwfAvm2RegExp(toString(pat), "");
					var m = re.execRaw(value, 0);
					m == null ? -1 : m.index;
				};
			case "match":
				a -> {
					var pat = arg(a, 0, "");
					var re = Std.isOfType(pat, SwfAvm2RegExp) ? (cast pat : SwfAvm2RegExp) : new SwfAvm2RegExp(toString(pat), "");
					if (!re.global) {
						var single = re.execRaw(value, 0);
						return single == null ? null : single.groups;
					}
					var matches:Array<Dynamic> = [];
					var pos = 0;
					while (pos <= value.length) {
						var m = re.execRaw(value, pos);
						if (m == null)
							break;
						matches.push(m.groups[0]);
						pos = m.index + (m.len > 0 ? m.len : 1);
					}
					matches.length == 0 ? null : matches;
				};
			case "replace":
				a -> stringReplace(value, arg(a, 0, "undefined"), arg(a, 1, "undefined"));
			default: null;
		};
		return fn == null ? null : new SwfAvm2Function(runtime, null, null, fn);
	}

	static function stringSplit(value:String, sep:Dynamic, limit:Int):Array<Dynamic> {
		if (SwfAvm2Undefined.is(sep))
			return [value];
		var maxOut = limit < 0 ? 0x7FFFFFFF : limit;
		if (maxOut == 0)
			return [];
		if (Std.isOfType(sep, SwfAvm2RegExp)) {
			var re:SwfAvm2RegExp = cast sep;
			var out:Array<Dynamic> = [];
			var lastEnd = 0;
			var pos = 0;
			while (pos <= value.length && out.length < maxOut) {
				var m = re.execRaw(value, pos);
				if (m == null)
					break;
				if (m.index == lastEnd && m.len == 0) {
					pos++;
					continue;
				}
				out.push(value.substr(lastEnd, m.index - lastEnd));
				if (out.length >= maxOut)
					return out;
				for (g in 1...m.groups.length) {
					out.push(m.groups[g]);
					if (out.length >= maxOut)
						return out;
				}
				lastEnd = m.index + m.len;
				pos = lastEnd + (m.len == 0 ? 1 : 0);
			}
			if (out.length < maxOut)
				out.push(value.substr(lastEnd));
			return out;
		}
		var parts = value.split(toString(sep));
		var res:Array<Dynamic> = [for (p in parts) (p : Dynamic)];
		if (res.length > maxOut)
			res.resize(maxOut);
		return res;
	}

	static function stringReplace(value:String, searchArg:Dynamic, replArg:Dynamic):String {
		var replFn = Std.downcast(replArg, SwfAvm2Function);
		var replStr = replFn == null ? toString(replArg) : "";

		if (Std.isOfType(searchArg, SwfAvm2RegExp)) {
			var re:SwfAvm2RegExp = cast searchArg;
			if (!re.global) {
				var m = re.execRaw(value, 0);
				if (m == null)
					return value;
				var rep = evaluateReplacement(value, m.index, m.len, m.groups, replFn, replStr);
				return value.substr(0, m.index) + rep + value.substr(m.index + m.len);
			}
			var buf = new StringBuf();
			var lastEnd = 0;
			var pos = 0;
			while (pos <= value.length) {
				var m = re.execRaw(value, pos);
				if (m == null)
					break;
				buf.add(value.substr(lastEnd, m.index - lastEnd));
				buf.add(evaluateReplacement(value, m.index, m.len, m.groups, replFn, replStr));
				lastEnd = m.index + m.len;
				pos = lastEnd + (m.len == 0 ? 1 : 0);
			}
			buf.add(value.substr(lastEnd));
			return buf.toString();
		}

		var needle = toString(searchArg);
		var idx = value.indexOf(needle);
		if (idx < 0)
			return value;
		var rep = evaluateReplacement(value, idx, needle.length, [needle], replFn, replStr);
		return value.substr(0, idx) + rep + value.substr(idx + needle.length);
	}

	static function evaluateReplacement(full:String, matchIdx:Int, matchLen:Int, groups:Array<Dynamic>, replFn:Null<SwfAvm2Function>, replStr:String):String {
		if (replFn != null) {
			var callArgs:Array<Dynamic> = groups.copy();
			callArgs.push(matchIdx);
			callArgs.push(full);
			return toString(replFn.call(callArgs));
		}
		if (replStr.indexOf("$") < 0)
			return replStr;
		var buf = new StringBuf();
		var i = 0;
		var matchedText = toString(groups[0]);
		while (i < replStr.length) {
			var c = replStr.charAt(i);
			if (c == "$" && i + 1 < replStr.length) {
				var nxt = replStr.charAt(i + 1);
				switch (nxt) {
					case "$":
						buf.add("$");
						i += 2;
						continue;
					case "&":
						buf.add(matchedText);
						i += 2;
						continue;
					case "`":
						buf.add(full.substr(0, matchIdx));
						i += 2;
						continue;
					case "'":
						buf.add(full.substr(matchIdx + matchLen));
						i += 2;
						continue;
					default:
						var d1 = nxt.charCodeAt(0);
						if (d1 >= 48 && d1 <= 57) {
							var gNum = d1 - 48;
							var step = 2;
							if (i + 2 < replStr.length) {
								var d2 = replStr.charCodeAt(i + 2);
								if (d2 >= 48 && d2 <= 57) {
									var twoDigit = gNum * 10 + (d2 - 48);
									if (twoDigit < groups.length) {
										gNum = twoDigit;
										step = 3;
									}
								}
							}
							if (gNum >= 1 && gNum < groups.length) {
								var gv = groups[gNum];
								if (gv != null && !SwfAvm2Undefined.is(gv))
									buf.add(toString(gv));
								i += step;
								continue;
							}
						}
				}
			}
			buf.add(c);
			i++;
		}
		return buf.toString();
	}

	static function arrayMethod(runtime:SwfAvm2Runtime, values:Array<Dynamic>, name:String):Dynamic {
		var fn:Array<Dynamic>->Dynamic = switch (name) {
			case "push":
				a -> {
					if (a != null) {
						#if hl
						var ai = SwfAvm2Array.asDenseI32(values);
						if (ai != null) {
							var allInt = true;
							for (v in a) if (!Std.isOfType(v, Int)) { allInt = false; break; }
							if (allInt) {
								for (v in a) ai.push((cast v : Int));
								return ai.length;
							}
							SwfAvm2Array.ensureBoxed(values);
						}
						#end
						for (v in a)
							values.push(v);
					}
					values.length;
				};
			case "pop": _ -> values.length == 0 ? SwfAvm2Undefined.VALUE : values.pop();
			case "shift": _ -> values.length == 0 ? SwfAvm2Undefined.VALUE : values.shift();
			case "unshift":
				a -> {
					SwfAvm2Array.ensureBoxed(values);
					if (a != null)
						for (i in 0...a.length)
							values.insert(i, a[i]);
					values.length;
				};
			case "join": a -> values.map(v -> v == null || SwfAvm2Undefined.is(v) ? "" : toString(v)).join(toString(arg(a, 0, ",")));
			case "concat":
				a -> {
					var result:Array<Dynamic> = values.copy();
					if (a != null)
						for (v in a)
							if (Std.isOfType(v, Array))
								for (item in (cast v : Array<Dynamic>))
									result.push(item);
							else
								result.push(v);
					result;
				};
			case "slice":
				a -> {
					var start = normalizeIndex(Std.int(toNumber(arg(a, 0, 0))), values.length),
						end = normalizeIndex(Std.int(toNumber(arg(a, 1, values.length))), values.length);
					values.slice(start, Std.int(Math.max(start, end)));
				};
			case "indexOf":
				a -> {
					var needle = arg(a, 0, SwfAvm2Undefined.VALUE);
					var from = Std.int(toNumber(arg(a, 1, 0)));
					if (from < 0)
						from = Std.int(Math.max(0, values.length + from));
					var found = -1;
					for (i in from...values.length) {
						if (SwfAvm2Runtime.strictEqualsPublic(values[i], needle)) {
							found = i;
							break;
						}
					}
					found;
				};
			case "lastIndexOf":
				a -> {
					var needle = arg(a, 0, SwfAvm2Undefined.VALUE);
					var from = a != null && a.length > 1 ? Std.int(toNumber(a[1])) : values.length - 1;
					if (from < 0)
						from = values.length + from;
					if (from >= values.length)
						from = values.length - 1;
					var found = -1;
					var i = from;
					while (i >= 0) {
						if (SwfAvm2Runtime.strictEqualsPublic(values[i], needle)) {
							found = i;
							break;
						}
						i--;
					}
					found;
				};
			case "reverse":
				_ -> {
					values.reverse();
					values;
				};
			case "insertAt":
				a -> {
					SwfAvm2Array.ensureBoxed(values);
					var i = normalizeIndex(toInt32(arg(a, 0, 0)), values.length);
					values.insert(i, arg(a, 1, SwfAvm2Undefined.VALUE));
					null;
				};
			case "removeAt":
				a -> {
					SwfAvm2Array.ensureBoxed(values);
					var i = toInt32(arg(a, 0, 0));
					if (i < 0) i += values.length;
					i < 0 || i >= values.length ? SwfAvm2Undefined.VALUE : values.splice(i, 1)[0];
				};
			case "splice":
				a -> {
					SwfAvm2Array.ensureBoxed(values);
					var start = normalizeIndex(Std.int(toNumber(arg(a, 0, 0))), values.length),
						count = a == null || a.length < 2 ? values.length - start : Std.int(toNumber(a[1]));
					var removed:Array<Dynamic> = [];
					for (_ in 0...Std.int(Math.max(0, Math.min(count, values.length - start))))
						removed.push(values.splice(start, 1)[0]);
					if (a != null)
						for (i in 2...a.length)
							values.insert(start + i - 2, a[i]);
					removed;
				};
			case "sort":
				a -> { SwfAvm2Array.ensureBoxed(values); sortArrayLike(runtime, values, a); };
			case "sortOn":
				a -> { SwfAvm2Array.ensureBoxed(values); sortOnArray(runtime, values, a); };
			case "forEach":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb != null) {
						for (i in 0...values.length)
							cb.callWithAnyReceiver(thisObj, [values[i], i, values]);
					}
					null;
				};
			case "map":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					var out:Array<Dynamic> = [];
					if (cb != null) {
						for (i in 0...values.length)
							out.push(cb.callWithAnyReceiver(thisObj, [values[i], i, values]));
					}
					out;
				};
			case "filter":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					var out:Array<Dynamic> = [];
					if (cb != null) {
						for (i in 0...values.length)
							if (truthy(cb.callWithAnyReceiver(thisObj, [values[i], i, values])))
								out.push(values[i]);
					}
					out;
				};
			case "every":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb == null)
						return true;
					for (i in 0...values.length)
						if (!truthy(cb.callWithAnyReceiver(thisObj, [values[i], i, values])))
							return false;
					true;
				};
			case "some":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb == null)
						return false;
					for (i in 0...values.length)
						if (truthy(cb.callWithAnyReceiver(thisObj, [values[i], i, values])))
							return true;
					false;
				};
			case "toString", "toLocaleString": _ -> values.map(v -> v == null || SwfAvm2Undefined.is(v) ? "" : toString(v)).join(",");
			default: null;
		};
		return fn == null ? null : new SwfAvm2Function(runtime, null, null, fn);
	}

	/** Full AS3 `Array.sort` / `Vector.sort` supporting comparator functions AND `Array.*` bitmask options. */
	public static function sortArrayLike(runtime:SwfAvm2Runtime, values:Array<Dynamic>, args:Array<Dynamic>):Dynamic {
		var cmpFn:Null<SwfAvm2Function> = null;
		var opts:Int = 0;
		if (args != null && args.length > 0) {
			if (Std.isOfType(args[0], SwfAvm2Function)) {
				cmpFn = cast args[0];
				if (args.length > 1)
					opts = toInt32(args[1]);
			} else {
				opts = toInt32(args[0]);
			}
		}

		var desc = (opts & SORT_DESCENDING) != 0;
		var ci = (opts & SORT_CASEINSENSITIVE) != 0;
		var num = (opts & SORT_NUMERIC) != 0;
		var uniq = (opts & SORT_UNIQUESORT) != 0;
		var retIdx = (opts & SORT_RETURNINDEXEDARRAY) != 0;

		var indices = [for (i in 0...values.length) i];
		var cmpVal = function(va:Dynamic, vb:Dynamic):Int {
			if (cmpFn != null) {
				var r = toNumber(cmpFn.call([va, vb]));
				return r < 0 ? -1 : (r > 0 ? 1 : 0);
			}
			var res:Int;
			if (num) {
				var na = toNumber(va);
				var nb = toNumber(vb);
				if (Math.isNaN(na) && Math.isNaN(nb))
					res = 0;
				else if (Math.isNaN(na))
					res = 1;
				else if (Math.isNaN(nb))
					res = -1;
				else
					res = na < nb ? -1 : (na > nb ? 1 : 0);
			} else {
				var sa = toString(va);
				var sb = toString(vb);
				if (ci) {
					sa = sa.toLowerCase();
					sb = sb.toLowerCase();
				}
				res = sa < sb ? -1 : (sa > sb ? 1 : 0);
			}
			return desc ? -res : res;
		};

		haxe.ds.ArraySort.sort(indices, (ia, ib) -> cmpVal(values[ia], values[ib]));

		if (uniq) {
			for (k in 0...indices.length - 1) {
				if (cmpVal(values[indices[k]], values[indices[k + 1]]) == 0)
					return 0;
			}
		}
		if (retIdx)
			return ([for (idx in indices) (idx : Dynamic)] : Array<Dynamic>);

		var sorted = [for (idx in indices) values[idx]];
		for (i in 0...values.length)
			values[i] = sorted[i];
		return values;
	}

	static function sortOnArray(runtime:SwfAvm2Runtime, values:Array<Dynamic>, args:Array<Dynamic>):Dynamic {
		if (args == null || args.length == 0 || args[0] == null)
			return values;
		var fields:Array<String> = Std.isOfType(args[0], Array)
			? [for (f in (cast args[0] : Array<Dynamic>)) toString(f)]
			: [toString(args[0])];
		if (fields.length == 0)
			return values;

		var optsList:Array<Int> = [];
		if (args.length > 1 && args[1] != null) {
			if (Std.isOfType(args[1], Array)) {
				var rawOpts:Array<Dynamic> = cast args[1];
				for (i in 0...fields.length)
					optsList.push(i < rawOpts.length ? toInt32(rawOpts[i]) : 0);
			} else {
				var single = toInt32(args[1]);
				for (_ in 0...fields.length)
					optsList.push(single);
			}
		} else {
			for (_ in 0...fields.length)
				optsList.push(0);
		}

		var firstOpts = optsList[0];
		var uniq = (firstOpts & SORT_UNIQUESORT) != 0;
		var retIdx = (firstOpts & SORT_RETURNINDEXEDARRAY) != 0;

		var readField = function(item:Dynamic, field:String):Dynamic {
			if (item == null || SwfAvm2Undefined.is(item))
				return SwfAvm2Undefined.VALUE;
			return runtime != null ? @:privateAccess runtime.getProperty(item, field) : Reflect.getProperty(item, field);
		};

		var cmpItems = function(a:Dynamic, b:Dynamic):Int {
			for (fi in 0...fields.length) {
				var fname = fields[fi];
				var fo = optsList[fi];
				var va = readField(a, fname);
				var vb = readField(b, fname);
				var res:Int;
				if ((fo & SORT_NUMERIC) != 0) {
					var na = toNumber(va);
					var nb = toNumber(vb);
					res = na < nb ? -1 : (na > nb ? 1 : 0);
				} else {
					var sa = toString(va);
					var sb = toString(vb);
					if ((fo & SORT_CASEINSENSITIVE) != 0) {
						sa = sa.toLowerCase();
						sb = sb.toLowerCase();
					}
					res = sa < sb ? -1 : (sa > sb ? 1 : 0);
				}
				if (res != 0)
					return (fo & SORT_DESCENDING) != 0 ? -res : res;
			}
			return 0;
		};

		var indices = [for (i in 0...values.length) i];
		haxe.ds.ArraySort.sort(indices, (ia, ib) -> cmpItems(values[ia], values[ib]));

		if (uniq) {
			for (k in 0...indices.length - 1)
				if (cmpItems(values[indices[k]], values[indices[k + 1]]) == 0)
					return 0;
		}
		if (retIdx)
			return ([for (idx in indices) (idx : Dynamic)] : Array<Dynamic>);

		var sorted = [for (idx in indices) values[idx]];
		for (i in 0...values.length)
			values[i] = sorted[i];
		return values;
	}

	public static function multiByte(s:String, decode:Bool):String {
		var stop = s.indexOf("\x00");
		if (stop >= 0) s = s.substr(0, stop);
		return decode ? decodeUriImpl(s, true) : encodeUriImpl(s, true, true);
	}

	static function encodeUriImpl(s:String, component:Bool, multi:Bool = false):String {
		var bytes = haxe.io.Bytes.ofString(s);
		var buf = new StringBuf();
		var hex = "0123456789ABCDEF";
		for (i in 0...bytes.length) {
			var b = bytes.get(i);
			var unescaped = (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
				|| (!multi && (b == 45 || b == 95 || b == 46 || b == 33 || b == 126 || b == 42 || b == 39 || b == 40 || b == 41));
			if (!unescaped && !component) {
				// Reserved URI chars preserved by encodeURI: ; , / ? : @ & = + $ #
				unescaped = b == 59 || b == 44 || b == 47 || b == 63 || b == 58 || b == 64 || b == 38 || b == 61 || b == 43 || b == 36 || b == 35;
			}
			if (unescaped) {
				buf.addChar(b);
			} else {
				buf.addChar(37); // '%'
				buf.addChar(hex.charCodeAt((b >>> 4) & 0xF));
				buf.addChar(hex.charCodeAt(b & 0xF));
			}
		}
		return buf.toString();
	}

	static function decodeUriImpl(s:String, multi:Bool = false):String {
		var out = new haxe.io.BytesBuffer();
		var src = haxe.io.Bytes.ofString(s);
		var i = 0;
		while (i < src.length) {
			var b = src.get(i);
			if (b == 37 && i + 2 < src.length) {
				var h1 = hexVal(src.get(i + 1));
				var h2 = hexVal(src.get(i + 2));
				if (h1 >= 0 && h2 >= 0) {
					out.addByte((h1 << 4) | h2);
					i += 3;
					continue;
				}
			}
			if (multi && b == 37) {
				i += (i + 1 < src.length && hexVal(src.get(i + 1)) >= 0) ? 3 : 2;
				continue;
			}
			out.addByte(b);
			i++;
		}
		return out.getBytes().toString();
	}

	static inline function hexVal(c:Int):Int {
		return (c >= 48 && c <= 57) ? (c - 48) : ((c >= 65 && c <= 70) ? (c - 55) : ((c >= 97 && c <= 102) ? (c - 87) : -1));
	}

	static function substring(value:String, start:Int, end:Int, allowNegative:Bool):String {
		var length = value.length;
		if (allowNegative) {
			start = start < 0 ? length + start : start;
			start = Std.int(Math.max(0, Math.min(length, start)));
			return value.substr(start, Std.int(Math.max(0, end)));
		} else {
			start = Std.int(Math.max(0, Math.min(length, start)));
			end = Std.int(Math.max(0, Math.min(length, end)));
			if (start > end) {
				var swap = start;
				start = end;
				end = swap;
			}
		}
		return end <= start ? "" : value.substr(start, end - start);
	}

	static function sliceString(value:String, start:Int, end:Int):String {
		var length = value.length;
		start = normalizeIndex(start, length);
		end = normalizeIndex(end, length);
		return end <= start ? "" : value.substr(start, end - start);
	}

	static inline function normalizeIndex(index:Int, length:Int):Int
		return Std.int(Math.max(0, Math.min(length, index < 0 ? length + index : index)));

	static function extremum(args:Array<Dynamic>, maximum:Bool):Float {
		var result = maximum ? Math.NEGATIVE_INFINITY : Math.POSITIVE_INFINITY;
		if (args == null || args.length == 0)
			return result;
		for (v in args) {
			var n = toNumber(v);
			if (Math.isNaN(n))
				return Math.NaN;
			result = maximum ? Math.max(result, n) : Math.min(result, n);
		}
		return result;
	}

	static function parseInteger(value:String, radix:Int):Dynamic {
		var s = StringTools.trim(value);
		if (s == "")
			return Math.NaN;
		var sign = 1;
		if (StringTools.startsWith(s, "-")) {
			sign = -1;
			s = s.substr(1);
		} else if (StringTools.startsWith(s, "+"))
			s = s.substr(1);
		if (radix == 0)
			radix = StringTools.startsWith(s.toLowerCase(), "0x") ? 16 : 10;
		if (radix < 2 || radix > 36)
			return Math.NaN;
		if (radix == 16 && StringTools.startsWith(s.toLowerCase(), "0x"))
			s = s.substr(2);
		var result = 0.0, count = 0;
		for (i in 0...s.length) {
			var c = s.charCodeAt(i),
				d = c >= 48 && c <= 57 ? c - 48 : c >= 65 && c <= 90 ? c - 55 : c >= 97 && c <= 122 ? c - 87 : 99;
			if (d >= radix)
				break;
			result = result * radix + d;
			count++;
		}
		return count == 0 ? Math.NaN : result * sign;
	}

	static function parseFloatPrefix(value:String):Dynamic {
		var s = StringTools.trim(value);
		var pattern = ~/^[+-]?(?:Infinity|(?:(?:[0-9]+(?:\.[0-9]*)?)|(?:\.[0-9]+))(?:[eE][+-]?[0-9]+)?)/;
		if (!pattern.match(s))
			return Math.NaN;
		var matched = s.substr(0, pattern.matchedPos().len);
		return matched == "+Infinity" || matched == "Infinity" ? Math.POSITIVE_INFINITY : matched == "-Infinity" ? Math.NEGATIVE_INFINITY : Std.parseFloat(pattern.matched(0));
	}

	static function arg(args:Array<Dynamic>, index:Int, fallback:Dynamic):Dynamic
		return args != null && index < args.length ? args[index] : fallback;

	public static function toString(value:Dynamic):String {
		if (SwfAvm2Undefined.is(value))
			return "undefined";
		if (value == null)
			return "null";
		if (Std.isOfType(value, Bool))
			return (value : Bool) ? "true" : "false";
		if (Std.isOfType(value, SwfAvm2Vector))
			return (cast value : SwfAvm2Vector).items.map(v -> v == null || SwfAvm2Undefined.is(v) ? "" : toString(v)).join(",");
		if (Std.isOfType(value, Array))
			return (cast value : Array<Dynamic>).map(v -> v == null || SwfAvm2Undefined.is(v) ? "" : toString(v)).join(",");
		if (Std.isOfType(value, SwfAvm2Date))
			return (cast value : SwfAvm2Date).formatIso();
		if (Std.isOfType(value, SwfAvm2RegExp)) {
			var re:SwfAvm2RegExp = cast value;
			return '/${re.source}/${re.flags}';
		}
		if (Std.isOfType(value, SwfAvm2Xml))
			return (cast value : SwfAvm2Xml).toValueString();
		if (Std.isOfType(value, SwfAvm2XmlList))
			return (cast value : SwfAvm2XmlList).toValueString();
		if (Std.isOfType(value, SwfAvm2ByteArray)) {
			var ba:SwfAvm2ByteArray = cast value;
			return ba.byteLength == 0 ? "" : ba.data.getString(0, ba.byteLength);
		}
		if (Std.isOfType(value, SwfAvm2Dictionary))
			return "[object Dictionary]";
		if (Std.isOfType(value, SwfAvm2Class))
			return '[class ${(cast value : SwfAvm2Class).className}]';
		if (Std.isOfType(value, SwfAvm2VectorType))
			return '[class Vector.<${(cast value : SwfAvm2VectorType).elementTypeName}>]';
		if (Std.isOfType(value, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast value;
			if (rec.values.exists("__errorClass")) {
				var msg = toString(rec.values.get("message"));
				var nm = toString(rec.values.get("name"));
				return msg == "" ? nm : '$nm: $msg';
			}
			var fn = Std.downcast(rec.values.get("toString"), SwfAvm2Function);
			if (fn != null)
				return Std.string(fn.call([]));
			return "[object Object]";
		}
		if (Std.isOfType(value, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast value;
			if (obj.has("toString")) {
				var fn = Std.downcast(obj.get("toString"), SwfAvm2Function);
				if (fn != null)
					return Std.string(fn.call([]));
			}
			return '[object ${obj.className}]';
		}
		return Std.string(value);
	}

	public static function toNumber(value:Dynamic):Float {
		if (SwfAvm2Undefined.is(value))
			return Math.NaN;
		if (value == null)
			return 0;
		if (Std.isOfType(value, Bool))
			return (value : Bool) ? 1 : 0;
		if (Std.isOfType(value, Int) || Std.isOfType(value, Float))
			return cast value;
		if (Std.isOfType(value, SwfAvm2Date))
			return (cast value : SwfAvm2Date).timeMs;
		if (Std.isOfType(value, SwfAvm2Xml))
			return toNumber((cast value : SwfAvm2Xml).toValueString());
		if (Std.isOfType(value, SwfAvm2XmlList))
			return toNumber((cast value : SwfAvm2XmlList).toValueString());
		if (Std.isOfType(value, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast value;
			if (obj.has("valueOf")) {
				var fn = Std.downcast(obj.get("valueOf"), SwfAvm2Function);
				if (fn != null) {
					var prim = fn.call([]);
					if (!Std.isOfType(prim, SwfAvm2Object))
						return toNumber(prim);
				}
			}
		}
		if (Std.isOfType(value, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast value;
			var fn = Std.downcast(rec.values.get("valueOf"), SwfAvm2Function);
			if (fn != null) {
				var prim = fn.call([]);
				if (!Std.isOfType(prim, SwfAvm2Record))
					return toNumber(prim);
			}
		}
		if (!Std.isOfType(value, String))
			return Math.NaN;
		var s = StringTools.trim(cast value);
		if (s == "")
			return 0;
		if (s == "Infinity" || s == "+Infinity")
			return Math.POSITIVE_INFINITY;
		if (s == "-Infinity")
			return Math.NEGATIVE_INFINITY;
		if (StringTools.startsWith(s.toLowerCase(), "0x") || StringTools.startsWith(s.toLowerCase(), "-0x") || StringTools.startsWith(s.toLowerCase(), "+0x")) {
			var hex = Std.parseInt(s);
			return hex == null ? Math.NaN : hex;
		}
		if (!~/^[+-]?(?:(?:[0-9]+(?:\.[0-9]*)?)|(?:\.[0-9]+))(?:[eE][+-]?[0-9]+)?$/.match(s))
			return Math.NaN;
		return Std.parseFloat(s);
	}

	/** Cross-ISA deterministic ECMA-262 / AVM2 `ToInt32` for unboxed `Float` (x86_64 & ARM64 bit-exact). */
	public static inline function floatToInt32Fast(n:Float):Int {
		if (!Math.isFinite(n) || n == 0.0)
			return 0;
		if (n >= -2147483648.0 && n < 2147483648.0)
			return Std.int(n);
		// Truncate before wrapping. Truncating the signed remainder instead
		// is off by one when wrapping a fractional value changes its sign.
		var m = (n < 0.0 ? Math.fceil(n) : Math.ffloor(n)) % 4294967296.0;
		if (m < 0.0)
			m += 4294967296.0;
		if (m >= 2147483648.0)
			m -= 4294967296.0;
		return Std.int(m);
	}

	public static function toInt32(value:Dynamic):Int {
		return floatToInt32Fast(toNumber(value));
	}

	public static function toUInt(value:Dynamic):Float {
		var i = toInt32(value);
		return i < 0 ? (i : Float) + 4294967296.0 : (i : Float);
	}

	public static function truthy(value:Dynamic):Bool {
		if (value == null || SwfAvm2Undefined.is(value))
			return false;
		if (Std.isOfType(value, Bool))
			return (cast value : Bool);
		if (Std.isOfType(value, Int))
			return (cast value : Int) != 0;
		if (Std.isOfType(value, Float)) {
			var f:Float = cast value;
			return f != 0.0 && !Math.isNaN(f);
		}
		if (Std.isOfType(value, String))
			return (cast value : String).length != 0;
		return true;
	}

	static function flashStaticConstant(className:String, name:String):Dynamic {
		var shortCls = className.lastIndexOf(".") >= 0 ? className.substr(className.lastIndexOf(".") + 1) : className;
		return switch (shortCls) {
			case "Event":
				switch (name) {
					case "OPEN": "open";
					case "CLOSE": "close";
					case "SELECT": "select";
					case "CANCEL": "cancel";
					case "RESIZE": "resize";
					case "SOUND_COMPLETE": "soundComplete";
					case "SCROLL": "scroll";
					case "UNLOAD": "unload";
					case "MOUSE_LEAVE": "mouseLeave";
					default: null;
				};
			case "ProgressEvent":
				name == "PROGRESS" ? "progress" : (name == "SOCKET_DATA" ? "socketData" : null);
			case "IOErrorEvent":
				name == "IO_ERROR" ? "ioError" : null;
			case "SecurityErrorEvent":
				name == "SECURITY_ERROR" ? "securityError" : null;
			case "ErrorEvent":
				name == "ERROR" ? "error" : null;
			case "UncaughtErrorEvent":
				name == "UNCAUGHT_ERROR" ? "uncaughtError" : null;
			case "FocusEvent":
				switch (name) {
					case "FOCUS_IN": "focusIn";
					case "FOCUS_OUT": "focusOut";
					case "KEY_FOCUS_CHANGE": "keyFocusChange";
					case "MOUSE_FOCUS_CHANGE": "mouseFocusChange";
					default: null;
				};
			case "TextEvent":
				name == "LINK" ? "link" : (name == "TEXT_INPUT" ? "textInput" : null);
			case "DataEvent":
				name == "DATA" ? "data" : (name == "UPLOAD_COMPLETE_DATA" ? "uploadCompleteData" : null);
			case "URLLoaderDataFormat":
				switch (name) {
					case "TEXT": "text";
					case "BINARY": "binary";
					case "VARIABLES": "variables";
					default: null;
				};
			case "GraphicsPathCommand": switch (name) {
				case "NO_OP": 0; case "MOVE_TO": 1; case "LINE_TO": 2; case "CURVE_TO": 3;
				case "WIDE_MOVE_TO": 4; case "WIDE_LINE_TO": 5; case "CUBIC_CURVE_TO": 6; default: null;
			};
			case "GraphicsPathWinding": switch (name) {
				case "EVEN_ODD": "evenOdd"; case "NON_ZERO": "nonZero"; default: null;
			};
			case "TriangleCulling": switch (name) {
				case "NONE": "none"; case "POSITIVE": "positive"; case "NEGATIVE": "negative"; default: null;
			};
			case "BitmapDataChannel": switch (name) {
				case "RED": 1; case "GREEN": 2; case "BLUE": 4; case "ALPHA": 8; default: null;
			};
			case "Orientation3D": switch (name) {
				case "AXIS_ANGLE": "axisAngle"; case "EULER_ANGLES": "eulerAngles"; case "QUATERNION": "quaternion"; default: null;
			};
			case "URLRequestMethod":
				switch (name) {
					case "GET": "GET";
					case "POST": "POST";
					default: null;
				};
			case "TextFormatAlign":
				switch (name) {
					case "LEFT": "left";
					case "CENTER": "center";
					case "RIGHT": "right";
					case "JUSTIFY": "justify";
					default: null;
				};
			case "TextFieldAutoSize":
				switch (name) {
					case "NONE": "none";
					case "LEFT": "left";
					case "CENTER": "center";
					case "RIGHT": "right";
					default: null;
				};
			case "TextFieldType":
				name == "DYNAMIC" ? "dynamic" : (name == "INPUT" ? "input" : null);
			case "AntiAliasType":
				name == "NORMAL" ? "normal" : (name == "ADVANCED" ? "advanced" : null);
			case "StageScaleMode":
				switch (name) {
					case "SHOW_ALL": "showAll";
					case "EXACT_FIT": "exactFit";
					case "NO_BORDER": "noBorder";
					case "NO_SCALE": "noScale";
					default: null;
				};
			case "StageAlign":
				switch (name) {
					case "TOP": "T";
					case "BOTTOM": "B";
					case "LEFT": "L";
					case "RIGHT": "R";
					case "TOP_LEFT": "TL";
					case "TOP_RIGHT": "TR";
					case "BOTTOM_LEFT": "BL";
					case "BOTTOM_RIGHT": "BR";
					default: null;
				};
			case "StageDisplayState":
				switch (name) {
					case "NORMAL": "normal";
					case "FULL_SCREEN": "fullScreen";
					case "FULL_SCREEN_INTERACTIVE": "fullScreenInteractive";
					default: null;
				};
			case "StageQuality":
				switch (name) {
					case "LOW": "low";
					case "MEDIUM": "medium";
					case "HIGH": "high";
					case "BEST": "best";
					case "HIGH_8X8": "8x8";
					case "HIGH_16X16": "16x16";
					default: null;
				};
			case "BlendMode":
				switch (name) {
					case "NORMAL": "normal";
					case "LAYER": "layer";
					case "MULTIPLY": "multiply";
					case "SCREEN": "screen";
					case "LIGHTEN": "lighten";
					case "DARKEN": "darken";
					case "DIFFERENCE": "difference";
					case "ADD": "add";
					case "SUBTRACT": "subtract";
					case "INVERT": "invert";
					case "ALPHA": "alpha";
					case "ERASE": "erase";
					case "OVERLAY": "overlay";
					case "HARDLIGHT": "hardlight";
					default: null;
				};
			case "PixelSnapping":
				switch (name) {
					case "NEVER": "never";
					case "ALWAYS": "always";
					case "AUTO": "auto";
					default: null;
				};
			case "BitmapFilterQuality":
				switch (name) {
					case "LOW": 1;
					case "MEDIUM": 2;
					case "HIGH": 3;
					default: null;
				};
			case "TextFlow":
				name == "defaultConfiguration" ? new SwfAvm2Record() : null;
			case "Capabilities":
				switch (name) {
					case "avHardwareDisable": false;
					case "hasAccessibility": false;
					case "hasAudio": false;
					case "hasAudioEncoder": false;
					case "hasEmbeddedVideo": false;
					case "hasIME": false;
					case "hasMP3": true;
					case "hasPrinting": false;
					case "hasScreenBroadcast": false;
					case "hasScreenPlayback": false;
					case "hasStreamingAudio": false;
					case "hasStreamingVideo": false;
					case "isEmbedded": false;
					case "localFileReadDisable": false;
					case "pixelAspectRatio": 1.0;
					case "screenColor": "color";
					case "supports32BitProcesses": false;
					case "supports64BitProcesses": true;
					case "touchscreenType": "none";
					case "languages": ["zh-CN"];
					case "language": "zh-CN";
					case "os": "Windows 10";
					case "manufacturer": "Google-HWA-AVM2";
					case "playerType": "Desktop";
					case "version": "WIN 15,0,0,0";
					case "isDebugger": false;
					case "screenResolutionX": 800;
					case "screenResolutionY": 600;
					case "screenDPI": 96;
					default: null;
				};
			case "Keyboard":
				keyboardConstant(name);
			default:
				null;
		};
	}

	public static function keyboardConstant(name:String):Null<Int> {
		if (name.length == 1) {
			var c = name.charCodeAt(0);
			if (c >= 65 && c <= 90)
				return c;
		}
		if (StringTools.startsWith(name, "NUMBER_") && name.length == 8) {
			var d = name.charCodeAt(7);
			if (d >= 48 && d <= 57)
				return d;
		}
		if (StringTools.startsWith(name, "NUMPAD_") && name.length == 8) {
			var d = name.charCodeAt(7);
			if (d >= 48 && d <= 57)
				return 96 + (d - 48);
		}
		if (StringTools.startsWith(name, "F") && name.length >= 2 && name.length <= 3) {
			var fn = Std.parseInt(name.substr(1));
			if (fn != null && fn >= 1 && fn <= 15)
				return 111 + fn;
		}
		return switch (name) {
			case "BACKSPACE": 8;
			case "TAB": 9;
			case "ENTER": 13;
			case "COMMAND": 15;
			case "SHIFT": 16;
			case "CONTROL": 17;
			case "ALTERNATE": 18;
			case "CAPS_LOCK": 20;
			case "ESCAPE": 27;
			case "SPACE": 32;
			case "PAGE_UP": 33;
			case "PAGE_DOWN": 34;
			case "END": 35;
			case "HOME": 36;
			case "LEFT": 37;
			case "UP": 38;
			case "RIGHT": 39;
			case "DOWN": 40;
			case "INSERT": 45;
			case "DELETE": 46;
			case "NUMPAD_MULTIPLY": 106;
			case "NUMPAD_ADD": 107;
			case "NUMPAD_ENTER": 108;
			case "NUMPAD_SUBTRACT": 109;
			case "NUMPAD_DECIMAL": 110;
			case "NUMPAD_DIVIDE": 111;
			case "SEMICOLON": 186;
			case "EQUAL": 187;
			case "COMMA": 188;
			case "MINUS": 189;
			case "PERIOD": 190;
			case "SLASH": 191;
			case "BACKQUOTE": 192;
			case "LEFTBRACKET": 219;
			case "BACKSLASH": 220;
			case "RIGHTBRACKET": 221;
			case "QUOTE": 222;
			default: null;
		};
	}
}
