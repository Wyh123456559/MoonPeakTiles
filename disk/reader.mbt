///|
/// An open MPT2 file. Queries read the pages they need and check each of them.
/// Call `close` when done.
pub struct Reader {
  rate : Int32
  channels : Int32
  frames : Int64
  priv meta : Layout
  priv file : @fs.File
  priv capacity : Int32
  priv pages : Array[(Int64, Array[@pt.Peak])]
  priv mut hits : Int64
  priv mut reads : Int64
  priv mut closed : Bool
}

///|
/// Frames [start,end) with the extrema of each channel, one plotted column.
#derive(Debug, Eq, ToJson)
pub(all) struct Window {
  start : Int64
  end : Int64
  peaks : Array[@pt.Peak]
}

///|
/// Open an index without a cache. Raises if the header or the length is wrong.
pub async fn Reader::open(path : String) -> Reader {
  open_index(path, false)
}

///|
/// Open a stable index with bounded cross-query reuse, e.g. Reader::cached(path, 32).
pub async fn Reader::cached(path : String, capacity : Int32) -> Reader {
  guard capacity > 0 && capacity <= 256 else {
    fail("expected 1..256 cache pages")
  }
  open_index(path, false, capacity~)
}

///|
async fn open_index(
  path : String,
  recover : Bool,
  capacity~ : Int32 = 0,
) -> Reader {
  let file = @fs.open(path, mode=ReadOnly)
  let mut ready = false
  defer (if !ready { file.close() })
  let size = file.size()
  guard size >= 24L else { fail("truncated MPT2 header") }
  let data = file.at(0L).read_exactly(24)
  guard data[:4] == b"MPT2" else {
    fail("expected MPT2, convert MPT1 with pack")
  }
  validate(data, 0L)
  let meta = layout(word(data, 4), word(data, 8), get64(data, 12))
  let leaf_end = if meta.levels.length() > 1 {
    meta.levels[1].offset
  } else {
    meta.size
  }
  guard size == meta.size || (recover && size >= leaf_end && size < meta.size) else {
    fail("MPT2 length mismatch, expected \{meta.size} bytes")
  }
  ready = true
  {
    file,
    meta,
    rate: meta.rate,
    channels: meta.channels,
    frames: meta.frames,
    capacity,
    pages: [],
    hits: 0L,
    reads: 0L,
    closed: false,
  }
}

///|
/// Close the file. Closing twice is allowed, queries afterwards raise.
pub fn Reader::close(self : Reader) -> Unit {
  if !self.closed {
    self.closed = true
    self.pages.clear()
    self.file.close()
  }
}

///|
/// Cross-query hits, successful query page reads, resident page count.
pub fn Reader::cache_stats(self : Reader) -> (Int64, Int64, Int32) {
  (self.hits, self.reads, self.pages.length())
}

///|
async fn Reader::fetch(
  self : Reader,
  depth : Int32,
  page : Int64,
) -> Array[@pt.Peak] {
  guard !self.closed else { fail("reader is closed") }
  let level = self.meta.levels[depth]
  let (key, _) = location(level, page, self.channels)
  for i, entry in self.pages {
    if entry.0 == key {
      self.hits += 1L
      self.pages.push(self.pages.remove(i))
      return entry.1
    }
  }
  let data = read_page(self.file, level, page, self.channels)
  self.reads += 1L
  if self.capacity > 0 && !self.closed {
    if self.pages.length() == self.capacity {
      ignore(self.pages.remove(0))
    }
    self.pages.push((key, data))
  }
  data
}

///|
/// Check every page, including levels not touched by a viewport.
pub async fn Reader::verify(self : Reader) -> Unit {
  for level in self.meta.levels {
    for page = 0L; page * 256L < level.bins; page = page + 1L {
      ignore(read_page(self.file, level, page, self.channels))
    }
  }
}

///|
fn combine(a : @pt.Peak, b : @pt.Peak) -> @pt.Peak {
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
/// A query walks forward. Keep only the most recent page of each level.
pub async fn Reader::query(
  self : Reader,
  start : Int64,
  end : Int64,
  width : Int32,
) -> Array[Window] {
  guard start >= 0L &&
    start < end &&
    end <= self.frames &&
    start % 64L == 0L &&
    (end == self.frames || end % 64L == 0L) else {
    fail(
      "expected aligned [start,end) within \{self.frames} frames (64-frame grid or EOF)",
    )
  }
  let first = start / 64L
  let count = (end + 63L) / 64L - first
  guard width > 0 && width <= 65536 && width.to_int64() <= count else {
    fail("width must be 1..min(65536, \{count} available bins)")
  }
  let cache : Array[(Int64, Array[@pt.Peak])?] = Array::make(
    self.meta.levels.length(),
    None,
  )
  let out = []
  let mut pos = first
  for x in 0..<width {
    let left = pos
    let stop = first + (x + 1).to_int64() * count / width.to_int64()
    let peaks = []
    while pos < stop {
      let mut span = 1L
      let mut depth = 0
      while span * 2L <= stop - pos && pos % (span * 2L) == 0L {
        span *= 2L
        depth += 1
      }
      let bin = pos / span
      let page = bin / 256L
      let data = match cache[depth] {
        Some((id, data)) if id == page => data
        _ => {
          let row = self.fetch(depth, page)
          cache[depth] = Some((page, row))
          row
        }
      }
      for ch in 0..<self.channels {
        let p = data[(bin % 256L).to_int() * self.channels + ch]
        if pos == left {
          peaks.push(p)
        } else {
          peaks[ch] = combine(peaks[ch], p)
        }
      }
      pos += span
    }
    out.push({ start: left * 64L, end: (stop * 64L).min(end), peaks, })
  }
  out
}
