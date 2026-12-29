package swf.avm2;

/**
 * V8-style Hidden Class (`Shape` / Transition Tree) for dynamic AVM2 objects (`MovieClip`, dynamic classes, `{}`).
 *
 * Original Adobe Tamarin stores all dynamic properties in a string hash table (`InlineHashtable`).
 * By assigning a dense monotonic `shapeId` and 0-based unboxed slot index to each property-addition path,
 * dynamic property reads and writes in 100%-dynamic BVN character SWFs hit `O(1)` integer `shapeId`
 * Inline Caches (`IC_DYN_SHAPE`) and store `Int`/`Number`/`Boolean` values unboxed with zero GC churn.
 */
class SwfAvm2Shape {
	static var nextShapeId:Int = 1;

	/** Shared empty root shape (`shapeId == 0`) for freshly allocated objects. */
	public static final ROOT:SwfAvm2Shape = new SwfAvm2Shape(0, []);

	/** Sentinel dictionary-mode shape (`shapeId == -1`) entered only after `delete obj.prop` or >128 dynamic keys. */
	public static final DICT_MODE:SwfAvm2Shape = new SwfAvm2Shape(-1, []);

	public static inline var MAX_SHAPE_SLOTS:Int = 128;

	public final shapeId:Int;
	public final propCount:Int;
	public final propNames:Array<String>;
	final propSlots:Map<String, Int> = new Map();
	final transitions:Map<String, SwfAvm2Shape> = new Map();

	function new(shapeId:Int, names:Array<String>) {
		this.shapeId = shapeId;
		this.propNames = names;
		this.propCount = names.length;
		for (i in 0...names.length)
			propSlots.set(names[i], i);
	}

	public inline function isDictMode():Bool {
		return shapeId < 0;
	}

	public inline function has(name:String):Bool {
		return propCount > 0 && propSlots.exists(name);
	}

	public inline function getSlot(name:String):Int {
		if (propCount == 0)
			return -1;
		var idx = propSlots.get(name);
		return idx != null ? idx : -1;
	}

	public function transition(name:String):SwfAvm2Shape {
		if (shapeId < 0 || propCount >= MAX_SHAPE_SLOTS)
			return DICT_MODE;
		var next = transitions.get(name);
		if (next != null)
			return next;
		var nextNames = propNames.copy();
		nextNames.push(name);
		next = new SwfAvm2Shape(nextShapeId++, nextNames);
		transitions.set(name, next);
		return next;
	}
}
