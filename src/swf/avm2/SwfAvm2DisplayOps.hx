package swf.avm2;

/** Classify inline cache entries and access display objects directly from the value arena. */
@:access(swf.avm2.SwfAvm2Runtime)
class SwfAvm2DisplayOps {
	public static inline final UPROP_X = 1;
	public static inline final UPROP_Y = 2;
	public static inline final UPROP_SCALEX = 3;
	public static inline final UPROP_SCALEY = 4;
	public static inline final UPROP_ROTATION = 5;
	public static inline final UPROP_ALPHA = 6;
	public static inline final UPROP_VISIBLE = 7;
	static inline final UPROP_GRAPHICS = 8;
	static inline final UPROP_NUMCHILDREN = 9;

	static inline final UCALL_GFX_CLEAR = 1;
	static inline final UCALL_GFX_BEGIN_FILL = 2;
	static inline final UCALL_GFX_END_FILL = 3;
	static inline final UCALL_GFX_LINE_STYLE = 4;
	static inline final UCALL_GFX_DRAW_RECT = 5;
	static inline final UCALL_GFX_DRAW_CIRCLE = 6;
	static inline final UCALL_GFX_MOVE_TO = 7;
	static inline final UCALL_GFX_LINE_TO = 8;
	static inline final UCALL_GFX_CURVE_TO = 9;
	public static inline final UCALL_LOCAL_TO_GLOBAL = 20;
	public static inline final UCALL_GLOBAL_TO_LOCAL = 21;
	static inline final UCALL_ADD_CHILD = 22;
	static inline final UCALL_ADD_CHILD_AT = 23;
	static inline final UCALL_REMOVE_CHILD = 24;
	static inline final UCALL_REMOVE_CHILD_AT = 25;
	public static inline final UCALL_DISPATCH_EVENT = 26;

	public static inline final CPROP_X = 1;
	public static inline final CPROP_Y = 2;
	public static inline final CPROP_SCALEX = 3;
	public static inline final CPROP_SCALEY = 4;
	public static inline final CPROP_ROTATION = 5;
	public static inline final CPROP_ALPHA = 6;
	public static inline final CPROP_VISIBLE = 7;
	static inline final CPROP_CURFRAME = 8;
	static inline final CPROP_TOTFRAMES = 9;
	static inline final CPROP_NUMCHILDREN = 10;
	static inline final CPROP_ISPLAYING = 11;
	static inline final CPROP_CURLABEL = 12;
	static inline final CPROP_CURFRAMELABEL = 13;
	static inline final CPROP_PARENT = 14;
	static inline final CPROP_ROOT = 15;

	static inline final CCALL_STOP = 1;
	static inline final CCALL_PLAY = 2;
	static inline final CCALL_NEXTFRAME = 3;
	static inline final CCALL_PREVFRAME = 4;
	static inline final CCALL_GOTOANDSTOP = 5;
	static inline final CCALL_GOTOANDPLAY = 6;
	static inline final CCALL_GETCHILDBYNAME = 7;

	public static function classifyClipReadProp(name:String):Int {
		return switch (name) {
			case "x": CPROP_X;
			case "y": CPROP_Y;
			case "scaleX": CPROP_SCALEX;
			case "scaleY": CPROP_SCALEY;
			case "rotation": CPROP_ROTATION;
			case "alpha": CPROP_ALPHA;
			case "visible": CPROP_VISIBLE;
			case "currentFrame": CPROP_CURFRAME;
			case "totalFrames", "framesLoaded": CPROP_TOTFRAMES;
			case "numChildren": CPROP_NUMCHILDREN;
			case "isPlaying": CPROP_ISPLAYING;
			case "currentLabel": CPROP_CURLABEL;
			case "currentFrameLabel": CPROP_CURFRAMELABEL;
			case "parent": CPROP_PARENT;
			case "root": CPROP_ROOT;
			default: 0;
		};
	}

	public static function classifyClipWriteProp(name:String):Int {
		return switch (name) {
			case "x": CPROP_X;
			case "y": CPROP_Y;
			case "scaleX": CPROP_SCALEX;
			case "scaleY": CPROP_SCALEY;
			case "rotation": CPROP_ROTATION;
			case "alpha": CPROP_ALPHA;
			case "visible": CPROP_VISIBLE;
			default: 0;
		};
	}

	public static function readClipPropToArena(vm:SwfAvm2Runtime, obj:SwfAvm2Object, code:Int, dstIdx:Int):Void {
		var clip = obj.clip;
		switch (code) {
			case CPROP_X:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.x + clip.node.getLocalMatrixX();
				vm.vObjs[dstIdx] = null;
			case CPROP_Y:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.y + clip.node.getLocalMatrixY();
				vm.vObjs[dstIdx] = null;
			case CPROP_SCALEX:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.scaleX;
				vm.vObjs[dstIdx] = null;
			case CPROP_SCALEY:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.scaleY;
				vm.vObjs[dstIdx] = null;
			case CPROP_ROTATION:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.rotation * 180.0 / Math.PI;
				vm.vObjs[dstIdx] = null;
			case CPROP_ALPHA:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT;
				vm.vNums[dstIdx] = clip.node.alpha;
				vm.vObjs[dstIdx] = null;
			case CPROP_VISIBLE:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL;
				vm.vNums[dstIdx] = clip.node.visible ? 1.0 : 0.0;
				vm.vObjs[dstIdx] = null;
			case CPROP_CURFRAME:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT;
				vm.vNums[dstIdx] = ((clip.currentFrame + 1) : Float);
				vm.vObjs[dstIdx] = null;
			case CPROP_TOTFRAMES:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT;
				vm.vNums[dstIdx] = (clip.totalFrames : Float);
				vm.vObjs[dstIdx] = null;
			case CPROP_NUMCHILDREN:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT;
				vm.vNums[dstIdx] = ((obj.uiPeer != null ? obj.uiPeer.getChildCount() : clip.node.numChildren) : Float);
				vm.vObjs[dstIdx] = null;
			case CPROP_ISPLAYING:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL;
				vm.vNums[dstIdx] = clip.playing ? 1.0 : 0.0;
				vm.vObjs[dstIdx] = null;
			case CPROP_CURLABEL:
				var lbl = clip.currentLabel();
				if (lbl == null) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = null;
				} else {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = lbl;
				}
			case CPROP_CURFRAMELABEL:
				var flbl = clip.currentFrameLabel();
				if (flbl == null) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = null;
				} else {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = flbl;
				}
			case CPROP_PARENT:
				if (clip.parentClip != null) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = vm.objectFor(clip.parentClip);
				} else if (obj.uiPeer != null && obj.uiPeer.parentObj != null) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = obj.uiPeer.parentObj;
				} else if (obj.sceneParent == null) {
					vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL;
					vm.vNums[dstIdx] = 0.0;
					vm.vObjs[dstIdx] = null;
				} else {
					vm.writeBoxedAt(dstIdx, obj.sceneParent());
				}
			case CPROP_ROOT:
				if (obj.uiPeer != null) {
					var box = @:privateAccess SwfAvm2Object._uiFoundBox;
					box[0] = false;
					var ur = obj.uiPeer.getProperty("root", box);
					if (box[0]) {
						vm.writeBoxedAt(dstIdx, ur);
						return;
					}
				}
				var rClip = clip;
				while (rClip.parentClip != null) rClip = rClip.parentClip;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ;
				vm.vNums[dstIdx] = 0.0;
				vm.vObjs[dstIdx] = vm.objectFor(rClip);
			default:
		}
	}

	public static function tryWriteClipPropFromArena(vm:SwfAvm2Runtime, obj:SwfAvm2Object, code:Int, vIdx:Int):Bool {
		var clip = obj.clip;
		var vt = vm.vTags[vIdx];
		if (code == CPROP_VISIBLE) {
			obj.dirtyGen = vm.bumpDirtyGen();
			clip.node.visible = vt == SwfAvm2Value.TAG_BOOL && vm.vNums[vIdx] != 0.0;
			return true;
		}
		if (vt != SwfAvm2Value.TAG_INT && (vt != SwfAvm2Value.TAG_FLOAT || Math.isNaN(vm.vNums[vIdx])))
			return false;
		var n = vm.vNums[vIdx];
		obj.dirtyGen = vm.bumpDirtyGen();
		switch (code) {
			case CPROP_X:
				clip.node.x = n - clip.node.getLocalMatrixX();
			case CPROP_Y:
				clip.node.y = n - clip.node.getLocalMatrixY();
			case CPROP_SCALEX:
				clip.node.scaleX = n;
			case CPROP_SCALEY:
				clip.node.scaleY = n;
			case CPROP_ROTATION:
				clip.node.rotation = n * Math.PI / 180.0;
			case CPROP_ALPHA:
				clip.node.alpha = n;
			default:
				return false;
		}
		return true;
	}

	public static function classifyUiReadProp(peer:SwfAvm2UiPeer, name:String):Int {
		if (!peer.isDisplayPeer())
			return 0;
		return switch (name) {
			case "x": peer.useFastUiTransform ? UPROP_X : 0;
			case "y": peer.useFastUiTransform ? UPROP_Y : 0;
			case "scaleX": peer.useFastUiTransform ? UPROP_SCALEX : 0;
			case "scaleY": peer.useFastUiTransform ? UPROP_SCALEY : 0;
			case "rotation": peer.useFastUiTransform ? UPROP_ROTATION : 0;
			case "alpha": peer.useFastUiTransform ? UPROP_ALPHA : 0;
			case "visible": peer.useFastUiTransform ? UPROP_VISIBLE : 0;
			case "graphics": UPROP_GRAPHICS;
			case "numChildren": UPROP_NUMCHILDREN;
			default: 0;
		};
	}

	public static function classifyUiWriteProp(peer:SwfAvm2UiPeer, name:String):Int {
		if (!peer.useFastUiTransform || !peer.isDisplayPeer())
			return 0;
		return switch (name) {
			case "x": UPROP_X;
			case "y": UPROP_Y;
			case "scaleX": UPROP_SCALEX;
			case "scaleY": UPROP_SCALEY;
			case "rotation": UPROP_ROTATION;
			case "alpha": UPROP_ALPHA;
			case "visible": UPROP_VISIBLE;
			default: 0;
		};
	}

	public static inline function tryReadUiPropToArena(vm:SwfAvm2Runtime, peer:SwfAvm2UiPeer, code:Int, dstIdx:Int):Bool {
		switch (code) {
			case UPROP_X:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiX; vm.vObjs[dstIdx] = null; return true;
			case UPROP_Y:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiY; vm.vObjs[dstIdx] = null; return true;
			case UPROP_SCALEX:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiScaleX; vm.vObjs[dstIdx] = null; return true;
			case UPROP_SCALEY:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiScaleY; vm.vObjs[dstIdx] = null; return true;
			case UPROP_ROTATION:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiRotationDeg; vm.vObjs[dstIdx] = null; return true;
			case UPROP_ALPHA:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_FLOAT; vm.vNums[dstIdx] = peer.uiAlpha; vm.vObjs[dstIdx] = null; return true;
			case UPROP_VISIBLE:
				if (!peer.useFastUiTransform) return false;
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_BOOL; vm.vNums[dstIdx] = peer.uiVisible ? 1.0 : 0.0; vm.vObjs[dstIdx] = null; return true;
			case UPROP_GRAPHICS:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = peer.getGraphicsObject(); return true;
			case UPROP_NUMCHILDREN:
				vm.vTags[dstIdx] = SwfAvm2Value.TAG_INT; vm.vNums[dstIdx] = (peer.children.length : Float); vm.vObjs[dstIdx] = null; return true;
			default:
				return false;
		}
	}

	/**
	 * Handle a numeric property write before building a JIT shadow stack. Restrict
	 * this to built-in peers with no observable lookup, coercion or host callbacks.
	 * Use the interpreter's scalar path for identical NaN and alpha handling.
	 */
	public static function tryWriteUiNumeric(vm:SwfAvm2Runtime, obj:SwfAvm2Object, code:Int, tag:Int, num:Float):Bool {
		if (vm.host != null || obj.runtime != vm || obj.clip != null || obj.classInfo != null || obj.isStaticContainer
			|| obj.disposed || obj.hasInstanceAccessors || obj.nameSlots != null || obj == vm.global)
			return false;
		var peer = obj.uiPeer;
		if (peer == null || !peer.useFastUiTransform || !peer.isDisplayPeer() || code < CPROP_X || code > CPROP_ALPHA)
			return false;
		if (tag == SwfAvm2Value.TAG_INT)
			num = Std.int(num);
		else if (tag != SwfAvm2Value.TAG_FLOAT)
			return false;
		// The first six CPROP and UPROP codes denote the same transforms.
		if (!SwfAvm2TapeExecutor.tryWriteUiPropScalarFast(vm, peer, code, num))
			return false;
		obj.dirtyGen = vm.bumpDirtyGen();
		return true;
	}

	public static inline function tryWriteUiPropFromArena(vm:SwfAvm2Runtime, peer:SwfAvm2UiPeer, code:Int, vIdx:Int):Bool {
		var handled = false;
		if (peer.useFastUiTransform) {
			if (code == UPROP_VISIBLE) {
				peer.uiVisible = vm.boolAt(vIdx);
				if (!peer.uiTransformDirty)
					peer.markUiTransformDirty();
				handled = true;
			} else {
				var n = vm.numAt(vIdx);
				if (Math.isNaN(n)) {
					handled = true;
				} else {
					handled = true;
					switch (code) {
						case UPROP_X: peer.uiX = n;
						case UPROP_Y: peer.uiY = n;
						case UPROP_SCALEX: peer.uiScaleX = n;
						case UPROP_SCALEY: peer.uiScaleY = n;
						case UPROP_ROTATION: peer.uiRotationDeg = n;
						case UPROP_ALPHA: peer.uiAlpha = n < 0.0 ? 0.0 : (n > 1.0 ? 1.0 : n);
						default: handled = false;
					}
					if (handled && !peer.uiTransformDirty)
						peer.markUiTransformDirty();
				}
			}
		}
		return handled;
	}

	public static function classifyUiCall(peer:SwfAvm2UiPeer, name:String):Int {
		if (name == "dispatchEvent")
			return UCALL_DISPATCH_EVENT;
		if (peer.kind == SwfAvm2UiPeer.UiPeerKind.PK_GRAPHICS) {
			return switch (name) {
				case "clear": UCALL_GFX_CLEAR;
				case "beginFill": UCALL_GFX_BEGIN_FILL;
				case "endFill": UCALL_GFX_END_FILL;
				case "lineStyle": UCALL_GFX_LINE_STYLE;
				case "drawRect", "drawRoundRect", "drawRoundRectComplex": UCALL_GFX_DRAW_RECT;
				case "drawCircle": UCALL_GFX_DRAW_CIRCLE;
				case "moveTo": UCALL_GFX_MOVE_TO;
				case "lineTo": UCALL_GFX_LINE_TO;
				case "curveTo": UCALL_GFX_CURVE_TO;
				default: 0;
			};
		}
		if (peer.isDisplayPeer()) {
			return switch (name) {
				case "localToGlobal": UCALL_LOCAL_TO_GLOBAL;
				case "globalToLocal": UCALL_GLOBAL_TO_LOCAL;
				case "addChild": UCALL_ADD_CHILD;
				case "addChildAt": UCALL_ADD_CHILD_AT;
				case "removeChild": UCALL_REMOVE_CHILD;
				case "removeChildAt": UCALL_REMOVE_CHILD_AT;
				default: 0;
			};
		}
		return 0;
	}

	public static function tryExecUiCallFromArena(vm:SwfAvm2Runtime, peer:SwfAvm2UiPeer, code:Int, argBase:Int, nargs:Int, dstIdx:Int, pushRes:Bool):Bool {
		switch (code) {
			case UCALL_GFX_CLEAR:
				peer.gfxClearFast();
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_BEGIN_FILL:
				peer.gfxBeginFillFast(nargs > 0 ? vm.intAt(argBase) : 0, nargs > 1 ? vm.numAt(argBase + 1) : 1.0);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_END_FILL:
				peer.gfxEndFillFast();
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_LINE_STYLE:
				if (nargs == 0 || vm.vTags[argBase] == SwfAvm2Value.TAG_NULL || vm.vTags[argBase] == SwfAvm2Value.TAG_UNDEFINED)
					peer.gfxLineStyleFast(true, 0.0, 0, 0.0);
				else
					peer.gfxLineStyleFast(false, vm.numAt(argBase), nargs > 1 ? vm.intAt(argBase + 1) : 0, nargs > 2 ? vm.numAt(argBase + 2) : 1.0);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_DRAW_RECT:
				if (nargs < 4) return false;
				peer.gfxDrawRectFast(vm.numAt(argBase), vm.numAt(argBase + 1), vm.numAt(argBase + 2), vm.numAt(argBase + 3));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_DRAW_CIRCLE:
				if (nargs < 3) return false;
				peer.gfxDrawCircleFast(vm.numAt(argBase), vm.numAt(argBase + 1), vm.numAt(argBase + 2));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_MOVE_TO:
				if (nargs < 2) return false;
				peer.gfxMoveToFast(vm.numAt(argBase), vm.numAt(argBase + 1));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_LINE_TO:
				if (nargs < 2) return false;
				peer.gfxLineToFast(vm.numAt(argBase), vm.numAt(argBase + 1));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_GFX_CURVE_TO:
				if (nargs < 4) return false;
				peer.gfxLineToFast(vm.numAt(argBase + 2), vm.numAt(argBase + 3));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				return true;
			case UCALL_LOCAL_TO_GLOBAL:
				if (nargs < 1) return false;
				var pt0:Null<SwfAvm2Record> = (vm.vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argBase], SwfAvm2Record))
					? cast vm.vObjs[argBase] : null;
				var outPt0 = peer.localToGlobalFast(pt0, pushRes);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = outPt0; }
				return true;
			case UCALL_GLOBAL_TO_LOCAL:
				if (nargs < 1) return false;
				var pt1:Null<SwfAvm2Record> = (vm.vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argBase], SwfAvm2Record))
					? cast vm.vObjs[argBase] : null;
				var outPt1 = peer.globalToLocalFast(pt1, pushRes);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = outPt1; }
				return true;
			case UCALL_ADD_CHILD:
				if (nargs < 1) return false;
				var ch0:Null<SwfAvm2Object> = (vm.vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argBase], SwfAvm2Object))
					? cast vm.vObjs[argBase] : null;
				if (ch0 == null) return false;
				var added0 = peer.addChild(ch0);
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = added0; }
				return true;
			case UCALL_ADD_CHILD_AT:
				if (nargs < 2) return false;
				var ch1:Null<SwfAvm2Object> = (vm.vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argBase], SwfAvm2Object))
					? cast vm.vObjs[argBase] : null;
				if (ch1 == null) return false;
				var added1 = peer.addChildAt(ch1, vm.intAt(argBase + 1));
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = added1; }
				return true;
			case UCALL_REMOVE_CHILD:
				if (nargs < 1) return false;
				var rem0 = peer.removeChild(vm.boxAt(argBase));
				if (pushRes) vm.writeBoxedAt(dstIdx, rem0);
				return true;
			case UCALL_REMOVE_CHILD_AT:
				if (nargs < 1) return false;
				var rem1 = peer.removeChildAt(vm.intAt(argBase));
				if (pushRes) {
					if (rem1 != null) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_OBJ; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = rem1; }
					else { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
				}
				return true;
			case UCALL_DISPATCH_EVENT:
				if (nargs < 1) return false;
				var evOk:Bool;
				if (vm.vTags[argBase] == SwfAvm2Value.TAG_OBJ && Std.isOfType(vm.vObjs[argBase], SwfAvm2Record) && (cast vm.vObjs[argBase] : SwfAvm2Record).isEventRecord) {
					evOk = peer.dispatchDirectEventRecord(cast vm.vObjs[argBase]);
				} else {
					evOk = peer.dispatchEventObject(vm.boxAt(argBase));
				}
				var vtNow = vm.vTags;
				var vnNow = vm.vNums;
				var voNow = vm.vObjs;
				if (pushRes) { vtNow[dstIdx] = SwfAvm2Value.TAG_BOOL; vnNow[dstIdx] = evOk ? 1.0 : 0.0; voNow[dstIdx] = null; }
				return true;
			default:
				return false;
		}
	}

	public static function classifyClipNativeCall(name:String):Int {
		return switch (name) {
			case "stop": CCALL_STOP;
			case "play": CCALL_PLAY;
			case "nextFrame": CCALL_NEXTFRAME;
			case "prevFrame": CCALL_PREVFRAME;
			case "gotoAndStop": CCALL_GOTOANDSTOP;
			case "gotoAndPlay": CCALL_GOTOANDPLAY;
			case "getChildByName": CCALL_GETCHILDBYNAME;
			default: 0;
		};
	}

	public static function execClipNativeCallFromArena(vm:SwfAvm2Runtime, obj:SwfAvm2Object, code:Int, argBase:Int, nargs:Int, dstIdx:Int, pushRes:Bool):Void {
		var clip = obj.clip;
		switch (code) {
			case CCALL_STOP:
				clip.stop();
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
			case CCALL_PLAY:
				clip.play();
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
			case CCALL_NEXTFRAME, CCALL_PREVFRAME:
				var idx = clip.currentFrame + (code == CCALL_NEXTFRAME ? 1 : -1);
				if (idx >= 0 && idx < clip.totalFrames)
					clip.gotoFrame(idx, false);
				clip.stop();
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
			case CCALL_GOTOANDSTOP, CCALL_GOTOANDPLAY:
				var play = code == CCALL_GOTOANDPLAY;
				if (nargs > 0) {
					vm.gotoFrame(clip, [vm.boxAt(argBase)], play);
				}
				if (pushRes) { vm.vTags[dstIdx] = SwfAvm2Value.TAG_NULL; vm.vNums[dstIdx] = 0.0; vm.vObjs[dstIdx] = null; }
			case CCALL_GETCHILDBYNAME:
				var cName = nargs > 0 ? vm.stringAt(argBase) : "null";
				var found:Dynamic = obj.uiPeer != null ? obj.uiPeer.getChildByName(cName) : obj.namedChild(cName);
				if (pushRes) vm.writeBoxedAt(dstIdx, found);
			default:
		}
	}
}
