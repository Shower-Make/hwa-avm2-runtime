package swf.avm2.jit;

import swf.avm2.jit.SwfAbcToHlJit.RegOp;
import swf.avm2.jit.SwfAbcToHlJit.SwfClassJitBundle;
import swf.avm2.jit.SwfAbcToHlJit.SwfRegMethod;
#if hl
import hl.Bytes as HlBytes;
import hl.NativeArray;
#end

class SwfSljitNative {
	static var _calibrated:Bool = false;
	static var _closureCalibrated:Bool = false;
	static var _wholeCalibrated:Bool = false;
	static var _wholeAbiCompatible:Null<Bool> = null;
	static inline var WHOLE_ABI_MARKER:String = " | whole-abi=";
	static inline var WHOLE_ABI_VERSION:Int = 3;
	#if hl
	static var _pinnedWholeGlobals:Null<NativeArray<Dynamic>> = null;
	#end

	#if hl
	@:hlNative("avm2_sljit", "update_vec_ptr")
	public static function updateVecPtr(which:Int, newPtr:HlBytes):Void {}

	@:hlNative("avm2_sljit", "calibrate_obj_hdr")
	static function rawCalibrateObjHdr(sampleObj:Dynamic, hdrBytes:HlBytes):Bool {
		return false;
	}

	@:hlNative("avm2_sljit", "fill_obj_hdr")
	public static function fillObjHeader(hdrBytes:HlBytes, vtableId:Int, tagsPtr:HlBytes, numsPtr:HlBytes, objsArr:NativeArray<Dynamic>, slotLen:Int):Void {}

	@:hlNative("avm2_sljit", "fill_obj_hdr_ext")
	public static function fillObjHeaderExt(
		hdrBytes:HlBytes,
		vtableId:Int,
		tagsPtr:HlBytes,
		numsPtr:HlBytes,
		objsArr:NativeArray<Dynamic>,
		slotLen:Int,
		wholeVtableId:Int,
		objFlags:Int,
		shapeId:Int,
		dynLen:Int,
		dynTagsPtr:HlBytes,
		dynNumsPtr:HlBytes,
		dynObjsArr:NativeArray<Dynamic>
	):Void {}

	@:hlNative("avm2_sljit", "calibrate_whole_runtime")
	static function rawCalibrateWholeRuntime(samplePack:NativeArray<Dynamic>):Bool {
		return false;
	}

	@:hlNative("avm2_sljit", "register_whole_vtable_bundle")
	public static function registerWholeVtableBundle(vtableId:Int, bundlePtr:HlBytes):Void {}

	@:hlNative("avm2_sljit", "set_bundle_pinned_objs")
	public static function setBundlePinnedObjs(bundlePtr:HlBytes, objsArr:NativeArray<Dynamic>):Void {}

	@:hlNative("avm2_sljit", "compile_whole_method")
	public static function rawCompileWholeMethod(
		bundlePtr:HlBytes,
		methodId:Int,
		wholeMetaInts:HlBytes,
		paramMetaPtr:HlBytes,
		optNumsPtr:HlBytes,
		sitesMetaPtr:HlBytes,
		codePtr:HlBytes,
		intConstsPtr:HlBytes,
		floatConstsPtr:HlBytes,
		callOffsetsPtr:HlBytes,
		callCountsPtr:HlBytes,
		callArgsFlatPtr:HlBytes,
		totalCallArgs:Int
	):Bool {
		return false;
	}

	@:hlNative("avm2_sljit", "bind_whole_prop_way")
	public static function bindWholePropWay(
		bundlePtr:HlBytes,
		methodId:Int,
		siteIdx:Int,
		guardKey:Int,
		kind:Int,
		slotType:Int,
		expectedVt:Int,
		slotOrCode:Int,
		flags:Int,
		keyGuardStr:Dynamic
	):Void {}

	@:hlNative("avm2_sljit", "bind_whole_param_guard")
	public static function bindWholeParamGuard(bundlePtr:HlBytes, methodId:Int, paramIdx:Int, guardKey:Int):Void {}

	@:hlNative("avm2_sljit", "bind_whole_call_way")
	public static function bindWholeCallWay(
		bundlePtr:HlBytes,
		methodId:Int,
		siteIdx:Int,
		guardKey:Int,
		targetBundlePtr:HlBytes,
		targetMethodId:Int,
		isWhole:Int,
		expectedVmId:Int,
		expectedGlobalGen:Int
	):Void {}

	@:hlNative("avm2_sljit", "invoke_whole")
	public static function rawInvokeWhole(
		bundlePtr:HlBytes,
		methodId:Int,
		thisObj:Dynamic,
		thisHdrPtr:HlBytes,
		vmStatePtr:HlBytes,
		shadowMetaPtr:HlBytes,
		wholeGcObjsArr:NativeArray<Dynamic>,
		arenaTagsPtr:HlBytes,
		arenaNumsPtr:HlBytes,
		arenaObjsArr:NativeArray<Dynamic>,
		argBase:Int,
		nargs:Int,
		dstIdx:Int,
		wholeSlowFn:(Int, Int, Int, Int) -> Int
	):Int {
		return -1;
	}

	@:hlNative("avm2_sljit", "calibrate_closure_hdr")
	static function rawCalibrateClosureHdr(sampleFn:Dynamic, hdrBytes:HlBytes):Bool {
		return false;
	}

	@:hlNative("avm2_sljit", "fill_closure_hdr")
	public static function fillClosureHeader(
		hdrBytes:HlBytes,
		bundlePtr:HlBytes,
		actHdrPtr:HlBytes,
		outerObj:Dynamic,
		outerHdrPtr:HlBytes,
		actNumMask:Int,
		outerNumMask:Int,
		fastMode:Int
	):Void {}

	@:hlNative("avm2_sljit", "register_vtable_bundle")
	public static function registerVtableBundle(vtableId:Int, bundlePtr:HlBytes):Void {}

	@:hlNative("avm2_sljit", "bundle_code_bytes")
	public static function getBundleCodeBytes(bundlePtr:HlBytes):Int {
		return 0;
	}

	@:hlNative("avm2_sljit", "arch_name")
	static function rawArchName():HlBytes {
		return null;
	}

	@:hlNative("avm2_sljit", "alloc_bundle")
	public static function rawAllocBundle(methodCount:Int):HlBytes {
		return null;
	}

	@:hlNative("avm2_sljit", "compile_method")
	static function rawCompileMethod(
		bundlePtr:HlBytes,
		methodId:Int,
		metaInts:HlBytes,
		paramKindsPtr:HlBytes,
		codePtr:HlBytes,
		intConstsPtr:HlBytes,
		floatConstsPtr:HlBytes,
		callOffsetsPtr:HlBytes,
		callCountsPtr:HlBytes,
		callArgsFlatPtr:HlBytes,
		totalCallArgs:Int
	):Bool {
		return false;
	}

	@:hlNative("avm2_sljit", "invoke_bundle")
	public static function rawInvokeBundle(
		bundlePtr:HlBytes,
		methodId:Int,
		slotTagsPtr:HlBytes,
		slotNumsPtr:HlBytes,
		vmStatePtr:HlBytes,
		arenaNumsPtr:HlBytes,
		argBase:Int,
		domDataPtr:HlBytes,
		vec0Ptr:HlBytes,
		vec1Ptr:HlBytes,
		hostFn:(Int, Int, Float, Float) -> Float
	):Int {
		return 0;
	}

	@:hlNative("avm2_sljit", "invoke_bundle_obj")
	public static function rawInvokeBundleObj(
		bundlePtr:HlBytes,
		methodId:Int,
		thisObj:Dynamic,
		thisHdrPtr:HlBytes,
		vmStatePtr:HlBytes,
		arenaTagsPtr:HlBytes,
		arenaNumsPtr:HlBytes,
		arenaObjsArr:NativeArray<Dynamic>,
		argBase:Int,
		retObjBox:NativeArray<Dynamic>,
		domDataPtr:HlBytes,
		vec0Ptr:HlBytes,
		vec1Ptr:HlBytes,
		hostFn:(Int, Int, Float, Float) -> Float
	):Int {
		return -1;
	}

	@:hlNative("avm2_sljit", "invoke_pic_fast")
	public static function rawInvokePicFast(
		bundlePtr:HlBytes,
		methodId:Int,
		thisObj:Dynamic,
		thisHdrPtr:HlBytes,
		vmStatePtr:HlBytes,
		arenaTagsPtr:HlBytes,
		arenaNumsPtr:HlBytes,
		arenaObjsArr:NativeArray<Dynamic>,
		arg0Idx:Int,
		arg1Idx:Int,
		dstIdx:Int,
		flags:Int
	):Int {
		return -1;
	}

	@:hlNative("avm2_sljit", "invoke_closure_fast")
	public static function rawInvokeClosureFast(
		bundlePtr:HlBytes,
		methodId:Int,
		actHdrPtr:HlBytes,
		actNumMask:Int,
		outerObj:Dynamic,
		outerHdrPtr:HlBytes,
		outerNumMask:Int,
		vmStatePtr:HlBytes,
		arenaTagsPtr:HlBytes,
		arenaNumsPtr:HlBytes,
		argBase:Int,
		nargs:Int,
		dstIdx:Int
	):Int {
		return -1;
	}

	@:hlNative("avm2_sljit", "invoke_activation_fast")
	public static function rawInvokeActivationFast(
		bundlePtr:HlBytes,
		methodId:Int,
		actHdrPtr:HlBytes,
		actNumMask:Int,
		outerObj:Dynamic,
		outerHdrPtr:HlBytes,
		outerNumMask:Int,
		fnObjsArr:NativeArray<Dynamic>,
		fnCount:Int,
		vmStatePtr:HlBytes,
		arenaTagsPtr:HlBytes,
		arenaNumsPtr:HlBytes,
		argBase:Int,
		nargs:Int
	):Int {
		return -1;
	}

	public static inline function ensureCalibrated(sampleObj:Dynamic, hdrBytes:HlBytes):Void {
		if (!_calibrated && sampleObj != null && hdrBytes != null) {
			_calibrated = rawCalibrateObjHdr(sampleObj, hdrBytes);
		}
	}

	public static inline function ensureClosureCalibrated(sampleFn:Dynamic, hdrBytes:HlBytes):Void {
		if (!_closureCalibrated && sampleFn != null && hdrBytes != null) {
			_closureCalibrated = rawCalibrateClosureHdr(sampleFn, hdrBytes);
		}
	}

	public static function ensureWholeCalibrated():Bool {
		if (_wholeCalibrated)
			return true;
		if (_wholeAbiCompatible == null)
			_wholeAbiCompatible = getWholeAbiVersion() == WHOLE_ABI_VERSION;
		if (!_wholeAbiCompatible)
			return false;
		var sampleRuntime = new swf.avm2.SwfAvm2Runtime(null);
		var sampleObj = new swf.avm2.SwfAvm2Object(sampleRuntime);
		sampleObj.ensureJitHeader();
		var sampleFn = new swf.avm2.SwfAvm2Function(null, null, null, _ -> null);
		var fnHdr = new HlBytes(64);
		ensureClosureCalibrated(sampleFn, fnHdr);

		var sampleRec = new swf.avm2.SwfAvm2Record();
		var sampleShape = swf.avm2.SwfAvm2Shape.ROOT;
		var memBackend = new swf.SwfMemoryDisplayHost();
		var sampleNode = new display.backend.memory.MemoryDisplayNode();
		var sampleClip = new swf.SwfMovieClipInstance(null, memBackend, null, [], sampleNode, null, null, 0, null, true);
		var arrDense = swf.avm2.SwfAvm2Array.allocDenseInts(2);
		var arrObj:Array<Dynamic> = ["x"];
		var sampleVec = new swf.avm2.SwfAvm2Vector(null, "Number", 2, false);
		var sampleXml = new swf.avm2.SwfAvm2Xml(null, "<r/>");
		var sampleXmlList = new swf.avm2.SwfAvm2Xml.SwfAvm2XmlList([]);

		var sampleCls = new swf.avm2.SwfAbcModule.AbcClassInfo(0, 0, 0, "__Calib", "__Calib", null, [], true, false, -1, -1);
		var sampleDict = new swf.avm2.SwfAvm2Dictionary(false);
		var sampleUiPeer = new swf.avm2.SwfAvm2UiPeer(null, sampleObj, swf.avm2.SwfAvm2UiPeer.UiPeerKind.PK_DISPLAY);
		sampleObj.uiPeer = sampleUiPeer;
		var pack = new NativeArray<Dynamic>(24);
		pack[0] = sampleObj;
		pack[1] = sampleRec;
		pack[2] = sampleShape;
		pack[3] = "undefined";
		pack[4] = sampleClip;
		pack[5] = sampleNode;
		pack[6] = arrDense;
		pack[7] = arrObj;
		pack[8] = sampleVec;
		pack[9] = swf.avm2.SwfAvm2Undefined.VALUE;
		pack[10] = sampleXml;
		pack[11] = sampleXmlList;
		pack[12] = "undefined";
		pack[13] = "object";
		pack[14] = "boolean";
		pack[15] = "number";
		pack[16] = "string";
		pack[17] = "function";
		pack[18] = "xml";
		pack[19] = "";
		pack[20] = sampleCls;
		pack[21] = sampleDict;
		pack[22] = sampleUiPeer;
		pack[23] = sampleRuntime;

		_pinnedWholeGlobals = pack;
		_wholeCalibrated = rawCalibrateWholeRuntime(pack);
		return _wholeCalibrated;
	}
	#end

	/** Zero means the native library predates WholeJIT ABI version reporting. */
	public static function getWholeAbiVersion():Int {
		#if hl
		var name = nativePlatformName();
		var i = name.lastIndexOf(WHOLE_ABI_MARKER);
		if (i >= 0) {
			var suffix = name.substr(i + WHOLE_ABI_MARKER.length);
			var version = Std.parseInt(suffix);
			if (version != null && Std.string(version) == suffix)
				return version;
		}
		#end
		return 0;
	}

	public static function getArchName():String {
		#if hl
		var name = nativePlatformName();
		var i = name.lastIndexOf(WHOLE_ABI_MARKER);
		return i < 0 ? name : name.substr(0, i);
		#else
		return "non-hl";
		#end
	}

	#if hl
	static function nativePlatformName():String {
		var b = rawArchName();
		return b != null ? @:privateAccess String.fromUTF8(b) : "unknown";
	}
	#end

	public static function disposeBundle(bundle:Null<SwfClassJitBundle>):Void {
		if (bundle == null)
			return;
		if (bundle.wholeCompanion != null) {
			var comp = bundle.wholeCompanion;
			bundle.wholeCompanion = null;
			disposeBundle(comp);
		}
		#if hl
		var handle:HlBytes = bundle.sljitHandle;
		bundle.sljitHandle = null;
		bundle.pinnedObjs = null;
		bundle.nativeDispatch = null;
		bundle.isSljitNative = false;
		bundle.isNativeHlJit = false;
		if (handle != null)
			updateVecPtr(-1, handle);
		#else
		bundle.isSljitNative = false;
		bundle.isNativeHlJit = false;
		#end
	}

	#if hl
	public static inline function freeBundle(bundlePtr:HlBytes):Void {
		if (bundlePtr != null)
			updateVecPtr(-1, bundlePtr);
	}

	public static function tryCompileBundle(bundle:SwfClassJitBundle, vtableId:Int = -1):Bool {
		var methods = bundle.methods;
		if (methods == null || methods.length == 0)
			return false;
		if (_wholeAbiCompatible == null)
			_wholeAbiCompatible = getWholeAbiVersion() == WHOLE_ABI_VERSION;
		if (!_wholeAbiCompatible) {
			// The legacy typed backend only understands opcodes through RET_V.
			for (rm in methods)
				for (i in 0...(rm.code.length >> 2))
					if (rm.code[i << 2] > RegOp.RET_V)
						return false;
		}
		// Prewarming can run before the first sealed instance exists. The native
		// compiler needs the actual HL field offset even for a cold compilation.
		if (bundle.usesObjRegs && !_calibrated) {
			new swf.avm2.SwfAvm2Object(null).ensureJitHeader();
			if (!_calibrated)
				return false;
		}
		var bPtr = rawAllocBundle(methods.length);
		if (bPtr == null)
			return false;

		var dummyBuf = new HlBytes(16);
		var metaBuf = new HlBytes(15 * 4);

		for (idx in 0...methods.length) {
			var rm:SwfRegMethod = methods[idx];
			var opCount = rm.code.length >> 2;
			var intConstCnt = rm.intConsts.length;
			var fltConstCnt = rm.floatConsts.length;
			var numSites = rm.callArgs.length;

			metaBuf.setI32(0, rm.numIntRegs);
			metaBuf.setI32(4, rm.numFloatRegs);
			metaBuf.setI32(8, rm.paramKinds.length);
			metaBuf.setI32(12, rm.retKind);
			metaBuf.setI32(16, rm.retTag);
			metaBuf.setI32(20, numSites);
			metaBuf.setI32(24, intConstCnt);
			metaBuf.setI32(28, fltConstCnt);
			metaBuf.setI32(32, opCount);
			metaBuf.setI32(36, rm.numPtrRegs);
			metaBuf.setI32(40, rm.methodNameId);
			// Mark the 15-word ABI 3 header. Old bytecode only supplied 12 words.
			metaBuf.setI32(44, (rm.writesAnySlot ? 1 : 0) | (_wholeAbiCompatible == true ? 0x40000000 : 0));
			metaBuf.setI32(48, rm.numLocalIntRegs >= 0 ? rm.numLocalIntRegs : rm.numIntRegs);
			metaBuf.setI32(52, rm.numLocalFloatRegs >= 0 ? rm.numLocalFloatRegs : rm.numFloatRegs);
			metaBuf.setI32(56, rm.numLocalPtrRegs >= 0 ? rm.numLocalPtrRegs : rm.numPtrRegs);

			var packedParams:Array<Int> = [];
			for (pi in 0...rm.paramKinds.length) {
				var pk = rm.paramKinds[pi] & 0xFFFF;
				var evt = pi < rm.paramExpectedVtables.length ? (rm.paramExpectedVtables[pi] & 0xFFFF) : 0;
				packedParams.push(pk | (evt << 16));
			}

			var pkPtr = packedParams.length > 0 ? HlBytes.getArray(packedParams) : dummyBuf;
			var codePtr = rm.code.length > 0 ? HlBytes.getArray(rm.code) : dummyBuf;
			var icPtr = intConstCnt > 0 ? HlBytes.getArray(rm.intConsts) : dummyBuf;
			var fcPtr = fltConstCnt > 0 ? HlBytes.getArray(rm.floatConsts) : dummyBuf;

			var callOffsets:Array<Int> = [];
			var callCounts:Array<Int> = [];
			var callFlat:Array<Int> = [];
			for (s in 0...numSites) {
				var ca = rm.callArgs[s];
				callOffsets.push(callFlat.length);
				callCounts.push(ca.length);
				for (v in ca)
					callFlat.push(v);
			}
			var coPtr = numSites > 0 ? HlBytes.getArray(callOffsets) : dummyBuf;
			var ccPtr = numSites > 0 ? HlBytes.getArray(callCounts) : dummyBuf;
			var cfPtr = callFlat.length > 0 ? HlBytes.getArray(callFlat) : dummyBuf;

			if (!rawCompileMethod(bPtr, idx, metaBuf, pkPtr, codePtr, icPtr, fcPtr, coPtr, ccPtr, cfPtr, callFlat.length)) {
				freeBundle(bPtr);
				return false;
			}
		}

		bundle.sljitHandle = bPtr;
		bundle.isSljitNative = true;
		bundle.isNativeHlJit = true;
		if (vtableId > 0)
			registerVtableBundle(vtableId, bPtr);
		bundle.nativeDispatch = (jid, sTags, sNums, vmState, aNums, argBase, dmBytes, v0Bytes, v1Bytes, hostFn) ->
			rawInvokeBundle(bPtr, jid, sTags, sNums, vmState, aNums, argBase, dmBytes, v0Bytes, v1Bytes, hostFn);
		return true;
	}
	#end
}
