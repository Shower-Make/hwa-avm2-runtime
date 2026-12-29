package display.filter;

/** Engine-neutral descriptions for built-in full-screen post-processing effects. */
enum ScreenEffect {
	RadialBlur(centerX:Float, centerY:Float, strength:Float, samples:Int);
	ChromaticAberration(offset:Float);
	MotionBlur(angle:Float, distance:Float, samples:Int);
	Vignette(intensity:Float, radius:Float, softness:Float);
}
