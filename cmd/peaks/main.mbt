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
    ["balance", src, first, second, dest] => {
      let pair = @disk.balance(
        src,
        @string.parse_int(first),
        @string.parse_int(second),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(pair).stringify(),
        create_mode=CreateNew,
      )
    }
    ["pauses", src, block, duration, gap, dest] => {
      let e = @disk.energy(src, block=@string.parse_int(block))
      let report = e.pauses(
        @string.parse_int64(duration),
        gap=@string.parse_int64(gap),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(report).stringify(),
        create_mode=CreateNew,
      )
    }
    ["clips", src, amp, duration, dest] => {
      let runs = @disk.clips(
        src,
        @string.parse_double(amp),
        @string.parse_int64(duration),
      )
      @fs.write_text(
        dest,
        ToJson::to_json(runs).stringify(),
        create_mode=CreateNew,
      )
    }
    ["stats", src, block, dest] => {
      let e = @disk.energy(src, block=@string.parse_int(block))
      let stats = e.stats(0L, e.frames)
      @fs.write_text(
        dest,
        ToJson::to_json(stats).stringify(),
        create_mode=CreateNew,
      )
    }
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
    ["resume", checkpoint, count, dest, .. paths] => {
      let n = @disk.resume_wav(
        paths.to_owned(),
        @string.parse_int(count),
        checkpoint,
        dest,
      )
      println("\{n} frames after checkpoint")
    }
    ["quality", src, block, dest] => {
      let report = @disk.quality(src, block=@string.parse_int(block))
      @fs.write_text(
        dest,
        ToJson::to_json(report).stringify(),
        create_mode=CreateNew,
      )
    }
    ["bbc", src, bits, dest] => {
      let w = @pt.Waveform::from_index(
        @disk.load_wav(src),
        @string.parse_int(bits),
      )
      if dest.has_suffix(".dat") {
        @fs.write_binary(dest, w.binary(), create_mode=CreateNew)
      } else if dest.has_suffix(".json") {
        @fs.write_text(dest, w.json(), create_mode=CreateNew)
      } else {
        fail("choose .json or .dat")
      }
    }
    ["convert", src, dest] => {
      let bytes = @fs.file_size(src)
      guard bytes <= 40000000L else {
        fail(
          "\{src}: \{bytes} bytes exceeds the 40000000 byte conversion limit",
        )
      }
      if src.has_suffix(".dat") && dest.has_suffix(".json") {
        let w = @pt.Waveform::parse_binary(@fs.read_binary(src))
        @fs.write_text(dest, w.json(), create_mode=CreateNew)
      } else if src.has_suffix(".json") && dest.has_suffix(".dat") {
        let w = @pt.Waveform::parse_json(@fs.read_text(src))
        @fs.write_binary(dest, w.binary(), create_mode=CreateNew)
      } else {
        fail("convert .dat to .json or .json to .dat")
      }
    }
    ["batch", src, dest, .. bounds] => {
      guard bounds.length() > 0 &&
        bounds.length() <= 8192 &&
        bounds.length() % 2 == 0 else {
        fail("supply 1..4096 START END pairs")
      }
      let r = @disk.Reader::open(src)
      defer r.close()
      let spans : Array[@disk.Span] = []
      for i = 0; i < bounds.length(); i = i + 2 {
        let end = if bounds[i + 1] == "eof" {
          r.frames
        } else {
          @string.parse_int64(bounds[i + 1])
        }
        spans.push({ start: @string.parse_int64(bounds[i]), end, })
      }
      let result = r.batch(spans[:])
      @fs.write_text(
        dest,
        ToJson::to_json(result).stringify(),
        create_mode=CreateNew,
      )
    }
    ["append", base, dest, .. paths] => {
      let n = @disk.append_wav(base, paths.to_owned(), dest)
      println("\{n} frames after append")
    }
    ["track", dest, .. sources] => {
      let frames = @disk.build_tracked(sources.to_owned(), dest)
      println("\{frames} frames indexed with source record")
    }
    ["check-sources", index, .. sources] => {
      @disk.check_sources(sources.to_owned(), index)
      println("Index and ordered sources match")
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
      let idx = @disk.load_wav(src)
      @disk.save(idx, dest)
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
        "usage: peaks bbc INPUT.wav BITS NEW.dat|NEW.json | convert INPUT OUTPUT | quality INPUT.wav BLOCK NEW.json | batch INDEX NEW.json START END ... | append BASE NEW.mpt2 INPUT.wav... | resume CHECKPOINT COUNT NEW.mpt2 INPUT.wav... | balance INPUT.wav FIRST SECOND NEW.json | pauses INPUT.wav BLOCK MIN_FRAMES GAP NEW.json | clips INPUT.wav AMPLITUDE MIN_FRAMES NEW.json | stats INPUT.wav BLOCK NEW.json | track NEW.mpt2 INPUT.wav... | check-sources INDEX INPUT.wav... | audit INDEX | preview INDEX START END|eof WIDTH NEW.svg | recover INDEX NEW.mpt2 | splice INDEX NEW.mpt2 START END ... | quiet INDEX AMPLITUDE MIN_FRAMES NEW.json | time INDEX START_MS END_MS WIDTH NEW.json | stream NEW.mpt2 INPUT.wav... | build INPUT.wav NEW.mpt | json|svg INPUT.mpt START END|eof WIDTH NEW_OUTPUT | pack INPUT.mpt NEW.mpt2 | verify INPUT.mpt2 | window INPUT.mpt2 START END|eof WIDTH NEW.json",
      )
  }
}

///|
async fn main {
  run(@env.args()[1:].to_owned()) catch {
    e => {
      let message = match e {
        @disk.AudioError::_ as audio => audio.message()
        _ => e.to_string()
      }
      @stdio.stderr.text.write("peaks: \{message}\n")
      @env.exit(1)
    }
  }
}
