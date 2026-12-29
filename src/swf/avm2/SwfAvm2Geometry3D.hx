package swf.avm2;

/** Column-major matrices for the flash.geom value types. */
class SwfAvm2Geometry3D {
	static inline function rec(v:Dynamic):SwfAvm2Record return Std.downcast(v, SwfAvm2Record);
	static inline function arg(a:Array<Dynamic>, i:Int, fallback:Dynamic):Dynamic return a != null && i < a.length ? a[i] : fallback;
	static inline function number(v:Dynamic):Float return SwfAvm2Builtins.toNumber(v);
	static inline function n(r:SwfAvm2Record, k:String):Float return r == null ? 0 : number(r.values.get(k));

	public static function matrix3D(runtime:SwfAvm2Runtime, ?initial:Dynamic):SwfAvm2Record {
		var record = new SwfAvm2Record();
		record.values.set("type", "Matrix3D");
		record.tagTypes(["Matrix3D", "flash.geom.Matrix3D"]);
		var data = new SwfAvm2Vector(runtime, "Number", 16);
		for (i in 0...16)
			data.setAt(i, i % 5 == 0 ? 1.0 : 0.0);
		if (Std.isOfType(initial, SwfAvm2Vector)) {
			var source:SwfAvm2Vector = cast initial;
			if (source.elementTypeName == "Number" && source.getLength() == 16) copy3D(source, data);
		}
		record.values.set("rawData", data);
		return record;
	}

	public static function matrix3DMethod(m:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "decompose": a -> SwfAvm2Orientation.decompose(m,a);
			case "recompose": a -> SwfAvm2Orientation.recompose(m,a);
			case "pointAt": a -> SwfAvm2Orientation.pointAt(m,a);
			case "identity": _ -> { setIdentity3D(raw3D(m)); null; };
			case "clone": _ -> {
				var copy = matrix3D(raw3D(m).runtime);
				copy3D(raw3D(m), raw3D(copy));
				copy;
			};
			case "copyFrom": args -> {
				var other = rec(arg(args, 0, null));
				if (other != null && other.values.get("type") == "Matrix3D") copy3D(raw3D(other), raw3D(m));
				null;
			};
			case "copyRawDataFrom": args -> {
				var source = Std.downcast(arg(args, 0, null), SwfAvm2Vector);
				var offset = Std.int(number(arg(args, 1, 0)));
				var transpose = SwfAvm2Builtins.truthy(arg(args, 2, false));
				if (source != null) for (i in 0...16) {
					var src = offset + i;
					var row = i & 3, col = i >>> 2;
					var target = transpose ? row * 4 + col : i;
					if (src >= 0 && src < source.getLength()) raw3D(m).setAt(target, number(source.getAt(src)));
				}
				null;
			};
			case "copyRawDataTo": args -> {
				var dest = Std.downcast(arg(args, 0, null), SwfAvm2Vector);
				var offset = SwfAvm2Builtins.toInt32(arg(args, 1, 0));
				var transpose = SwfAvm2Builtins.truthy(arg(args, 2, false));
				var rt = raw3D(m).runtime;
				if (dest == null) rt.throwAvmError("TypeError", "Expected vector", 2007);
				if (offset < 0 || offset > SwfAvm2Vector.MAX_VECTOR_LEN - 16)
					rt.throwAvmError("RangeError","Invalid vector offset",1125);
				if (dest.getLength() < offset + 16) dest.setLength(offset + 16);
				var raw = raw3D(m);
				var copy = raw == dest ? [for (i in 0...16) dataNumber(raw,i)] : null;
				for (i in 0...16) {
					var target = offset + i;
					var row = i & 3, col = i >>> 2;
					var source = transpose ? row * 4 + col : i;
					dest.setAt(target, copy != null ? copy[source] : dataNumber(raw, source));
				}
				null;
			};
			case "copyToMatrix3D": args -> {
				var dest = rec(arg(args,0,null));
				if (dest == null || dest.values.get("type") != "Matrix3D")
					raw3D(m).runtime.throwAvmError("TypeError","Expected Matrix3D",2007);
				copy3D(raw3D(m), raw3D(dest));
				null;
			};
			case "copyRowFrom", "copyColumnFrom", "copyRowTo", "copyColumnTo": args -> {
				var i = SwfAvm2Builtins.toInt32(args[0]);
				var a = raw3D(m), v = rec(args[1]);
				if (v == null) a.runtime.throwAvmError("TypeError","Expected Vector3D",2007);
				if (i < 0 || i > 3) {
					if (a.runtime != null) a.runtime.throwAvmError("RangeError", "Matrix index must be 0 through 3", 1125);
				} else {
					var row = StringTools.startsWith(name, "copyRow"), read = StringTools.endsWith(name, "To");
					for (j => k in ["x","y","z","w"]) {
						var offset = row ? i + j * 4 : i * 4 + j;
						if (read) v.values.set(k, dataNumber(a, offset));
						else a.setAt(offset, n(v, k));
					}
				}
				null;
			};
			case "transformVectors": args -> {
				var src = Std.downcast(args[0], SwfAvm2Vector), dst = Std.downcast(args[1], SwfAvm2Vector);
				if (src == null || dst == null) raw3D(m).runtime.throwAvmError("TypeError","Expected vectors",2007);
				var count = Std.int(src.getLength() / 3);
				if (dst.getLength() < count * 3) dst.setLength(count * 3);
				for (i in 0...count) {
					var j = i * 3;
					var x = dataNumber(src,j), y = dataNumber(src,j+1), z = dataNumber(src,j+2);
					for (r in 0...3) dst.setAt(j+r, component(raw3D(m), r, x, y, z));
				}
				null;
			};
			case "append", "prepend", "appendTranslation", "prependTranslation", "appendScale", "prependScale",
				"appendRotation", "prependRotation": args -> {
				var a = raw3D(m);
				var b = switch (name) {
					case "append", "prepend": raw3D(rec(args[0]));
					case "appendScale", "prependScale": scale3D(number(args[0]), number(args[1]), number(args[2]));
					case "appendRotation", "prependRotation": rotation(number(args[0]), rec(args[1]), rec(arg(args,2,null)));
					default: translation3D(number(args[0]), number(args[1]), number(args[2]));
				};
				// With column vectors, append applies the new transform last.
				writeRaw3D(a, StringTools.startsWith(name,"append") ? multiply3D(b, a) : multiply3D(a, b));
				null;
			};
			case "interpolateTo": args -> {
				var other = rec(arg(args, 0, null)), t = number(arg(args, 1, 0.0));
				if (other != null && other.values.get("type") == "Matrix3D") for (i in 0...16) {
					var av = dataNumber(raw3D(m), i), bv = dataNumber(raw3D(other), i);
					raw3D(m).setAt(i, av + (bv - av) * t);
				}
				null;
			};
			case "invert": _ -> {
				var a:Array<Array<Float>> = [for (r in 0...4) [for (c in 0...8) c < 4 ? dataNumber(raw3D(m), c * 4 + r) : (c - 4 == r ? 1.0 : 0.0)]];
				var ok = true;
				for (i in 0...4) {
					var pivot = i;
					for (r in i + 1...4) if (Math.abs(a[r][i]) > Math.abs(a[pivot][i])) pivot = r;
					if (Math.abs(a[pivot][i]) < 1e-15) { ok = false; break; }
					if (pivot != i) { var tmp = a[i]; a[i] = a[pivot]; a[pivot] = tmp; }
					var divisor = a[i][i];
					for (c in 0...8) a[i][c] /= divisor;
					for (r in 0...4) if (r != i) {
						var factor = a[r][i];
						for (c in 0...8) a[r][c] -= factor * a[i][c];
					}
				}
				if (ok) {
					var inv:Array<Float> = [for (_ in 0...16) 0.0];
					for (r in 0...4) for (c in 0...4) inv[c * 4 + r] = a[r][c + 4];
					writeRaw3D(raw3D(m), inv);
				}
				ok;
			};
			case "transpose": _ -> {
				var src = raw3D(m), dst:Array<Float> = [for (_ in 0...16) 0.0];
				for (r in 0...4) for (c in 0...4) dst[c * 4 + r] = dataNumber(src, r * 4 + c);
				writeRaw3D(src, dst);
				null;
			};
			case "transformVector", "deltaTransformVector": args -> {
				var v = rec(arg(args, 0, null));
				var x = v == null ? 0.0 : n(v, "x"), y = v == null ? 0.0 : n(v, "y"), z = v == null ? 0.0 : n(v, "z");
				var a = raw3D(m);
				var includePosition = name == "transformVector";
				vector3D(dataNumber(a, 0) * x + dataNumber(a, 4) * y + dataNumber(a, 8) * z + (includePosition ? dataNumber(a, 12) : 0.0),
					dataNumber(a, 1) * x + dataNumber(a, 5) * y + dataNumber(a, 9) * z + (includePosition ? dataNumber(a, 13) : 0.0),
					dataNumber(a, 2) * x + dataNumber(a, 6) * y + dataNumber(a, 10) * z + (includePosition ? dataNumber(a, 14) : 0.0),
					dataNumber(a, 3) * x + dataNumber(a, 7) * y + dataNumber(a, 11) * z + dataNumber(a, 15));
			};
			case "toString": _ -> '[object Matrix3D]';
			default: null;
		};
	}

	public static function raw3D(record:SwfAvm2Record):SwfAvm2Vector return cast record.values.get("rawData");
	public static function dataNumber(data:SwfAvm2Vector, index:Int):Float return data == null || index < 0 || index >= data.getLength() ? 0.0 : number(data.getAt(index));
	static function writeRaw3D(dest:SwfAvm2Vector, values:Array<Float>):Void for (i in 0...16) dest.setAt(i, values[i]);
	static function copy3D(src:SwfAvm2Vector, dest:SwfAvm2Vector):Void for (i in 0...16) dest.setAt(i, dataNumber(src, i));
	static function setIdentity3D(dest:SwfAvm2Vector):Void for (i in 0...16) dest.setAt(i, i % 5 == 0 ? 1.0 : 0.0);
	static function multiply3D(a:SwfAvm2Vector, b:SwfAvm2Vector):Array<Float> {
		var out:Array<Float> = [for (_ in 0...16) 0.0];
		for (col in 0...4) for (row in 0...4) for (k in 0...4)
			out[col * 4 + row] += dataNumber(a, k * 4 + row) * dataNumber(b, col * 4 + k);
		return out;
	}
	static inline function component(a:SwfAvm2Vector, row:Int, x:Float, y:Float, z:Float):Float {
		return dataNumber(a, row)*x + dataNumber(a, row+4)*y + dataNumber(a, row+8)*z + dataNumber(a, row+12);
	}

	public static function project(matrix:SwfAvm2Record, v:SwfAvm2Record):SwfAvm2Record {
		var a = raw3D(matrix), x = n(v,"x"), y = n(v,"y"), z = n(v,"z");
		var w = component(a,3,x,y,z);
		return vector3D(component(a,0,x,y,z)/w, component(a,1,x,y,z)/w, component(a,2,x,y,z)/w, w);
	}

	public static function projectMany(matrix:SwfAvm2Record, vertices:SwfAvm2Vector, projected:SwfAvm2Vector, uvts:SwfAvm2Vector):Void {
		var a = raw3D(matrix), count = Std.int(vertices.getLength() / 3);
		if (projected.getLength() < count * 2) projected.setLength(count * 2);
		if (uvts.getLength() < count * 3) uvts.setLength(count * 3);
		for (i in 0...count) {
			var x = dataNumber(vertices,3*i), y = dataNumber(vertices,3*i+1), z = dataNumber(vertices,3*i+2);
			var t = 1.0/component(a,3,x,y,z);
			projected.setAt(2*i, component(a,0,x,y,z)*t);
			projected.setAt(2*i+1, component(a,1,x,y,z)*t);
			uvts.setAt(3*i+2, t);
		}
	}

	static function rotation(degrees:Float, axis:SwfAvm2Record, pivot:SwfAvm2Record):SwfAvm2Vector {
		var x = n(axis,"x"), y = n(axis,"y"), z = n(axis,"z");
		var len = Math.sqrt(x*x+y*y+z*z);
		var result = new SwfAvm2Vector(null, "Number", 16);
		if (len == 0) { setIdentity3D(result); return result; }
		x /= len; y /= len; z /= len;
		var angle = degrees * Math.PI / 180, c = Math.cos(angle), s = Math.sin(angle), t = 1-c;
		writeRaw3D(result, [c+x*x*t, y*x*t+z*s, z*x*t-y*s, 0.,
			x*y*t-z*s, c+y*y*t, z*y*t+x*s, 0.,
			x*z*t+y*s, y*z*t-x*s, c+z*z*t, 0., 0., 0., 0., 1.]);
		if (pivot != null) {
			var px = n(pivot,"x"), py = n(pivot,"y"), pz = n(pivot,"z");
			for (r => value in [px,py,pz]) result.setAt(12+r, value-component(result,r,px,py,pz));
		}
		return result;
	}

	static function translation3D(x:Float, y:Float, z:Float):SwfAvm2Vector {
		var data = new SwfAvm2Vector(null, "Number", 16);
		setIdentity3D(data); data.setAt(12, x); data.setAt(13, y); data.setAt(14, z);
		return data;
	}
	static function scale3D(x:Float, y:Float, z:Float):SwfAvm2Vector {
		var data = new SwfAvm2Vector(null, "Number", 16);
		setIdentity3D(data); data.setAt(0, x); data.setAt(5, y); data.setAt(10, z);
		return data;
	}
	public static function determinant3D(data:SwfAvm2Vector):Float {
		// Gaussian elimination is stable enough for the API's diagnostic determinant.
		var a:Array<Array<Float>> = [for (r in 0...4) [for (c in 0...4) dataNumber(data, c * 4 + r)]];
		var det = 1.0;
		for (i in 0...4) {
			var pivot = i;
			for (r in i + 1...4) if (Math.abs(a[r][i]) > Math.abs(a[pivot][i])) pivot = r;
			if (a[pivot][i] == 0) return 0.0;
			if (pivot != i) { var tmp = a[i]; a[i] = a[pivot]; a[pivot] = tmp; det = -det; }
			var p = a[i][i]; det *= p;
			for (r in i + 1...4) { var f = a[r][i] / p; for (c in i + 1...4) a[r][c] -= f * a[i][c]; }
		}
		return det;
	}

	public static function vector3D(x:Float, y:Float, z:Float, w:Float):SwfAvm2Record {
		var v = new SwfAvm2Record();
		v.values.set("type", "Vector3D");
		v.tagTypes(["Vector3D", "flash.geom.Vector3D"]);
		v.values.set("x", x); v.values.set("y", y); v.values.set("z", z); v.values.set("w", w);
		return v;
	}

	public static function vector3DMethod(v:SwfAvm2Record, name:String):Array<Dynamic>->Dynamic {
		return switch (name) {
			case "clone": _ -> vector3D(n(v, "x"), n(v, "y"), n(v, "z"), n(v, "w"));
			case "copyFrom": args -> { var o = rec(arg(args, 0, null)); if (o != null) for (k in ["x", "y", "z"]) v.values.set(k, n(o, k)); null; };
			case "setTo": args -> { v.values.set("x", number(arg(args, 0, 0))); v.values.set("y", number(arg(args, 1, 0))); v.values.set("z", number(arg(args, 2, 0))); null; };
			case "add", "subtract": args -> {
				var o = rec(arg(args, 0, null)), s = name == "add" ? 1.0 : -1.0;
				vector3D(n(v, "x") + s*n(o, "x"), n(v, "y") + s*n(o, "y"), n(v, "z") + s*n(o, "z"), n(v, "w"));
			};
			case "incrementBy", "decrementBy": args -> {
				var o = rec(arg(args, 0, null)), s = name == "incrementBy" ? 1.0 : -1.0;
				for (k in ["x", "y", "z"]) v.values.set(k, n(v, k) + s*n(o, k)); null;
			};
			case "scaleBy": args -> { var s = number(arg(args, 0, 1)); for (k in ["x", "y", "z"]) v.values.set(k, n(v, k)*s); null; };
			case "dotProduct": args -> { var o = rec(arg(args, 0, null)); n(v, "x")*n(o, "x") + n(v, "y")*n(o, "y") + n(v, "z")*n(o, "z"); };
			case "crossProduct": args -> {
				var o = rec(arg(args, 0, null));
				vector3D(n(v, "y")*n(o, "z")-n(v, "z")*n(o, "y"), n(v, "z")*n(o, "x")-n(v, "x")*n(o, "z"), n(v, "x")*n(o, "y")-n(v, "y")*n(o, "x"), 1);
			};
			case "negate": _ -> {
				for (k in ["x","y","z"]) v.values.set(k, -n(v,k));
				null;
			};
			case "project": _ -> {
				var w = n(v,"w");
				for (k in ["x","y","z"]) v.values.set(k, n(v,k)/w);
				null;
			};
			case "equals", "nearEquals": args -> {
				var o = rec(args[0]), near = name == "nearEquals";
				var tolerance = near ? number(args[1]) : 0.;
				var allFour = SwfAvm2Builtins.truthy(arg(args,near ? 2 : 1,false));
				var match = o != null;
				for (k in ["x","y","z","w"]) {
					if (k == "w" && !allFour) break;
					var x = n(v,k), y = n(o,k);
					if (!(near ? Math.abs(x-y) < tolerance : x == y)) match = false;
				}
				match;
			};
			case "normalize": _ -> { var len = Math.sqrt(n(v, "x")*n(v, "x") + n(v, "y")*n(v, "y") + n(v, "z")*n(v, "z")); if (len > 0) for (k in ["x", "y", "z"]) v.values.set(k, n(v, k)/len); len; };
			case "toString": _ -> '[Vector3D x=${n(v, "x")} y=${n(v, "y")} z=${n(v, "z")} w=${n(v, "w")}]';
			default: null;
		};
	}
}
