package {
    import flash.display.Sprite;
    import flash.utils.Dictionary;
    import flash.utils.ByteArray;

    public final class JitCoverageProbe extends Sprite {
        public function JitCoverageProbe() { super(); }
        public var writes:int = 0;
        private var _meter:int = 0;
        public function get meter():int { return _meter; }
        public function set meter(value:int):void { _meter = value; }
        public var last:String = "";
        private var peer:CoveragePeer = new CoveragePeer();
        public function replace(p:CoveragePeer):void {
            peer = p;
            touch();
        }

        private function touch():void {
            last += "!";
            if (peer == null) throw "missing peer";
        }

        public function lex(n:int, label:String):String {
            var value:CoveragePeer = new CoveragePeer();
            if (n < 0) return label + Math.abs(n);
            return label + value.twist(n);
        }

        public function run(n:int, label:String = "x"):String {
            var accum:int = 0;
            for (var i:int = 0; i < n; ++i) {
                if ((i & 1) == 0) accum += CoveragePeer.scale(i, label);
                else accum -= peer.twist(i);
            }
            ++writes;
            last = label + "|" + accum + "|" + CoveragePeer.calls + "|" + peer.ticks;
            return last;
        }

        public function math(x:Number, y:Number, text:String):String {
            var a:Number = (x * y - 0.5) / (y + 1);
            var b:int = int(x) ^ int(y);
            var c:uint = (b >>> 3);
            return text + "|" + a + "|" + (b << 1) + "|" + c + "|" + (x % y);
        }

        public function formatNumbers(i:int, x:Number, text:String):String {
            return text + ((i << 3) ^ (i >>> 2)) + "|" + (x * 1.25 - 0.125);
        }

        public function choose(n:int):String {
            switch (n) {
                case 0: return "zero";
                case 1: return "one";
                case 2: return "two";
                case 3: return "three";
                case 4: return "four";
                default: return "other";
            }
        }

        public function failOnce(s:String):int {
            if (s != null) {
                ++writes;
                peer.fail();
            }
            return writes;
        }

        public function caught():int {
            try { failOnce("yes"); } catch (e:*) { return writes; }
            return -1;
        }

        public function exhaust(n:int, key:String):int {
            while (n > 0) { last = key; --n; }
            return n;
        }

        public function kernel(n:int, seed:int, mode:String):int {
            var acc:int = 0;
            for (var i:int = 0; i < n; ++i)
                acc = (acc ^ i) * 3 + seed;
            if (mode == "flip") return ~acc;
            return acc;
        }

        // Keep explicit int() lookup as a separate dynamic dispatch benchmark.
        public function explicitCast(n:int, seed:int, mode:String):int {
            var acc:int = 0;
            for (var i:int = 0; i < n; ++i)
                acc = int((acc ^ i) * 3 + seed);
            if (mode == "flip") return ~acc;
            return acc;
        }

        public function floatLoop(n:int, x:Number, mode:String):Number {
            var total:Number = 0.5;
            for (var i:int = 0; i < n; ++i)
                total = total * 1.0001 - x;
            if (mode == "abs" && total < 0) return -total;
            return total;
        }

        public function convert(x:Number, bits:int, mode:String):Number {
            var u:uint = x;
            var i:int = x;
            if (mode == "uint") return u;
            if (mode == "int") return i;
            if (mode == "truth") return x ? 1 : 0;
            if (mode == "compare") return x >= bits ? 1 : 0;
            return (i >>> bits);
        }

        public function get bounded():String {
            if (_meter < 0) return "negative";
            return "value=" + _meter;
        }

        public var resolutions:int = 0;
        public function get action():Function {
            ++resolutions;
            return peer.twist;
        }

        public function dispatch(n:int, key:String):int {
            if (key == "direct") return peer.twist(n);
            return action(n);
        }

        public function closureFor(n:int):Function {
            if (n < 0) n = -n;
            return function(delta:int):int { n += delta; return n; };
        }

        public function restSum(seed:int, ...values):int {
            for (var i:int = 0; i < values.length; ++i) seed += values[i];
            return seed;
        }

        public function argumentCount():int {
            if (arguments.length == 0) return -1;
            return arguments.length + arguments[0];
        }

        public function set bounded(s:String):void {
            if (s == "reset") _meter = 0;
            else _meter += 3;
        }

        public function indexed(i:int, name:String):String {
            var a:Array = [7, 8];
            a[2] = 45;
            a[4] = name;
            var record:Object = {};
            record[name] = a[i];
            var d:Dictionary = new Dictionary();
            d[record] = record[name];
            d[a] = 23;
            var s:String = d[record] + "|" + d[a] + "|" + a[3] + "|" + a[4];
            if (!(record in d)) return "missing";
            delete d[record];
            delete record[name];
            if (record in d || name in record) return "retained";
            return s;
        }

        public function vectors(i:int, n:int, text:String):String {
            var v:Vector.<int> = new Vector.<int>(3, true);
            var f:Vector.<Number> = new Vector.<Number>(3);
            var bytes:ByteArray = new ByteArray();
            v[i] = n;
            f[i] = v[i] / 2;
            bytes[i] = v[i];
            return text + "|" + v[i] + "|" + f[i] + "|" + bytes[i];
        }

        public function peerRead(p:CoveragePeer):int {
            return p.ticks;
        }

        public function read():int {
            return peerRead(peer);
        }

        public function enumerate(n:int):int {
            var values:Array = [n, 3, -4, 21];
            var result:int = 0;
            for each (var i:int in values) result += i;
            var data:Object = {first:result, second:2};
            if (data.first > 0) return int(data.first) * int(data.second);
            return result;
        }

        public function rgb(a:int, b:int):int {
            return CoveragePeer.pack(a, b);
        }
    }
}

final class CoveragePeer {
    public function CoveragePeer() {}
    public static var calls:int = 5;
    public var ticks:int = 0;

    public static function pack(a:int, b:int):int {
        return ((a & 255) << 8) | (b & 255);
    }

    public static function scale(n:int, text:String):int {
        ++calls;
        if (text == "neg") return -n * 3;
        return n * 3;
    }

    public function twist(n:int):int {
        ++ticks;
        return n ^ 3;
    }

    public function fail():void { throw "Expected"; }
}
