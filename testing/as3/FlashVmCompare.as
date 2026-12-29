package {
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.net.SharedObject;
    import flash.system.Capabilities;
    import flash.system.fscommand;
    import flash.utils.getTimer;
    import flash.utils.setTimeout;
    import flash.text.TextField;

    // Only the standalone player runs this document class. HashLink loads the
    // exact same SWF and calls the same workload methods, using a wall clock.
    public final class FlashVmCompare extends Sprite {
        private var out:String = "HWA_COMPARE_V1|" + Capabilities.version + "|" +
            Capabilities.playerType + "|debug=" + Capabilities.isDebugger + "\n";
        private var status:TextField = new TextField();

        public function FlashVmCompare() {
            super();
            status.width = 540;
            status.height = 390;
            status.text = out + "Timing AS3 workloads...";
            addChild(status);
            setTimeout(run, 100);
        }

        private function run():void {
            try {
                var numeric:VmShootout = new VmShootout();
                var clip:DynamicClipBench = new DynamicClipBench();
                var sub:MovieClip = new MovieClip();
                clip.bindSubClip(sub);
                out += ["frames", clip.currentFrame, clip.totalFrames, sub.currentFrame, sub.totalFrames].join("|") + "\n";
                var frames:FrameWorkload = new FrameWorkload();
                frames.bind(clip);
                var hot:JitHotProbe = new JitHotProbe();
                measure(numeric, "benchObjects", 500000, 7);
                measure(numeric, "benchSelfSlots", 500000, 7);
                measure(clip, "runTimelineFrameLoop", 50000, 7);
                measure(frames, "oneStepAtATime", 10000, 7);
                measure(frames, "dispatchFrames", 10000, 7);
                measure(hot, "literals", 10000, "data");
            } catch (e:Error) {
                out += "ERROR " + e.toString() + "\n";
            }
            out += "END_HWA_COMPARE";
            trace(out);
            status.text = out;
            try {
                var store:SharedObject = SharedObject.getLocal("HwaVmCompare20261229");
                store.data.result = out;
                store.flush();
                store.close();
            } catch (err:Error) {
                status.appendText("\n" + err.toString());
            }
            setTimeout(fscommand, 1500, "quit");
        }

        private function measure(obj:Object, name:String, n:int, seed:*):void {
            var fn:Function = obj[name];
            var expected:int = fn(n, seed);
            var repetitions:int = 1;
            var start:int, dt:int, sample:int, r:int;
            var times:Array = [];
            // getTimer() resolves milliseconds. Batch complete calls until a
            // sample is long enough, then report all timings and the divisor.
            while (sample < 7) {
                start = getTimer();
                for (r = 0; r < repetitions; ++r) {
                    if (int(fn(n, seed)) != expected) throw new Error("result changed " + name);
                }
                dt = getTimer() - start;
                if (sample == 0 && dt < 35 && repetitions < 8192) {
                    repetitions *= 2;
                    continue;
                }
                times.push(dt);
                ++sample;
            }
            out += [name, n, expected, repetitions, times.join(",")].join("|") + "\n";
        }
    }
}

import flash.display.MovieClip;

final class FrameWorkload {
    private var actor:DynamicClipBench;
    public function FrameWorkload() {}
    public function bind(mc:DynamicClipBench):void {
        actor = mc;
        actor["agent"] = new FrameAgent();
    }

    // Each call also resets the state of DynamicClipBench. This measures the
    // cost of entering short methods, not a subdivision of one long loop.
    public function oneStepAtATime(n:int, seed:int):int {
        var acc:int = seed;
        for (var i:int = 0; i < n; ++i) {
            acc = actor.runTimelineFrameLoop(1, acc ^ i);
        }
        return acc;
    }

    public function dispatchFrames(n:int, seed:int):int {
        var acc:int = seed;
        actor.x = 0;
        actor.y = 0;
        actor["points"] = seed;
        for (var i:int = 0; i < n; ++i) {
            acc = update(actor, i, acc);
        }
        return acc;
    }

    private function update(mc:MovieClip, i:int, prev:int):int {
        var agent:* = mc["agent"];
        var step:int = agent.advance(prev, i);
        if ((step & 3) != 0) mc.x += (step & 7) * 0.25;
        else mc.y -= (step & 15) * 0.5;
        mc["points"] = (int(mc["points"]) + (step & 255)) & 65535;
        return (step ^ int(mc["points"]) ^ int(mc.x) ^ int(mc.y)) & 0x3fffffff;
    }
}

final class FrameAgent {
    public function FrameAgent() {}
    public function advance(prev:int, index:int):int {
        return ((prev ^ (index << 2)) + (index & 31) + 7) & 0x3fffffff;
    }
}
