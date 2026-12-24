///|
/// One aggregate window per aligned span. Example: reader.batch(spans[:]).
/// Plan all nodes before reading. Within each level, visit each page once.
pub async fn Reader::batch(
  self : Reader,
  spans : ArrayView[Span],
) -> Array[Window] {
  guard !self.closed && spans.length() <= 4096 else {
    fail("batch requires an open reader and at most 4096 intervals")
  }
  let plan : Array[Array[(Int64, Int32)]] = Array::makei(
    self.meta.levels.length(),
    _ => [],
  )
  let out : Array[Window] = []
  for i, s in spans {
    guard s.start >= 0L &&
      s.start < s.end &&
      s.end <= self.frames &&
      s.start % 64L == 0L &&
      (s.end == self.frames || s.end % 64L == 0L) else {
      fail(
        "interval \{i+1}: align to 64 frames or EOF within \{self.frames} frames",
      )
    }
    out.push({ start: s.start, end: s.end, peaks: [], })
    let mut pos = s.start / 64L
    let stop = (s.end + 63L) / 64L
    while pos < stop {
      let mut depth = 0
      let mut size = 1L
      while size * 2L <= stop - pos && pos % (size * 2L) == 0L {
        depth += 1
        size *= 2L
      }
      plan[depth].push((pos / size, i))
      pos += size
    }
  }
  for depth, nodes in plan {
    nodes.sort_by_key(node => node.0)
    let mut page = -1L
    let mut row = []
    for node in nodes {
      let (bin, i) = node
      if bin / 256L != page {
        page = bin / 256L
        row = self.fetch(depth, page)
      }
      let peaks = out[i].peaks
      for ch in 0..<self.channels {
        let p = row[(bin % 256L).to_int() * self.channels + ch]
        if peaks.length() <= ch {
          peaks.push(p)
        } else {
          peaks[ch] = combine(peaks[ch], p)
        }
      }
    }
  }
  out
}
