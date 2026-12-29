///|
/// Decoded frames with interleaved channels. Integer PCM is scaled to [-1,1).
priv struct Pcm {
  rate : Int32
  channels : Int32
  samples : Array[Double]
}

///|
/// Read the ranges that the decoder asks for and hand complete frames to
/// `accept` in blocks of at most 64 KiB.
async fn scan_audio(
  path : String,
  remaining : Int64,
  accept : async (Pcm) -> Unit,
) -> Unit {
  let src = @fs.open(path, mode=ReadOnly)
  defer src.close()
  guard src.kind() == @fs.Regular else { fail("expected a regular WAV file") }
  let wav = @pt.WavReader::new(src.size())
  while wav.wants() is Some((offset, length)) {
    let samples = wav.feed(src.at(offset).read_exactly(length))
    guard wav.info() is Some(info) else { continue }
    guard info.frames <= remaining else {
      fail("recording exceeds the 2^40 frame limit")
    }
    if !samples.is_empty() {
      accept({ rate: info.rate, channels: info.channels, samples, })
    }
  }
}
