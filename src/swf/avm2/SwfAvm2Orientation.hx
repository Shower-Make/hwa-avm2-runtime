package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2Geometry3D as G;

/** Column-major affine transforms. Quaternions use (x,y,z,w), angles are radians. */
class SwfAvm2Orientation {
	static inline function length(x:Float,y:Float,z:Float):Float return Math.sqrt(x*x + y*y + z*z);
	static inline function part(v:SwfAvm2Record,k:String):Float return AS.toNumber(v.values.get(k));
	static function style(rt:SwfAvm2Runtime,a:Array<Dynamic>,i:Int):String {
		var key = a.length <= i || a[i] == null ? "eulerAngles" : AS.toString(a[i]);
		if (!["eulerAngles","axisAngle","quaternion"].contains(key))
			rt.throwAvmError("ArgumentError","Invalid orientation style",2008);
		return key;
	}

	public static function decompose(m:SwfAvm2Record, a:Array<Dynamic>):SwfAvm2Vector {
		var raw = G.raw3D(m), kind = style(raw.runtime,a,0);
		var v = [for (i in 0...16) G.dataNumber(raw,i)];
		var scales = [for (i in 0...3) length(v[4*i],v[4*i+1],v[4*i+2])];
		if (G.determinant3D(raw) < 0) scales[2] *= -1;
		for (i in 0...3) for (j in 0...3)
			v[4*i+j] = scales[i] != 0 ? v[4*i+j]/scales[i] : (i == j ? 1.0 : 0.0);
		var rot:SwfAvm2Record;
		if (kind == "eulerAngles") {
			var y = Math.asin(Math.min(1,Math.max(-1,-v[2])));
			var pole = Math.abs(v[2]) >= 1-1e-12;
			rot = G.vector3D(pole ? Math.atan2(-v[9],v[5]) : Math.atan2(v[6],v[10]), y,
				pole ? 0. : Math.atan2(v[1],v[0]),0);
		} else {
			// Pick the largest component to avoid division by a small w near a half turn.
			var q = [0.,0.,0.,0.];
			var trace = v[0]+v[5]+v[10];
			if (trace > 0) {
				var s = 2*Math.sqrt(trace+1);
				q = [(v[6]-v[9])/s,(v[8]-v[2])/s,(v[1]-v[4])/s,s/4];
			} else {
				var i = v[0] >= v[5] ? 0 : 1;
				if (v[10] > v[5*i]) i = 2;
				var j = (i+1)%3, k = (i+2)%3;
				var s = 2*Math.sqrt(1+v[5*i]-v[5*j]-v[5*k]);
				q[i] = s/4;
				q[j] = (v[4*i+j]+v[4*j+i])/s;
				q[k] = (v[4*i+k]+v[4*k+i])/s;
				q[3] = (v[4*j+k]-v[4*k+j])/s;
			}
			if (q[3] < 0) for (i in 0...4) q[i] *= -1;
			var len = length(q[0],q[1],q[2]);
			rot = kind == "quaternion" ? G.vector3D(q[0],q[1],q[2],q[3])
				: len < 1e-12 ? G.vector3D(0,0,0,0) : G.vector3D(q[0]/len,q[1]/len,q[2]/len,2*Math.atan2(len,q[3]));
		}
		var out = new SwfAvm2Vector(raw.runtime,"flash.geom.Vector3D",3);
		out.setAt(0,G.vector3D(v[12],v[13],v[14],0));
		out.setAt(1,rot);
		out.setAt(2,G.vector3D(scales[0],scales[1],scales[2],0));
		return out;
	}

	public static function recompose(m:SwfAvm2Record, a:Array<Dynamic>):Bool {
		var raw = G.raw3D(m), kind = style(raw.runtime,a,1);
		var parts = Std.downcast(a[0],SwfAvm2Vector);
		if (parts == null || parts.getLength() < 3) return false;
		var p = Std.downcast(parts.getAt(0),SwfAvm2Record), r = Std.downcast(parts.getAt(1),SwfAvm2Record);
		var scale = Std.downcast(parts.getAt(2),SwfAvm2Record);
		if (p == null || r == null || scale == null) return false;
		var scales = [for (key in ["x","y","z"]) part(scale,key)];
		if (scales.contains(0.0)) return false;
		var x = part(r,"x"), y = part(r,"y"), z = part(r,"z"), w = part(r,"w");
		if (kind == "eulerAngles") {
			var sx = Math.sin(x/2), sy = Math.sin(y/2), sz = Math.sin(z/2);
			var cx = Math.cos(x/2), cy = Math.cos(y/2), cz = Math.cos(z/2);
			x = sx*cy*cz - cx*sy*sz;
			y = cx*sy*cz + sx*cy*sz;
			z = cx*cy*sz - sx*sy*cz;
			w = cx*cy*cz + sx*sy*sz;
		} else if (kind == "axisAngle") {
			var len = length(x,y,z), t = len == 0 ? 0 : Math.sin(w/2)/len;
			x *= t; y *= t; z *= t; w = Math.cos(w/2);
		}
		var norm = x*x+y*y+z*z+w*w;
		if (norm == 0 || !Math.isFinite(norm)) return false;
		var s = 2/norm;
		var basis = [1-s*(y*y+z*z), s*(x*y+z*w), s*(x*z-y*w),
			s*(x*y-z*w), 1-s*(x*x+z*z), s*(y*z+x*w),
			s*(x*z+y*w), s*(y*z-x*w), 1-s*(x*x+y*y)];
		for (i in 0...3) {
			for (j in 0...3) raw.setAt(i*4+j,basis[i*3+j]*scales[i]);
			raw.setAt(i*4+3,0.);
			raw.setAt(12+i,part(p,["x","y","z"][i]));
		}
		raw.setAt(15,1.);
		return true;
	}

	static function unit(v:Array<Float>):Array<Float> {
		var s = length(v[0],v[1],v[2]);
		return s < 1e-12 ? null : [for (x in v) x/s];
	}
	static function cross(a:Array<Float>,b:Array<Float>):Array<Float>
		return [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];

	public static function pointAt(m:SwfAvm2Record,a:Array<Dynamic>):Dynamic {
		var raw = G.raw3D(m);
		function xyz(i:Int, fallback:Array<Float>):Array<Float> {
			var v = i < a.length ? Std.downcast(a[i],SwfAvm2Record) : null;
			return v == null ? fallback : [for (key in ["x","y","z"]) part(v,key)];
		}
		var p = xyz(0,null), target = xyz(1,[0.,0.,-1.]), up = xyz(2,[0.,-1.,0.]);
		if (p == null) raw.runtime.throwAvmError("TypeError","Expected position",2007);
		var front = unit([for (i in 0...3) target[i]-p[i]]);
		if (front == null) front = [0.,0.,-1.];
		var right = unit(cross(up,front));
		if (right == null) right = unit(cross(Math.abs(front[0]) < 0.9 ? [1.,0.,0.] : [0.,1.,0.],front));
		for (i => axis in [right,cross(front,right),front,p]) {
			for (j in 0...3) raw.setAt(4*i+j,axis[j]);
			raw.setAt(4*i+3,i == 3 ? 1.0 : 0.0);
		}
		return null;
	}

	@:avm2Static("flash.geom.Utils3D.pointTowards")
	public static function towards(rt:SwfAvm2Runtime,a:Array<Dynamic>):Dynamic {
		var target = G.matrix3D(rt);
		pointAt(target,a.slice(2));
		return SwfAvm2Geometry.matrix3DInterpolate(rt,[a[1],target,a[0]]);
	}

	@:avm2Factory("flash.geom.PerspectiveProjection")
	public static function projection(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["PerspectiveProjection","flash.geom.PerspectiveProjection"]);
		var half = rt.uiContext == null ? 250. : rt.uiContext.stageWidth/2;
		r.values.set("projectionCenter",SwfAvm2Geometry.point(half,rt.uiContext == null ? 250. : rt.uiContext.stageHeight/2));
		r.values.set("fieldOfView",55.);
		r.values.set("focalLength",half/Math.tan(55*Math.PI/360));
		r.write = (name,value) -> {
			if (name != "fieldOfView" && name != "focalLength") return false;
			var n = AS.toNumber(value);
			if (!(n > 0) || !Math.isFinite(n) || (name == "fieldOfView" && n >= 180))
				rt.throwAvmError("RangeError","Invalid projection",2186);
			r.values.set(name,n);
			if (name == "fieldOfView") r.values.set("focalLength",half/Math.tan(n*Math.PI/360));
			else r.values.set("fieldOfView",Math.atan(half/n)*360/Math.PI);
			return true;
		};
		return r;
	}

	@:avm2Method("flash.geom.PerspectiveProjection.toMatrix3D")
	public static function toMatrix(rt:SwfAvm2Runtime,r:SwfAvm2Record):SwfAvm2Function {
		return new SwfAvm2Function(rt,null,null,_ -> {
			var m = G.matrix3D(rt), v = G.raw3D(m);
			v.setAt(0,r.values.get("focalLength"));
			v.setAt(5,v.getAt(0));
			v.setAt(11,1.);
			v.setAt(15,0.);
			return m;
		});
	}
}
