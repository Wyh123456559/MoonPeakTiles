///|
/// Quiet frames [start,end) of an index, in whole bins of 64 frames.
#derive(Eq, Debug, ToJson)
pub(all) struct Span {
  start : Int64
  end : Int64
}

///|
/// Find maximal runs of whole bins within a linear amplitude threshold.
/// Refuse excessive output instead of truncating a report.
pub async fn Reader::quiet(
  self : Reader,
  threshold : Double,
  min_frames : Int64,
  limit~ : Int32 = 65536,
) -> Array[Span] {
  guard threshold.is_finite() &&
    threshold >= 0.0 &&
    min_frames > 0L &&
    limit > 0 else {
    fail(
      "expected finite nonnegative amplitude, positive minimum frames and result limit",
    )
  }
  let out : Array[Span] = []
  let mut start = 0L
  let level = self.meta.levels[0]
  for page = 0L; page * 256L < level.bins; page = page + 1L {
    let row = read_page(self.file, level, page, self.channels)
    for i in 0..<(row.length() / self.channels) {
      let mut quiet = true
      for ch in 0..<self.channels {
        let p = row[i * self.channels + ch]
        if p.low < -threshold || p.high > threshold {
          quiet = false
          break
        }
      }
      let pos = (page * 256L + i.to_int64()) * 64L
      if !quiet || pos + 64L >= self.frames {
        let end = if quiet { self.frames } else { pos }
        if end - start >= min_frames {
          guard out.length() < limit else {
            fail(
              "too many quiet spans, increase minimum duration or result limit",
            )
          }
          out.push({ start, end, })
        }
        start = pos + 64L
      }
    }
  }
  out
}
