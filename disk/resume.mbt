///|
/// Checkpoint the first completed segment group and continue with the rest.
/// Reuse a tracked prefix after interruption, e.g. resume_wav(paths,2,checkpoint,out).
pub async fn resume_wav(
  paths : Array[String],
  completed : Int32,
  checkpoint : String,
  dest : String,
) -> Int64 {
  guard completed > 0 && completed < paths.length() else {
    fail(
      "choose a checkpoint after at least one segment and before the final segment",
    )
  }
  guard !@fs.exists(dest) &&
    dest != checkpoint &&
    dest != checkpoint + ".sources" else {
    fail("choose a fresh destination distinct from the checkpoint")
  }
  let prefix = paths[:completed].to_owned()
  let tail = paths[completed:].to_owned()
  if @fs.exists(checkpoint) {
    check_sources(prefix, checkpoint)
  } else {
    guard !@fs.exists(checkpoint + ".sources") else {
      fail("incomplete checkpoint, choose a fresh checkpoint path")
    }
    ignore(build_tracked(prefix, checkpoint))
  }
  extend_index(checkpoint, tail, dest, completed + 1)
}
