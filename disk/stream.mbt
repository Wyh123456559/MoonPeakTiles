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
async fn Leaves::append(self : Leaves, pcm : Pcm) -> Unit {
  let c = pcm.channels
  if self.channels == 0 {
    ignore(layout(pcm.rate, c, 1L))
    self.channels = c
    self.rate = pcm.rate
  }
  guard self.channels == c && self.rate == pcm.rate else {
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
/// Build an in-memory MPT1 index from one RIFF or RF64 recording.
/// For example, `let index = @disk.load_wav("piano.wav")`.
pub async fn load_wav(path : String) -> @pt.PeakIndex {
  let mut state : @pt.PeakBuilder? = None
  scan_audio(path, 1099511627776L, pcm => {
    let builder = match state {
      Some(existing) => existing
      None => {
        let b = @pt.PeakBuilder::new(pcm.rate, pcm.channels)
        state = Some(b)
        b
      }
    }
    builder.push(pcm.samples[:])
  }) catch {
    e => raise audio_error(e, path, 1)
  }
  guard state is Some(builder) else { fail("no audio frames") }
  builder.finish()
}

///|
/// Concatenate compatible files in order. Creates a new destination only.
/// Retains one decoded block and page buffers independent of duration.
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
  first~ : Int32 = 1,
) -> Int64 {
  for i, path in paths {
    scan_audio(path, 1099511627776L - leaves.frames, pcm => leaves.append(pcm)) catch {
      e => raise audio_error(e, path, first + i)
    }
  }
  leaves.flush()
  let meta = layout(leaves.rate, leaves.channels, leaves.frames)
  parents(leaves.file, meta, prefix~)
  leaves.frames
}
