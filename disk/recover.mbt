///|
/// Reconstruct derived levels from a complete, validated leaf sequence.
/// Truncation is accepted only after the final leaf checksum.
pub async fn recover(src : String, dest : String) -> Int64 {
  let reader = open_index(src, true)
  defer reader.close()
  let all : Array[Span] = [{ start: 0L, end: reader.frames, }]
  reader.splice(all[:], dest)
}
