package swf.avm2.aot.gen;

import swf.avm2.aot.SwfAotSandbox;
import swf.avm2.aot.SwfAotSandbox.SwfAotObject;
import swf.avm2.aot.SwfAotSandbox.SwfAotSandboxContext;

class GeneratedPureBenchAot {
	public static inline var COMPILER_VERSION:String = "1.0.0-pure-haxe-aot";
}

@:keep
class Aot_PureBenchKernel extends SwfAotObject {
	public var f_accInt:Int = 0;
	public var f_accFloat:Float = Math.NaN;

	public function new(ctx:SwfAotSandboxContext) {
		super(ctx, "PureBenchKernel");
		if ((ctx.gas -= 9) <= 0) ctx.trapGas();
		this.f_accFloat = 0.0;
		this.f_accInt = 0;
		return;
	}

	public function m_resetOop():Void {
		if ((ctx.gas -= 9) <= 0) ctx.trapGas();
		this.f_accInt = 0;
		this.f_accFloat = 0.0;
		return;
	}

	public function m_stepFloat(p1:Float):Float {
		var r1:Float = p1;
		var r2:Float = 0.0;
		var r3:Float = 0.0;
		var r4:Float = 0.0;
		var r5:Float = 0.0;
		var r6:Int = 0;
		if ((ctx.gas -= 16) <= 0) ctx.trapGas();
		r2 = r1;
		r3 = 1.0;
		r4 = 0.5;
		r5 = 0.25;
		r6 = 0;
		while (true) {
			if ((ctx.gas -= 3) <= 0) ctx.trapGas();
			if (!((r6 < 2000))) break;
			ctx.gas -= 32;
			r4 = ((r4 * 0.999) + (r2 * 0.0001));
			r5 = ((r5 * 0.999) - (r3 * 0.0001));
			r2 = (r2 + r4);
			r3 = (r3 + r5);
			r6++;
		}
		if ((ctx.gas -= 5) <= 0) ctx.trapGas();
		return (r2 + r3);
	}

	public function m_stepInt(p1:Int):Int {
		var r1:Int = p1;
		var r2:Int = 0;
		var r3:Int = 0;
		var r4:Int = 0;
		if ((ctx.gas -= 10) <= 0) ctx.trapGas();
		r2 = r1;
		r3 = -1640531527;
		r4 = 0;
		while (true) {
			if ((ctx.gas -= 3) <= 0) ctx.trapGas();
			if (!((r4 < 2000))) break;
			ctx.gas -= 21;
			r2 = ((r2 + r4) ^ (r3 >> (3 & 31)));
			r3 = ((r3 + r2) ^ (r2 << (2 & 31)));
			r4++;
		}
		if ((ctx.gas -= 4) <= 0) ctx.trapGas();
		return (r2 ^ r3);
	}

	public function m_stepOop():Int {
		var r1:Int = 0;
		if (++ctx.callDepth > SwfAotSandboxContext.MAX_CALL_DEPTH) ctx.trapDepth();
		if ((ctx.gas -= 6) <= 0) ctx.trapGas();
		r1 = 0;
		while (true) {
			if ((ctx.gas -= 3) <= 0) ctx.trapGas();
			if (!((r1 < 2000))) break;
			ctx.gas -= 4;
			this.m_tickSlot(r1);
			r1++;
		}
		if ((ctx.gas -= 3) <= 0) ctx.trapGas();
		ctx.callDepth--;
		return this.f_accInt;
	}

	public function m_tickSlot(p1:Int):Int {
		var r1:Int = p1;
		if ((ctx.gas -= 18) <= 0) ctx.trapGas();
		this.f_accInt = (this.f_accInt + r1);
		this.f_accFloat = (this.f_accFloat + 1.5);
		return this.f_accInt;
	}

	override public function captureFields():Dynamic {
		return {
			f_accInt: this.f_accInt,
			f_accFloat: this.f_accFloat
		};
	}

	override public function restoreFields(state:Dynamic):Void {
		if (state == null) return;
		this.f_accInt = (state.f_accInt : Int);
		this.f_accFloat = (state.f_accFloat : Float);
	}

	override public function getPropDyn(name:String):Dynamic {
		return switch (name) {
			case "accInt": this.f_accInt;
			case "accFloat": this.f_accFloat;
			default: super.getPropDyn(name);
		};
	}

	override public function setPropDyn(name:String, value:Dynamic):Void {
		switch (name) {
			case "accInt": this.f_accInt = SwfAotSandboxContext.toInt32(value);
			case "accFloat": this.f_accFloat = SwfAotSandboxContext.toNumber(value);
			default: super.setPropDyn(name, value);
		}
	}

	override public function callPropDyn(name:String, args:Array<Dynamic>):Dynamic {
		switch (name) {
			case "resetOop": this.m_resetOop(); return null;
			case "stepFloat": return this.m_stepFloat(SwfAotSandboxContext.toNumber(args != null && args.length > 0 ? args[0] : null));
			case "stepInt": return this.m_stepInt(SwfAotSandboxContext.toInt32(args != null && args.length > 0 ? args[0] : null));
			case "stepOop": return this.m_stepOop();
			case "tickSlot": return this.m_tickSlot(SwfAotSandboxContext.toInt32(args != null && args.length > 0 ? args[0] : null));
			default: return super.callPropDyn(name, args);
		}
	}
}

@:keep
class Aot_RogueModFighter extends SwfAotObject {
	public var f_hp:Int = 100;
	public var f_chakra:Float = 50.5;

	public function new(ctx:SwfAotSandboxContext) {
		super(ctx, "RogueModFighter");
	}

	public function m_infiniteRecurse():Int {
		if (++ctx.callDepth > SwfAotSandboxContext.MAX_CALL_DEPTH) ctx.trapDepth();
		if ((ctx.gas -= 3) <= 0) ctx.trapGas();
		var _c1_0:Int = this.m_infiniteRecurse();
		ctx.callDepth--;
		return _c1_0;
	}

	public function m_infiniteSpin():Int {
		while (true) {
			if ((ctx.gas -= 1) <= 0) ctx.trapGas();
		}
	}

	public function m_tickCombat(p1:Int):Int {
		var r1:Int = p1;
		if ((ctx.gas -= 15) <= 0) ctx.trapGas();
		this.f_hp = (this.f_hp - r1);
		this.f_chakra = (this.f_chakra + 1.25);
		return this.f_hp;
	}

	override public function captureFields():Dynamic {
		return {
			f_hp: this.f_hp,
			f_chakra: this.f_chakra
		};
	}

	override public function restoreFields(state:Dynamic):Void {
		if (state == null) return;
		this.f_hp = (state.f_hp : Int);
		this.f_chakra = (state.f_chakra : Float);
	}

	override public function getPropDyn(name:String):Dynamic {
		return switch (name) {
			case "hp": this.f_hp;
			case "chakra": this.f_chakra;
			default: super.getPropDyn(name);
		};
	}

	override public function setPropDyn(name:String, value:Dynamic):Void {
		switch (name) {
			case "hp": this.f_hp = SwfAotSandboxContext.toInt32(value);
			case "chakra": this.f_chakra = SwfAotSandboxContext.toNumber(value);
			default: super.setPropDyn(name, value);
		}
	}

	override public function callPropDyn(name:String, args:Array<Dynamic>):Dynamic {
		switch (name) {
			case "infiniteRecurse": return this.m_infiniteRecurse();
			case "infiniteSpin": return this.m_infiniteSpin();
			case "tickCombat": return this.m_tickCombat(SwfAotSandboxContext.toInt32(args != null && args.length > 0 ? args[0] : null));
			default: return super.callPropDyn(name, args);
		}
	}
}

