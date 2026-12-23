///|
/// Scan for sustained sample peaks. Example: @disk.clips(path, 0.999, 3L).
pub async fn clips(
  path : String,
  threshold : Double,
  minimum : Int64,
  limit~ : Int32 = 65536,
) -> Array[@pt.Clip] {
  let mut state : @pt.ClipDetector? = None
  scan_audio(path, 1099511627776L, pcm => {
    let detector = match state {
      Some(d) => d
      None => {
        let d = @pt.ClipDetector::new(pcm.channels, threshold, minimum, limit~)
        state = Some(d)
        d
      }
    }
    detector.push(pcm.samples[:])
  }) catch {
    e => raise audio_error(e, path, 1)
  }
  guard state is Some(d) else { fail("no audio frames") }
  d.finish()
}
