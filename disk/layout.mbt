///|
priv struct Level {
  offset : Int64
  bins : Int64
}

///|
priv struct Layout {
  rate : Int32
  channels : Int32
  frames : Int64
  levels : Array[Level]
  size : Int64
}

///|
fn layout(rate : Int32, channels : Int32, frames : Int64) -> Layout raise {
  guard rate > 0 &&
    channels >= 1 &&
    channels <= 8 &&
    frames > 0L &&
    frames <= 1099511627776L else {
    fail("invalid MPT2 dimensions (1..8 channels, 1..2^40 frames)")
  }
  let levels = []
  let mut bins = (frames + 63L) / 64L
  let mut size = 24L
  while true {
    levels.push({ offset: size, bins, })
    size += bins * channels.to_int64() * 16L + (bins + 255L) / 256L * 4L
    if bins == 1L {
      break
    }
    bins = (bins + 1L) / 2L
  }
  { rate, channels, frames, levels, size, }
}

///|
fn location(level : Level, page : Int64, channels : Int32) -> (Int64, Int32) {
  let stride = channels * 16
  let n = (level.bins - page * 256L).min(256L).to_int()
  (level.offset + page * (256 * stride + 4).to_int64(), n * stride + 4)
}

///|
/// Bind each checksum to its physical offset so swapped pages are detected.
fn check(data : BytesView, offset : Int64) -> Int32 {
  let mut a = 1
  let mut b = 0
  for byte in offset.reinterpret_as_uint64().to_le_bytes() {
    a = (a + byte.to_int()) % 65521
    b = (b + a) % 65521
  }
  for byte in data {
    a = (a + byte.to_int()) % 65521
    b = (b + a) % 65521
  }
  (b << 16) | a
}

///|
fn seal(buf : Buffer, offset : Int64) -> Bytes {
  buf.write_int_le(check(buf.to_bytes()[:], offset))
  buf.to_bytes()
}

///|
fn get64(data : Bytes, i : Int32) -> Int64 {
  let mut v = 0L
  for k in 0..<8 {
    v = v | (data[i + k].to_int64() << (k * 8))
  }
  v
}

///|
fn word(data : Bytes, i : Int32) -> Int32 {
  let mut v = 0
  for k in 0..<4 {
    v = v | (data[i + k].to_int() << (k * 8))
  }
  v
}

///|
fn header(meta : Layout) -> Bytes {
  let buf = Buffer()
  buf.write_bytesview(b"MPT2")
  buf.write_int_le(meta.rate)
  buf.write_int_le(meta.channels)
  buf.write_int64_le(meta.frames)
  seal(buf, 0L)
}

///|
fn validate(data : Bytes, offset : Int64) -> Unit raise {
  let last = data.length() - 4
  guard check(data[:last], offset) == word(data, last) else {
    fail("MPT2 checksum mismatch at byte \{offset}, rebuild index")
  }
}

///|
fn encode_page(peaks : ArrayView[@pt.Peak], offset : Int64) -> Bytes {
  let buf = Buffer()
  for p in peaks {
    buf.write_double_le(p.low)
    buf.write_double_le(p.high)
  }
  seal(buf, offset)
}

///|
async fn read_page(
  file : @fs.File,
  level : Level,
  page : Int64,
  channels : Int32,
) -> Array[@pt.Peak] {
  let (offset, len) = location(level, page, channels)
  let data = file.at(offset).read_exactly(len)
  validate(data, offset)
  let peaks : Array[@pt.Peak] = []
  for i = 0; i < len - 4; i = i + 16 {
    let low = get64(data, i).reinterpret_as_double()
    let high = get64(data, i + 8).reinterpret_as_double()
    guard low.is_finite() && high.is_finite() && low <= high else {
      fail("invalid MPT2 peak at byte \{offset+i.to_int64()}")
    }
    peaks.push({ low, high, })
  }
  peaks
}
