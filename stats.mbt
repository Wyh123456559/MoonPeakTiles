///|
/// Levels of one channel, where 1.0 is full scale. `mean` is the DC offset and
/// `crest` the ratio of peak to RMS. Values without meaning for silence are None.
#derive(Debug, Eq)
pub struct ChannelStats {
  mean : Double
  peak : Double
  rms : Double
  peak_dbfs : Double?
  rms_dbfs : Double?
  crest : Double?
}

///|
fn[T : ToJson] metric(x : T?) -> Json {
  match x {
    Some(v) => ToJson::to_json(v)
    None => Json::null()
  }
}

///|
pub impl ToJson for ChannelStats with fn to_json(self) {
  {
    "mean": ToJson::to_json(self.mean),
    "peak": ToJson::to_json(self.peak),
    "rms": ToJson::to_json(self.rms),
    "peak_dbfs": metric(self.peak_dbfs),
    "rms_dbfs": metric(self.rms_dbfs),
    "crest": metric(self.crest),
  }
}

///|
fn dbfs(x : Double) -> Double? {
  if x == 0.0 {
    None
  } else {
    Some(20.0 * @math.log10(x))
  }
}

///|
/// Channel order follows interleaving. For example, e.stats(0L, e.frames).
pub fn EnergyIndex::stats(
  self : EnergyIndex,
  start : Int64,
  end : Int64,
) -> Array[ChannelStats] raise {
  let bins = self.reduce(start, end)
  let n = (end - start).to_double()
  bins.map(m => {
    let rms = (m.squares / n).sqrt()
    {
      mean: m.sum / n,
      peak: m.peak,
      rms,
      peak_dbfs: dbfs(m.peak),
      rms_dbfs: dbfs(rms),
      crest: if rms > 0.0 {
        Some(m.peak / rms)
      } else {
        None
      },
    }
  })
}
