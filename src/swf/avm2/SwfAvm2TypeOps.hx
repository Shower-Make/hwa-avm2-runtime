package swf.avm2;

import swf.avm2.SwfAvm2Runtime.Avm2VmTrap;
import swf.avm2.SwfAvm2Runtime.Avm2ThrownBox;

import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.SwfAvm2PropertyOps.PropertyRef;
import swf.avm2.SwfAvm2UiPeer.SwfAvm2UiContext;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

import format.abc.Data.ABCData;
import format.swf.Data.FontData;
import format.swf.Data.FontInfoData;
import haxe.ds.ObjectMap;
import swf.ISwfFrameScriptQueue;
import swf.ISwfTimelineRuntime;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;
import swf.SwfMovieClipInstance;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAbcModule.AbcClassInfo;
import swf.avm2.SwfAbcModule.AbcScriptDef;
import swf.avm2.SwfAbcModule.Avm2DecodedBody;
import swf.avm2.SwfAbcModule.Avm2Op;
import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Snapshot.Avm2VmSnapshot;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.avm2.jit.SwfJitHost;
import swf.avm2.jit.SwfAbcToHlJit.JitValKind;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
#if hl
import hl.Bytes as HlBytes;
import hl.NativeArray;
import hl.types.ArrayDyn;
import hl.types.ArrayObj;
import swf.avm2.jit.SwfSljitNative;
#end


/** Type coercion, class casts, unboxed record access, Math fast-paths and equality helpers extracted from SwfAvm2Runtime. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2TypeOps {
	public static function tryWriteRecordUnboxed(vm:SwfAvm2Runtime, rec:SwfAvm2Record, propName:String, vIdx:Int):Bool {
		if (rec.canUseShapeFastPath()) {
			if (vm.vTags[vIdx] == SwfAvm2Value.TAG_OBJ) vm.refMutatedSinceGc = true;
			rec.dirtyGen = ++vm.dirtyCounter;
			rec.setShapePropUnboxed(propName, vm.vTags[vIdx], vm.vNums[vIdx], vm.vObjs[vIdx]);
			return true;
		}
		if (rec.geomKind == SwfAvm2Record.GEOM_POINT) {
			if (propName == "x") { rec.gx = vm.numAt(vIdx); return true; }
			if (propName == "y") { rec.gy = vm.numAt(vIdx); return true; }
		} else if (rec.geomKind == SwfAvm2Record.GEOM_RECT) {
			switch (propName) {
				case "x": rec.gx = vm.numAt(vIdx); return true;
				case "y": rec.gy = vm.numAt(vIdx); return true;
				case "width": rec.gw = vm.numAt(vIdx); return true;
				case "height": rec.gh = vm.numAt(vIdx); return true;
				default:
			}
		}
		return false;
	}

	public static function tryGlobalCast(vm:SwfAvm2Runtime, receiver:Dynamic, name:String, dst:Int, keep:Bool):Bool {
		var ref = Std.downcast(receiver, PropertyRef);
		if (ref == null || ref.holder != vm.global || ref.propName != name || vm.global.has(name) ||
			(vm.uiContext != null && vm.uiContext.unitDomains.exists(vm.current.unitIndex)) || vm.module.scriptForExport.exists(name))
			return false;
		if (ref.packages != null) for (pkg in ref.packages)
			if (pkg != "" && vm.module.scriptForExport.exists(pkg+"."+name)) return false;
		var cls = vm.classObjects.get(name);
		return cls != null && cls.classInfo == null && cls.className == name && cls.runtime == vm
			&& vm.tryExecClassCastFromArena(cls, dst+1, dst, keep);
	}

	public static function tryExecClassCastFromArena(vm:SwfAvm2Runtime, cls:SwfAvm2Class, argIdx:Int, dstIdx:Int, pushRes:Bool):Bool {
		var cn = cls.className;
		switch (cn) {
			case "uint":
				var iv = vm.intAt(argIdx);
				if (pushRes) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
					vm.vNums[dstIdx] = iv < 0 ? (iv : Float) + 4294967296.0 : (iv : Float);
					vm.vObjs[dstIdx] = null;
				}
				return true;
			case "Number":
				var fv = vm.numAt(argIdx);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = fv; vm.vObjs[dstIdx] = null; }
				return true;
			case "int":
				var iv = vm.intAt(argIdx);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT; vm.vNums[dstIdx] = (iv : Float); vm.vObjs[dstIdx] = null; }
				return true;
			case "Boolean":
				var bv = vm.boolAt(argIdx);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL; vm.vNums[dstIdx] = bv ? 1.0 : 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case "Array", "RegExp", "Date", "XML", "XMLList":
				return false;
			default:
				if (SwfAvm2Builtins.isErrorClassName(cn) || SwfAvm2Vector.extractElemTypeFromTypeName(cn) != null)
					return false;
				var at = vm.vTags[argIdx];
				if (at == SwfAvm2Value.TAG_NULL || at == SwfAvm2Value.TAG_UNDEFINED) {
					if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
					return true;
				}
				if (at == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argIdx], SwfAvm2Object)) {
					var o:SwfAvm2Object = cast vm.vObjs[argIdx];
					if (cls.classInfo != null && o.classInfo != null && o.classInfo.isSubtypeOfClass(cls.classInfo)) {
						if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = o; }
						return true;
					}
					if (o.className == cn || (cn == "flash.display.Sprite" && o.uiPeer != null && o.uiPeer.kind == SwfAvm2UiPeer.UiPeerKind.PK_CONTAINER)) {
						if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = o; }
						return true;
					}
				}
				var coerced = vm.coerceToTypeName(vm.boxAt(argIdx), cn);
				if (pushRes) vm.writeBoxedAt(dstIdx, coerced);
				return true;
		}
	}

	public static function tryReadRecordUnboxed(vm:SwfAvm2Runtime, rec:SwfAvm2Record, propName:String, dstIdx:Int):Bool {
		if (rec.isEventRecord) {
			switch (propName) {
				case "type":
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = rec.evType; return true;
				case "bubbles":
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL; vm.vNums[dstIdx] = rec.evBubbles ? 1.0 : 0.0; vm.vObjs[dstIdx] = null; return true;
				case "cancelable":
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL; vm.vNums[dstIdx] = rec.evCancelable ? 1.0 : 0.0; vm.vObjs[dstIdx] = null; return true;
				case "eventPhase":
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT; vm.vNums[dstIdx] = (rec.evPhase : Float); vm.vObjs[dstIdx] = null; return true;
				case "target":
					if (rec.evTarget == null) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
					else { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = rec.evTarget; }
					return true;
				case "currentTarget":
					if (rec.evCurrentTarget == null) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
					else { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = rec.evCurrentTarget; }
					return true;
				default:
					if (!rec.hasRawValues() && propName != "stopPropagation" && propName != "stopImmediatePropagation"
						&& propName != "preventDefault" && propName != "isDefaultPrevented" && propName != "clone"
						&& propName != "toString" && propName != "formatToString" && propName != "updateAfterEvent") {
						vm.vTags[dstIdx] = SwfAvm2Value.TAG_UNDEFINED; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; return true;
					}
			}
		}
		if (rec.canUseShapeFastPath()) {
			var sIdx = rec.shape.getSlot(propName);
			if (sIdx >= 0) {
				rec.readShapeSlotToArena(sIdx, vm.vTags, vm.vNums, vm.vObjs, dstIdx);
				return true;
			}
			vm.vTags[dstIdx] = SwfAvm2Value.TAG_UNDEFINED;
			vm.vNums[dstIdx] = 0.0;
			vm.vObjs[dstIdx] = null;
			return true;
		}
		if (rec.geomKind == SwfAvm2Record.GEOM_POINT) {
			if (propName == "x") { vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gx; vm.vObjs[dstIdx] = null; return true; }
			if (propName == "y") { vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gy; vm.vObjs[dstIdx] = null; return true; }
		} else if (rec.geomKind == SwfAvm2Record.GEOM_RECT) {
			switch (propName) {
				case "x", "left": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gx; vm.vObjs[dstIdx] = null; return true;
				case "y", "top": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gy; vm.vObjs[dstIdx] = null; return true;
				case "width": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gw; vm.vObjs[dstIdx] = null; return true;
				case "height": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gh; vm.vObjs[dstIdx] = null; return true;
				case "right": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gx + rec.gw; vm.vObjs[dstIdx] = null; return true;
				case "bottom": vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = rec.gy + rec.gh; vm.vObjs[dstIdx] = null; return true;
				default:
			}
		} else if (rec.geomKind == SwfAvm2Record.GEOM_NONE) {
			if (rec.controllerHost != null) {
				var legacy = rec.controllerHost.controllerPropertyGet(rec, propName);
				if (legacy.handled) {
					vm.writeBoxedAt(dstIdx, legacy.value);
					return true;
				}
			}
			if (rec.values.exists(propName)) {
				vm.writeBoxedAt(dstIdx, rec.values.get(propName));
				return true;
			}
		}
		return false;
	}

	public static function classifyMathCall(name:String):Int {
		return switch (name) {
			case "abs": SwfAvm2Runtime.MCALL_ABS;
			case "min": SwfAvm2Runtime.MCALL_MIN;
			case "max": SwfAvm2Runtime.MCALL_MAX;
			case "floor": SwfAvm2Runtime.MCALL_FLOOR;
			case "ceil": SwfAvm2Runtime.MCALL_CEIL;
			case "round": SwfAvm2Runtime.MCALL_ROUND;
			case "sqrt": SwfAvm2Runtime.MCALL_SQRT;
			case "sin": SwfAvm2Runtime.MCALL_SIN;
			case "cos": SwfAvm2Runtime.MCALL_COS;
			case "tan": SwfAvm2Runtime.MCALL_TAN;
			case "atan2": SwfAvm2Runtime.MCALL_ATAN2;
			case "pow": SwfAvm2Runtime.MCALL_POW;
			case "random": SwfAvm2Runtime.MCALL_RANDOM;
			default: 0;
		};
	}

	public static function tryExecMathCallFromArena(vm:SwfAvm2Runtime, code:Int, argBase:Int, nargs:Int, dstIdx:Int, pushRes:Bool):Bool {
		var out:Float;
		switch (code) {
			case SwfAvm2Runtime.MCALL_RANDOM:
				if (nargs != 0) return false;
				out = vm.nextRandom();
			case SwfAvm2Runtime.MCALL_ABS:
				if (nargs != 1) return false;
				var x = vm.numAt(argBase);
				out = x < 0.0 ? -x : (x == 0.0 ? 0.0 : x);
			case SwfAvm2Runtime.MCALL_FLOOR:
				if (nargs != 1) return false;
				var x = vm.numAt(argBase);
				out = Math.isFinite(x) ? Math.ffloor(x) : x;
			case SwfAvm2Runtime.MCALL_CEIL:
				if (nargs != 1) return false;
				var x = vm.numAt(argBase);
				out = Math.isFinite(x) ? Math.fceil(x) : x;
			case SwfAvm2Runtime.MCALL_ROUND:
				if (nargs != 1) return false;
				var x = vm.numAt(argBase);
				out = (!Math.isFinite(x) || x == 0.0) ? x : Math.ffloor(x + 0.5);
			case SwfAvm2Runtime.MCALL_SQRT:
				if (nargs != 1) return false;
				out = Math.sqrt(vm.numAt(argBase));
			case SwfAvm2Runtime.MCALL_SIN:
				if (nargs != 1) return false;
				out = Math.sin(vm.numAt(argBase));
			case SwfAvm2Runtime.MCALL_COS:
				if (nargs != 1) return false;
				out = Math.cos(vm.numAt(argBase));
			case SwfAvm2Runtime.MCALL_TAN:
				if (nargs != 1) return false;
				out = Math.tan(vm.numAt(argBase));
			case SwfAvm2Runtime.MCALL_MIN:
				if (nargs != 2) return false;
				var x = vm.numAt(argBase);
				var y = vm.numAt(argBase + 1);
				out = (Math.isNaN(x) || Math.isNaN(y)) ? Math.NaN : (x < y ? x : y);
			case SwfAvm2Runtime.MCALL_MAX:
				if (nargs != 2) return false;
				var x = vm.numAt(argBase);
				var y = vm.numAt(argBase + 1);
				out = (Math.isNaN(x) || Math.isNaN(y)) ? Math.NaN : (x > y ? x : y);
			case SwfAvm2Runtime.MCALL_ATAN2:
				if (nargs != 2) return false;
				out = Math.atan2(vm.numAt(argBase), vm.numAt(argBase + 1));
			case SwfAvm2Runtime.MCALL_POW:
				if (nargs != 2) return false;
				out = Math.pow(vm.numAt(argBase), vm.numAt(argBase + 1));
			default:
				return false;
		}
		if (pushRes) {
			vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
			vm.vNums[dstIdx] = out;
			vm.vObjs[dstIdx] = null;
		}
		return true;
	}

	public static function wrapExceptionValue(vm:SwfAvm2Runtime, err:Dynamic):Dynamic {
		if (Std.isOfType(err, Avm2ThrownBox))
			return (cast err : Avm2ThrownBox).value;
		if (Std.isOfType(err, SwfAvm2Record) || Std.isOfType(err, SwfAvm2Object))
			return err;
		return vm.makeError("Error", Std.string(err), 0);
	}

	public static function unwrapThrown(vm:SwfAvm2Runtime, err:Dynamic):String {
		if (!Std.isOfType(err, Avm2ThrownBox))
			return Std.string(err);
		var box:Avm2ThrownBox = cast err;
		var val:Dynamic = box.value;
		var msg:String;
		if (Std.isOfType(val, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast val;
			if (rec.values.exists("__errorClass")) {
				var nm = SwfAvm2Runtime.avmString(rec.values.get("name"));
				var m = SwfAvm2Runtime.avmString(rec.values.get("message"));
				msg = nm == "Error" ? m : (nm + ": " + m);
			} else {
				msg = "[object Object]";
			}
		} else {
			var s = SwfAvm2Runtime.avmString(val);
			msg = box.explicitThrow ? ("throw " + s) : s;
		}
		return box.tracePrefix + msg;
	}

	public static function makeError(vm:SwfAvm2Runtime, errorClass:String, message:String, id:Int):SwfAvm2Record
		return cast SwfAvm2Builtins.construct(errorClass, [message, id]);

	public static function packagesOf(nk:ResolvedNameKind):Null<Array<String>> {
		return switch (nk) {
			case RQName(_, pkg, _): pkg == "" ? null : [pkg];
			case RMulti(_, pkgs), RLate(pkgs): pkgs;
			default: null;
		};
	}

	public static function readSlotAt(vm:SwfAvm2Runtime, obj:Null<SwfAvm2Object>, unit:Int, slot:Int, dst:Int):Void {
		if (obj == null) {
			vm.writeBoxedAt(dst, SwfAvm2Undefined.VALUE);
			return;
		}
		if (obj == vm.global) {
			var name = vm.slotGlobalName(unit, slot);
			if (name != null && vm.global.has(name)) {
				vm.writeBoxedAt(dst, vm.global.get(name));
				return;
			}
		}
		if (slot >= 0 && slot < obj.slotTags.length && obj.slotTags[slot] != SwfAvm2Value.TAG_UNSET) {
			var tag = obj.slotTags[slot];
			vm.vTags[dst] = tag;
			vm.vNums[dst] = obj.slotNums[slot];
			vm.vObjs[dst] = tag == SwfAvm2Value.TAG_OBJ ? obj.slotObjs[slot] : null;
		} else {
			vm.writeBoxedAt(dst, obj.getSlot(slot));
		}
	}

	public static function writeSlotAt(vm:SwfAvm2Runtime, obj:Null<SwfAvm2Object>, unit:Int, slot:Int, src:Int):Void {
		if (obj == null) return;
		var name = obj == vm.global ? vm.slotGlobalName(unit, slot) : null;
		if (name != null)
			vm.global.set(name, vm.boxAt(src));
		else
			obj.setSlotUnboxed(slot, vm.vTags[src], vm.vNums[src], vm.vObjs[src]);
	}

	public static function slotGlobalName(vm:SwfAvm2Runtime, unitIndex:Int, slot:Int):Null<String> {
		if (unitIndex < 0 || unitIndex >= vm.module.units.length || vm.module.units[unitIndex] == null)
			return null;
		return vm.module.units[unitIndex].globalSlots.get(slot);
	}

	public static function runtimeTypeObjectToName(vm:SwfAvm2Runtime, typeObj:Dynamic):String {
		if (typeObj == null || SwfAvm2Undefined.is(typeObj))
			return "*";
		if (Std.isOfType(typeObj, SwfAvm2Class))
			return (cast typeObj : SwfAvm2Class).className;
		if (Std.isOfType(typeObj, SwfAvm2VectorType))
			return (cast typeObj : SwfAvm2VectorType).fullTypeName;
		if (Std.isOfType(typeObj, SwfAvm2Asset))
			return (cast typeObj : SwfAvm2Asset).className;
		return SwfAvm2Runtime.avmString(typeObj);
	}

	public static function toPrimitiveValue(vm:SwfAvm2Runtime, v:Dynamic):Dynamic {
		if (v == null || SwfAvm2Undefined.is(v) || Std.isOfType(v, Bool) || Std.isOfType(v, Int) || Std.isOfType(v, Float) || Std.isOfType(v, String))
			return v;
		if (Std.isOfType(v, SwfAvm2Date))
			return (cast v : SwfAvm2Date).formatIso();
		if (Std.isOfType(v, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast v;
			if (obj.has("valueOf")) {
				var fn = Std.downcast(obj.get("valueOf"), SwfAvm2Function);
				if (fn != null) {
					var pv = fn.call([]);
					if (!Std.isOfType(pv, SwfAvm2Object) && !Std.isOfType(pv, SwfAvm2Record))
						return pv;
				}
			}
			return SwfAvm2Builtins.toString(obj);
		}
		if (Std.isOfType(v, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast v;
			var fn = Std.downcast(rec.values.get("valueOf"), SwfAvm2Function);
			if (fn != null) {
				var pv = fn.call([]);
				if (!Std.isOfType(pv, SwfAvm2Record) && !Std.isOfType(pv, SwfAvm2Object))
					return pv;
			}
			return SwfAvm2Builtins.toString(rec);
		}
		return SwfAvm2Builtins.toString(v);
	}

	public static function addDynamicObjects(vm:SwfAvm2Runtime, lhs:Dynamic, rhs:Dynamic):Dynamic {
		var pl = vm.toPrimitiveValue(lhs);
		var pr = vm.toPrimitiveValue(rhs);
		if (Std.isOfType(pl, String) || Std.isOfType(pr, String))
			return SwfAvm2Runtime.avmString(pl) + SwfAvm2Runtime.avmString(pr);
		return SwfAvm2Runtime.toNumber(pl) + SwfAvm2Runtime.toNumber(pr);
	}

	public static function typeOf(vm:SwfAvm2Runtime, value:Dynamic):String {
		if (SwfAvm2Undefined.is(value))
			return "undefined";
		if (value == null)
			return "object";
		if (Std.isOfType(value, Bool))
			return "boolean";
		if (Std.isOfType(value, Int) || Std.isOfType(value, Float))
			return "number";
		if (Std.isOfType(value, String))
			return "string";
		if (Std.isOfType(value, SwfAvm2Function) || Reflect.isFunction(value))
			return "function";
		return "object";
	}

	public static function coerceToTypeName(vm:SwfAvm2Runtime, value:Dynamic, rawTypeName:String):Dynamic {
		var typeName = StringTools.replace(rawTypeName, "::", ".");
		return switch (typeName) {
			case "*", "": value;
			case "Object": SwfAvm2Undefined.is(value) ? null : value;
			case "int": SwfAvm2Runtime.toInt32(value);
			case "uint": SwfAvm2Runtime.toUInt32(value);
			case "Number": SwfAvm2Runtime.toNumber(value);
			case "Boolean": SwfAvm2Runtime.truthy(value);
			case "String": value == null || SwfAvm2Undefined.is(value) ? null : SwfAvm2Runtime.avmString(value);
			default:
				if (value == null || SwfAvm2Undefined.is(value))
					return null;
				if (vm.matchesTypeName(value, typeName))
					return value;
				var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(typeName);
				if (vecElem == null && !vm.module.classesByName.exists(typeName) && !SwfAvm2Runtime.isNativeClass(typeName) && !(vm.host != null && vm.host.isHostType(typeName)))
					return value;
				throw new Avm2ThrownBox(vm.makeError("TypeError", 'Type Coercion failed: cannot convert $value to $typeName', 1034));
		};
	}

	public static function matchesTypeName(vm:SwfAvm2Runtime, value:Dynamic, rawTypeName:String):Bool {
		if (rawTypeName == "*" || rawTypeName == "")
			return true;
		if (value == null || SwfAvm2Undefined.is(value))
			return false;
		var typeName = StringTools.replace(rawTypeName, "::", ".");
		switch (typeName) {
			case "Object":
				return true;
			case "Boolean":
				return Std.isOfType(value, Bool);
			case "String":
				return Std.isOfType(value, String);
			case "Number":
				return Std.isOfType(value, Int) || Std.isOfType(value, Float);
			case "int":
				if (Std.isOfType(value, Int))
					return true;
				if (Std.isOfType(value, Float)) {
					var f:Float = cast value;
					return Math.isFinite(f) && Math.floor(f) == f && f >= -2147483648.0 && f <= 2147483647.0;
				}
				return false;
			case "uint":
				if (Std.isOfType(value, Int))
					return (cast value : Int) >= 0;
				if (Std.isOfType(value, Float)) {
					var f:Float = cast value;
					return Math.isFinite(f) && Math.floor(f) == f && f >= 0.0 && f <= 4294967295.0;
				}
				return false;
			case "Array":
				return Std.isOfType(value, Array);
			case "Function":
				return Std.isOfType(value, SwfAvm2Function) || Reflect.isFunction(value);
			case "Class":
				return Std.isOfType(value, SwfAvm2Class) || Std.isOfType(value, SwfAvm2Asset) || Std.isOfType(value, SwfAvm2VectorType) || (Std.isOfType(value, SwfAvm2Object) && (cast value : SwfAvm2Object).isStaticContainer) || (Std.isOfType(value, SwfAvm2Record) && (cast value : SwfAvm2Record).instanceOfTypeName != null);
			case "Dictionary", "flash.utils.Dictionary":
				return Std.isOfType(value, SwfAvm2Dictionary);
			case "RegExp":
				return Std.isOfType(value, SwfAvm2RegExp);
			case "Date":
				return Std.isOfType(value, SwfAvm2Date);
			case "ByteArray", "flash.utils.ByteArray", "IDataInput", "flash.utils.IDataInput", "IDataOutput", "flash.utils.IDataOutput":
				return Std.isOfType(value, SwfAvm2ByteArray);
			case "Vector", "__AS3__.vec.Vector":
				return Std.isOfType(value, SwfAvm2Vector);
			case "XML":
				return Std.isOfType(value, SwfAvm2Xml);
			case "XMLList":
				return Std.isOfType(value, SwfAvm2XmlList);
			default:
		}
		var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(typeName);
		if (vecElem != null)
			return Std.isOfType(value, SwfAvm2Vector) && (cast value : SwfAvm2Vector).matchesVectorType(vecElem);

		if (Std.isOfType(value, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast value;
			if (obj.className == typeName || SwfAbcModule.AbcClassInfo.isNativeFlashBaseSubtype(obj.className, typeName))
				return true;
			if (obj.classInfo != null && obj.classInfo.isSubtypeOf(typeName))
				return true;
			if ((typeName == "flash.text.Font" || typeName == "Font") && obj.isFontType())
				return true;
			if (obj.uiPeer != null) {
				var pk = obj.uiPeer.kind;
				if (pk == SwfAvm2UiPeer.UiPeerKind.PK_BITMAP_DATA
					&& (typeName == "flash.display.BitmapData" || typeName == "BitmapData"
						|| typeName == "flash.display.IBitmapDrawable" || typeName == "IBitmapDrawable"))
					return true;
				if (pk == SwfAvm2UiPeer.UiPeerKind.PK_BITMAP
					&& (typeName == "flash.display.Bitmap" || typeName == "Bitmap"
						|| typeName == "flash.display.DisplayObject" || typeName == "DisplayObject"
						|| typeName == "flash.display.IBitmapDrawable" || typeName == "IBitmapDrawable"
						|| typeName == "flash.events.EventDispatcher" || typeName == "EventDispatcher"
						|| typeName == "flash.events.IEventDispatcher" || typeName == "IEventDispatcher"))
					return true;
			}
			if (obj.isMovieClipType() && (typeName == "flash.display.MovieClip" || typeName == "MovieClip"))
				return true;
			if ((obj.clip != null || (obj.uiPeer != null && obj.uiPeer.kind == SwfAvm2UiPeer.UiPeerKind.PK_CONTAINER))
				&& (typeName == "flash.display.Sprite" || typeName == "Sprite"
					|| typeName == "flash.display.DisplayObjectContainer" || typeName == "DisplayObjectContainer"
					|| typeName == "flash.display.InteractiveObject" || typeName == "InteractiveObject"
					|| typeName == "flash.display.DisplayObject" || typeName == "DisplayObject"
					|| typeName == "flash.display.IBitmapDrawable" || typeName == "IBitmapDrawable"
					|| typeName == "flash.events.EventDispatcher" || typeName == "EventDispatcher"
					|| typeName == "flash.events.IEventDispatcher" || typeName == "IEventDispatcher"))
				return true;
			return false;
		}
		if (Std.isOfType(value, SwfAvm2DisplayRef)) {
			return typeName == "flash.display.DisplayObject" || typeName == "DisplayObject"
				|| typeName == "flash.display.InteractiveObject" || typeName == "InteractiveObject"
				|| typeName == "flash.events.EventDispatcher" || typeName == "EventDispatcher"
				|| typeName == "flash.events.IEventDispatcher" || typeName == "IEventDispatcher";
		}
		if (vm.host != null && vm.host.matchesHostType(value, typeName))
			return true;
		if (Std.isOfType(value, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast value;
			if (rec.geomKind != SwfAvm2Record.GEOM_NONE) {
				var gName = rec.geomKind == SwfAvm2Record.GEOM_POINT ? "Point" : (rec.geomKind == SwfAvm2Record.GEOM_RECT ? "Rectangle" : "Matrix");
				return typeName == gName || typeName == 'flash.geom.$gName';
			}
			if (rec.matchesTaggedType(typeName))
				return true;
			var errCls:Null<String> = rec.values.get("__errorClass");
			if (errCls != null) {
				var shortTarget = SwfAvm2Builtins.shortErrorClassName(typeName);
				return errCls == shortTarget || shortTarget == "Error" || (errCls == "EOFError" && shortTarget == "IOError");
			}
			var recType:Null<String> = rec.values.get("type");
			if (recType != null)
				return typeName == recType || typeName == 'flash.geom.$recType' || StringTools.endsWith(typeName.toLowerCase(), '${recType.toLowerCase()}filter');
		}
		return false;
	}

	public static function isInstanceOf(vm:SwfAvm2Runtime, value:Dynamic, constructor:Dynamic):Bool {
		if (constructor == null || SwfAvm2Undefined.is(constructor))
			return false;
		if (Std.isOfType(constructor, SwfAvm2Class))
			return vm.matchesTypeName(value, (cast constructor : SwfAvm2Class).className);
		if (Std.isOfType(constructor, SwfAvm2VectorType))
			return Std.isOfType(value, SwfAvm2Vector) && (cast value : SwfAvm2Vector).matchesVectorType((cast constructor : SwfAvm2VectorType).elementTypeName);
		if (Std.isOfType(constructor, SwfAvm2Asset))
			return vm.matchesTypeName(value, (cast constructor : SwfAvm2Asset).className);
		if (Std.isOfType(constructor, SwfAvm2Record)) {
			var instType = (cast constructor : SwfAvm2Record).instanceOfTypeName;
			if (instType != null)
				return vm.matchesTypeName(value, instType);
		}
		return false;
	}

	public static function strictEquals(a:Dynamic, b:Dynamic):Bool {
		if (SwfAvm2Undefined.is(a) || SwfAvm2Undefined.is(b))
			return SwfAvm2Undefined.is(a) && SwfAvm2Undefined.is(b);
		if (a == null || b == null)
			return a == null && b == null;
		if ((Std.isOfType(a, Int) || Std.isOfType(a, Float)) && (Std.isOfType(b, Int) || Std.isOfType(b, Float)))
			return SwfAvm2Runtime.toNumber(a) == SwfAvm2Runtime.toNumber(b);
		if (Std.isOfType(a, Bool) && Std.isOfType(b, Bool))
			return (cast a : Bool) == (cast b : Bool);
		if (Std.isOfType(a, String) && Std.isOfType(b, String))
			return (cast a : String) == (cast b : String);
		if (Std.isOfType(a, SwfAvm2Function) && Std.isOfType(b, SwfAvm2Function))
			return (cast a : SwfAvm2Function).equals(cast b);
		if (Std.isOfType(a, SwfAvm2VectorType) && Std.isOfType(b, SwfAvm2VectorType))
			return (cast a : SwfAvm2VectorType).elementTypeName == (cast b : SwfAvm2VectorType).elementTypeName;
		if (SwfAvm2Runtime.typeOfValue(a) != SwfAvm2Runtime.typeOfValue(b))
			return false;
		return Reflect.compareMethods(a, b) || a == b;
	}

	public static function looseEquals(a:Dynamic, b:Dynamic):Bool {
		var aNullish = (a == null || SwfAvm2Undefined.is(a));
		var bNullish = (b == null || SwfAvm2Undefined.is(b));
		if (aNullish || bNullish)
			return aNullish && bNullish;
		if (SwfAvm2Runtime.strictEquals(a, b))
			return true;
		if (Std.isOfType(a, Bool)
			|| Std.isOfType(b, Bool)
			|| (Std.isOfType(a, String) && (Std.isOfType(b, Int) || Std.isOfType(b, Float)))
			|| (Std.isOfType(a, String) && (Std.isOfType(a, Int) || Std.isOfType(a, Float))))
			return SwfAvm2Runtime.toNumber(a) == SwfAvm2Runtime.toNumber(b);
		if (Std.isOfType(b, String) && (Std.isOfType(a, Int) || Std.isOfType(a, Float)))
			return SwfAvm2Runtime.toNumber(a) == SwfAvm2Runtime.toNumber(b);
		return false;
	}

	public static function typeOfValue(value:Dynamic):String {
		if (SwfAvm2Undefined.is(value))
			return "undefined";
		if (Std.isOfType(value, Bool))
			return "boolean";
		if (Std.isOfType(value, String))
			return "string";
		if (Std.isOfType(value, Int) || Std.isOfType(value, Float))
			return "number";
		return "object";
	}
}
