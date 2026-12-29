///|
/// Where and why reading a WAV file failed. Frames and byte offsets start at
/// zero, channels at one.
#derive(Debug)
pub suberror WavError {
  NonFinite(frame~ : Int64, channel~ : Int32, offset~ : Int64)
  Malformed(offset~ : Int64, reason~ : String)
}

///|
pub impl Show for WavError with fn output(self, logger) {
  logger.write_string(
    match self {
      NonFinite(frame~, channel~, offset~) =>
        "frame \{frame}, channel \{channel}, byte \{offset}: non-finite float PCM"
      Malformed(offset~, reason~) => "byte \{offset}: \{reason}"
    },
  )
}

///|
/// Properties of a recording, known before its first sample is decoded.
#derive(Eq, Debug)
pub struct WavInfo {
  rate : Int32
  channels : Int32
  frames : Int64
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
/// Sizes that RF64 stores outside the chunk headers.
priv struct Ds64 {
  data : Int64
  frames : Int64
  entries : Int32
  table : Map[Int32, Array[Int64]]
  mut used : Int32
}

///|
/// What the requested bytes contain. `Format` and `Fact` carry the start of
/// their chunk body.
priv enum Stage {
  Magic
  Sizes
  Table
  Chunk
  FormatBody(Int64)
  FactBody
  Audio
}

///|
/// Decoder for RIFF and RF64 files that performs no input itself, so the same
/// code serves files, browser blobs and network ranges. Read the range that
/// `wants` returns, pass it to `feed` and repeat until `wants` returns None.
/// The chunk directory is checked completely before the first samples.
struct WavReader {
  size : Int64
  mut stage : Stage
  mut want : (Int64, Int32)?
  // Next chunk while the directory is read, next audio byte afterwards.
  mut pos : Int64
  // A header written to a pipe states no length, the audio ends with the file.
  mut streamed : Bool
  mut ds64 : Ds64?
  mut format : Format?
  mut data : (Int64, Int64)?
  mut fact : Int64?
  mut info : WavInfo?
}

///|
fn malformed(offset : Int64, reason : String) -> WavError {
  Malformed(offset~, reason~)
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
fn long(b : Bytes, i : Int32) -> Int64 {
  extent(b, i) | (word(b, i + 4).to_int64() << 32)
}

///|
/// Start reading a file of `size` bytes.
pub fn WavReader::new(size : Int64) -> WavReader raise WavError {
  guard size >= 12L else { raise malformed(0L, "too short for a WAV header") }
  {
    size,
    stage: Magic,
    want: Some((0L, 12)),
    pos: 12L,
    streamed: false,
    ds64: None,
    format: None,
    data: None,
    fact: None,
    info: None,
  }
}

///|
/// Byte offset and length of the next range to pass to `feed`, at most 64 KiB
/// of audio at a time. None once every sample has been decoded.
pub fn WavReader::wants(self : WavReader) -> (Int64, Int32)? {
  self.want
}

///|
/// Rate, channels and length, available as soon as the header is read.
pub fn WavReader::info(self : WavReader) -> WavInfo? {
  self.info
}

///|
/// Consume the requested bytes. Returns interleaved samples, with integers
/// scaled to [-1,1), or an empty array while the header is read. Discard the
/// reader after an error.
pub fn WavReader::feed(
  self : WavReader,
  bytes : Bytes,
) -> Array[Double] raise WavError {
  guard self.want is Some((at, n)) else {
    raise malformed(self.size, "the recording is already complete")
  }
  guard bytes.length() == n else {
    raise malformed(at, "expected \{n} bytes, got \{bytes.length()}")
  }
  match self.stage {
    Audio => return self.decode_block(bytes)
    Magic => self.magic(bytes)
    Sizes => self.sizes(bytes)
    Table => self.table(bytes)
    Chunk => self.chunk(bytes)
    FormatBody(start) => {
      self.format = Some(parse_format(bytes, start))
      self.next_chunk()
    }
    FactBody => {
      self.fact = Some(extent(bytes, 0))
      self.next_chunk()
    }
  }
  []
}

///|
fn WavReader::ask(
  self : WavReader,
  stage : Stage,
  offset : Int64,
  length : Int32,
) -> Unit {
  self.stage = stage
  self.want = Some((offset, length))
}

///|
fn WavReader::magic(self : WavReader, b : Bytes) -> Unit raise WavError {
  let large = b[:4] == b"RF64"
  guard (large || b[:4] == b"RIFF") && b[8:] == b"WAVE" else {
    raise malformed(0L, "expected a RIFF or RF64 WAVE file")
  }
  if large {
    guard self.size >= 48L else {
      raise malformed(self.size, "truncated RF64 header")
    }
    self.ask(Sizes, 0L, 48)
    return
  }
  // FFmpeg cannot return to the header of a pipe and leaves both sizes at -1.
  self.streamed = word(b, 4) == -1
  let declared = extent(b, 4) + 8L
  guard self.streamed || declared == self.size else {
    raise malformed(
      4L,
      "RIFF header declares \{declared} bytes but the file has \{self.size}",
    )
  }
  self.next_chunk()
}

///|
fn WavReader::sizes(self : WavReader, h : Bytes) -> Unit raise WavError {
  // FFmpeg leaves these fields at zero when it writes RF64 to a pipe.
  if word(h, 4) == -1 &&
    h[12:16] == b"ds64" &&
    word(h, 16) == 28 &&
    h[20:48].iter().all(x => x == b'\x00') {
    self.streamed = true
    self.pos = 48L
    self.next_chunk()
    return
  }
  guard word(h, 4) == -1 && h[12:16] == b"ds64" && long(h, 20) == self.size - 8L else {
    raise malformed(
      4L, "expected an RF64 size sentinel and a leading ds64 with the exact file size",
    )
  }
  let entries = word(h, 44)
  guard entries >= 0 &&
    entries <= 4096 &&
    word(h, 16) == 28 + 12 * entries &&
    48L + 12L * entries.to_int64() <= self.size else {
    raise malformed(16L, "invalid ds64 table length (maximum 4096 entries)")
  }
  self.ds64 = Some({
    data: long(h, 28),
    frames: long(h, 36),
    entries,
    table: Map([]),
    used: 0,
  })
  self.pos = 48L + 12L * entries.to_int64()
  if entries > 0 {
    self.ask(Table, 48L, entries * 12)
  } else {
    self.next_chunk()
  }
}

///|
/// Sentinel sizes of non-data chunks are resolved in table order per ID.
fn WavReader::table(self : WavReader, b : Bytes) -> Unit raise WavError {
  if self.ds64 is Some(d) {
    for j in 0..<d.entries {
      let i = (d.entries - 1 - j) * 12
      let key = word(b, i)
      let sizes = d.table.get(key).unwrap_or([])
      sizes.push(long(b, i + 4))
      d.table[key] = sizes
    }
  }
  self.next_chunk()
}

///|
fn WavReader::next_chunk(self : WavReader) -> Unit raise WavError {
  if self.pos >= self.size {
    self.start_audio()
    return
  }
  guard self.size - self.pos >= 8L else {
    raise malformed(self.pos, "truncated chunk header")
  }
  self.ask(Chunk, self.pos, 8)
}

///|
/// Length of the chunk at `pos`, whose 8-byte header is `b`.
fn WavReader::chunk_length(self : WavReader, b : Bytes) -> Int64 raise WavError {
  let audio = b[:4] == b"data"
  guard word(b, 4) == -1 else { return extent(b, 4) }
  guard self.ds64 is Some(d) else {
    return if self.streamed && audio {
      self.size - self.pos - 8L
    } else {
      extent(b, 4)
    }
  }
  if audio {
    return d.data
  }
  guard d.table.get(word(b, 0)) is Some(sizes) && sizes.pop() is Some(n) else {
    raise malformed(self.pos, "missing ds64 size for this chunk")
  }
  d.used += 1
  n
}

///|
fn WavReader::chunk(self : WavReader, b : Bytes) -> Unit raise WavError {
  let pos = self.pos
  let start = pos + 8L
  let large = self.ds64 is Some(_)
  let len = self.chunk_length(b)
  guard len >= 0L && len <= self.size - start else {
    raise malformed(pos, "chunk extends beyond the end of the file")
  }
  // Python's wave module omits the pad after an odd final RIFF data chunk.
  let unpadded = !large && b[:4] == b"data" && start + len == self.size
  let next = start + len + (if unpadded { 0L } else { len % 2L })
  guard next <= self.size else {
    raise malformed(pos, "missing chunk pad byte")
  }
  self.pos = next
  if b[:4] == b"fmt " {
    guard self.format is None && len >= 16L else {
      raise malformed(pos, "short or repeated fmt chunk")
    }
    self.ask(FormatBody(start), start, len.min(40L).to_int())
    return
  }
  if b[:4] == b"data" {
    guard self.format is Some(_) && self.data is None else {
      raise malformed(pos, "expected one data chunk after fmt")
    }
    guard self.ds64 is None || (self.ds64 is Some(d) && d.data == len) else {
      raise malformed(pos, "data length differs from ds64")
    }
    self.data = Some((start, len))
  } else if large && b[:4] == b"fact" {
    guard self.fact is None && len >= 4L else {
      raise malformed(pos, "invalid RF64 fact")
    }
    self.ask(FactBody, start, 4)
    return
  } else if large && b[:4] == b"ds64" {
    raise malformed(pos, "duplicate ds64")
  }
  self.next_chunk()
}

///|
/// The directory is complete. Agree on the frame count and ask for audio.
fn WavReader::start_audio(self : WavReader) -> Unit raise WavError {
  guard self.format is Some(f) && self.data is Some((start, len)) else {
    raise malformed(self.size, "missing fmt or data chunk")
  }
  let stride = f.stride.to_int64()
  // FFmpeg includes the pad byte of an odd data chunk in the ds64 length.
  // Its exact sample count identifies that byte, which is not audio.
  let len = if self.ds64 is Some(d) &&
    d.frames > 0L &&
    d.frames <= len / stride &&
    d.frames * stride + 1L == len &&
    len % 2L == 0L {
    len - 1L
  } else {
    len
  }
  guard len % stride == 0L else {
    raise malformed(start, "data chunk ends inside a frame")
  }
  let frames = len / stride
  guard frames > 0L else { raise malformed(start, "no audio frames") }
  if self.ds64 is Some(d) {
    guard d.used == d.entries else {
      raise malformed(44L, "unused ds64 entries")
    }
    let fact = self.fact.unwrap_or(4294967295L)
    guard (d.frames == 0L || d.frames == frames) &&
      (fact == 4294967295L || fact == frames) else {
      raise malformed(
        36L,
        "declared sample count differs from \{frames} frames",
      )
    }
  }
  self.info = Some({ rate: f.rate, channels: f.channels, frames, })
  self.data = Some((start, len))
  self.pos = start
  self.next_block(f)
}

///|
fn WavReader::next_block(self : WavReader, f : Format) -> Unit {
  guard self.data is Some((start, len)) else { return }
  let left = start + len - self.pos
  if left == 0L {
    self.want = None
    return
  }
  let whole = (65536 / f.stride * f.stride).to_int64()
  self.ask(Audio, self.pos, left.min(whole).to_int())
}

///|
fn WavReader::decode_block(
  self : WavReader,
  b : Bytes,
) -> Array[Double] raise WavError {
  guard self.format is Some(f) && self.data is Some((start, _)) else {
    return []
  }
  let samples = Array::makei(b.length() / f.width, i => {
    decode(b, i * f.width, f)
  })
  if f.float {
    for i, value in samples {
      guard value.is_finite() else {
        raise NonFinite(
          frame=(self.pos - start) / f.stride.to_int64() +
            (i / f.channels).to_int64(),
          channel=i % f.channels + 1,
          offset=self.pos + i.to_int64() * 4L,
        )
      }
    }
  }
  self.pos += b.length().to_int64()
  self.next_block(f)
  samples
}

///|
/// Parse the first 16 to 40 bytes of a fmt chunk located at `offset`.
/// Encoders use the extensible tag for more than two channels or 16 bits.
fn parse_format(b : Bytes, offset : Int64) -> Format raise WavError {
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
      raise malformed(offset, "unsupported extensible format block")
    }
    word(b, 24)
  } else {
    u16(b, 0)
  }
  // Depths such as 12 or 20 bits are left-justified in whole bytes as well.
  guard (tag == 1 && bits >= 1 && bits <= 32) || (tag == 3 && bits == 32) else {
    raise malformed(
      offset,
      "format \{tag} with \{bits} bits is unsupported, expected PCM up to 32 bits or 32-bit float",
    )
  }
  guard channels >= 1 && channels <= 8 && rate > 0 else {
    raise malformed(offset, "expected 1..8 channels and a positive sample rate")
  }
  let width = (bits + 7) / 8
  guard stride == channels * width &&
    extent(b, 8) == rate.to_int64() * stride.to_int64() else {
    raise malformed(offset, "inconsistent block alignment or byte rate")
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
/// Index a complete WAV file held in memory, for example a browser upload.
/// Use `WavReader` to read a large file in parts or to measure it as well.
pub fn PeakIndex::from_wav(bytes : Bytes) -> PeakIndex raise {
  let reader = WavReader::new(bytes.length().to_int64())
  let mut state : PeakBuilder? = None
  while reader.wants() is Some((offset, n)) {
    let at = offset.to_int()
    let samples = reader.feed(bytes[at:at + n].to_owned())
    guard reader.info() is Some(info) else { continue }
    let builder = match state {
      Some(b) => b
      None => {
        let b = PeakBuilder::new(info.rate, info.channels)
        state = Some(b)
        b
      }
    }
    builder.push(samples[:])
  }
  guard state is Some(builder) else { fail("no audio frames") }
  builder.finish()
}
