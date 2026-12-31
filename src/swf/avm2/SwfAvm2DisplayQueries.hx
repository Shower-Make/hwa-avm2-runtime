package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;
import swf.avm2.SwfAvm2UiPeer.UiPeerKind;

private typedef Drag = {
	var target:SwfAvm2Object;
	var dx:Float;
	var dy:Float;
	var bounds:Null<SwfAvm2Record>;
}

/** Spatial queries and input state for the current planar display backend. */
@:access(swf.avm2.SwfAvm2UiPeer)
class SwfAvm2DisplayQueries {
	public final renderPeers:Array<SwfAvm2UiPeer> = [];
	public var invalidated = false;
	public var activeDragCount(default, null):Int = 0;
	final drags:Map<Int, Drag> = [];

	public function new() {}

	public function traceRoots(enqueue:Dynamic->Void) {
		for (peer in renderPeers) enqueue(peer.owner);
		for (drag in drags) enqueue(drag.target);
	}

	public function clear() {
		renderPeers.resize(0);
		drags.clear();
		activeDragCount = 0;
		invalidated = false;
	}

	public function remove(peer:SwfAvm2UiPeer) {
		renderPeers.remove(peer);
		for (id => d in drags) if (d.target == peer.owner) {
			drags.remove(id);
			activeDragCount--;
		}
	}

	public function render() {
		if (!invalidated) return;
		invalidated = false;
		for (p in renderPeers.copy()) if (!p.owner.disposed && p.hasDirectListeners("render"))
			p.dispatchDirectOnly(SwfAvm2UiPeer.makeEventRecord("render", false, false), p.owner);
	}

	static function parentPoint(obj:SwfAvm2Object, x:Float, y:Float):SwfAvm2Record {
		var point = SwfAvm2Geometry.point(x, y);
		var parent = SwfAvm2UiPeer.parentOf(obj);
		return parent == null || parent.uiPeer == null ? point : parent.uiPeer.globalToLocalFast(point, true);
	}

	function drag(p:SwfAvm2UiPeer, a:Array<Dynamic>, touch:Bool, start:Bool) {
		var id = touch ? AS.toInt32(a[0]) : -1;
		if (!start) {
			if (drags.exists(id) && drags.get(id).target == p.owner) {
				drags.remove(id);
				activeDragCount--;
			}
			return;
		}
		var i = touch ? 1 : 0;
		var center = a.length > i && AS.truthy(a[i]);
		var bounds = a.length > i+1 ? Std.downcast(a[i+1], SwfAvm2Record) : null;
		var pt = parentPoint(p.owner, p.ctx.mouseX, p.ctx.mouseY);
		if (!drags.exists(id)) activeDragCount++;
		drags.set(id, {target:p.owner, dx:center ? 0.0 : AS.toNumber(p.owner.get("x")) - pt.gx,
			dy:center ? 0.0 : AS.toNumber(p.owner.get("y")) - pt.gy,
			bounds:bounds == null ? null : SwfAvm2Geometry.rectangle(bounds.gx, bounds.gy, bounds.gw, bounds.gh)});
		move(id, p.ctx.mouseX, p.ctx.mouseY);
	}

	public function move(id:Int, x:Float, y:Float) {
		var d = drags.get(id);
		if (d == null || d.target.disposed) return;
		var pt = parentPoint(d.target, x, y);
		x = pt.gx + d.dx;
		y = pt.gy + d.dy;
		var b = d.bounds;
		if (b != null) {
			x = Math.max(b.gx, Math.min(b.gx + b.gw, x));
			y = Math.max(b.gy, Math.min(b.gy + b.gh, y));
		}
		d.target.set("x", x);
		d.target.set("y", y);
	}

	/** Visit in painting order, including the timeline before dynamically attached children. */
	static function visit(root:SwfAvm2UiPeer, ?pt:SwfAvm2Record, inaccessible:Bool = false):Array<Dynamic> {
		var hits:Array<Dynamic> = [];
		if (root.ctx != null) root.ctx.flushDirtyTransforms();
		var pending = [root.owner];
		while (pending.length != 0) {
			var obj = pending.pop();
			if (obj == null || obj.disposed) continue;
			if (pt == null && obj.runtime != root.owner.runtime) continue;
			var p = SwfAvm2UiPeer.ensure(obj.runtime.uiContext, obj, PK_CONTAINER);
			if (pt == null) {
				if (obj.clip != null) obj.clip.stop();
			} else {
				var node = SwfAvm2UiPeer.displayNodeOf(obj);
				if (node == null || !node.visible || node.scaleX == 0 || node.scaleY == 0) continue;
				var lp = p.globalToLocalFast(pt, true);
				var s = p.scrollRect;
				if (s != null && (lp.gx < s.gx || lp.gx >= s.gx+s.gw || lp.gy < s.gy || lp.gy >= s.gy+s.gh)) continue;
				if (obj != root.owner && (obj.runtime != root.owner.runtime) == inaccessible) {
					var bounds = p.localContentBounds(false);
					if (bounds != null && lp.gx >= bounds.xMin && lp.gx < bounds.xMax && lp.gy >= bounds.yMin && lp.gy < bounds.yMax)
						hits.push(obj);
				}
			}
			var i = p.getChildCount();
			while (i > 0) pending.push(p.getChildAt(--i));
		}
		return hits;
	}

	public static function relative(p:SwfAvm2UiPeer, other:SwfAvm2Object):SwfAvm2Record {
		if (other == null || other.uiPeer == null) return null;
		function convert(x:Float, y:Float) {
			return other.uiPeer.globalToLocalFast(p.localToGlobalFast(SwfAvm2Geometry.point(x, y), true), true);
		}
		var origin = convert(0,0), x = convert(1,0), y = convert(0,1);
		var m = SwfAvm2Geometry3D.matrix3D(p.owner.runtime);
		var v:SwfAvm2Vector = m.values.get("rawData");
		v.setAt(0, x.gx - origin.gx);
		v.setAt(1, x.gy - origin.gy);
		v.setAt(4, y.gx - origin.gx);
		v.setAt(5, y.gy - origin.gy);
		v.setAt(12, origin.gx);
		v.setAt(13, origin.gy);
		return m;
	}

	public static function method(p:SwfAvm2UiPeer, name:String):SwfAvm2Function {
		var rt = p.owner.runtime;
		return new SwfAvm2Function(rt, p.owner, null, function(a):Dynamic {
			switch (name) {
				case "invalidate": if (p.ctx != null) p.ctx.queries.invalidated = true;
				case "isFocusInaccessible":
					var focus = p.ctx == null ? null : Std.downcast(p.ctx.stageFocus, SwfAvm2Object);
					return focus != null && focus.runtime != rt;
				case "stopAllMovieClips": visit(p);
				case "startDrag", "stopDrag", "startTouchDrag", "stopTouchDrag":
					if (p.ctx != null) p.ctx.queries.drag(p, a, name.indexOf("Touch") >= 0, StringTools.startsWith(name, "start"));
				default:
					var pt = Std.downcast(a[0], SwfAvm2Record);
					if (pt == null) rt.throwAvmError("TypeError", "Expected a point", 2007);
					if (name == "globalToLocal3D") {
						var local = p.globalToLocalFast(pt, true);
						return SwfAvm2Geometry3D.vector3D(local.gx, local.gy, 0, 0);
					}
					if (name == "local3DToGlobal") {
						var xy = SwfAvm2Geometry.point(AS.toNumber(pt.values.get("x")), AS.toNumber(pt.values.get("y")));
						var out = p.localToGlobalFast(xy, true);
						var z = AS.toNumber(pt.values.get("z"));
						if (z != 0 && p.ctx != null) {
							var cx = p.ctx.stageWidth/2, cy = p.ctx.stageHeight/2;
							var f = cx / Math.tan(55 * Math.PI / 360);
							out.gx = cx + (out.gx-cx) * f / (f+z);
							out.gy = cy + (out.gy-cy) * f / (f+z);
						}
						return out;
					}
					if (name == "getObjectsUnderPoint") return visit(p, pt);
					return visit(p, pt, true).length != 0;
			}
			return null;
		});
	}
}
