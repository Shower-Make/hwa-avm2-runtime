package display.backend.memory;
import display.filter.ColorMatrix;
import display.filter.ScreenEffect;

import display.Affine2D;
import display.BlendMode;
import display.DisplayPoint;
import display.IDisplayNode;
import display.IDisplayObject;
import display.MatrixOps;
import display.filter.INodeFilters;
import display.filter.SwfFilterSpec;
import display.filter.SwfFilterSpec.SwfFilterSpecOps;

/** Pure in-memory IDisplayObject implementation for headless contract tests. */
class MemoryDisplayNode implements IDisplayObject {
	var _x:Float = 0;
	var _y:Float = 0;
	var _scaleX:Float = 1;
	var _scaleY:Float = 1;
	var _rotation:Float = 0;
	var _alpha:Float = 1;
	var _visible:Bool = true;
	var _blendMode:BlendMode = BlendMode.Alpha;
	var _parent:MemoryDisplayNode;
	// Reuse the interface view passed into addChildAt. On HashLink converting
	// the concrete child back to IDisplayNode allocates a new virtual object.
	var attachedNode:IDisplayNode;
	final children:Array<MemoryDisplayNode> = [];
	var localMatrix:Null<Affine2D>;
	var nodeFilters:INodeFilters;
	var disposed = false;

	public function new() {}

	public var x(get, set):Float;
	inline function get_x():Float return _x;
	inline function set_x(value:Float):Float return _x = value;
	public var y(get, set):Float;
	inline function get_y():Float return _y;
	inline function set_y(value:Float):Float return _y = value;
	public var scaleX(get, set):Float;
	inline function get_scaleX():Float return _scaleX;
	inline function set_scaleX(value:Float):Float return _scaleX = value;
	public var scaleY(get, set):Float;
	inline function get_scaleY():Float return _scaleY;
	inline function set_scaleY(value:Float):Float return _scaleY = value;
	public var rotation(get, set):Float;
	inline function get_rotation():Float return _rotation;
	inline function set_rotation(value:Float):Float return _rotation = value;
	public var alpha(get, set):Float;
	inline function get_alpha():Float return _alpha;
	inline function set_alpha(value:Float):Float return _alpha = value;
	public var visible(get, set):Bool;
	inline function get_visible():Bool return _visible;
	inline function set_visible(value:Bool):Bool return _visible = value;
	public var blendMode(get, set):BlendMode;
	inline function get_blendMode():BlendMode return _blendMode;
	inline function set_blendMode(value:BlendMode):BlendMode return _blendMode = value;
	public var parent(get, never):IDisplayObject;
	inline function get_parent():IDisplayObject return _parent;
	public var numChildren(get, never):Int;
	inline function get_numChildren():Int return children.length;
	public var filters(get, never):INodeFilters;
	function get_filters():INodeFilters {
		if (nodeFilters == null) nodeFilters = new MemoryNodeFilters();
		return nodeFilters;
	}

	public function getLocalMatrix():Null<Affine2D>
		return localMatrix == null ? null : MatrixOps.clone(localMatrix);

	public inline function getLocalMatrixX():Float
		return localMatrix == null ? 0.0 : localMatrix.x;

	public inline function getLocalMatrixY():Float
		return localMatrix == null ? 0.0 : localMatrix.y;

	public function setLocalMatrix(matrix:Null<Affine2D>):Void {
		if (matrix == null) localMatrix = null;
		else if (localMatrix == null) localMatrix = MatrixOps.clone(matrix);
		else {
			localMatrix.a = matrix.a;
			localMatrix.b = matrix.b;
			localMatrix.c = matrix.c;
			localMatrix.d = matrix.d;
			localMatrix.x = matrix.x;
			localMatrix.y = matrix.y;
		}
	}

	public function setScale(value:Float):Void {
		_scaleX = value;
		_scaleY = value;
	}

	public function setScrollRect(x:Float, y:Float, width:Float, height:Float):Void {
		ensureAlive();
	}

	public function clearScrollRect():Void {
		ensureAlive();
	}

	public function addChild(child:IDisplayNode):Void
		addChildAt(child, children.length);

	public function addChildAt(child:IDisplayNode, index:Int):Void {
		ensureAlive();
		if (child == null) throw "Cannot add a null child";
		if (!Std.isOfType(child, MemoryDisplayNode)) throw "Display node belongs to another backend";
		var memoryChild:MemoryDisplayNode = cast child;
		memoryChild.ensureAlive();
		if (index < 0 || index > children.length) throw "Child index out of bounds";

		var ancestor:MemoryDisplayNode = this;
		while (ancestor != null) {
			if (ancestor == memoryChild) throw "Display tree cycle";
			ancestor = ancestor._parent;
		}

		if (memoryChild._parent == this) {
			var previous = children.indexOf(memoryChild);
			children.splice(previous, 1);
			if (index > children.length) index = children.length;
		} else if (memoryChild._parent != null) {
			memoryChild._parent.removeChild(child);
		}
		children.insert(index, memoryChild);
		memoryChild._parent = this;
		memoryChild.attachedNode = child;
	}

	public function removeChild(child:IDisplayNode):Void {
		if (child == null) return;
		if (!Std.isOfType(child, MemoryDisplayNode)) throw "Display node belongs to another backend";
		var memoryChild:MemoryDisplayNode = cast child;
		if (memoryChild._parent != this) return;
		children.remove(memoryChild);
		memoryChild._parent = null;
		memoryChild.attachedNode = null;
	}

	public function getChildAt(index:Int):IDisplayNode
		return index < 0 || index >= children.length ? null : children[index].attachedNode;

	public function getChildIndex(child:IDisplayNode):Int {
		if (child == null) return -1;
		if (!Std.isOfType(child, MemoryDisplayNode)) return -1;
		return children.indexOf(cast child);
	}

	public function localToGlobal(px:Float, py:Float):DisplayPoint
		return MatrixOps.transform(globalMatrix(), px, py);

	public function globalToLocal(px:Float, py:Float):DisplayPoint
		return MatrixOps.inverseTransform(globalMatrix(), px, py);

	function globalMatrix():Affine2D {
		var local = getEffectiveLocalMatrix();
		return _parent == null ? local : MatrixOps.multiply(local, _parent.globalMatrix());
	}

	function getEffectiveLocalMatrix():Affine2D {
		if (localMatrix != null) {
			var matrix = MatrixOps.clone(localMatrix);
			matrix.a *= _scaleX;
			matrix.b *= _scaleX;
			matrix.c *= _scaleY;
			matrix.d *= _scaleY;
			if (_rotation != 0) {
				var cos = Math.cos(_rotation);
				var sin = Math.sin(_rotation);
				var a = matrix.a * cos - matrix.b * sin;
				var b = matrix.a * sin + matrix.b * cos;
				var c = matrix.c * cos - matrix.d * sin;
				var d = matrix.c * sin + matrix.d * cos;
				matrix.a = a;
				matrix.b = b;
				matrix.c = c;
				matrix.d = d;
			}
			matrix.x += _x;
			matrix.y += _y;
			return matrix;
		}
		var cos = Math.cos(_rotation);
		var sin = Math.sin(_rotation);
		return {
			a: cos * _scaleX,
			b: sin * _scaleX,
			c: -sin * _scaleY,
			d: cos * _scaleY,
			x: _x,
			y: _y,
		};
	}

	public function remove():Void {
		if (_parent != null) _parent.removeChild(attachedNode);
	}

	public function dispose():Void {
		if (disposed) return;
		disposed = true;
		while (children.length > 0) children[children.length - 1].dispose();
		if (nodeFilters != null) {
			nodeFilters.dispose();
			nodeFilters = null;
		}
		remove();
		localMatrix = null;
	}

	function ensureAlive():Void {
		if (disposed) throw "Display node has been disposed";
	}
}

private class MemoryNodeFilters implements INodeFilters {
	var isDisposed = false;
	public var swfFilters(default, null):Array<SwfFilterSpec> = [];
	public var clipMasks(default, null):Array<IDisplayNode> = [];
	public var colorTransform(default, null):Null<ColorMatrix>;
	public function new() {}
	public function setClipMasks(masks:Array<IDisplayNode>):Void {
		ensureAlive();
		clipMasks = masks == null ? [] : masks.copy();
	}
	public function setColorTransform(matrix:Null<ColorMatrix>):Void {
		ensureAlive();
		colorTransform = matrix == null ? null : matrix.copy();
	}
	public function setSwfFilters(filters:Array<SwfFilterSpec>):Void {
		ensureAlive();
		swfFilters = SwfFilterSpecOps.copyList(filters);
	}
	public function setBlur(radius:Float):Void ensureAlive();
	public function setGlow(color:Int, radius:Float, alpha:Float, strength:Float = 1.0, quality:Int = 2):Void ensureAlive();
	public function setScreenEffect(effect:ScreenEffect):Void ensureAlive();
	public function addScreenEffect(effect:ScreenEffect):Void ensureAlive();
	public function clear():Void {
		ensureAlive();
		swfFilters = [];
	}
	public function dispose():Void isDisposed = true;
	function ensureAlive():Void if (isDisposed) throw "Node filters have been disposed";
}
