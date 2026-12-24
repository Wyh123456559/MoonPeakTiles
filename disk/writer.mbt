///|
/// Build each parent page from at most two child pages.
async fn parents(
  file : @fs.File,
  meta : Layout,
  prefix~ : Reader? = None,
) -> Unit {
  let c = meta.channels
  for depth in 1..<meta.levels.length() {
    let child = meta.levels[depth - 1]
    let level = meta.levels[depth]
    for page = 0L; page * 256L < level.bins; page = page + 1L {
      if prefix is Some(old) &&
        depth < old.meta.levels.length() &&
        (page + 1L) * 256L * (64L << depth) <= old.frames {
        let prior = read_page(old.file, old.meta.levels[depth], page, c)
        let (offset, _) = location(level, page, c)
        file.at(offset).write(encode_page(prior[:], offset))
        continue
      }
      let row = []
      for j in 0..<2 {
        let id = page * 2L + j.to_int64()
        if id * 256L >= child.bins {
          break
        }
        let input = read_page(file, child, id, c)
        for i = 0; i < input.length(); i = i + 2 * c {
          for ch in 0..<c {
            let p = input[i + ch]
            row.push(
              if i + c < input.length() {
                combine(p, input[i + c + ch])
              } else {
                p
              },
            )
          }
        }
      }
      let (offset, _) = location(level, page, c)
      file.at(offset).write(encode_page(row[:], offset))
    }
  }
  file.at(0L).write(header(meta))
}

///|
/// Convert a verified in-memory index to a new paged file.
pub async fn pack(index : @pt.PeakIndex, dest : String) -> Unit {
  let meta = layout(index.rate, index.channels, index.frames.to_int64())
  publish(
    dest,
    file => {
      for start = 0; start < index.frames; start = start + 16384 {
        let end = (start + 16384).min(index.frames)
        let cols = index.query(start, end, (end - start + 63) / 64)
        let row = []
        for col in cols {
          for p in col.peaks {
            row.push(p)
          }
        }
        let (offset, _) = location(
          meta.levels[0],
          start.to_int64() / 16384L,
          index.channels,
        )
        file.at(offset).write(encode_page(row[:], offset))
      }
      parents(file, meta)
    },
    verify_paged,
  )
}
