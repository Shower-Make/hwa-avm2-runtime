package swf.avm2;

/**
 * Parameterized `Vector.<T>` class descriptor produced by `OApplyType` (`0x53`)
 * or `TypeName` (`0x1D`) multiname resolution.
 */
class SwfAvm2VectorType {
	public final runtime:SwfAvm2Runtime;
	public final elementTypeName:String;
	public final fullTypeName:String;

	public function new(runtime:SwfAvm2Runtime, elementTypeName:String) {
		this.runtime = runtime;
		var norm = SwfAvm2Vector.normalizeElemType(elementTypeName);
		this.elementTypeName = norm;
		this.fullTypeName = '__AS3__.vec.Vector.<$norm>';
	}

	public function construct(args:Array<Dynamic>):SwfAvm2Vector {
		var rawLen = args != null && args.length > 0 ? SwfAvm2Builtins.toUInt(args[0]) : 0.0;
		if (rawLen < 0.0 || rawLen > SwfAvm2Vector.MAX_VECTOR_LEN) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", "Vector length is out of range", 1125);
			throw "RangeError #1125";
		}
		var len = Std.int(rawLen);
		var fixed = args != null && args.length > 1 ? SwfAvm2Builtins.truthy(args[1]) : false;
		return new SwfAvm2Vector(runtime, elementTypeName, len, fixed);
	}

	/** AS3 `Vector.<T>(source)` conversion syntax (distinct from `new Vector.<T>(len, fixed)`). */
	public function convert(args:Array<Dynamic>):SwfAvm2Vector {
		if (args == null || args.length != 1)
			runtime.throwAvmError("ArgumentError", "Vector.<T>() conversion expects exactly 1 argument", 1112);
		var src:Dynamic = args[0];
		if (Std.isOfType(src, SwfAvm2Vector)) {
			var v:SwfAvm2Vector = cast src;
			if (v.elementTypeName == elementTypeName)
				return v;
			var vLen = v.getLength();
			var out = new SwfAvm2Vector(runtime, elementTypeName, vLen, false);
			for (i in 0...vLen)
				out.setAt(i, v.getAt(i));
			return out;
		}
		if (Std.isOfType(src, Array)) {
			var arr:Array<Dynamic> = cast src;
			var out = new SwfAvm2Vector(runtime, elementTypeName, arr.length, false);
			for (i in 0...arr.length)
				out.setAt(i, arr[i]);
			return out;
		}
		runtime.throwAvmError("TypeError", 'Type Coercion failed: cannot convert $src to $fullTypeName', 1034);
		return null;
	}
}

/**
 * Sandboxed, rollback-safe ActionScript 3 `__AS3__.vec.Vector.<T>` instance.
 * Uses unboxed contiguous `Array<Int>` (`ArrayBytes_Int` = `int32_t*`) for `Vector.<int>` and
 * `Array<Float>` (`ArrayBytes_Float` = `double*`) for `Vector.<uint>` / `Vector.<Number>`,
 * eliminating per-element boxing in hot loops, JIT kernels, mark-sweep GC, and rollback snapshots.
 */
class SwfAvm2Vector {
	public static inline var MAX_VECTOR_LEN:Int = 1048576;

	public final runtime:SwfAvm2Runtime;
	public final elementTypeName:String;
	public final elementTypeCode:Int;
	public final fullTypeName:String;
	public final isIntVec:Bool;
	public final isUintVec:Bool;
	public final isFloatVec:Bool;
	public final isScalarNumericVec:Bool;
	@:keep public final vecFastKind:Int;

	/** Unboxed contiguous scalar backing buffers (`ArrayBytes_Int` & `ArrayBytes_Float` on HashLink). */
	public final intItems:Array<Int> = [];
	public final floatItems:Array<Float> = [];
	final _objItems:Array<Dynamic> = [];
	var _boxedMirror:Array<Dynamic> = null;
	var _boxedDirty:Bool = true;

	public var items(get, never):Array<Dynamic>;
	public var fixed:Bool = false;

	/** O(1) epoch stamps for zero-allocation GC marking and snapshot deduplication. */
	public var _gcMark:Int = 0;
	public var _snapStamp:Int = 0;
	public var _snapId:Int = 0;

	public function new(runtime:SwfAvm2Runtime, elementTypeName:String, initialLength:Int = 0, fixed:Bool = false) {
		this.runtime = runtime;
		this.elementTypeName = normalizeElemType(elementTypeName);
		this.elementTypeCode = SwfAvm2Value.classifyTypeName(this.elementTypeName);
		this.isIntVec = this.elementTypeCode == SwfAvm2Value.TYPE_INT;
		this.isUintVec = this.elementTypeCode == SwfAvm2Value.TYPE_UINT;
		this.isFloatVec = this.elementTypeCode == SwfAvm2Value.TYPE_NUMBER;
		this.isScalarNumericVec = this.isIntVec || this.isUintVec || this.isFloatVec;
		this.vecFastKind = this.isIntVec ? 1 : (this.isFloatVec ? 2 : (this.isUintVec ? 3 : 0));
		this.fullTypeName = '__AS3__.vec.Vector.<${this.elementTypeName}>';
		if (initialLength > 0)
			setLengthInternal(initialLength);
		this.fixed = fixed;
	}

	function get_items():Array<Dynamic> {
		if (!isScalarNumericVec)
			return _objItems;
		if (_boxedMirror == null)
			_boxedMirror = [];
		if (isIntVec) {
			var len = intItems.length;
			if (_boxedDirty || _boxedMirror.length != len) {
				_boxedMirror.resize(len);
				for (i in 0...len)
					_boxedMirror[i] = intItems[i];
				_boxedDirty = false;
			}
			return _boxedMirror;
		}
		var flen = floatItems.length;
		if (_boxedDirty || _boxedMirror.length != flen) {
			_boxedMirror.resize(flen);
			for (i in 0...flen)
				_boxedMirror[i] = floatItems[i];
			_boxedDirty = false;
		}
		return _boxedMirror;
	}

	public inline function markScalarMutated():Void {
		_boxedDirty = true;
	}

	public static function normalizeElemType(raw:String):String {
		if (raw == null || raw == "" || raw == "*")
			return "*";
		var s = StringTools.replace(raw, "::", ".");
		return switch (s) {
			case "int", "uint", "Number", "Boolean", "String", "Object", "*": s;
			default: s;
		};
	}

	public static function extractElemTypeFromTypeName(typeName:String):Null<String> {
		if (typeName == null)
			return null;
		var norm = StringTools.replace(typeName, "::", ".");
		if (norm == "Vector" || norm == "__AS3__.vec.Vector")
			return "*";
		var lt = norm.indexOf(".<");
		if (lt < 0)
			return null;
		var prefix = norm.substr(0, lt);
		if (prefix != "Vector" && prefix != "__AS3__.vec.Vector")
			return null;
		if (StringTools.endsWith(norm, ">"))
			return normalizeElemType(norm.substr(lt + 2, norm.length - (lt + 3)));
		return "*";
	}

	public function defaultElement():Dynamic {
		return switch (elementTypeCode) {
			case SwfAvm2Value.TYPE_INT: 0;
			case SwfAvm2Value.TYPE_UINT: 0;
			case SwfAvm2Value.TYPE_NUMBER: 0.0;
			case SwfAvm2Value.TYPE_BOOL: false;
			default: null;
		};
	}

	public function coerceElement(value:Dynamic):Dynamic {
		return switch (elementTypeCode) {
			case SwfAvm2Value.TYPE_ANY:
				SwfAvm2Undefined.is(value) ? null : value;
			case SwfAvm2Value.TYPE_OBJECT:
				SwfAvm2Undefined.is(value) ? null : value;
			case SwfAvm2Value.TYPE_INT:
				SwfAvm2Builtins.toInt32(value);
			case SwfAvm2Value.TYPE_UINT:
				SwfAvm2Builtins.toUInt(value);
			case SwfAvm2Value.TYPE_NUMBER:
				SwfAvm2Builtins.toNumber(value);
			case SwfAvm2Value.TYPE_BOOL:
				SwfAvm2Builtins.truthy(value);
			case SwfAvm2Value.TYPE_STRING:
				(value == null || SwfAvm2Undefined.is(value)) ? null : SwfAvm2Builtins.toString(value);
			default:
				runtime != null ? runtime.coerceToTypeName(value, elementTypeName) : value;
		};
	}

	inline function checkNotFixed():Void {
		if (fixed && runtime != null)
			runtime.throwAvmError("RangeError", "Cannot change the length of a fixed Vector", 1126);
	}

	function setLengthInternal(newLen:Int):Void {
		if (newLen < 0 || newLen > MAX_VECTOR_LEN) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'Vector length $newLen out of range', 1125);
			return;
		}
		if (isIntVec) {
			var prev = intItems.length;
			intItems.resize(newLen);
			for (i in prev...newLen)
				intItems[i] = 0;
			_boxedDirty = true;
			return;
		}
		if (isScalarNumericVec) {
			var prevF = floatItems.length;
			floatItems.resize(newLen);
			for (i in prevF...newLen)
				floatItems[i] = 0.0;
			_boxedDirty = true;
			return;
		}
		var prevO = _objItems.length;
		_objItems.resize(newLen);
		if (newLen > prevO) {
			var def = defaultElement();
			for (i in prevO...newLen)
				_objItems[i] = def;
		}
	}

	public inline function getLength():Int {
		return isIntVec ? intItems.length : (isScalarNumericVec ? floatItems.length : _objItems.length);
	}

	public function setLength(newLen:Int):Void {
		if (newLen == getLength())
			return;
		checkNotFixed();
		setLengthInternal(newLen);
	}

	public inline function getIntAt(index:Int):Int {
		if (index < 0 || index >= intItems.length) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range ${intItems.length}.', 1125);
			return 0;
		}
		return intItems[index];
	}

	public inline function setIntAt(index:Int, v:Int):Void {
		var len = intItems.length;
		if (index < 0 || index > len || (fixed && index == len)) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range $len.', 1125);
			return;
		}
		_boxedDirty = true;
		if (index == len)
			intItems.push(v);
		else
			intItems[index] = v;
	}

	public inline function getFloatAt(index:Int):Float {
		if (index < 0 || index >= floatItems.length) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range ${floatItems.length}.', 1125);
			return 0.0;
		}
		return floatItems[index];
	}

	public inline function setFloatAt(index:Int, v:Float):Void {
		var len = floatItems.length;
		if (index < 0 || index > len || (fixed && index == len)) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range $len.', 1125);
			return;
		}
		_boxedDirty = true;
		if (index == len)
			floatItems.push(v);
		else
			floatItems[index] = v;
	}

	public inline function getAt(index:Int):Dynamic {
		if (isIntVec)
			return getIntAt(index);
		if (isScalarNumericVec)
			return getFloatAt(index);
		if (index < 0 || index >= _objItems.length) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range ${_objItems.length}.', 1125);
			return defaultElement();
		}
		return _objItems[index];
	}

	public inline function setAt(index:Int, value:Dynamic):Void {
		if (isIntVec) {
			setIntAt(index, SwfAvm2Builtins.toInt32(value));
			return;
		}
		if (isUintVec) {
			setFloatAt(index, SwfAvm2Builtins.toUInt(value));
			return;
		}
		if (isFloatVec) {
			setFloatAt(index, SwfAvm2Builtins.toNumber(value));
			return;
		}
		var len = _objItems.length;
		if (index < 0 || index > len || (fixed && index == len)) {
			if (runtime != null)
				runtime.throwAvmError("RangeError", 'The index $index is out of range $len.', 1125);
			return;
		}
		var coerced = coerceElement(value);
		if (index == len)
			_objItems.push(coerced);
		else
			_objItems[index] = coerced;
	}

	inline function pushCoerced(v:Dynamic):Void {
		if (isIntVec) {
			_boxedDirty = true;
			intItems.push(SwfAvm2Builtins.toInt32(v));
		} else if (isUintVec) {
			_boxedDirty = true;
			floatItems.push(SwfAvm2Builtins.toUInt(v));
		} else if (isFloatVec) {
			_boxedDirty = true;
			floatItems.push(SwfAvm2Builtins.toNumber(v));
		} else {
			_objItems.push(coerceElement(v));
		}
	}

	public function getProperty(property:String):Dynamic {
		if (property == "length")
			return getLength();
		if (property == "fixed")
			return fixed;
		var idx = parseCanonicalIndex(property);
		if (idx >= 0)
			return getAt(idx);
		return method(property);
	}

	public function setProperty(property:String, value:Dynamic):Bool {
		if (property == "length") {
			setLength(Std.int(SwfAvm2Builtins.toUInt(value)));
			return true;
		}
		if (property == "fixed") {
			fixed = SwfAvm2Builtins.truthy(value);
			return true;
		}
		var idx = parseCanonicalIndex(property);
		if (idx >= 0) {
			setAt(idx, value);
			return true;
		}
		if (runtime != null)
			runtime.throwAvmError("ReferenceError", 'Cannot create property $property on $fullTypeName', 1056);
		return true;
	}

	public function hasProperty(property:String):Bool {
		if (property == "length" || property == "fixed")
			return true;
		var idx = parseCanonicalIndex(property);
		if (idx >= 0)
			return idx < getLength();
		return method(property) != null;
	}

	static function parseCanonicalIndex(prop:String):Int {
		if (prop == null || prop.length == 0)
			return -1;
		for (i in 0...prop.length) {
			var c = StringTools.fastCodeAt(prop, i);
			if (c < 48 || c > 57)
				return -1;
		}
		var parsed = Std.parseInt(prop);
		return parsed != null && parsed >= 0 ? parsed : -1;
	}

	public function matchesVectorType(targetElemType:String):Bool {
		var norm = normalizeElemType(targetElemType);
		return elementTypeName == norm;
	}

	function formatJoined(sep:String):String {
		if (isIntVec) {
			var buf = new StringBuf();
			for (i in 0...intItems.length) {
				if (i > 0) buf.add(sep);
				buf.add(intItems[i]);
			}
			return buf.toString();
		}
		if (isScalarNumericVec) {
			var bufF = new StringBuf();
			for (i in 0...floatItems.length) {
				if (i > 0) bufF.add(sep);
				bufF.add(SwfAvm2Builtins.toString(floatItems[i]));
			}
			return bufF.toString();
		}
		return _objItems.map(v -> v == null || SwfAvm2Undefined.is(v) ? "" : SwfAvm2Builtins.toString(v)).join(sep);
	}

	public function method(name:String):Null<SwfAvm2Function> {
		var fn:Array<Dynamic>->Dynamic = switch (name) {
			case "push":
				a -> {
					checkNotFixed();
					if (a != null)
						for (v in a)
							pushCoerced(v);
					getLength();
				};
			case "pop":
				_ -> {
					checkNotFixed();
					var len = getLength();
					if (len == 0) return defaultElement();
					_boxedDirty = true;
					isIntVec ? (intItems.pop() : Dynamic) : (isScalarNumericVec ? (floatItems.pop() : Dynamic) : _objItems.pop());
				};
			case "shift":
				_ -> {
					checkNotFixed();
					var len = getLength();
					if (len == 0) return defaultElement();
					_boxedDirty = true;
					isIntVec ? (intItems.shift() : Dynamic) : (isScalarNumericVec ? (floatItems.shift() : Dynamic) : _objItems.shift());
				};
			case "unshift":
				a -> {
					checkNotFixed();
					if (a != null) {
						_boxedDirty = true;
						for (i in 0...a.length) {
							if (isIntVec) intItems.insert(i, SwfAvm2Builtins.toInt32(a[i]));
							else if (isUintVec) floatItems.insert(i, SwfAvm2Builtins.toUInt(a[i]));
							else if (isFloatVec) floatItems.insert(i, SwfAvm2Builtins.toNumber(a[i]));
							else _objItems.insert(i, coerceElement(a[i]));
						}
					}
					getLength();
				};
			case "join":
				a -> {
					var sep = a != null && a.length > 0 && !SwfAvm2Undefined.is(a[0]) ? SwfAvm2Builtins.toString(a[0]) : ",";
					formatJoined(sep);
				};
			case "toString", "toLocaleString":
				_ -> formatJoined(",");
			case "reverse":
				_ -> {
					_boxedDirty = true;
					if (isIntVec) intItems.reverse();
					else if (isScalarNumericVec) floatItems.reverse();
					else _objItems.reverse();
					this;
				};
			case "indexOf":
				a -> {
					var len = getLength();
					var needle = a != null && a.length > 0 ? coerceElement(a[0]) : defaultElement();
					var from = a != null && a.length > 1 ? Std.int(SwfAvm2Builtins.toNumber(a[1])) : 0;
					if (from < 0)
						from = Std.int(Math.max(0, len + from));
					var found = -1;
					for (i in from...len) {
						if (SwfAvm2Runtime.strictEqualsPublic(getAt(i), needle)) {
							found = i;
							break;
						}
					}
					found;
				};
			case "lastIndexOf":
				a -> {
					var len = getLength();
					var needle = a != null && a.length > 0 ? coerceElement(a[0]) : defaultElement();
					var from = a != null && a.length > 1 ? Std.int(SwfAvm2Builtins.toNumber(a[1])) : len - 1;
					if (from < 0)
						from = len + from;
					if (from >= len)
						from = len - 1;
					var found = -1;
					var i = from;
					while (i >= 0) {
						if (SwfAvm2Runtime.strictEqualsPublic(getAt(i), needle)) {
							found = i;
							break;
						}
						i--;
					}
					found;
				};
			case "slice":
				a -> {
					var len = getLength();
					var s = a != null && a.length > 0 ? normalizeSlice(Std.int(SwfAvm2Builtins.toNumber(a[0])), len) : 0;
					var e = a != null && a.length > 1 ? normalizeSlice(Std.int(SwfAvm2Builtins.toNumber(a[1])), len) : len;
					var out = new SwfAvm2Vector(runtime, elementTypeName, 0, false);
					if (e > s) {
						if (isIntVec) {
							for (i in s...e) out.intItems.push(intItems[i]);
						} else if (isScalarNumericVec) {
							for (i in s...e) out.floatItems.push(floatItems[i]);
						} else {
							for (i in s...e) out._objItems.push(_objItems[i]);
						}
					}
					out;
				};
			case "concat":
				a -> {
					var out = new SwfAvm2Vector(runtime, elementTypeName, 0, false);
					var len = getLength();
					for (i in 0...len)
						out.pushCoerced(getAt(i));
					if (a != null) {
						for (arg in a) {
							if (Std.isOfType(arg, SwfAvm2Vector)) {
								var sv:SwfAvm2Vector = cast arg;
								var slen = sv.getLength();
								for (i in 0...slen)
									out.pushCoerced(sv.getAt(i));
							} else if (Std.isOfType(arg, Array)) {
								for (v in (cast arg : Array<Dynamic>))
									out.pushCoerced(v);
							} else {
								out.pushCoerced(arg);
							}
						}
					}
					out;
				};
			case "splice":
				a -> {
					checkNotFixed();
					_boxedDirty = true;
					var len = getLength();
					var start = a != null && a.length > 0 ? normalizeSlice(Std.int(SwfAvm2Builtins.toNumber(a[0])), len) : 0;
					var delCount = a == null || a.length < 2 ? (len - start) : Std.int(Math.max(0, Math.min(len - start, SwfAvm2Builtins.toNumber(a[1]))));
					var removed = new SwfAvm2Vector(runtime, elementTypeName, 0, false);
					if (isIntVec) {
						for (_ in 0...delCount)
							removed.intItems.push(intItems.splice(start, 1)[0]);
						if (a != null && a.length > 2)
							for (i in 2...a.length)
								intItems.insert(start + i - 2, SwfAvm2Builtins.toInt32(a[i]));
					} else if (isScalarNumericVec) {
						for (_ in 0...delCount)
							removed.floatItems.push(floatItems.splice(start, 1)[0]);
						if (a != null && a.length > 2)
							for (i in 2...a.length)
								floatItems.insert(start + i - 2, isUintVec ? SwfAvm2Builtins.toUInt(a[i]) : SwfAvm2Builtins.toNumber(a[i]));
					} else {
						for (_ in 0...delCount)
							removed._objItems.push(_objItems.splice(start, 1)[0]);
						if (a != null && a.length > 2)
							for (i in 2...a.length)
								_objItems.insert(start + i - 2, coerceElement(a[i]));
					}
					removed;
				};
			case "sort":
				a -> {
					if (!isScalarNumericVec) {
						var res:Dynamic = SwfAvm2Builtins.sortArrayLike(runtime, _objItems, a);
						return res == _objItems ? (this : Dynamic) : res;
					}
					var boxCopy = get_items().copy();
					var resS:Dynamic = SwfAvm2Builtins.sortArrayLike(runtime, boxCopy, a);
					if (resS == boxCopy) {
						_boxedDirty = true;
						if (isIntVec) {
							intItems.resize(boxCopy.length);
							for (i in 0...boxCopy.length)
								intItems[i] = SwfAvm2Builtins.toInt32(boxCopy[i]);
						} else {
							floatItems.resize(boxCopy.length);
							for (i in 0...boxCopy.length)
								floatItems[i] = isUintVec ? SwfAvm2Builtins.toUInt(boxCopy[i]) : SwfAvm2Builtins.toNumber(boxCopy[i]);
						}
						return (this : Dynamic);
					}
					return resS;
				};
			case "forEach":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb != null) {
						var len = getLength();
						for (i in 0...len) {
							if (i >= getLength()) break;
							cb.callWithAnyReceiver(thisObj, [getAt(i), i, this]);
						}
					}
					null;
				};
			case "map":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					var out = new SwfAvm2Vector(runtime, elementTypeName, 0, false);
					if (cb != null) {
						var len = getLength();
						for (i in 0...len) {
							if (i >= getLength()) break;
							out.pushCoerced(cb.callWithAnyReceiver(thisObj, [getAt(i), i, this]));
						}
					}
					out;
				};
			case "filter":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					var out = new SwfAvm2Vector(runtime, elementTypeName, 0, false);
					if (cb != null) {
						var len = getLength();
						for (i in 0...len) {
							if (i >= getLength()) break;
							var el = getAt(i);
							if (SwfAvm2Builtins.truthy(cb.callWithAnyReceiver(thisObj, [el, i, this])))
								out.pushCoerced(el);
						}
					}
					out;
				};
			case "every":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb == null)
						return true;
					var len = getLength();
					for (i in 0...len) {
						if (i >= getLength()) break;
						if (!SwfAvm2Builtins.truthy(cb.callWithAnyReceiver(thisObj, [getAt(i), i, this])))
							return false;
					}
					true;
				};
			case "some":
				a -> {
					var cb = a != null && a.length > 0 ? Std.downcast(a[0], SwfAvm2Function) : null;
					var thisObj = a != null && a.length > 1 ? a[1] : null;
					if (cb == null)
						return false;
					var len = getLength();
					for (i in 0...len) {
						if (i >= getLength()) break;
						if (SwfAvm2Builtins.truthy(cb.callWithAnyReceiver(thisObj, [getAt(i), i, this])))
							return true;
					}
					false;
				};
			case "hasOwnProperty":
				a -> a != null && a.length > 0 && hasProperty(SwfAvm2Builtins.toString(a[0]));
			default:
				null;
		};
		return fn == null ? null : new SwfAvm2Function(runtime, null, null, fn);
	}

	static inline function normalizeSlice(index:Int, len:Int):Int
		return Std.int(Math.max(0, Math.min(len, index < 0 ? len + index : index)));
}
