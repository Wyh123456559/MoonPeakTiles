///|
/// One 120-pixel lane per channel, without labels.
fn svg(cols : Array[@pt.Column]) -> String raise {
  let h = cols[0].peaks.length() * 120
  let out = StringBuilder()
  out.write_string(
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 \{cols.length()} \{h}'><rect width='100%' height='100%' fill='#10263a'/><path stroke='#65e4cb' stroke-linecap='round' d='",
  )
  for x, col in cols {
    for ch, p in col.peaks {
      guard p.low >= -1.0 && p.high <= 1.0 else {
        fail("SVG requires normalized values in [-1,1], use json")
      }
      let y = (ch * 120 + 60).to_double()
      out.write_string("M\{x}.5 \{y-p.high*56.0}V\{y-p.low*56.0}")
    }
  }
  out.write_string("'/></svg>")
  out.to_string()
}
