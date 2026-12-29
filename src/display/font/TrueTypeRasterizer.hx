package display.font;

import haxe.io.Bytes;

/**
 * CFF (`OTTO` / `.otf`) INDEX 表切片描述符（零拷贝引用原始字库 `Bytes`）。
 */
@:structInit
class CffIndexSlice {
	public var baseOff:Int;
	public var count:Int;
	public var offSize:Int;
	public var dataOff:Int;

	public inline function new(baseOff:Int = -1, count:Int = 0, offSize:Int = 0, dataOff:Int = 0) {
		this.baseOff = baseOff;
		this.count = count;
		this.offSize = offSize;
		this.dataOff = dataOff;
	}
}

/**
 * 单个 TrueType (`glyf`) / OpenType (`CFF` / `OTTO`) 字库面解析器（移植自 `stb_truetype` 纯 Haxe 版）。
 *
 * 特性：
 * - 纯 Haxe 实现，零外部 C 扩展依赖，方便随时修改调优，同时兼容 HashLink JIT 与 Windows / Android `HL/C`
 * - 支持 `.ttf` / `.ttc`（二次贝塞尔 `glyf` 简单与复合字形）及 `.otf`（`OTTO` / `CFF` Type 2 三次贝塞尔 Charstrings，含 CID 中日韩 `FDArray`/`FDSelect`）
 * - 支持 Unicode `cmap` Format 12 / 4 / 6 / 0
 * - 支持传统 `kern`（Format 0 二分查找）与现代 OpenType `GPOS`（LookupType 2 PairPos 单字对与 ClassDef 字距矩阵）
 */
class TrueTypeFace {
	public static inline var TAG_TTCF:Int = 0x74746366; // 'ttcf'
	public static inline var TAG_OTTO:Int = 0x4F54544F; // 'OTTO' (OpenType CFF)
	public static inline var TAG_HEAD:Int = 0x68656164; // 'head'
	public static inline var TAG_HHEA:Int = 0x68686561; // 'hhea'
	public static inline var TAG_MAXP:Int = 0x6D617870; // 'maxp'
	public static inline var TAG_HMTX:Int = 0x686D7478; // 'hmtx'
	public static inline var TAG_LOCA:Int = 0x6C6F6361; // 'loca'
	public static inline var TAG_GLYF:Int = 0x676C7966; // 'glyf'
	public static inline var TAG_CMAP:Int = 0x636D6170; // 'cmap'
	public static inline var TAG_KERN:Int = 0x6B65726E; // 'kern'
	public static inline var TAG_GPOS:Int = 0x47504F53; // 'GPOS'
	public static inline var TAG_CFF:Int = 0x43464620;  // 'CFF '

	public final name:String;
	public final bytes:Bytes;
	public final isCff:Bool;

	public var unitsPerEm(default, null):Int = 1000;
	public var ascent(default, null):Int = 850;
	public var descent(default, null):Int = -150;
	public var lineGap(default, null):Int = 0;
	public var indexToLocFormat(default, null):Int = 0;
	public var numGlyphs(default, null):Int = 0;
	public var numHMetrics(default, null):Int = 0;

	public var hmtxOff(default, null):Int = -1;
	public var hmtxLen(default, null):Int = 0;
	public var locaOff(default, null):Int = -1;
	public var locaLen(default, null):Int = 0;
	public var glyfOff(default, null):Int = -1;
	public var glyfLen(default, null):Int = 0;
	public var kernOff(default, null):Int = -1;
	public var kernLen(default, null):Int = 0;
	public var gposOff(default, null):Int = -1;
	public var gposLen(default, null):Int = 0;

	// CFF (`OTTO` / `.otf`) 元数据
	public var cffOff(default, null):Int = -1;
	public var cffLen(default, null):Int = 0;
	public var cffCharStrings(default, null):CffIndexSlice;
	public var cffGsubrs(default, null):CffIndexSlice;
	public var cffLocalSubrs(default, null):CffIndexSlice;
	public var cffFdArray(default, null):CffIndexSlice;
	public var cffFdSelectOff(default, null):Int = -1;

	var cmapFmt12Off:Int = -1;
	var cmapFmt12Groups:Int = 0;
	var cmapFmt4Off:Int = -1;
	var cmapFmt4SegCount:Int = 0;
	var cmapFmt6Off:Int = -1;
	var cmapFmt0Off:Int = -1;

	function new(name:String, bytes:Bytes, isCff:Bool) {
		this.name = name;
		this.bytes = bytes;
		this.isCff = isCff;
		this.cffCharStrings = new CffIndexSlice();
		this.cffGsubrs = new CffIndexSlice();
		this.cffLocalSubrs = new CffIndexSlice();
		this.cffFdArray = new CffIndexSlice();
	}

	public static inline function readU16(b:Bytes, pos:Int):Int {
		return (b.get(pos) << 8) | b.get(pos + 1);
	}

	public static inline function readS16(b:Bytes, pos:Int):Int {
		var v = (b.get(pos) << 8) | b.get(pos + 1);
		return (v & 0x8000) != 0 ? (v - 0x10000) : v;
	}

	public static inline function readS32(b:Bytes, pos:Int):Int {
		return (b.get(pos) << 24) | (b.get(pos + 1) << 16) | (b.get(pos + 2) << 8) | b.get(pos + 3);
	}

	public static inline function readTag(b:Bytes, pos:Int):Int {
		return (b.get(pos) << 24) | (b.get(pos + 1) << 16) | (b.get(pos + 2) << 8) | b.get(pos + 3);
	}

	public static inline function readU32NonNeg(b:Bytes, pos:Int):Int {
		var hi = b.get(pos);
		if ((hi & 0x80) != 0)
			return -1;
		return (hi << 24) | (b.get(pos + 1) << 16) | (b.get(pos + 2) << 8) | b.get(pos + 3);
	}

	public static function fromBytes(bytes:Bytes, name:String = "ttf", preferredFaceIndex:Int = 0):Null<TrueTypeFace> {
		if (bytes == null || bytes.length < 32)
			return null;
		var topTag = readTag(bytes, 0);
		if (topTag == TAG_TTCF) {
			if (bytes.length < 16)
				return null;
			var numFonts = readU32NonNeg(bytes, 8);
			if (numFonts <= 0 || 12 + numFonts * 4 > bytes.length)
				return null;
			if (preferredFaceIndex >= 0 && preferredFaceIndex < numFonts) {
				var prefOff = readU32NonNeg(bytes, 12 + preferredFaceIndex * 4);
				var pref = parseOffsetTable(bytes, name, prefOff);
				if (pref != null)
					return pref;
			}
			for (i in 0...numFonts) {
				if (i == preferredFaceIndex)
					continue;
				var fOff = readU32NonNeg(bytes, 12 + i * 4);
				var face = parseOffsetTable(bytes, name, fOff);
				if (face != null)
					return face;
			}
			return null;
		}
		return parseOffsetTable(bytes, name, 0);
	}

	static function parseOffsetTable(bytes:Bytes, name:String, dirOff:Int):Null<TrueTypeFace> {
		if (dirOff < 0 || dirOff + 12 > bytes.length)
			return null;
		var sfntVer = readTag(bytes, dirOff);
		var isCff = (sfntVer == TAG_OTTO);
		var numTables = readU16(bytes, dirOff + 4);
		if (numTables <= 0 || dirOff + 12 + numTables * 16 > bytes.length)
			return null;

		var headOff = -1, headLen = 0;
		var hheaOff = -1, hheaLen = 0;
		var maxpOff = -1, maxpLen = 0;
		var hmtxOff = -1, hmtxLen = 0;
		var locaOff = -1, locaLen = 0;
		var glyfOff = -1, glyfLen = 0;
		var cmapOff = -1, cmapLen = 0;
		var kernOff = -1, kernLen = 0;
		var gposOff = -1, gposLen = 0;
		var cffOff = -1, cffLen = 0;

		var recPos = dirOff + 12;
		for (_ in 0...numTables) {
			var tag = readTag(bytes, recPos);
			var tOff = readU32NonNeg(bytes, recPos + 8);
			var tLen = readU32NonNeg(bytes, recPos + 12);
			recPos += 16;
			if (tOff < 0 || tLen <= 0 || tOff + tLen > bytes.length)
				continue;
			switch (tag) {
				case TAG_HEAD:
					headOff = tOff;
					headLen = tLen;
				case TAG_HHEA:
					hheaOff = tOff;
					hheaLen = tLen;
				case TAG_MAXP:
					maxpOff = tOff;
					maxpLen = tLen;
				case TAG_HMTX:
					hmtxOff = tOff;
					hmtxLen = tLen;
				case TAG_LOCA:
					locaOff = tOff;
					locaLen = tLen;
				case TAG_GLYF:
					glyfOff = tOff;
					glyfLen = tLen;
				case TAG_CMAP:
					cmapOff = tOff;
					cmapLen = tLen;
				case TAG_KERN:
					kernOff = tOff;
					kernLen = tLen;
				case TAG_GPOS:
					gposOff = tOff;
					gposLen = tLen;
				case TAG_CFF:
					cffOff = tOff;
					cffLen = tLen;
				default:
			}
		}

		if (headOff < 0 || headLen < 54 || hheaOff < 0 || hheaLen < 36 || maxpOff < 0 || maxpLen < 6
			|| hmtxOff < 0 || cmapOff < 0 || cmapLen < 4) {
			return null;
		}
		if (!isCff && (locaOff < 0 || glyfOff < 0)) {
			if (cffOff >= 0) {
				isCff = true;
			} else {
				return null;
			}
		}
		if (isCff && cffOff < 0)
			return null;

		var unitsPerEm = readU16(bytes, headOff + 18);
		if (unitsPerEm < 16 || unitsPerEm > 16384)
			return null;
		var indexToLocFormat = readS16(bytes, headOff + 50);
		if (!isCff && indexToLocFormat != 0 && indexToLocFormat != 1)
			return null;

		var ascent = readS16(bytes, hheaOff + 4);
		var descent = readS16(bytes, hheaOff + 6);
		if (descent > 0)
			descent = -descent;
		if (ascent <= 0)
			ascent = Std.int(unitsPerEm * 0.85);
		var lineGap = readS16(bytes, hheaOff + 8);
		var numHMetrics = readU16(bytes, hheaOff + 34);
		var numGlyphs = readU16(bytes, maxpOff + 4);
		if (numGlyphs <= 0 || numHMetrics <= 0)
			return null;

		var face = new TrueTypeFace(name, bytes, isCff);
		face.unitsPerEm = unitsPerEm;
		face.ascent = ascent;
		face.descent = descent;
		face.lineGap = lineGap;
		face.indexToLocFormat = indexToLocFormat;
		face.numGlyphs = numGlyphs;
		face.numHMetrics = numHMetrics;
		face.hmtxOff = hmtxOff;
		face.hmtxLen = hmtxLen;
		face.locaOff = locaOff;
		face.locaLen = locaLen;
		face.glyfOff = glyfOff;
		face.glyfLen = glyfLen;
		face.kernOff = kernOff;
		face.kernLen = kernLen;
		face.gposOff = gposOff;
		face.gposLen = gposLen;
		face.cffOff = cffOff;
		face.cffLen = cffLen;

		if (isCff) {
			var cffInit = parseCffHeader(bytes, cffOff, cffLen);
			if (cffInit == null)
				return null;
			face.cffCharStrings = cffInit.charStrings;
			face.cffGsubrs = cffInit.gsubrs;
			face.cffLocalSubrs = cffInit.localSubrs;
			face.cffFdArray = cffInit.fdArray;
			face.cffFdSelectOff = cffInit.fdSelectOff;
		}

		// Parse cmap subtables (prefer Unicode Format 12 + Unicode BMP Format 4)
		var cmapCount = readU16(bytes, cmapOff + 2);
		var fmt12Off = -1;
		var fmt12Groups = 0;
		var fmt12Score = -1;
		var fmt4Off = -1;
		var fmt4SegCount = 0;
		var fmt4Score = -1;
		var fmt6Off = -1;
		var fmt0Off = -1;

		for (i in 0...cmapCount) {
			var entryPos = cmapOff + 4 + i * 8;
			if (entryPos + 8 > cmapOff + cmapLen)
				break;
			var pid = readU16(bytes, entryPos);
			var eid = readU16(bytes, entryPos + 2);
			var relOff = readU32NonNeg(bytes, entryPos + 4);
			if (relOff < 0)
				continue;
			var subOff = cmapOff + relOff;
			if (subOff + 6 > bytes.length)
				continue;
			var fmt = readU16(bytes, subOff);
			var isUnicode = (pid == 0) || (pid == 3 && (eid == 10 || eid == 1 || eid == 0));
			if (fmt == 12 && subOff + 16 <= bytes.length) {
				var ng = readU32NonNeg(bytes, subOff + 12);
				if (ng > 0 && subOff + 16 + ng * 12 <= bytes.length) {
					var sc = (pid == 3 && eid == 10) ? 3 : (pid == 0 ? 2 : 1);
					if (sc > fmt12Score) {
						fmt12Score = sc;
						fmt12Off = subOff;
						fmt12Groups = ng;
					}
				}
			} else if (fmt == 4 && subOff + 16 <= bytes.length) {
				var segX2 = readU16(bytes, subOff + 6);
				var segs = segX2 >> 1;
				if (segs > 0 && subOff + 16 + segs * 8 <= bytes.length) {
					var sc = (pid == 3 && eid == 1) ? 4 : (pid == 0 ? 3 : (isUnicode ? 2 : 1));
					if (sc > fmt4Score) {
						fmt4Score = sc;
						fmt4Off = subOff;
						fmt4SegCount = segs;
					}
				}
			} else if (fmt == 6 && fmt6Off < 0 && subOff + 10 <= bytes.length) {
				fmt6Off = subOff;
			} else if (fmt == 0 && fmt0Off < 0 && subOff + 262 <= bytes.length) {
				fmt0Off = subOff;
			}
		}

		if (fmt12Off < 0 && fmt4Off < 0 && fmt6Off < 0 && fmt0Off < 0)
			return null;

		face.cmapFmt12Off = fmt12Off;
		face.cmapFmt12Groups = fmt12Groups;
		face.cmapFmt4Off = fmt4Off;
		face.cmapFmt4SegCount = fmt4SegCount;
		face.cmapFmt6Off = fmt6Off;
		face.cmapFmt0Off = fmt0Off;
		return face;
	}

	// =========================================================================
	// CFF (`OTTO` / `.otf`) INDEX & Top DICT 解析（`stbtt__init_cff` 纯 Haxe 移植）
	// =========================================================================

	public static function readCffOffset(b:Bytes, pos:Int, offSize:Int):Int {
		var v = 0;
		for (i in 0...offSize) {
			v = (v << 8) | b.get(pos + i);
		}
		return v;
	}

	public static function parseCffIndex(b:Bytes, pos:Int, limit:Int, outNextPos:Array<Int>):CffIndexSlice {
		if (pos < 0 || pos + 2 > limit)
			return new CffIndexSlice();
		var count = readU16(b, pos);
		if (count == 0) {
			outNextPos[0] = pos + 2;
			return new CffIndexSlice(pos, 0, 0, pos + 2);
		}
		if (pos + 3 > limit)
			return new CffIndexSlice();
		var offSize = b.get(pos + 2);
		if (offSize < 1 || offSize > 4)
			return new CffIndexSlice();
		var offTableEnd = pos + 3 + (count + 1) * offSize;
		if (offTableEnd > limit)
			return new CffIndexSlice();
		var dataOff = offTableEnd - 1;
		var lastOff = readCffOffset(b, pos + 3 + count * offSize, offSize);
		var endPos = dataOff + lastOff;
		if (lastOff < 1 || endPos > limit)
			return new CffIndexSlice();
		outNextPos[0] = endPos;
		return new CffIndexSlice(pos, count, offSize, dataOff);
	}

	public static inline function getCffIndexEntry(b:Bytes, idx:CffIndexSlice, i:Int, outRange:Array<Int>):Bool {
		if (idx.baseOff < 0 || i < 0 || i >= idx.count)
			return false;
		var p = idx.baseOff + 3 + i * idx.offSize;
		var s = idx.dataOff + readCffOffset(b, p, idx.offSize);
		var e = idx.dataOff + readCffOffset(b, p + idx.offSize, idx.offSize);
		if (s < 0 || e < s || e > b.length)
			return false;
		outRange[0] = s;
		outRange[1] = e;
		return true;
	}

	public static inline function getCffSubrBias(count:Int):Int {
		return count < 1240 ? 107 : (count < 33900 ? 1131 : 32768);
	}

	static function cffDictGetInts(b:Bytes, start:Int, end:Int, targetOp:Int, outVals:Array<Int>):Int {
		var pos = start;
		var operands:Array<Int> = [];
		while (pos < end) {
			var b0 = b.get(pos++);
			if (b0 >= 32 && b0 <= 246) {
				operands.push(b0 - 139);
			} else if (b0 >= 247 && b0 <= 250) {
				if (pos >= end) break;
				operands.push((b0 - 247) * 256 + b.get(pos++) + 108);
			} else if (b0 >= 251 && b0 <= 254) {
				if (pos >= end) break;
				operands.push(-(b0 - 251) * 256 - b.get(pos++) - 108);
			} else if (b0 == 28) {
				if (pos + 2 > end) break;
				operands.push(readS16(b, pos));
				pos += 2;
			} else if (b0 == 29) {
				if (pos + 4 > end) break;
				operands.push(readS32(b, pos));
				pos += 4;
			} else if (b0 == 30) {
				while (pos < end) {
					var nib = b.get(pos++);
					if ((nib & 0xF0) == 0xF0 || (nib & 0x0F) == 0x0F)
						break;
				}
				operands.push(0);
			} else if (b0 <= 21) {
				var op = b0;
				if (b0 == 12) {
					if (pos >= end) break;
					op = 1200 + b.get(pos++);
				}
				if (op == targetOp) {
					var n = operands.length;
					for (k in 0...n)
						outVals[k] = operands[k];
					return n;
				}
				operands.resize(0);
			}
		}
		return 0;
	}

	static function parseCffPrivateSubrs(b:Bytes, cffOff:Int, cffEnd:Int, dictStart:Int, dictEnd:Int):CffIndexSlice {
		var priv:Array<Int> = [0, 0];
		var n = cffDictGetInts(b, dictStart, dictEnd, 18, priv);
		if (n < 2 || priv[0] <= 0 || priv[1] <= 0)
			return new CffIndexSlice();
		var pOff = cffOff + priv[1];
		var pEnd = pOff + priv[0];
		if (pOff < cffOff || pEnd > cffEnd)
			return new CffIndexSlice();
		var subrOffArr:Array<Int> = [0];
		var sn = cffDictGetInts(b, pOff, pEnd, 19, subrOffArr);
		if (sn < 1 || subrOffArr[0] <= 0)
			return new CffIndexSlice();
		var nextTmp:Array<Int> = [0];
		return parseCffIndex(b, pOff + subrOffArr[0], cffEnd, nextTmp);
	}

	static function parseCffHeader(b:Bytes, cffOff:Int, cffLen:Int):Null<{
		charStrings:CffIndexSlice,
		gsubrs:CffIndexSlice,
		localSubrs:CffIndexSlice,
		fdArray:CffIndexSlice,
		fdSelectOff:Int
	}> {
		var cffEnd = cffOff + cffLen;
		if (cffOff + 4 > cffEnd || cffEnd > b.length)
			return null;
		var major = b.get(cffOff);
		var hdrSize = b.get(cffOff + 2);
		if (major != 1 || hdrSize < 4 || cffOff + hdrSize > cffEnd)
			return null;

		var cursor:Array<Int> = [cffOff + hdrSize];
		var nameIdx = parseCffIndex(b, cursor[0], cffEnd, cursor);
		if (nameIdx.baseOff < 0)
			return null;
		var topDictIdx = parseCffIndex(b, cursor[0], cffEnd, cursor);
		if (topDictIdx.baseOff < 0 || topDictIdx.count < 1)
			return null;
		var strIdx = parseCffIndex(b, cursor[0], cffEnd, cursor);
		if (strIdx.baseOff < 0)
			return null;
		var gsubrs = parseCffIndex(b, cursor[0], cffEnd, cursor);
		if (gsubrs.baseOff < 0)
			return null;

		var tdRange:Array<Int> = [0, 0];
		if (!getCffIndexEntry(b, topDictIdx, 0, tdRange))
			return null;

		var vals:Array<Int> = [0, 0];
		if (cffDictGetInts(b, tdRange[0], tdRange[1], 17, vals) < 1 || vals[0] <= 0)
			return null;
		var nextTmp:Array<Int> = [0];
		var charStrings = parseCffIndex(b, cffOff + vals[0], cffEnd, nextTmp);
		if (charStrings.baseOff < 0 || charStrings.count <= 0)
			return null;

		var cstype:Array<Int> = [2];
		if (cffDictGetInts(b, tdRange[0], tdRange[1], 1206, cstype) >= 1 && cstype[0] != 2)
			return null;

		var fdArray = new CffIndexSlice();
		var fdSelectOff = -1;
		var fdArrVals:Array<Int> = [0];
		var fdSelVals:Array<Int> = [0];
		if (cffDictGetInts(b, tdRange[0], tdRange[1], 1236, fdArrVals) >= 1
			&& cffDictGetInts(b, tdRange[0], tdRange[1], 1237, fdSelVals) >= 1
			&& fdArrVals[0] > 0 && fdSelVals[0] > 0) {
			fdArray = parseCffIndex(b, cffOff + fdArrVals[0], cffEnd, nextTmp);
			if (cffOff + fdSelVals[0] < cffEnd)
				fdSelectOff = cffOff + fdSelVals[0];
		}

		var localSubrs = parseCffPrivateSubrs(b, cffOff, cffEnd, tdRange[0], tdRange[1]);
		return {
			charStrings: charStrings,
			gsubrs: gsubrs,
			localSubrs: localSubrs,
			fdArray: fdArray,
			fdSelectOff: fdSelectOff
		};
	}

	public function getCffGlyphSubrs(gid:Int):CffIndexSlice {
		if (cffFdSelectOff < 0 || cffFdArray.count <= 0)
			return cffLocalSubrs;
		var cffEnd = cffOff + cffLen;
		if (cffFdSelectOff + 1 > cffEnd)
			return cffLocalSubrs;
		var fmt = bytes.get(cffFdSelectOff);
		var fdIdx = -1;
		if (fmt == 0) {
			if (cffFdSelectOff + 1 + gid < cffEnd)
				fdIdx = bytes.get(cffFdSelectOff + 1 + gid);
		} else if (fmt == 3) {
			if (cffFdSelectOff + 3 <= cffEnd) {
				var nRanges = readU16(bytes, cffFdSelectOff + 1);
				var p = cffFdSelectOff + 3;
				if (p + nRanges * 3 + 2 <= cffEnd) {
					for (i in 0...nRanges) {
						var first = readU16(bytes, p);
						var fd = bytes.get(p + 2);
						var nextFirst = readU16(bytes, p + 3);
						if (gid >= first && gid < nextFirst) {
							fdIdx = fd;
							break;
						}
						p += 3;
					}
				}
			}
		}
		if (fdIdx < 0 || fdIdx >= cffFdArray.count)
			return cffLocalSubrs;
		var fdRange:Array<Int> = [0, 0];
		if (!getCffIndexEntry(bytes, cffFdArray, fdIdx, fdRange))
			return cffLocalSubrs;
		return parseCffPrivateSubrs(bytes, cffOff, cffEnd, fdRange[0], fdRange[1]);
	}

	// =========================================================================
	// Unicode -> Glyph 索引、度量与 `kern` / `GPOS` 字距查询
	// =========================================================================

	public function getGlyphIndex(codepoint:Int):Int {
		if (codepoint <= 0)
			return 0;

		if (cmapFmt12Off >= 0) {
			var gid12 = lookupFormat12(codepoint);
			if (gid12 > 0 && gid12 < numGlyphs)
				return gid12;
		}
		if (cmapFmt4Off >= 0 && codepoint <= 0xFFFF) {
			var gid4 = lookupFormat4(codepoint);
			if (gid4 > 0 && gid4 < numGlyphs)
				return gid4;
		}
		if (cmapFmt6Off >= 0 && codepoint <= 0xFFFF) {
			var first = readU16(bytes, cmapFmt6Off + 6);
			var count = readU16(bytes, cmapFmt6Off + 8);
			if (codepoint >= first && codepoint < first + count) {
				var p = cmapFmt6Off + 10 + (codepoint - first) * 2;
				if (p + 2 <= bytes.length) {
					var gid6 = readU16(bytes, p);
					if (gid6 > 0 && gid6 < numGlyphs)
						return gid6;
				}
			}
		}
		if (cmapFmt0Off >= 0 && codepoint < 256) {
			var gid0 = bytes.get(cmapFmt0Off + 6 + codepoint);
			if (gid0 > 0 && gid0 < numGlyphs)
				return gid0;
		}
		return 0;
	}

	function lookupFormat12(cp:Int):Int {
		var base = cmapFmt12Off + 16;
		var lo = 0;
		var hi = cmapFmt12Groups - 1;
		while (lo <= hi) {
			var mid = (lo + hi) >> 1;
			var gPos = base + mid * 12;
			var startCode = readU32NonNeg(bytes, gPos);
			if (cp < startCode) {
				hi = mid - 1;
			} else {
				var endCode = readU32NonNeg(bytes, gPos + 4);
				if (cp > endCode) {
					lo = mid + 1;
				} else {
					var startGid = readU32NonNeg(bytes, gPos + 8);
					return startGid >= 0 ? (startGid + (cp - startCode)) : 0;
				}
			}
		}
		return 0;
	}

	function lookupFormat4(cp:Int):Int {
		var segs = cmapFmt4SegCount;
		var segX2 = segs << 1;
		var endCodeBase = cmapFmt4Off + 14;
		var startCodeBase = endCodeBase + segX2 + 2;
		var idDeltaBase = startCodeBase + segX2;
		var idRangeBase = idDeltaBase + segX2;

		var lo = 0;
		var hi = segs - 1;
		var found = -1;
		while (lo <= hi) {
			var mid = (lo + hi) >> 1;
			var endCode = readU16(bytes, endCodeBase + (mid << 1));
			if (cp <= endCode) {
				found = mid;
				hi = mid - 1;
			} else {
				lo = mid + 1;
			}
		}
		if (found < 0)
			return 0;

		var off2 = found << 1;
		var startCode = readU16(bytes, startCodeBase + off2);
		if (cp < startCode)
			return 0;

		var idDelta = readS16(bytes, idDeltaBase + off2);
		var idRangeOffset = readU16(bytes, idRangeBase + off2);
		if (idRangeOffset == 0) {
			return (cp + idDelta) & 0xFFFF;
		}
		var glyphAddr = idRangeBase + off2 + idRangeOffset + ((cp - startCode) << 1);
		if (glyphAddr < 0 || glyphAddr + 2 > bytes.length)
			return 0;
		var gid = readU16(bytes, glyphAddr);
		if (gid == 0)
			return 0;
		return (gid + idDelta) & 0xFFFF;
	}

	public function getAdvanceWidth(gid:Int):Int {
		if (gid < 0)
			gid = 0;
		var idx = gid < numHMetrics ? gid : (numHMetrics - 1);
		var pos = hmtxOff + (idx << 2);
		if (pos + 2 > hmtxOff + hmtxLen || pos + 2 > bytes.length)
			return unitsPerEm;
		return readU16(bytes, pos);
	}

	public function getKernAdvance(gid1:Int, gid2:Int):Int {
		if (gid1 <= 0 || gid2 <= 0)
			return 0;
		if (gposOff >= 0) {
			var gk = lookupGposKern(gid1, gid2);
			if (gk != 0)
				return gk;
		}
		if (kernOff >= 0) {
			return lookupLegacyKern(gid1, gid2);
		}
		return 0;
	}

	function lookupLegacyKern(gid1:Int, gid2:Int):Int {
		var kEnd = kernOff + kernLen;
		if (kernOff + 18 > kEnd || kEnd > bytes.length)
			return 0;
		if (readU16(bytes, kernOff + 2) < 1)
			return 0;
		if (readU16(bytes, kernOff + 8) != 1)
			return 0;
		var nPairs = readU16(bytes, kernOff + 10);
		if (nPairs <= 0 || kernOff + 18 + nPairs * 6 > kEnd)
			return 0;

		var needleHi = gid1;
		var needleLo = gid2;
		var lo = 0;
		var hi = nPairs - 1;
		while (lo <= hi) {
			var mid = (lo + hi) >> 1;
			var p = kernOff + 18 + mid * 6;
			var left = readU16(bytes, p);
			var right = readU16(bytes, p + 2);
			if (needleHi < left || (needleHi == left && needleLo < right)) {
				hi = mid - 1;
			} else if (needleHi > left || (needleHi == left && needleLo > right)) {
				lo = mid + 1;
			} else {
				return readS16(bytes, p + 4);
			}
		}
		return 0;
	}

	static function lookupOpenTypeCoverageIndex(b:Bytes, covOff:Int, limit:Int, gid:Int):Int {
		if (covOff < 0 || covOff + 4 > limit)
			return -1;
		var fmt = readU16(b, covOff);
		var cnt = readU16(b, covOff + 2);
		if (fmt == 1) {
			if (covOff + 4 + cnt * 2 > limit)
				return -1;
			var lo = 0, hi = cnt - 1;
			while (lo <= hi) {
				var mid = (lo + hi) >> 1;
				var g = readU16(b, covOff + 4 + (mid << 1));
				if (gid < g) hi = mid - 1;
				else if (gid > g) lo = mid + 1;
				else return mid;
			}
		} else if (fmt == 2) {
			if (covOff + 4 + cnt * 6 > limit)
				return -1;
			var lo = 0, hi = cnt - 1;
			while (lo <= hi) {
				var mid = (lo + hi) >> 1;
				var p = covOff + 4 + mid * 6;
				var startG = readU16(b, p);
				var endG = readU16(b, p + 2);
				if (gid < startG) hi = mid - 1;
				else if (gid > endG) lo = mid + 1;
				else return readU16(b, p + 4) + gid - startG;
			}
		}
		return -1;
	}

	static function lookupOpenTypeClassDef(b:Bytes, clsOff:Int, limit:Int, gid:Int):Int {
		if (clsOff < 0 || clsOff + 4 > limit)
			return 0;
		var fmt = readU16(b, clsOff);
		if (fmt == 1) {
			if (clsOff + 6 > limit) return 0;
			var startG = readU16(b, clsOff + 2);
			var cnt = readU16(b, clsOff + 4);
			if (gid >= startG && gid < startG + cnt && clsOff + 6 + cnt * 2 <= limit)
				return readU16(b, clsOff + 6 + ((gid - startG) << 1));
		} else if (fmt == 2) {
			var cnt = readU16(b, clsOff + 2);
			if (clsOff + 4 + cnt * 6 > limit) return 0;
			var lo = 0, hi = cnt - 1;
			while (lo <= hi) {
				var mid = (lo + hi) >> 1;
				var p = clsOff + 4 + mid * 6;
				var startG = readU16(b, p);
				var endG = readU16(b, p + 2);
				if (gid < startG) hi = mid - 1;
				else if (gid > endG) lo = mid + 1;
				else return readU16(b, p + 4);
			}
		}
		return 0;
	}

	function lookupGposKern(gid1:Int, gid2:Int):Int {
		var gEnd = gposOff + gposLen;
		if (gposOff + 10 > gEnd || gEnd > bytes.length)
			return 0;
		if (readU16(bytes, gposOff) != 1)
			return 0;
		var lookupListRel = readU16(bytes, gposOff + 8);
		var lookupList = gposOff + lookupListRel;
		if (lookupList + 2 > gEnd)
			return 0;
		var lookupCount = readU16(bytes, lookupList);
		if (lookupList + 2 + lookupCount * 2 > gEnd)
			return 0;

		var totalKern = 0;
		for (li in 0...lookupCount) {
			var lOff = lookupList + readU16(bytes, lookupList + 2 + (li << 1));
			if (lOff + 6 > gEnd)
				continue;
			var lookupType = readU16(bytes, lOff);
			var subCount = readU16(bytes, lOff + 4);
			if (lookupType != 2 && lookupType != 9)
				continue;
			if (lOff + 6 + subCount * 2 > gEnd)
				continue;

			for (si in 0...subCount) {
				var st = lOff + readU16(bytes, lOff + 6 + (si << 1));
				var effType = lookupType;
				if (effType == 9) {
					if (st + 8 > gEnd || readU16(bytes, st) != 1)
						continue;
					effType = readU16(bytes, st + 2);
					var extDelta = readU32NonNeg(bytes, st + 4);
					if (effType != 2 || extDelta < 0)
						continue;
					st += extDelta;
				}
				if (st + 10 > gEnd)
					continue;
				var posFmt = readU16(bytes, st);
				var covIdx = lookupOpenTypeCoverageIndex(bytes, st + readU16(bytes, st + 2), gEnd, gid1);
				if (covIdx < 0)
					continue;
				var vf1 = readU16(bytes, st + 4);
				var vf2 = readU16(bytes, st + 6);
				if (vf1 != 4 || vf2 != 0)
					continue;

				if (posFmt == 1) {
					var pairSetCount = readU16(bytes, st + 8);
					if (covIdx >= pairSetCount || st + 10 + pairSetCount * 2 > gEnd)
						continue;
					var pairSet = st + readU16(bytes, st + 10 + (covIdx << 1));
					if (pairSet + 2 > gEnd)
						continue;
					var pvCount = readU16(bytes, pairSet);
					if (pairSet + 2 + pvCount * 4 > gEnd)
						continue;
					var lo = 0, hi = pvCount - 1;
					while (lo <= hi) {
						var mid = (lo + hi) >> 1;
						var pv = pairSet + 2 + (mid << 2);
						var secondG = readU16(bytes, pv);
						if (gid2 < secondG) hi = mid - 1;
						else if (gid2 > secondG) lo = mid + 1;
						else {
							totalKern += readS16(bytes, pv + 2);
							break;
						}
					}
				} else if (posFmt == 2 && st + 16 <= gEnd) {
					var cls1Off = st + readU16(bytes, st + 8);
					var cls2Off = st + readU16(bytes, st + 10);
					var c1Count = readU16(bytes, st + 12);
					var c2Count = readU16(bytes, st + 14);
					var c1 = lookupOpenTypeClassDef(bytes, cls1Off, gEnd, gid1);
					var c2 = lookupOpenTypeClassDef(bytes, cls2Off, gEnd, gid2);
					if (c1 >= 0 && c1 < c1Count && c2 >= 0 && c2 < c2Count) {
						var cell = st + 16 + ((c1 * c2Count + c2) << 1);
						if (cell + 2 <= gEnd)
							totalKern += readS16(bytes, cell);
					}
				}
			}
		}
		return totalKern;
	}

	public function getGlyphRange(gid:Int):{start:Int, end:Int} {
		if (isCff || gid < 0 || gid >= numGlyphs)
			return {start: 0, end: 0};
		if (indexToLocFormat == 0) {
			var p = locaOff + (gid << 1);
			if (p + 4 > locaOff + locaLen || p + 4 > bytes.length)
				return {start: 0, end: 0};
			var s = readU16(bytes, p) << 1;
			var e = readU16(bytes, p + 2) << 1;
			return {start: s, end: e};
		} else {
			var p = locaOff + (gid << 2);
			if (p + 8 > locaOff + locaLen || p + 8 > bytes.length)
				return {start: 0, end: 0};
			var s = readU32NonNeg(bytes, p);
			var e = readU32NonNeg(bytes, p + 4);
			if (s < 0 || e < s)
				return {start: 0, end: 0};
			return {start: s, end: e};
		}
	}
}

/**
 * 纯 Haxe 运行时矢量字体光栅化器（完整移植自 Sean Barrett `stb_truetype` v2 精确梯形解析面积抗锯齿算法）。
 *
 * 相比旧版 4× 离散纵向超采样：
 * 1. **256 级连续 2D 梯形解析面积覆盖（Exact Box-Filter Analytic Area Coverage）**：
 *    直接对像素格子 `[x, x+1] x [y, y+1]` 积分有向梯形面积，彻底消除小字号中文横画（“一、二、三、口”）粗细跳变与发虚。
 * 2. **桶排序活动边表（Bucket-Sorted Active Edge List）**：
 *    每条边按起始行 `floor(y0)` O(1) 入桶，单行仅遍历当前跨行活动边一次（无需 4 倍重复内循环），复杂汉字 CPU 光栅速度提升数倍。
 * 3. **随时可调的纯 Haxe 视觉参数（`gamma`、`stemDarken`、`contrast`、`flatnessPx`）**：
 *    预烘焙 1024 阶查找表，既弥补无 Hinting 小字号在 sRGB 混合下的发灰偏细，又绝不溢出背景光晕。
 * 4. **同时支持 TrueType 二次贝塞尔 (`glyf`) 与 OpenType 三次贝塞尔 (`CFF` Type 2 Charstrings)**。
 */
class TrueTypeRasterizer {
	static inline var MAX_GLYPH_DIM:Int = 256;
	static inline var MAX_COMPOSITE_DEPTH:Int = 8;
	static inline var MAX_BEZIER_DEPTH:Int = 7;
	static inline var MAX_CFF_CALL_DEPTH:Int = 16;
	static inline var LUT_STEPS:Int = 1024;

	// =========================================================================
	// 可随时在纯 Haxe 中热调的视觉与排版参数（也可调 FontManager.setRasterStyle 一键刷新）
	// =========================================================================

	/** Alpha 覆盖率 Gamma 校正（1.0 = 线性面积；1.35~1.45 = 透明白底图集下深浅游戏 UI 最佳清晰度） */
	public var gamma(default, null):Float = 1.38;

	/** 小字号（< 26px）自适应笔画微加深系数（0.0 = 关闭；0.05~0.10 = 显著改善小字号中文横细发灰） */
	public var stemDarken(default, null):Float = 0.065;

	/** 边缘对比度微调（1.0 = 标准 stb_truetype 盒式滤波；1.03~1.08 轻微收紧半透明边缘） */
	public var contrast(default, null):Float = 1.05;

	/** 二次/三次贝塞尔曲线自适应细分平坦度阈值（像素，越小圆弧越细腻） */
	public var flatnessPx:Float = 0.16;

	/** 单相位图集下默认关闭 0.25px 小数步进，确保同行后续汉字严格锁定整数物理像素网格而不触发双线性半像素糊边 */
	public var quarterPixelAdvance:Bool = false;

	// 当前已准备好的字形元数据（零每次调用对象分配）
	public var hasGlyph:Bool = false;
	public var bmpWidth:Int = 0;
	public var bmpHeight:Int = 0;
	public var ix0:Int = 0;
	public var iy0:Int = 0;
	public var advancePx:Float = 0.0;
	public var currentPixelSize:Int = 16;
	public var chosenFace:Null<TrueTypeFace> = null;
	public var chosenGlyphId:Int = 0;

	// 复用轮廓有向边缓冲（局部位图坐标，严格保证 edgeY0 < edgeY1）
	var edgeCount:Int = 0;
	final edgeX0:Array<Float> = [];
	final edgeY0:Array<Float> = [];
	final edgeX1:Array<Float> = [];
	final edgeY1:Array<Float> = [];
	final edgeFdx:Array<Float> = [];
	final edgeSy:Array<Float> = [];

	// 桶排序活动边链表缓冲（零分配）
	final rowHead:Array<Int> = [];
	final edgeNextInBucket:Array<Int> = [];
	final activeEdges:Array<Int> = [];

	// stb_truetype v2 双缓冲解析面积扫描线
	final scanline:Array<Float> = [];
	final scanlineFill:Array<Float> = [];

	// 简单字形 (`glyf`) 解码复用缓冲
	final endPtsBuf:Array<Int> = [];
	final flagsBuf:Array<Int> = [];
	final ptXBuf:Array<Float> = [];
	final ptYBuf:Array<Float> = [];
	final ptOnBuf:Array<Bool> = [];

	// OpenType CFF Type 2 虚拟机复用栈
	final cffStack:Array<Float> = [];
	final cffTmpRange:Array<Int> = [0, 0];
	var cffCurX:Float = 0.0;
	var cffCurY:Float = 0.0;
	var cffStartX:Float = 0.0;
	var cffStartY:Float = 0.0;
	var cffContourOpen:Bool = false;
	var cffStems:Int = 0;
	var cffClearedOnce:Bool = false;

	// 1024 阶预烘焙 Gamma + Contrast 查找表
	final gammaLut:Array<Int> = [for (_ in 0...(LUT_STEPS + 1)) 0];

	var minEdgeX:Float = 0.0;
	var minEdgeY:Float = 0.0;
	var maxEdgeX:Float = 0.0;
	var maxEdgeY:Float = 0.0;

	public function new() {
		rebuildGammaLut();
	}

	public function setStyle(
		gamma:Float = 1.38,
		stemDarken:Float = 0.065,
		contrast:Float = 1.05,
		flatnessPx:Float = 0.16
	):Void {
		this.gamma = gamma < 0.5 ? 0.5 : (gamma > 3.0 ? 3.0 : gamma);
		this.stemDarken = stemDarken < 0.0 ? 0.0 : (stemDarken > 0.45 ? 0.45 : stemDarken);
		this.contrast = contrast < 0.7 ? 0.7 : (contrast > 1.6 ? 1.6 : contrast);
		this.flatnessPx = flatnessPx < 0.05 ? 0.05 : (flatnessPx > 1.0 ? 1.0 : flatnessPx);
		rebuildGammaLut();
	}

	function rebuildGammaLut():Void {
		var invGamma = 1.0 / gamma;
		for (i in 0...(LUT_STEPS + 1)) {
			var t = i / (LUT_STEPS : Float);
			if (contrast != 1.0) {
				t = (t - 0.5) * contrast + 0.5;
				if (t < 0.0) t = 0.0;
				else if (t > 1.0) t = 1.0;
			}
			var g = Math.pow(t, invGamma);
			var a = Math.round(g * 255.0);
			gammaLut[i] = a < 0 ? 0 : (a > 255 ? 255 : a);
		}
	}

	public function prepareCodepoint(faces:Array<TrueTypeFace>, codepoint:Int, pixelSize:Int):Bool {
		hasGlyph = false;
		bmpWidth = 0;
		bmpHeight = 0;
		ix0 = 0;
		iy0 = 0;
		advancePx = 0.0;
		edgeCount = 0;
		currentPixelSize = pixelSize;
		chosenFace = null;
		chosenGlyphId = 0;

		if (faces == null || faces.length == 0 || pixelSize <= 0)
			return false;

		if (codepoint == 0x20 || codepoint == 0xA0) {
			for (f in faces) {
				var sgid = f.getGlyphIndex(0x20);
				if (sgid > 0) {
					var sScale = pixelSize / f.unitsPerEm;
					var rawAdv = f.getAdvanceWidth(sgid) * sScale;
					advancePx = Math.max(1.0, quarterPixelAdvance ? Math.round(rawAdv * 4.0) * 0.25 : Math.round(rawAdv));
					chosenFace = f;
					chosenGlyphId = sgid;
					hasGlyph = true;
					return true;
				}
			}
			advancePx = Math.max(1.0, Math.round(pixelSize * 0.33));
			hasGlyph = true;
			return true;
		}
		if (codepoint == 0x3000) {
			advancePx = pixelSize;
			hasGlyph = true;
			return true;
		}
		if (codepoint == 0x09) {
			advancePx = Math.max(4.0, Math.round(pixelSize * 1.32));
			hasGlyph = true;
			return true;
		}

		var face:TrueTypeFace = null;
		var gid:Int = 0;
		for (f in faces) {
			var g = f.getGlyphIndex(codepoint);
			if (g > 0) {
				face = f;
				gid = g;
				break;
			}
		}

		if (face == null || gid <= 0)
			return false;

		chosenFace = face;
		chosenGlyphId = gid;

		var scale:Float = pixelSize / face.unitsPerEm;
		var rawAdv = face.getAdvanceWidth(gid) * scale;
		var isCjkGrid = (codepoint >= 0x2E80 && codepoint <= 0x9FFF) || (codepoint >= 0xF900 && codepoint <= 0xFFE6);
		advancePx = Math.max(1.0, (!isCjkGrid && quarterPixelAdvance) ? Math.round(rawAdv * 4.0) * 0.25 : Math.round(rawAdv));

		minEdgeX = 1e9;
		minEdgeY = 1e9;
		maxEdgeX = -1e9;
		maxEdgeY = -1e9;

		if (face.isCff) {
			appendCffGlyphEdges(face, gid, scale, -scale);
		} else {
			appendGlyphEdges(face, gid, scale, 0.0, 0.0, -scale, 0.0, 0.0, 0);
		}

		if (edgeCount == 0 || minEdgeX >= maxEdgeX || minEdgeY >= maxEdgeY) {
			bmpWidth = 0;
			bmpHeight = 0;
			hasGlyph = true;
			return true;
		}

		ix0 = Math.floor(minEdgeX);
		iy0 = Math.floor(minEdgeY);
		var ix1 = Math.ceil(maxEdgeX);
		var iy1 = Math.ceil(maxEdgeY);

		bmpWidth = ix1 - ix0;
		bmpHeight = iy1 - iy0;
		if (bmpWidth > MAX_GLYPH_DIM)
			bmpWidth = MAX_GLYPH_DIM;
		if (bmpHeight > MAX_GLYPH_DIM)
			bmpHeight = MAX_GLYPH_DIM;

		var ox:Float = ix0;
		var oy:Float = iy0;
		for (i in 0...edgeCount) {
			var x0 = edgeX0[i] - ox;
			var x1 = edgeX1[i] - ox;
			var y0 = edgeY0[i] - oy;
			var y1 = edgeY1[i] - oy;
			edgeX0[i] = x0;
			edgeX1[i] = x1;
			edgeY0[i] = y0;
			edgeY1[i] = y1;
			edgeFdx[i] = (x1 - x0) / (y1 - y0);
		}

		hasGlyph = true;
		return true;
	}

	// =========================================================================
	// `stb_truetype` v2 精确梯形解析面积抗锯齿光栅核
	// =========================================================================

	inline function integrateClippedSegment(x0:Float, x1:Float, dy:Float, sy:Float, maxW:Int):Void {
		if (dy > 0.0) {
			var d = sy * dy;
			var xmin = x0 < x1 ? x0 : x1;
			var xmax = x0 < x1 ? x1 : x0;

			if (xmax <= 0.0) {
				scanlineFill[0] += d;
			} else if (xmin < maxW) {
				var effDy = dy;
				if (xmin < 0.0) {
					var fracLeft = (-xmin) / (xmax - xmin);
					var dyLeft = effDy * fracLeft;
					scanlineFill[0] += sy * dyLeft;
					effDy -= dyLeft;
					d = sy * effDy;
					xmin = 0.0;
				}
				if (xmax > maxW) {
					var fracIn = (maxW - xmin) / (xmax - xmin);
					effDy *= fracIn;
					d = sy * effDy;
					xmax = maxW;
				}

				if (effDy > 0.0) {
					var x0i = Std.int(xmin);
					var x1i = Std.int(xmax);
					if (x0i == x1i || (x1i == x0i + 1 && xmax == (x1i : Float))) {
						if (x0i < maxW) {
							scanline[x0i] += d * ((x0i + 1.0) - 0.5 * (xmin + xmax));
							scanlineFill[x0i + 1] += d;
						}
					} else {
						var invSpan = 1.0 / (xmax - xmin);
						var stepD = d * invSpan;

						var w0 = (x0i + 1.0) - xmin;
						scanline[x0i] += 0.5 * w0 * w0 * stepD;

						var limit = x1i < maxW ? x1i : maxW;
						var xi = x0i + 1;
						var baseAccum = (xi - xmin + 0.5) * stepD;
						while (xi < limit) {
							scanline[xi] += baseAccum;
							baseAccum += stepD;
							xi++;
						}

						if (x1i < maxW) {
							var wLast = xmax - x1i;
							var beforeD = (x1i - xmin) * stepD;
							scanline[x1i] += beforeD + wLast * (1.0 - 0.5 * wLast) * stepD;
							scanlineFill[x1i + 1] += d;
						}
					}
				}
			}
		}
	}

	public function blitPreparedGlyph(
		dstBytes:Bytes,
		dstBaseOffset:Int,
		dstStride:Int,
		dstHeight:Int,
		dstX:Int,
		dstY:Int
	):Void {
		if (!hasGlyph || bmpWidth <= 0 || bmpHeight <= 0 || edgeCount <= 0 || dstBytes == null)
			return;

		var w = bmpWidth;
		var h = bmpHeight;

		while (scanline.length < w + 1)
			scanline.push(0.0);
		while (scanlineFill.length < w + 2)
			scanlineFill.push(0.0);
		while (rowHead.length < h)
			rowHead.push(-1);
		while (edgeNextInBucket.length < edgeCount)
			edgeNextInBucket.push(-1);

		for (r in 0...h)
			rowHead[r] = -1;

		for (ei in 0...edgeCount) {
			var y0 = edgeY0[ei];
			var y1 = edgeY1[ei];
			if (y1 <= 0.0 || y0 >= h)
				continue;
			var startRow = y0 <= 0.0 ? 0 : Std.int(y0);
			if (startRow >= h)
				continue;
			edgeNextInBucket[ei] = rowHead[startRow];
			rowHead[startRow] = ei;
		}

		var autoDarken:Float = 0.0;
		if (stemDarken > 0.0 && currentPixelSize < 26) {
			var factor = (26.0 - currentPixelSize) / 14.0;
			if (factor > 1.0)
				factor = 1.0;
			autoDarken = 4.0 * stemDarken * factor;
		}

		var activeCount = 0;

		for (py in 0...h) {
			var bucketEi = rowHead[py];
			while (bucketEi >= 0) {
				if (activeCount >= activeEdges.length)
					activeEdges.push(bucketEi);
				else
					activeEdges[activeCount] = bucketEi;
				activeCount++;
				bucketEi = edgeNextInBucket[bucketEi];
			}

			if (activeCount == 0)
				continue;

			var scanTop:Float = py;
			var scanBot:Float = py + 1.0;
			var drawRow = (dstY + py >= 0 && dstY + py < dstHeight);

			if (drawRow) {
				for (px in 0...w) {
					scanline[px] = 0.0;
					scanlineFill[px] = 0.0;
				}
				scanlineFill[w] = 0.0;
			}

			var idx = 0;
			while (idx < activeCount) {
				var ei = activeEdges[idx];
				var ey1 = edgeY1[ei];
				if (ey1 <= scanTop) {
					activeCount--;
					activeEdges[idx] = activeEdges[activeCount];
					continue;
				}

				if (drawRow) {
					var ey0 = edgeY0[ei];
					var yTop = ey0 > scanTop ? ey0 : scanTop;
					var yBot = ey1 < scanBot ? ey1 : scanBot;
					var dy = yBot - yTop;
					if (dy > 1e-6) {
						var baseEx0 = edgeX0[ei];
						var fdx = edgeFdx[ei];
						var xTop = baseEx0 + (yTop - ey0) * fdx;
						var xBot = baseEx0 + (yBot - ey0) * fdx;
						integrateClippedSegment(xTop, xBot, dy, edgeSy[ei], w);
					}
				}

				if (ey1 <= scanBot) {
					activeCount--;
					activeEdges[idx] = activeEdges[activeCount];
				} else {
					idx++;
				}
			}

			if (!drawRow)
				continue;

			var sum:Float = 0.0;
			var rowByteBase = dstBaseOffset + (((dstY + py) * dstStride + dstX) << 2);
			for (px in 0...w) {
				sum += scanlineFill[px];
				var dstPx = dstX + px;
				if (dstPx < 0 || dstPx >= dstStride)
					continue;
				var cov = sum + scanline[px];
				if (cov < 0.0)
					cov = -cov;
				if (cov > 0.0015) {
					if (cov > 1.0)
						cov = 1.0;
					else if (autoDarken > 0.0)
						cov += autoDarken * cov * (1.0 - cov);
					var lutIdx = Std.int(cov * LUT_STEPS + 0.5);
					if (lutIdx > LUT_STEPS)
						lutIdx = LUT_STEPS;
					var alpha = gammaLut[lutIdx];
					if (alpha > 0) {
						var pOff = rowByteBase + (px << 2);
						dstBytes.set(pOff, 255);
						dstBytes.set(pOff + 1, 255);
						dstBytes.set(pOff + 2, 255);
						dstBytes.set(pOff + 3, alpha);
					}
				}
			}
		}
	}

	// =========================================================================
	// TrueType (`glyf`) 简单与复合轮廓解码
	// =========================================================================

	function appendGlyphEdges(
		face:TrueTypeFace,
		gid:Int,
		m00:Float,
		m01:Float,
		m10:Float,
		m11:Float,
		dx:Float,
		dy:Float,
		depth:Int
	):Void {
		if (depth > MAX_COMPOSITE_DEPTH)
			return;
		var range = face.getGlyphRange(gid);
		if (range.start >= range.end)
			return;

		var b = face.bytes;
		var gOff = face.glyfOff + range.start;
		var gEnd = face.glyfOff + range.end;
		if (gOff + 10 > gEnd || gEnd > b.length)
			return;

		var numContours = TrueTypeFace.readS16(b, gOff);
		if (numContours == 0)
			return;

		if (numContours > 0) {
			decodeSimpleGlyph(b, gOff, gEnd, numContours, m00, m01, m10, m11, dx, dy);
		} else {
			var pos = gOff + 10;
			var flags = 0x0020;
			while ((flags & 0x0020) != 0) {
				if (pos + 4 > gEnd)
					break;
				flags = TrueTypeFace.readU16(b, pos);
				var compGid = TrueTypeFace.readU16(b, pos + 2);
				pos += 4;

				var arg1:Int = 0;
				var arg2:Int = 0;
				var argsAreWords = (flags & 0x0001) != 0;
				var argsAreXY = (flags & 0x0002) != 0;
				if (argsAreWords) {
					if (pos + 4 > gEnd)
						break;
					arg1 = argsAreXY ? TrueTypeFace.readS16(b, pos) : TrueTypeFace.readU16(b, pos);
					arg2 = argsAreXY ? TrueTypeFace.readS16(b, pos + 2) : TrueTypeFace.readU16(b, pos + 2);
					pos += 4;
				} else {
					if (pos + 2 > gEnd)
						break;
					var u1 = b.get(pos);
					var u2 = b.get(pos + 1);
					pos += 2;
					if (argsAreXY) {
						arg1 = (u1 & 0x80) != 0 ? (u1 - 256) : u1;
						arg2 = (u2 & 0x80) != 0 ? (u2 - 256) : u2;
					} else {
						arg1 = u1;
						arg2 = u2;
					}
				}

				var ca:Float = 1.0;
				var cb:Float = 0.0;
				var cc:Float = 0.0;
				var cd:Float = 1.0;
				if ((flags & 0x0008) != 0) {
					if (pos + 2 > gEnd)
						break;
					ca = TrueTypeFace.readS16(b, pos) / 16384.0;
					cd = ca;
					pos += 2;
				} else if ((flags & 0x0040) != 0) {
					if (pos + 4 > gEnd)
						break;
					ca = TrueTypeFace.readS16(b, pos) / 16384.0;
					cd = TrueTypeFace.readS16(b, pos + 2) / 16384.0;
					pos += 4;
				} else if ((flags & 0x0080) != 0) {
					if (pos + 8 > gEnd)
						break;
					ca = TrueTypeFace.readS16(b, pos) / 16384.0;
					cb = TrueTypeFace.readS16(b, pos + 2) / 16384.0;
					cc = TrueTypeFace.readS16(b, pos + 4) / 16384.0;
					cd = TrueTypeFace.readS16(b, pos + 6) / 16384.0;
					pos += 8;
				}

				var tx:Float = argsAreXY ? arg1 : 0.0;
				var ty:Float = argsAreXY ? arg2 : 0.0;

				var nm00 = m00 * ca + m01 * cb;
				var nm01 = m00 * cc + m01 * cd;
				var nm10 = m10 * ca + m11 * cb;
				var nm11 = m10 * cc + m11 * cd;
				var ndx = m00 * tx + m01 * ty + dx;
				var ndy = m10 * tx + m11 * ty + dy;

				appendGlyphEdges(face, compGid, nm00, nm01, nm10, nm11, ndx, ndy, depth + 1);
			}
		}
	}

	function decodeSimpleGlyph(
		b:Bytes,
		gOff:Int,
		gEnd:Int,
		numContours:Int,
		m00:Float,
		m01:Float,
		m10:Float,
		m11:Float,
		dx:Float,
		dy:Float
	):Void {
		var endPtsPos = gOff + 10;
		if (endPtsPos + numContours * 2 + 2 > gEnd)
			return;

		while (endPtsBuf.length < numContours)
			endPtsBuf.push(0);
		for (c in 0...numContours) {
			endPtsBuf[c] = TrueTypeFace.readU16(b, endPtsPos + (c << 1));
		}

		var numPoints = endPtsBuf[numContours - 1] + 1;
		if (numPoints <= 0 || numPoints > 16384)
			return;

		var instrLen = TrueTypeFace.readU16(b, endPtsPos + (numContours << 1));
		var pos = endPtsPos + (numContours << 1) + 2 + instrLen;
		if (pos > gEnd)
			return;

		while (flagsBuf.length < numPoints)
			flagsBuf.push(0);
		while (ptXBuf.length < numPoints) {
			ptXBuf.push(0.0);
			ptYBuf.push(0.0);
			ptOnBuf.push(false);
		}

		var pi = 0;
		while (pi < numPoints) {
			if (pos >= gEnd)
				return;
			var fl = b.get(pos++);
			flagsBuf[pi++] = fl;
			if ((fl & 0x08) != 0) {
				if (pos >= gEnd)
					return;
				var rep = b.get(pos++);
				for (_ in 0...rep) {
					if (pi < numPoints)
						flagsBuf[pi++] = fl;
				}
			}
		}

		var curFx:Int = 0;
		for (i in 0...numPoints) {
			var fl = flagsBuf[i];
			if ((fl & 0x02) != 0) {
				if (pos >= gEnd)
					return;
				var d = b.get(pos++);
				curFx += ((fl & 0x10) != 0) ? d : -d;
			} else if ((fl & 0x10) == 0) {
				if (pos + 2 > gEnd)
					return;
				curFx += TrueTypeFace.readS16(b, pos);
				pos += 2;
			}
			ptXBuf[i] = curFx;
			ptOnBuf[i] = (fl & 0x01) != 0;
		}

		var curFy:Int = 0;
		for (i in 0...numPoints) {
			var fl = flagsBuf[i];
			if ((fl & 0x04) != 0) {
				if (pos >= gEnd)
					return;
				var d = b.get(pos++);
				curFy += ((fl & 0x20) != 0) ? d : -d;
			} else if ((fl & 0x20) == 0) {
				if (pos + 2 > gEnd)
					return;
				curFy += TrueTypeFace.readS16(b, pos);
				pos += 2;
			}
			var fx = ptXBuf[i];
			var fy:Float = curFy;
			ptXBuf[i] = m00 * fx + m01 * fy + dx;
			ptYBuf[i] = m10 * fx + m11 * fy + dy;
		}

		var cStart = 0;
		for (c in 0...numContours) {
			var cEnd = endPtsBuf[c];
			if (cEnd >= numPoints)
				break;
			if (cEnd - cStart + 1 >= 2) {
				flattenContour(cStart, cEnd);
			}
			cStart = cEnd + 1;
		}
	}

	function flattenContour(cStart:Int, cEnd:Int):Void {
		var startX:Float;
		var startY:Float;
		var firstIdx:Int;
		var lastIdx:Int;

		if (ptOnBuf[cStart]) {
			startX = ptXBuf[cStart];
			startY = ptYBuf[cStart];
			firstIdx = cStart + 1;
			lastIdx = cEnd;
		} else if (ptOnBuf[cEnd]) {
			startX = ptXBuf[cEnd];
			startY = ptYBuf[cEnd];
			firstIdx = cStart;
			lastIdx = cEnd - 1;
		} else {
			startX = 0.5 * (ptXBuf[cEnd] + ptXBuf[cStart]);
			startY = 0.5 * (ptYBuf[cEnd] + ptYBuf[cStart]);
			firstIdx = cStart;
			lastIdx = cEnd;
		}

		var curX = startX;
		var curY = startY;
		var hasOff = false;
		var ctrlX = 0.0;
		var ctrlY = 0.0;

		var i = firstIdx;
		while (i <= lastIdx) {
			var px = ptXBuf[i];
			var py = ptYBuf[i];
			if (ptOnBuf[i]) {
				if (hasOff) {
					emitQuadBezier(curX, curY, ctrlX, ctrlY, px, py, 0);
					hasOff = false;
				} else {
					emitLine(curX, curY, px, py);
				}
				curX = px;
				curY = py;
			} else {
				if (hasOff) {
					var midX = 0.5 * (ctrlX + px);
					var midY = 0.5 * (ctrlY + py);
					emitQuadBezier(curX, curY, ctrlX, ctrlY, midX, midY, 0);
					curX = midX;
					curY = midY;
				}
				ctrlX = px;
				ctrlY = py;
				hasOff = true;
			}
			i++;
		}

		if (hasOff) {
			emitQuadBezier(curX, curY, ctrlX, ctrlY, startX, startY, 0);
		} else if (curX != startX || curY != startY) {
			emitLine(curX, curY, startX, startY);
		}
	}

	// =========================================================================
	// OpenType CFF (`OTTO` / `.otf`) Type 2 Charstring 三次贝塞尔轮廓解释器
	// =========================================================================

	function appendCffGlyphEdges(face:TrueTypeFace, gid:Int, sx:Float, sy:Float):Void {
		if (!TrueTypeFace.getCffIndexEntry(face.bytes, face.cffCharStrings, gid, cffTmpRange))
			return;
		var cStart = cffTmpRange[0];
		var cEnd = cffTmpRange[1];
		var localSubrs = face.getCffGlyphSubrs(gid);

		cffCurX = 0.0;
		cffCurY = 0.0;
		cffStartX = 0.0;
		cffStartY = 0.0;
		cffContourOpen = false;
		cffStems = 0;
		cffClearedOnce = false;

		runCffCharstring(face, localSubrs, cStart, cEnd, sx, sy, 0, 0);
		closeCffContour(sx, sy);
	}

	inline function closeCffContour(sx:Float, sy:Float):Void {
		if (cffContourOpen) {
			if (cffCurX != cffStartX || cffCurY != cffStartY) {
				emitLine(cffCurX * sx, cffCurY * sy, cffStartX * sx, cffStartY * sy);
			}
			cffContourOpen = false;
		}
	}

	inline function cffMoveTo(nx:Float, ny:Float, sx:Float, sy:Float):Void {
		closeCffContour(sx, sy);
		cffCurX = nx;
		cffCurY = ny;
		cffStartX = nx;
		cffStartY = ny;
		cffContourOpen = true;
	}

	inline function cffLineTo(nx:Float, ny:Float, sx:Float, sy:Float):Void {
		emitLine(cffCurX * sx, cffCurY * sy, nx * sx, ny * sy);
		cffCurX = nx;
		cffCurY = ny;
	}

	inline function cffCubicTo(
		x1:Float, y1:Float,
		x2:Float, y2:Float,
		x3:Float, y3:Float,
		sx:Float, sy:Float
	):Void {
		emitCubicBezier(
			cffCurX * sx, cffCurY * sy,
			x1 * sx, y1 * sy,
			x2 * sx, y2 * sy,
			x3 * sx, y3 * sy,
			0
		);
		cffCurX = x3;
		cffCurY = y3;
	}

	function runCffCharstring(
		face:TrueTypeFace,
		localSubrs:CffIndexSlice,
		start:Int,
		end:Int,
		sx:Float,
		sy:Float,
		spIn:Int,
		depth:Int
	):Int {
		if (depth > MAX_CFF_CALL_DEPTH)
			return spIn;
		var b = face.bytes;
		var pos = start;
		var sp = spIn;

		while (pos < end) {
			var b0 = b.get(pos++);
			if (b0 >= 32) {
				var val:Float;
				if (b0 <= 246) {
					val = b0 - 139;
				} else if (b0 <= 250) {
					if (pos >= end) break;
					val = (b0 - 247) * 256 + b.get(pos++) + 108;
				} else if (b0 <= 254) {
					if (pos >= end) break;
					val = -(b0 - 251) * 256 - b.get(pos++) - 108;
				} else {
					if (pos + 4 > end) break;
					val = TrueTypeFace.readS32(b, pos) / 65536.0;
					pos += 4;
				}
				if (sp >= cffStack.length) cffStack.push(val);
				else cffStack[sp] = val;
				sp++;
			} else if (b0 == 28) {
				if (pos + 2 > end) break;
				var val28:Float = TrueTypeFace.readS16(b, pos);
				pos += 2;
				if (sp >= cffStack.length) cffStack.push(val28);
				else cffStack[sp] = val28;
				sp++;
			} else {
				switch (b0) {
					case 1, 18, 3, 23:
						cffClearedOnce = true;
						cffStems += (sp >> 1);
						sp = 0;

					case 19, 20:
						cffClearedOnce = true;
						cffStems += (sp >> 1);
						sp = 0;
						pos += (cffStems + 7) >> 3;

					case 21:
						cffClearedOnce = true;
						if (sp >= 2) {
							cffMoveTo(cffCurX + cffStack[sp - 2], cffCurY + cffStack[sp - 1], sx, sy);
						}
						sp = 0;

					case 22:
						cffClearedOnce = true;
						if (sp >= 1) {
							cffMoveTo(cffCurX + cffStack[sp - 1], cffCurY, sx, sy);
						}
						sp = 0;

					case 4:
						cffClearedOnce = true;
						if (sp >= 1) {
							cffMoveTo(cffCurX, cffCurY + cffStack[sp - 1], sx, sy);
						}
						sp = 0;

					case 5:
						var i = 0;
						while (i + 1 < sp) {
							cffLineTo(cffCurX + cffStack[i], cffCurY + cffStack[i + 1], sx, sy);
							i += 2;
						}
						sp = 0;

					case 6, 7:
						var horiz = (b0 == 6);
						var i = 0;
						while (i < sp) {
							if (horiz) cffLineTo(cffCurX + cffStack[i], cffCurY, sx, sy);
							else cffLineTo(cffCurX, cffCurY + cffStack[i], sx, sy);
							horiz = !horiz;
							i++;
						}
						sp = 0;

					case 8:
						var i = 0;
						while (i + 5 < sp) {
							var x1 = cffCurX + cffStack[i];
							var y1 = cffCurY + cffStack[i + 1];
							var x2 = x1 + cffStack[i + 2];
							var y2 = y1 + cffStack[i + 3];
							var x3 = x2 + cffStack[i + 4];
							var y3 = y2 + cffStack[i + 5];
							cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
							i += 6;
						}
						sp = 0;

					case 24:
						var i = 0;
						while (i + 7 < sp) {
							var x1 = cffCurX + cffStack[i];
							var y1 = cffCurY + cffStack[i + 1];
							var x2 = x1 + cffStack[i + 2];
							var y2 = y1 + cffStack[i + 3];
							var x3 = x2 + cffStack[i + 4];
							var y3 = y2 + cffStack[i + 5];
							cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
							i += 6;
						}
						if (i + 1 < sp)
							cffLineTo(cffCurX + cffStack[i], cffCurY + cffStack[i + 1], sx, sy);
						sp = 0;

					case 25:
						var i = 0;
						while (i + 7 < sp) {
							cffLineTo(cffCurX + cffStack[i], cffCurY + cffStack[i + 1], sx, sy);
							i += 2;
						}
						if (i + 5 < sp) {
							var x1 = cffCurX + cffStack[i];
							var y1 = cffCurY + cffStack[i + 1];
							var x2 = x1 + cffStack[i + 2];
							var y2 = y1 + cffStack[i + 3];
							var x3 = x2 + cffStack[i + 4];
							var y3 = y2 + cffStack[i + 5];
							cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
						}
						sp = 0;

					case 26:
						var i = 0;
						var dx1 = 0.0;
						if ((sp & 1) != 0) dx1 = cffStack[i++];
						while (i + 3 < sp) {
							var x1 = cffCurX + dx1;
							var y1 = cffCurY + cffStack[i];
							var x2 = x1 + cffStack[i + 1];
							var y2 = y1 + cffStack[i + 2];
							var y3 = y2 + cffStack[i + 3];
							cffCubicTo(x1, y1, x2, y2, x2, y3, sx, sy);
							dx1 = 0.0;
							i += 4;
						}
						sp = 0;

					case 27:
						var i = 0;
						var dy1 = 0.0;
						if ((sp & 1) != 0) dy1 = cffStack[i++];
						while (i + 3 < sp) {
							var x1 = cffCurX + cffStack[i];
							var y1 = cffCurY + dy1;
							var x2 = x1 + cffStack[i + 1];
							var y2 = y1 + cffStack[i + 2];
							var x3 = x2 + cffStack[i + 3];
							cffCubicTo(x1, y1, x2, y2, x3, y2, sx, sy);
							dy1 = 0.0;
							i += 4;
						}
						sp = 0;

					case 30, 31:
						var horiz = (b0 == 31);
						var i = 0;
						while (i + 3 < sp) {
							var lastExtra = (sp - i == 5);
							if (horiz) {
								var x1 = cffCurX + cffStack[i];
								var y1 = cffCurY;
								var x2 = x1 + cffStack[i + 1];
								var y2 = y1 + cffStack[i + 2];
								var x3 = x2 + (lastExtra ? cffStack[i + 4] : 0.0);
								var y3 = y2 + cffStack[i + 3];
								cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
							} else {
								var x1 = cffCurX;
								var y1 = cffCurY + cffStack[i];
								var x2 = x1 + cffStack[i + 1];
								var y2 = y1 + cffStack[i + 2];
								var x3 = x2 + cffStack[i + 3];
								var y3 = y2 + (lastExtra ? cffStack[i + 4] : 0.0);
								cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
							}
							horiz = !horiz;
							i += lastExtra ? 5 : 4;
						}
						sp = 0;

					case 10:
						if (sp >= 1) {
							var subrIdx = Std.int(cffStack[--sp]) + TrueTypeFace.getCffSubrBias(localSubrs.count);
							var sr:Array<Int> = [0, 0];
							if (TrueTypeFace.getCffIndexEntry(b, localSubrs, subrIdx, sr)) {
								sp = runCffCharstring(face, localSubrs, sr[0], sr[1], sx, sy, sp, depth + 1);
							}
						}

					case 29:
						if (sp >= 1) {
							var gsubrIdx = Std.int(cffStack[--sp]) + TrueTypeFace.getCffSubrBias(face.cffGsubrs.count);
							var gsr:Array<Int> = [0, 0];
							if (TrueTypeFace.getCffIndexEntry(b, face.cffGsubrs, gsubrIdx, gsr)) {
								sp = runCffCharstring(face, localSubrs, gsr[0], gsr[1], sx, sy, sp, depth + 1);
							}
						}

					case 11:
						return sp;

					case 14:
						closeCffContour(sx, sy);
						sp = 0;
						return 0;

					case 12:
						if (pos >= end) break;
						var esc = b.get(pos++);
						switch (esc) {
							case 34:
								if (sp >= 7) {
									var x1 = cffCurX + cffStack[0], y1 = cffCurY;
									var x2 = x1 + cffStack[1], y2 = y1 + cffStack[2];
									var x3 = x2 + cffStack[3], y3 = y2;
									var x4 = x3 + cffStack[4], y4 = y2;
									var x5 = x4 + cffStack[5], y5 = cffCurY;
									var x6 = x5 + cffStack[6], y6 = cffCurY;
									cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
									cffCubicTo(x4, y4, x5, y5, x6, y6, sx, sy);
								}
								sp = 0;
							case 35:
								if (sp >= 12) {
									var x1 = cffCurX + cffStack[0], y1 = cffCurY + cffStack[1];
									var x2 = x1 + cffStack[2], y2 = y1 + cffStack[3];
									var x3 = x2 + cffStack[4], y3 = y2 + cffStack[5];
									var x4 = x3 + cffStack[6], y4 = y3 + cffStack[7];
									var x5 = x4 + cffStack[8], y5 = y4 + cffStack[9];
									var x6 = x5 + cffStack[10], y6 = y5 + cffStack[11];
									cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
									cffCubicTo(x4, y4, x5, y5, x6, y6, sx, sy);
								}
								sp = 0;
							case 36:
								if (sp >= 9) {
									var origY = cffCurY;
									var x1 = cffCurX + cffStack[0], y1 = cffCurY + cffStack[1];
									var x2 = x1 + cffStack[2], y2 = y1 + cffStack[3];
									var x3 = x2 + cffStack[4], y3 = y2;
									var x4 = x3 + cffStack[5], y4 = y2;
									var x5 = x4 + cffStack[6], y5 = y4 + cffStack[7];
									var x6 = x5 + cffStack[8], y6 = origY;
									cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
									cffCubicTo(x4, y4, x5, y5, x6, y6, sx, sy);
								}
								sp = 0;
							case 37:
								if (sp >= 11) {
									var origX = cffCurX, origY = cffCurY;
									var x1 = cffCurX + cffStack[0], y1 = cffCurY + cffStack[1];
									var x2 = x1 + cffStack[2], y2 = y1 + cffStack[3];
									var x3 = x2 + cffStack[4], y3 = y2 + cffStack[5];
									var x4 = x3 + cffStack[6], y4 = y3 + cffStack[7];
									var x5 = x4 + cffStack[8], y5 = y4 + cffStack[9];
									var dx = x5 - origX, dy = y5 - origY;
									if (dx < 0) dx = -dx;
									if (dy < 0) dy = -dy;
									var x6 = dx > dy ? x5 + cffStack[10] : origX;
									var y6 = dx > dy ? origY : y5 + cffStack[10];
									cffCubicTo(x1, y1, x2, y2, x3, y3, sx, sy);
									cffCubicTo(x4, y4, x5, y5, x6, y6, sx, sy);
								}
								sp = 0;
							case 12:
								if (sp >= 2) {
									var den = cffStack[--sp];
									cffStack[sp - 1] = den != 0.0 ? cffStack[sp - 1] / den : 0.0;
								}
							case 10:
								if (sp >= 2) {
									var bVal = cffStack[--sp];
									cffStack[sp - 1] += bVal;
								}
							case 11:
								if (sp >= 2) {
									var bVal = cffStack[--sp];
									cffStack[sp - 1] -= bVal;
								}
							case 24:
								if (sp >= 2) {
									var bVal = cffStack[--sp];
									cffStack[sp - 1] *= bVal;
								}
							case 9:
								if (sp >= 1 && cffStack[sp - 1] < 0) cffStack[sp - 1] = -cffStack[sp - 1];
							case 14:
								if (sp >= 1) cffStack[sp - 1] = -cffStack[sp - 1];
							case 26:
								if (sp >= 1 && cffStack[sp - 1] > 0) cffStack[sp - 1] = Math.sqrt(cffStack[sp - 1]);
							case 18:
								if (sp >= 1) sp--;
							case 27:
								if (sp >= 1) {
									var top = cffStack[sp - 1];
									if (sp >= cffStack.length) cffStack.push(top);
									else cffStack[sp] = top;
									sp++;
								}
							case 28:
								if (sp >= 2) {
									var tmp = cffStack[sp - 1];
									cffStack[sp - 1] = cffStack[sp - 2];
									cffStack[sp - 2] = tmp;
								}
							default:
								sp = 0;
						}

					default:
						sp = 0;
				}
			}
		}
		return sp;
	}

	// =========================================================================
	// 二次 / 三次贝塞尔曲线自适应细分与有向边发射
	// =========================================================================

	function emitQuadBezier(x0:Float, y0:Float, x1:Float, y1:Float, x2:Float, y2:Float, depth:Int):Void {
		var devX = 0.5 * (x0 + x2) - x1;
		var devY = 0.5 * (y0 + y2) - y1;
		if (devX < 0)
			devX = -devX;
		if (devY < 0)
			devY = -devY;

		if (depth >= MAX_BEZIER_DEPTH || (devX + devY) <= flatnessPx) {
			emitLine(x0, y0, x2, y2);
			return;
		}

		var x01 = 0.5 * (x0 + x1);
		var y01 = 0.5 * (y0 + y1);
		var x12 = 0.5 * (x1 + x2);
		var y12 = 0.5 * (y1 + y2);
		var xm = 0.5 * (x01 + x12);
		var ym = 0.5 * (y01 + y12);

		emitQuadBezier(x0, y0, x01, y01, xm, ym, depth + 1);
		emitQuadBezier(xm, ym, x12, y12, x2, y2, depth + 1);
	}

	function emitCubicBezier(
		x0:Float, y0:Float,
		x1:Float, y1:Float,
		x2:Float, y2:Float,
		x3:Float, y3:Float,
		depth:Int
	):Void {
		var dx0 = x1 - x0, dy0 = y1 - y0;
		var dx1 = x2 - x1, dy1 = y2 - y1;
		var dx2 = x3 - x2, dy2 = y3 - y2;
		var dx = x3 - x0, dy = y3 - y0;
		var longlen = Math.sqrt(dx0 * dx0 + dy0 * dy0)
			+ Math.sqrt(dx1 * dx1 + dy1 * dy1)
			+ Math.sqrt(dx2 * dx2 + dy2 * dy2);
		var shortlen = Math.sqrt(dx * dx + dy * dy);
		var flatnessSq = longlen * longlen - shortlen * shortlen;

		if (depth >= MAX_BEZIER_DEPTH || flatnessSq <= flatnessPx * flatnessPx) {
			emitLine(x0, y0, x3, y3);
			return;
		}

		var x01 = 0.5 * (x0 + x1), y01 = 0.5 * (y0 + y1);
		var x12 = 0.5 * (x1 + x2), y12 = 0.5 * (y1 + y2);
		var x23 = 0.5 * (x2 + x3), y23 = 0.5 * (y2 + y3);
		var xa = 0.5 * (x01 + x12), ya = 0.5 * (y01 + y12);
		var xb = 0.5 * (x12 + x23), yb = 0.5 * (y12 + y23);
		var mx = 0.5 * (xa + xb), my = 0.5 * (ya + yb);

		emitCubicBezier(x0, y0, x01, y01, xa, ya, mx, my, depth + 1);
		emitCubicBezier(mx, my, xb, yb, x23, y23, x3, y3, depth + 1);
	}

	public inline function emitLine(x0:Float, y0:Float, x1:Float, y1:Float):Void {
		if (x0 < minEdgeX) minEdgeX = x0;
		if (x1 < minEdgeX) minEdgeX = x1;
		if (x0 > maxEdgeX) maxEdgeX = x0;
		if (x1 > maxEdgeX) maxEdgeX = x1;
		if (y0 < minEdgeY) minEdgeY = y0;
		if (y1 < minEdgeY) minEdgeY = y1;
		if (y0 > maxEdgeY) maxEdgeY = y0;
		if (y1 > maxEdgeY) maxEdgeY = y1;

		if (y0 != y1) {
			var nx0:Float;
			var ny0:Float;
			var nx1:Float;
			var ny1:Float;
			var sy:Float;
			if (y0 < y1) {
				nx0 = x0;
				ny0 = y0;
				nx1 = x1;
				ny1 = y1;
				sy = 1.0;
			} else {
				nx0 = x1;
				ny0 = y1;
				nx1 = x0;
				ny1 = y0;
				sy = -1.0;
			}
			if (edgeCount >= edgeX0.length) {
				edgeX0.push(nx0);
				edgeY0.push(ny0);
				edgeX1.push(nx1);
				edgeY1.push(ny1);
				edgeFdx.push(0.0);
				edgeSy.push(sy);
			} else {
				edgeX0[edgeCount] = nx0;
				edgeY0[edgeCount] = ny0;
				edgeX1[edgeCount] = nx1;
				edgeY1[edgeCount] = ny1;
				edgeFdx[edgeCount] = 0.0;
				edgeSy[edgeCount] = sy;
			}
			edgeCount++;
		}
	}
}
