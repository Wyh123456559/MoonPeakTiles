///|
/// Levels, channel pairs, sustained peaks and pauses of one recording. `block` is
/// the number of frames behind each level measurement.
#derive(ToJson)
pub struct Quality {
  rate : Int32
  frames : Int64
  block : Int32
  channels : Array[@pt.ChannelStats]
  pairs : Array[@pt.Balance]
  clips : Array[@pt.Clip]
  quiet : @pt.PauseReport
}

///|
/// Review one file in one decoding pass, e.g. quality(path, block=441).
pub async fn quality(path : String, block~ : Int32 = 1024) -> Quality {
  let mut state : (@pt.EnergyBuilder, @pt.ClipDetector, Array[@pt.PairMeter])? = None
  scan_audio(path, 1099511627776L, pcm => {
    let (energy, clips, pairs) = match state {
      Some(s) => s
      None => {
        let c = pcm.channels
        let energy = @pt.EnergyBuilder::new(pcm.rate, c, block~)
        let clips = @pt.ClipDetector::new(c, 0.999, 3L)
        let pairs = []
        for i in 1..<(c + 1) {
          for j in (i + 1)..<(c + 1) {
            pairs.push(@pt.PairMeter::new(c, i, j))
          }
        }
        state = Some((energy, clips, pairs))
        (energy, clips, pairs)
      }
    }
    energy.push(pcm.samples[:])
    clips.push(pcm.samples[:])
    for pair in pairs {
      pair.push(pcm.samples[:])
    }
  }) catch {
    e => raise audio_error(e, path, 1)
  }
  guard state is Some((builder, detector, meters)) else {
    fail("no audio frames")
  }
  let e = builder.finish()
  let rate = e.rate.to_int64()
  let pairs = []
  for m in meters {
    pairs.push(m.finish())
  }
  {
    rate: e.rate,
    frames: e.frames,
    block,
    channels: e.stats(0L, e.frames),
    pairs,
    clips: detector.finish(),
    quiet: e.pauses((rate + 1L) / 2L, gap=rate / 50L),
  }
}
