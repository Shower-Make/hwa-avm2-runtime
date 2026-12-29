package swf.avm2;

import swf.avm2.SwfAvm2Builtins as AS;

/** Capture and validate settings independently of host encoder availability. */
@:avm2Aliases("flash.media","H264Profile","H264Level","VideoCodec")
@:avm2String("flash.media.H264Profile.BASELINE","baseline")
@:avm2String("flash.media.H264Profile.MAIN","main")
@:avm2String("flash.media.VideoCodec.H264AVC","H264Avc")
@:avm2String("flash.media.VideoCodec.SORENSON","Sorenson")
@:avm2String("flash.media.H264Level.LEVEL_1","1")
@:avm2String("flash.media.H264Level.LEVEL_1B","1b")
@:avm2String("flash.media.H264Level.LEVEL_1_1","1.1")
@:avm2String("flash.media.H264Level.LEVEL_1_2","1.2")
@:avm2String("flash.media.H264Level.LEVEL_1_3","1.3")
@:avm2String("flash.media.H264Level.LEVEL_2","2")
@:avm2String("flash.media.H264Level.LEVEL_2_1","2.1")
@:avm2String("flash.media.H264Level.LEVEL_2_2","2.2")
@:avm2String("flash.media.H264Level.LEVEL_3","3")
@:avm2String("flash.media.H264Level.LEVEL_3_1","3.1")
@:avm2String("flash.media.H264Level.LEVEL_3_2","3.2")
@:avm2String("flash.media.H264Level.LEVEL_4","4")
@:avm2String("flash.media.H264Level.LEVEL_4_1","4.1")
@:avm2String("flash.media.H264Level.LEVEL_4_2","4.2")
@:avm2String("flash.media.H264Level.LEVEL_5","5")
@:avm2String("flash.media.H264Level.LEVEL_5_1","5.1")
class SwfAvm2VideoSettings {
	@:avm2Factory("flash.media.VideoStreamSettings")
	public static function create(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = new SwfAvm2Record().tagTypes(["VideoStreamSettings","flash.media.VideoStreamSettings"]);
		var m = r.values;
		m.set("codec","Sorenson");
		m.set("width",160);
		m.set("height",120);
		m.set("fps",15.);
		m.set("keyFrameInterval",15);
		m.set("bandwidth",16384);
		m.set("quality",0);
		return r;
	}

	@:avm2Factory("flash.media.H264VideoStreamSettings")
	public static function h264(rt:SwfAvm2Runtime,a:Array<Dynamic>):SwfAvm2Record {
		var r = create(rt,a);
		r.tagTypes(["H264VideoStreamSettings","flash.media.H264VideoStreamSettings","VideoStreamSettings","flash.media.VideoStreamSettings"]);
		r.values.set("codec","H264Avc");
		r.values.set("profile","baseline");
		r.values.set("level","2.1");
		return r;
	}

	@:avm2Method("flash.media.VideoStreamSettings.setKeyFrameInterval",0)
	@:avm2Method("flash.media.VideoStreamSettings.setMode",1)
	@:avm2Method("flash.media.VideoStreamSettings.setQuality",2)
	@:avm2Method("flash.media.H264VideoStreamSettings.setKeyFrameInterval",0)
	@:avm2Method("flash.media.H264VideoStreamSettings.setMode",1)
	@:avm2Method("flash.media.H264VideoStreamSettings.setQuality",2)
	@:avm2Method("flash.media.H264VideoStreamSettings.setProfileLevel",3)
	public static function bind(rt:SwfAvm2Runtime,r:SwfAvm2Record,op:Int):SwfAvm2Function {
		var m = r.values;
		return new SwfAvm2Function(rt,null,null,a -> {
			switch op {
				case 0:
					var k = AS.toInt32(a[0]);
					if (k < 1 || k > 300) rt.throwAvmError("RangeError","Invalid key frame interval",2006);
					m.set("keyFrameInterval",k);
				case 1:
					var w = AS.toInt32(a[0]), h = AS.toInt32(a[1]), fps = AS.toNumber(a[2]);
					if (w <= 0 || h <= 0 || fps <= 0 || !Math.isFinite(fps)) rt.throwAvmError("RangeError","Invalid video mode",2006);
					m.set("width",w);
					m.set("height",h);
					m.set("fps",fps);
				case 2:
					var b = AS.toInt32(a[0]), q = AS.toInt32(a[1]);
					if (b < 0 || q < 0 || q > 100) rt.throwAvmError("RangeError","Invalid bandwidth or quality",2006);
					m.set("bandwidth",b);
					m.set("quality",q);
				case 3:
					var profile = AS.toString(a[0]), level = AS.toString(a[1]);
					if (!["baseline","main"].contains(profile) ||
						!["1","1b","1.1","1.2","1.3","2","2.1","2.2","3","3.1","3.2","4","4.1","4.2","5","5.1"].contains(level))
						rt.throwAvmError("ArgumentError","Invalid H.264 profile or level",2004);
					m.set("profile",profile);
					m.set("level",level);
			}
			return null;
		});
	}
}
