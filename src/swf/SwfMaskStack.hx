package swf;

import swf.SwfDisplayHost.SwfTimelineDisplay;
import display.IDisplayNode;
import display.IDisplayObject;
import swf.SwfModel.SwfPlacement;

/** Places children directly into their final clipDepth groups in ascending depth order. */
class SwfMaskStack {
	final root:IDisplayObject;
	final backend:SwfTimelineDisplay;
	final groups:Map<Int, MaskGroup> = [];
	final active:Array<MaskGroup> = [];
	var parent:IDisplayObject;
	var index:Int;

	public function new(root:IDisplayObject, backend:SwfTimelineDisplay) {
		this.root = root;
		this.backend = backend;
	}

	public function begin(startIndex:Int = 0):Void {
		parent = root;
		index = startIndex;
		active.resize(0);
		for (group in groups) group.used = false;
	}

	inline function place(child:IDisplayNode):Void {
		if (parent.getChildAt(index) != child) parent.addChildAt(child, index);
		index++;
	}

	public function add(placement:SwfPlacement, child:IDisplayNode):Void {
		// Like Ruffle's render_children, the upper depth is inclusive. Pop
		// innermost masks first, including multiple ranges ending together.
		while (active.length > 0 && placement.depth > active[active.length - 1].endDepth) {
			var previous = active.pop();
			parent = previous.parent;
			index = previous.next;
		}
		if (placement.clipDepth == null || placement.clipDepth <= placement.depth) {
			place(child);
			return;
		}

		var group = groups.get(placement.instanceId);
		if (group == null) {
			// Heaps installs a Hide filter on its mask source. Keep that filter
			// separate from blend modes and filters on the actual display object.
			var source = backend.createRoot();
			var content = backend.createRoot();
			content.filters.setClipMasks([source]);
			group = {source:source, content:content, parent:parent, next:0, endDepth:0, used:true};
			groups.set(placement.instanceId, group);
		}
		place(group.source);
		if (child.parent != group.source) group.source.addChild(child);
		place(group.content);
		group.used = true;
		group.parent = parent;
		group.next = index;
		group.endDepth = placement.clipDepth;
		active.push(group);
		parent = group.content;
		index = 0;
	}

	public function finish():Void {
		// Never remove a live shape on its way to another parent. Removing it
		// from an allocated Heaps scene clears its Graphics vertex buffers.
		var stale = [for (id => group in groups) if (!group.used) id];
		for (id in stale) {
			var group = groups.get(id);
			group.content.remove();
			group.source.remove();
		}
		for (id in stale) {
			var group = groups.get(id);
			group.content.dispose();
			group.source.dispose();
			groups.remove(id);
		}
		active.resize(0);
	}

	public function dispose():Void {
		for (group in groups) {
			group.content.dispose();
			group.source.dispose();
		}
		groups.clear();
		active.resize(0);
		parent = null;
	}
}

private typedef MaskGroup = {
	var source:IDisplayObject;
	var content:IDisplayObject;
	var parent:IDisplayObject;
	var next:Int;
	var endDepth:Int;
	var used:Bool;
}
