///|
priv struct Moment {
  mut squares : Double
  mut sum : Double
  mut peak : Double
}

///|
/// Collects energy, sum and peak per block of frames for an `EnergyIndex`.
struct EnergyBuilder {
  rate : Int32
  channels : Int32
  block : Int32
  mut frames : Int64
  bins : Array[Moment]
}

///|
/// Level statistics of any range that is aligned to `block` frames, without a
/// second pass over the samples.
pub struct EnergyIndex {
  rate : Int32
  channels : Int32
  block : Int32
  frames : Int64
  priv levels : Array[Array[Moment]]
}

///|
/// For example, EnergyBuilder::new(48000, 2, block=480) uses 10 ms bins.
pub fn EnergyBuilder::new(
  rate : Int32,
  channels : Int32,
  block~ : Int32 = 1024,
) -> EnergyBuilder raise {
  guard rate > 0 &&
    channels >= 1 &&
    channels <= 8 &&
    block >= 1 &&
    block <= 1048576 else {
    fail(
      "expected positive rate, 1..8 channels and 1..1048576 frames per block",
    )
  }
  { rate, channels, block, frames: 0L, bins: [], }
}

///|
fn checked_frames(samples : ArrayView[Double], channels : Int32) -> Int32 raise {
  guard samples.length() % channels == 0 else {
    fail("incomplete interleaved frame")
  }
  for i, x in samples {
    guard x.is_finite() &&
      x.abs() <= 3.4028234663852886e38 &&
      (x == 0.0 || x.abs() >= 1.0e-45) else {
      fail("expected zero or a finite float32-range sample at offset \{i}")
    }
  }
  samples.length() / channels
}

///|
/// Feed interleaved PCM. A rejected block leaves all accumulators unchanged.
pub fn EnergyBuilder::push(
  self : EnergyBuilder,
  samples : ArrayView[Double],
) -> Unit raise {
  let c = self.channels
  let count = checked_frames(samples, c)
  let step = self.block.to_int64()
  let total = self.frames + count.to_int64()
  guard (total + step - 1L) / step * c.to_int64() <= 1000000L else {
    fail("energy index exceeds 1000000 channel bins, increase block size")
  }
  for i in 0..<count {
    if self.frames % step == 0L {
      for _ in 0..<c {
        self.bins.push({ squares: 0.0, sum: 0.0, peak: 0.0, })
      }
    }
    for ch in 0..<c {
      let x = samples[i * c + ch]
      let m = self.bins[self.bins.length() - c + ch]
      m.squares += x * x
      m.sum += x
      m.peak = m.peak.max(x.abs())
    }
    self.frames += 1L
  }
}

///|
/// Snapshot of the blocks so far. The builder can receive more samples.
pub fn EnergyBuilder::finish(self : EnergyBuilder) -> EnergyIndex raise {
  guard self.frames > 0L else { fail("no PCM frames") }
  let c = self.channels
  let mut row = self.bins.map(m => Moment::{
    squares: m.squares,
    sum: m.sum,
    peak: m.peak,
  })
  let levels = [row]
  while row.length() > c {
    let next = []
    for i = 0; i < row.length(); i = i + 2 * c {
      for ch in 0..<c {
        let a = row[i + ch]
        next.push(
          if i + c < row.length() {
            let b = row[i + c + ch]
            {
              squares: a.squares + b.squares,
              sum: a.sum + b.sum,
              peak: a.peak.max(b.peak),
            }
          } else {
            a
          },
        )
      }
    }
    levels.push(next)
    row = next
  }
  {
    rate: self.rate,
    channels: c,
    frames: self.frames,
    block: self.block,
    levels,
  }
}

///|
fn EnergyIndex::reduce(
  self : EnergyIndex,
  start : Int64,
  end : Int64,
) -> Array[Moment] raise {
  let step = self.block.to_int64()
  guard start >= 0L &&
    start < end &&
    end <= self.frames &&
    start % step == 0L &&
    (end == self.frames || end % step == 0L) else {
    fail("align energy range to \{self.block} frames or EOF")
  }
  let mut pos = (start / step).to_int()
  let stop = ((end + step - 1L) / step).to_int()
  let out = Array::makei(self.channels, _ => Moment::{
    squares: 0.0,
    sum: 0.0,
    peak: 0.0,
  })
  while pos < stop {
    let mut span = 1
    let mut level = 0
    while span * 2 <= stop - pos && pos % (2 * span) == 0 {
      level += 1
      span *= 2
    }
    for ch in 0..<self.channels {
      let m = self.levels[level][pos / span * self.channels + ch]
      out[ch].squares += m.squares
      out[ch].sum += m.sum
      out[ch].peak = out[ch].peak.max(m.peak)
    }
    pos += span
  }
  out
}

///|
/// Per-channel linear RMS over aligned [start,end), including a short tail.
/// For example, index.rms(0L, index.frames) summarizes the full recording.
pub fn EnergyIndex::rms(
  self : EnergyIndex,
  start : Int64,
  end : Int64,
) -> Array[Double] raise {
  self
  .reduce(start, end)
  .map(m => (m.squares / (end - start).to_double()).sqrt())
}
