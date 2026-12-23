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
fn parse_format(b : Bytes) -> Format raise {
  let mut tag = u16(b, 0)
  let channels = u16(b, 2)
  let rate = word(b, 4)
  let stride = u16(b, 12)
  let bits = u16(b, 14)
  if tag == 65534 {
    guard b.length() == 40 &&
      u16(b, 16) == 22 &&
      u16(b, 18) == bits &&
      b[28:] == b"\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71" else {
      fail("unsupported WAVEFORMATEXTENSIBLE layout, valid bits or GUID")
    }
    tag = word(b, 24)
  } else {
    guard b.length() == 16 || (b.length() == 18 && u16(b, 16) == 0) else {
      fail("unexpected RF64 fmt extension")
    }
  }
  guard (tag == 1 && (bits == 8 || bits == 16 || bits == 24 || bits == 32)) ||
    (tag == 3 && bits == 32) else {
    fail("expected PCM8/16/24/32 or float32 RF64")
  }
  ignore(layout(rate, channels, 1L))
  let width = bits / 8
  guard stride == channels * width &&
    extent(b, 8) == rate.to_int64() * stride.to_int64() else {
    fail("inconsistent RF64 block alignment or byte rate")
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

///|
/// Validate the entire chunk directory before feeding the first frame.
/// Sentinel entries for non-data chunks are resolved in table order per ID.
async fn read_rf64(
  file : @fs.File,
  size : Int64,
  remaining_frames : Int64,
  accept : async (@wav.FloatBuffer) -> Unit,
) -> Unit {
  guard size >= 48L else { fail("truncated RF64 header") }
  let h = file.at(0L).read_exactly(48)
  guard h[:4] == b"RF64" &&
    word(h, 4) == -1 &&
    h[8:16] == b"WAVEds64" &&
    get64(h, 20) == size - 8L else {
    fail("expected RF64 sentinel, leading ds64 and matching file size")
  }
  let entries = word(h, 44)
  guard entries >= 0 &&
    entries <= 4096 &&
    word(h, 16) == 28 + 12 * entries &&
    48L + 12L * entries.to_int64() <= size else {
    fail("invalid ds64 table length (maximum 4096 entries)")
  }
  let table : Map[Int32, Array[Int64]] = Map([])
  if entries > 0 {
    let bytes = file.at(48L).read_exactly(entries * 12)
    for j in 0..<entries {
      let i = (entries - 1 - j) * 12
      let key = word(bytes, i)
      let sizes = table.get(key).unwrap_or([])
      sizes.push(get64(bytes, i + 4))
      table[key] = sizes
    }
  }
  let mut used = 0
  let mut pos = 48L + 12L * entries.to_int64()
  let mut format : Format? = None
  let mut start = 0L
  let mut length = 0L
  let mut fact : Int64? = None
  while pos < size {
    guard size - pos >= 8L else { fail("truncated RF64 chunk at byte \{pos}") }
    let chunk = file.at(pos).read_exactly(8)
    pos += 8L
    let id = chunk[:4]
    let len = if word(chunk, 4) != -1 {
      extent(chunk, 4)
    } else if id == b"data" {
      get64(h, 28)
    } else {
      guard table.get(word(chunk, 0)) is Some(values) && values.pop() is Some(v) else {
        fail("missing ds64 size at byte \{pos-8L}")
      }
      used += 1
      v
    }
    guard len >= 0L && len <= size - pos && len % 2L <= size - pos - len else {
      fail("RF64 chunk or pad exceeds file at byte \{pos}")
    }
    if id == b"fmt " {
      guard format is None && (len == 16L || len == 18L || len == 40L) else {
        fail("duplicate or invalid RF64 fmt")
      }
      format = Some(parse_format(file.at(pos).read_exactly(len.to_int())))
    } else if id == b"data" {
      guard format is Some(_) && start == 0L && len > 0L && len == get64(h, 28) else {
        fail("expected one nonempty data after fmt matching ds64")
      }
      start = pos
      length = len
    } else if id == b"fact" {
      guard fact is None && len >= 4L else { fail("invalid RF64 fact") }
      fact = Some(extent(file.at(pos).read_exactly(4), 0))
    } else if id == b"ds64" {
      fail("duplicate ds64")
    }
    pos += len + len % 2L
  }
  guard format is Some(f) && start > 0L && used == entries else {
    fail("missing RF64 audio or unused ds64 entries")
  }
  let stride = f.stride.to_int64()
  let count = length / stride
  let declared = get64(h, 36)
  guard length % stride == 0L &&
    (declared == 0L || declared == count) &&
    count <= remaining_frames else {
    fail(
      "partial RF64 frame, inconsistent sample count or index limit exceeded",
    )
  }
  if fact is Some(n) && n != 4294967295L && n != count {
    fail("RF64 fact sample count mismatch")
  }
  let source = file.at(start)
  let mut remaining = count
  while remaining > 0L {
    let n = remaining.min((65536 / f.stride).to_int64()).to_int()
    let data = source.read_exactly(n * f.stride)
    let pcm = Array::makei(n * f.channels, i => decode(data, i * f.width, f))
    if f.float {
      for i, value in pcm {
        guard value.is_finite() else {
          let base = count - remaining
          raise InvalidSample(
            base + (i / f.channels).to_int64(),
            i % f.channels + 1,
            start + base * stride + i.to_int64() * 4L,
          )
        }
      }
    }
    accept(@wav.FloatBuffer::new(f.channels, f.rate, pcm))
    remaining -= n.to_int64()
  }
}
