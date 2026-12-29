///|
/// Quiet frames [start,end), aligned to the blocks of the energy index.
#derive(Debug, Eq, ToJson)
pub struct Pause {
  start : Int64
  end : Int64
}

///|
/// Pauses and the RMS levels behind them. A pause begins at or below `enter` and
/// ends at or above `leave`. Both follow from `noise_rms`, the noise floor.
#derive(Debug, Eq, ToJson)
pub struct PauseReport {
  noise_rms : Double
  enter : Double
  leave : Double
  pauses : Array[Pause]
}

///|
/// Estimate quiet intervals from the loudest channel per block. More than `limit`
/// pauses are an error instead of a shortened report.
/// Example: e.pauses(22050L, gap=1024L) at 44100 Hz.
pub fn EnergyIndex::pauses(
  self : EnergyIndex,
  minimum : Int64,
  gap~ : Int64 = 0L,
  ceiling~ : Double = 0.02,
  limit~ : Int32 = 65536,
) -> PauseReport raise {
  guard minimum > 0L &&
    gap >= 0L &&
    ceiling.is_finite() &&
    ceiling > 0.0 &&
    ceiling <= 1.0 &&
    limit > 0 else {
    fail(
      "expected positive minimum and result limit, nonnegative bridge gap and ceiling in (0,1]",
    )
  }
  let bins = self.levels[0]
  let step = self.block.to_int64()
  let levels = Array::makei(bins.length() / self.channels, i => {
    let count = (self.frames - i.to_int64() * step).min(step)
    let mut loud = 0.0
    for ch in 0..<self.channels {
      loud = loud.max(bins[i * self.channels + ch].squares)
    }
    (loud / count.to_double()).sqrt()
  })
  let sorted = levels.copy()
  sorted.sort()
  let noise = sorted[(sorted.length() - 1) / 10]
  let enter = (noise * 2.0).max(0.00001).min(ceiling)
  let leave = enter * 2.0
  let spans : Array[Pause] = []
  let mut start = -1L
  for i, x in levels {
    let at = i.to_int64() * step
    if start < 0L && x <= enter {
      start = at
    }
    if start >= 0L && (x >= leave || i == levels.length() - 1) {
      let end = if x >= leave { at } else { self.frames }
      if spans.last() is Some(prev) && start - prev.end <= gap {
        spans[spans.length() - 1] = { start: prev.start, end, }
      } else {
        spans.push({ start, end, })
      }
      start = -1L
    }
  }
  let pauses = spans.filter(p => p.end - p.start >= minimum)
  guard pauses.length() <= limit else {
    fail("too many pauses, increase minimum duration or result limit")
  }
  { noise_rms: noise, enter, leave, pauses, }
}
