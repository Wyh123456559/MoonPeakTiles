///|
/// Extend a stable MPT2 into a new file, e.g. append_wav(base,[next],dest).
pub async fn append_wav(
  base : String,
  paths : Array[String],
  dest : String,
) -> Int64 {
  extend_index(base, paths, dest, 1)
}

///|
/// Diagnostics count segments from `first`, the caller's number for paths[0].
async fn extend_index(
  base : String,
  paths : Array[String],
  dest : String,
  first : Int32,
) -> Int64 {
  guard !paths.is_empty() else { fail("supply new segments to append") }
  let sources = paths.copy()
  let old = Reader::open(base)
  defer old.close()
  let mut frames = 0L
  publish(
    dest,
    file => {
      let leaves : Leaves = {
        file,
        rate: old.rate,
        channels: old.channels,
        frames: old.frames,
        offset: 24L,
        row: [],
      }
      let level = old.meta.levels[0]
      for page = 0L; page * 256L < level.bins; page = page + 1L {
        leaves.row.append(read_page(old.file, level, page, old.channels))
        // A full page of bins can still end with an incomplete bin.
        if (page + 1L) * 16384L <= old.frames {
          leaves.flush()
        }
      }
      frames = extend_leaves(leaves, sources, Some(old), first~)
    },
    verify_paged,
  )
  frames
}
