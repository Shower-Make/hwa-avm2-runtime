package swf.avm2;

import display.Affine2D;
import display.MatrixOps;
import swf.avm2.SwfAvm2Geometry3D.*;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2Vector;

/** Engine-independent unboxed implementations for the common flash.geom value classes. */
class SwfAvm2Geometry {
	public static function construct(className:String, args:Array<Dynamic>, ?runtime:SwfAvm2Runtime):Dynamic {
		var descriptor = SwfAvm2NativeBindings.find(className);
		if (descriptor == null || !StringTools.startsWith(descriptor.qualifiedName,"flash.geom.") || descriptor.factory == null)
			return null;
		return descriptor.factory(runtime, args != null ? args : []);
	}

	@:avm2HostFactory("flash.geom.Point")
	public static function createPoint(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return point(number(arg(args, 0, 0)), number(arg(args, 1, 0)));

	@:avm2HostFactory("flash.geom.Rectangle")
	public static function createRectangle(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return rectangle(number(arg(args, 0, 0)), number(arg(args, 1, 0)),
			number(arg(args, 2, 0)), number(arg(args, 3, 0)));

	@:avm2HostFactory("flash.geom.Matrix")
	public static function createMatrix(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return matrix(number(arg(args, 0, 1)), number(arg(args, 1, 0)),
			number(arg(args, 2, 0)), number(arg(args, 3, 1)), number(arg(args, 4, 0)), number(arg(args, 5, 0)));

	@:avm2HostFactory("flash.geom.ColorTransform")
	public static function createColorTransform(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return colorTransform(number(arg(args, 0, 1)), number(arg(args, 1, 1)),
			number(arg(args, 2, 1)), number(arg(args, 3, 1)), number(arg(args, 4, 0)), number(arg(args, 5, 0)),
			number(arg(args, 6, 0)), number(arg(args, 7, 0)));

	@:avm2HostFactory("flash.geom.Vector3D")
	public static function createVector3D(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return vector3D(number(arg(args, 0, 0)), number(arg(args, 1, 0)), number(arg(args, 2, 0)), number(arg(args, 3, 0)));

	@:avm2HostFactory("flash.geom.Matrix3D")
	public static function createMatrix3D(runtime:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record
		return matrix3D(runtime, arg(args, 0, null));

	public static function has(record:SwfAvm2Record, property:String):Bool {
		switch (record.geomKind) {
			case SwfAvm2Record.GEOM_POINT:
				return property == "x" || property == "y" || property == "length";
			case SwfAvm2Record.GEOM_RECT:
				return switch (property) {
					case "x", "y", "width", "height", "left", "top", "right", "bottom", "topLeft", "bottomRight", "size": true;
					default: false;
				};
			case SwfAvm2Record.GEOM_MATRIX:
				return switch (property) {
					case "a", "b", "c", "d", "tx", "ty": true;
					default: false;
				};
			default:
		}
		var type = record.peekPropBoxed("type");
		if (type == null)
			return false;
		if (type == "Matrix3D")
			return property == "rawData" || property == "position" || property == "determinant" || property == "precisionThroughProjection";
		if (type == "Vector3D")
			return property == "length" || property == "lengthSquared";
		if (type == "Socket")
			return property == "bytesAvailable";
		return switch (type) {
			case "Point": property == "length";
			case "Rectangle":
				switch (property) {
					case "left", "top", "right", "bottom", "topLeft", "bottomRight", "size": true;
					default: false;
				};
			case "ColorTransform": property == "color" || property == "alphaMultiplier";
			default: false;
		};
	}

	public static function get(record:SwfAvm2Record, property:String):Dynamic {
		switch (record.geomKind) {
			case SwfAvm2Record.GEOM_POINT:
				return switch (property) {
					case "x": record.gx;
					case "y": record.gy;
					case "length": Math.sqrt(record.gx * record.gx + record.gy * record.gy);
					default: null;
				};
			case SwfAvm2Record.GEOM_RECT:
				var x = record.gx, y = record.gy, w = record.gw, h = record.gh;
				return switch (property) {
					case "x", "left": x;
					case "y", "top": y;
					case "width": w;
					case "height": h;
					case "right": x + w;
					case "bottom": y + h;
					case "topLeft": point(x, y);
					case "bottomRight": point(x + w, y + h);
					case "size": point(w, h);
					default: null;
				};
			case SwfAvm2Record.GEOM_MATRIX:
				return switch (property) {
					case "a": record.gx;
					case "b": record.gy;
					case "c": record.gw;
					case "d": record.gh;
					case "tx": record.gtx;
					case "ty": record.gty;
					default: null;
				};
			default:
		}
		var tProbe = record.peekPropBoxed("type");
		if (tProbe == null)
			return null;
		var value = function(name:String):Float return number(record.peekPropBoxed(name));
		if (tProbe == "Matrix3D") {
			var data:SwfAvm2Vector = cast record.values.get("rawData");
			return switch (property) {
				case "rawData": data;
				case "position": vector3D(dataNumber(data, 12), dataNumber(data, 13), dataNumber(data, 14), 0);
				case "determinant": determinant3D(data);
				case "precisionThroughProjection": true;
				default: null;
			};
		}
		if (tProbe == "Vector3D") {
			var x = value("x"), y = value("y"), z = value("z");
			return switch (property) {
				case "lengthSquared": x*x + y*y + z*z;
				case "length": Math.sqrt(x*x + y*y + z*z);
				default: null;
			};
		}
		if (tProbe == "Socket") {
			var input:SwfAvm2ByteArray = cast record.peekPropBoxed("__socketInput");
			return property == "bytesAvailable" && input != null ? input.byteLength - input.position : null;
		}
		return switch (tProbe) {
			case "Point" if (property == "length"): Math.sqrt(value("x") * value("x") + value("y") * value("y"));
			case "Rectangle":
				var x = value("x"), y = value("y"), w = value("width"), h = value("height");
				switch (property) {
					case "left": x;
					case "top": y;
					case "right": x + w;
					case "bottom": y + h;
					case "topLeft": point(x, y);
					case "bottomRight": point(x + w, y + h);
					case "size": point(w, h);
					default: null;
				}
			case "ColorTransform" if (property == "color"):
				(Std.int(value("redOffset")) << 16) | (Std.int(value("greenOffset")) << 8) | Std.int(value("blueOffset"));
			case "ColorTransform" if (property == "alphaMultiplier"): value("alphaMultiplier");
			default: null;
		};
	}

	public static function set(record:SwfAvm2Record, property:String, input:Dynamic):Bool {
		switch (record.geomKind) {
			case SwfAvm2Record.GEOM_POINT:
				switch (property) {
					case "x": record.gx = number(input); return true;
					case "y": record.gy = number(input); return true;
					default: return false;
				}
			case SwfAvm2Record.GEOM_RECT:
				var x = record.gx, y = record.gy, w = record.gw, h = record.gh;
				switch (property) {
					case "x": record.gx = number(input); return true;
					case "y": record.gy = number(input); return true;
					case "width": record.gw = number(input); return true;
					case "height": record.gh = number(input); return true;
					case "left":
						var nl = number(input);
						record.gx = nl;
						record.gw = x + w - nl;
						return true;
					case "top":
						var nt = number(input);
						record.gy = nt;
						record.gh = y + h - nt;
						return true;
					case "right":
						record.gw = number(input) - x;
						return true;
					case "bottom":
						record.gh = number(input) - y;
						return true;
					case "topLeft":
						var right = x + w, bottom = y + h, left = ptX(input), top = ptY(input);
						record.gx = left;
						record.gy = top;
						record.gw = right - left;
						record.gh = bottom - top;
						return true;
					case "bottomRight":
						record.gw = ptX(input) - x;
						record.gh = ptY(input) - y;
						return true;
					case "size":
						record.gw = ptX(input);
						record.gh = ptY(input);
						return true;
					default:
						return false;
				}
			case SwfAvm2Record.GEOM_MATRIX:
				switch (property) {
					case "a": record.gx = number(input); return true;
					case "b": record.gy = number(input); return true;
					case "c": record.gw = number(input); return true;
					case "d": record.gh = number(input); return true;
					case "tx": record.gtx = number(input); return true;
					case "ty": record.gty = number(input); return true;
					default: return false;
				}
			default:
		}
		var type = record.peekPropBoxed("type");
		if (type == null)
			return false;
		if (type == "Matrix3D") {
			if (property == "rawData") {
				if (Std.isOfType(input, SwfAvm2Vector)) {
					var source:SwfAvm2Vector = cast input;
					if (source.elementTypeName == "Number" && source.getLength() == 16) record.values.set("rawData", source);
				}
				return true;
			}
			if (property == "position") {
				var data:SwfAvm2Vector = cast record.values.get("rawData");
				data.setAt(12, ptX(input));
				data.setAt(13, ptY(input));
				data.setAt(14, n(rec(input), "z"));
				return true;
			}
			return false;
		}
		if (type == "Vector3D") {
			if (property == "x" || property == "y" || property == "z" || property == "w") {
				record.values.set(property, number(input));
				return true;
			}
			return false;
		}
		if (type == "ColorTransform") {
			var n = number(input);
			switch (property) {
				case "color":
					var color:Int = Std.int(n);
					record.values.set("redOffset", (color >> 16) & 0xFF);
					record.values.set("greenOffset", (color >> 8) & 0xFF);
					record.values.set("blueOffset", color & 0xFF);
				case "alphaMultiplier": record.values.set(property, n);
				default: return false;
			}
			return true;
		}
		return false;
	}

	/** Zero-closure-allocation fast path for `Matrix`, `Point`, and `Rectangle` method calls inside `executeTape`. */
	public static function tryCallDirect(record:SwfAvm2Record, name:String, vTags:Array<Int>, vNums:Array<Float>, vObjs:Array<Dynamic>,
			argBase:Int, nargs:Int, outBox:Array<Dynamic>):Int {
		// Returns: 0 = not handled, 1 = void/null, 2 = float in outFloat, 3 = bool in outBool, 4 = obj in outBox[0]
		inline function fArg(idx:Int, def:Float):Float {
			if (idx >= nargs)
				return def;
			var s = argBase + idx;
			var t = vTags[s];
			return (t == SwfAvm2Value.TAG_FLOAT || t == SwfAvm2Value.TAG_INT || t == SwfAvm2Value.TAG_BOOL) ? vNums[s]
				: (t == SwfAvm2Value.TAG_NULL ? 0.0 : (t == SwfAvm2Value.TAG_UNDEFINED ? 0.0 : number(vObjs[s])));
		}
		inline function rArg(idx:Int):Null<SwfAvm2Record> {
			if (idx >= nargs)
				return null;
			var s = argBase + idx;
			return (vTags[s] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vObjs[s], SwfAvm2Record)) ? (cast vObjs[s] : SwfAvm2Record) : null;
		}

		switch (record.geomKind) {
			case SwfAvm2Record.GEOM_MATRIX:
				switch (name) {
					case "transformPoint":
						var p = rArg(0);
						var px = p != null ? getPtX(p) : 0.0;
						var py = p != null ? getPtY(p) : 0.0;
						outBox[0] = point(px * record.gx + py * record.gw + record.gtx, px * record.gy + py * record.gh + record.gty);
						return 4;
					case "deltaTransformPoint":
						var p = rArg(0);
						var px = p != null ? getPtX(p) : 0.0;
						var py = p != null ? getPtY(p) : 0.0;
						outBox[0] = point(px * record.gx + py * record.gw, px * record.gy + py * record.gh);
						return 4;
					case "translate":
						record.gtx += fArg(0, 0.0);
						record.gty += fArg(1, 0.0);
						return 1;
					case "scale":
						var sx = fArg(0, 1.0), sy = fArg(1, 1.0);
						record.gx *= sx;
					record.gy *= sy;
					record.gw *= sx;
						record.gh *= sy;
					record.gtx *= sx;
					record.gty *= sy;
						return 1;
					case "rotate":
						var angle = fArg(0, 0.0);
						var cos = Math.cos(angle), sin = Math.sin(angle);
						var a = record.gx, b = record.gy, c = record.gw, d = record.gh;
						record.gx = a * cos - b * sin;
						record.gy = a * sin + b * cos;
						record.gw = c * cos - d * sin;
						record.gh = c * sin + d * cos;
						var tx = record.gtx, ty = record.gty;
						record.gtx = tx * cos - ty * sin;
						record.gty = tx * sin + ty * cos;
						return 1;
					case "identity":
						record.gx = 1.0; record.gy = 0.0; record.gw = 0.0; record.gh = 1.0; record.gtx = 0.0; record.gty = 0.0;
						return 1;
					case "clone":
						outBox[0] = matrix(record.gx, record.gy, record.gw, record.gh, record.gtx, record.gty);
						return 4;
					case "concat":
						var o = rArg(0);
						if (o != null) {
							setMatrix(record, multiply(matrixOf(record), matrixOf(o)));
						}
						return 1;
					case "invert":
						invert(record);
						return 1;
					default:
				}
			case SwfAvm2Record.GEOM_POINT:
				switch (name) {
					case "offset":
						record.gx += fArg(0, 0.0);
						record.gy += fArg(1, 0.0);
						return 1;
					case "setTo":
						record.gx = fArg(0, 0.0);
						record.gy = fArg(1, 0.0);
						return 1;
					case "copyFrom":
						var o = rArg(0);
						record.gx = o != null ? getPtX(o) : 0.0;
						record.gy = o != null ? getPtY(o) : 0.0;
						return 1;
					case "add":
						var o = rArg(0);
						outBox[0] = point(record.gx + (o != null ? getPtX(o) : 0.0), record.gy + (o != null ? getPtY(o) : 0.0));
						return 4;
					case "subtract":
						var o = rArg(0);
						outBox[0] = point(record.gx - (o != null ? getPtX(o) : 0.0), record.gy - (o != null ? getPtY(o) : 0.0));
						return 4;
					case "clone":
						outBox[0] = point(record.gx, record.gy);
						return 4;
					case "normalize":
						var targetLen = fArg(0, 1.0);
						var cur = Math.sqrt(record.gx * record.gx + record.gy * record.gy);
						if (cur != 0.0) {
							var s = targetLen / cur;
							record.gx *= s;
							record.gy *= s;
						}
						return 1;
					default:
				}
			case SwfAvm2Record.GEOM_RECT:
				switch (name) {
					case "offset":
						record.gx += fArg(0, 0.0);
						record.gy += fArg(1, 0.0);
						return 1;
					case "setTo":
						record.gx = fArg(0, 0.0);
						record.gy = fArg(1, 0.0);
						record.gw = fArg(2, 0.0);
						record.gh = fArg(3, 0.0);
						return 1;
					case "contains":
						outBox[0] = contains(record, fArg(0, 0.0), fArg(1, 0.0));
						return 3;
					case "containsPoint":
						var p = rArg(0);
						outBox[0] = p != null && contains(record, getPtX(p), getPtY(p));
						return 3;
					case "clone":
						outBox[0] = rectangle(record.gx, record.gy, record.gw, record.gh);
						return 4;
					default:
				}
			default:
		}
		return 0;
	}

	public static function method(record:SwfAvm2Record, property:String):Dynamic {
		var fn:Array<Dynamic>->Dynamic = switch (record.geomKind) {
			case SwfAvm2Record.GEOM_POINT: pointMethod(record, property);
			case SwfAvm2Record.GEOM_RECT: rectangleMethod(record, property);
			case SwfAvm2Record.GEOM_MATRIX: matrixMethod(record, property);
			default:
				switch (record.peekPropBoxed("type")) {
					case "Point": pointMethod(record, property);
					case "Rectangle": rectangleMethod(record, property);
					case "Matrix": matrixMethod(record, property);
					case "Matrix3D": matrix3DMethod(record, property);
					case "Vector3D": vector3DMethod(record, property);
					case "ColorTransform": colorTransformMethod(record, property);
					default: null;
				};
		};
		return fn == null ? null : new SwfAvm2Function(null, null, null, fn);
	}

	// Mutable axis values belong to the VM that first resolves them.
	@:avm2Value("flash.geom.Vector3D.X_AXIS")
	public static function x_axis(_:SwfAvm2Runtime):SwfAvm2Record return vector3D(1, 0, 0, 0);

	@:avm2Value("flash.geom.Vector3D.Y_AXIS")
	public static function y_axis(_:SwfAvm2Runtime):SwfAvm2Record return vector3D(0, 1, 0, 0);

	@:avm2Value("flash.geom.Vector3D.Z_AXIS")
	public static function z_axis(_:SwfAvm2Runtime):SwfAvm2Record return vector3D(0, 0, 1, 0);

	@:avm2Value("flash.geom.Vector3D.ZERO")
	public static function zero(_:SwfAvm2Runtime):SwfAvm2Record return vector3D(0, 0, 0, 0);

	@:avm2Static("flash.geom.Point.distance")
	public static function pointDistance(rt:SwfAvm2Runtime, args:Array<Dynamic>):Float {
		var a = rec(arg(args, 0, null)), b = rec(arg(args, 1, null));
		var dx = getPtX(a) - getPtX(b), dy = getPtY(a) - getPtY(b);
		return Math.sqrt(dx * dx + dy * dy);
	}

	@:avm2Static("flash.geom.Point.interpolate")
	public static function pointInterpolate(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var a = rec(arg(args, 0, null)), b = rec(arg(args, 1, null)), f = number(arg(args, 2, 0.5));
		var bx = getPtX(b), by = getPtY(b);
		return point(bx + (getPtX(a) - bx) * f, by + (getPtY(a) - by) * f);
	}

	@:avm2Static("flash.geom.Point.polar")
	public static function pointPolar(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var length = number(arg(args, 0, 0)), angle = number(arg(args, 1, 0));
		return point(length * Math.cos(angle), length * Math.sin(angle));
	}

	@:avm2Static("flash.geom.Vector3D.distance")
	public static function vector3DDistance(rt:SwfAvm2Runtime, args:Array<Dynamic>):Float {
		var a = rec(arg(args, 0, null)), b = rec(arg(args, 1, null));
		var dx = n(a, "x") - n(b, "x"), dy = n(a, "y") - n(b, "y"), dz = n(a, "z") - n(b, "z");
		return Math.sqrt(dx*dx + dy*dy + dz*dz);
	}

	@:avm2Static("flash.geom.Vector3D.angleBetween")
	public static function vector3DAngleBetween(rt:SwfAvm2Runtime, args:Array<Dynamic>):Float {
		var a = rec(arg(args, 0, null)), b = rec(arg(args, 1, null));
		var den = Math.sqrt((n(a, "x")*n(a, "x") + n(a, "y")*n(a, "y") + n(a, "z")*n(a, "z"))
			* (n(b, "x")*n(b, "x") + n(b, "y")*n(b, "y") + n(b, "z")*n(b, "z")));
		return den == 0 ? 0.0 : Math.acos(Math.max(-1.0, Math.min(1.0,
			(n(a, "x")*n(b, "x") + n(a, "y")*n(b, "y") + n(a, "z")*n(b, "z")) / den)));
	}

	@:avm2Static("flash.geom.Utils3D.projectVector")
	public static function utils3DProjectVector(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var matrix = rec(args[0]), vertex = rec(args[1]);
		if (matrix == null || vertex == null) rt.throwAvmError("TypeError", "Missing projection parameters", 2007);
		return project(matrix, vertex);
	}

	@:avm2Static("flash.geom.Utils3D.projectVectors")
	public static function utils3DProjectVectors(rt:SwfAvm2Runtime, args:Array<Dynamic>):Dynamic {
		var matrix = rec(args[0]), vertices = Std.downcast(args[1], SwfAvm2Vector);
		var projected = Std.downcast(args[2], SwfAvm2Vector), uvts = Std.downcast(args[3], SwfAvm2Vector);
		if (matrix == null || vertices == null || projected == null || uvts == null)
			rt.throwAvmError("TypeError", "Missing projection parameters", 2007);
		projectMany(matrix, vertices, projected, uvts);
		return null;
	}

	@:avm2Static("flash.geom.Matrix3D.interpolate")
	public static function matrix3DInterpolate(rt:SwfAvm2Runtime, args:Array<Dynamic>):SwfAvm2Record {
		var a = rec(arg(args, 0, null)), b = rec(arg(args, 1, null)), t = number(arg(args, 2, 0.0));
		var out = matrix3D(rt);
		if (a != null && b != null) for (i in 0...16) {
			var av = dataNumber(raw3D(a), i), bv = dataNumber(raw3D(b), i);
			raw3D(out).setAt(i, av + (bv - av) * t);
		}
		return out;
	}

	static function pointMethod(p:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "clone": _ -> point(getPtX(p), getPtY(p));
			case "setTo": args -> { setPt(p, number(arg(args, 0, 0)), number(arg(args, 1, 0))); null; };
			case "copyFrom": args -> { var other = rec(arg(args, 0, null)); setPt(p, getPtX(other), getPtY(other)); null; };
			case "offset": args -> { setPt(p, getPtX(p) + number(arg(args, 0, 0)), getPtY(p) + number(arg(args, 1, 0))); null; };
			case "add", "subtract": args -> {
				var other = rec(arg(args, 0, null));
				var sign = name == "add" ? 1.0 : -1.0;
				point(getPtX(p) + sign * getPtX(other), getPtY(p) + sign * getPtY(other));
			};
			case "equals": args -> { var other = rec(arg(args, 0, null)); other != null && getPtX(p) == getPtX(other) && getPtY(p) == getPtY(other); };
			case "normalize": args -> {
				var length = number(arg(args, 0, 1));
				var px = getPtX(p), py = getPtY(p);
				var current = Math.sqrt(px * px + py * py);
				if (current != 0) setPt(p, px * length / current, py * length / current);
				null;
			};
			case "toString": _ -> '(x=${getPtX(p)}, y=${getPtY(p)})';
			default: null;
		};
	}

	static function rectangleMethod(r:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "clone": _ -> rectangle(rX(r), rY(r), rW(r), rH(r));
			case "setTo": args -> { setRect(r, number(arg(args, 0, 0)), number(arg(args, 1, 0)), number(arg(args, 2, 0)), number(arg(args, 3, 0))); null; };
			case "copyFrom": args -> { var o = rec(arg(args, 0, null)); setRect(r, rX(o), rY(o), rW(o), rH(o)); null; };
			case "isEmpty": _ -> rW(r) <= 0 || rH(r) <= 0;
			case "setEmpty": _ -> { setRect(r, 0, 0, 0, 0); null; };
			case "offset": args -> { setRect(r, rX(r) + number(arg(args, 0, 0)), rY(r) + number(arg(args, 1, 0)), rW(r), rH(r)); null; };
			case "offsetPoint": args -> { var p = rec(arg(args, 0, null)); setRect(r, rX(r) + getPtX(p), rY(r) + getPtY(p), rW(r), rH(r)); null; };
			case "inflate": args -> { var dx = number(arg(args, 0, 0)), dy = number(arg(args, 1, 0)); setRect(r, rX(r) - dx, rY(r) - dy, rW(r) + 2 * dx, rH(r) + 2 * dy); null; };
			case "inflatePoint": args -> { var p = rec(arg(args, 0, null)); var dx = getPtX(p), dy = getPtY(p); setRect(r, rX(r) - dx, rY(r) - dy, rW(r) + 2 * dx, rH(r) + 2 * dy); null; };
			case "contains": args -> contains(r, number(arg(args, 0, 0)), number(arg(args, 1, 0)));
			case "containsPoint": args -> { var p = rec(arg(args, 0, null)); p != null && contains(r, getPtX(p), getPtY(p)); };
			case "containsRect": args -> { var o = rec(arg(args, 0, null)); o != null && rX(o) >= rX(r) && rY(o) >= rY(r) && rX(o) + rW(o) <= rX(r) + rW(r) && rY(o) + rH(o) <= rY(r) + rH(r); };
			case "intersects": args -> { var o = rec(arg(args, 0, null)); o != null && intersects(r, o); };
			case "intersection": args -> { var o = rec(arg(args, 0, null)); o == null ? rectangle(0, 0, 0, 0) : overlap(r, o); };
			case "union": args -> { var o = rec(arg(args, 0, null)); o == null ? rectangle(rX(r), rY(r), rW(r), rH(r)) : union(r, o); };
			case "equals": args -> {
				var o = rec(arg(args, 0, null));
				o != null && rX(r) == rX(o) && rY(r) == rY(o) && rW(r) == rW(o) && rH(r) == rH(o);
			};
			case "toString": _ -> '(x=${rX(r)}, y=${rY(r)}, w=${rW(r)}, h=${rH(r)})';
			default: null;
		};
	}

	static function matrixMethod(m:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "copyRowTo", "copyColumnTo", "copyRowFrom", "copyColumnFrom": args -> {
				var index = SwfAvm2Builtins.toInt32(args[0]);
				var v = rec(args[1]);
				var a = matrixOf(m);
				if (name == "copyRowFrom" || name == "copyColumnFrom") {
					// Flash Player also writes a row for copyColumnFrom (see the Matrix compatibility probe).
					if (index == 0) { a.a = n(v,"x"); a.c = n(v,"y"); a.x = n(v,"z"); }
					if (index == 1) { a.b = n(v,"x"); a.d = n(v,"y"); a.y = n(v,"z"); }
					if (index == 0 || index == 1) setMatrix(m, a);
				} else if (index >= 0 && index <= 2 && v != null) {
					var col = name == "copyColumnTo";
					put(v, "x", col ? [a.a,a.c,a.x][index] : [a.a,a.b,0.0][index]);
					put(v, "y", col ? [a.b,a.d,a.y][index] : [a.c,a.d,0.0][index]);
					put(v, "z", col ? (index == 2 ? 1.0 : 0.0) : [a.x,a.y,1.0][index]);
				}
				null;
			};
			case "clone": _ -> { var mf = matrixOf(m); matrix(mf.a, mf.b, mf.c, mf.d, mf.x, mf.y); };
			case "copyFrom": args -> { setMatrix(m, matrixOf(rec(args[0]))); null; };
			case "setTo": args -> {
				setMatrix(m, {a:number(args[0]), b:number(args[1]), c:number(args[2]), d:number(args[3]), x:number(args[4]), y:number(args[5])});
				null;
			};
			case "createGradientBox": args -> {
				var w = number(args[0]), h = number(args[1]), angle = number(arg(args, 2, 0));
				var co = Math.cos(angle), si = Math.sin(angle);
				setMatrix(m, {a:w*co/1638.4, b:h*si/1638.4, c:-w*si/1638.4, d:h*co/1638.4,
					x:number(arg(args, 3, 0)) + w/2, y:number(arg(args, 4, 0)) + h/2});
				null;
			};
			case "identity": _ -> { setMatrix(m, identity()); null; };
			case "translate": args -> {
				var mf = matrixOf(m);
				mf.x += number(arg(args, 0, 0));
				mf.y += number(arg(args, 1, 0));
				setMatrix(m, mf);
				null;
			};
			case "scale": args -> {
				var sx = number(arg(args, 0, 1)), sy = number(arg(args, 1, 1));
				var mf = matrixOf(m);
				setMatrix(m, {a: mf.a * sx, b: mf.b * sy, c: mf.c * sx, d: mf.d * sy, x: mf.x * sx, y: mf.y * sy});
				null;
			};
			case "rotate": args -> {
				var angle = number(arg(args, 0, 0)), cos = Math.cos(angle), sin = Math.sin(angle);
				var mf = matrixOf(m);
				setMatrix(m, {
					a: mf.a * cos - mf.b * sin,
					b: mf.a * sin + mf.b * cos,
					c: mf.c * cos - mf.d * sin,
					d: mf.c * sin + mf.d * cos,
					x: mf.x * cos - mf.y * sin,
					y: mf.x * sin + mf.y * cos
				});
				null;
			};
			case "concat": args -> { var o = rec(arg(args, 0, null)); if (o != null) setMatrix(m, multiply(matrixOf(m), matrixOf(o))); null; };
			case "createBox": args -> {
				var sx = number(arg(args, 0, 1)), sy = number(arg(args, 1, 1)), rotation = number(arg(args, 2, 0));
				var x = number(arg(args, 3, 0)), y = number(arg(args, 4, 0));
				setMatrix(m, {a: sx * Math.cos(rotation), b: sx * Math.sin(rotation), c: -sy * Math.sin(rotation), d: sy * Math.cos(rotation), x: x, y: y});
				null;
			};
			case "transformPoint", "deltaTransformPoint": args -> {
				var p = rec(arg(args, 0, null));
				var x = getPtX(p), y = getPtY(p);
				var mf = matrixOf(m);
				var outX = x * mf.a + y * mf.c, outY = x * mf.b + y * mf.d;
				if (name == "transformPoint") { outX += mf.x; outY += mf.y; }
				point(outX, outY);
			};
			case "invert": _ -> { invert(m); null; };
			case "toString": _ -> { var mf = matrixOf(m); '(a=${mf.a}, b=${mf.b}, c=${mf.c}, d=${mf.d}, tx=${mf.x}, ty=${mf.y})'; };
			default: null;
		};
	}

	static function colorTransformMethod(c:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "clone": _ -> colorTransform(n(c, "redMultiplier"), n(c, "greenMultiplier"), n(c, "blueMultiplier"), n(c, "alphaMultiplier"), n(c, "redOffset"), n(c, "greenOffset"), n(c, "blueOffset"), n(c, "alphaOffset"));
			case "concat": args -> {
				var o = rec(arg(args, 0, null));
				if (o != null) for (channel in ["red", "green", "blue", "alpha"]) {
					var mult = channel + "Multiplier", off = channel + "Offset";
					put(c, off, n(c, off) + n(c, mult) * n(o, off)); put(c, mult, n(c, mult) * n(o, mult));
				}
				null;
			};
			case "toString": _ -> '[ColorTransform redMultiplier=${n(c, "redMultiplier")}, greenMultiplier=${n(c, "greenMultiplier")}, blueMultiplier=${n(c, "blueMultiplier")}, alphaMultiplier=${n(c, "alphaMultiplier")}, redOffset=${n(c, "redOffset")}, greenOffset=${n(c, "greenOffset")}, blueOffset=${n(c, "blueOffset")}, alphaOffset=${n(c, "alphaOffset")}]';
			default: null;
		};
	}

	public static function syncToValues(r:SwfAvm2Record):Void {
		switch (r.geomKind) {
			case SwfAvm2Record.GEOM_POINT:
				r.values.set("type", "Point");
				r.values.set("x", r.gx);
				r.values.set("y", r.gy);
			case SwfAvm2Record.GEOM_RECT:
				r.values.set("type", "Rectangle");
				r.values.set("x", r.gx);
				r.values.set("y", r.gy);
				r.values.set("width", r.gw);
				r.values.set("height", r.gh);
			case SwfAvm2Record.GEOM_MATRIX:
				r.values.set("type", "Matrix");
				r.values.set("a", r.gx);
				r.values.set("b", r.gy);
				r.values.set("c", r.gw);
				r.values.set("d", r.gh);
				r.values.set("tx", r.gtx);
				r.values.set("ty", r.gty);
			default:
		}
	}

	public static function syncFromValues(r:SwfAvm2Record):Void {
		var t = r.values.get("type");
		if (t == "Point") {
			r.geomKind = SwfAvm2Record.GEOM_POINT;
			r.gx = n(r, "x");
			r.gy = n(r, "y");
		} else if (t == "Rectangle") {
			r.geomKind = SwfAvm2Record.GEOM_RECT;
			r.gx = n(r, "x");
			r.gy = n(r, "y");
			r.gw = n(r, "width");
			r.gh = n(r, "height");
		} else if (t == "Matrix") {
			r.geomKind = SwfAvm2Record.GEOM_MATRIX;
			r.gx = n(r, "a");
			r.gy = n(r, "b");
			r.gw = n(r, "c");
			r.gh = n(r, "d");
			r.gtx = n(r, "tx");
			r.gty = n(r, "ty");
		}
	}

	static inline function getPtX(p:Null<SwfAvm2Record>):Float
		return p == null ? 0.0 : (p.geomKind == SwfAvm2Record.GEOM_POINT || p.geomKind == SwfAvm2Record.GEOM_RECT ? p.gx : n(p, "x"));

	static inline function getPtY(p:Null<SwfAvm2Record>):Float
		return p == null ? 0.0 : (p.geomKind == SwfAvm2Record.GEOM_POINT || p.geomKind == SwfAvm2Record.GEOM_RECT ? p.gy : n(p, "y"));

	static inline function ptX(v:Dynamic):Float
		return Std.isOfType(v, SwfAvm2Record) ? getPtX(cast v) : number(field(v, "x"));

	static inline function ptY(v:Dynamic):Float
		return Std.isOfType(v, SwfAvm2Record) ? getPtY(cast v) : number(field(v, "y"));

	static inline function setPt(p:SwfAvm2Record, x:Float, y:Float):Void {
		p.geomKind = SwfAvm2Record.GEOM_POINT;
		p.gx = x;
		p.gy = y;
	}

	static inline function rX(r:Null<SwfAvm2Record>):Float return r == null ? 0.0 : (r.geomKind == SwfAvm2Record.GEOM_RECT ? r.gx : n(r, "x"));
	static inline function rY(r:Null<SwfAvm2Record>):Float return r == null ? 0.0 : (r.geomKind == SwfAvm2Record.GEOM_RECT ? r.gy : n(r, "y"));
	static inline function rW(r:Null<SwfAvm2Record>):Float return r == null ? 0.0 : (r.geomKind == SwfAvm2Record.GEOM_RECT ? r.gw : n(r, "width"));
	static inline function rH(r:Null<SwfAvm2Record>):Float return r == null ? 0.0 : (r.geomKind == SwfAvm2Record.GEOM_RECT ? r.gh : n(r, "height"));

	static inline function setRect(r:SwfAvm2Record, x:Float, y:Float, w:Float, h:Float):Void {
		r.geomKind = SwfAvm2Record.GEOM_RECT;
		r.gx = x;
		r.gy = y;
		r.gw = w;
		r.gh = h;
	}

	static function identity():Affine2D return {a: 1, b: 0, c: 0, d: 1, x: 0, y: 0};

	static function matrixOf(r:SwfAvm2Record):Affine2D {
		if (r.geomKind == SwfAvm2Record.GEOM_MATRIX)
			return {a: r.gx, b: r.gy, c: r.gw, d: r.gh, x: r.gtx, y: r.gty};
		return {a: n(r, "a"), b: n(r, "b"), c: n(r, "c"), d: n(r, "d"), x: n(r, "tx"), y: n(r, "ty")};
	}

	public static function matrix(a:Float, b:Float, c:Float, d:Float, tx:Float, ty:Float):SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.geomKind = SwfAvm2Record.GEOM_MATRIX;
		r.gx = a;
		r.gy = b;
		r.gw = c;
		r.gh = d;
		r.gtx = tx;
		r.gty = ty;
		return r;
	}

	static inline function setMatrix(r:SwfAvm2Record, m:Affine2D):Void {
		r.geomKind = SwfAvm2Record.GEOM_MATRIX;
		r.gx = m.a;
		r.gy = m.b;
		r.gw = m.c;
		r.gh = m.d;
		r.gtx = m.x;
		r.gty = m.y;
	}

	static function multiply(a:Affine2D, b:Affine2D):Affine2D return MatrixOps.multiply(a, b);

	static function invert(m:SwfAvm2Record):Void {
		var mf = matrixOf(m);
		var a = mf.a, b = mf.b, c = mf.c, d = mf.d, x = mf.x, y = mf.y;
		var det = a * d - b * c;
		if (det == 0) {
			/* Match Flash Player flash.geom.Matrix.invert() on singular matrices (no exception thrown). */
			setMatrix(m, {a: 0.0, b: 0.0, c: 0.0, d: 0.0, x: -x, y: -y});
			return;
		}
		setMatrix(m, {a: d / det, b: -b / det, c: -c / det, d: a / det, x: (c * y - d * x) / det, y: (b * x - a * y) / det});
	}

	public static function point(x:Float, y:Float):SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.geomKind = SwfAvm2Record.GEOM_POINT;
		r.gx = x;
		r.gy = y;
		return r;
	}

	public static function rectangle(x:Float, y:Float, w:Float, h:Float):SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.geomKind = SwfAvm2Record.GEOM_RECT;
		r.gx = x;
		r.gy = y;
		r.gw = w;
		r.gh = h;
		return r;
	}

	static function colorTransform(rm:Float, gm:Float, bm:Float, am:Float, ro:Float, go:Float, bo:Float, ao:Float):SwfAvm2Record {
		var r = new SwfAvm2Record();
		r.values.set("type", "ColorTransform");
		r.values.set("redMultiplier", rm);
		r.values.set("greenMultiplier", gm);
		r.values.set("blueMultiplier", bm);
		r.values.set("alphaMultiplier", am);
		r.values.set("redOffset", ro);
		r.values.set("greenOffset", go);
		r.values.set("blueOffset", bo);
		r.values.set("alphaOffset", ao);
		return r;
	}

	static inline function n(r:SwfAvm2Record, key:String):Float return r == null ? 0 : number(r.values.get(key));
	static inline function put(r:SwfAvm2Record, key:String, value:Dynamic):Void r.values.set(key, value);
	static function rec(value:Dynamic):SwfAvm2Record return Std.isOfType(value, SwfAvm2Record) ? cast value : null;
	static inline function arg(args:Array<Dynamic>, index:Int, fallback:Dynamic):Dynamic return args != null && index < args.length ? args[index] : fallback;
	static inline function field(value:Dynamic, key:String):Dynamic return value == null ? null : (Std.isOfType(value, SwfAvm2Record) ? rec(value).values.get(key) : Reflect.getProperty(value, key));

	static inline function number(value:Dynamic):Float {
		if (value == null) return 0.0;
		if (Std.isOfType(value, Float)) return cast value;
		if (Std.isOfType(value, Int)) return ((cast value : Int) : Float);
		var result = Std.parseFloat(Std.string(value));
		return Math.isNaN(result) ? 0.0 : result;
	}

	static inline function contains(r:SwfAvm2Record, x:Float, y:Float):Bool
		return x >= rX(r) && y >= rY(r) && x < rX(r) + rW(r) && y < rY(r) + rH(r);

	static function intersects(a:SwfAvm2Record, b:SwfAvm2Record):Bool
		return rX(a) < rX(b) + rW(b) && rX(a) + rW(a) > rX(b) && rY(a) < rY(b) + rH(b) && rY(a) + rH(a) > rY(b);

	static function overlap(a:SwfAvm2Record, b:SwfAvm2Record):SwfAvm2Record {
		var x = Math.max(rX(a), rX(b)), y = Math.max(rY(a), rY(b));
		var right = Math.min(rX(a) + rW(a), rX(b) + rW(b)), bottom = Math.min(rY(a) + rH(a), rY(b) + rH(b));
		return rectangle(x, y, Math.max(0, right - x), Math.max(0, bottom - y));
	}

	static function union(a:SwfAvm2Record, b:SwfAvm2Record):SwfAvm2Record {
		var x = Math.min(rX(a), rX(b)), y = Math.min(rY(a), rY(b));
		var right = Math.max(rX(a) + rW(a), rX(b) + rW(b)), bottom = Math.max(rY(a) + rH(a), rY(b) + rH(b));
		return rectangle(x, y, right - x, bottom - y);
	}
}
