///|
/// Render one lane per channel with a shared amplitude scale.
/// Width counts bins on screen, excluding the left label gutter.
pub async fn Reader::preview(
  self : Reader,
  start : Int64,
  end : Int64,
  width : Int32,
) -> String {
  guard width <= 8192 else { fail("preview supports at most 8192 columns") }
  let cols = self.query(start, end, width)
  let mut scale = 1.0
  for col in cols {
    for p in col.peaks {
      if p.high > scale {
        scale = p.high
      }
      if -p.low > scale {
        scale = -p.low
      }
    }
  }
  let w = width.max(320) + 72
  let h = self.channels * 100 + 82
  let out = StringBuilder()
  out.write_string(
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 \{w} \{h}' role='img'><title>Waveform frames \{start} to \{end}</title>",
  )
  out.write_string(
    "<rect width='100%' height='100%' rx='10' fill='#102036'/><g font-family='monospace' fill='#d7e4f2' font-size='12'><text x='16' y='24'>\{self.rate} Hz · \{self.channels} ch · scale ±\{scale}</text>",
  )
  let dx = (w - 72).to_double() / width.to_double()
  for ch in 0..<self.channels {
    let y = 82 + ch * 100
    let color = if ch % 2 == 0 { "#56dfc0" } else { "#86b6ff" }
    out.write_string(
      "<text x='14' y='\{y+4}'>CH \{ch+1}</text><path stroke='#38516b' d='M56 \{y}H\{w-16}'/>",
    )
    out.write_string("<path stroke='\{color}' stroke-width='\{dx}' d='")
    for i, col in cols {
      let p = col.peaks[ch]
      let top = y.to_double() - p.high / scale * 42.0
      let bottom = y.to_double() - p.low / scale * 42.0
      let x = 56.0 + (i.to_double() + 0.5) * dx
      out.write_string("M\{x} \{top-0.35}V\{bottom+0.35}")
    }
    out.write_string("'/>")
  }
  out.write_string(
    "<text x='16' y='\{h-17}'>\{start} fr</text><text text-anchor='end' x='\{w-16}' y='\{h-17}'>\{end} fr</text></g></svg>",
  )
  out.to_string()
}
