///|
/// Run of frames [start,end) in which one channel, numbered from one, stays at
/// or above the threshold. `peak` is its largest absolute sample.
#derive(Debug, Eq, ToJson)
pub struct Clip {
  channel : Int32
  start : Int64
  end : Int64
  peak : Double
}

///|
/// Search for sustained peaks that continues from one block to the next.
struct ClipDetector {
  threshold : Double
  minimum : Int64
  limit : Int32
  mut pos : Int64
  mut active : Array[Clip?]
  events : Array[Clip]
}

///|
/// For example, ClipDetector::new(2, 0.999, 3L) requires three consecutive hits.
pub fn ClipDetector::new(
  channels : Int32,
  threshold : Double,
  minimum : Int64,
  limit~ : Int32 = 65536,
) -> ClipDetector raise {
  guard channels >= 1 &&
    channels <= 8 &&
    threshold.is_finite() &&
    threshold > 0.0 &&
    minimum > 0L &&
    limit > 0 else {
    fail(
      "expected 1..8 channels and positive threshold, duration and event limit",
    )
  }
  {
    threshold,
    minimum,
    limit,
    pos: 0L,
    active: Array::make(channels, None),
    events: [],
  }
}

///|
/// Runs continue across buffer boundaries. Failed pushes do not advance time.
pub fn ClipDetector::push(
  self : ClipDetector,
  samples : ArrayView[Double],
) -> Unit raise {
  let c = self.active.length()
  let n = checked_frames(samples, c)
  guard self.pos + n.to_int64() <= 1099511627776L else {
    fail("clip timeline exceeds 2^40 frames")
  }
  let active = self.active.copy()
  let done = []
  for i in 0..<n {
    let pos = self.pos + i.to_int64()
    for ch in 0..<c {
      let x = samples[i * c + ch].abs()
      if x >= self.threshold {
        let run = match active[ch] {
          Some(prev) => Clip::{ ..prev, end: pos + 1L, peak: prev.peak.max(x), }
          None => { channel: ch + 1, start: pos, end: pos + 1L, peak: x, }
        }
        active[ch] = Some(run)
      } else if active[ch] is Some(prev) {
        if prev.end - prev.start >= self.minimum {
          guard done.length() < self.limit - self.events.length() else {
            fail("clip event limit exceeded")
          }
          done.push(prev)
        }
        active[ch] = None
      }
    }
  }
  self.events.append(done)
  self.active = active
  self.pos += n.to_int64()
}

///|
/// Snapshot in completion order, including qualifying runs at EOF.
pub fn ClipDetector::finish(self : ClipDetector) -> Array[Clip] raise {
  guard self.pos > 0L else { fail("no audio frames") }
  let out = self.events.copy()
  for run in self.active {
    if run is Some(r) && r.end - r.start >= self.minimum {
      guard out.length() < self.limit else { fail("clip event limit exceeded") }
      out.push(r)
    }
  }
  out
}
