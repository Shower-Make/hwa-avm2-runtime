package swf.avm2;

import swf.avm2.SwfAvm2Record;
import tools.geom.Bounds;

/** A named shape, or display geometry supplied by a non-SWF fighter. */
class SwfAvm2DisplayRef extends SwfAvm2Record {
	public final bounds:Void->Null<Bounds>;
	public var ownerObjId:Int = 0;
	public var shapeName:Null<String> = null;

	public function new(runtime:SwfAvm2Runtime, bounds:Void->Null<Bounds>) {
		super();
		this.bounds = bounds;
		values.set("hitTestObject", new SwfAvm2Function(runtime, null, null, args -> intersects(bounds(), args[0])));
	}

	public static function intersects(a:Null<Bounds>, other:Dynamic):Bool {
		if (a == null || other == null) return false;
		var reference = Std.downcast(other, SwfAvm2DisplayRef);
		var b:Null<Bounds> = null;
		if (reference != null) {
			b = reference.bounds();
		} else {
			var object = Std.downcast(other, SwfAvm2Object);
			if (object != null && object.clip != null) {
				b = object.clip.sceneBounds();
			} else if (Std.isOfType(other, SwfAvm2Record)) {
				var rec:SwfAvm2Record = cast other;
				var fn:Dynamic = rec.values.get("__bounds");
				if (Reflect.isFunction(fn))
					b = Std.downcast(fn(), Bounds);
			}
		}
		return b != null && a.intersects(b);
	}
}
