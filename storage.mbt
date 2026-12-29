///|
/// Adler-32 over the header and base bins, for accidental damage.
fn checksum(data : BytesView) -> Int32 {
  let mut a = 1
  let mut b = 0
  for byte in data {
    a = (a + byte.to_int()) % 65521
    b = (b + a) % 65521
  }
  (b << 16) | a
}

///|
/// Store only the leaves. Higher levels are derived deterministically.
pub fn PeakIndex::encode(self : PeakIndex) -> Bytes {
  let buf = Buffer()
  buf.write_bytesview(b"MPT1")
  buf.write_int_le(self.rate)
  buf.write_int_le(self.channels)
  buf.write_int_le(self.frames)
  for p in self.levels[0] {
    buf.write_double_le(p.low)
    buf.write_double_le(p.high)
  }
  let payload = buf.to_bytes()
  buf.write_int_le(checksum(payload[:]))
  buf.to_bytes()
}

///|
fn word(bytes : Bytes, offset : Int32) -> Int32 {
  bytes[offset].to_int() |
  (bytes[offset + 1].to_int() << 8) |
  (bytes[offset + 2].to_int() << 16) |
  (bytes[offset + 3].to_int() << 24)
}

///|
fn sample(bytes : Bytes, offset : Int32) -> Double {
  long(bytes, offset).reinterpret_as_double()
}

///|
/// Read an index written by `encode`. Raises if the length, the checksum or any
/// value is invalid.
pub fn PeakIndex::open(bytes : Bytes) -> PeakIndex raise {
  guard bytes.length() >= 20 && bytes[:4] == b"MPT1" else {
    fail("expected MPT1 header")
  }
  let rate = word(bytes, 4)
  let channels = word(bytes, 8)
  let frames = word(bytes, 12)
  guard rate > 0 && channels >= 1 && channels <= 8 && frames > 0 else {
    fail("invalid MPT1 audio dimensions")
  }
  let count = ((frames - 1) / 64 + 1) * channels
  guard count <= 2000000 && bytes.length() == count * 16 + 20 else {
    fail("invalid MPT1 length or bin limit exceeded")
  }
  let last = bytes.length() - 4
  guard checksum(bytes[:last]) == word(bytes, last) else {
    fail("MPT1 checksum mismatch, rebuild from original audio")
  }
  let base = []
  for i in 0..<count {
    let low = sample(bytes, 16 + i * 16)
    let high = sample(bytes, 24 + i * 16)
    guard low.is_finite() && high.is_finite() && low <= high else {
      fail("invalid extrema at entry \{i}")
    }
    base.push({ low, high, })
  }
  build(rate, channels, frames, base)
}
