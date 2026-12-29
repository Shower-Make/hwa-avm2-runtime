package swf.avm2;

import swf.avm2.SwfAvm2Frame as ArenaFrame;
import swf.avm2.SwfAvm2PropertyOps.PropertyRef;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;

/** Invoke boxed values and super members, and rebuild native closures after restore. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2CallOps {
	// The bound class advances at each super() call. The receiver stays the
	// original subclass instance, including through multi-level construction.
	public static function constructSuper(vm:SwfAvm2Runtime, frame:ArenaFrame, argBase:Int, argc:Int):Void {
		var recv = SwfAvm2Runtime.asObject(vm.boxAt(argBase-1)) ?? frame.receiver;
		var owner = frame.boundSuper;
		var sup = owner == null ? null : owner.superClass;
		if (sup != null && vm.module.hasMethodBody(sup.unitIndex, sup.iinitMethodIndex))
			vm.executeArenaMethod(recv, sup.unitIndex, sup.iinitMethodIndex, argBase, argc, null, sup, true);
		else if (sup == null && owner != null && owner.nativeSuper != null && recv != null)
			owner.nativeSuper(recv, vm.popBoxedArgs(argBase, argc));
	}

	public static function invokeSuperMethodBoxed(vm:SwfAvm2Runtime, frame:ArenaFrame, recv:SwfAvm2Object, propName:String, args:Array<Dynamic>):Dynamic {
		var sup = frame.boundSuper == null ? null : frame.boundSuper.superClass;
		while (sup != null) {
			var mt = sup.methods.get(propName);
			if (mt != null)
				return vm.executeMethodInUnit(recv, mt.unitIndex, mt.methodIndex, args, null, sup);
			sup = sup.superClass;
		}
		var native = nativeMethod(vm, recv, propName);
		return native != null ? invokeValue(native, args) : null;
	}

	public static function readSuperProperty(vm:SwfAvm2Runtime, frame:ArenaFrame, recv:SwfAvm2Object, propName:String):Dynamic {
		var sup = frame.boundSuper == null ? null : frame.boundSuper.superClass;
		while (sup != null) {
			var gt = sup.getters.get(propName);
			if (gt != null)
				return vm.executeMethodInUnit(recv, gt.unitIndex, gt.methodIndex, [], null, sup);
			var st = sup.slotsByName.get(propName);
			if (st != null)
				return recv.getSlot(st.slotId);
			var mt = sup.methods.get(propName);
			if (mt != null)
				return new SwfAvm2Function(vm, recv, mt.methodIndex, null, mt.unitIndex);
			sup = sup.superClass;
		}
		return recv.get(propName);
	}

	public static function writeSuperProperty(vm:SwfAvm2Runtime, frame:ArenaFrame, recv:SwfAvm2Object, propName:String, val:Dynamic):Void {
		var sup = frame.boundSuper == null ? null : frame.boundSuper.superClass;
		while (sup != null) {
			var st = sup.setters.get(propName);
			if (st != null) {
				vm.executeMethodInUnit(recv, st.unitIndex, st.methodIndex, [val], null, sup);
				return;
			}
			var sl = sup.slotsByName.get(propName);
			if (sl != null) {
				recv.setSlot(sl.slotId, val);
				return;
			}
			sup = sup.superClass;
		}
		recv.set(propName, val);
	}

	public static function callBoxedProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String, packages:Null<Array<String>>, args:Array<Dynamic>):Dynamic {
		var value = vm.getPropertyWithPackages(target, property, packages);
		return callResolvedProperty(vm, target, property, value, args);
	}

	public static function callResolvedProperty(vm:SwfAvm2Runtime, target:Dynamic, property:String, value:Dynamic, args:Array<Dynamic>):Dynamic {
		if (value == null || SwfAvm2Undefined.is(value))
			vm.throwAvmError("TypeError", 'Cannot call $property on ${target == null ? "null" : "object"}', 1006);
		if (Std.isOfType(value, SwfAvm2Function)) {
			var fn:SwfAvm2Function = cast value;
			var recvObj = Std.isOfType(target, PropertyRef) ? SwfAvm2Runtime.asObject((cast target : PropertyRef).holder) : SwfAvm2Runtime.asObject(target);
			return fn.callWithReceiver(recvObj, args);
		}
		return invokeValue(value, args);
	}

	public static function rebuildBuiltinFunction(vm:SwfAvm2Runtime, owner:Null<SwfAvm2Object>, builtinId:String):SwfAvm2Function {
		if (StringTools.startsWith(builtinId, "static:")) {
			var key = builtinId.substr(7);
			var dot = key.lastIndexOf(".");
			var cls = key.substr(0, dot);
			var nm = key.substr(dot + 1);
			var binding = SwfAvm2NativeBindings.find(cls);
			if (binding != null) {
				var resolved = Std.downcast(binding.resolveStatic(nm, vm), SwfAvm2Function);
				if (resolved != null) return resolved;
			}
			var fn = SwfAvm2Builtins.staticMethod(cls, nm, vm);
			if (fn != null)
				return cast fn;
		}
		var linked = SwfAvm2NativeBindings.packageFunction(builtinId, vm);
		if (linked != null) return linked;
		return switch (builtinId) {
			case "global:trace":
				new SwfAvm2Function(vm, null, null, args -> {
					trace(args == null ? "" : args.map(SwfAvm2Runtime.avmString).join(" "));
					return null;
				}, 0, null, builtinId);
			case "global:escape":
				new SwfAvm2Function(vm, null, null, args -> args == null || args.length == 0 ? "" : StringTools.urlEncode(SwfAvm2Runtime.avmString(args[0])), 0, null,
					builtinId);
			case "global:unescape":
				new SwfAvm2Function(vm, null, null, args -> args == null || args.length == 0 ? "" : StringTools.urlDecode(SwfAvm2Runtime.avmString(args[0])), 0, null,
					builtinId);
			default:
				if (owner != null && StringTools.startsWith(builtinId, "clip:")) {
					var m = nativeMethod(vm, owner, builtinId.substr(5));
					if (m != null)
						return cast m;
				}
				new SwfAvm2Function(vm, owner, null, _ -> null, 0, null, builtinId);
		};
	}

	public static function nativeMethod(vm:SwfAvm2Runtime, object:SwfAvm2Object, property:String):Dynamic {
		if (object._nativeFnCache != null) {
			var cachedFn = object._nativeFnCache.get(property);
			if (cachedFn != null)
				return cachedFn;
		}
		var createdFn:SwfAvm2Function = buildNativeMethod(vm, object, property);
		if (createdFn != null && !(vm.host != null && object.clip == vm.host.library && vm.host.isDynamicLibraryFallbackBlocked(property))) {
			if (object._nativeFnCache == null)
				object._nativeFnCache = new Map();
			object._nativeFnCache.set(property, createdFn);
		}
		return createdFn;
	}

	static function buildNativeMethod(vm:SwfAvm2Runtime, object:SwfAvm2Object, property:String):SwfAvm2Function {
		if (property == "hasGlyphs" && object.isFontType()) return SwfAvm2FontTools.glyphs(vm,object.symbol);
		if (property == "getDefinitionByName")
			return new SwfAvm2Function(vm, object, null, args -> vm.definitionByName(args.length == 0 ? "" : Std.string(args[0])), 0, null,
				"clip:getDefinitionByName");
		if (property == "hasOwnProperty" || property == "propertyIsEnumerable")
			return new SwfAvm2Function(vm, object, null, args -> args.length > 0 && object.has(SwfAvm2Runtime.avmString(args[0])), 0, null, "clip:hasOwnProperty");
		if (property == "setPropertyIsEnumerable")
			return new SwfAvm2Function(vm, object, null, _ -> SwfAvm2Undefined.VALUE, 0, null, "clip:setPropertyIsEnumerable");
		if (property == "isPrototypeOf")
			return new SwfAvm2Function(vm, object, null, _ -> false, 0, null, "clip:isPrototypeOf");
		if (vm.uiContext != null && (property == "addEventListener" || property == "removeEventListener" || property == "dispatchEvent"
			|| property == "hasEventListener" || property == "willTrigger")) {
			return SwfAvm2UiPeer.ensure(vm.uiContext, object).buildMethod(property);
		}
		if ((property == "addEventListener" || property == "removeEventListener"))
			return new SwfAvm2Function(vm, object, null, args -> {
				if (args.length < 2 || args[0] != "enterFrame" || object.clip == null)
					return null;
				var listener = Std.downcast(args[1], SwfAvm2Function);
				if (listener == null)
					return null;
				object.dirtyGen = vm.bumpDirtyGen();
				for (entry in object.enterFrameListeners)
					if (entry.listener == listener || entry.listener.equals(listener)) {
						if (property == "removeEventListener")
							object.enterFrameListeners.remove(entry);
						return null;
					}
				if (property == "addEventListener") {
					var priority = Std.int(SwfAvm2Runtime.toNumber(SwfAvm2Runtime.argument(args, 3, 0)));
					var index = 0;
					while (index < object.enterFrameListeners.length && object.enterFrameListeners[index].priority >= priority)
						index++;
					object.enterFrameListeners.insert(index, {listener: listener, priority: priority});
				}
				return null;
			}, 0, null, 'clip:$property');
		if (property == "getChildByName") {
			if (vm.uiContext != null)
				return SwfAvm2UiPeer.ensure(vm.uiContext, object).buildMethod("getChildByName");
			if (object.clip != null)
				return new SwfAvm2Function(vm, object, null, args -> object.namedChild(Std.string(args[0])), 0, null, "clip:getChildByName");
		}
		if (property == "hitTestObject" && object.clip != null)
			return new SwfAvm2Function(vm, object, null, args -> SwfAvm2DisplayRef.intersects(object.clip.sceneBounds(), args[0]), 0, null,
				"clip:hitTestObject");
		if (object.isMovieClipType() && (property == "play" || property == "stop"))
			return new SwfAvm2Function(vm, object, null, _ -> {
				if (object.clip != null) {
					if (property == "play") object.clip.play();
					else object.clip.stop();
				}
				return null;
			}, 0, null, 'clip:$property');
		if (object.isMovieClipType() && (property == "nextScene" || property == "prevScene"))
			return new SwfAvm2Function(vm, object, null, _ -> {
				if (object.clip != null) object.clip.stepScene(property == "nextScene" ? 1 : -1);
				return null;
			}, 0, null, 'clip:$property');
		if (object.isMovieClipType() && (property == "nextFrame" || property == "prevFrame"))
			return new SwfAvm2Function(vm, object, null, _ -> {
				var clip = object.clip;
				if (clip != null) {
					var index = clip.currentFrame + (property == "nextFrame" ? 1 : -1);
					if (index >= 0 && index < clip.totalFrames)
						clip.gotoFrame(index, false);
					clip.stop();
				}
				return null;
			}, 0, null, 'clip:$property');
		if (property == "stop" && object.isMovieClipType())
			return new SwfAvm2Function(vm, object, null, _ -> {
				if (object.clip != null)
					object.clip.stop();
				return null;
			}, 0, null, "clip:stop");
		if (property == "play" && object.isMovieClipType())
			return new SwfAvm2Function(vm, object, null, _ -> {
				if (object.clip != null)
					object.clip.play();
				return null;
			}, 0, null, "clip:play");
		if ((property == "gotoAndPlay" || property == "gotoAndStop") && object.isMovieClipType())
			return new SwfAvm2Function(vm, object, null, args -> {
				if (object.clip != null)
					vm.gotoFrame(object.clip, args, property == "gotoAndPlay");
				return null;
			}, 0, null, 'clip:$property');
		if (property == "addFrameScript" && object.isMovieClipType())
			return new SwfAvm2Function(vm, object, null, args -> {
				vm.addFrameScripts(object, args);
				return null;
			}, 0, null, "clip:addFrameScript");
		if (property == "constructsuper")
			return new SwfAvm2Function(vm, object, null, _ -> null, 0, null, "clip:constructsuper");
		if (vm.host != null && object.clip == vm.host.library) {
			var callback = vm.host.resolveLibraryMethod(object, property);
			if (callback != null)
				return new SwfAvm2Function(vm, object, null, callback, 0, null, 'clip:$property');
		}
		return null;
	}

	public static function invokeValue(value:Dynamic, args:Array<Dynamic>):Dynamic {
		if (value == null || SwfAvm2Undefined.is(value))
			return null;
		if (Std.isOfType(value, SwfAvm2Function))
			return (cast value : SwfAvm2Function).call(args);
		if (Std.isOfType(value, SwfAvm2Class))
			return (cast value : SwfAvm2Class).callAsFunction(args);
		if (Std.isOfType(value, SwfAvm2VectorType))
			return (cast value : SwfAvm2VectorType).convert(args);
		if (Reflect.isFunction(value))
			return Reflect.callMethod(null, value, args);
		return null;
	}
}
