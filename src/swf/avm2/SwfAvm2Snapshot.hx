package swf.avm2;

import display.Affine2D;
import swf.avm2.SwfAvm2SnapshotHost.Avm2ResourceIdentity;
import swf.avm2.SwfAvm2SnapshotHost.Avm2ResourceSnapshot;
import swf.SwfMovieClipInstance;
import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfFilterSpecOps;
import haxe.io.Bytes;
import swf.avm2.SwfAvm2UiPeer.UiEventListenerEntry;
import swf.avm2.SwfAvm2UiPeer.UiPeerKind;
import swf.avm2.SwfAvm2Value.SwfAvm2ScopeEntry;
import swf.avm2.SwfAvm2Vector.SwfAvm2VectorType;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;

/** Encoded value inside a whole-VM rollback snapshot (cycle-safe, zero raw host closures). */
enum Avm2SnapVal {
	SVUndefined;
	SVNull;
	SVBool(v:Bool);
	SVInt(v:Int);
	SVFloat(v:Float);
	SVString(v:String);
	SVObjectRef(objId:Int);
	SVRecordRef(recId:Int);
	SVArrayRef(arrId:Int);
	SVDictRef(dictId:Int);
	SVVectorRef(vecId:Int);
	SVVectorType(elemType:String);
	SVRegExpRef(reId:Int);
	SVByteArrayRef(baId:Int);
	SVDateRef(dateId:Int);
	SVXmlRef(xmlId:Int);
	SVXmlListRef(listId:Int);
	SVClassRef(className:String);
	SVAssetRef(className:String);
	SVFilterSpec(spec:SwfFilterSpec);
	SVDisplayShapeRef(ownerObjId:Int, shapeName:String);
	SVHostToken(token:String);
	SVScopeEntry(inner:Avm2SnapVal, isWith:Bool);
	SVBoundMethod(ownerObjId:Int, unitIndex:Int, methodIndex:Int);
	SVFunctionRef(fnId:Int);
	SVFunction(unitIndex:Int, methodIndex:Null<Int>, ownerObjId:Int, scopeVals:Array<Avm2SnapVal>, builtinId:Null<String>);
}

typedef Avm2FunctionSnap = {
	final fnId:Int;
	final unitIndex:Int;
	final methodIndex:Null<Int>;
	final ownerObjId:Int;
	final scopeVals:Array<Avm2SnapVal>;
	final builtinId:Null<String>;
};

typedef Avm2ClipDisplaySnap = {
	final scriptBlendModeName:Null<String>;
	final scriptFilters:Null<Array<SwfFilterSpec>>;
	final localMatrix:Null<Affine2D>;
	final x:Float;
	final y:Float;
	final scaleX:Float;
	final scaleY:Float;
	final rotation:Float;
	final alpha:Float;
	final visible:Bool;
};

typedef Avm2ObjectEventSnap = {
	final evType:String;
	final evBubbles:Bool;
	final evCancelable:Bool;
	final evPhase:Int;
	final evStopProp:Bool;
	final evStopImm:Bool;
	final evDefaultPrev:Bool;
	final evTarget:Avm2SnapVal;
	final evCurrentTarget:Avm2SnapVal;
};

typedef Avm2UiListenerSnap = {
	final type:String;
	final fn:Avm2SnapVal;
	final useCapture:Bool;
	final priority:Int;
};

typedef Avm2UiPeerSnap = {
	final kind:Int;
	final instName:String;
	final useFastUiTransform:Bool;
	final uiX:Float;
	final uiY:Float;
	final uiScaleX:Float;
	final uiScaleY:Float;
	final uiRotationDeg:Float;
	final uiAlpha:Float;
	final uiVisible:Bool;
	final buttonMode:Bool;
	final useHandCursor:Bool;
	final mouseEnabled:Bool;
	final mouseChildren:Bool;
	final tabEnabled:Bool;
	final tabChildren:Bool;
	final doubleClickEnabled:Bool;
	final cacheAsBitmap:Bool;
	final parentObjId:Int;
	final childObjIds:Array<Int>;
	final maskObjId:Int;
	final scrollRect:Avm2SnapVal;
	final soundTransformRec:Avm2SnapVal;
	final transformRec:Avm2SnapVal;
	final colorTransformRec:Avm2SnapVal;
	final listeners:Array<Avm2UiListenerSnap>;
	@:optional final sound:Null<{url:String, volume:Float, origin:Int, pcm:Null<SwfAvm2Pcm>}>;
	@:optional final bmd:Null<{w:Int, h:Int, transparent:Bool, rgba:Null<Bytes>}>;
	@:optional final bmp:Null<{bmdObjId:Int, smoothing:Bool}>;
	@:optional final timer:Null<{delay:Float, repeatCount:Int, currentCount:Int, running:Bool}>;
	@:optional final text:Null<{
		plain:String,
		html:String,
		color:Int,
		wordWrap:Bool,
		autoSize:String,
		type:String,
		multiline:Bool,
		selectable:Bool,
		border:Bool,
		borderColor:Int,
		background:Bool,
		backgroundColor:Int,
		embedFonts:Bool,
		selStart:Int,
		selEnd:Int,
		defFmt:Avm2SnapVal,
		curFmt:Avm2SnapVal
	}>;
	@:optional final urlLoader:Null<{dataFormat:String, data:Avm2SnapVal}>;
};

typedef Avm2UiTimerSnap = {
	final id:Int;
	final delayMs:Float;
	final elapsedMs:Float;
	final repeat:Bool;
	final repeatCount:Int;
	final currentCount:Int;
	final cancelled:Bool;
	final closure:Avm2SnapVal;
	final args:Array<Avm2SnapVal>;
	final timerObjId:Int;
};

typedef Avm2ObjectSnap = {
	final objId:Int;
	final clipUid:Int;
	final className:String;
	final isStaticContainer:Bool;
	final namedSlots:Null<Array<{sid:Int, name:String}>>;
	@:optional final namedSlotsGen:Null<Int>;
	final properties:Array<{k:String, v:Avm2SnapVal}>;
	final slots:Array<{k:Int, v:Avm2SnapVal}>;
	final listeners:Array<{fn:Avm2SnapVal, priority:Int}>;
	@:optional final frameScripts:Null<Array<{f:Int, fn:Avm2SnapVal}>>;
	@:optional final frameScriptsGen:Null<Int>;
	@:optional final getters:Null<Array<{k:String, fn:Avm2SnapVal}>>;
	@:optional final setters:Null<Array<{k:String, fn:Avm2SnapVal}>>;
	@:optional final eventState:Null<Avm2ObjectEventSnap>;
	@:optional final uiPeer:Null<Avm2UiPeerSnap>;
	@:optional final isPure:Null<Bool>;
	final display:Null<Avm2ClipDisplaySnap>;
};

typedef Avm2RecordSnap = {
	final recId:Int;
	final isShapeFast:Bool;
	@:optional final instanceOfTypeName:Null<String>;
	@:optional final evExtraTags:Null<Array<String>>;
	final entries:Array<{k:String, v:Avm2SnapVal}>;
};

typedef Avm2ArraySnap = {
	final arrId:Int;
	@:optional final denseI32:Null<Bytes>;
	@:optional final denseLen:Null<Int>;
	final items:Array<Avm2SnapVal>;
};

typedef Avm2DictSnap = {
	final dictId:Int;
	final weakKeys:Bool;
	final entries:Array<{k:Avm2SnapVal, v:Avm2SnapVal}>;
};

typedef Avm2VectorSnap = {
	final vecId:Int;
	final elemType:String;
	final fixed:Bool;
	final items:Array<Avm2SnapVal>;
};

typedef Avm2RegExpSnap = {
	final reId:Int;
	final source:String;
	final flags:String;
	final lastIndex:Int;
};

typedef Avm2ByteArraySnap = {
	final baId:Int;
	final bytes:Bytes;
	final position:Int;
	final littleEndian:Bool;
	final objectEncoding:Int;
};

typedef Avm2DateSnap = {
	final dateId:Int;
	final timeMs:Float;
};

typedef Avm2XmlNodeSnap = {
	final nt:Int;
	final val:String;
	@:optional final attrs:Null<Array<{k:String, v:String}>>;
	@:optional final kids:Null<Array<Avm2XmlNodeSnap>>;
};

typedef Avm2XmlSnap = {
	final xmlId:Int;
	final docId:Int;
	final childPath:Array<Int>;
	final attrName:Null<String>;
	final attrValue:Null<String>;
	final notificationFn:Avm2SnapVal;
	@:optional final declaredNs:Null<Array<Avm2SnapVal>>;
	final activeNsUri:String;
	final activeNsPrefix:Avm2SnapVal;
};

typedef Avm2XmlListSnap = {
	final listId:Int;
	final items:Array<Avm2SnapVal>;
};

typedef Avm2VmSnapshot = {
	final rngLow:Int;
	final rngHigh:Int;
	final logicalTick:Int;
	@:optional final amfAliases:Array<{alias:String, name:String}>;
	final logicalTickRemainder:Float;
	final nextObjId:Int;
	final nextClipUid:Int;
	@:optional final nextUiInstId:Null<Int>;
	@:optional final playbackPaused:Null<Bool>;
	@:optional final playbackExitCode:Null<Int>;
	@:optional final hasUiAddedRemovedListeners:Null<Bool>;
	@:optional final hasUiStagePresenceListeners:Null<Bool>;
	final initializedScripts:Array<Int>;
	@:optional final initMetaGen:Null<Int>;
	final initializedStatics:Array<String>;
	final objects:Array<Avm2ObjectSnap>;
	final functions:Array<Avm2FunctionSnap>;
	final records:Array<Avm2RecordSnap>;
	final arrays:Array<Avm2ArraySnap>;
	final dicts:Array<Avm2DictSnap>;
	final vectors:Array<Avm2VectorSnap>;
	final regexps:Array<Avm2RegExpSnap>;
	final byteArrays:Array<Avm2ByteArraySnap>;
	final dates:Array<Avm2DateSnap>;
	@:optional final xmlDocs:Null<Array<Avm2XmlNodeSnap>>;
	@:optional final xmls:Null<Array<Avm2XmlSnap>>;
	@:optional final xmlLists:Null<Array<Avm2XmlListSnap>>;
	@:optional final xmlSettings:Null<{
		ignoreComments:Bool,
		ignoreProcessingInstructions:Bool,
		ignoreWhitespace:Bool,
		prettyIndent:Int,
		prettyPrinting:Bool
	}>;
	@:optional final registeredFonts:Null<Array<Avm2SnapVal>>;
	@:optional final hostTokenRecords:Null<Array<{token:String, entries:Array<{k:String, v:Avm2SnapVal}>}>>;
	@:optional final hostState:Dynamic;
	@:optional final hostResources:Null<Avm2ResourceSnapshot>;
	@:optional final uiTimers:Null<{nextTimerId:Int, entries:Array<Avm2UiTimerSnap>}>;
	final domainMemoryVal:Avm2SnapVal;
	@:optional final classPrototypes:Null<Array<{className:String, entries:Array<{k:String, v:Avm2SnapVal}>}>>;
};

/**
 * Frame-boundary whole-VM snapshot capture and restoration for deterministic Rollback Netcode.
 * Uses O(1) monotonic epoch stamps (`_snapStamp` / `_snapId`) instead of O(N^2) linear scans or hash maps,
 * unboxed `SwfAvm2Record` shape preservation, unboxed dense `ArrayI32` & `Vector.<int|uint|Number>` serialization,
 * shared-DOM E4X `XML` / `XMLList` serialization, `SwfAvm2UiPeer` & `Event` state coverage, and typed `SwfAvm2ScopeEntry` encoding.
 */
class SwfAvm2Snapshot {
	static var nextSnapEpoch:Int = 1;

	public static inline function allocEpoch():Int {
		var e = nextSnapEpoch++;
		if (nextSnapEpoch <= 0)
			nextSnapEpoch = 1;
		return e;
	}

	public static function capture(runtime:SwfAvm2Runtime):Avm2VmSnapshot {
		var ctx = new CaptureContext(runtime, allocEpoch());
		return ctx.build();
	}

	static inline var RESOURCE_VERSION = 1;

	static function checkIdentity(kind:String, key:String):Void {
		if (kind == null || kind.length == 0 || key == null || key.length == 0)
			throw "Empty snapshot resource identity";
	}

	@:access(swf.avm2.SwfAvm2Runtime)
	static function captureResources(runtime:SwfAvm2Runtime):Null<Avm2ResourceSnapshot> {
		if (runtime.snapshotHost == null) return null;
		var entries:Array<Avm2ResourceIdentity> = [];
		for (binding in runtime.snapshotHost.captureResources()) {
			var owner = binding.owner;
			if (owner == null || owner.disposed || runtime.heapObjects.get(owner.objId) != owner)
				throw "Snapshot resource owner is not live in this VM";
			checkIdentity(binding.kind, binding.key);
			entries.push({ownerId: owner.objId, kind: binding.kind, key: binding.key});
		}
		entries.sort((a, b) -> {
			if (a.ownerId != b.ownerId) return a.ownerId - b.ownerId;
			if (a.kind != b.kind) return Reflect.compare(a.kind, b.kind);
			return Reflect.compare(a.key, b.key);
		});
		return {version: RESOURCE_VERSION, entries: entries};
	}

	@:access(swf.avm2.SwfAvm2Runtime)
	public static function restore(runtime:SwfAvm2Runtime, snap:Avm2VmSnapshot):Void {
		var resources = snap.hostResources;
		if (resources != null) {
			// Reject unknown formats and dangling IDs before changing any live state.
			if (resources.version != RESOURCE_VERSION || resources.entries == null)
				throw "Unsupported snapshot resource schema";
			var owners = [for (obj in snap.objects) obj.objId => true];
			for (entry in resources.entries) {
				if (!owners.exists(entry.ownerId)) throw "Unknown snapshot resource owner";
				checkIdentity(entry.kind, entry.key);
			}
		}
		if (runtime.uiContext != null)
			runtime.uiContext.stopActiveChannels();
		var ctx = new RestoreContext(runtime, snap);
		ctx.apply();
		if (resources != null && runtime.snapshotHost != null)
			runtime.snapshotHost.restoreResources([for (entry in resources.entries) {
				owner: runtime.heapObjects.get(entry.ownerId), kind: entry.kind, key: entry.key
			}]);
	}

	public static function applyClipDisplaySnap(c:SwfMovieClipInstance, d:Avm2ClipDisplaySnap):Void {
		c.restoreScriptDisplayOverrides(d.scriptBlendModeName, d.scriptFilters);
		if (d.localMatrix != null)
			c.node.setLocalMatrix({
				a: d.localMatrix.a,
				b: d.localMatrix.b,
				c: d.localMatrix.c,
				d: d.localMatrix.d,
				x: d.localMatrix.x,
				y: d.localMatrix.y
			});
		c.node.x = d.x;
		c.node.y = d.y;
		c.node.scaleX = d.scaleX;
		c.node.scaleY = d.scaleY;
		c.node.rotation = d.rotation;
		c.node.alpha = d.alpha;
		c.node.visible = d.visible;
	}
}

private class CaptureContext {
	final runtime:SwfAvm2Runtime;
	final epoch:Int;
	final seenArrays:Array<{arr:Array<Dynamic>, id:Int}> = [];
	final seenXmlRoots:Array<{root:Xml, docId:Int}> = [];

	final functionSnaps:Array<Avm2FunctionSnap> = [];
	final recordSnaps:Array<Avm2RecordSnap> = [];
	final arraySnaps:Array<Avm2ArraySnap> = [];
	final dictSnaps:Array<Avm2DictSnap> = [];
	final vectorSnaps:Array<Avm2VectorSnap> = [];
	final regexpSnaps:Array<Avm2RegExpSnap> = [];
	final byteArraySnaps:Array<Avm2ByteArraySnap> = [];
	final dateSnaps:Array<Avm2DateSnap> = [];
	final xmlDocSnaps:Array<Avm2XmlNodeSnap> = [];
	final xmlSnaps:Array<Avm2XmlSnap> = [];
	final xmlListSnaps:Array<Avm2XmlListSnap> = [];

	public function new(runtime:SwfAvm2Runtime, epoch:Int) {
		this.runtime = runtime;
		this.epoch = epoch;
	}

	static inline function isNativeHostClosure(v:Dynamic):Bool {
		if (!Std.isOfType(v, SwfAvm2Function))
			return false;
		var fn:SwfAvm2Function = cast v;
		return fn.methodIndex == null && fn.builtinId == null;
	}

	static function encodeXmlNodeTree(n:Xml):Avm2XmlNodeSnap {
		var nt:Int = switch (n.nodeType) {
			case Document: 0;
			case Element: 1;
			case PCData: 2;
			case CData: 3;
			case Comment: 4;
			case DocType: 5;
			case ProcessingInstruction: 6;
		};
		var valStr:String = switch (n.nodeType) {
			case Document: "";
			case Element: n.nodeName;
			default: n.nodeValue;
		};
		var attrs:Null<Array<{k:String, v:String}>> = null;
		if (n.nodeType == Xml.Element) {
			for (ak in n.attributes()) {
				if (attrs == null)
					attrs = [];
				attrs.push({k: ak, v: n.get(ak) ?? ""});
			}
			if (attrs != null && attrs.length > 1)
				attrs.sort((a, b) -> a.k < b.k ? -1 : (a.k > b.k ? 1 : 0));
		}
		var kids:Null<Array<Avm2XmlNodeSnap>> = null;
		if (n.nodeType == Xml.Document || n.nodeType == Xml.Element) {
			for (ch in n) {
				if (kids == null)
					kids = [];
				kids.push(encodeXmlNodeTree(ch));
			}
		}
		return {nt: nt, val: valStr, attrs: attrs, kids: kids};
	}

	function encodeUnboxedSlot(tag:Int, num:Float, obj:Dynamic):Avm2SnapVal {
		return switch (tag) {
			case SwfAvm2Value.TAG_UNDEFINED: SVUndefined;
			case SwfAvm2Value.TAG_NULL: SVNull;
			case SwfAvm2Value.TAG_BOOL: SVBool(num != 0.0);
			case SwfAvm2Value.TAG_INT: SVInt(Std.int(num));
			case SwfAvm2Value.TAG_FLOAT: SVFloat(num);
			default: encode(obj);
		};
	}

	function captureUiPeer(p:SwfAvm2UiPeer):Avm2UiPeerSnap {
		@:privateAccess {
			var childIds:Array<Int> = [];
			for (ch in p.children)
				if (ch != null && !ch.disposed)
					childIds.push(ch.objId);
			var uListeners:Array<Avm2UiListenerSnap> = [];
			if (p._listeners != null) {
				var evTypes:Array<String> = [for (et in p._listeners.keys()) et];
				if (evTypes.length > 1)
					evTypes.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
				for (et in evTypes) {
					var list = p._listeners.get(et);
					if (list != null) {
						for (le in list)
							uListeners.push({
								type: et,
								fn: encode(le.listener),
								useCapture: le.useCapture,
								priority: le.priority
							});
					}
				}
			}
			var bmdSnap:Null<{w:Int, h:Int, transparent:Bool, rgba:Null<Bytes>}> = null;
			if (p.kind == PK_BITMAP_DATA && (p.bmdWidth > 0 || p.bmdHeight > 0 || p.bmdRgba != null)) {
				var rgbaCopy:Null<Bytes> = null;
				if (p.bmdRgba != null) {
					rgbaCopy = Bytes.alloc(p.bmdRgba.length);
					rgbaCopy.blit(0, p.bmdRgba, 0, p.bmdRgba.length);
				}
				bmdSnap = {
					w: p.bmdWidth,
					h: p.bmdHeight,
					transparent: p.bmdTransparent,
					rgba: rgbaCopy
				};
			}
			var bmpSnap:Null<{bmdObjId:Int, smoothing:Bool}> = null;
			if (p.kind == PK_BITMAP) {
				bmpSnap = {
					bmdObjId: p.bitmapDataObj != null && !p.bitmapDataObj.disposed ? p.bitmapDataObj.objId : 0,
					smoothing: p.bitmapSmoothing
				};
			}
			var timerSnap:Null<{delay:Float, repeatCount:Int, currentCount:Int, running:Bool}> = null;
			if (p.kind == PK_TIMER) {
				timerSnap = {
					delay: p.timerDelay,
					repeatCount: p.timerRepeatCount,
					currentCount: p.timerCurrentCount,
					running: p.timerRunning
				};
			}
			var textSnap:Null<{
				plain:String,
				html:String,
				color:Int,
				wordWrap:Bool,
				autoSize:String,
				type:String,
				multiline:Bool,
				selectable:Bool,
				border:Bool,
				borderColor:Int,
				background:Bool,
				backgroundColor:Int,
				embedFonts:Bool,
				selStart:Int,
				selEnd:Int,
				defFmt:Avm2SnapVal,
				curFmt:Avm2SnapVal
			}> = null;
			if (p.kind == PK_TEXT) {
				textSnap = {
					plain: p.displayText != null ? p.displayText.text : p.tfPlainText,
					html: p.tfHtmlText,
					color: p.displayText != null ? p.displayText.textColor : p.tfTextColor,
					wordWrap: p.displayText != null ? p.displayText.wordWrap : p.tfWordWrap,
					autoSize: p.tfAutoSize,
					type: p.tfType,
					multiline: p.tfMultiline,
					selectable: p.tfSelectable,
					border: p.tfBorder,
					borderColor: p.tfBorderColor,
					background: p.tfBackground,
					backgroundColor: p.tfBackgroundColor,
					embedFonts: p.tfEmbedFonts,
					selStart: p.selectionStart,
					selEnd: p.selectionEnd,
					defFmt: p.defaultTextFormatRec != null ? encode(p.defaultTextFormatRec) : SVNull,
					curFmt: p.currentTextFormatRec != null ? encode(p.currentTextFormatRec) : SVNull
				};
			}
			var urlSnap:Null<{dataFormat:String, data:Avm2SnapVal}> = null;
			if (p.kind == PK_URL_LOADER) {
				urlSnap = {
					dataFormat: p.urlDataFormat,
					data: encode(p.urlData)
				};
			}
			var curX = p.uiX;
			var curY = p.uiY;
			var curSX = p.uiScaleX;
			var curSY = p.uiScaleY;
			var curRot = p.uiRotationDeg;
			var curAlpha = p.uiAlpha;
			var curVis = p.uiVisible;
			if (!p.useFastUiTransform && p.owner.clip == null) {
				var dn = p.containerNode != null ? p.containerNode : p.leafNode;
				if (dn != null) {
					curX = dn.x;
					curY = dn.y;
					curSX = dn.scaleX;
					curSY = dn.scaleY;
					curRot = dn.rotation;
					curAlpha = dn.alpha;
					curVis = dn.visible;
				}
			}
			return {
				kind: (p.kind : Int),
				instName: p.instName,
				useFastUiTransform: p.useFastUiTransform,
				uiX: curX,
				uiY: curY,
				uiScaleX: curSX,
				uiScaleY: curSY,
				uiRotationDeg: curRot,
				uiAlpha: curAlpha,
				uiVisible: curVis,
				buttonMode: p.buttonMode,
				useHandCursor: p.useHandCursor,
				mouseEnabled: p.mouseEnabled,
				mouseChildren: p.mouseChildren,
				tabEnabled: p.tabEnabled,
				tabChildren: p.tabChildren,
				doubleClickEnabled: p.doubleClickEnabled,
				cacheAsBitmap: p.cacheAsBitmap,
				parentObjId: p.parentObj != null && !p.parentObj.disposed ? p.parentObj.objId : 0,
				childObjIds: childIds,
				maskObjId: p.maskObj != null && !p.maskObj.disposed ? p.maskObj.objId : 0,
				scrollRect: p.scrollRect != null ? encode(p.scrollRect) : SVNull,
				soundTransformRec: p.soundTransformRec != null ? encode(p.soundTransformRec) : SVNull,
				transformRec: p.transformRec != null ? encode(p.transformRec) : SVNull,
				colorTransformRec: p.colorTransformRec != null ? encode(p.colorTransformRec) : SVNull,
				listeners: uListeners,
				sound: p.kind == PK_SOUND || p.kind == PK_SOUND_CHANNEL ? {
					url: p.soundUrl, volume: p.soundVolume, origin: p.originUnitIndex,
					pcm: p.pcm == null ? null : p.pcm.copy()
				} : null,
				bmd: bmdSnap,
				bmp: bmpSnap,
				timer: timerSnap,
				text: textSnap,
				urlLoader: urlSnap
			};
		}
	}

	public function build():Avm2VmSnapshot {
		@:privateAccess {
			var objSnaps:Array<Avm2ObjectSnap> = [];
			var ids:Array<Int> = [];
			for (id in runtime.heapObjects.keys())
				ids.push(id);
			ids.sort((a, b) -> a - b);

			for (id in ids) {
				var obj = runtime.heapObjects.get(id);
				if (obj == null || obj.disposed)
					continue;
				obj.syncJitDirty();
				if (!obj.isEventObject && obj._cachedSnap != null && obj._cachedSnapPure
					&& obj._cachedSnapGen == obj.dirtyGen && clipDisplayUnchanged(obj.clip, obj._cachedSnap.display)
					&& isTrivialClipUiPeer(obj.uiPeer, obj._cachedSnap.uiPeer)) {
					objSnaps.push(obj._cachedSnap);
					continue;
				}
				var isPure = !obj.isEventObject && (obj.uiPeer == null || isTrivialClipUiPeer(obj.uiPeer, null));
				var named:Null<Array<{sid:Int, name:String}>> = null;
				if (obj.slotNames != null) {
					if (obj._cachedNamedSlotsGen == obj.namedSlotsGen && obj._cachedNamedSlotsSnap != null) {
						named = cast obj._cachedNamedSlotsSnap;
					} else {
						named = [for (sid => nm in obj.slotNames) {sid: sid, name: nm}];
						obj._cachedNamedSlotsSnap = named;
						obj._cachedNamedSlotsGen = obj.namedSlotsGen;
					}
				}

				var props:Array<{k:String, v:Avm2SnapVal}> = [];
				if (obj.shape.propCount > 0) {
					var pNames = obj.shape.propNames;
					var dTags = obj.dynTags;
					var dNums = obj.dynNums;
					var dObjs = obj.dynObjs;
					for (di in 0...obj.shape.propCount) {
						var svp = encodeUnboxedSlot(dTags[di], dNums[di], dObjs[di]);
						if (!isEpochIndependent(svp)) isPure = false;
						props.push({k: pNames[di], v: svp});
					}
				}
				if (obj.hasRawMapEntries()) {
					for (k => v in obj.properties) {
						if (!obj.shape.has(k)) {
							var ev = encode(v);
							if (!isEpochIndependent(ev)) isPure = false;
							props.push({k: k, v: ev});
						}
					}
				}

				var slots:Array<{k:Int, v:Avm2SnapVal}> = [];
				var sTags = obj.slotTags;
				var sNums = obj.slotNums;
				var sObjs = obj.slotObjs;
				for (sid in 0...sTags.length) {
					var tag = sTags[sid];
					if (tag == SwfAvm2Value.TAG_UNSET)
						continue;
					var sv = encodeUnboxedSlot(tag, sNums[sid], sObjs[sid]);
					if (!isEpochIndependent(sv)) isPure = false;
					slots.push({k: sid, v: sv});
				}

				var listeners:Array<{fn:Avm2SnapVal, priority:Int}> = [];
				if (obj.hasEnterFrameListeners()) {
					isPure = false;
					for (entry in obj.enterFrameListeners)
						listeners.push({fn: encode(entry.listener), priority: entry.priority});
				}

				var fScriptsSnap:Null<Array<{f:Int, fn:Avm2SnapVal}>> = null;
				if (obj.frameScripts != null) {
					if (obj._cachedFsGen == obj.frameScriptsGen && obj._cachedFsSnap != null) {
						fScriptsSnap = cast obj._cachedFsSnap;
					} else {
						var allFsPure = true;
						for (fIdx => fsFn in obj.frameScripts) {
							if (fScriptsSnap == null) fScriptsSnap = [];
							var ef = encode(fsFn);
							if (!isEpochIndependent(ef)) { isPure = false; allFsPure = false; }
							fScriptsSnap.push({f: fIdx, fn: ef});
						}
						if (fScriptsSnap != null && fScriptsSnap.length > 1)
							fScriptsSnap.sort((a, b) -> a.f - b.f);
						if (allFsPure) {
							obj._cachedFsSnap = fScriptsSnap;
							obj._cachedFsGen = obj.frameScriptsGen;
						}
					}
				}

				var gettersSnap:Null<Array<{k:String, fn:Avm2SnapVal}>> = null;
				var settersSnap:Null<Array<{k:String, fn:Avm2SnapVal}>> = null;
				if (obj.hasInstanceAccessors) {
					var rg = obj.rawGetters();
					if (rg != null) {
						for (gk => gfn in rg) {
							if (gettersSnap == null) gettersSnap = [];
							var eg = encode(gfn);
							if (!isEpochIndependent(eg)) isPure = false;
							gettersSnap.push({k: gk, fn: eg});
						}
					}
					var rs = obj.rawSetters();
					if (rs != null) {
						for (sk => sfn in rs) {
							if (settersSnap == null) settersSnap = [];
							var es = encode(sfn);
							if (!isEpochIndependent(es)) isPure = false;
							settersSnap.push({k: sk, fn: es});
						}
					}
				}

				var evSnap:Null<Avm2ObjectEventSnap> = null;
				if (obj.isEventObject) {
					evSnap = {
						evType: obj.evType,
						evBubbles: obj.evBubbles,
						evCancelable: obj.evCancelable,
						evPhase: obj.evPhase,
						evStopProp: obj.evStopProp,
						evStopImm: obj.evStopImm,
						evDefaultPrev: obj.evDefaultPrev,
						evTarget: encode(obj.evTarget),
						evCurrentTarget: encode(obj.evCurrentTarget)
					};
				}

				var uiPeerSnap:Null<Avm2UiPeerSnap> = obj.uiPeer != null ? captureUiPeer(obj.uiPeer) : null;

				var dispSnap:Null<Avm2ClipDisplaySnap> = null;
				if (obj.clip != null) {
					var c = obj.clip;
					var overrides = c.captureScriptDisplayOverrides();
					var mat = c.node.getLocalMatrix();
					dispSnap = {
						scriptBlendModeName: overrides.scriptBlendModeName,
						scriptFilters: overrides.scriptFilters,
						localMatrix: mat == null ? null : {a: mat.a, b: mat.b, c: mat.c, d: mat.d, x: mat.x, y: mat.y},
						x: c.node.x,
						y: c.node.y,
						scaleX: c.node.scaleX,
						scaleY: c.node.scaleY,
						rotation: c.node.rotation,
						alpha: c.node.alpha,
						visible: c.node.visible
					};
				}

				var builtSnap:Avm2ObjectSnap = {
					objId: obj.objId,
					clipUid: obj.clipUid,
					className: obj.className,
					isStaticContainer: obj.isStaticContainer,
					namedSlots: named,
					namedSlotsGen: obj.slotNames != null ? obj.namedSlotsGen : 0,
					properties: props,
					slots: slots,
					listeners: listeners,
					frameScripts: fScriptsSnap,
					frameScriptsGen: obj.frameScripts != null ? obj.frameScriptsGen : 0,
					getters: gettersSnap,
					setters: settersSnap,
					eventState: evSnap,
					uiPeer: uiPeerSnap,
					isPure: isPure,
					display: dispSnap
				};
				if (isPure) {
					obj._cachedSnap = builtSnap;
					obj._cachedSnapGen = obj.dirtyGen;
					obj._cachedSnapPure = true;
				} else {
					obj._cachedSnap = null;
					obj._cachedSnapPure = false;
				}
				objSnaps.push(builtSnap);
			}

			var domMemVal = runtime.domainMemory != null ? encode(runtime.domainMemory) : SVNull;
			var protoSnaps:Null<Array<{className:String, entries:Array<{k:String, v:Avm2SnapVal}>}>> = null;
			for (cObj in runtime.classesWithPrototypes) {
				if (cObj == null || cObj.prototypeRecord == null)
					continue;
				var pRec = cObj.prototypeRecord;
				var pFast = pRec.canUseShapeFastPath();
				if (pFast ? pRec.shape.propCount == 0 : (!pRec.hasRawValues() && pRec.geomKind == SwfAvm2Record.GEOM_NONE && !pRec.isEventRecord))
					continue;
				var pEntries:Array<{k:String, v:Avm2SnapVal}> = [];
				if (pFast) {
					var pNames = pRec.shape.propNames;
					for (pi in 0...pRec.shape.propCount)
						pEntries.push({k: pNames[pi], v: encodeUnboxedSlot(pRec.getShapeTag(pi), pRec.getShapeNum(pi), pRec.getShapeObj(pi))});
				} else {
					for (pk => pv in pRec.values)
						pEntries.push({k: pk, v: encode(pv)});
				}
				if (pEntries.length > 0) {
					if (protoSnaps == null)
						protoSnaps = [];
					protoSnaps.push({className: cObj.className, entries: pEntries});
				}
			}

			var hostTokenSnaps:Null<Array<{token:String, entries:Array<{k:String, v:Avm2SnapVal}>}>> = null;
			for (tok => target in runtime.hostTokens) {
				if (!Std.isOfType(target, SwfAvm2Record))
					continue;
				var hRec:SwfAvm2Record = cast target;
				var hEntries:Array<{k:String, v:Avm2SnapVal}> = [];
				if (hRec.shape != null && hRec.shape.propCount > 0) {
					var hNames = hRec.shape.propNames;
					for (hi in 0...hRec.shape.propCount) {
						var hvTag = hRec.getShapeTag(hi);
						var hvObj = hRec.getShapeObj(hi);
						if (hvTag == SwfAvm2Value.TAG_OBJ && isNativeHostClosure(hvObj))
							continue;
						hEntries.push({k: hNames[hi], v: encodeUnboxedSlot(hvTag, hRec.getShapeNum(hi), hvObj)});
					}
				}
				var rawH = hRec.rawValues();
				if (rawH != null) {
					for (hk => hv in rawH) {
						if (isNativeHostClosure(hv))
							continue;
						hEntries.push({k: hk, v: encode(hv)});
					}
				}
				if (hEntries.length > 0) {
					if (hostTokenSnaps == null)
						hostTokenSnaps = [];
					hostTokenSnaps.push({token: tok, entries: hEntries});
				}
			}

			var hostStateSnap:Dynamic = runtime.onCaptureHostState != null ? runtime.onCaptureHostState(encode) : null;

			var fontSnaps:Null<Array<Avm2SnapVal>> = null;
			if (runtime.registeredFonts.length > 0)
				fontSnaps = [for (rf in runtime.registeredFonts) encode(rf)];

			var uiTimersSnap:Null<{nextTimerId:Int, entries:Array<Avm2UiTimerSnap>}> = null;
			if (runtime.uiContext != null) {
				var uic = runtime.uiContext;
				var tEntries:Array<Avm2UiTimerSnap> = [];
				for (t in uic.timers) {
					if (t.cancelled)
						continue;
					tEntries.push({
						id: t.id,
						delayMs: t.delayMs,
						elapsedMs: t.elapsedMs,
						repeat: t.repeat,
						repeatCount: t.repeatCount,
						currentCount: t.currentCount,
						cancelled: t.cancelled,
						closure: t.closure != null ? encode(t.closure) : SVNull,
						args: [for (a in t.args) encode(a)],
						timerObjId: t.timerObj != null && !t.timerObj.disposed ? t.timerObj.objId : 0
					});
				}
				uiTimersSnap = {nextTimerId: uic.nextTimerId, entries: tEntries};
			}

			var xmlSettingsSnap = SwfAvm2Xml.captureRuntimeSettings(runtime);

			return {
				rngLow: runtime.rngLow,
				rngHigh: runtime.rngHigh,
				logicalTick: runtime.logicalTick,
				amfAliases: [for (alias => name in runtime.amfAliases) {alias: alias, name: name}],
				logicalTickRemainder: runtime.logicalTickRemainder,
				nextObjId: runtime.nextObjId,
				nextClipUid: runtime.nextClipUid,
				nextUiInstId: runtime.nextUiInstId,
				playbackPaused: runtime.playback.paused,
				playbackExitCode: runtime.playback.exitCode,
				hasUiAddedRemovedListeners: runtime.hasUiAddedRemovedListeners,
				hasUiStagePresenceListeners: runtime.hasUiStagePresenceListeners,
				initMetaGen: runtime.initMetaGen,
				initializedScripts: {
					if (runtime._snapInitGen != runtime.initMetaGen || runtime._snapScriptsCache == null) {
						runtime._snapScriptsCache = [for (sid => done in runtime.initializedScripts) if (done) sid];
						runtime._snapStaticsCache = [for (cname in runtime.classStatics.keys()) cname];
						runtime._snapInitGen = runtime.initMetaGen;
					}
					runtime._snapScriptsCache;
				},
				initializedStatics: runtime._snapStaticsCache,
				objects: objSnaps,
				functions: functionSnaps,
				records: recordSnaps,
				arrays: arraySnaps,
				dicts: dictSnaps,
				vectors: vectorSnaps,
				regexps: regexpSnaps,
				byteArrays: byteArraySnaps,
				dates: dateSnaps,
				xmlDocs: xmlDocSnaps.length > 0 ? xmlDocSnaps : null,
				xmls: xmlSnaps.length > 0 ? xmlSnaps : null,
				xmlLists: xmlListSnaps.length > 0 ? xmlListSnaps : null,
				xmlSettings: xmlSettingsSnap,
				registeredFonts: fontSnaps,
				hostTokenRecords: hostTokenSnaps,
				hostState: hostStateSnap,
				hostResources: SwfAvm2Snapshot.captureResources(runtime),
				uiTimers: uiTimersSnap,
				domainMemoryVal: domMemVal,
				classPrototypes: protoSnaps
			};
		}
	}

	static inline function isEpochIndependent(sv:Avm2SnapVal):Bool {
		return switch (sv) {
			case SVUndefined, SVNull, SVBool(_), SVInt(_), SVFloat(_), SVString(_), SVObjectRef(_), SVVectorType(_), SVClassRef(_), SVAssetRef(_), SVDisplayShapeRef(_, _), SVHostToken(_), SVBoundMethod(_, _, _):
				true;
			default:
				false;
		};
	}

	public static function isTrivialClipUiPeer(p:Null<SwfAvm2UiPeer>, ups:Null<Avm2UiPeerSnap>):Bool {
		if (p == null) return ups == null;
		@:privateAccess {
			if (p.owner == null || p.owner.clip == null || (p.kind : Int) > (PK_CONTAINER : Int)) return false;
			if (p.useFastUiTransform || p.parentObj != null || p.children.length != 0 || p.maskObj != null) return false;
			if (p.scrollRect != null || p.soundTransformRec != null || p.transformRec != null || p.colorTransformRec != null) return false;
			if (p._listeners != null && p._listeners.keys().hasNext()) return false;
			if (ups == null) return true;
			return ups.kind == (p.kind : Int) && !ups.useFastUiTransform
				&& ups.parentObjId == 0 && ups.childObjIds.length == 0 && ups.maskObjId == 0 && ups.listeners.length == 0
				&& ups.scrollRect == SVNull && ups.soundTransformRec == SVNull && ups.transformRec == SVNull && ups.colorTransformRec == SVNull
				&& p.instName == ups.instName && p.buttonMode == ups.buttonMode && p.useHandCursor == ups.useHandCursor
				&& p.mouseEnabled == ups.mouseEnabled && p.mouseChildren == ups.mouseChildren
				&& p.tabEnabled == ups.tabEnabled && p.tabChildren == ups.tabChildren
				&& p.doubleClickEnabled == ups.doubleClickEnabled && p.cacheAsBitmap == ups.cacheAsBitmap;
		}
	}

	public static function clipDisplayUnchanged(c:Null<SwfMovieClipInstance>, d:Null<Avm2ClipDisplaySnap>):Bool {
		if (c == null) return d == null;
		if (d == null) return false;
		if (@:privateAccess c.scriptFiltersSet || d.scriptFilters != null) return false;
		if (@:privateAccess c.scriptBlendModeName != d.scriptBlendModeName) return false;
		if (c.node.x != d.x || c.node.y != d.y || c.node.scaleX != d.scaleX || c.node.scaleY != d.scaleY
			|| c.node.rotation != d.rotation || c.node.alpha != d.alpha || c.node.visible != d.visible)
			return false;
		var mat = c.node.getLocalMatrix();
		if (mat == null) return d.localMatrix == null;
		if (d.localMatrix == null) return false;
		return mat.a == d.localMatrix.a && mat.b == d.localMatrix.b && mat.c == d.localMatrix.c
			&& mat.d == d.localMatrix.d && mat.x == d.localMatrix.x && mat.y == d.localMatrix.y;
	}

	function encodeXmlRootDoc(root:Xml):Int {
		for (pair in seenXmlRoots)
			if (pair.root == root)
				return pair.docId;
		var docId = xmlDocSnaps.length;
		seenXmlRoots.push({root: root, docId: docId});
		xmlDocSnaps.push(encodeXmlNodeTree(root));
		return docId;
	}

	function encode(v:Dynamic):Avm2SnapVal {
		if (v == null)
			return SVNull;
		if (SwfAvm2Undefined.is(v))
			return SVUndefined;
		if (Std.isOfType(v, SwfAvm2Function)) {
			var fn:SwfAvm2Function = cast v;
			if (fn.builtinId == null && fn.owner != null && fn.owner.objId > 0 && fn.methodIndex != null && fn.capturedScopes.length == 0 && @:privateAccess fn.nativeCall == null)
				return SVBoundMethod(fn.owner.objId, fn.unitIndex, fn.methodIndex);
			if (fn._snapStamp == epoch)
				return SVFunctionRef(fn._snapId);
			var id = functionSnaps.length + 1;
			fn._snapStamp = epoch;
			fn._snapId = id;
			var ownerId = fn.owner != null ? fn.owner.objId : 0;
			var cScopes = fn.capturedScopes;
			var scopes:Array<Avm2SnapVal> = [];
			functionSnaps.push({
				fnId: id,
				unitIndex: fn.unitIndex,
				methodIndex: fn.methodIndex,
				ownerObjId: ownerId,
				scopeVals: scopes,
				builtinId: fn.builtinId
			});
			for (i in 0...cScopes.length) {
				var sc = cScopes[i];
				scopes.push(SVScopeEntry(encode(sc.value), sc.isWith));
			}
			return SVFunctionRef(id);
		}
		if (Std.isOfType(v, SwfAvm2ScopeEntry)) {
			var se:SwfAvm2ScopeEntry = cast v;
			return SVScopeEntry(encode(se.value), se.isWith);
		}
		if (Std.isOfType(v, SwfAvm2Object)) {
			return SVObjectRef((cast v : SwfAvm2Object).objId);
		}
		if (Std.isOfType(v, Int))
			return SVInt(cast v);
		if (Std.isOfType(v, Float))
			return SVFloat(cast v);
		if (Std.isOfType(v, String))
			return SVString(cast v);
		if (Std.isOfType(v, Bool))
			return SVBool(cast v);
		if (Std.isOfType(v, SwfAvm2DisplayRef)) {
			var dref:SwfAvm2DisplayRef = cast v;
			if (dref.ownerObjId > 0 && dref.shapeName != null)
				return SVDisplayShapeRef(dref.ownerObjId, dref.shapeName);
		}
		if (Std.isOfType(v, SwfAvm2Record)) {
			var rec:SwfAvm2Record = cast v;
			if (rec.hostToken != null)
				return SVHostToken(rec.hostToken);
			if (rec._snapStamp == epoch)
				return SVRecordRef(rec._snapId);
			var id = recordSnaps.length + 1;
			rec._snapStamp = epoch;
			rec._snapId = id;
			var entries:Array<{k:String, v:Avm2SnapVal}> = [];
			var fastShape = rec.canUseShapeFastPath();
			var extraTagsCopy = rec.evExtraTags != null ? rec.evExtraTags.copy() : null;
			recordSnaps.push({
				recId: id,
				isShapeFast: fastShape,
				instanceOfTypeName: rec.instanceOfTypeName,
				evExtraTags: extraTagsCopy,
				entries: entries
			});
			if (fastShape) {
				var pCount = rec.shape.propCount;
				var pNames = rec.shape.propNames;
				for (si in 0...pCount)
					entries.push({k: pNames[si], v: encodeUnboxedSlot(rec.getShapeTag(si), rec.getShapeNum(si), rec.getShapeObj(si))});
			} else {
				if (rec.geomKind != SwfAvm2Record.GEOM_NONE)
					SwfAvm2Geometry.syncToValues(rec);
				if (rec.isEventRecord)
					rec.syncEventToValues();
				if (rec.hasRawValues() || rec.geomKind != SwfAvm2Record.GEOM_NONE || rec.isEventRecord) {
					for (k => item in rec.values)
						entries.push({k: k, v: encode(item)});
				}
			}
			return SVRecordRef(id);
		}
		if (Std.isOfType(v, SwfAvm2Class)) {
			return SVClassRef((cast v : SwfAvm2Class).className);
		}
		if (Std.isOfType(v, SwfAvm2Asset)) {
			return SVAssetRef((cast v : SwfAvm2Asset).className);
		}
		if (Std.isOfType(v, SwfFilterSpec)) {
			return SVFilterSpec(SwfFilterSpecOps.copyList([cast v])[0]);
		}
		if (Std.isOfType(v, SwfAvm2Vector)) {
			var vec:SwfAvm2Vector = cast v;
			if (vec._snapStamp == epoch)
				return SVVectorRef(vec._snapId);
			var id = vectorSnaps.length + 1;
			vec._snapStamp = epoch;
			vec._snapId = id;
			var items:Array<Avm2SnapVal> = [];
			vectorSnaps.push({vecId: id, elemType: vec.elementTypeName, fixed: vec.fixed, items: items});
			if (vec.isIntVec) {
				var ii = vec.intItems;
				items.resize(ii.length);
				for (i in 0...ii.length)
					items[i] = SVInt(ii[i]);
			} else if (vec.isScalarNumericVec) {
				var fi = vec.floatItems;
				items.resize(fi.length);
				for (i in 0...fi.length)
					items[i] = SVFloat(fi[i]);
			} else {
				var oi = @:privateAccess vec._objItems;
				items.resize(oi.length);
				for (i in 0...oi.length)
					items[i] = encode(oi[i]);
			}
			return SVVectorRef(id);
		}
		if (Std.isOfType(v, SwfAvm2Dictionary)) {
			var dict:SwfAvm2Dictionary = cast v;
			if (dict._snapStamp == epoch)
				return SVDictRef(dict._snapId);
			var id = dictSnaps.length + 1;
			dict._snapStamp = epoch;
			dict._snapId = id;
			var entries:Array<{k:Avm2SnapVal, v:Avm2SnapVal}> = [];
			dictSnaps.push({dictId: id, weakKeys: dict.weakKeys, entries: entries});
			for (i in 0...dict.keysList.length)
				entries.push({k: encode(dict.keysList[i]), v: encode(dict.valueAt(i))});
			return SVDictRef(id);
		}
		if (Std.isOfType(v, SwfAvm2VectorType)) {
			return SVVectorType((cast v : SwfAvm2VectorType).elementTypeName);
		}
		if (Std.isOfType(v, SwfAvm2RegExp)) {
			var re:SwfAvm2RegExp = cast v;
			if (re._snapStamp == epoch)
				return SVRegExpRef(re._snapId);
			var id = regexpSnaps.length + 1;
			re._snapStamp = epoch;
			re._snapId = id;
			regexpSnaps.push({reId: id, source: re.source, flags: re.flags, lastIndex: re.lastIndex});
			return SVRegExpRef(id);
		}
		if (Std.isOfType(v, SwfAvm2ByteArray)) {
			var ba:SwfAvm2ByteArray = cast v;
			if (ba._snapStamp == epoch)
				return SVByteArrayRef(ba._snapId);
			var id = byteArraySnaps.length + 1;
			ba._snapStamp = epoch;
			ba._snapId = id;
			byteArraySnaps.push({
				baId: id,
				bytes: ba.toExactBytes(),
				position: ba.position,
				littleEndian: ba.littleEndian,
				objectEncoding: ba.objectEncoding
			});
			return SVByteArrayRef(id);
		}
		if (Std.isOfType(v, SwfAvm2Date)) {
			var dt:SwfAvm2Date = cast v;
			if (dt._snapStamp == epoch)
				return SVDateRef(dt._snapId);
			var id = dateSnaps.length + 1;
			dt._snapStamp = epoch;
			dt._snapId = id;
			dateSnaps.push({dateId: id, timeMs: dt.timeMs});
			return SVDateRef(id);
		}
		if (Std.isOfType(v, SwfAvm2Xml)) {
			var x:SwfAvm2Xml = cast v;
			if (x._snapStamp == epoch)
				return SVXmlRef(x._snapId);
			var id = xmlSnaps.length + 1;
			x._snapStamp = epoch;
			x._snapId = id;
			var docId = -1;
			var path:Array<Int> = [];
			if (x.node != null) {
				var cur = x.node;
				var rev:Array<Int> = [];
				while (cur.parent != null) {
					var ci = 0;
					for (ch in cur.parent) {
						if (ch == cur)
							break;
						ci++;
					}
					rev.push(ci);
					cur = cur.parent;
				}
				var ri = rev.length - 1;
				while (ri >= 0) {
					path.push(rev[ri]);
					ri--;
				}
				docId = encodeXmlRootDoc(cur);
			}
			@:privateAccess {
				var nsVals:Null<Array<Avm2SnapVal>> = null;
				if (x.declaredNs != null)
					nsVals = [];
				var notifVal = x.notificationFn != null ? encode(x.notificationFn) : SVNull;
				var prefVal = encode(x.activeNsPrefix);
				xmlSnaps.push({
					xmlId: id,
					docId: docId,
					childPath: path,
					attrName: x.attrName,
					attrValue: x.attrName != null && x.node != null && x.node.nodeType == Xml.Element
						? (x.node.get(x.attrName) ?? x.attrValue) : x.attrValue,
					notificationFn: notifVal,
					declaredNs: nsVals,
					activeNsUri: x.activeNsUri,
					activeNsPrefix: prefVal
				});
				if (nsVals != null && x.declaredNs != null) {
					for (ns in x.declaredNs)
						nsVals.push(encode(ns));
				}
			}
			return SVXmlRef(id);
		}
		if (Std.isOfType(v, SwfAvm2XmlList)) {
			var xl:SwfAvm2XmlList = cast v;
			if (xl._snapStamp == epoch)
				return SVXmlListRef(xl._snapId);
			var id = xmlListSnaps.length + 1;
			xl._snapStamp = epoch;
			xl._snapId = id;
			var xItems:Array<Avm2SnapVal> = [];
			xmlListSnaps.push({listId: id, items: xItems});
			for (it in xl.items)
				xItems.push(encode(it));
			return SVXmlListRef(id);
		}
		if (Std.isOfType(v, Array)) {
			var arr:Array<Dynamic> = cast v;
			for (pair in seenArrays)
				if (pair.arr == arr)
					return SVArrayRef(pair.id);
			var id = seenArrays.length + 1;
			seenArrays.push({arr: arr, id: id});
			#if hl
			var ai = Std.isOfType(v, hl.types.ArrayDyn) ? SwfAvm2Array.asDenseI32(arr) : null;
			if (ai != null) {
				var len = arr.length;
				var byteLen = len << 2;
				var denseCopy = Bytes.alloc(byteLen);
				if (byteLen > 0)
					(denseCopy.getData() : hl.Bytes).blit(0, SwfAvm2Array.rawBytes(ai), 0, byteLen);
				arraySnaps.push({arrId: id, denseI32: denseCopy, denseLen: len, items: []});
				return SVArrayRef(id);
			}
			#end
			var items:Array<Avm2SnapVal> = [];
			arraySnaps.push({arrId: id, denseI32: null, denseLen: null, items: items});
			for (item in arr)
				items.push(encode(item));
			return SVArrayRef(id);
		}
		if (Reflect.isObject(v) && Reflect.hasField(v, "value") && Reflect.hasField(v, "isWith")) {
			return SVScopeEntry(encode(Reflect.field(v, "value")), Reflect.field(v, "isWith") == true);
		}
		if (runtime.onEncodeHostObject != null) {
			var hTok = runtime.onEncodeHostObject(v);
			if (hTok != null)
				return SVHostToken(hTok);
		}
		return SVNull;
	}
}

private class RestoreContext {
	final runtime:SwfAvm2Runtime;
	final snap:Avm2VmSnapshot;
	final restoredFunctions:Array<SwfAvm2Function> = [];
	final restoredRecords:Array<SwfAvm2Record> = [];
	final restoredArrays:Array<Array<Dynamic>> = [];
	final restoredDicts:Array<SwfAvm2Dictionary> = [];
	final restoredVectors:Array<SwfAvm2Vector> = [];
	final restoredRegExps:Array<SwfAvm2RegExp> = [];
	final restoredByteArrays:Array<SwfAvm2ByteArray> = [];
	final restoredDates:Array<SwfAvm2Date> = [];
	final restoredXmlDocs:Array<Xml> = [];
	final restoredXmls:Array<SwfAvm2Xml> = [];
	final restoredXmlLists:Array<SwfAvm2XmlList> = [];

	public function new(runtime:SwfAvm2Runtime, snap:Avm2VmSnapshot) {
		this.runtime = runtime;
		this.snap = snap;
	}

	static inline function isNativeHostClosure(v:Dynamic):Bool {
		if (!Std.isOfType(v, SwfAvm2Function))
			return false;
		var fn:SwfAvm2Function = cast v;
		return fn.methodIndex == null && fn.builtinId == null;
	}

	static function decodeXmlNodeTree(s:Avm2XmlNodeSnap):Xml {
		var node:Xml = switch (s.nt) {
			case 0: Xml.createDocument();
			case 1: Xml.createElement(s.val);
			case 2: Xml.createPCData(s.val);
			case 3: Xml.createCData(s.val);
			case 4: Xml.createComment(s.val);
			case 5: Xml.createDocType(s.val);
			case 6: Xml.createProcessingInstruction(s.val);
			default: Xml.createElement(s.val);
		};
		if (s.attrs != null && s.nt == 1) {
			for (a in s.attrs)
				node.set(a.k, a.v);
		}
		if (s.kids != null && (s.nt == 0 || s.nt == 1)) {
			for (ks in s.kids)
				node.addChild(decodeXmlNodeTree(ks));
		}
		return node;
	}

	function restoreUiPeerState(obj:SwfAvm2Object, ups:Avm2UiPeerSnap):Void {
		@:privateAccess {
			var pKind:UiPeerKind = cast ups.kind;
			var p = obj.uiPeer;
			if (p != null && p.kind != pKind) {
				p.dispose();
				obj.uiPeer = null;
				p = null;
			}
			if (p == null) {
				p = new SwfAvm2UiPeer(runtime.uiContext, obj, pKind);
				obj.uiPeer = p;
			}
			p.instName = ups.instName;
			p.useFastUiTransform = ups.useFastUiTransform;
			p.uiX = ups.uiX;
			p.uiY = ups.uiY;
			p.uiScaleX = ups.uiScaleX;
			p.uiScaleY = ups.uiScaleY;
			p.uiRotationDeg = ups.uiRotationDeg;
			p.uiAlpha = ups.uiAlpha;
			p.uiVisible = ups.uiVisible;
			p.buttonMode = ups.buttonMode;
			p.useHandCursor = ups.useHandCursor;
			p.mouseEnabled = ups.mouseEnabled;
			p.mouseChildren = ups.mouseChildren;
			p.tabEnabled = ups.tabEnabled;
			p.tabChildren = ups.tabChildren;
			p.doubleClickEnabled = ups.doubleClickEnabled;
			p.cacheAsBitmap = ups.cacheAsBitmap;
			if (obj.clip == null) {
				var dn = p.containerNode != null ? p.containerNode : p.leafNode;
				if (dn != null) {
					if (p.useFastUiTransform) {
						p.flushOwnTransform();
					} else {
						dn.x = ups.uiX;
						dn.y = ups.uiY;
						dn.scaleX = ups.uiScaleX;
						dn.scaleY = ups.uiScaleY;
						dn.rotation = ups.uiRotationDeg;
						dn.alpha = ups.uiAlpha;
						dn.visible = ups.uiVisible;
					}
				}
			}
			p.maskObj = ups.maskObjId > 0 ? runtime.heapObjects.get(ups.maskObjId) : null;
			p.scrollRect = Std.downcast(decode(ups.scrollRect), SwfAvm2Record);
			p.soundTransformRec = Std.downcast(decode(ups.soundTransformRec), SwfAvm2Record);
			p.transformRec = Std.downcast(decode(ups.transformRec), SwfAvm2Record);
			p.colorTransformRec = Std.downcast(decode(ups.colorTransformRec), SwfAvm2Record);

			if (p._listeners != null)
				p._listeners.clear();
			p._listenerMutGen++;
			p._cachedEvList = null;
			p._cachedEvGen = -1;
			p.hasOwnStageListeners = false;
			if (ups.listeners.length > 0) {
				if (p._listeners == null)
					p._listeners = new Map();
				for (ls in ups.listeners) {
					var lfn = Std.downcast(decode(ls.fn), SwfAvm2Function);
					if (lfn == null)
						continue;
					var list = p._listeners.get(ls.type);
					if (list == null) {
						list = [];
						p._listeners.set(ls.type, list);
					}
					list.push({listener: lfn, useCapture: ls.useCapture, priority: ls.priority});
					if (ls.type == "addedToStage" || ls.type == "removedFromStage")
						p.hasOwnStageListeners = true;
					if (ls.type == "enterFrame" && p.ctx != null && p.ctx.enterFramePeers.indexOf(p) < 0)
						p.ctx.enterFramePeers.push(p);
				}
			}

			if (ups.sound != null) {
				p.soundUrl = ups.sound.url;
				p.soundVolume = ups.sound.volume;
				p.originUnitIndex = ups.sound.origin;
				p.pcm = ups.sound.pcm == null ? null : ups.sound.pcm.copy();
			}
			if (ups.bmd != null && pKind == PK_BITMAP_DATA) {
				if (ups.bmd.rgba != null && ups.bmd.w > 0 && ups.bmd.h > 0) {
					var bCopy = Bytes.alloc(ups.bmd.rgba.length);
					bCopy.blit(0, ups.bmd.rgba, 0, ups.bmd.rgba.length);
					p.bmdTransparent = ups.bmd.transparent;
					p.initBitmapDataRgba(ups.bmd.w, ups.bmd.h, bCopy);
				} else {
					p.bmdWidth = ups.bmd.w;
					p.bmdHeight = ups.bmd.h;
					p.bmdTransparent = ups.bmd.transparent;
					p.bmdRgba = null;
				}
			}
			if (ups.timer != null && pKind == PK_TIMER) {
				p.timerDelay = ups.timer.delay;
				p.timerRepeatCount = ups.timer.repeatCount;
				p.timerCurrentCount = ups.timer.currentCount;
				p.timerRunning = ups.timer.running;
			}
			if (ups.text != null && pKind == PK_TEXT) {
				p.tfPlainText = ups.text.plain;
				p.tfHtmlText = ups.text.html;
				p.tfTextColor = ups.text.color;
				p.tfWordWrap = ups.text.wordWrap;
				p.tfAutoSize = ups.text.autoSize;
				p.tfType = ups.text.type;
				p.tfMultiline = ups.text.multiline;
				p.tfSelectable = ups.text.selectable;
				p.tfBorder = ups.text.border;
				p.tfBorderColor = ups.text.borderColor;
				p.tfBackground = ups.text.background;
				p.tfBackgroundColor = ups.text.backgroundColor;
				p.tfEmbedFonts = ups.text.embedFonts;
				p.selectionStart = ups.text.selStart;
				p.selectionEnd = ups.text.selEnd;
				p.defaultTextFormatRec = Std.downcast(decode(ups.text.defFmt), SwfAvm2Record);
				p.currentTextFormatRec = Std.downcast(decode(ups.text.curFmt), SwfAvm2Record);
				if (p.displayText != null) {
					p.displayText.textColor = ups.text.color;
					p.displayText.wordWrap = ups.text.wordWrap;
					if (ups.text.html != "")
						p.applyHtmlText(ups.text.html);
					else
						p.displayText.text = ups.text.plain;
				}
			}
			if (ups.urlLoader != null && pKind == PK_URL_LOADER) {
				p.urlDataFormat = ups.urlLoader.dataFormat;
				p.urlData = decode(ups.urlLoader.data);
			}
		}
	}

	public function apply():Void {
		@:privateAccess {
			runtime.rngLow = snap.rngLow;
			runtime.rngHigh = snap.rngHigh;
			runtime.logicalTick = snap.logicalTick;
			runtime.amfAliases.clear();
			if (snap.amfAliases != null)
				for (item in snap.amfAliases) runtime.amfAliases.set(item.alias, item.name);
			runtime.logicalTickRemainder = snap.logicalTickRemainder;
			runtime.nextObjId = snap.nextObjId;
			runtime.nextClipUid = snap.nextClipUid;
			if (snap.nextUiInstId != null)
				runtime.nextUiInstId = snap.nextUiInstId;
			if (snap.playbackPaused != null)
				runtime.playback.paused = snap.playbackPaused;
			runtime.playback.exitCode = snap.playbackExitCode;
			if (snap.hasUiAddedRemovedListeners != null)
				runtime.hasUiAddedRemovedListeners = snap.hasUiAddedRemovedListeners;
			if (snap.hasUiStagePresenceListeners != null)
				runtime.hasUiStagePresenceListeners = snap.hasUiStagePresenceListeners;
			runtime.allocsSinceGc = 0;
			runtime.refMutatedSinceGc = false;

			SwfAvm2Xml.restoreRuntimeSettings(runtime, snap.xmlSettings);

			var sameInitMeta = snap.initMetaGen != null && snap.initMetaGen == runtime.initMetaGen;
			if (!sameInitMeta) {
				runtime.initializedScripts.clear();
				for (sid in snap.initializedScripts)
					runtime.initializedScripts.set(sid, true);
			}

			var validEpoch = SwfAvm2Snapshot.allocEpoch();
			for (os in snap.objects) {
				var live = runtime.heapObjects.get(os.objId);
				if (live != null)
					live._snapValidEpoch = validEpoch;
			}

			var toRemove:Null<Array<Int>> = null;
			for (id => existing in runtime.heapObjects) {
				if (existing == null || existing._snapValidEpoch != validEpoch) {
					if (existing != null) {
						if (existing.clip != null && runtime.peers.get(existing.clip) == existing) {
							SwfAvm2TimelineHost.unbindClipPeerSlot(runtime, existing.clip, existing);
							runtime.liveClips--;
						}
						var deadUid = existing.clipUid;
						if (deadUid > 0) {
							runtime.peersByClipUid.remove(deadUid);
							runtime.clipsByUid.remove(deadUid);
							if (runtime.onPeerDisposed != null)
								runtime.onPeerDisposed(existing);
						}
						existing.dispose();
					}
					if (toRemove == null) toRemove = [];
					toRemove.push(id);
				}
			}
			if (toRemove != null) {
				for (id in toRemove) {
					runtime.heapObjects.remove(id);
					runtime.hostRoots.remove(id);
				}
			}

			var anyObjRecreated = toRemove != null;
			for (os in snap.objects) {
				var obj = runtime.heapObjects.get(os.objId);
				var liveClip = os.clipUid > 0 ? runtime.clipsByUid.get(os.clipUid) : null;
				if (liveClip != null && @:privateAccess liveClip.disposed) {
					liveClip = null;
					runtime.clipsByUid.remove(os.clipUid);
				}
				if (obj == null || obj.disposed) {
					anyObjRecreated = true;
					var cInfo = runtime.module.classesByName.get(os.className);
					obj = new SwfAvm2Object(runtime, liveClip, runtime.symbolForClass(os.className), os.className, cInfo, os.isStaticContainer);
					obj.objId = os.objId;
					obj.clipUid = os.clipUid;
					runtime.heapObjects.set(os.objId, obj);
					if (os.clipUid > 0)
						runtime.peersByClipUid.set(os.clipUid, obj);
					if (liveClip != null) {
						if (!runtime.peers.exists(liveClip))
							runtime.liveClips++;
						SwfAvm2TimelineHost.bindClipPeerSlot(runtime, liveClip, obj);
					}
				} else if (os.clipUid > 0) {
					runtime.peersByClipUid.set(os.clipUid, obj);
					if (liveClip != null && obj.clip != liveClip) {
						if (obj.clip != null && runtime.peers.get(obj.clip) == obj) {
							SwfAvm2TimelineHost.unbindClipPeerSlot(runtime, obj.clip, obj);
							runtime.liveClips--;
						}
						obj.clip = liveClip;
						if (!runtime.peers.exists(liveClip))
							runtime.liveClips++;
						SwfAvm2TimelineHost.bindClipPeerSlot(runtime, liveClip, obj);
					}
				}
				if (os.namedSlots != null) {
					if (!(os.namedSlotsGen != null && os.namedSlotsGen > 0 && os.namedSlotsGen == obj.namedSlotsGen && obj.slotNames != null)) {
						var slotMap:Map<Int, String> = new Map();
						for (pair in os.namedSlots)
							slotMap.set(pair.sid, pair.name);
						obj.bindNamedSlots(slotMap);
						if (os.namedSlotsGen != null && os.namedSlotsGen > 0)
							obj.namedSlotsGen = os.namedSlotsGen;
					}
				} else if (obj.slotNames != null || obj.nameSlots != null) {
					obj.clearNamedSlots();
				}
				if (os.isStaticContainer && (!sameInitMeta || anyObjRecreated))
					runtime.classStatics.set(os.className, obj);
			}

			if (!sameInitMeta) {
				var validStatics:Map<String, Bool> = new Map();
				for (cn in snap.initializedStatics)
					validStatics.set(cn, true);
				var staleStatics:Array<String> = [];
				for (cn in runtime.classStatics.keys())
					if (!validStatics.exists(cn))
						staleStatics.push(cn);
				for (cn in staleStatics)
					runtime.classStatics.remove(cn);
				runtime.initMetaGen = snap.initMetaGen != null ? snap.initMetaGen : (runtime.initMetaGen + 1);
			}

			restoredFunctions.resize(snap.functions.length + 1);
			for (fs in snap.functions) {
				var owner = fs.ownerObjId > 0 ? runtime.heapObjects.get(fs.ownerObjId) : null;
				var fn:SwfAvm2Function;
				if (fs.builtinId != null)
					fn = runtime.rebuildBuiltinFunction(owner, fs.builtinId);
				else if (owner != null && fs.methodIndex != null && fs.scopeVals.length == 0)
					fn = owner.boundMethodForIndex(fs.unitIndex, fs.methodIndex);
				else
					fn = new SwfAvm2Function(runtime, owner, fs.methodIndex, null, fs.unitIndex, null, null);
				restoredFunctions[fs.fnId] = fn;
			}
			restoredRecords.resize(snap.records.length + 1);
			for (rs in snap.records)
				restoredRecords[rs.recId] = new SwfAvm2Record();
			restoredArrays.resize(snap.arrays.length + 1);
			for (as in snap.arrays) {
				if (as.denseI32 != null && as.denseLen != null) {
					var dArr = SwfAvm2Array.allocDenseInts(as.denseLen);
					#if hl
					var ai = SwfAvm2Array.asDenseI32(dArr);
					if (ai != null && as.denseLen > 0)
						SwfAvm2Array.rawBytes(ai).blit(0, (as.denseI32.getData() : hl.Bytes), 0, as.denseLen << 2);
					#else
					for (di in 0...as.denseLen)
						dArr[di] = as.denseI32.getInt32(di << 2);
					#end
					restoredArrays[as.arrId] = dArr;
				} else {
					restoredArrays[as.arrId] = [];
				}
			}
			restoredDicts.resize(snap.dicts.length + 1);
			for (ds in snap.dicts)
				restoredDicts[ds.dictId] = new SwfAvm2Dictionary(ds.weakKeys);
			restoredVectors.resize(snap.vectors.length + 1);
			for (vs in snap.vectors)
				restoredVectors[vs.vecId] = new SwfAvm2Vector(runtime, vs.elemType, 0, false);
			restoredRegExps.resize(snap.regexps.length + 1);
			for (res in snap.regexps) {
				var re = new SwfAvm2RegExp(res.source, res.flags);
				re.lastIndex = res.lastIndex;
				restoredRegExps[res.reId] = re;
			}
			restoredByteArrays.resize(snap.byteArrays.length + 1);
			for (bas in snap.byteArrays) {
				var ba = SwfAvm2ByteArray.fromBytes(runtime, bas.bytes);
				ba.position = bas.position;
				ba.littleEndian = bas.littleEndian;
				ba.objectEncoding = bas.objectEncoding;
				restoredByteArrays[bas.baId] = ba;
			}
			restoredDates.resize(snap.dates.length + 1);
			for (dts in snap.dates) {
				var dt = new SwfAvm2Date(runtime, [0.0]);
				dt.timeMs = dts.timeMs;
				restoredDates[dts.dateId] = dt;
			}
			if (snap.xmlDocs != null) {
				restoredXmlDocs.resize(snap.xmlDocs.length);
				for (di in 0...snap.xmlDocs.length)
					restoredXmlDocs[di] = decodeXmlNodeTree(snap.xmlDocs[di]);
			}
			if (snap.xmls != null) {
				restoredXmls.resize(snap.xmls.length + 1);
				for (xs in snap.xmls) {
					var targetNode:Null<Xml> = null;
					if (xs.docId >= 0 && xs.docId < restoredXmlDocs.length) {
						targetNode = restoredXmlDocs[xs.docId];
						for (stepIdx in xs.childPath) {
							if (targetNode == null)
								break;
							var ci = 0;
							var found:Null<Xml> = null;
							for (ch in targetNode) {
								if (ci == stepIdx) {
									found = ch;
									break;
								}
								ci++;
							}
							targetNode = found;
						}
					}
					restoredXmls[xs.xmlId] = new SwfAvm2Xml(targetNode, xs.attrName, xs.attrValue);
				}
			}
			if (snap.xmlLists != null) {
				restoredXmlLists.resize(snap.xmlLists.length + 1);
				for (xls in snap.xmlLists)
					restoredXmlLists[xls.listId] = new SwfAvm2XmlList([]);
			}

			for (fs in snap.functions) {
				if (fs.builtinId == null && !(fs.ownerObjId > 0 && fs.methodIndex != null && fs.scopeVals.length == 0)) {
					var fn = restoredFunctions[fs.fnId];
					if (fn != null) {
						fn.capturedScopes.resize(fs.scopeVals.length);
						for (i in 0...fs.scopeVals.length)
							fn.capturedScopes[i] = SwfAvm2Function.toScopeEntry(decode(fs.scopeVals[i]));
					}
				}
			}

			if (snap.xmls != null) {
				for (xs in snap.xmls) {
					var xObj = restoredXmls[xs.xmlId];
					if (xObj == null)
						continue;
					xObj.notificationFn = Std.downcast(decode(xs.notificationFn), SwfAvm2Function);
					xObj.activeNsUri = xs.activeNsUri;
					xObj.activeNsPrefix = decode(xs.activeNsPrefix);
					if (xs.declaredNs != null) {
						xObj.declaredNs = [];
						for (nsv in xs.declaredNs) {
							var nsr = Std.downcast(decode(nsv), SwfAvm2Record);
							if (nsr != null)
								xObj.declaredNs.push(nsr);
						}
					} else {
						xObj.declaredNs = null;
					}
				}
			}
			if (snap.xmlLists != null) {
				for (xls in snap.xmlLists) {
					var xlObj = restoredXmlLists[xls.listId];
					if (xlObj == null)
						continue;
					xlObj.items.resize(0);
					for (itv in xls.items) {
						var itXml = Std.downcast(decode(itv), SwfAvm2Xml);
						if (itXml != null)
							xlObj.items.push(itXml);
					}
				}
			}

			for (as in snap.arrays) {
				if (as.denseI32 != null && as.denseLen != null)
					continue;
				var arr = restoredArrays[as.arrId];
				arr.resize(as.items.length);
				for (i in 0...as.items.length)
					arr[i] = decode(as.items[i]);
			}
			for (rs in snap.records) {
				var rec = restoredRecords[rs.recId];
				rec.instanceOfTypeName = rs.instanceOfTypeName;
				rec.evExtraTags = rs.evExtraTags != null ? rs.evExtraTags.copy() : null;
				if (rs.isShapeFast) {
					for (e in rs.entries) {
						switch (e.v) {
							case SVUndefined: rec.setShapePropUnboxed(e.k, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
							case SVNull: rec.setShapePropUnboxed(e.k, SwfAvm2Value.TAG_NULL, 0.0, null);
							case SVBool(bv): rec.setShapePropUnboxed(e.k, SwfAvm2Value.TAG_BOOL, bv ? 1.0 : 0.0, null);
							case SVInt(iv): rec.setShapePropUnboxed(e.k, SwfAvm2Value.TAG_INT, (iv : Float), null);
							case SVFloat(fv): rec.setShapePropUnboxed(e.k, SwfAvm2Value.TAG_FLOAT, fv, null);
							default:
								var dv = decode(e.v);
								rec.setShapePropUnboxed(e.k, dv == null ? SwfAvm2Value.TAG_NULL : SwfAvm2Value.TAG_OBJ, 0.0, dv);
						}
					}
				} else {
					for (e in rs.entries)
						rec.values.set(e.k, decode(e.v));
					SwfAvm2Geometry.syncFromValues(rec);
					rec.hydrateEventFromValues(runtime);
				}
			}
			for (ds in snap.dicts) {
				var dict = restoredDicts[ds.dictId];
				for (e in ds.entries)
					dict.set(decode(e.k), decode(e.v));
			}
			for (vs in snap.vectors) {
				var vec = restoredVectors[vs.vecId];
				var vLen = vs.items.length;
				if (vec.isIntVec) {
					vec.intItems.resize(vLen);
					for (i in 0...vLen) {
						vec.intItems[i] = switch (vs.items[i]) {
							case SVInt(iv): iv;
							default: SwfAvm2Builtins.toInt32(decode(vs.items[i]));
						};
					}
					vec.markScalarMutated();
				} else if (vec.isScalarNumericVec) {
					vec.floatItems.resize(vLen);
					for (i in 0...vLen) {
						vec.floatItems[i] = switch (vs.items[i]) {
							case SVFloat(fv): fv;
							case SVInt(iv): (iv : Float);
							default: vec.isUintVec ? SwfAvm2Builtins.toUInt(decode(vs.items[i])) : SwfAvm2Builtins.toNumber(decode(vs.items[i]));
						};
					}
					vec.markScalarMutated();
				} else {
					var oi = @:privateAccess vec._objItems;
					oi.resize(vLen);
					for (i in 0...vLen)
						oi[i] = vec.coerceElement(decode(vs.items[i]));
				}
				vec.fixed = vs.fixed;
			}

			runtime.domainMemory = Std.downcast(decode(snap.domainMemoryVal), SwfAvm2ByteArray);

			for (cObj in runtime.classesWithPrototypes) {
				if (cObj != null && cObj.prototypeRecord != null) {
					var pr = cObj.prototypeRecord;
					if (pr.hasRawValues())
						pr.rawValues().clear();
					if (pr.shape != null && pr.shape.propCount > 0)
						pr.clearAllProperties();
				}
			}
			if (snap.classPrototypes != null) {
				for (cp in snap.classPrototypes) {
					var cObj = runtime.classObjects.get(cp.className);
					if (cObj != null) {
						if (cObj.prototypeRecord == null) {
							cObj.prototypeRecord = new SwfAvm2Record('proto:${cObj.className}');
							cObj.registerPrototype();
						} else {
							cObj.prototypeRecord.clearAllProperties();
						}
						for (pe in cp.entries)
							cObj.prototypeRecord.values.set(pe.k, decode(pe.v));
					}
				}
			}

			for (_ => hTarget in runtime.hostTokens) {
				if (!Std.isOfType(hTarget, SwfAvm2Record))
					continue;
				var hRec:SwfAvm2Record = cast hTarget;
				if (hRec.shape != null && hRec.shape.propCount > 0) {
					var preservedClosures:Null<Array<{k:String, fn:Dynamic}>> = null;
					var hasNonClosureShape = false;
					var sNames = hRec.shape.propNames;
					for (hi in 0...hRec.shape.propCount) {
						var hvTag = hRec.getShapeTag(hi);
						var hvObj = hRec.getShapeObj(hi);
						if (hvTag == SwfAvm2Value.TAG_OBJ && isNativeHostClosure(hvObj)) {
							if (preservedClosures == null)
								preservedClosures = [];
							preservedClosures.push({k: sNames[hi], fn: hvObj});
						} else {
							hasNonClosureShape = true;
						}
					}
					var rawH = hRec.rawValues();
					if (hasNonClosureShape) {
						if (rawH != null) {
							for (hk => hv in rawH) {
								if (isNativeHostClosure(hv)) {
									if (preservedClosures == null)
										preservedClosures = [];
									preservedClosures.push({k: hk, fn: hv});
								}
							}
						}
						hRec.clearAllProperties();
						if (preservedClosures != null) {
							for (pc in preservedClosures)
								hRec.values.set(pc.k, pc.fn);
						}
					} else if (rawH != null) {
						var staleKeys:Null<Array<String>> = null;
						for (hk => hv in rawH) {
							if (!isNativeHostClosure(hv)) {
								if (staleKeys == null)
									staleKeys = [];
								staleKeys.push(hk);
							}
						}
						if (staleKeys != null) {
							for (sk in staleKeys)
								rawH.remove(sk);
						}
					}
				} else {
					var rawH = hRec.rawValues();
					if (rawH != null) {
						var staleKeys:Null<Array<String>> = null;
						for (hk => hv in rawH) {
							if (!isNativeHostClosure(hv)) {
								if (staleKeys == null)
									staleKeys = [];
								staleKeys.push(hk);
							}
						}
						if (staleKeys != null) {
							for (sk in staleKeys)
								rawH.remove(sk);
						}
					}
				}
			}
			if (snap.hostTokenRecords != null) {
				for (hts in snap.hostTokenRecords) {
					var hTarget = runtime.resolveHostToken(hts.token);
					if (!Std.isOfType(hTarget, SwfAvm2Record))
						continue;
					var hRec:SwfAvm2Record = cast hTarget;
					var hasRaw = hRec.hasRawValues();
					for (he in hts.entries) {
						if (hasRaw)
							hRec.values.set(he.k, decode(he.v));
						else {
							switch (he.v) {
								case SVUndefined: hRec.setShapePropUnboxed(he.k, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
								case SVNull: hRec.setShapePropUnboxed(he.k, SwfAvm2Value.TAG_NULL, 0.0, null);
								case SVBool(bv): hRec.setShapePropUnboxed(he.k, SwfAvm2Value.TAG_BOOL, bv ? 1.0 : 0.0, null);
								case SVInt(iv): hRec.setShapePropUnboxed(he.k, SwfAvm2Value.TAG_INT, (iv : Float), null);
								case SVFloat(fv): hRec.setShapePropUnboxed(he.k, SwfAvm2Value.TAG_FLOAT, fv, null);
								default:
									var dv = decode(he.v);
									hRec.setShapePropUnboxed(he.k, dv == null ? SwfAvm2Value.TAG_NULL : SwfAvm2Value.TAG_OBJ, 0.0, dv);
							}
						}
					}
				}
			}

			runtime.registeredFonts.resize(0);
			if (snap.registeredFonts != null) {
				for (rfv in snap.registeredFonts) {
					var rfr = Std.downcast(decode(rfv), SwfAvm2Record);
					if (rfr != null)
						runtime.registeredFonts.push(rfr);
				}
			}

			for (os in snap.objects) {
				var obj = runtime.heapObjects.get(os.objId);
				if (obj == null)
					continue;
				obj.syncJitDirty();
				if (!anyObjRecreated && !obj.isEventObject && os.eventState == null
					&& obj._cachedSnap == os && obj._cachedSnapPure && obj._cachedSnapGen == obj.dirtyGen
					&& CaptureContext.clipDisplayUnchanged(obj.clip, os.display)
					&& CaptureContext.isTrivialClipUiPeer(obj.uiPeer, os.uiPeer)) {
					continue;
				}
				if (obj.hasDynamicProps || obj.shape.propCount > 0 || os.properties.length > 0) {
					obj.clearDynProps();
					for (p in os.properties) {
						switch (p.v) {
							case SVUndefined: obj.setDynPropUnboxed(p.k, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
							case SVNull: obj.setDynPropUnboxed(p.k, SwfAvm2Value.TAG_NULL, 0.0, null);
							case SVBool(bv): obj.setDynPropUnboxed(p.k, SwfAvm2Value.TAG_BOOL, bv ? 1.0 : 0.0, null);
							case SVInt(iv): obj.setDynPropUnboxed(p.k, SwfAvm2Value.TAG_INT, (iv : Float), null);
							case SVFloat(fv): obj.setDynPropUnboxed(p.k, SwfAvm2Value.TAG_FLOAT, fv, null);
							default:
								var dv = decode(p.v);
								obj.setDynPropUnboxed(p.k, dv == null ? SwfAvm2Value.TAG_NULL : SwfAvm2Value.TAG_OBJ, 0.0, dv);
						}
					}
				}

				obj.clearSlots();
				for (s in os.slots) {
					switch (s.v) {
						case SVUndefined: obj.setSlotUnboxed(s.k, SwfAvm2Value.TAG_UNDEFINED, 0.0, null);
						case SVNull: obj.setSlotUnboxed(s.k, SwfAvm2Value.TAG_NULL, 0.0, null);
						case SVBool(bv): obj.setSlotUnboxed(s.k, SwfAvm2Value.TAG_BOOL, bv ? 1.0 : 0.0, null);
						case SVInt(iv): obj.setSlotUnboxed(s.k, SwfAvm2Value.TAG_INT, (iv : Float), null);
						case SVFloat(fv): obj.setSlotUnboxed(s.k, SwfAvm2Value.TAG_FLOAT, fv, null);
						default: obj.setSlot(s.k, decode(s.v));
					}
				}

				if (obj.hasEnterFrameListeners()) obj.enterFrameListeners.resize(0);
				if (os.listeners.length > 0) {
					for (l in os.listeners) {
						var fn = Std.downcast(decode(l.fn), SwfAvm2Function);
						if (fn != null)
							obj.enterFrameListeners.push({listener: fn, priority: l.priority});
					}
				}
				if (os.frameScripts != null && os.frameScripts.length > 0) {
					if (!(os.frameScriptsGen != null && os.frameScriptsGen > 0 && os.frameScriptsGen == obj.frameScriptsGen && obj.frameScripts != null)) {
						if (obj.frameScripts == null) obj.frameScripts = new Map();
						else obj.frameScripts.clear();
						for (fs in os.frameScripts)
							obj.frameScripts.set(fs.f, decode(fs.fn));
						obj.frameScriptsGen = (os.frameScriptsGen != null && os.frameScriptsGen > 0) ? os.frameScriptsGen : (obj.frameScriptsGen + 1);
						obj._cachedFsSnap = null;
						obj._cachedFsGen = -1;
					}
				} else if (obj.frameScripts != null) {
					obj.frameScripts = null;
					obj.frameScriptsGen++;
					obj._cachedFsSnap = null;
					obj._cachedFsGen = -1;
				}
				if ((os.getters != null && os.getters.length > 0) || (os.setters != null && os.setters.length > 0)) {
					obj.clearInstanceAccessors();
					if (os.getters != null) {
						for (ge in os.getters) {
							var gfn = Std.downcast(decode(ge.fn), SwfAvm2Function);
							if (gfn != null) {
								obj.getters.set(ge.k, gfn);
								obj.hasInstanceAccessors = true;
							}
						}
					}
					if (os.setters != null) {
						for (se in os.setters) {
							var sfn = Std.downcast(decode(se.fn), SwfAvm2Function);
							if (sfn != null) {
								obj.setters.set(se.k, sfn);
								obj.hasInstanceAccessors = true;
							}
						}
					}
				} else if (obj.hasInstanceAccessors) {
					obj.clearInstanceAccessors();
				}

				if (os.eventState != null) {
					var es = os.eventState;
					obj.isEventObject = true;
					obj.evType = es.evType;
					obj.evBubbles = es.evBubbles;
					obj.evCancelable = es.evCancelable;
					obj.evPhase = es.evPhase;
					obj.evStopProp = es.evStopProp;
					obj.evStopImm = es.evStopImm;
					obj.evDefaultPrev = es.evDefaultPrev;
					obj.evTarget = decode(es.evTarget);
					obj.evCurrentTarget = decode(es.evCurrentTarget);
				} else if (obj.isEventObject) {
					obj.isEventObject = false;
					obj.evType = "";
					obj.evTarget = null;
					obj.evCurrentTarget = null;
				}

				if (os.uiPeer != null) {
					restoreUiPeerState(obj, os.uiPeer);
				} else if (obj.uiPeer != null && (runtime.uiContext == null || obj != runtime.uiContext.stageObj)) {
					obj.uiPeer.dispose();
					obj.uiPeer = null;
				}

				obj.pendingDisplaySnap = os.display;
				if (os.display != null && obj.clip != null) {
					SwfAvm2Snapshot.applyClipDisplaySnap(obj.clip, os.display);
					obj.pendingDisplaySnap = null;
				}
				obj.refreshIcGuardKey();
				#if hl
				if (obj.jitHdr != null)
					obj.refreshJitHeader();
				#end
				if (os.isPure == true && obj.pendingDisplaySnap == null) {
					obj._cachedSnap = os;
					obj._cachedSnapGen = obj.dirtyGen;
					obj._cachedSnapPure = true;
				} else {
					obj._cachedSnap = null;
					obj._cachedSnapPure = false;
				}
			}

			// Second pass for SwfAvm2UiPeer hierarchy (parentObj / children / Bitmap->BitmapData links + subtreeStageListeners)
			var anyUiPeers = false;
			for (os in snap.objects) {
				if (os.uiPeer == null)
					continue;
				if (os.uiPeer.parentObjId == 0 && os.uiPeer.childObjIds.length == 0 && os.uiPeer.bmp == null) {
					var fastObj = runtime.heapObjects.get(os.objId);
					if (fastObj != null && fastObj.uiPeer != null && fastObj.uiPeer.parentObj == null && fastObj.uiPeer.children.length == 0 && !fastObj.uiPeer.hasOwnStageListeners) {
						fastObj.uiPeer.subtreeStageListeners = 0;
						continue;
					}
				}
				var obj = runtime.heapObjects.get(os.objId);
				if (obj == null || obj.uiPeer == null)
					continue;
				anyUiPeers = true;
				var p = obj.uiPeer;
				var ups = os.uiPeer;
				p.parentObj = ups.parentObjId > 0 ? runtime.heapObjects.get(ups.parentObjId) : null;
				p.children.resize(0);
				p.subtreeStageListeners = p.hasOwnStageListeners ? 1 : 0;
				if (p.containerNode != null && obj.clip == null) {
					for (oid in ups.childObjIds) {
						var ch = runtime.heapObjects.get(oid);
						if (ch != null && !ch.disposed) {
							p.children.push(ch);
							var cNode = SwfAvm2UiPeer.displayNodeOf(ch);
							if (cNode != null)
								p.containerNode.addChild(cNode);
						}
					}
				} else {
					for (oid in ups.childObjIds) {
						var ch = runtime.heapObjects.get(oid);
						if (ch != null && !ch.disposed)
							p.children.push(ch);
					}
				}
				if (ups.bmp != null && p.kind == PK_BITMAP) {
					p.bitmapSmoothing = ups.bmp.smoothing;
					p.setBitmapDataObject(ups.bmp.bmdObjId > 0 ? runtime.heapObjects.get(ups.bmp.bmdObjId) : null);
				}
			}
			if (anyUiPeers) {
				for (os in snap.objects) {
					if (os.uiPeer == null)
						continue;
					var obj = runtime.heapObjects.get(os.objId);
					if (obj == null || obj.uiPeer == null || !obj.uiPeer.hasOwnStageListeners)
						continue;
					var anc = obj.uiPeer.parentObj;
					while (anc != null && anc.uiPeer != null) {
						anc.uiPeer.subtreeStageListeners++;
						anc = anc.uiPeer.parentObj;
					}
				}
			}

			if (runtime.uiContext != null && snap.uiTimers != null) {
				var uic = runtime.uiContext;
				uic.timers.resize(0);
				uic.nextTimerId = snap.uiTimers.nextTimerId;
				for (ts in snap.uiTimers.entries) {
					uic.timers.push({
						id: ts.id,
						delayMs: ts.delayMs,
						elapsedMs: ts.elapsedMs,
						repeat: ts.repeat,
						repeatCount: ts.repeatCount,
						currentCount: ts.currentCount,
						cancelled: ts.cancelled,
						closure: Std.downcast(decode(ts.closure), SwfAvm2Function),
						args: [for (a in ts.args) decode(a)],
						timerObj: ts.timerObjId > 0 ? runtime.heapObjects.get(ts.timerObjId) : null
					});
				}
			}

			if (runtime.onRestoreHostState != null)
				runtime.onRestoreHostState(snap.hostState, decode);

			runtime.invalidateSnapshotSensitiveIcs();
			runtime.refMutatedSinceGc = false;
		}
	}

	function decode(sv:Avm2SnapVal):Dynamic {
		return switch (sv) {
			case SVUndefined: SwfAvm2Undefined.VALUE;
			case SVNull: null;
			case SVBool(v): v;
			case SVInt(v): v;
			case SVFloat(v): v;
			case SVString(v): v;
			case SVObjectRef(objId): @:privateAccess runtime.heapObjects.get(objId);
			case SVRecordRef(recId): restoredRecords[recId];
			case SVArrayRef(arrId): restoredArrays[arrId];
			case SVDictRef(dictId): restoredDicts[dictId];
			case SVVectorRef(vecId): restoredVectors[vecId];
			case SVVectorType(elemType): new SwfAvm2VectorType(runtime, elemType);
			case SVRegExpRef(reId): restoredRegExps[reId];
			case SVByteArrayRef(baId): restoredByteArrays[baId];
			case SVDateRef(dateId): restoredDates[dateId];
			case SVXmlRef(xmlId): restoredXmls[xmlId];
			case SVXmlListRef(listId): restoredXmlLists[listId];
			case SVClassRef(className): @:privateAccess runtime.resolveClassOrAsset(className);
			case SVAssetRef(className): @:privateAccess runtime.resolveClassOrAsset(className);
			case SVFilterSpec(spec): SwfFilterSpecOps.copyList([spec])[0];
			case SVDisplayShapeRef(ownerObjId, shapeName):
				var ownerObj = @:privateAccess runtime.heapObjects.get(ownerObjId);
				ownerObj != null ? ownerObj.get(shapeName) : null;
			case SVHostToken(token): @:privateAccess runtime.resolveHostToken(token);
			case SVScopeEntry(inner, isWith): new SwfAvm2ScopeEntry(decode(inner), isWith);
			case SVBoundMethod(ownerObjId, unitIndex, methodIndex):
				var bOwner = @:privateAccess runtime.heapObjects.get(ownerObjId);
				bOwner != null ? bOwner.boundMethodForIndex(unitIndex, methodIndex) : new SwfAvm2Function(runtime, null, methodIndex, null, unitIndex, null, null);
			case SVFunctionRef(fnId): restoredFunctions[fnId];
			case SVFunction(unitIndex, methodIndex, ownerObjId, scopeVals, builtinId):
				var owner = ownerObjId > 0 ? @:privateAccess runtime.heapObjects.get(ownerObjId) : null;
				if (builtinId != null)
					return @:privateAccess runtime.rebuildBuiltinFunction(owner, builtinId);
				if (owner != null && methodIndex != null && scopeVals.length == 0)
					return owner.boundMethodForIndex(unitIndex, methodIndex);
				var scopes:Array<Dynamic> = [for (s in scopeVals) decode(s)];
				new SwfAvm2Function(runtime, owner, methodIndex, null, unitIndex, scopes, null);
		};
	}
}
