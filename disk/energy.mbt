///|
/// Calculate energy from WAV or RF64 PCM. Example: @disk.energy(path, block=480).
pub async fn energy(path : String, block~ : Int32 = 1024) -> @pt.EnergyIndex {
  let mut state : @pt.EnergyBuilder? = None
  scan_audio(path, 1099511627776L, pcm => {
    let b = match state {
      Some(b) => b
      None => {
        let b = @pt.EnergyBuilder::new(pcm.sample_rate, pcm.channels, block~)
        state = Some(b)
        b
      }
    }
    b.push(pcm.samples[:])
  }) catch {
    e => raise audio_error(e, path, 1)
  }
  guard state is Some(b) else { fail("no audio frames") }
  b.finish()
}
