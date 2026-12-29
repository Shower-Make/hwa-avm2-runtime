package swf.avm2;

import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;

/** Linkage value for a SWF symbol exposed to AVM2 code (optionally bound to a dynamically loaded branch SwfMovie). */
class SwfAvm2Asset {
	public final symbol:SwfSymbol;
	public final className:String;
	public final ownerMovie:Null<SwfMovie>;
	public var _gcMark:Int = 0;

	public function new(symbol:SwfSymbol, className:String, ?ownerMovie:SwfMovie) {
		this.symbol = symbol;
		this.className = className;
		this.ownerMovie = ownerMovie;
	}
}
