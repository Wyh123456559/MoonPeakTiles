///|
/// Compare a channel pair in WAV or RF64. Example: @disk.balance(path,1,2).
pub async fn balance(
  path : String,
  first : Int32,
  second : Int32,
) -> @pt.Balance {
  let mut state : @pt.PairMeter? = None
  scan_audio(path, 1099511627776L, pcm => {
    let meter = match state {
      Some(m) => m
      None => {
        let m = @pt.PairMeter::new(pcm.channels, first, second)
        state = Some(m)
        m
      }
    }
    meter.push(pcm.samples[:])
  }) catch {
    e => raise audio_error(e, path, 1)
  }
  guard state is Some(m) else { fail("no audio frames") }
  m.finish()
}
