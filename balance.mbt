///|
/// Comparison of two channels, numbered from one. `difference_db` is the RMS
/// level of the first minus the second and None if either is silent. A constant
/// channel has no `correlation`. At -0.9 or below, `inversion_risk` warns that
/// the channels may cancel in a mono mix.
#derive(Debug, Eq)
pub struct Balance {
  first : Int32
  second : Int32
  frames : Int64
  rms_first : Double
  rms_second : Double
  difference_db : Double?
  correlation : Double?
  inversion_risk : Bool
  silent_channel : Int32?
}

///|
pub impl ToJson for Balance with fn to_json(self) {
  {
    "first": ToJson::to_json(self.first),
    "second": ToJson::to_json(self.second),
    "frames": ToJson::to_json(self.frames),
    "rms_first": ToJson::to_json(self.rms_first),
    "rms_second": ToJson::to_json(self.rms_second),
    "difference_db": metric(self.difference_db),
    "correlation": metric(self.correlation),
    "inversion_risk": ToJson::to_json(self.inversion_risk),
    "silent_channel": metric(self.silent_channel),
  }
}

///|
/// Running comparison of two channels of an interleaved recording.
struct PairMeter {
  channels : Int32
  first : Int32
  second : Int32
  mut frames : Int64
  mut x : Double
  mut y : Double
  mut xx : Double
  mut yy : Double
  mut xy : Double
  mut left : Double
  mut right : Double
}

///|
/// Select two distinct one-based channels, e.g. PairMeter::new(6, 1, 2).
pub fn PairMeter::new(
  channels : Int32,
  first : Int32,
  second : Int32,
) -> PairMeter raise {
  guard channels >= 2 &&
    channels <= 8 &&
    first > 0 &&
    first <= channels &&
    second > 0 &&
    second <= channels &&
    first != second else {
    fail(
      "select two different channel numbers within 1..channels (2..8 channels)",
    )
  }
  {
    channels,
    first,
    second,
    frames: 0L,
    x: 0.0,
    y: 0.0,
    xx: 0.0,
    yy: 0.0,
    xy: 0.0,
    left: 0.0,
    right: 0.0,
  }
}

///|
/// Online centered covariance keeps DC offsets out of correlation.
pub fn PairMeter::push(
  self : PairMeter,
  samples : ArrayView[Double],
) -> Unit raise {
  let n = checked_frames(samples, self.channels)
  guard self.frames + n.to_int64() <= 1099511627776L else {
    fail("pair timeline exceeds 2^40 frames")
  }
  for i in 0..<n {
    let base = i * self.channels
    let a = samples[base + (self.first - 1)]
    let b = samples[base + (self.second - 1)]
    let dx = a - self.x
    let dy = b - self.y
    self.frames += 1L
    self.x += dx / self.frames.to_double()
    self.y += dy / self.frames.to_double()
    self.xx += dx * (a - self.x)
    self.yy += dy * (b - self.y)
    self.xy += dx * (b - self.y)
    self.left += a * a
    self.right += b * b
  }
}

///|
/// Report first minus second in dB. Constant channels have no Pearson coefficient.
pub fn PairMeter::finish(self : PairMeter) -> Balance raise {
  guard self.frames > 0L else { fail("no audio frames") }
  let a = (self.left / self.frames.to_double()).sqrt()
  let b = (self.right / self.frames.to_double()).sqrt()
  let correlation = if self.xx > 0.0 && self.yy > 0.0 {
    Some((self.xy / (self.xx.sqrt() * self.yy.sqrt())).max(-1.0).min(1.0))
  } else {
    None
  }
  let silent_channel = if a == 0.0 && b > 0.0 {
    Some(self.first)
  } else if b == 0.0 && a > 0.0 {
    Some(self.second)
  } else {
    None
  }
  {
    first: self.first,
    second: self.second,
    frames: self.frames,
    rms_first: a,
    rms_second: b,
    difference_db: if a > 0.0 && b > 0.0 {
      dbfs(a / b)
    } else {
      None
    },
    correlation,
    inversion_risk: correlation.unwrap_or(0.0) <= -0.9,
    silent_channel,
  }
}
