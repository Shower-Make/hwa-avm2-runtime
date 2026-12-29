package tools.geom;

/**
	纯逻辑 AABB。业务侧（battle / map / hit / mods）用的都是这一个 Bounds，
	跟渲染后端解耦：换掉 heaps 也不用改这些代码。

	API 覆盖当前 battle 代码实际用到的方法子集：
	  - 字段：xMin / yMin / xMax / yMax（可读写）
	  - 派生：x / y / width / height（getter+setter，跟 h2d.Bounds 语义一致）
	  - 方法：set / offset / intersects / intersection / isEmpty / clone / empty
	不再暴露 heaps 那份里跟碰撞库耦合的东西（Collider / Point / Ray / Circle / IBounds）。
	需要时另行加即可，别把渲染类型再拉回来。
*/
class Bounds {
	public var xMin:Float;
	public var yMin:Float;
	public var xMax:Float;
	public var yMax:Float;

	public var x(get, set):Float;
	public var y(get, set):Float;
	public var width(get, set):Float;
	public var height(get, set):Float;

	public inline function new() {
		empty();
	}

	/** 由左上角 + 宽高构造实例（与原 h2d.col.Bounds.fromValues 对齐）。 */
	public static inline function fromValues(x:Float, y:Float, width:Float, height:Float):Bounds {
		var b = new Bounds();
		b.set(x, y, width, height);
		return b;
	}

	/** 清空成"空"状态（xMax<xMin, yMax<yMin），跟 h2d.Bounds.empty 语义一致。*/
	public inline function empty():Void {
		xMin = 1e20;
		yMin = 1e20;
		xMax = -1e20;
		yMax = -1e20;
	}

	/** 由左上角 + 宽高设定。等价于 h2d.Bounds.set。*/
	public inline function set(x:Float, y:Float, width:Float, height:Float):Void {
		this.xMin = x;
		this.yMin = y;
		this.xMax = x + width;
		this.yMax = y + height;
	}

	/** 整体平移。*/
	public inline function offset(dx:Float, dy:Float):Void {
		xMin += dx;
		xMax += dx;
		yMin += dy;
		yMax += dy;
	}

	/** AABB 相交测试。含边界重合视为相交（跟原 heaps 行为一致，用 < / > 而非 <= / >=）。*/
	public inline function intersects(b:Bounds):Bool {
		return !(xMin > b.xMax || yMin > b.yMax || xMax < b.xMin || yMax < b.yMin);
	}

	/** 返回与另一 AABB 的交集矩形（与 h2d.col.Bounds.intersection 语义一致，严格分离轴置空）。 */
	public inline function intersection(b:Bounds, ?out:Bounds):Bounds {
		var res = out != null ? out : new Bounds();
		res.xMin = xMin > b.xMin ? xMin : b.xMin;
		res.yMin = yMin > b.yMin ? yMin : b.yMin;
		res.xMax = xMax < b.xMax ? xMax : b.xMax;
		res.yMax = yMax < b.yMax ? yMax : b.yMax;
		if (res.xMax < res.xMin) {
			res.xMin = 1e20;
			res.xMax = -1e20;
		}
		if (res.yMax < res.yMin) {
			res.yMin = 1e20;
			res.yMax = -1e20;
		}
		return res;
	}

	/**
		跟 h2d.Bounds.isEmpty 一样：只要有一个轴 max<=min 就算空。
		注意这不是"面积==0"—— width>0 但 height==0 也会返回 true。
	*/
	public inline function isEmpty():Bool {
		return xMax <= xMin || yMax <= yMin;
	}

	/** 复制一份。*/
	public inline function clone():Bounds {
		var b = new Bounds();
		b.xMin = xMin;
		b.yMin = yMin;
		b.xMax = xMax;
		b.yMax = yMax;
		return b;
	}

	inline function get_x():Float return xMin;
	inline function get_y():Float return yMin;
	inline function set_x(v:Float):Float {
		xMax += v - xMin;
		return xMin = v;
	}
	inline function set_y(v:Float):Float {
		yMax += v - yMin;
		return yMin = v;
	}

	inline function get_width():Float return xMax - xMin;
	inline function get_height():Float return yMax - yMin;
	inline function set_width(w:Float):Float {
		xMax = xMin + w;
		return w;
	}
	inline function set_height(h:Float):Float {
		yMax = yMin + h;
		return h;
	}
}
