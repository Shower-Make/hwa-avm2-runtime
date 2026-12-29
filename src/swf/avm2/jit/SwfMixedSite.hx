package swf.avm2.jit;

#if hl
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAvm2DisplayOps;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Shape;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2ArenaOps;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Value as V;

/**
 * Monomorphic / 2-way shape mixed-code site. Only store integer UIDs, slot IDs,
 * and property classification codes — NEVER a receiver, bound method, HlBytes handle, or VM.
 * Class UIDs outlive recycled vtable IDs across multi-VM shared plans.
 */
class SwfMixedSite {
	public final name:String;
	public final clipReadCode:Int;
	public final clipWriteCode:Int;
	public final clipCallCode:Int;
	public final isClipSpecialWrite:Bool;
	public final mayBeNativeMethod:Bool;

	var shapeId1 = -2;
	var shapeSlot1 = -1;
	var shapeId2 = -2;
	var shapeSlot2 = -1;

	var readUid = -1;
	var readStat = false;
	public var readSlotId(default, null) = -1;
	public var hasFixedRead(default, null) = false;
	public var hasAnyFixed(default, null) = false;

	var writeUid = -1;
	var writeStat = false;
	public var writeSlotId(default, null) = -1;
	public var hasFixedWrite(default, null) = false;

	var callUid = -1;
	var callStat = false;
	public var unit(default, null) = -1;
	public var method(default, null) = -1;
	public var picJid = -2;

	public function new(name:String) {
		this.name = name;
		clipReadCode = SwfAvm2DisplayOps.classifyClipReadProp(name);
		clipWriteCode = SwfAvm2DisplayOps.classifyClipWriteProp(name);
		clipCallCode = SwfAvm2DisplayOps.classifyClipNativeCall(name);
		isClipSpecialWrite = clipWriteCode != 0 || name == "blendMode" || name == "filters";
		mayBeNativeMethod = switch (name) {
			case "hasGlyphs", "getDefinitionByName", "hasOwnProperty", "propertyIsEnumerable",
				"setPropertyIsEnumerable", "isPrototypeOf", "addEventListener", "removeEventListener",
				"dispatchEvent", "hasEventListener", "willTrigger", "getChildByName", "hitTestObject",
				"play", "stop", "nextScene", "prevScene", "nextFrame", "prevFrame",
				"gotoAndPlay", "gotoAndStop", "addFrameScript", "constructsuper":
				true;
			default:
				false;
		};
	}

	public inline function field(shape:SwfAvm2Shape):Int {
		var sid = shape.shapeId;
		if (sid == shapeId1)
			return shapeSlot1;
		if (sid == shapeId2)
			return shapeSlot2;
		var s = shape.getSlot(name);
		shapeId2 = shapeId1;
		shapeSlot2 = shapeSlot1;
		shapeId1 = sid;
		shapeSlot1 = s;
		return s;
	}

	public inline function checkAnyFixed(cls:AbcClassInfo, isStat:Bool):Bool {
		syncRead(cls, isStat);
		return hasAnyFixed;
	}

	public inline function syncRead(cls:AbcClassInfo, isStat:Bool):Void {
		if (readUid != cls.classUid || readStat != isStat) {
			readStat = isStat;
			var st = (isStat ? cls.staticSlotsByName : cls.slotsByName).get(name);
			var hasGet = (isStat ? cls.staticGetters : cls.getters).exists(name);
			var hasSet = (isStat ? cls.staticSetters : cls.setters).exists(name);
			var hasMet = (isStat ? cls.staticMethods : cls.methods).exists(name);
			readSlotId = st != null ? st.slotId : -1;
			hasFixedRead = st != null || hasGet;
			hasAnyFixed = hasFixedRead || hasSet || hasMet;
			readUid = cls.classUid;
		}
	}

	public inline function syncWrite(cls:AbcClassInfo, isStat:Bool):Void {
		if (writeUid != cls.classUid || writeStat != isStat) {
			writeStat = isStat;
			var st = (isStat ? cls.staticSlotsByName : cls.slotsByName).get(name);
			var hasSet = (isStat ? cls.staticSetters : cls.setters).exists(name);
			writeSlotId = (st == null || st.isConst || hasSet) ? -1 : st.slotId;
			hasFixedWrite = st != null || hasSet;
			writeUid = cls.classUid;
		}
	}

	public inline function member(obj:SwfAvm2Object, writing:Bool):Int {
		var cls = obj.classInfo;
		var isStat = obj.isStaticContainer;
		if (writing) {
			syncWrite(cls, isStat);
			return writeSlotId;
		}
		syncRead(cls, isStat);
		return readSlotId;
	}

	/** The caller must still check accessors, dynamic overrides and liveness on every invocation. */
	public function resolve(obj:SwfAvm2Object):Bool {
		var cls = obj.classInfo;
		var isStat = obj.isStaticContainer;
		if (callUid != cls.classUid || callStat != isStat) {
			callUid = -1;
			callStat = isStat;
			picJid = -2;
			var trait = (isStat ? cls.staticMethods : cls.methods).get(name);
			if (trait == null || (isStat ? cls.staticGetters : cls.getters).exists(name)
				|| (isStat ? cls.staticSlotsByName : cls.slotsByName).exists(name)) return false;
			unit = trait.unitIndex;
			method = trait.methodIndex;
			callUid = cls.classUid;
		}
		return true;
	}
}

/** Reuse the immutable layout of recurring object literals, never their values. */
@:access(swf.avm2.SwfAvm2Runtime)
class MixedLiteral {
	final count:Int;
	var layout:SwfAvm2Shape;

	public function new(n:Int) this.count = n;

	public function create(v:SwfAvm2Runtime, sp:Int) {
		var first = sp - (count << 1);
		var shape = layout;
		if (shape != null) {
			var pNames = shape.propNames;
			for (i in 0...count) {
				var k = first + (i << 1);
				var ko:Dynamic = v.vObjs[k];
				var pn:String = pNames[i];
				if (v.vTags[k] != V.TAG_OBJ || (ko != (pn : Dynamic) && (!Std.isOfType(ko, String) || (cast ko : String) != pn))) {
					shape = null;
					break;
				}
			}
		}
		if (shape == null) {
			// Non-string and duplicate keys need the regular AS3 conversion path.
			SwfAvm2ArenaOps.newObject(v, sp, count);
			var obj:SwfAvm2Record = v.vObjs[first];
			layout = obj.shape.propCount == count ? obj.shape : null;
			return;
		}
		var obj = new SwfAvm2Record();
		obj.shape = shape;
		obj.ensureShapeCapacity(count);
		for (i in 0...count) {
			var src = first + (i << 1) + 1;
			var tg = v.vTags[src];
			if (tg == V.TAG_OBJ) v.refMutatedSinceGc = true;
			obj.setShapeSlotUnboxed(i, tg, v.vNums[src], v.vObjs[src]);
		}
		v.vTags[first] = V.TAG_OBJ;
		v.vNums[first] = 0.;
		v.vObjs[first] = obj;
	}
}
#end
