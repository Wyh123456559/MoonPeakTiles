///|
extern "js" fn install(
  load : (String) -> String,
  plot : (Int32, Int32, Int32, Int32) -> String,
) -> Unit =
  #| (load,plot) => { if(typeof window !== "undefined") window.mount(load,plot) }

///|
/// Reduce all covered extrema for each display column, never decimate peaks.
fn draw(
  w : @pt.Waveform,
  start : Int32,
  end : Int32,
  ch : Int32,
  width : Int32,
) -> String raise {
  guard start >= 0 &&
    start < end &&
    end <= w.length &&
    width > 0 &&
    width <= 4096 else {
    fail("invalid plot bounds")
  }
  let n = width.min(end - start)
  let out = StringBuilder()
  for x in 0..<n {
    let left = start +
      (x.to_int64() * (end - start).to_int64() / n.to_int64()).to_int()
    let right = start +
      ((x + 1).to_int64() * (end - start).to_int64() / n.to_int64()).to_int()
    let mut lo = 1.0
    let mut hi = -1.0
    for i in left..<right {
      let p = w.pixel(i, ch)
      lo = lo.min(p.low)
      hi = hi.max(p.high)
    }
    out.write_string("M\{x}.5 \{100.0-98.0*hi}V\{100.0-98.0*lo}")
  }
  out.to_string()
}

///|
fn main {
  let mut current : @pt.Waveform? = None
  install(
    text => {
      let w = @pt.Waveform::parse_json(text) catch { _ => return "" }
      current = Some(w)
      "\{w.length},\{w.channels},\{w.rate},\{w.step}"
    },
    (a, b, c, n) => {
      guard current is Some(w) else { return "" }
      draw(w, a, b, c, n) catch {
        _ => ""
      }
    },
  )
}
