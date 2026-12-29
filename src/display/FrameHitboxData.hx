package display;

import tools.geom.Bounds;

/** Named animation hitbox metadata shared between display extraction and gameplay. */
typedef NamedBounds = {
	var bounds:Bounds;
	var name:String;
}

/** Engine-neutral hitbox set extracted from a single animation frame. */
class FrameHitboxData {
	public var hurtBoxes:Array<Bounds> = [];
	public var hitBoxes:Array<NamedBounds> = [];
	public var customBoxes:Array<NamedBounds> = [];
	public var bodyBox:Bounds = null;
	/** Optional authored terrain collider, independent of the actor push box. */
	public var mapBox:Bounds = null;

	public function new() {}
}
