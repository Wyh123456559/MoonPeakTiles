///|
/// Builders that see every decoded block once.
priv struct Meters {
  peaks : @pt.PeakBuilder
  energy : @pt.EnergyBuilder
  // None after more runs than the page can list.
  mut clips : @pt.ClipDetector?
}

///|
/// A WAV file on its way through the decoder. The page supplies the bytes.
priv struct Import {
  reader : @pt.WavReader
  mut meters : Meters?
}

///|
/// What the page shows. One plotted bin covers 64 frames of a recording or
/// one pixel of a BBC file.
priv enum View {
  Recording(@pt.PeakIndex, @pt.EnergyIndex)
  Bbc(@pt.Waveform)
}

///|
/// Longest list of full-scale runs, enough to find the problem.
const LIMIT = 1000

///|
fn Import::feed(self : Import, bytes : Bytes) -> Unit raise {
  let samples = self.reader.feed(bytes)
  guard self.reader.info() is Some(info) && !samples.is_empty() else { return }
  let meters = match self.meters {
    Some(m) => m
    None => {
      // Blocks of 10 ms, or longer if the index would exceed its capacity.
      let least = info.frames * info.channels.to_int64() / 1000000L + 1L
      let block = (info.rate / 100).max(least.to_int())
      let m : Meters = {
        peaks: @pt.PeakBuilder::new(info.rate, info.channels),
        energy: @pt.EnergyBuilder::new(info.rate, info.channels, block~),
        clips: Some(
          @pt.ClipDetector::new(info.channels, 0.999, 3L, limit=LIMIT),
        ),
      }
      self.meters = Some(m)
      m
    }
  }
  meters.peaks.push(samples[:])
  meters.energy.push(samples[:])
  if meters.clips is Some(clips) {
    clips.push(samples[:]) catch {
      _ => meters.clips = None
    }
  }
}

///|
/// Pauses last at least 0.3 s. Values that do not apply are null.
fn Import::finish(self : Import) -> (View, Json) raise {
  guard self.meters is Some(m) && self.reader.wants() is None else {
    fail("the recording is incomplete")
  }
  let peaks = m.peaks.finish()
  let energy = m.energy.finish()
  let clips : Array[@pt.Clip]? = match m.clips {
    Some(c) => Some(c.finish()) catch { _ => None }
    None => None
  }
  let pauses = energy.pauses(
      peaks.rate.to_int64() * 3L / 10L + 1L,
      gap=energy.block.to_int64() * 2L,
    ).pauses
  let facts : Json = {
    "rate": ToJson::to_json(peaks.rate),
    "channels": ToJson::to_json(peaks.channels),
    "step": 64,
    "bins": ToJson::to_json((peaks.frames - 1) / 64 + 1),
    "frames": ToJson::to_json(peaks.frames),
    "clips": match clips {
      Some(list) =>
        Json::array(
          list.map(c => {
            [
              ToJson::to_json(c.channel),
              Json::number(c.start.to_double()),
              Json::number(c.end.to_double()),
            ]
          }),
        )
      None => Json::null()
    },
    "pauses": Json::array(
      pauses.map(p => {
        [Json::number(p.start.to_double()), Json::number(p.end.to_double())]
      }),
    ),
  }
  (Recording(peaks, energy), facts)
}

///|
/// BBC files store no sample count and no levels, only pixels. Those at
/// either integer limit are listed like the full-scale runs of a recording.
fn open_bbc(w : @pt.Waveform) -> (View, Json) raise {
  let top = 1.0 - 1.0 / (1 << (w.bits - 1)).to_double()
  let clips = []
  for i in 0..<w.length {
    for ch in 0..<w.channels {
      let p = w.pixel(i, ch)
      if p.low == -1.0 || p.high == top {
        clips.push([i, ch])
      }
    }
  }
  let step = w.step.to_double()
  let facts : Json = {
    "rate": ToJson::to_json(w.rate),
    "channels": ToJson::to_json(w.channels),
    "step": ToJson::to_json(w.step),
    "bins": ToJson::to_json(w.length),
    "frames": Json::null(),
    "clips": if clips.length() > LIMIT {
      Json::null()
    } else {
      Json::array(
        clips.map(c => {
          [
            ToJson::to_json(c[1] + 1),
            Json::number(c[0].to_double() * step),
            Json::number((c[0] + 1).to_double() * step),
          ]
        }),
      )
    },
    "pauses": Json::null(),
  }
  (Bbc(w), facts)
}

///|
/// SVG path with one stroke per column in a box that is 200 units high.
/// Every column covers all of its extrema, so short peaks never disappear.
fn draw(
  view : View,
  start : Int32,
  end : Int32,
  ch : Int32,
  width : Int32,
) -> String raise {
  guard start >= 0 && start < end && width > 0 && width <= 4096 else {
    fail("invalid plot bounds")
  }
  let n = width.min(end - start)
  let out = StringBuilder()
  let stroke = (x : Int32, low : Double, high : Double) => {
    out.write_string("M\{x}.5 \{100.0-98.0*high}V\{100.0-98.0*low}")
  }
  match view {
    Recording(index, _) => {
      let stop = if end > (index.frames - 1) / 64 {
        index.frames
      } else {
        end * 64
      }
      for x, column in index.query(start * 64, stop, n) {
        stroke(x, column.peaks[ch].low, column.peaks[ch].high)
      }
    }
    Bbc(w) => {
      guard end <= w.length else { fail("invalid plot bounds") }
      let span = (end - start).to_int64()
      let edge = (x : Int32) => {
        start + (x.to_int64() * span / n.to_int64()).to_int()
      }
      for x in 0..<n {
        let mut low = 1.0
        let mut high = -1.0
        for i in edge(x)..<edge(x + 1) {
          let p = w.pixel(i, ch)
          low = low.min(p.low)
          high = high.max(p.high)
        }
        stroke(x, low, high)
      }
    }
  }
  out.to_string()
}

///|
/// Levels of the bins [start,end), widened to the blocks of the energy index.
/// Null for BBC files, which store no levels.
fn levels(view : View, start : Int32, end : Int32) -> Json raise {
  guard view is Recording(_, energy) else { return Json::null() }
  let block = energy.block.to_int64()
  let from = start.to_int64() * 64L / block * block
  let to = ((end.to_int64() * 64L + block - 1L) / block * block).min(
    energy.frames,
  )
  {
    "start": Json::number(from.to_double()),
    "end": Json::number(to.to_double()),
    "channels": ToJson::to_json(energy.stats(from, to)),
  }
}

///|
fn export_bbc(view : View) -> @pt.Waveform raise {
  match view {
    Recording(index, _) => @pt.Waveform::from_index(index, 16)
    Bbc(w) => w
  }
}

///|
/// Failures carry a source location that does not help the reader.
fn message(error : Error) -> String {
  let text = match error {
    Failure(text) => text
    e => "\{e}"
  }
  match text.find(" FAILED: ") {
    Some(i) => text[i + 9:].to_owned()
    None => text
  }
}

///|
/// The page receives plain values. Text that starts with "!" is an error.
extern "js" fn install(
  begin : (Double) -> String,
  wants : () -> String,
  feed : (Bytes) -> String,
  finish : () -> String,
  open_json : (String) -> String,
  open_dat : (Bytes) -> String,
  plot : (Int32, Int32, Int32, Int32) -> String,
  levels : (Int32, Int32) -> String,
  to_json : () -> String,
  to_dat : () -> Bytes,
) -> Unit =
  #| (begin, wants, feed, finish, openJson, openDat, plot, levels, toJson, toDat) => {
  #|   if (typeof window !== "undefined")
  #|     window.mount({ begin, wants, feed, finish, openJson, openDat, plot, levels, toJson, toDat })
  #| }

///|
fn main {
  let mut pending : Import? = None
  let mut current : View? = None
  let show = (result : (View, Json)) => {
    current = Some(result.0)
    result.1.stringify()
  }
  let attempt = (action : () -> String raise) => {
    action() catch {
      e => "!" + message(e)
    }
  }
  install(
    size => {
      attempt(() => {
        let reader = @pt.WavReader::new(size.to_int64())
        pending = Some({ reader, meters: None, })
        ""
      })
    },
    () => {
      match pending {
        Some(p) if p.reader.wants() is Some((at, n)) => "\{at},\{n}"
        _ => ""
      }
    },
    bytes => {
      attempt(() => {
        guard pending is Some(p) else { fail("open a file first") }
        p.feed(bytes)
        ""
      })
    },
    () => {
      attempt(() => {
        guard pending is Some(p) else { fail("open a file first") }
        pending = None
        show(p.finish())
      })
    },
    text => attempt(() => show(open_bbc(@pt.Waveform::parse_json(text)))),
    bytes => attempt(() => show(open_bbc(@pt.Waveform::parse_binary(bytes)))),
    (start, end, ch, width) => {
      attempt(() => {
        guard current is Some(v) else { fail("open a file first") }
        draw(v, start, end, ch, width)
      })
    },
    (start, end) => {
      attempt(() => {
        guard current is Some(v) else { fail("open a file first") }
        levels(v, start, end).stringify()
      })
    },
    () => {
      attempt(() => {
        guard current is Some(v) else { fail("open a file first") }
        export_bbc(v).json()
      })
    },
    () => {
      guard current is Some(v) else { return b"" }
      export_bbc(v).binary() catch {
        _ => b""
      }
    },
  )
}
