package swf;
import format.tools.Inflate;

import format.swf.Data.ColorModel;
import format.swf.Data.JPEGData;
import format.swf.Data.Lossless;
import haxe.io.Bytes;
import display.RasterImage;

/** Native-size, straight-alpha RGBA pixels from an embedded SWF bitmap. */
class SwfBitmapData {
 public final width:Int;
 public final height:Int;
 final rgba:Bytes;

 public function new(width:Int, height:Int, rgba:Bytes) {
  if (width <= 0 || height <= 0 || rgba == null || rgba.length != width * height * 4)
   throw "Invalid decoded SWF bitmap dimensions or pixel buffer";
  this.width = width;
  this.height = height;
  this.rgba = rgba;
 }

 public inline function getARGB(x:Int, y:Int):Int {
  if (x < 0 || y < 0 || x >= width || y >= height) throw "SWF bitmap pixel is outside bounds";
  var p = (y * width + x) * 4;
  return (rgba.get(p + 3) << 24) | (rgba.get(p) << 16) | (rgba.get(p + 1) << 8) | rgba.get(p + 2);
 }

 public inline function copyRGBA():Bytes return rgba.sub(0, rgba.length);

 /** Read-only view of the underlying RGBA buffer for zero-copy GPU texture upload. */
 public inline function rawRGBA():Bytes return rgba;
}

/** Decode SWF bitmap definitions before uploading or sampling shape fills. */
class SwfBitmapDecoder {
 public static function decodeJpeg(id:Int, data:JPEGData, decodeImage:Bytes->Null<RasterImage>, ?tables:Bytes):SwfBitmapData {
  var mask:Bytes = null;
  var image = switch (data) {
   case JDJPEG1(bytes):
    if (bytes.length >= 4 && bytes.get(0) == 0xFF && bytes.get(1) == 0xD8
        && bytes.get(bytes.length - 2) == 0xFF && bytes.get(bytes.length - 1) == 0xD9) {
     // Some legacy encoders store a complete JPEG in DefineBits even though
     // the SWF format normally combines image data with the shared JPEGTables.
     bytes;
    } else {
     if (tables == null || tables.length < 2) throw 'SWF bitmap $id requires JPEGTables';
     if (bytes.length < 2) throw 'SWF bitmap $id has truncated JPEG data';
     var joined = Bytes.alloc(tables.length + bytes.length - 4);
     joined.blit(0, tables, 0, tables.length - 2);
     joined.blit(tables.length - 2, bytes, 2, bytes.length - 2);
     joined;
    }
   case JDJPEG2(bytes): bytes;
   case JDJPEG3(bytes, alpha):
    mask = alpha;
    bytes;
  };
  // Older SWF encoders sometimes prefix a JPEG with an extra EOI/SOI pair.
  if (image.length >= 6 && image.getUInt16(0) == 0xD9FF && image.getUInt16(2) == 0xD8FF
      && image.getUInt16(4) == 0xD8FF) image = image.sub(4, image.length - 4);
  var pixels = decodeImage(image);
  if (pixels == null) throw 'No image decoder for SWF bitmap $id';
  var rgba = pixels.rgba;
  if (mask != null && mask.length > 0) {
   var alpha = Inflate.run(mask);
   var count = pixels.width * pixels.height;
   // An empty zlib stream means no external mask. Keep the embedded PNG alpha.
   if (alpha.length != 0) {
    if (alpha.length != count) throw 'SWF bitmap $id has ${alpha.length} alpha bytes, expected $count';
    for (i in 0...count) rgba.set(i * 4 + 3, alpha.get(i));
   }
  }
  return new SwfBitmapData(pixels.width, pixels.height, rgba);
 }

 public static function decode(data:Lossless, lossless2:Bool):SwfBitmapData {
  if (data == null || data.width <= 0 || data.height <= 0 || data.data == null)
   throw "Invalid SWF lossless bitmap definition";
  var raw = Inflate.run(data.data);
  var rgba = Bytes.alloc(data.width * data.height * 4);
  switch (data.color) {
   case CM8Bits(colorCount): decodeIndexed(data, raw, rgba, colorCount, lossless2);
   case CM15Bits: decodeRGB555(data, raw, rgba);
   case CM24Bits: decodeRGB24(data, raw, rgba);
   case CM32Bits: decodeARGB32(data, raw, rgba);
  }
  return new SwfBitmapData(data.width, data.height, rgba);
 }

 static function decodeIndexed(data:Lossless, raw:Bytes, rgba:Bytes, colorCount:Int, lossless2:Bool):Void {
  // SWF stores the palette count minus one in the Lossless tag header.
  colorCount++;
  if (colorCount < 1 || colorCount > 256) throw 'Invalid SWF bitmap palette size $colorCount';
  var entrySize = lossless2 ? 4 : 3;
  var paletteBytes = colorCount * entrySize;
  if (raw.length < paletteBytes) throw "Truncated SWF bitmap palette";
  var palette = new Array<Int>();
  for (i in 0...colorCount) {
   var p = i * entrySize;
   var r = raw.get(p);
   var g = raw.get(p + 1);
   var b = raw.get(p + 2);
   var a = lossless2 ? raw.get(p + 3) : 255;
   palette.push((a << 24) | (r << 16) | (g << 8) | b);
  }
  var rowStride = (data.width + 3) & ~3;
  var required = paletteBytes + rowStride * data.height;
  if (raw.length < required) throw "Truncated SWF indexed bitmap pixels";
  for (y in 0...data.height) for (x in 0...data.width) {
   var index = raw.get(paletteBytes + y * rowStride + x);
   // Some Lossless2 exports use an undefined palette entry for transparent background.
   // Bytes.alloc starts transparent. Keep rejecting truncated palettes and pixel rows.
   if (index >= colorCount && lossless2) continue;
   if (index >= colorCount) throw 'SWF bitmap palette index $index exceeds palette size $colorCount';
   writePixel(rgba, (y * data.width + x) * 4, palette[index]);
  }
 }

 static function decodeRGB555(data:Lossless, raw:Bytes, rgba:Bytes):Void {
  var rowStride = ((data.width * 2 + 3) & ~3);
  if (raw.length < rowStride * data.height) throw "Truncated SWF RGB555 bitmap pixels";
  for (y in 0...data.height) for (x in 0...data.width) {
   var p = y * rowStride + x * 2;
   var packed = raw.get(p) | (raw.get(p + 1) << 8);
   var r5 = (packed >> 10) & 31;
   var g5 = (packed >> 5) & 31;
   var b5 = packed & 31;
   var r = (r5 << 3) | (r5 >> 2);
   var g = (g5 << 3) | (g5 >> 2);
   var b = (b5 << 3) | (b5 >> 2);
   writePixel(rgba, (y * data.width + x) * 4, 0xFF000000 | (r << 16) | (g << 8) | b);
  }
 }

 static function decodeRGB24(data:Lossless, raw:Bytes, rgba:Bytes):Void {
  if (raw.length < data.width * data.height * 4) throw "Truncated SWF RGB24 bitmap pixels";
  for (i in 0...data.width * data.height) {
   var p = i * 4;
   // SWF format 4/CM24 stores 0x00RRGGBB in big-endian byte order.
   var color = 0xFF000000 | (raw.get(p + 1) << 16) | (raw.get(p + 2) << 8) | raw.get(p + 3);
   writePixel(rgba, p, color);
  }
 }

 static function decodeARGB32(data:Lossless, raw:Bytes, rgba:Bytes):Void {
  if (raw.length < data.width * data.height * 4) throw "Truncated SWF ARGB32 bitmap pixels";
  for (i in 0...data.width * data.height) {
   var p = i * 4;
   var color = (raw.get(p) << 24) | (raw.get(p + 1) << 16) | (raw.get(p + 2) << 8) | raw.get(p + 3);
   writePixel(rgba, p, color);
  }
 }

 static inline function writePixel(output:Bytes, p:Int, argb:Int):Void {
  output.set(p, (argb >> 16) & 0xFF);
  output.set(p + 1, (argb >> 8) & 0xFF);
  output.set(p + 2, argb & 0xFF);
  output.set(p + 3, (argb >>> 24) & 0xFF);
 }
}
