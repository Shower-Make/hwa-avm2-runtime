package display.layer;

import display.IDisplayObject;

/**
 * 引擎中立、业务无关的纯抽象层级图层树实现。
 *
 * 仅依赖 `IDisplayObject` 与节点工厂函数 `(?IDisplayObject)->IDisplayObject`，
 * 在 Heaps 与无头内存后端下共享完全一致的拓扑构建、标签检索、重挂载与 z 序重排语义。
 */
class LayerRegistry implements ILayerRegistry {
	static inline var ROOT_KEY:String = "";

	public var root(default, null):IDisplayObject;

	final nodeFactory:(?IDisplayObject)->IDisplayObject;
	final _layers:Map<String, IDisplayObject> = new Map();
	final _specs:Map<String, LayerNodeSpec> = new Map();
	final _childrenByParent:Map<String, Array<String>> = new Map();

	public function new(root:IDisplayObject, nodeFactory:(?IDisplayObject)->IDisplayObject, ?specs:Array<LayerNodeSpec>) {
		this.root = root;
		this.nodeFactory = nodeFactory;
		_childrenByParent.set(ROOT_KEY, []);
		if (specs != null && specs.length > 0)
			buildFromSpecs(specs);
	}

	public static function build(root:IDisplayObject, nodeFactory:(?IDisplayObject)->IDisplayObject, ?specs:Array<LayerNodeSpec>):LayerRegistry {
		return new LayerRegistry(root, nodeFactory, specs);
	}

	static inline function normalizeParent(?parentId:String):String {
		return parentId == null ? ROOT_KEY : parentId;
	}

	static function cloneSpec(spec:LayerNodeSpec, normalizedParent:String):LayerNodeSpec {
		return {
			id: spec.id,
			parent: normalizedParent,
			tags: spec.tags != null ? spec.tags.copy() : null,
			name: spec.name,
			visible: spec.visible,
			alpha: spec.alpha
		};
	}

	/** 支持拓扑乱序输入的批量建树：父节点晚于子节点声明时自动多轮收敛挂载。 */
	function buildFromSpecs(specs:Array<LayerNodeSpec>):Void {
		var pending:Array<LayerNodeSpec> = [for (s in specs) if (s != null) s];
		while (pending.length > 0) {
			var nextPending:Array<LayerNodeSpec> = [];
			var progressed = false;
			for (s in pending) {
				var pid = normalizeParent(s.parent);
				if (pid == ROOT_KEY || _layers.exists(pid)) {
					if (addLayer(s))
						progressed = true;
				} else {
					nextPending.push(s);
				}
			}
			if (!progressed)
				break;
			pending = nextPending;
		}
	}

	public inline function get(id:String):Null<IDisplayObject> {
		return id == null ? null : _layers.get(id);
	}

	public inline function has(id:String):Bool {
		return id != null && id != ROOT_KEY && _layers.exists(id);
	}

	public function getSpec(id:String):Null<LayerNodeSpec> {
		if (id == null)
			return null;
		var s = _specs.get(id);
		return s == null ? null : cloneSpec(s, normalizeParent(s.parent));
	}

	public function getChildIds(?parentId:String):Array<String> {
		var pid = normalizeParent(parentId);
		var list = _childrenByParent.get(pid);
		return list != null ? list.copy() : [];
	}

	public function addLayer(spec:LayerNodeSpec):Bool {
		if (spec == null || spec.id == null || spec.id == ROOT_KEY || _layers.exists(spec.id))
			return false;

		var pid = normalizeParent(spec.parent);
		var parentObj:Null<IDisplayObject> = pid == ROOT_KEY ? root : _layers.get(pid);
		if (pid != ROOT_KEY && parentObj == null)
			return false;

		var node = nodeFactory(parentObj);
		if (node == null)
			return false;
		if (spec.visible != null)
			node.visible = spec.visible;
		if (spec.alpha != null)
			node.alpha = spec.alpha;

		var stored = cloneSpec(spec, pid);
		_layers.set(spec.id, node);
		_specs.set(spec.id, stored);
		_childrenByParent.set(spec.id, []);

		var siblings = _childrenByParent.get(pid);
		if (siblings == null) {
			siblings = [];
			_childrenByParent.set(pid, siblings);
		}
		siblings.push(spec.id);
		return true;
	}

	public function removeLayer(id:String):Bool {
		if (id == null || id == ROOT_KEY)
			return false;
		var node = _layers.get(id);
		var spec = _specs.get(id);
		if (node == null || spec == null)
			return false;

		var pid = normalizeParent(spec.parent);
		var siblings = _childrenByParent.get(pid);
		if (siblings != null)
			siblings.remove(id);

		var subtreeIds:Array<String> = [];
		collectSubtreeIds(id, subtreeIds);
		node.dispose();

		for (rid in subtreeIds) {
			_layers.remove(rid);
			_specs.remove(rid);
			_childrenByParent.remove(rid);
		}
		return true;
	}

	function collectSubtreeIds(id:String, out:Array<String>):Void {
		out.push(id);
		var kids = _childrenByParent.get(id);
		if (kids != null) {
			for (cid in kids.copy())
				collectSubtreeIds(cid, out);
		}
	}

	function isDescendantOf(candidateId:String, ancestorId:String):Bool {
		var cur = candidateId;
		while (cur != null && cur != ROOT_KEY) {
			if (cur == ancestorId)
				return true;
			var s = _specs.get(cur);
			cur = s != null ? normalizeParent(s.parent) : ROOT_KEY;
		}
		return false;
	}

	public function reparentLayer(id:String, ?newParentId:String, ?index:Int):Bool {
		if (id == null || id == ROOT_KEY)
			return false;
		var node = _layers.get(id);
		var spec = _specs.get(id);
		if (node == null || spec == null)
			return false;

		var targetPid = normalizeParent(newParentId);
		if (targetPid == id || (targetPid != ROOT_KEY && (!_layers.exists(targetPid) || isDescendantOf(targetPid, id))))
			return false;

		var targetParentObj:Null<IDisplayObject> = targetPid == ROOT_KEY ? root : _layers.get(targetPid);
		var oldPid = normalizeParent(spec.parent);
		var oldSiblings = _childrenByParent.get(oldPid);
		if (oldSiblings != null)
			oldSiblings.remove(id);

		var newSiblings = _childrenByParent.get(targetPid);
		if (newSiblings == null) {
			newSiblings = [];
			_childrenByParent.set(targetPid, newSiblings);
		}

		var insertIdx = index == null ? newSiblings.length : (index < 0 ? 0 : (index > newSiblings.length ? newSiblings.length : index));
		newSiblings.insert(insertIdx, id);
		spec.parent = targetPid;

		if (targetParentObj != null) {
			syncParentDisplayOrder(targetParentObj, newSiblings);
		}
		return true;
	}

	public function reorderChildren(parentId:String, orderedIds:Array<String>):Void {
		if (orderedIds == null || orderedIds.length == 0)
			return;
		var pid = normalizeParent(parentId);
		var parentObj:Null<IDisplayObject> = pid == ROOT_KEY ? root : _layers.get(pid);
		var siblings = _childrenByParent.get(pid);
		if (siblings == null || siblings.length <= 1)
			return;

		var validSet:Map<String, Bool> = new Map();
		for (sid in siblings)
			validSet.set(sid, true);

		var dedupOrdered:Array<String> = [];
		var listedSet:Map<String, Bool> = new Map();
		for (oid in orderedIds) {
			if (oid != null && validSet.exists(oid) && !listedSet.exists(oid)) {
				listedSet.set(oid, true);
				dedupOrdered.push(oid);
			}
		}
		if (dedupOrdered.length <= 1)
			return;

		// 仅在被列出的子图层原始槽位上按 orderedIds 替换，未列出的子图层严格保留原有槽位
		var cursor = 0;
		for (i in 0...siblings.length) {
			if (listedSet.exists(siblings[i])) {
				siblings[i] = dedupOrdered[cursor++];
			}
		}

		if (parentObj != null)
			syncParentDisplayOrder(parentObj, siblings);
	}

	function syncParentDisplayOrder(parentObj:IDisplayObject, orderedSiblingIds:Array<String>):Void {
		// 仅重排属于注册表的子图层节点，保留父节点上可能挂载的非注册表原生子节点相对底部/顶部位置
		var targetSlots:Array<Int> = [];
		for (sid in orderedSiblingIds) {
			var child = _layers.get(sid);
			if (child != null && child.parent == parentObj) {
				var idx = parentObj.getChildIndex(child);
				if (idx >= 0)
					targetSlots.push(idx);
			}
		}
		targetSlots.sort((a, b) -> a - b);

		if (targetSlots.length == orderedSiblingIds.length) {
			for (i in 0...orderedSiblingIds.length) {
				var child = _layers.get(orderedSiblingIds[i]);
				if (child != null)
					parentObj.addChildAt(child, targetSlots[i]);
			}
		} else {
			for (sid in orderedSiblingIds) {
				var child = _layers.get(sid);
				if (child != null)
					parentObj.addChild(child);
			}
		}
	}

	public function getByTag(tag:String):Array<IDisplayObject> {
		var result:Array<IDisplayObject> = [];
		if (tag == null || tag == "")
			return result;
		collectByTagDepthFirst(ROOT_KEY, tag, result);
		return result;
	}

	function collectByTagDepthFirst(parentKey:String, tag:String, out:Array<IDisplayObject>):Void {
		var kids = _childrenByParent.get(parentKey);
		if (kids == null)
			return;
		for (cid in kids) {
			var spec = _specs.get(cid);
			if (spec != null && spec.tags != null && spec.tags.indexOf(tag) >= 0) {
				var node = _layers.get(cid);
				if (node != null)
					out.push(node);
			}
			collectByTagDepthFirst(cid, tag, out);
		}
	}

	public function clear():Void {
		var rootKids = _childrenByParent.get(ROOT_KEY);
		if (rootKids != null) {
			for (cid in rootKids.copy()) {
				var n = _layers.get(cid);
				if (n != null)
					n.dispose();
			}
		}
		_layers.clear();
		_specs.clear();
		_childrenByParent.clear();
		_childrenByParent.set(ROOT_KEY, []);
	}
}
