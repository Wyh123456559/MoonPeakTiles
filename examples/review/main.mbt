///|
fn clock(frame : Int64, rate : Int32) -> String {
  let ms = frame * 1000L / rate.to_int64()
  let sec = ms / 1000L
  let minutes = (100L + sec / 60L % 60L).to_string()
  let seconds = (100L + sec % 60L).to_string()
  let fraction = (1000L + ms % 1000L).to_string()
  "\{sec/3600L}:\{minutes[1:]}:\{seconds[1:]}.\{fraction[1:]}"
}

///|
fn section(total : Int64, i : Int32, n : Int32) -> @disk.Span {
  let bins = (total + 63L) / 64L
  let left = bins * i.to_int64() / n.to_int64() * 64L
  let right = bins * (i + 1).to_int64() / n.to_int64() * 64L
  { start: left, end: right.min(total), }
}

///|
async fn report(r : @disk.Reader) -> String {
  r.audit()
  let bins = (r.frames + 63L) / 64L
  let n = ((bins + 959L) / 960L).min(16L).to_int()
  let out = StringBuilder()
  out.write_string(
    (
      #|<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
      #|<title>Recording review</title><style>
      #|body{max-width:1040px;margin:4vw auto;padding:0 4%;font:16px/1.6 system-ui;background:#f3f6f9;color:#102036}
      #|svg{display:block;width:100%;margin:1em 0}summary{cursor:pointer;font:600 15px monospace}details{padding:1em;border-bottom:1px solid #ccd7e0}details[open]{background:white}a{color:#056056}h1{margin:0}small{letter-spacing:.12em;color:#056056}
      #|</style><main><small>WAVEFORM REVIEW</small>
    ),
  )
  out.write_string(
    "<h1>\{clock(r.frames,r.rate)}</h1><p>\{r.frames} frames · \{r.rate} Hz · \{r.channels} channels</p>",
  )
  out.write_string(r.preview(0L, r.frames, bins.min(960L).to_int()))
  out.write_string(
    "<h2>Channel peaks</h2><p>First section containing each absolute sample peak. Values use linear amplitude.</p>",
  )
  let best = Array::make(r.channels, -1.0)
  let locations = Array::make(r.channels, 0)
  for i in 0..<n {
    let s = section(r.frames, i, n)
    let col = r.query(s.start, s.end, 1)[0]
    for ch, p in col.peaks {
      let magnitude = if -p.low > p.high { -p.low } else { p.high }
      if magnitude > best[ch] {
        best[ch] = magnitude
        locations[ch] = i
      }
    }
  }
  for ch, value in best {
    let i = locations[ch]
    let span = section(r.frames, i, n)
    out.write_string(
      "<p>CH \{ch+1} &nbsp; <b>\{value}</b> &nbsp; <a href='#s\{i}'>\{clock(span.start,r.rate)} – \{clock(span.end,r.rate)}</a></p>",
    )
  }
  out.write_string(
    "<h2>Detail views</h2><p>Expand a section to inspect it. Each plot shows its own scale.</p>",
  )
  for i in 0..<n {
    let span = section(r.frames, i, n)
    let width = ((span.end - span.start + 63L) / 64L).min(960L).to_int()
    let open = if locations.contains(i) { " open" } else { "" }
    out.write_string(
      "<details id='s\{i}'\{open}><summary>\{clock(span.start,r.rate)} – \{clock(span.end,r.rate)}</summary>",
    )
    out.write_string(r.preview(span.start, span.end, width))
    out.write_string("</details>")
  }
  out.write_string("</main></html>")
  out.to_string()
}

///|
async fn review(src : String, dest : String) -> Unit {
  let dir = @fs.tmpdir(prefix="review")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/audio.mpt2"
  ignore(@disk.build_wav([src], path))
  let r = @disk.Reader::open(path)
  defer r.close()
  let html = report(r)
  @fs.write_text(dest, html, create_mode=CreateNew)
  println("Reviewed \{r.frames} frames in \{r.channels} channels")
}

///|
async fn main {
  guard @env.args()[1:] is [src, dest] else {
    @stdio.stderr.text.write("usage: review INPUT.wav NEW.html\n")
    @env.exit(2)
  }
  review(src, dest) catch {
    e => {
      @stdio.stderr.text.write("review: \{@disk.describe(e)}\n")
      @env.exit(1)
    }
  }
}
