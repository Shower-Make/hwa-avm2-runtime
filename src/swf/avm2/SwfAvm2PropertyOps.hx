package swf.avm2;

import swf.avm2.SwfAbcModule.ResolvedNameKind;
import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

/** Shared lexical lookup, class resolution and boxed property operations. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2PropertyOps {
	public static function enumerableCount(target:Dynamic):Int {
		if (target == null || SwfAvm2Undefined.is(target))
			return 0;
		if (Std.isOfType(target, Array))
			return (cast target : Array<Dynamic>).length;
		if (Std.isOfType(target, SwfAvm2Vector))
			return (cast target : SwfAvm2Vector).getLength();
		if (Std.isOfType(target, SwfAvm2Dictionary))
			return (cast target : SwfAvm2Dictionary).size();
		if (Std.isOfType(target, SwfAvm2ByteArray))
			return (cast target : SwfAvm2ByteArray).byteLength;
		if (Std.isOfType(target, SwfAvm2XmlList))
			return (cast target : SwfAvm2XmlList).items.length;
		if (Std.isOfType(target, SwfAvm2Xml))
			return 1;
		var keys = enumerableKeys(target);
		return keys == null ? 0 : keys.length;
	}

	public static function enumerableKeys(target:Dynamic):Null<Array<String>> {
		if (target == null || SwfAvm2Undefined.is(target))
			return null;
		if (Std.isOfType(target, Array)) {
			var arr:Array<Dynamic> = cast target;
			return [for (i in 0...arr.length) Std.string(i)];
		}
		if (Std.isOfType(target, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast target;
			var keys = obj.dynPropKeys();
			keys.sort(Reflect.compare);
			return keys;
		}
		if (Std.isOfType(target, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast target;
			var keys = rec.canUseShapeFastPath() ? rec.shape.propNames.copy() : [for (k in rec.values.keys()) k];
			keys.sort(Reflect.compare);
			return keys;
		}
		return null;
	}

	public static function deleteProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String):Bool {
		if (Std.isOfType(target, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast target;
			obj.dirtyGen = vm.bumpDirtyGen();
			return obj.removeDynProp(property);
		}
		if (Std.isOfType(target, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast target;
			rec.dirtyGen = vm.bumpDirtyGen();
			return rec.values.remove(property);
		}
		if (Std.isOfType(target, SwfAvm2Dictionary)) {
			var dict:SwfAvm2Dictionary = cast target;
			dict.dirtyGen = vm.bumpDirtyGen();
			return dict.remove(property);
		}
		if (Std.isOfType(target, SwfAvm2Vector))
			return false;
		if (Std.isOfType(target, Array)) {
			var arr:Array<Dynamic> = cast target;
			var idx = Std.parseInt(property);
			if (idx != null && idx >= 0 && idx < arr.length) {
				SwfAvm2Array.ensureBoxed(arr);
				arr[idx] = SwfAvm2Undefined.VALUE;
				return true;
			}
		}
		return false;
	}

	public static function hasProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String):Bool {
		if (target == null || SwfAvm2Undefined.is(target))
			return false;
		if (Std.isOfType(target, SwfAvm2Object))
			return (cast target : SwfAvm2Object).has(property);
		if (Std.isOfType(target, SwfAvm2Dictionary))
			return (cast target : SwfAvm2Dictionary).exists(property);
		if (Std.isOfType(target, SwfAvm2Vector))
			return (cast target : SwfAvm2Vector).hasProperty(property);
		if (Std.isOfType(target, SwfAvm2ByteArray)) {
			var ba:SwfAvm2ByteArray = cast target;
			return !SwfAvm2Undefined.is(ba.getProperty(vm, property));
		}
		if (Std.isOfType(target, SwfAvm2Class))
			return (cast target : SwfAvm2Class).has(property);
		if (Std.isOfType(target, SwfAvm2Record)) {
			var record:SwfAvm2Record = cast target;
			if (record.canUseShapeFastPath() ? record.shape.has(property) : record.values.exists(property))
				return true;
			var pv = getProperty(vm, record, property);
			return pv != null && !SwfAvm2Undefined.is(pv);
		}
		if (Std.isOfType(target, Array)) {
			var arr:Array<Dynamic> = cast target;
			if (property == "length")
				return true;
			var idx = Std.parseInt(property);
			return idx != null && idx >= 0 && idx < arr.length && !SwfAvm2Undefined.is(arr[idx]);
		}
		return Reflect.hasField(target, property);
	}

	public static inline function scopeReference(vm:SwfAvm2Runtime, holder:Dynamic, name:String, packages:Null<Array<String>>):Dynamic {
		return (!vm.isGlobalVal(holder) && Std.isOfType(holder, SwfAvm2Object))
			? (holder : Dynamic) : (new PropertyRef(holder, name, packages) : Dynamic);
	}

	public static function propertyConstructor(vm:SwfAvm2Runtime, holder:Dynamic, nk:ResolvedNameKind, name:String, packages:Null<Array<String>>):Dynamic {
		var ctor = (vm.isGlobalVal(holder) || Std.isOfType(holder, PropertyRef)) ? resolveLex(vm, vm.current, nk, false)
			: getPropertyWithPackages(vm, holder, name, packages);
		return ctor == null || SwfAvm2Undefined.is(ctor) ? resolveClassOrAsset(vm, name, packages) : ctor;
	}

	public static function findScopeHolder(vm:SwfAvm2Runtime, frame:ArenaFrame, property:String, packages:Null<Array<String>>, strict:Bool):Dynamic {
		var i = vm.scopeTop - 1;
		while (i >= frame.scopeBase) {
			var sv = vm.sVals[i];
			var iw = vm.sWith[i] != 0;
			i--;
			if (scopeContains(vm, sv, property, iw))
				return sv;
		}
		var j = frame.outerScopes.length - 1;
		while (j >= 0) {
			var outerEntry:SwfAvm2ScopeEntry = frame.outerScopes[j--];
			if (scopeContains(vm, outerEntry.value, property, outerEntry.isWith))
				return outerEntry.value;
		}
		if (frame.receiver != null && (frame.receiver.has(property) || vm.nativeMethod(frame.receiver, property) != null
			|| (frame.receiver.uiPeer != null && frame.receiver.uiPeer.hasProperty(property))))
			return frame.receiver;
		var lexCls = (frame.receiver != null && frame.receiver.classInfo != null) ? frame.receiver.classInfo : null;
		if (lexCls == null) {
			var oi = frame.outerScopes.length - 1;
			while (oi >= 0 && lexCls == null) {
				var ov = frame.outerScopes[oi--].value;
				if (Std.isOfType(ov, SwfAvm2Object) && (cast ov : SwfAvm2Object).classInfo != null)
					lexCls = (cast ov : SwfAvm2Object).classInfo;
			}
		}
		while (lexCls != null) {
			if (lexCls.staticSlotsByName.exists(property) || lexCls.staticGetters.exists(property)
				|| lexCls.staticSetters.exists(property) || lexCls.staticMethods.exists(property))
				return vm.ensureClassStatics(lexCls);
			lexCls = lexCls.superClass;
		}
		vm.ensureExportInitialized(property, packages);
		if (vm.global.has(property))
			return vm.global;
		if (resolveClassOrAsset(vm, property, packages) != null)
			return vm.global;
		return frame.receiver != null && frame.receiver != vm.global ? frame.receiver : vm.global;
	}

	static function scopeContains(vm:SwfAvm2Runtime, holder:Dynamic, property:String, isWith:Bool):Bool {
		if (holder == null || SwfAvm2Undefined.is(holder))
			return false;
		if (Std.isOfType(holder, SwfAvm2Object)) {
			var obj:SwfAvm2Object = cast holder;
			if (obj == vm.global)
				return obj.has(property);
			// Activation and catch scopes contribute only their declared lexical slots.
			// Asking nativeMethod here can create a dispatcher and shadow the outer receiver.
			if (obj.nameSlots != null && !isWith)
				return obj.nameSlots.exists(property);
			if (isWith && obj.has(property))
				return true;
			if (obj.classInfo != null) {
				if (obj.isStaticContainer)
					return obj.classInfo.staticSlotsByName.exists(property) || obj.classInfo.staticGetters.exists(property)
						|| obj.classInfo.staticSetters.exists(property) || obj.classInfo.staticMethods.exists(property);
				return obj.classInfo.slotsByName.exists(property) || obj.classInfo.getters.exists(property)
					|| obj.classInfo.setters.exists(property) || obj.classInfo.methods.exists(property)
					|| vm.nativeMethod(obj, property) != null
					|| (obj.uiPeer != null && obj.uiPeer.hasProperty(property));
			}
			return obj.has(property) || vm.nativeMethod(obj, property) != null
				|| (obj.uiPeer != null && obj.uiPeer.hasProperty(property));
		}
		if (isWith && Std.isOfType(holder, SwfAvm2Record))
			return (cast holder : SwfAvm2Record).values.exists(property);
		if (Std.isOfType(holder, SwfAvm2Class))
			return (cast holder : SwfAvm2Class).has(property);
		return false;
	}

	public static function resolveLex(vm:SwfAvm2Runtime, frame:ArenaFrame, nk:ResolvedNameKind, allowNull:Bool):Dynamic {
		switch (nk) {
			case RTypeApply(_, paramType, _):
				return new SwfAvm2VectorType(vm, paramType);
			default:
		}
		var propName = switch (nk) {
			case RQName(l, _, _), RMulti(l, _), RRuntimeName(l): l;
			default: "";
		};
		var packages = SwfAvm2Runtime.packagesOf(nk);
		var holder:Dynamic = findScopeHolder(vm, frame, propName, packages, false);
		if (holder != null && !vm.isGlobalVal(holder))
			return getPropertyWithPackages(vm, holder, propName, packages);
		if (vm.global.has(propName))
			return vm.global.get(propName);
		if (packages != null) {
			for (pkg in packages) {
				if (pkg == "")
					continue;
				var q = '$pkg.$propName';
				if (vm.global.has(q))
					return vm.global.get(q);
			}
		}
		var defVal = resolveClassOrAsset(vm, propName, packages);
		if (defVal != null)
			return defVal;
		return allowNull ? null : SwfAvm2Undefined.VALUE;
	}

	public static function resolveClassOrAsset(vm:SwfAvm2Runtime, property:String, ?packages:Null<Array<String>>):Dynamic {
		vm.ensureExportInitialized(property, packages);
		if (vm.uiContext != null && vm.current != null) {
			var uDom = vm.uiContext.unitDomains.get(vm.current.unitIndex);
			if (uDom != null) {
				var dHit:Dynamic = uDom.classes.get(property);
				if (dHit == null) dHit = uDom.assets.get(property);
				if (dHit != null)
					return dHit;
				if (packages != null) {
					for (pkg in packages) {
						if (pkg == "") continue;
						var dq = '$pkg.$property';
						var dqHit:Dynamic = uDom.classes.get(dq);
						if (dqHit == null) dqHit = uDom.assets.get(dq);
						if (dqHit != null)
							return dqHit;
					}
				}
			}
		}
		var cObj = vm.classObjects.get(property);
		if (cObj != null)
			return cObj;
		var directAsset = vm.assetForName(property);
		if (directAsset != null)
			return directAsset;
		var vecElem = SwfAvm2Vector.extractElemTypeFromTypeName(property);
		if (vecElem != null)
			return new SwfAvm2VectorType(vm, vecElem);
		if (vm.host != null && vm.host.isHostType(property)) {
			var hostDirect = vm.host.resolveHostDefinition(property, false);
			if (hostDirect != null)
				return hostDirect;
		}
		if (packages != null) {
			for (pkg in packages) {
				if (pkg == "")
					continue;
				var q = '$pkg.$property';
				cObj = vm.classObjects.get(q);
				if (cObj != null)
					return cObj;
				if (SwfAvm2NativeBindings.packageFunctions.exists(q)) return vm.global.get(property);
				var qualAsset = vm.assetForName(q);
				if (qualAsset != null)
					return qualAsset;
				if (vm.host != null && vm.host.isHostType(q)) {
					var hostDef = vm.host.resolveHostDefinition(q, false);
					if (hostDef != null)
						return hostDef;
				}
			}
		}
		return null;
	}

	public static function getPropertyWithPackages(vm:SwfAvm2Runtime, target:Dynamic, property:String, packages:Null<Array<String>>):Dynamic {
		var res = getProperty(vm, target, property);
		if ((res == null || SwfAvm2Undefined.is(res)) && vm.isGlobalVal(target)) {
			var resolved = resolveClassOrAsset(vm, property, packages);
			if (resolved != null)
				return resolved;
		}
		return res;
	}

	public static function getProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String):Dynamic {
		if (target == null || SwfAvm2Undefined.is(target))
			vm.throwAvmError("TypeError", 'Cannot read $property on null', 1009);
		var reference = Std.downcast(target, PropertyRef);
		if (reference != null) {
			if (vm.isGlobalVal(reference.holder)) {
				if (vm.global.has(property))
					return vm.global.get(property);
				var defVal = resolveClassOrAsset(vm, property, reference.packages);
				if (defVal != null)
					return defVal;
				return SwfAvm2Undefined.VALUE;
			}
			return getProperty(vm, reference.holder, property);
		}
		if (Std.isOfType(target, SwfAvm2Object)) {
			var object:SwfAvm2Object = cast target;
			var value = object.get(property);
			if (value != null)
				return value;
			var native = vm.nativeMethod(object, property);
			if (native != null)
				return native;
			if (object.has(property))
				return value;
			if (object == vm.global) {
				var defVal = resolveClassOrAsset(vm, property);
				if (defVal != null)
					return defVal;
				return SwfAvm2Undefined.VALUE;
			}
			if (!object.isDynamicObject()) {
				vm.throwAvmError("ReferenceError", 'Property $property not found on ${object.className} and there is no default value.', 1069);
			}
			return SwfAvm2Undefined.VALUE;
		}
		if (Std.isOfType(target, SwfAvm2Record)) {
			var record:SwfAvm2Record = cast target;
			if (SwfAvm2Geometry.has(record, property))
				return SwfAvm2Geometry.get(record, property);
			var controllerHost = record.controllerHost;
			if (controllerHost != null) {
				var legacy = controllerHost.controllerPropertyGet(record, property);
				if (legacy.handled)
					return legacy.value;
			}
			if (record.canUseShapeFastPath()) {
				var rSl = record.shape.getSlot(property);
				if (rSl >= 0)
					return record.getShapeSlotBoxed(rSl);
			} else if (record.values.exists(property)) {
				return record.values.get(property);
			}
			var geometryMethod = SwfAvm2Geometry.method(record, property);
			if (geometryMethod != null)
				return geometryMethod;
			if (controllerHost != null) {
				var controllerMethod = record.resolveControllerCallback(property);
				if (controllerMethod != null)
					return new SwfAvm2Function(vm, null, null, controllerMethod);
			}
			if (record.read != null) {
				var rVal = record.read(property);
				if (rVal != null)
					return rVal;
			}
			var recBuiltin = SwfAvm2Builtins.get(vm, record, property);
			if (recBuiltin != null)
				return recBuiltin;
			if (record.read != null || controllerHost != null)
				return null;
			return SwfAvm2Undefined.VALUE;
		}
		if (Std.isOfType(target, SwfAvm2Class))
			return (cast target : SwfAvm2Class).get(property);
		var builtin = SwfAvm2Builtins.get(vm, target, property);
		if (builtin != null)
			return builtin;
		return Reflect.getProperty(target, property);
	}

	public static function setProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String, value:Dynamic):Void {
		if (target == null || SwfAvm2Undefined.is(target))
			vm.throwAvmError("TypeError", 'Cannot write $property on null', 1009);
		if (Std.isOfType(target, PropertyRef))
			target = (cast target : PropertyRef).holder;
		if (Std.isOfType(target, SwfAvm2Object)) {
			var object:SwfAvm2Object = cast target;
			object.set(property, value);
			if (vm.host != null) {
				var reportedVal:Dynamic = value;
				if (object.classInfo != null && !object.isStaticContainer) {
					var st = object.classInfo.slotsByName.get(property);
					if (st != null)
						reportedVal = object.getSlot(st.slotId);
				}
				vm.host.propertySet(object, property, reportedVal);
			}
		} else if (Std.isOfType(target, SwfAvm2Class)) {
			(cast target : SwfAvm2Class).set(property, value);
		} else if (Std.isOfType(target, SwfAvm2Record)) {
			var record:SwfAvm2Record = cast target;
			record.dirtyGen = vm.bumpDirtyGen();
			if (record.controllerHost?.controllerPropertySet(record, property, value) == true)
				return;
			var setter = record.write;
			if (setter != null && setter(property, value))
				return;
			if (!SwfAvm2Geometry.set(record, property, value)) {
				vm.refMutatedSinceGc = true;
				if (record.canUseShapeFastPath() && property != "__proto__")
					record.setShapePropBoxed(property, value);
				else
					record.values.set(property, value);
			}
		} else if (SwfAvm2Builtins.set(target, property, value)) {} else
			Reflect.setProperty(target, property, value);
	}
}

@:noCompletion
class PropertyRef {
	public final holder:Dynamic;
	public final propName:String;
	public final packages:Null<Array<String>>;

	public function new(holder:Dynamic, propName:String, packages:Null<Array<String>>) {
		this.holder = holder;
		this.propName = propName;
		this.packages = packages;
	}
}
