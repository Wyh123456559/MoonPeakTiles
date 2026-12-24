///|
priv struct Leaves {
  file : @fs.File
  mut rate : Int32
  mut channels : Int32
  mut frames : Int64
  mut offset : Int64
  row : Array[@pt.Peak]
}

///|
async fn Leaves::flush(self : Leaves) -> Unit {
  if self.row.is_empty() {
    return
  }
  let bytes = encode_page(self.row[:], self.offset)
  self.file.at(self.offset).write(bytes)
  self.offset += bytes.length().to_int64()
  self.row.clear()
}

///|
/// Preserve bin alignment even when a source file ends inside a bin.
async fn Leaves::append(self : Leaves, pcm : @wav.FloatBuffer) -> Unit {
  let c = pcm.channels
  if self.channels == 0 {
    ignore(layout(pcm.sample_rate, c, 1L))
    self.channels = c
    self.rate = pcm.sample_rate
  }
  guard self.channels == c && self.rate == pcm.sample_rate else {
    fail("WAV segments must share sample rate and channel count")
  }
  let frames = pcm.samples.length() / c
  guard self.frames + frames.to_int64() <= 1099511627776L else {
    fail("MPT2 frame limit exceeded")
  }
  let mut pos = 0
  while pos < frames {
    let used = (self.frames % 64L).to_int()
    let stop = (pos + 64 - used).min(frames)
    for ch in 0..<c {
      let first = pcm.samples[pos * c + ch]
      let mut low = first
      let mut high = first
      for i in pos..<stop {
        let value = pcm.samples[i * c + ch]
        guard value.is_finite() else { fail("non-finite PCM sample") }
        if value <= low {
          low = value
        }
        if value >= high {
          high = value
        }
      }
      let peak : @pt.Peak = { low, high, }
      if used == 0 {
        self.row.push(peak)
      } else {
        let k = self.row.length() - c + ch
        self.row[k] = combine(self.row[k], peak)
      }
    }
    self.frames += (stop - pos).to_int64()
    pos = stop
    if self.frames % 16384L == 0L {
      self.flush()
    }
  }
}

///|
async fn scan_audio(
  path : String,
  remaining : Int64,
  accept : async (@wav.FloatBuffer) -> Unit,
) -> Unit {
  let src = @fs.open(path, mode=ReadOnly)
  defer src.close()
  guard src.kind() == @fs.Regular else { fail("expected a regular WAV file") }
  let size = src.size()
  if size >= 4L && src.at(0L).read_exactly(4) == b"RF64" {
    read_rf64(src, size, remaining, accept)
    return
  }
  read_riff(src, size, accept)
}

///|
/// Build an in-memory MPT1 index from a regular RIFF/WAVE file.
/// For example, `let index = @disk.load_wav("piano.wav")`.
pub async fn load_wav(path : String) -> @pt.PeakIndex {
  load_riff(path) catch {
    e => raise audio_error(e, path, 1)
  }
}

///|
async fn load_riff(path : String) -> @pt.PeakIndex {
  let src = @fs.open(path, mode=ReadOnly)
  defer src.close()
  guard src.kind() == @fs.Regular else { fail("expected a regular WAV file") }
  let mut state : @pt.PeakBuilder? = None
  read_riff(src, src.size(), pcm => {
    let builder = match state {
      Some(existing) => existing
      None => {
        let b = @pt.PeakBuilder::new(pcm.sample_rate, pcm.channels)
        state = Some(b)
        b
      }
    }
    builder.push(pcm.samples[:])
  })
  guard state is Some(builder) else { fail("empty WAV segment") }
  builder.finish()
}

///|
async fn read_riff(
  src : @fs.File,
  size : Int64,
  accept : async (@wav.FloatBuffer) -> Unit,
) -> Unit {
  guard size >= 12L && size <= 4294967303L else {
    fail("expected a single RIFF/WAVE file, split larger sources first")
  }
  let decoder = @wav.WavStreamDecoder::new(clamp=false)
  let mut frames = 0L
  let mut pos = 0L
  let queue = []
  while pos < size {
    let block = src.read_exactly((size - pos).min(65536L).to_int())
    if pos == 0L && (block[:4] != b"RIFF" || extent(block, 4) + 8L != size) {
      fail("RIFF size differs from file length")
    }
    decoder.feed(block, pcm => queue.push(pcm))
    for pcm in queue {
      accept(pcm)
      frames += pcm.frame_count().to_int64()
    }
    queue.clear()
    pos += block.length().to_int64()
  }
  let format = decoder.finish()
  if format.is_float() {
    check_float_data(src, size, format.channels)
  }
  guard frames > 0L else { fail("empty WAV segment") }
}

///|
/// MoonWavKit normalizes NaN and infinity to silence. Check raw binary32
/// exponents before accepting a float segment. Integer PCM needs no rescan.
async fn check_float_data(
  src : @fs.File,
  size : Int64,
  channels : Int32,
) -> Unit {
  let mut offset = 12L
  while offset + 8L <= size {
    let chunk = src.at(offset).read_exactly(8)
    let len = word(chunk, 4).reinterpret_as_uint().to_int64()
    offset += 8L
    guard offset + len <= size else { fail("truncated float WAV chunk") }
    if chunk[:4] == b"data" {
      guard len % 4L == 0L else { fail("incomplete float32 sample") }
      let start = offset
      let end = offset + len
      let view = src.at(offset)
      while offset < end {
        let buf = view.read_exactly((end - offset).min(65536L).to_int())
        for i = 0; i < buf.length(); i = i + 4 {
          guard (word(buf, i) & 0x7f800000) != 0x7f800000 else {
            let pos = offset + i.to_int64()
            let sample = (pos - start) / 4L
            raise InvalidSample(
              sample / channels.to_int64(),
              (sample % channels.to_int64()).to_int() + 1,
              pos,
            )
          }
        }
        offset += buf.length().to_int64()
      }
      return
    }
    offset += len + len % 2L
  }
  fail("missing float WAV data")
}

///|
/// Concatenate compatible files in order. Creates a new destination only.
/// Retains a bounded decoder queue and page buffers independent of duration.
pub async fn build_wav(paths : Array[String], dest : String) -> Int64 {
  guard !paths.is_empty() else { fail("supply at least one WAV segment") }
  let sources = paths.copy()
  let mut frames = 0L
  publish(dest, file => frames = stream_into(sources, file), verify_paged)
  frames
}

///|
async fn stream_into(paths : Array[String], file : @fs.File) -> Int64 {
  let leaves : Leaves = {
    file,
    rate: 0,
    channels: 0,
    frames: 0L,
    offset: 24L,
    row: [],
  }
  extend_leaves(leaves, paths, None)
}

///|
async fn extend_leaves(
  leaves : Leaves,
  paths : Array[String],
  prefix : Reader?,
) -> Int64 {
  for i, path in paths {
    scan_audio(path, 1099511627776L - leaves.frames, pcm => leaves.append(pcm)) catch {
      e => raise audio_error(e, path, i + 1)
    }
  }
  leaves.flush()
  let meta = layout(leaves.rate, leaves.channels, leaves.frames)
  parents(leaves.file, meta, prefix~)
  leaves.frames
}
