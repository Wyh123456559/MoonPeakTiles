///|
/// Check every page and the reduction rule linking adjacent levels.
/// A child page contains an even number of bins unless it ends the level.
pub async fn Reader::audit(self : Reader) -> Unit {
  let levels = self.meta.levels
  let c = self.channels
  if levels.length() == 1 {
    self.verify()
    return
  }
  for depth in 1..<levels.length() {
    let parent = levels[depth]
    let child = levels[depth - 1]
    for page = 0L; page * 256L < parent.bins; page = page + 1L {
      let actual = read_page(self.file, parent, page, c)
      let mut input : Array[@pt.Peak] = []
      for j in 0..<(actual.length() / c) {
        if j % 128 == 0 {
          input = read_page(
            self.file,
            child,
            page * 2L + (j / 128).to_int64(),
            c,
          )
        }
        let bin = page * 256L + j.to_int64()
        for ch in 0..<c {
          let i = j % 128 * 2 * c + ch
          let a = input[i]
          let b = if i + c < input.length() { input[i + c] } else { a }
          let p = actual[j * c + ch]
          guard (p.low == a.low || p.low == b.low) &&
            p.low <= a.low &&
            p.low <= b.low &&
            (p.high == a.high || p.high == b.high) &&
            p.high >= a.high &&
            p.high >= b.high else {
            fail(
              "inconsistent MPT2 level \{depth}, bin \{bin}, channel \{ch+1}. Check source before recovering",
            )
          }
        }
      }
    }
  }
}
