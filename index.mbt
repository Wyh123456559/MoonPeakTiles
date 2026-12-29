///|
/// A signed envelope for one channel.
#derive(Eq, Debug, ToJson)
pub(all) struct Peak {
  low : Double
  high : Double
}

///|
/// Collects the extrema of every 64 frames for a `PeakIndex`.
struct PeakBuilder {
  rate : Int32
  channels : Int32
  bins : Array[Peak]
  mut frames : Int32
}

///|
/// Extrema at every zoom level, held in memory. Channels are interleaved in the
/// samples and numbered by their position in `Column::peaks`.
pub struct PeakIndex {
  rate : Int32
  channels : Int32
  frames : Int32
  priv levels : Array[Array[Peak]]
}

///|
/// Start an index for the given frames per second and 1 to 8 channels.
pub fn PeakBuilder::new(rate : Int32, channels : Int32) -> PeakBuilder raise {
  guard rate > 0 && channels >= 1 && channels <= 8 else {
    fail("expected positive sample rate and 1..8 channels")
  }
  { rate, channels, frames: 0, bins: [], }
}

///|
fn merge(a : Peak, b : Peak) -> Peak {
  {
    low: if a.low < b.low {
      a.low
    } else {
      b.low
    },
    high: if a.high > b.high {
      a.high
    } else {
      b.high
    },
  }
}

///|
/// Validate the entire interleaved block before mutating any bin.
pub fn PeakBuilder::push(
  self : PeakBuilder,
  samples : ArrayView[Double],
) -> Unit raise {
  let c = self.channels
  guard samples.length() % c == 0 else { fail("incomplete interleaved frame") }
  let count = samples.length() / c
  guard count <= 2147483647 - self.frames &&
    (self.frames + count - 1) / 64 < 2000000 / c else {
    fail("index limit exceeded, split the recording")
  }
  for i, x in samples {
    guard x.is_finite() else { fail("non-finite sample at block offset \{i}") }
  }
  for i, x in samples {
    let frame = self.frames + i / c
    let k = frame / 64 * c + i % c
    let p = { low: x, high: x, }
    if frame % 64 == 0 {
      self.bins.push(p)
    } else {
      self.bins[k] = merge(self.bins[k], p)
    }
  }
  self.frames += count
}

///|
/// Snapshot without sharing mutable storage with subsequent pushes.
pub fn PeakBuilder::finish(self : PeakBuilder) -> PeakIndex raise {
  guard self.frames > 0 else { fail("no audio frames") }
  build(self.rate, self.channels, self.frames, self.bins.copy())
}

///|
fn build(
  rate : Int32,
  channels : Int32,
  frames : Int32,
  base : Array[Peak],
) -> PeakIndex {
  let levels = [base]
  let mut row = base
  while row.length() > channels {
    let next = []
    for i = 0; i < row.length(); i = i + 2 * channels {
      for ch in 0..<channels {
        let p = row[i + ch]
        next.push(
          if i + channels < row.length() {
            merge(p, row[i + channels + ch])
          } else {
            p
          },
        )
      }
    }
    levels.push(next)
    row = next
  }
  { rate, channels, frames, levels, }
}

///|
/// One half-open time span and its channel extrema.
#derive(Eq, Debug, ToJson)
pub(all) struct Column {
  start : Int32
  end : Int32
  peaks : Array[Peak]
}

///|
/// Divide aligned bins evenly between columns. Cover each column with
/// disjoint, maximally sized aligned nodes of the binary pyramid.
pub fn PeakIndex::query(
  self : PeakIndex,
  start : Int32,
  end : Int32,
  width : Int32,
) -> Array[Column] raise {
  guard start >= 0 && start < end && end <= self.frames else {
    fail("expected 0 <= start < end <= \{self.frames} frames")
  }
  guard start % 64 == 0 && (end == self.frames || end % 64 == 0) else {
    fail("align frame bounds to 64, except at EOF")
  }
  let first = start / 64
  let bins = (end - 1) / 64 + 1 - first
  guard width > 0 && width <= bins && width <= 65536 else {
    fail("width must be 1..min(65536, \{bins} available bins)")
  }
  let result = []
  let mut pos = first
  for x in 0..<width {
    let stop = first +
      ((x + 1).to_int64() * bins.to_int64() / width.to_int64()).to_int()
    let left = pos
    let peaks = []
    while pos < stop {
      let mut span = 1
      let mut level = 0
      while span * 2 <= stop - pos && pos % (span * 2) == 0 {
        span *= 2
        level += 1
      }
      for ch in 0..<self.channels {
        let p = self.levels[level][pos / span * self.channels + ch]
        if pos == left {
          peaks.push(p)
        } else {
          peaks[ch] = merge(peaks[ch], p)
        }
      }
      pos += span
    }
    result.push({
      start: left * 64,
      end: if pos == first + bins {
        end
      } else {
        pos * 64
      },
      peaks,
    })
  }
  result
}
