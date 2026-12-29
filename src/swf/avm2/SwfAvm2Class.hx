package swf.avm2;

import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;

import swf.SwfModel.SwfSymbol;
import swf.avm2.SwfAbcModule.AbcClassInfo;

/** A linkage value for a class declared by the SWF's ABC or native builtins. */
class SwfAvm2Class {
	public final runtime:SwfAvm2Runtime;
	public final classIndex:Null<Int>;
	public final className:String;
	public final symbol:Null<SwfSymbol>;
	public final classInfo:Null<AbcClassInfo>;
	public final isMathClass:Bool;
	final nativeBinding:Null<SwfAvm2NativeBindings>;
	var prototypeRecord:Null<SwfAvm2Record> = null;
	var _protoRegistered:Bool = false;

	public inline function registerPrototype():Void {
		if (!_protoRegistered && runtime != null) {
			_protoRegistered = true;
			runtime.classesWithPrototypes.push(this);
		}
	}
	var nativeStaticCache:Null<Map<String, Dynamic>> = null;
	public var _gcMark:Int = 0;

	public function new(runtime:SwfAvm2Runtime, classIndex:Null<Int>, className:String, symbol:Null<SwfSymbol>, ?classInfo:AbcClassInfo,
			?binding:SwfAvm2NativeBindings) {
		this.runtime = runtime;
		this.classIndex = classIndex;
		this.className = className;
		this.symbol = symbol;
		this.classInfo = classInfo;
		nativeBinding = classIndex == null && classInfo == null ? (binding ?? SwfAvm2NativeBindings.find(className)) : null;
		this.isMathClass = classIndex == null && classInfo == null && className == "Math";
	}

	public function get(name:String):Dynamic {
		if (name == "prototype") {
			if (prototypeRecord == null) {
				prototypeRecord = new SwfAvm2Record('proto:$className');
				registerPrototype();
			}
			return prototypeRecord;
		}
		if (classInfo != null) {
			var statics = runtime.ensureClassStatics(classInfo);
			if (statics != null && (statics.has(name) || classInfo.staticMethods.exists(name) || classInfo.staticGetters.exists(name)
				|| classInfo.staticSlotsByName.exists(name)))
				return statics.get(name);
			return SwfAvm2Undefined.VALUE;
		}
		if (classIndex != null)
			return SwfAvm2Undefined.VALUE;
		if (nativeBinding != null && nativeBinding.getters != null) {
			var getter = nativeBinding.getters.get(name);
			if (getter != null) return getter(runtime);
		}
		if (nativeStaticCache != null && nativeStaticCache.exists(name))
			return nativeStaticCache.get(name);
		var resolved = nativeBinding == null ? null : nativeBinding.resolveStatic(name, runtime);
		if (resolved == null) resolved = SwfAvm2Builtins.staticValue(className, name, runtime);
		if (resolved == null) resolved = SwfAvm2Builtins.staticMethod(className, name, runtime);
		if (resolved != null) {
			if (nativeStaticCache == null) nativeStaticCache = new Map();
			nativeStaticCache.set(name, resolved);
		}
		return resolved;
	}

	public function set(name:String, value:Dynamic):Bool {
		if (name == "prototype") {
			if (Std.isOfType(value, SwfAvm2Record)) {
				prototypeRecord = cast value;
				registerPrototype();
			}
			return true;
		}
		if (classInfo == null)
			return false;
		var statics = runtime.ensureClassStatics(classInfo);
		if (statics == null)
			return false;
		statics.set(name, value);
		return true;
	}

	public function has(name:String):Bool {
		if (name == "prototype")
			return true;
		if (classInfo != null) {
			var statics = runtime.ensureClassStatics(classInfo);
			return statics != null && statics.has(name);
		}
		var v = get(name);
		return v != null && !SwfAvm2Undefined.is(v);
	}

	/** `new ClassName(args)` (`OConstruct` / `OConstructProperty`). */
	public function construct(args:Array<Dynamic>):Dynamic {
		if (classInfo != null)
			return runtime.instantiateClassInfo(classInfo, args);
		if (classIndex == null) {
			if (nativeBinding != null && nativeBinding.factory != null)
				return nativeBinding.factory(runtime, args != null ? args : []);
			return runtime.constructUnbound(className, args);
		}
		return runtime.instantiateClass(classIndex, args);
	}

	/**
	 * `ClassName(expr)` called as a function (`OCallStack` / `OCallProperty` / `OCallPropLex`).
	 * In ActionScript 3, calling a user or Flash class as a function performs a checked type cast
	 * (`TypeError #1034` on mismatch), NOT constructor invocation `new ClassName(...)`!
	 */
	public function callAsFunction(args:Array<Dynamic>):Dynamic {
		var first:Dynamic = args != null && args.length > 0 ? args[0] : SwfAvm2Undefined.VALUE;
		switch (className) {
			case "int":
				return SwfAvm2Builtins.toInt32(first);
			case "uint":
				return SwfAvm2Builtins.toUInt(first);
			case "Number":
				return args == null || args.length == 0 ? 0.0 : SwfAvm2Builtins.toNumber(first);
			case "Boolean":
				return args == null || args.length == 0 ? false : SwfAvm2Builtins.truthy(first);
			case "String":
				return args == null || args.length == 0 ? "" : SwfAvm2Builtins.toString(first);
			case "Object":
				return (first == null || SwfAvm2Undefined.is(first)) ? (new SwfAvm2Record() : Dynamic) : first;
			case "Array":
				return SwfAvm2Builtins.construct("Array", args);
			case "RegExp":
				if (args != null && args.length == 1 && Std.isOfType(first, SwfAvm2RegExp))
					return first;
				return SwfAvm2Builtins.construct("RegExp", args);
			case "Date":
				return new SwfAvm2Date(runtime, []).formatIso();
			case "Namespace":
				if (args != null && args.length == 1 && Std.isOfType(first, SwfAvm2Record) && (cast first : SwfAvm2Record).matchesTaggedType("Namespace"))
					return first;
				return SwfAvm2Sampler.namespaceFactory(runtime, args != null ? args : []);
			case "QName":
				if (args != null && args.length == 1 && Std.isOfType(first, SwfAvm2Record) && (cast first : SwfAvm2Record).matchesTaggedType("QName"))
					return first;
				return SwfAvm2Sampler.qname(runtime, args != null ? args : []);
			case "XML":
				return SwfAvm2Xml.parse(first);
			case "XMLList":
				return SwfAvm2Builtins.construct("XMLList", args, runtime);
			case "Error", "TypeError", "ReferenceError", "RangeError", "ArgumentError", "VerifyError", "SecurityError", "SyntaxError",
				"URIError", "EvalError", "DefinitionError", "EOFError", "flash.errors.EOFError", "flash.errors.IOError", "IOError",
				"flash.errors.IllegalOperationError", "IllegalOperationError":
				return SwfAvm2Builtins.construct(className, args);
			default:
				var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(className);
				if (vecElem != null)
					return new SwfAvm2VectorType(runtime, vecElem).convert(args);
				if (args == null || args.length != 1)
					runtime.throwAvmError("ArgumentError", '$className() type coercion expects 1 argument', 1112);
				if (first == null || SwfAvm2Undefined.is(first))
					return null;
				return runtime.coerceToTypeName(first, className);
		}
	}
}
