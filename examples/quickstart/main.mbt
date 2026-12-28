///|
async fn main {
  guard @env.args()[1:] is [wav, path] else {
    abort("usage: quickstart INPUT.wav NEW.mpt2")
  }
  // Decode the recording once. An existing index is never overwritten.
  let frames = @disk.build_wav([wav], path)
  println("indexed \{frames} frames")

  // Any later query reads a few pages of the index instead of the audio.
  let reader = @disk.Reader::cached(path, 32)
  defer reader.close()
  for column in reader.query(64L, 256L, 2) {
    let left = column.peaks[0]
    println("[\{column.start}, \{column.end}) left \{left.low} .. \{left.high}")
  }
}
