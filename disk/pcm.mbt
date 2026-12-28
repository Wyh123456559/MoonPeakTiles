///|
/// Decoded frames with interleaved channels. Integer PCM is scaled to [-1,1).
priv struct Pcm {
  rate : Int32
  channels : Int32
  samples : Array[Double]
}

///|
priv struct Format {
  channels : Int32
  rate : Int32
  stride : Int32
  width : Int32
  float : Bool
}

///|
fn u16(b : Bytes, i : Int32) -> Int32 {
  b[i].to_int() | (b[i + 1].to_int() << 8)
}

///|
fn extent(b : Bytes, i : Int32) -> Int64 {
  word(b, i).reinterpret_as_uint().to_int64()
}

///|
/// Parse the first 16 to 40 bytes of a fmt chunk located at `offset`.
/// Encoders use the extensible tag for more than two channels or 16 bits.
fn parse_format(b : Bytes, offset : Int64) -> Format raise {
  let channels = u16(b, 2)
  let rate = word(b, 4)
  let stride = u16(b, 12)
  let bits = u16(b, 14)
  let tag = if u16(b, 0) == 0xfffe {
    // Containers wider than their valid bits hold left-justified samples,
    // so the full container width gives the right scale.
    guard b.length() >= 40 &&
      u16(b, 16) >= 22 &&
      u16(b, 18) <= bits &&
      b[28:40] == b"\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71" else {
      raise Malformed(offset, "unsupported extensible format block")
    }
    word(b, 24)
  } else {
    u16(b, 0)
  }
  guard (tag == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32)) ||
    (tag == 3 && bits == 32) else {
    raise Malformed(
      offset,
      "format \{tag} with \{bits} bits is unsupported, expected PCM 8/16/24/32 or 32-bit float",
    )
  }
  guard channels >= 1 && channels <= 8 && rate > 0 else {
    raise Malformed(offset, "expected 1..8 channels and a positive sample rate")
  }
  let width = bits / 8
  guard stride == channels * width &&
    extent(b, 8) == rate.to_int64() * stride.to_int64() else {
    raise Malformed(offset, "inconsistent block alignment or byte rate")
  }
  { channels, rate, stride, width, float: tag == 3, }
}

///|
fn decode(b : Bytes, i : Int32, f : Format) -> Double {
  match f.width {
    1 => (b[i].to_int() - 128).to_double() / 128.0
    2 => (u16(b, i) << 16 >> 16).to_double() / 32768.0
    3 =>
      ((u16(b, i) | (b[i + 2].to_int() << 16)) << 8 >> 8).to_double() /
      8388608.0
    _ =>
      if f.float {
        Float::reinterpret_from_int(word(b, i)).to_double()
      } else {
        word(b, i).to_double() / 2147483648.0
      }
  }
}
