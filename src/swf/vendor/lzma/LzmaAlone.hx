package swf.vendor.lzma;

import haxe.io.Bytes;

/**
 * Adapted from Igazine/digigun.compress.hx 0.3.1, LzmaAlone.hx (MIT, see ../LZMA_LICENSE.txt).
 * ZWS supplies its own output size and stores the properties next to the range stream.
 */
class LzmaAlone {
  public static function decodeRaw(data: Bytes, offset: Int, unpackedSize: Int): Bytes {
    if (offset < 0 || offset > data.length - 5 || unpackedSize <= 0) {
      throw "Invalid LZMA stream: too short";
    }

    var props = data.get(offset);
    if (props >= 9 * 5 * 5) {
      throw "Invalid LZMA stream: unsupported properties";
    }

    var lc = props % 9;
    var remainder = Std.int(props / 9);
    var lp = remainder % 5;
    var pb = Std.int(remainder / 5);

    var dictionarySize = data.getInt32(offset + 1);
    // The dictionary field is unsigned. History never extends beyond the output.
    if (dictionarySize < 0) dictionarySize = unpackedSize;
    if (dictionarySize < 4096) dictionarySize = 4096;
    var decoder = new LzmaDecoder(lc, lp, pb, dictionarySize);
    return decoder.decode(data, offset + 5, unpackedSize);
  }
}

private class LzmaDecoder {
  public static inline var NUM_STATES: Int = 12;
  public static inline var NUM_POS_SLOT_BITS: Int = 6;
  public static inline var NUM_LEN_TO_POS_STATES: Int = 4;
  public static inline var MATCH_MIN_LEN: Int = 2;
  public static inline var NUM_ALIGN_BITS: Int = 4;
  public static inline var START_POS_MODEL_INDEX: Int = 4;
  public static inline var END_POS_MODEL_INDEX: Int = 14;
  public static inline var NUM_FULL_DISTANCES: Int = 1 << (END_POS_MODEL_INDEX >> 1);
  public static inline var NUM_POS_STATES_BITS_MAX: Int = 4;
  public static inline var NUM_LOW_LEN_SYMBOLS: Int = 1 << 3;
  public static inline var NUM_MID_LEN_SYMBOLS: Int = 1 << 3;
  public static inline var NUM_LIT_STATES: Int = 7;

  private var posStateMask: Int;
  private var isMatch: Array<Int>;
  private var isRep: Array<Int>;
  private var isRepG0: Array<Int>;
  private var isRepG1: Array<Int>;
  private var isRepG2: Array<Int>;
  private var isRep0Long: Array<Int>;
  private var posSlotDecoder: Array<LzmaBitTreeDecoder>;
  private var posDecoders: Array<Int>;
  private var posAlignDecoder: LzmaBitTreeDecoder;
  private var lenDecoder: LzmaLenDecoder;
  private var repLenDecoder: LzmaLenDecoder;
  private var literalDecoder: LzmaLiteralDecoder;
  private var rangeDecoder: LzmaRangeDecoder;
  private var dictionarySizeCheck: Int;

  public function new(lc: Int, lp: Int, pb: Int, dictionarySize: Int) {
    if (lc > 8 || lp > 4 || pb > 4) {
      throw "Invalid LZMA stream: unsupported lc/lp/pb";
    }

    posStateMask = (1 << pb) - 1;
    isMatch = LzmaProb.initModels(NUM_STATES << NUM_POS_STATES_BITS_MAX);
    isRep = LzmaProb.initModels(NUM_STATES);
    isRepG0 = LzmaProb.initModels(NUM_STATES);
    isRepG1 = LzmaProb.initModels(NUM_STATES);
    isRepG2 = LzmaProb.initModels(NUM_STATES);
    isRep0Long = LzmaProb.initModels(NUM_STATES << NUM_POS_STATES_BITS_MAX);
    posSlotDecoder = [];
    for (_ in 0...NUM_LEN_TO_POS_STATES) {
      posSlotDecoder.push(new LzmaBitTreeDecoder(NUM_POS_SLOT_BITS));
    }
    posDecoders = LzmaProb.initModels(NUM_FULL_DISTANCES - END_POS_MODEL_INDEX);
    posAlignDecoder = new LzmaBitTreeDecoder(NUM_ALIGN_BITS);
    lenDecoder = new LzmaLenDecoder(pb);
    repLenDecoder = new LzmaLenDecoder(pb);
    literalDecoder = new LzmaLiteralDecoder(lp, lc);
    rangeDecoder = new LzmaRangeDecoder();
    dictionarySizeCheck = dictionarySize;
  }

  public function decode(data: Bytes, offset: Int, unpackedSize: Int): Bytes {
    rangeDecoder.init(data, offset);
    // Grow only as data arrives. Keep the decoded bytes as the match dictionary.
    var output = Bytes.alloc(unpackedSize < 65536 ? unpackedSize : 65536);

    var state = 0;
    var rep0 = 0;
    var rep1 = 0;
    var rep2 = 0;
    var rep3 = 0;
    var nowPos = 0;
    var prevByte = 0;

    while (nowPos < unpackedSize) {
      // The longest LZMA1 match writes 273 bytes, including the two-byte minimum.
      if (output.length < unpackedSize && output.length - nowPos < 273) {
        var size = output.length > (unpackedSize >> 1) ? unpackedSize : output.length * 2;
        var next = Bytes.alloc(size);
        next.blit(0, output, 0, nowPos);
        output = next;
      }
      var posState = nowPos & posStateMask;

      if (rangeDecoder.decodeBit(isMatch, (state << NUM_POS_STATES_BITS_MAX) + posState) == 0) {
        var literalCoder = literalDecoder.getDecoder(nowPos, prevByte);
        if (state < NUM_LIT_STATES) {
          prevByte = literalCoder.decodeNormal(rangeDecoder);
        } else {
          prevByte = literalCoder.decodeWithMatchByte(rangeDecoder, output.get(nowPos - rep0 - 1));
        }

        output.set(nowPos, prevByte);
        state = stateUpdateChar(state);
        nowPos++;
        continue;
      }

      var len = 0;
      if (rangeDecoder.decodeBit(isRep, state) == 1) {
        if (rangeDecoder.decodeBit(isRepG0, state) == 0) {
          if (rangeDecoder.decodeBit(isRep0Long, (state << NUM_POS_STATES_BITS_MAX) + posState) == 0) {
            state = state < NUM_LIT_STATES ? 9 : 11;
            if (rep0 >= nowPos) throw "Invalid LZMA stream: distance out of range";
            prevByte = output.get(nowPos - rep0 - 1);
            output.set(nowPos, prevByte);
            nowPos++;
            continue;
          }
        } else {
          var distance: Int;
          if (rangeDecoder.decodeBit(isRepG1, state) == 0) {
            distance = rep1;
          } else {
            if (rangeDecoder.decodeBit(isRepG2, state) == 0) {
              distance = rep2;
            } else {
              distance = rep3;
              rep3 = rep2;
            }
            rep2 = rep1;
          }
          rep1 = rep0;
          rep0 = distance;
        }

        len = repLenDecoder.decode(rangeDecoder, posState) + MATCH_MIN_LEN;
        state = state < NUM_LIT_STATES ? 8 : 11;
      } else {
        rep3 = rep2;
        rep2 = rep1;
        rep1 = rep0;

        len = lenDecoder.decode(rangeDecoder, posState) + MATCH_MIN_LEN;
        state = state < NUM_LIT_STATES ? 7 : 10;

        var posSlot = posSlotDecoder[getLenToPosState(len)].decode(rangeDecoder);
        if (posSlot >= START_POS_MODEL_INDEX) {
          var numDirectBits = (posSlot >> 1) - 1;
          rep0 = (2 | (posSlot & 1)) << numDirectBits;

          if (posSlot < END_POS_MODEL_INDEX) {
            rep0 += LzmaBitTreeDecoder.reverseDecodeModels(posDecoders, rep0 - posSlot - 1, rangeDecoder, numDirectBits);
          } else {
            rep0 += rangeDecoder.decodeDirectBits(numDirectBits - NUM_ALIGN_BITS) << NUM_ALIGN_BITS;
            rep0 += posAlignDecoder.decodeReverse(rangeDecoder);
            if (rep0 < 0) {
              if (rep0 == -1) throw "Invalid LZMA stream: size mismatch";
              throw "Invalid LZMA stream: invalid distance";
            }
          }
        } else {
          rep0 = posSlot;
        }
      }

      if (rep0 >= nowPos || rep0 >= dictionarySizeCheck) {
        throw "Invalid LZMA stream: distance out of range";
      }

      if (len > unpackedSize - nowPos) throw "Invalid LZMA stream: size mismatch";
      var from = nowPos - rep0 - 1;
      // Matches can overlap, so newly written bytes must be available immediately.
      for (_ in 0...len) output.set(nowPos++, output.get(from++));
      prevByte = output.get(nowPos - 1);
    }

    return output;
  }

  private static inline function getLenToPosState(len: Int): Int {
    len -= MATCH_MIN_LEN;
    return len < NUM_LEN_TO_POS_STATES ? len : NUM_LEN_TO_POS_STATES - 1;
  }

  private static inline function stateUpdateChar(state: Int): Int {
    if (state < 4) {
      return 0;
    }
    if (state < 10) {
      return state - 3;
    }
    return state - 6;
  }
}

private class LzmaProb {
  public static inline var BIT_MODEL_TOTAL_BITS: Int = 11;
  public static inline var BIT_MODEL_TOTAL: Int = 1 << BIT_MODEL_TOTAL_BITS;
  public static inline var MOVE_BITS: Int = 5;

  public static function initModels(length: Int): Array<Int> {
    var values = [];
    for (_ in 0...length) {
      values.push(BIT_MODEL_TOTAL >> 1);
    }
    return values;
  }

}

private class LzmaRangeDecoder {
  private static inline var TOP_MASK: Int = 0xFF000000;

  private var data: Bytes;
  private var position: Int;
  private var code: Int;
  private var range: Int;

  public function new() {}

  public function init(data: Bytes, offset: Int): Void {
    if (data.length - offset < 5) {
      throw "Invalid LZMA stream: truncated range coder state";
    }
    this.data = data;
    position = offset;
    if (readByte() != 0) {
      throw "Invalid LZMA stream: bad range coder marker";
    }
    code = 0;
    range = -1;
    for (_ in 0...4) {
      code = (code << 8) | readByte();
    }
  }

  public function decodeBit(probs: Array<Int>, index: Int): Int {
    var prob = probs[index];
    var bound = (range >>> LzmaProb.BIT_MODEL_TOTAL_BITS) * prob;

    if ((code ^ 0x80000000) < (bound ^ 0x80000000)) {
      range = bound;
      probs[index] = prob + ((LzmaProb.BIT_MODEL_TOTAL - prob) >>> LzmaProb.MOVE_BITS);
      if ((range & TOP_MASK) == 0) {
        code = (code << 8) | readByte();
        range <<= 8;
      }
      return 0;
    }

    range -= bound;
    code -= bound;
    probs[index] = prob - (prob >>> LzmaProb.MOVE_BITS);
    if ((range & TOP_MASK) == 0) {
      code = (code << 8) | readByte();
      range <<= 8;
    }
    return 1;
  }

  public function decodeDirectBits(numBits: Int): Int {
    var result = 0;
    for (_ in 0...numBits) {
      range >>>= 1;
      if ((code ^ 0x80000000) >= (range ^ 0x80000000)) {
        code -= range;
        result = (result << 1) | 1;
      } else {
        result <<= 1;
      }
      if ((range & TOP_MASK) == 0) {
        code = (code << 8) | readByte();
        range <<= 8;
      }
    }
    return result;
  }

  private inline function readByte(): Int {
    if (position >= data.length) {
      throw "Invalid LZMA stream: truncated input";
    }
    return data.get(position++);
  }

}

private class LzmaBitTreeDecoder {
  public var models: Array<Int>;
  private var numBits: Int;

  public function new(numBits: Int) {
    this.numBits = numBits;
    models = LzmaProb.initModels(1 << numBits);
  }

  public function decode(rangeDecoder: LzmaRangeDecoder): Int {
    var symbol = 1;
    for (_ in 0...numBits) {
      symbol = (symbol << 1) | rangeDecoder.decodeBit(models, symbol);
    }
    return symbol - (1 << numBits);
  }

  public function decodeReverse(rangeDecoder: LzmaRangeDecoder): Int {
    return reverseDecodeModels(models, 0, rangeDecoder, numBits);
  }

  public static function reverseDecodeModels(models: Array<Int>, startIndex: Int, rangeDecoder: LzmaRangeDecoder, numBits: Int): Int {
    var symbol = 1;
    var result = 0;
    for (bitIndex in 0...numBits) {
      var bit = rangeDecoder.decodeBit(models, startIndex + symbol);
      symbol = (symbol << 1) | bit;
      result |= bit << bitIndex;
    }
    return result;
  }
}

private class LzmaLenDecoder {
  private var choice: Array<Int>;
  private var lowCoder: Array<LzmaBitTreeDecoder>;
  private var midCoder: Array<LzmaBitTreeDecoder>;
  private var highCoder: LzmaBitTreeDecoder;

  public function new(numPosStateBits: Int) {
    var numPosStates = 1 << numPosStateBits;
    choice = LzmaProb.initModels(2);
    lowCoder = [];
    midCoder = [];
    for (_ in 0...numPosStates) {
      lowCoder.push(new LzmaBitTreeDecoder(3));
      midCoder.push(new LzmaBitTreeDecoder(3));
    }
    highCoder = new LzmaBitTreeDecoder(8);
  }

  public function decode(rangeDecoder: LzmaRangeDecoder, posState: Int): Int {
    if (rangeDecoder.decodeBit(choice, 0) == 0) {
      return lowCoder[posState].decode(rangeDecoder);
    }
    var symbol = LzmaDecoder.NUM_LOW_LEN_SYMBOLS;
    if (rangeDecoder.decodeBit(choice, 1) == 0) {
      return symbol + midCoder[posState].decode(rangeDecoder);
    }
    return symbol + LzmaDecoder.NUM_MID_LEN_SYMBOLS + highCoder.decode(rangeDecoder);
  }
}

private class LzmaLiteralDecoder {
  private var coders: Array<LzmaDecoder2>;
  private var numPrevBits: Int;
  private var posMask: Int;

  public function new(numPosBits: Int, numPrevBits: Int) {
    this.numPrevBits = numPrevBits;
    posMask = (1 << numPosBits) - 1;
    coders = [];
    var count = 1 << (numPosBits + numPrevBits);
    for (_ in 0...count) {
      coders.push(new LzmaDecoder2());
    }
  }

  public function getDecoder(pos: Int, prevByte: Int): LzmaDecoder2 {
    return coders[((pos & posMask) << numPrevBits) + (prevByte >>> (8 - numPrevBits))];
  }
}

private class LzmaDecoder2 {
  private var decoders: Array<Int>;

  public function new() {
    decoders = LzmaProb.initModels(0x300);
  }

  public function decodeNormal(rangeDecoder: LzmaRangeDecoder): Int {
    var symbol = 1;
    while (symbol < 0x100) {
      symbol = (symbol << 1) | rangeDecoder.decodeBit(decoders, symbol);
    }
    return symbol & 0xFF;
  }

  public function decodeWithMatchByte(rangeDecoder: LzmaRangeDecoder, matchByte: Int): Int {
    var symbol = 1;
    var currentMatchByte = matchByte;

    while (symbol < 0x100) {
      var matchBit = (currentMatchByte >> 7) & 1;
      currentMatchByte = (currentMatchByte << 1) & 0xFF;
      var bit = rangeDecoder.decodeBit(decoders, ((1 + matchBit) << 8) + symbol);
      symbol = (symbol << 1) | bit;
      if (matchBit != bit) {
        while (symbol < 0x100) {
          symbol = (symbol << 1) | rangeDecoder.decodeBit(decoders, symbol);
        }
        break;
      }
    }

    return symbol & 0xFF;
  }
}

