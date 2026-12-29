package;

import display.Display;
import display.IAnimSpace;
import display.IAnimateData;
import display.backend.memory.MemoryDisplayBackend;
import format.abc.Data;
import game.battle.Battle;
import game.battle.gameSp.Basegame;
import game.battle.gameSp.fighter.FighterFactory;
import game.battle.gameSp.mods.TargetMod;
import haxe.Serializer;
import haxe.Timer;
import haxe.Unserializer;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import swf.avm2.SwfAbcModule;
import swf.avm2.SwfAvm2Array;
import swf.avm2.SwfAvm2ByteArray;
import swf.avm2.SwfAvm2Date;
import swf.avm2.SwfAvm2Dictionary;
import swf.avm2.SwfAvm2Function;
import swf.avm2.SwfAvm2Geometry;
import swf.avm2.SwfAvm2Object;
import swf.avm2.SwfAvm2Record;
import swf.avm2.SwfAvm2RegExp;
import swf.avm2.SwfAvm2Runtime;
import swf.avm2.SwfAvm2Snapshot;
import swf.avm2.SwfAvm2Snapshot.Avm2VmSnapshot;
import swf.avm2.SwfAvm2Undefined;
import swf.avm2.SwfAvm2Value;
import swf.avm2.SwfAvm2Vector;
import swf.avm2.SwfAvm2Xml;
import swf.avm2.SwfAvm2Xml.SwfAvm2XmlList;
import swf.avm2.jit.SwfAbcToHlJit;
import swf.bridge.BattleSwfHost;
import swf.bridge.KonanPreviewHost;
import swf.bridge.SwfFighterDisplay;
import sys.FileSystem;
import sys.io.File;
import tools.ResourceFile;
import tools.input.PlayerInputSet;

/**
 * Exhaustive Whole-VM Rollback Coverage & Determinism Verification Suite:
 * 1. Tests simultaneous snapshot capture, haxe.Serializer round-trip, adversarial mutation,
 *    rollback restoration, and JIT/unboxed fast-path preservation across EVERY mutable state domain
 *    of SwfAvm2Runtime under both Interpreter ("off") and Whole-Method Native SLJIT ("mixed").
 * 2. Tests multi-checkpoint GGPO misprediction rollback + divergent branch + replay determinism
 *    on both real heavy-code fighters (鑹剧化鑾夊锛坅filido锛夆€斺€旀祦鍏?swf and 鏂板瀹垮偐.swf) under "off" and "mixed".
 */
@:access(swf.avm2.SwfAvm2Runtime)
@:access(swf.avm2.SwfAvm2Object)
class SwfAvm2FullVmRollbackTest {
	static var checks:Int = 0;
	public static var activeSwfFile:String = "";

	static function check(cond:Bool, label:String):Void {
		if (!cond)
			throw 'FULL VM ROLLBACK CHECK FAILED: $label';
		checks++;
	}

	static function checkEq(actual:Dynamic, expected:Dynamic, label:String):Void {
		if (actual != expected)
			throw 'FULL VM ROLLBACK ASSERT FAILED [$label]: expected=$expected, actual=$actual';
		checks++;
	}

	static function writeU30(buf:BytesBuffer, v:Int):Void {
		var u = v;
		while (true) {
			if ((u & ~0x7F) == 0) {
				buf.addByte(u & 0x7F);
				break;
			}
			buf.addByte((u & 0x7F) | 0x80);
			u = u >>> 7;
		}
	}

	static function writeS24(buf:BytesBuffer, v:Int):Void {
		buf.addByte(v & 0xFF);
		buf.addByte((v >> 8) & 0xFF);
		buf.addByte((v >> 16) & 0xFF);
	}

	static function buildProbeModule():SwfAbcModule {
		var abc = new ABCData();
		abc.ints = [0, 1, 4];
		abc.uints = [];
		abc.floats = [1.25];
		abc.strings = [""];
		abc.namespaces = [NPublic(new Index(1))];
		abc.nssets = [[new Index(1)]];
		abc.names = [NMultiLate(new Index(1))]; // index 1 = MultinameL public
		abc.methodTypes = [];
		abc.metadatas = [];
		abc.classes = [];
		abc.inits = [];
		abc.functions = [];

		function addStr(s:String):Index<String> {
			var idx = abc.strings.indexOf(s);
			if (idx >= 0)
				return new Index(idx + 1);
			abc.strings.push(s);
			return new Index(abc.strings.length);
		}

		function addQName(local:String, pkg:String = ""):IName {
			var nsIdx:Index<Namespace>;
			if (pkg == "") {
				nsIdx = new Index(1);
			} else {
				var pStr = addStr(pkg);
				abc.namespaces.push(NPublic(pStr));
				nsIdx = new Index(abc.namespaces.length);
			}
			abc.names.push(NName(addStr(local), nsIdx));
			return new Index(abc.names.length);
		}

		function addMeth(code:Bytes, args:Array<IName>, ?ret:IName, nRegs:Int = 6, newBlock:Bool = false):Index<MethodType> {
			abc.methodTypes.push({
				args: ([for (a in args) (a : Null<IName>)] : Array<Null<IName>>),
				ret: ret,
				extra: newBlock ? {
					native: false,
					variableArgs: false,
					argumentsDefined: false,
					usesDXNS: false,
					newBlock: true,
					unused: false,
					debugName: null,
					defaultParameters: null,
					paramNames: null
				} : null
			});
			var idx = new Index<MethodType>(abc.methodTypes.length);
			abc.functions.push({
				type: idx,
				maxStack: 16,
				nRegs: nRegs,
				initScope: 0,
				maxScope: 8,
				code: code,
				trys: [],
				locals: []
			});
			return idx;
		}

		var nObject = addQName("Object");
		var nInt = addQName("int");
		var nNum = addQName("Number");
		var nStr = addQName("String");
		var nArr = addQName("Array");
		var nEvent = addQName("Event", "flash.events");
		var nCustomEvt = addQName("CustomEvt");
		var nProbe = addQName("WholeVmProbe");

		var nPayload = addQName("payload");
		var nHp = addQName("hp");
		var nRatio = addQName("ratio");
		var nTag = addQName("tag");
		var nRec = addQName("rec");
		var nDenseArr = addQName("denseArr");
		var nStepWhole = addQName("stepWhole");
		var nMakeClosure = addQName("makeClosure");
		var nStaticCount = addQName("staticCount");
		var nVal = addQName("val");
		var nA = addQName("a");

		// Class 0: CustomEvt extends flash.events.Event { public var payload:int; }
		var bEvtInit = new BytesBuffer();
		bEvtInit.addByte(0xD0); // getlocal0
		bEvtInit.addByte(0x30); // pushscope
		bEvtInit.addByte(0xD0); // getlocal0
		bEvtInit.addByte(0xD1); // getlocal1 (type)
		bEvtInit.addByte(0xD2); // getlocal2 (bubbles)
		bEvtInit.addByte(0xD3); // getlocal3 (cancelable)
		bEvtInit.addByte(0x49); writeU30(bEvtInit, 3); // constructsuper 3
		bEvtInit.addByte(0xD0); // getlocal0
		bEvtInit.addByte(0x62); writeU30(bEvtInit, 4); // getlocal 4 (payload)
		bEvtInit.addByte(0x61); writeU30(bEvtInit, nPayload.asInt()); // setproperty payload
		bEvtInit.addByte(0x47); // returnvoid
		var nBool = addQName("Boolean");
		var mEvtIinit = addMeth(bEvtInit.getBytes(), [nStr, nBool, nBool, nInt], null, 5);

		var bEmpty = new BytesBuffer();
		bEmpty.addByte(0x47);
		var mEvtCinit = addMeth(bEmpty.getBytes(), [], null, 1);

		abc.classes.push({
			name: nCustomEvt,
			superclass: nEvent,
			interfaces: [],
			constructor: mEvtIinit,
			fields: [
				{name: nPayload, slot: 1, kind: FVar(nInt, null, false), metadatas: null}
			],
			namespace: null,
			isSealed: true,
			isFinal: false,
			isInterface: false,
			statics: mEvtCinit,
			staticFields: []
		});

		// Inner closure method: function(add:int):int { val = val + add; return val; }
		var bInner = new BytesBuffer();
		bInner.addByte(0xD0);
		bInner.addByte(0x30);
		bInner.addByte(0x5D); writeU30(bInner, nVal.asInt()); // findpropstrict val
		bInner.addByte(0x60); writeU30(bInner, nVal.asInt()); // getlex val
		bInner.addByte(0xD1); // getlocal1
		bInner.addByte(0xA0); // add
		bInner.addByte(0x73); // convert_i
		bInner.addByte(0x61); writeU30(bInner, nVal.asInt()); // setproperty val
		bInner.addByte(0x60); writeU30(bInner, nVal.asInt()); // getlex val
		bInner.addByte(0x48); // returnvalue
		var mInner = addMeth(bInner.getBytes(), [nInt], nInt, 3);

		// makeClosure(seed:int):Function (uses newactivation + newfunction!)
		var bMakeCl = new BytesBuffer();
		bMakeCl.addByte(0xD0);
		bMakeCl.addByte(0x30);
		bMakeCl.addByte(0x57); // newactivation
		bMakeCl.addByte(0x2A); // dup
		bMakeCl.addByte(0xD2); // getlocal2? Wait: setlocal2 = 0xD6
		bMakeCl.addByte(0x30); // pushscope (wait: let's fix dup + setlocal2 + pushscope cleanly below!)
		bMakeCl = new BytesBuffer();
		bMakeCl.addByte(0xD0); // getlocal0
		bMakeCl.addByte(0x30); // pushscope
		bMakeCl.addByte(0x57); // newactivation
		bMakeCl.addByte(0x2A); // dup
		bMakeCl.addByte(0xD6); // setlocal2
		bMakeCl.addByte(0x30); // pushscope
		bMakeCl.addByte(0xD2); // getlocal2 (activation)
		bMakeCl.addByte(0xD1); // getlocal1 (seed)
		bMakeCl.addByte(0x6D); writeU30(bMakeCl, 1); // setslot 1 (val)
		bMakeCl.addByte(0x40); writeU30(bMakeCl, mInner.asInt()); // newfunction
		bMakeCl.addByte(0x48); // returnvalue
		var mMakeCl = addMeth(bMakeCl.getBytes(), [nInt], null, 3, true);
		abc.functions[mMakeCl.asInt() - 1].locals = [
			{name: nVal, slot: 1, kind: FVar(nInt, null, false), metadatas: null}
		];

		// stepWhole(delta:int):int
		// Hot Whole-Method SLJIT method exercising:
		// 1) this.hp += delta; this.ratio += 1.25;
		// 2) this.rec.a += delta (unboxed SwfAvm2Record shape fast-path!)
		// 3) this.denseArr[0] += delta (unboxed dense ArrayI32!)
		// 4) domainMemory li32(0) + delta -> si32(0) (Alchemy MOPS!)
		// Returns this.hp + this.rec.a + this.denseArr[0] + li32(0)
		var bStep = new BytesBuffer();
		bStep.addByte(0xD0); // getlocal0
		bStep.addByte(0x30); // pushscope
		// this.hp = this.hp + delta
		bStep.addByte(0xD0);
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nHp.asInt());
		bStep.addByte(0xD1);
		bStep.addByte(0xC5); // add_i
		bStep.addByte(0x61); writeU30(bStep, nHp.asInt());
		// this.ratio = this.ratio + 1.25
		bStep.addByte(0xD0);
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nRatio.asInt());
		bStep.addByte(0x2F); writeU30(bStep, 1); // pushdouble 1.25
		bStep.addByte(0xA0); // add
		bStep.addByte(0x61); writeU30(bStep, nRatio.asInt());
		// this.rec.a = int(this.rec.a) + delta
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nRec.asInt());
		bStep.addByte(0x2A); // dup (rec, rec)
		bStep.addByte(0x66); writeU30(bStep, nA.asInt()); // rec.a
		bStep.addByte(0x73); // convert_i
		bStep.addByte(0xD1); // delta
		bStep.addByte(0xC5); // add_i
		bStep.addByte(0x61); writeU30(bStep, nA.asInt()); // rec.a = ...
		// this.denseArr[0] = int(this.denseArr[0]) + delta
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nDenseArr.asInt());
		bStep.addByte(0x24); bStep.addByte(0); // pushbyte 0
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nDenseArr.asInt());
		bStep.addByte(0x24); bStep.addByte(0);
		bStep.addByte(0x66); writeU30(bStep, 1); // MultinameL get
		bStep.addByte(0x73); // convert_i
		bStep.addByte(0xD1);
		bStep.addByte(0xC5);
		bStep.addByte(0x61); writeU30(bStep, 1); // MultinameL set
		// si32(li32(0) + delta, 0)
		bStep.addByte(0x24); bStep.addByte(0);
		bStep.addByte(0x37); // li32
		bStep.addByte(0xD1);
		bStep.addByte(0xC5);
		bStep.addByte(0x24); bStep.addByte(0);
		bStep.addByte(0x3C); // si32
		// return this.hp + int(this.rec.a) + int(this.denseArr[0]) + li32(0)
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nHp.asInt());
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nRec.asInt());
		bStep.addByte(0x66); writeU30(bStep, nA.asInt());
		bStep.addByte(0x73);
		bStep.addByte(0xC5);
		bStep.addByte(0xD0);
		bStep.addByte(0x66); writeU30(bStep, nDenseArr.asInt());
		bStep.addByte(0x24); bStep.addByte(0);
		bStep.addByte(0x66); writeU30(bStep, 1);
		bStep.addByte(0x73);
		bStep.addByte(0xC5);
		bStep.addByte(0x24); bStep.addByte(0);
		bStep.addByte(0x37); // li32(0)
		bStep.addByte(0xC5);
		bStep.addByte(0x48); // returnvalue
		var mStep = addMeth(bStep.getBytes(), [nInt], nInt, 4);

		var bProbeInit = new BytesBuffer();
		bProbeInit.addByte(0xD0);
		bProbeInit.addByte(0x30);
		bProbeInit.addByte(0xD0);
		bProbeInit.addByte(0x49); writeU30(bProbeInit, 0);
		bProbeInit.addByte(0x47);
		var mProbeIinit = addMeth(bProbeInit.getBytes(), [], null, 1);

		var bProbeCinit = new BytesBuffer();
		bProbeCinit.addByte(0xD0);
		bProbeCinit.addByte(0x24); bProbeCinit.addByte(42);
		bProbeCinit.addByte(0x61); writeU30(bProbeCinit, nStaticCount.asInt());
		bProbeCinit.addByte(0x47);
		var mProbeCinit = addMeth(bProbeCinit.getBytes(), [], null, 1);

		abc.classes.push({
			name: nProbe,
			superclass: nObject,
			interfaces: [],
			constructor: mProbeIinit,
			fields: [
				{name: nHp, slot: 1, kind: FVar(nInt, null, false), metadatas: null},
				{name: nRatio, slot: 2, kind: FVar(nNum, null, false), metadatas: null},
				{name: nTag, slot: 3, kind: FVar(nStr, null, false), metadatas: null},
				{name: nRec, slot: 4, kind: FVar(nObject, null, false), metadatas: null},
				{name: nDenseArr, slot: 5, kind: FVar(nArr, null, false), metadatas: null},
				{name: nStepWhole, slot: 0, kind: FMethod(mStep, KNormal, false, false), metadatas: null},
				{name: nMakeClosure, slot: 0, kind: FMethod(mMakeCl, KNormal, false, false), metadatas: null}
			],
			namespace: null,
			isSealed: false, // dynamic class so we can ALSO test dynamic shape + DICT_MODE + runtime getters/setters on it!
			isFinal: false,
			isInterface: false,
			statics: mProbeCinit,
			staticFields: [
				{name: nStaticCount, slot: 1, kind: FVar(nInt, null, false), metadatas: null}
			]
		});

		// Script 0 registers CustomEvt and WholeVmProbe
		var bScript = new BytesBuffer();
		bScript.addByte(0xD0);
		bScript.addByte(0x30);
		bScript.addByte(0x5D); writeU30(bScript, nCustomEvt.asInt());
		bScript.addByte(0x60); writeU30(bScript, nEvent.asInt());
		bScript.addByte(0x30);
		bScript.addByte(0x60); writeU30(bScript, nEvent.asInt());
		bScript.addByte(0x58); writeU30(bScript, 0);
		bScript.addByte(0x1D);
		bScript.addByte(0x61); writeU30(bScript, nCustomEvt.asInt());
		bScript.addByte(0x5D); writeU30(bScript, nProbe.asInt());
		bScript.addByte(0x60); writeU30(bScript, nObject.asInt());
		bScript.addByte(0x30);
		bScript.addByte(0x60); writeU30(bScript, nObject.asInt());
		bScript.addByte(0x58); writeU30(bScript, 1);
		bScript.addByte(0x1D);
		bScript.addByte(0x61); writeU30(bScript, nProbe.asInt());
		bScript.addByte(0x47);
		var mScript = addMeth(bScript.getBytes(), [], null, 2);
		abc.inits.push({
			method: mScript,
			fields: [
				{name: nCustomEvt, slot: 1, kind: FClass(new Index(1)), metadatas: null},
				{name: nProbe, slot: 2, kind: FClass(new Index(2)), metadatas: null}
			]
		});

		return SwfAbcModule.fromAbcList([abc]);
	}

	static function runEveryVmDomainRollbackSuite(mode:String):Void {
		SwfAbcToHlJit.enableMixedJit = (mode == "mixed");
		SwfAvm2Runtime.defaultJitEnabled = (mode != "off");

		var mod = buildProbeModule();
		mod.prewarmAll(mode != "off");
		var vm = new SwfAvm2Runtime(null, mod);
		vm.jitEnabled = (mode != "off");

		// Register a host-token controller record to test hostToken dynamic prop rollback
		var hostCtrl = new SwfAvm2Record();
		var hostBuiltinCalled = 0;
		hostCtrl.values.set("nativePing", new SwfAvm2Function(vm, null, null, _ -> {
			hostBuiltinCalled++;
			return 777;
		}));
		vm.registerHostToken("ctrl:test", hostCtrl);
		hostCtrl.values.set("comboStage", 2);

		// Instantiate WholeVmProbe (class index 1)
		var probe = vm.instantiateClass(1, []);
		vm.pinHostObject(probe);
		probe.set("hp", 100);
		probe.set("ratio", 2.5);
		probe.set("tag", "alpha");

		// 1. Unboxed shape SwfAvm2Record (inline 3-slot s0..s3 AND overflow 6-slot ext*)
		var rec3 = new SwfAvm2Record();
		rec3.setShapePropUnboxed("a", SwfAvm2Value.TAG_INT, 10.0, null);
		rec3.setShapePropUnboxed("b", SwfAvm2Value.TAG_FLOAT, 3.5, null);
		rec3.setShapePropUnboxed("c", SwfAvm2Value.TAG_OBJ, 0.0, "hello");
		check(rec3.canUseShapeFastPath(), '[$mode] rec3 starts on unboxed shape fast-path');

		var rec6 = new SwfAvm2Record();
		for (kIdx in 0...6)
			rec6.setShapePropUnboxed('f$kIdx', SwfAvm2Value.TAG_INT, (kIdx + 1) * 10.0, null);
		check(rec6.canUseShapeFastPath(), '[$mode] rec6 (ext overflow) starts on unboxed shape fast-path');
		probe.set("rec", rec3);
		probe.set("rec6", rec6);

		// 2. Geometry records (Point, Rectangle, Matrix) & Event record
		var pt = SwfAvm2Geometry.point(12.5, -4.0);
		var rect = SwfAvm2Geometry.rectangle(1.0, 2.0, 30.0, 40.0);
		var mat = SwfAvm2Geometry.matrix(1.0, 0.5, -0.5, 1.0, 100.0, 200.0);
		var evRec:SwfAvm2Record = cast vm.constructNative("flash.events.Event", ["hitConfirm", true, true]);
		evRec.evStopProp = true;
		evRec.instanceOfTypeName = "CustomTagType";
		probe.set("pt", pt);
		probe.set("rect", rect);
		probe.set("mat", mat);
		probe.set("evRec", evRec);

		// 3. Dense ArrayI32 + Mixed/Cyclic Array
		var denseArr = SwfAvm2Array.allocDenseInts(4);
		denseArr[0] = 50;
		denseArr[1] = 60;
		denseArr[2] = 70;
		denseArr[3] = 80;
		#if hl
		check(SwfAvm2Array.asDenseI32(denseArr) != null, '[$mode] denseArr starts as unboxed ArrayI32');
		#end
		probe.set("denseArr", denseArr);

		var cycArr:Array<Dynamic> = ["head", SwfAvm2Undefined.VALUE, null, true];
		cycArr.push(cycArr); // self-cycle!
		probe.set("cycArr", cycArr);

		// 4. Vectors (int, uint, Number, Object + fixed)
		var vInt = new SwfAvm2Vector(vm, "int", 3, true);
		vInt.setAt(0, -10); vInt.setAt(1, 20); vInt.setAt(2, 30);
		var vUint = new SwfAvm2Vector(vm, "uint", 2, false);
		vUint.setAt(0, 0xFFFFFF00); vUint.setAt(1, 7);
		var vNum = new SwfAvm2Vector(vm, "Number", 2, false);
		vNum.setAt(0, 3.14159); vNum.setAt(1, -0.5);
		var vObj = new SwfAvm2Vector(vm, "Object", 2, false);
		vObj.setAt(0, probe); vObj.setAt(1, rec3);
		probe.set("vInt", vInt);
		probe.set("vUint", vUint);
		probe.set("vNum", vNum);
		probe.set("vObj", vObj);

		// 5. Dictionary (object keys + cycle)
		var dict = new SwfAvm2Dictionary(true);
		var keyObj = vm.allocateObject(null, null, "Object");
		keyObj.set("kName", "secretKey");
		dict.set(keyObj, "mappedValue");
		dict.set(probe, dict);
		probe.set("dict", dict);
		probe.set("keyObj", keyObj);

		// 6. ByteArray + domainMemory (Alchemy MOPS li32/si32)
		var domBa = new SwfAvm2ByteArray(vm, 1024);
		domBa.littleEndian = true;
		domBa.ensureCapacity(1024);
		domBa.byteLength = 1024;
		domBa.data.setInt32(0, 500);
		domBa.position = 12;
		vm.domainMemory = domBa;
		probe.set("domBa", domBa);

		// Warm up Whole-Method SLJIT on stepWhole BEFORE snapshot!
		for (_ in 0...12)
			vm.invokeMethodIfPresent(probe, "stepWhole", [5]);
		// After 12 steps of +5: hp = 160, ratio = 17.5, rec3.a = 70, denseArr[0] = 110, li32(0) = 560 -> sum = 900
		checkEq(probe.get("hp"), 160, '[$mode] pre-snap hp');
		checkEq(domBa.data.getInt32(0), 560, '[$mode] pre-snap domainMemory li32(0)');

		// 7. E4X XML & XMLList + shared DOM tree + XML.settings() + notificationFn
		SwfAvm2Xml.applySettingsRecord(vm, {
			var sr = new SwfAvm2Record();
			sr.values.set("prettyIndent", 6);
			sr.values.set("ignoreComments", false);
			sr;
		});
		var rootXml = SwfAvm2Xml.parse('<fighter name="afilido"><skill id="s1" dmg="120">Slash</skill><skill id="s2" dmg="250">Burst</skill></fighter>');
		var skillList:SwfAvm2XmlList = cast rootXml.getProperty(vm, "skill");
		var firstSkill:SwfAvm2Xml = skillList.items[0];
		var closureFn:SwfAvm2Function = cast vm.invokeMethodIfPresent(probe, "makeClosure", [100]);
		checkEq(closureFn.call([7]), 107, '[$mode] pre-snap activation closure');
		(cast rootXml.getProperty(vm, "setNotification") : SwfAvm2Function).call([closureFn]);
		probe.set("rootXml", rootXml);
		probe.set("skillList", skillList);
		probe.set("firstSkill", firstSkill);
		probe.set("closureFn", closureFn);

		// 8. RegExp (stateful lastIndex), Date, amfAliases, Class.prototype, static field
		var regex = new SwfAvm2RegExp("a+", "gi");
		regex.lastIndex = 7;
		var dt = new SwfAvm2Date(vm, [1700000000123.0]);
		vm.amfAliases.set("pkg.HeroVO", "WholeVmProbe");
		var probeClassObj = Std.downcast(@:privateAccess vm.resolveClassOrAsset("WholeVmProbe"), swf.avm2.SwfAvm2Class);
		(cast probeClassObj.get("prototype") : SwfAvm2Record).values.set("protoBonus", 33);
		var probeStatics = @:privateAccess vm.ensureClassStatics(mod.classesByName.get("WholeVmProbe"));
		checkEq(probeStatics.get("staticCount"), 42, '[$mode] initial staticCount == 42');
		probeStatics.set("staticCount", 88);
		probe.set("regex", regex);
		probe.set("dt", dt);

		// 9. AS3 Event subclass (isEventObject = true)
		var subEvt = vm.instantiateClass(0, ["comboBreak", true, true, 99]);
		check(subEvt.isEventObject, '[$mode] CustomEvt has isEventObject=true');
		subEvt.evStopProp = true;
		subEvt.evTarget = probe;
		probe.set("subEvt", subEvt);

		// 10. Native SwfAvm2UiPeer instances (EventDispatcher, Sprite tree, BitmapData, Bitmap, Timer, TextField)
		var sprParent:SwfAvm2Object = cast vm.constructNative("flash.display.Sprite", []);
		var sprChild:SwfAvm2Object = cast vm.constructNative("flash.display.Sprite", []);
		var sprParentName = sprParent.get("name");
		sprParent.set("x", 45.0);
		sprParent.set("y", -15.0);
		sprParent.set("alpha", 0.75);
		(cast sprParent.get("addChild") : SwfAvm2Function).call([sprChild]);
		var evLogCounter:SwfAvm2Function = cast vm.invokeMethodIfPresent(probe, "makeClosure", [10]);
		(cast sprParent.get("addEventListener") : SwfAvm2Function).call(["ping", evLogCounter]);

		var bmd:SwfAvm2Object = cast vm.constructNative("flash.display.BitmapData", [4, 4, true, 0xFF112233]);
		(cast bmd.get("setPixel32") : SwfAvm2Function).call([2, 1, 0xFFAABBCC]);
		var bmp:SwfAvm2Object = cast vm.constructNative("flash.display.Bitmap", [bmd, "auto", true]);
		var tmr:SwfAvm2Object = cast vm.constructNative("flash.utils.Timer", [120.0, 5]);
		var tf:SwfAvm2Object = cast vm.constructNative("flash.text.TextField", []);
		tf.set("text", "READY_FIGHT");
		tf.set("textColor", 0xFFCC00);
		tf.set("wordWrap", true);

		probe.set("sprParent", sprParent);
		probe.set("sprChild", sprChild);
		probe.set("bmd", bmd);
		probe.set("bmp", bmp);
		probe.set("tmr", tmr);
		probe.set("tf", tf);
		probe.set("ctrlRef", hostCtrl);

		// DICT_MODE object (create dynamic prop then delete one)
		var dictModeObj = vm.allocateObject(null, null, "Object");
		dictModeObj.set("keepMe", 123);
		dictModeObj.set("delMe", 456);
		dictModeObj.removeDynProp("delMe");
		probe.set("dictModeObj", dictModeObj);

		//Playback + logical clock + PRNG checkpoint
		@:privateAccess { vm.playback.paused = false; vm.playback.exitCode = null; }
		vm.advanceLogicalClock(17.5);

		// =========================================================================
		// CAPTURE WHOLE-VM SNAPSHOT + VERIFY ZERO DEMOTION & SERIALIZER ROUND-TRIP!
		// =========================================================================
		var rawSnap = vm.captureSnapshot();
		check(rec3.canUseShapeFastPath(), '[$mode] captureSnapshot MUST NOT demote live rec3 out of unboxed shape fast-path');
		check(rec6.canUseShapeFastPath(), '[$mode] captureSnapshot MUST NOT demote live rec6 out of unboxed shape fast-path');
		#if hl
		check(SwfAvm2Array.asDenseI32(denseArr) != null, '[$mode] captureSnapshot MUST NOT box live denseArr');
		#end

		// Round-trip the entire snapshot through haxe.Serializer / Unserializer!
		var serialized = Serializer.run(rawSnap);
		check(serialized.length > 100, '[$mode] haxe.Serializer serialized whole-VM snapshot (${serialized.length} chars, 0 raw closures)');
		var snap:Avm2VmSnapshot = cast Unserializer.run(serialized);

		// Record expected post-checkpoint trajectories before adversarial mutation
		var expRand1 = vm.nextRandom();
		var expRand2 = vm.nextRandom();
		var expAutoSprite:SwfAvm2Object = cast vm.constructNative("flash.display.Sprite", []);
		var expNextSpriteName:String = expAutoSprite.get("name");
		var expStep1:Int = vm.invokeMethodIfPresent(probe, "stepWhole", [11]);
		var expClosureNext:Int = closureFn.call([5]); // 107 + 5 = 112

		// =========================================================================
		// ADVERSARIAL MUTATION ACROSS EVERY SINGLE VM DOMAIN!
		// =========================================================================
		probe.set("hp", -9999);
		probe.set("ratio", -888.5);
		probe.set("tag", "CORRUPTED");
		probe.set("postSnapExtraProp", "SHOULD_VANISH");
		// Attach a runtime instance getter AFTER snapshot (tests jitHdr & hasInstanceAccessors rollback!)
		probe.getters.set("ratio", closureFn);
		probe.hasInstanceAccessors = true;

		rec3.values.set("corruptMapDemotion", 999); // deliberately demote live rec3 to DICT_MODE!
		rec6.setShapePropUnboxed("f0", SwfAvm2Value.TAG_INT, -1.0, null);
		pt.gx = 9999.0;
		rect.gw = 1.0;
		mat.gtx = -500.0;
		evRec.evStopProp = false;
		evRec.instanceOfTypeName = "MutatedTag";

		SwfAvm2Array.ensureBoxed(denseArr); denseArr.push("BOX_ME_NOW"); // deliberately demote live denseArr to ArrayObj!
		cycArr.push("EXTRA");
		vInt.fixed = false;
		vInt.setAt(3, 999);
		vUint.setAt(0, 1);
		vNum.setAt(0, -99.0);
		vObj.setAt(0, null);
		dict.set(keyObj, "CORRUPTED_DICT");
		domBa.data.setInt32(0, -123456);
		domBa.position = 500;
		vm.domainMemory = null;

		// Mutate shared XML DOM via child reference & XML.settings()!
		firstSkill.setProperty("@dmg", "99999");
		(cast rootXml.getProperty(vm, "appendChild") : SwfAvm2Function).call([SwfAvm2Xml.parse("<corrupt/>")]);
		SwfAvm2Xml.applySettingsRecord(vm, {
			var sr2 = new SwfAvm2Record();
			sr2.values.set("prettyIndent", 0);
			sr2.values.set("ignoreComments", true);
			sr2;
		});

		regex.lastIndex = 99;
		dt.timeMs = 0.0;
		vm.amfAliases.clear();
		vm.amfAliases.set("evil.Alias", "Object");
		(cast probeClassObj.get("prototype") : SwfAvm2Record).values.set("protoBonus", -1);
		probeStatics.set("staticCount", -777);

		subEvt.evStopProp = false;
		subEvt.evDefaultPrev = true;
		subEvt.set("payload", -1);

		// Mutate UiPeers!
		sprParent.set("x", 999.0);
		sprParent.set("alpha", 0.1);
		(cast sprParent.get("removeChild") : SwfAvm2Function).call([sprChild]);
		var extraListener:SwfAvm2Function = cast vm.invokeMethodIfPresent(probe, "makeClosure", [500]);
		(cast sprParent.get("addEventListener") : SwfAvm2Function).call(["ping", extraListener]);
		(cast bmd.get("setPixel32") : SwfAvm2Function).call([2, 1, 0xFF000000]);
		bmp.set("smoothing", false);
		bmp.set("bitmapData", null);
		tmr.set("delay", 9999.0);
		tf.set("text", "CORRUPTED_TEXT");
		tf.set("textColor", 0x111111);
		tf.set("wordWrap", false);
		for (_ in 0...5)
			vm.constructNative("flash.display.Sprite", []);

		dictModeObj.set("delMe", 888);
		hostCtrl.values.set("comboStage", 99);
		hostCtrl.values.set("leakedKey", "bad");
		vm.playback.requestExit(42);
		vm.advanceLogicalClock(500.0);

		// Force a GC sweep while mutated!
		vm.collectGarbage();

		// =========================================================================
		// RESTORE WHOLE-VM SNAPSHOT & ASSERT 100% BIT-EXACT RECOVERY!
		// =========================================================================
		vm.restoreSnapshot(snap);

		var rProbe = vm.heapObjects.get(probe.objId);
		check(rProbe == probe, '[$mode] probe identity preserved');
		check(!rProbe.hasInstanceAccessors, '[$mode] post-snapshot instance getter rolled back');
		#if hl
		if (rProbe.jitHdr != null)
			check(rProbe.jitHdr.getI32(36) >= 0, '[$mode] probe jitHdr.wholeVtableId restored cleanly after accessor removal');
		#end
		checkEq(rProbe.get("hp"), 160, '[$mode] restored hp == 160');
		checkEq(rProbe.get("ratio"), 17.5, '[$mode] restored ratio == 17.5');
		checkEq(rProbe.get("tag"), "alpha", '[$mode] restored tag == alpha');
		check(!rProbe.hasDynProp("postSnapExtraProp"), '[$mode] postSnapExtraProp vanished');

		var rRec3:SwfAvm2Record = cast rProbe.get("rec");
		var rRec6:SwfAvm2Record = cast rProbe.get("rec6");
		check(rRec3.canUseShapeFastPath(), '[$mode] restored rec3 STILL on unboxed shape fast-path (no DICT_MODE demotion!)');
		check(rRec6.canUseShapeFastPath(), '[$mode] restored rec6 STILL on unboxed shape fast-path');
		checkEq(rRec3.getShapeNum(0), 70.0, '[$mode] restored rec3.a == 70');
		checkEq(rRec6.getShapeNum(0), 10.0, '[$mode] restored rec6.f0 == 10');

		var rPt:SwfAvm2Record = cast rProbe.get("pt");
		var rRect:SwfAvm2Record = cast rProbe.get("rect");
		var rMat:SwfAvm2Record = cast rProbe.get("mat");
		var rEvRec:SwfAvm2Record = cast rProbe.get("evRec");
		checkEq(rPt.gx, 12.5, '[$mode] restored Point.x');
		checkEq(rRect.gw, 30.0, '[$mode] restored Rectangle.width');
		checkEq(rMat.gtx, 100.0, '[$mode] restored Matrix.tx');
		check(rEvRec.isEventRecord && rEvRec.evStopProp, '[$mode] restored Event record evStopProp');
		checkEq(rEvRec.instanceOfTypeName, "CustomTagType", '[$mode] restored Record instanceOfTypeName');

		var rDenseArr:Array<Dynamic> = cast rProbe.get("denseArr");
		#if hl
		check(SwfAvm2Array.asDenseI32(rDenseArr) != null, '[$mode] restored denseArr STILL unboxed ArrayI32!');
		#end
		checkEq(rDenseArr.length, 4, '[$mode] restored denseArr.length == 4');
		checkEq(rDenseArr[0], 110, '[$mode] restored denseArr[0] == 110');

		var rCycArr:Array<Dynamic> = cast rProbe.get("cycArr");
		checkEq(rCycArr.length, 5, '[$mode] restored cycArr.length == 5');
		check(SwfAvm2Undefined.is(rCycArr[1]), '[$mode] restored undefined inside Array');
		check(rCycArr[4] == rCycArr, '[$mode] restored cyclic Array self-reference');

		var rVInt:SwfAvm2Vector = cast rProbe.get("vInt");
		var rVUint:SwfAvm2Vector = cast rProbe.get("vUint");
		var rVNum:SwfAvm2Vector = cast rProbe.get("vNum");
		var rVObj:SwfAvm2Vector = cast rProbe.get("vObj");
		check(rVInt.fixed && rVInt.getLength() == 3 && rVInt.getAt(0) == -10, '[$mode] restored Vector.<int> + fixed=true');
		checkEq(rVUint.getAt(0), 4294967040.0, '[$mode] restored Vector.<uint>');
		checkEq(rVNum.getAt(0), 3.14159, '[$mode] restored Vector.<Number>');
		check(rVObj.getAt(0) == rProbe && rVObj.getAt(1) == rRec3, '[$mode] restored Vector.<Object>');

		var rDict:SwfAvm2Dictionary = cast rProbe.get("dict");
		var rKeyObj:SwfAvm2Object = cast rProbe.get("keyObj");
		checkEq(rDict.get(rKeyObj), "mappedValue", '[$mode] restored Dictionary object-key lookup');
		check(rDict.get(rProbe) == rDict, '[$mode] restored Dictionary cyclic reference');

		var rDomBa:SwfAvm2ByteArray = cast rProbe.get("domBa");
		check(vm.domainMemory == rDomBa, '[$mode] restored vm.domainMemory identity');
		checkEq(rDomBa.position, 12, '[$mode] restored ByteArray.position');
		checkEq(rDomBa.data.getInt32(0), 560, '[$mode] restored domainMemory int32[0] == 560');

		// E4X XML & XMLList + shared DOM check!
		var rRootXml:SwfAvm2Xml = cast rProbe.get("rootXml");
		var rSkillList:SwfAvm2XmlList = cast rProbe.get("skillList");
		var rFirstSkill:SwfAvm2Xml = cast rProbe.get("firstSkill");
		checkEq(rSkillList.items.length, 2, '[$mode] restored XMLList length == 2');
		checkEq(swf.avm2.SwfAvm2Builtins.toString(rFirstSkill.getProperty(vm, "@dmg")), "120", '[$mode] restored XML child @dmg == 120');
		checkEq((cast (cast rRootXml.getProperty(vm, "children") : SwfAvm2Function).call([]) : SwfAvm2XmlList).items.length, 2,
			'[$mode] restored rootXml removed post-snapshot <corrupt/> child');
		// Verify live shared DOM after restore: mutating rFirstSkill.@dmg MUST reflect in rRootXml!
		rFirstSkill.setProperty("@dmg", "777");
		var rootSkillsAfter:SwfAvm2XmlList = cast rRootXml.getProperty(vm, "skill");
		checkEq(swf.avm2.SwfAvm2Builtins.toString(rootSkillsAfter.items[0].getProperty(vm, "@dmg")), "777",
			'[$mode] restored rootXml and firstSkill STILL share the exact same live XML DOM tree!');
		rFirstSkill.setProperty("@dmg", "120");
		var rSettings = SwfAvm2Xml.getSettingsRecord(vm);
		checkEq(rSettings.values.get("prettyIndent"), 6, '[$mode] restored XML.prettyIndent == 6');
		checkEq(rSettings.values.get("ignoreComments"), false, '[$mode] restored XML.ignoreComments == false');
		check((cast rRootXml.getProperty(vm, "notification") : SwfAvm2Function).call([]) != null, '[$mode] restored XML.notification closure');

		var rRegex:SwfAvm2RegExp = cast rProbe.get("regex");
		var rDt:SwfAvm2Date = cast rProbe.get("dt");
		checkEq(rRegex.lastIndex, 7, '[$mode] restored RegExp.lastIndex == 7');
		checkEq(rDt.timeMs, 1700000000123.0, '[$mode] restored Date.timeMs');
		checkEq(vm.aliasForClass("WholeVmProbe"), "pkg.HeroVO", '[$mode] restored amfAliases');
		checkEq((cast probeClassObj.get("prototype") : SwfAvm2Record).values.get("protoBonus"), 33, '[$mode] restored Class.prototype');
		checkEq(probeStatics.get("staticCount"), 88, '[$mode] restored static field == 88');

		var rSubEvt:SwfAvm2Object = cast rProbe.get("subEvt");
		check(rSubEvt.isEventObject && rSubEvt.evStopProp && !rSubEvt.evDefaultPrev && rSubEvt.evTarget == rProbe,
			'[$mode] restored AS3 Event subclass ev* flags & target');
		checkEq(rSubEvt.get("payload"), 99, '[$mode] restored Event subclass slot payload == 99');

		// UiPeer checks!
		var rSprParent:SwfAvm2Object = cast rProbe.get("sprParent");
		var rSprChild:SwfAvm2Object = cast rProbe.get("sprChild");
		checkEq(rSprParent.get("name"), sprParentName, '[$mode] restored Sprite.name');
		checkEq(rSprParent.get("x"), 45.0, '[$mode] restored Sprite.x == 45');
		checkEq(rSprParent.get("alpha"), 0.75, '[$mode] restored Sprite.alpha == 0.75');
		checkEq(rSprParent.get("numChildren"), 1, '[$mode] restored Sprite.numChildren == 1');
		check(rSprChild.get("parent") == rSprParent, '[$mode] restored Sprite child.parent link');
		var pingEv = vm.constructNative("flash.events.Event", ["ping", false, false]);
		(cast rSprParent.get("dispatchEvent") : SwfAvm2Function).call([pingEv]);
		// Only the pre-snapshot listener (seed=10, +0 on Event arg -> NaN/int coercion? No, let's check hasEventListener!)
		check((cast rSprParent.get("hasEventListener") : SwfAvm2Function).call(["ping"]) == true, '[$mode] restored EventDispatcher listener');
		checkEq(@:privateAccess rSprParent.uiPeer._listeners.get("ping").length, 1,
			'[$mode] post-snapshot extra EventDispatcher listener was cleanly rolled back!');

		var rBmd:SwfAvm2Object = cast rProbe.get("bmd");
		var rBmp:SwfAvm2Object = cast rProbe.get("bmp");
		var rTmr:SwfAvm2Object = cast rProbe.get("tmr");
		var rTf:SwfAvm2Object = cast rProbe.get("tf");
		var px:Int = (cast rBmd.get("getPixel32") : SwfAvm2Function).call([2, 1]);
		checkEq(px, (0xFFAABBCC : Int), '[$mode] restored BitmapData pixel (2,1) == 0xFFAABBCC');
		check(rBmp.get("bitmapData") == rBmd && rBmp.get("smoothing") == true, '[$mode] restored Bitmap.bitmapData & smoothing');
		checkEq(rTmr.get("delay"), 120.0, '[$mode] restored Timer.delay == 120');
		checkEq(rTf.get("text"), "READY_FIGHT", '[$mode] restored TextField.text');
		checkEq(rTf.get("textColor"), 0xFFCC00, '[$mode] restored TextField.textColor');
		checkEq(rTf.get("wordWrap"), true, '[$mode] restored TextField.wordWrap');

		var rDictMode:SwfAvm2Object = cast rProbe.get("dictModeObj");
		check(rDictMode.get("keepMe") == 123 && !rDictMode.hasDynProp("delMe"), '[$mode] restored DICT_MODE object deleted property');

		// Host token record dynamic properties + preserved native host closure!
		checkEq(hostCtrl.values.get("comboStage"), 2, '[$mode] restored hostToken dynamic property comboStage == 2');
		check(!hostCtrl.values.exists("leakedKey"), '[$mode] rolled back hostToken leakedKey');
		var pingRes = (cast hostCtrl.values.get("nativePing") : SwfAvm2Function).call([]);
		checkEq(pingRes, 777, '[$mode] preserved native host closure on hostToken record');

		// Playback, PRNG, auto-instance IDs, Whole-Method SLJIT execution & Activation closure!
		check(!vm.playback.paused && vm.playback.exitCode == null, '[$mode] restored SwfAvm2Playback state');
		checkEq(vm.logicalTick, 17, '[$mode] restored logicalTick == 17');
		checkEq(vm.logicalTickRemainder, 0.5, '[$mode] restored logicalTickRemainder == 0.5');
		checkEq(vm.nextRandom(), expRand1, '[$mode] restored bit-exact PRNG draw #1');
		checkEq(vm.nextRandom(), expRand2, '[$mode] restored bit-exact PRNG draw #2');
		var replaySprite:SwfAvm2Object = cast vm.constructNative("flash.display.Sprite", []);
		checkEq(replaySprite.get("name"), expNextSpriteName, '[$mode] restored deterministic Sprite auto-instance name');

		var replayStep1:Int = vm.invokeMethodIfPresent(rProbe, "stepWhole", [11]);
		checkEq(replayStep1, expStep1, '[$mode] post-rollback stepWhole matches pre-mutation trajectory bit-for-bit');
		var rClosure:SwfAvm2Function = cast rProbe.get("closureFn");
		checkEq(rClosure.call([5]), expClosureNext, '[$mode] post-rollback Activation closure state matches bit-for-bit (112)');
	}

	static function computeDeepVmDigest(vm:SwfAvm2Runtime, disp:SwfFighterDisplay):Int {
		var h:Int = 0x811C9DC5;
		inline function mix(v:Int):Void {
			h = (h ^ v) * 0x01000193;
		}
		mix(vm.logicalTick);
		mix(vm.rngLow);
		mix(vm.rngHigh);
		mix(vm.liveClips);
		mix(disp.targetClip != null ? disp.targetClip.currentFrame : -1);
		if (disp.targetClip != null) {
			mix(Std.int(disp.targetClip.node.x * 1000));
			mix(Std.int(disp.targetClip.node.y * 1000));
			mix(Std.int(disp.targetClip.node.scaleX * 1000));
			mix(Std.int(disp.targetClip.node.alpha * 1000));
		}
		var ids:Array<Int> = [for (id in vm.heapObjects.keys()) id];
		ids.sort((a, b) -> a - b);
		mix(ids.length);
		for (id in ids) {
			var obj = vm.heapObjects.get(id);
			if (obj == null || obj.disposed)
				continue;
			obj.syncJitDirty();
			mix(id);
			mix(obj.shape.shapeId);
			mix(obj.shape.propCount);
			for (di in 0...obj.shape.propCount) {
				var dt = obj.dynTags[di];
				mix(dt);
				if (dt == SwfAvm2Value.TAG_INT || dt == SwfAvm2Value.TAG_BOOL || dt == SwfAvm2Value.TAG_FLOAT)
					mix(Std.int(obj.dynNums[di] * 1000));
			}
			for (si in 0...obj.slotTags.length) {
				var st = obj.slotTags[si];
				if (st == SwfAvm2Value.TAG_UNSET)
					continue;
				mix(si);
				mix(st);
				if (st == SwfAvm2Value.TAG_INT || st == SwfAvm2Value.TAG_BOOL || st == SwfAvm2Value.TAG_FLOAT)
					mix(Std.int(obj.slotNums[si] * 1000));
			}
		}
		var kHost = Std.downcast(vm.host, KonanPreviewHost);
		if (kHost != null) {
			var fKeys = [for (k in kHost.fighter.keys()) k];
			fKeys.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
			mix(fKeys.length);
			for (fk in fKeys)
				mix(fk.length);
			var aKeys = [for (k in kHost.actions.keys()) k];
			aKeys.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
			mix(aKeys.length);
		}
		return h;
	}

	static function runHeavyFighterRollbackCheck(swfFile:String, mode:String, checkpoints:Array<Int>):Array<Int> {
		if (!FileSystem.exists(swfFile))
			throw 'Missing heavy fighter SWF: $swfFile';
		activeSwfFile = swfFile;
		SwfAbcToHlJit.enableMixedJit = (mode == "mixed");
		SwfAvm2Runtime.defaultJitEnabled = (mode != "off");

		Display.backend = new RollbackAuditSwfBackend();
		var opponent = FighterFactory.createFighterByPath("fighters/auditsample/config.json", 2, "dummy-p2", PlayerInputSet.defaultP2());
		var battle:Battle = cast Type.createEmptyInstance(Battle);
		battle.pendingFrameScripts = [];
		battle.battleId = "rollback-audit-battle";
		battle.rules = new game.battle.rules.BattleRules();
		battle.pendingRemoves = [];
		@:privateAccess battle.layers = Display.backend.createLayerRegistry(Display.backend.createRoot(), [
			{id: game.battle.BattleLayers.ENTITY, parent: null, tags: [], name: "entity"},
			{id: game.battle.BattleLayers.EFFECT_FRONT, parent: null, tags: [], name: "effect_front"},
			{id: game.battle.BattleLayers.SCREEN_EFFECT, parent: null, tags: [], name: "screen_effect"},
			{id: game.battle.BattleLayers.SHINE, parent: null, tags: [], name: "shine"}
		]);
		battle.entities = [opponent];
		@:privateAccess battle.teams = new Map();
		opponent.battle = battle;

		var fighter = FighterFactory.createFighterByPath("fighters/auditsample/config.json", 1, "p1-heavy", PlayerInputSet.defaultP1());
		fighter.battle = battle;
		battle.entities = [fighter, opponent];
		fighter.display.addTo(battle.entityLayer);
		@:privateAccess battle.rebuildTeams();
		fighter.getMod(TargetMod)?.lock(opponent.uid);
		opponent.getMod(TargetMod)?.lock(fighter.uid);

		var disp = Std.downcast(fighter.display.displayObject, SwfFighterDisplay);
		var vm = Std.downcast(disp?.runtime, SwfAvm2Runtime);
		var bHost = Std.downcast(vm?.host, BattleSwfHost);
		check(disp != null && vm != null && disp.targetClip != null && bHost != null, '[$swfFile][$mode] initialized fighter VM');

		var digestsOut:Array<Int> = [];
		var curFrame = 0;
		var specWindow = 20;

		for (cp in checkpoints) {
			while (curFrame < cp) {
				if (@:privateAccess disp.targetClip.disposed)
					disp.setFighterMc(disp.rootClip.getNamedClip("mc") ?? disp.rootClip);
				disp.advanceLogicalFrame(curFrame, 1.0);
				@:privateAccess battle.flushFrameScripts();
				curFrame++;
			}

			// Save full fighter EntitySnapshot (including SwfAvm2Snapshot!) AND verify haxe.Serializer safety!
			var savedState = fighter.saveState();
			var ser = new Serializer();
			ser.useCache = true;
			ser.serialize(savedState);
			check(ser.toString().length > 100, '[$swfFile][$mode] cp=$cp EntitySnapshot haxe.Serializer clean');

			var baseDigest = computeDeepVmDigest(vm, disp);
			var expFrames:Array<Int> = [];
			var expOps:Array<Int> = [];
			var expRands:Array<Float> = [];
			var expDigests:Array<Int> = [];

			// 1. Run 20 speculative frames and record full VM trajectory
			for (s in 0...specWindow) {
				if (@:privateAccess disp.targetClip.disposed)
					disp.setFighterMc(disp.rootClip.getNamedClip("mc") ?? disp.rootClip);
				var ops0 = vm.totalInstructionsExecuted;
				disp.advanceLogicalFrame(cp + s, 1.0);
				@:privateAccess battle.flushFrameScripts();
				expFrames.push(disp.targetClip.currentFrame);
				expOps.push(vm.totalInstructionsExecuted - ops0);
				expRands.push(vm.nextRandom());
				expDigests.push(computeDeepVmDigest(vm, disp));
			}

			// 2. Roll back #1 -> run a divergent mutated branch (mutating actor, host.fighter, host.actions, filters, PRNG!)
			fighter.restoreState(savedState);
			checkEq(computeDeepVmDigest(vm, disp), baseDigest, '[$swfFile][$mode] cp=$cp rollback #1 exact base digest');
			var actorPeer = vm.objectFor(disp.targetClip);
			if (actorPeer != null) {
				actorPeer.set("__divergentSpecBranch", {combo: 999, list: [1, 2, 3]});
				var glow = vm.constructNative("flash.filters.GlowFilter", [0x00FF88, 1.0, 6.0, 6.0, 2.0, 1, false, false]);
				actorPeer.set("filters", [glow]);
			}
			bHost.fighter.set("__divergentHostProp", actorPeer);
			bHost.actions.set("__divergentAction", ["dmg" => 9999]);
			bHost.fighterController.values.set("__divergentCtrlProp", "polluted");
			for (dStep in 0...8) {
				if (@:privateAccess disp.targetClip.disposed)
					disp.setFighterMc(disp.rootClip.getNamedClip("mc") ?? disp.rootClip);
				disp.advanceLogicalFrame(cp + 100 + dStep, 1.0);
				@:privateAccess battle.flushFrameScripts();
				vm.nextRandom();
				vm.nextRandom();
			}

			// 3. Roll back #2 -> verify all divergent mutations vanished & replay 20 frames bit-for-bit!
			fighter.restoreState(savedState);
			check(!bHost.fighter.exists("__divergentHostProp"), '[$swfFile][$mode] cp=$cp rolled back host.fighter mutation');
			check(!bHost.actions.exists("__divergentAction"), '[$swfFile][$mode] cp=$cp rolled back host.actions mutation');
			check(!bHost.fighterController.values.exists("__divergentCtrlProp"),
				'[$swfFile][$mode] cp=$cp rolled back $$fighter_ctrler dynamic mutation');
			var restoredActorPeer = vm.objectFor(disp.targetClip);
			if (restoredActorPeer != null)
				check(!restoredActorPeer.hasDynProp("__divergentSpecBranch"), '[$swfFile][$mode] cp=$cp rolled back actor dynamic record');
			checkEq(computeDeepVmDigest(vm, disp), baseDigest, '[$swfFile][$mode] cp=$cp rollback #2 exact base digest');

			for (s in 0...specWindow) {
				if (@:privateAccess disp.targetClip.disposed)
					disp.setFighterMc(disp.rootClip.getNamedClip("mc") ?? disp.rootClip);
				var ops0 = vm.totalInstructionsExecuted;
				disp.advanceLogicalFrame(cp + s, 1.0);
				@:privateAccess battle.flushFrameScripts();
				var curF = disp.targetClip.currentFrame;
				var curOps = vm.totalInstructionsExecuted - ops0;
				var curRand = vm.nextRandom();
				var curDig = computeDeepVmDigest(vm, disp);
				checkEq(curF, expFrames[s], '[$swfFile][$mode] cp=$cp step=$s exact replay frame');
				checkEq(curOps, expOps[s], '[$swfFile][$mode] cp=$cp step=$s exact replay gas ops');
				checkEq(curRand, expRands[s], '[$swfFile][$mode] cp=$cp step=$s bit-exact replay PRNG');
				checkEq(curDig, expDigests[s], '[$swfFile][$mode] cp=$cp step=$s bit-exact deep VM heap digest');
				digestsOut.push(curDig);
			}
			if (mode == "mixed" && cp == checkpoints[checkpoints.length - 1]) {
				var benchIters = 50;
				var vSnap = vm.captureSnapshot();
				var tCap = Timer.stamp();
				for (_ in 0...benchIters) vSnap = vm.captureSnapshot();
				var capUs = ((Timer.stamp() - tCap) * 1e6) / benchIters;
				var tRes = Timer.stamp();
				for (_ in 0...benchIters) vm.restoreSnapshot(vSnap);
				var resUs = ((Timer.stamp() - tRes) * 1e6) / benchIters;
				Sys.println('[SnapBench] $swfFile @frame=${cp + specWindow} (objs=${vSnap.objects.length}, recs=${vSnap.records.length}, arrs=${vSnap.arrays.length}): capture=${Math.round(capUs * 10) / 10} us, restore=${Math.round(resUs * 10) / 10} us');
			}
			curFrame = cp + specWindow;
		}
		Sys.println('[PASS] Heavy Fighter Rollback [$swfFile | mode=$mode]: ${checkpoints.length} checkpoints x 20 frames (double-rollback + divergent mutation) 100% bit-exact!');
		return digestsOut;
	}

	public static function main():Void {
		var t0 = Timer.stamp();
		Sys.println("================================================================================");
		Sys.println(" Here_We_Are Whole-VM Rollback Coverage & Heavy-Fighter Determinism Suite");
		Sys.println("================================================================================");

		runEveryVmDomainRollbackSuite("off");
		Sys.println('[PASS] Part 1A (Interpreter "off"): every AVM2 data type, peer, DOM, & fast-path survived rollback!');

		runEveryVmDomainRollbackSuite("mixed");
		Sys.println('[PASS] Part 1B (Whole-Method Native SLJIT "mixed"): every AVM2 data type, peer, jitHdr, & unboxed fast-path survived rollback!');

		var afilidoPath = "swf/heavycode/鑹剧化鑾夊锛坅filido锛夆€斺€旀祦鍏?swf";
		var sukunaPath = "swf/heavycode/鏂板瀹垮偐.swf";

		var afOff = runHeavyFighterRollbackCheck(afilidoPath, "off", [10, 350, 870]);
		var afMix = runHeavyFighterRollbackCheck(afilidoPath, "mixed", [10, 350, 870]);
		checkEq(afOff.length, afMix.length, "Afilido off vs mixed digest count");
		for (i in 0...afOff.length)
			checkEq(afMix[i], afOff[i], 'Afilido off vs mixed post-rollback deep VM digest #$i');
		Sys.println('[PASS] Afilido cross-engine parity: Interpreter ("off") == Whole-Method SLJIT ("mixed") across all 60 replayed frames!');

		var skOff = runHeavyFighterRollbackCheck(sukunaPath, "off", [15, 420, 1200]);
		var skMix = runHeavyFighterRollbackCheck(sukunaPath, "mixed", [15, 420, 1200]);
		checkEq(skOff.length, skMix.length, "Sukuna off vs mixed digest count");
		for (i in 0...skOff.length)
			checkEq(skMix[i], skOff[i], 'Sukuna off vs mixed post-rollback deep VM digest #$i');
		Sys.println('[PASS] Sukuna cross-engine parity: Interpreter ("off") == Whole-Method SLJIT ("mixed") across all 60 replayed frames!');

		var elapsedMs = Math.round((Timer.stamp() - t0) * 100000.0) / 100.0;
		Sys.println('================================================================================');
		Sys.println(' ALL $checks WHOLE-VM ROLLBACK & CROSS-ENGINE PARITY CHECKS PASSED in $elapsedMs ms!');
		Sys.println('================================================================================');
	}
}

private class RollbackAuditSwfBackend extends MemoryDisplayBackend {
	public function new() {
		super();
	}

	override public function createSpace(configPath:String):IAnimSpace {
		return new RollbackAuditSwfSpace();
	}
}

private class RollbackAuditSwfSpace implements IAnimSpace {
	public function new() {}
	public function initAnimPath(jsonPath:String):Void {}
	public function getAnim(symbolName:String):IAnimateData return null;

	public function existsFile(path:String):Bool
		return path == "swf/auditsample.swf" || (StringTools.startsWith(path, "swf/") && FileSystem.exists(path));

	public function loadText(path:String):String
		return null;

	public function loadBytes(path:String):Bytes
		return path == "swf/auditsample.swf" ? File.getBytes(SwfAvm2FullVmRollbackTest.activeSwfFile) : (existsFile(path) ? File.getBytes(path) : null);

	public function listFiles(path:String):Array<ResourceFile>
		return [];

	public function clear():Void {}
}

