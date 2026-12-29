package swf;

import swf.SwfDisplayHost.SwfTimelineDisplay;
import display.IDisplayNode;
import display.IDisplayObject;
import swf.SwfModel.SwfFrame;
import swf.SwfModel.SwfMovie;
import swf.SwfModel.SwfSymbol;

/** Builds a first-frame snapshot into project-owned display nodes. */
class SwfDisplayTree {
	public static function buildRoot(movie:SwfMovie, backend:SwfTimelineDisplay,
			?createLeaf:SwfSymbol->IDisplayNode):IDisplayObject {
		var root = backend.createRoot();
		attachFrame(movie, movie.frames.length == 0 ? null : movie.frames[0], root, backend, createLeaf, []);
		return root;
	}

	public static function buildFrame(movie:SwfMovie, frameIndex:Int, backend:SwfTimelineDisplay,
			?createLeaf:SwfSymbol->IDisplayNode):IDisplayObject {
		var root = backend.createRoot();
		var frame = frameIndex < 0 || frameIndex >= movie.frames.length ? null : movie.frames[frameIndex];
		attachFrame(movie, frame, root, backend, createLeaf, []);
		return root;
	}

	static function attachFrame(movie:SwfMovie, frame:Null<SwfFrame>, parent:IDisplayObject,
			backend:SwfTimelineDisplay, createLeaf:Null<SwfSymbol->IDisplayNode>, ancestry:Array<SwfSymbol>):Void {
		if (frame == null) return;
		var masks = new SwfMaskStack(parent, backend);
		masks.begin();
		for (placement in frame.placements) {
			var symbol = movie.symbols.get(placement.characterId);
			var symbolMovie = movie;
			if (symbol == null) {
				var imported = movie.importedSymbols.get(placement.characterId);
				if (imported != null && imported.library != null && imported.externalCharacterId != null) {
					symbolMovie = imported.library;
					symbol = imported.library.symbols.get(imported.externalCharacterId);
				}
			}
			if (symbol == null) continue;
			var child:IDisplayNode = null;
			switch (symbol.definition) {
				case TClip(_, _, _):
					var clip = backend.createRoot();
					if (ancestry.indexOf(symbol) < 0) {
						var next = ancestry.copy();
						next.push(symbol);
						var firstFrame = symbol.frames.length == 0 ? null : symbol.frames[0];
						attachFrame(symbolMovie, firstFrame, clip, backend, createLeaf, next);
					}
					child = clip;
				default:
					// Preserve symbol structure even when no renderer-specific leaf factory is supplied.
					child = createLeaf == null ? backend.createRoot() : createLeaf(symbol);
			}
			if (child != null) {
				masks.add(placement, child);
				child.setLocalMatrix(placement.transform);
				child.alpha = placement.alpha;
				if (placement.visible != null) child.visible = placement.visible;
				if (placement.blendMode != null) SwfDisplayEffects.applyBlend(child, placement.blendMode);
				child.filters.setSwfFilters(placement.filters == null ? [] : placement.filters);
				child.filters.setColorTransform(placement.clipDepth != null && placement.clipDepth > placement.depth
					? null : placement.colorTransform);
			}
		}
		masks.finish();
	}
}
