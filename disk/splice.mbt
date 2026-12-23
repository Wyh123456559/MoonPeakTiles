///|
/// Assemble a new index using exact source bins. Only the final cut can
/// terminate on a short bin. Order, overlap and repetitions are intentional.
pub async fn Reader::splice(
  self : Reader,
  spans : ArrayView[Span],
  dest : String,
) -> Int64 {
  guard !spans.is_empty() else { fail("supply at least one frame interval") }
  let cuts = spans.to_owned()
  let mut total = 0L
  for i, s in cuts {
    guard s.start >= 0L &&
      s.start < s.end &&
      s.end <= self.frames &&
      s.start % 64L == 0L &&
      (s.end % 64L == 0L || (i == cuts.length() - 1 && s.end == self.frames)) else {
      fail(
        "cut \{i+1}: align bounds to 64 frames, partial EOF only on final cut",
      )
    }
    total += s.end - s.start
    guard total <= 1099511627776L else {
      fail("edited timeline exceeds MPT2 frame limit")
    }
  }
  let meta = layout(self.rate, self.channels, total)
  publish(
    dest,
    file => {
      let output : Leaves = {
        file,
        rate: self.rate,
        channels: self.channels,
        frames: 0L,
        offset: 24L,
        row: [],
      }
      for s in cuts {
        let mut bin = s.start / 64L
        let stop = (s.end + 63L) / 64L
        while bin < stop {
          let page = bin / 256L
          let row = read_page(
            self.file,
            self.meta.levels[0],
            page,
            self.channels,
          )
          let end = stop.min((page + 1L) * 256L)
          while bin < end {
            let base = (bin % 256L).to_int() * self.channels
            for ch in 0..<self.channels {
              output.row.push(row[base + ch])
            }
            if output.row.length() == 256 * self.channels {
              output.flush()
            }
            bin += 1L
          }
        }
      }
      output.flush()
      parents(file, meta)
    },
    verify_paged,
  )
  total
}
