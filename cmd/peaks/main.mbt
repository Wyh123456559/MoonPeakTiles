///|
async fn index(path : String) -> @pt.PeakIndex {
  let file = @fs.open(path, mode=ReadOnly)
  defer file.close()
  let decoder = @wav.WavStreamDecoder::new(clamp=false)
  let mut state : @pt.PeakBuilder? = None
  let mut problem : String? = None
  while file.read() is Some(block) {
    decoder.feed(block, fn(pcm) {
      if problem is None {
        try {
          let builder = match state {
            Some(b) => b
            None => {
              let b = @pt.PeakBuilder::new(pcm.sample_rate, pcm.channels)
              state = Some(b)
              b
            }
          }
          builder.push(pcm.samples[:])
        } catch {
          e => problem = Some(e.to_string())
        }
      }
    })
    if problem is Some(message) {
      fail(message)
    }
  }
  ignore(decoder.finish())
  guard state is Some(b) else { fail("WAV contains no frames") }
  b.finish()
}

///|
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

///|
async fn run(args : Array[String]) -> Unit {
  match args {
    ["audit", src] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      reader.audit()
      println("Checked every level for \{reader.frames} frames")
    }
    ["preview", src, left, right, w, dest] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      let end = if right == "eof" {
        reader.frames
      } else {
        @string.parse_int64(right)
      }
      let image = reader.preview(
        @string.parse_int64(left),
        end,
        @string.parse_int(w),
      )
      @fs.write_text(dest, image, create_mode=CreateNew)
    }
    ["recover", src, dest] => {
      let frames = @disk.recover(src, dest)
      println("Rebuilt zoom levels for \{frames} frames")
    }
    ["splice", src, dest, .. bounds] => {
      guard bounds.length() % 2 == 0 else { fail("supply START END pairs") }
      let reader = @disk.Reader::open(src)
      defer reader.close()
      let cuts : Array[@disk.Span] = []
      for i = 0; i < bounds.length(); i = i + 2 {
        let end = if bounds[i + 1] == "eof" {
          reader.frames
        } else {
          @string.parse_int64(bounds[i + 1])
        }
        cuts.push({ start: @string.parse_int64(bounds[i]), end, })
      }
      let frames = reader.splice(cuts[:], dest)
      println("\{frames} frames assembled")
    }
    ["quiet", src, amp, min_frames, dest] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      let spans = reader.quiet(
        @string.parse_double(amp),
        @string.parse_int64(min_frames),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(spans).stringify(),
        create_mode=CreateNew,
      )
    }
    ["time", src, left, right, w, dest] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      let cols = reader.query_ms(
        @string.parse_int64(left),
        @string.parse_int64(right),
        @string.parse_int(w),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(cols).stringify(),
        create_mode=CreateNew,
      )
    }
    ["stream", dest, .. sources] => {
      let frames = @disk.build_wav(sources.to_owned(), dest)
      println("\{frames} frames indexed")
    }
    ["pack", src, dest] => {
      let file = @fs.open(src, mode=ReadOnly)
      defer file.close()
      let size = file.size()
      guard size >= 20 && size <= 32000020 else {
        fail("MPT1 size outside limits")
      }
      @disk.pack(@pt.PeakIndex::open(file.read_exactly(size.to_int())), dest)
    }
    ["verify", src] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      reader.verify()
      println(
        "Verified \{reader.frames} frames, \{reader.rate} Hz, \{reader.channels} channels",
      )
    }
    ["window", src, left, right, w, dest] => {
      let reader = @disk.Reader::open(src)
      defer reader.close()
      let end = if right == "eof" {
        reader.frames
      } else {
        @string.parse_int64(right)
      }
      let cols = reader.query(
        @string.parse_int64(left),
        end,
        @string.parse_int(w),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(cols).stringify(),
        create_mode=CreateNew,
      )
    }
    ["build", src, dest] => {
      let idx = index(src)
      @fs.write_binary(dest, idx.encode(), create_mode=CreateNew)
      println("\{idx.frames} frames, \{idx.rate} Hz, \{idx.channels} channels")
    }
    [format, src, left, right, w, dest] if format == "json" || format == "svg" => {
      let file = @fs.open(src, mode=ReadOnly)
      defer file.close()
      let size = file.size()
      guard size >= 20 && size <= 32000020 else {
        fail("MPT1 index size outside limits")
      }
      let idx = @pt.PeakIndex::open(file.read_exactly(size.to_int()))
      let end = if right == "eof" {
        idx.frames
      } else {
        @string.parse_int(right)
      }
      let cols = idx.query(@string.parse_int(left), end, @string.parse_int(w))
      let text = if format == "svg" {
        svg(cols)
      } else {
        ToJson::to_json(cols).stringify()
      }
      @fs.write_text(dest, text, create_mode=CreateNew)
    }
    _ =>
      fail(
        "usage: peaks audit INDEX | preview INDEX START END|eof WIDTH NEW.svg | recover INDEX NEW.mpt2 | splice INDEX NEW.mpt2 START END ... | quiet INDEX AMPLITUDE MIN_FRAMES NEW.json | time INDEX START_MS END_MS WIDTH NEW.json | stream NEW.mpt2 INPUT.wav... | build INPUT.wav NEW.mpt | json|svg INPUT.mpt START END|eof WIDTH NEW_OUTPUT | pack INPUT.mpt NEW.mpt2 | verify INPUT.mpt2 | window INPUT.mpt2 START END|eof WIDTH NEW.json",
      )
  }
}

///|
async fn main {
  run(@env.args()[1:].to_owned()) catch {
    e => {
      @stdio.stderr.text.write("peaks: \{e}\n")
      @env.exit(1)
    }
  }
}
