///|
/// BBC audiowaveform v2. A partial final pixel has no encoded frame count.
pub struct Waveform {
  rate : Int32
  channels : Int32
  step : Int32
  bits : Int32
  length : Int32
  priv data : Array[Int32]
}

///|
fn wave_size(
  rate : Int32,
  channels : Int32,
  step : Int32,
  bits : Int32,
  length : Int32,
) -> Int32 raise {
  guard rate > 0 else { fail("BBC sample_rate: expected a positive integer") }
  guard channels >= 1 && channels <= 8 else {
    fail("BBC channels: expected 1..8")
  }
  guard step > 0 else {
    fail("BBC samples_per_pixel: expected a positive integer")
  }
  guard bits == 8 || bits == 16 else { fail("BBC bits: expected 8 or 16") }
  guard length > 0 && length <= 2000000 / channels else {
    fail(
      "BBC length: expected 1..\{2000000 / channels} for \{channels} channels",
    )
  }
  length * channels * 2
}

///|
/// Quantize normalized MPT1 extrema to signed integers, e.g. Waveform::from_index(index,16).
pub fn Waveform::from_index(index : PeakIndex, bits : Int32) -> Waveform raise {
  let length = (index.frames + 63) / 64
  ignore(wave_size(index.rate, index.channels, 64, bits, length))
  let data = []
  let scale = 1 << (bits - 1)
  for p in index.levels[0] {
    guard p.low >= -1.0 && p.high <= 1.0 else {
      fail("BBC export needs normalized peaks within [-1,1]")
    }
    for v in [p.low, p.high] {
      let x = v * scale.to_double()
      data.push(
        (if x < 0.0 { x - 0.5 } else { x + 0.5 }).to_int().min(scale - 1),
      )
    }
  }
  { rate: index.rate, channels: index.channels, step: 64, bits, length, data, }
}

///|
/// Zero-based pixel and channel. Returns normalized signed extrema.
pub fn Waveform::pixel(
  self : Waveform,
  i : Int32,
  channel : Int32,
) -> Peak raise {
  guard i >= 0 && i < self.length && channel >= 0 && channel < self.channels else {
    fail("pixel or channel out of bounds")
  }
  let k = (i * self.channels + channel) * 2
  let scale = (1 << (self.bits - 1)).to_double()
  {
    low: self.data[k].to_double() / scale,
    high: self.data[k + 1].to_double() / scale,
  }
}

///|
pub fn Waveform::binary(self : Waveform) -> Bytes {
  let b = Buffer()
  for
    v in [
      2,
      if self.bits == 8 {
        1
      } else {
        0
      },
      self.rate,
      self.step,
      self.length,
      self.channels,
    ] {
    b.write_int_le(v)
  }
  for x in self.data {
    b.write_byte(x.to_byte())
    if self.bits == 16 {
      b.write_byte((x >> 8).to_byte())
    }
  }
  b.to_bytes()
}

///|
pub fn Waveform::parse_binary(b : Bytes) -> Waveform raise {
  guard b.length() >= 24 && word(b, 0) == 2 else {
    fail("expected 24-byte BBC v2 header")
  }
  let bits = match word(b, 4) {
    0 => 16
    1 => 8
    _ => fail("invalid BBC resolution flag")
  }
  let rate = word(b, 8)
  let step = word(b, 12)
  let length = word(b, 16)
  let channels = word(b, 20)
  let n = wave_size(rate, channels, step, bits, length)
  guard b.length() == 24 + n * (bits / 8) else {
    fail("BBC data: expected \{24+n*(bits/8)} total bytes, got \{b.length()}")
  }
  let data = []
  for i in 0..<n {
    let j = 24 + i * (bits / 8)
    let x = if bits == 8 {
      b[j].to_int() << 24 >> 24
    } else {
      (b[j].to_int() | (b[j + 1].to_int() << 8)) << 16 >> 16
    }
    guard i % 2 == 0 || x >= data[i - 1] else {
      fail("BBC data[\{i}] at byte \{j}: maximum below minimum")
    }
    data.push(x)
  }
  { rate, step, length, channels, bits, data, }
}

///|
pub fn Waveform::json(self : Waveform) -> String {
  let value : Json = {
    "version": 2,
    "channels": ToJson::to_json(self.channels),
    "sample_rate": ToJson::to_json(self.rate),
    "samples_per_pixel": ToJson::to_json(self.step),
    "bits": ToJson::to_json(self.bits),
    "length": ToJson::to_json(self.length),
    "data": ToJson::to_json(self.data),
  }
  value.stringify()
}

///|
fn integer(v : Json, key : String, index~ : Int32 = -1) -> Int32 raise {
  guard v is Number(x, ..) &&
    x.is_finite() &&
    x >= -2147483648.0 &&
    x <= 2147483647.0 &&
    x.to_int().to_double() == x else {
    let path = if index < 0 { key } else { "data[\{index}]" }
    fail("BBC \{path}: expected a signed 32-bit integer")
  }
  x.to_int()
}

///|
pub fn Waveform::parse_json(text : String) -> Waveform raise {
  let j = @json.parse(text, reject_duplicate_keys=true)
  guard j is Object(fields) else { fail("BBC root: expected an object") }
  let keys = [
    "version", "sample_rate", "samples_per_pixel", "channels", "length", "bits",
    "data",
  ]
  for key in fields.keys() {
    guard keys.contains(key) else {
      fail("BBC unknown field \{Json::string(key).stringify()}")
    }
  }
  for key in keys {
    guard fields.contains(key) else { fail("BBC missing field \{key}") }
  }
  guard integer(fields["version"], "version") == 2 else {
    fail("BBC version: expected 2")
  }
  let rate = integer(fields["sample_rate"], "sample_rate")
  let channels = integer(fields["channels"], "channels")
  let length = integer(fields["length"], "length")
  let step = integer(fields["samples_per_pixel"], "samples_per_pixel")
  let bits = integer(fields["bits"], "bits")
  guard fields["data"] is Array(items) else {
    fail("BBC data: expected an array")
  }
  let n = wave_size(rate, channels, step, bits, length)
  guard items.length() == n else {
    fail("BBC data: expected \{n} integers, got \{items.length()}")
  }
  let scale = 1 << (bits - 1)
  let data = []
  for i, v in items {
    let x = integer(v, "data", index=i)
    guard x >= -scale && x < scale else {
      fail("BBC data[\{i}]: expected \{-scale}..\{scale-1}")
    }
    guard i % 2 == 0 || x >= data[i - 1] else {
      fail("BBC data[\{i}]: maximum below minimum")
    }
    data.push(x)
  }
  { rate, channels, length, step, bits, data, }
}
