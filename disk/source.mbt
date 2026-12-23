///|
/// Hash full files with bounded reads. Length prefixes distinguish segment
/// boundaries and repeated sources without recording local file names.
async fn digest(paths : Array[String]) -> Bytes {
  let state = @crypto.SHA256::new()
  for path in paths {
    let file = @fs.open(path, mode=ReadOnly)
    defer file.close()
    guard file.kind() == @fs.Regular else {
      fail("expected regular file \{path}")
    }
    let length = file.size()
    state.update(length.reinterpret_as_uint64().to_le_bytes())
    let mut left = length
    while left > 0L {
      let size = left.min(65536L).to_int()
      state.update(file.read_exactly(size))
      left -= size.to_int64()
    }
    guard file.size() == length else {
      fail("file changed while hashing \{path}")
    }
  }
  Bytes::from_array(state.finalize()[:])
}

///|
/// Build a new MPT2 with a companion source record. Keep files stable
/// throughout the call. Example: `@disk.build_tracked([wav], index)`.
pub async fn build_tracked(paths : Array[String], dest : String) -> Int64 {
  let sources = paths.copy()
  guard !sources.is_empty() else { fail("supply at least one WAV segment") }
  let before = digest(sources)
  let side = dest + ".sources"
  let mut recorded = false
  errdefer (if recorded { @fs.remove(side, allow_missing=true) })
  let mut frames = 0L
  publish(dest, file => frames = stream_into(sources, file), path => {
    verify_paged(path)
    guard digest(sources) == before else {
      fail("sources changed during build, retry on stable files")
    }
    let record = Buffer()
    record.write_bytesview(b"MPS1")
    record.write_bytesview(before)
    record.write_bytesview(digest([path]))
    let bytes = record.to_bytes()
    publish(side, file => file.write(bytes), candidate => {
      guard @fs.read_binary(candidate) == bytes else {
        fail("source record readback mismatch")
      }
    })
    recorded = true
  })
  frames
}

///|
/// Check source order and content before reusing the corresponding index.
/// For example, `@disk.check_sources([wav], index)` raises on stale input.
pub async fn check_sources(paths : Array[String], index : String) -> Unit {
  let sources = paths.copy()
  guard !sources.is_empty() else { fail("supply at least one WAV segment") }
  let file = @fs.open(index + ".sources", mode=ReadOnly)
  defer file.close()
  guard file.kind() == @fs.Regular && file.size() == 68L else {
    fail("invalid source record length, rebuild with track")
  }
  let record = file.read_exactly(68)
  guard record[:4] == b"MPS1" else {
    fail("unknown source record, rebuild with track")
  }
  guard record[36:] == digest([index])[:] else {
    fail("index does not match source record, rebuild with track")
  }
  guard record[4:36] == digest(sources)[:] else {
    fail("source content or order changed, rebuild with track")
  }
}
