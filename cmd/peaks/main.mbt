///|
async fn write_json(path : String, value : Json) -> Unit {
  @fs.write_text(path, value.stringify(), create_mode=CreateNew)
}

///|
async fn read_mpt1(path : String) -> @pt.PeakIndex {
  let file = @fs.open(path, mode=ReadOnly)
  defer file.close()
  let size = file.size()
  guard size >= 20L && size <= 32000020L else {
    fail("\{path}: \{size} bytes is outside the MPT1 size limits")
  }
  @pt.PeakIndex::open(file.read_exactly(size.to_int()))
}

///|
/// Commands that start from recordings.
async fn run_audio(name : String, args : Args) -> Unit {
  let output = args.text("output")
  match name {
    "build" => {
      let index = @disk.load_wav(args.text("input"))
      @disk.save(index, output)
      println(
        "\{index.frames} frames, \{index.rate} Hz, \{index.channels} channels",
      )
    }
    "stream" => {
      let frames = @disk.build_wav(args.list("inputs"), output)
      println("\{frames} frames indexed")
    }
    "track" => {
      let frames = @disk.build_tracked(args.list("inputs"), output)
      println("\{frames} frames indexed with source record")
    }
    "append" => {
      let base = args.text("index")
      let frames = @disk.append_wav(base, args.list("inputs"), output)
      println("\{frames} frames after append")
    }
    "resume" => {
      let frames = @disk.resume_wav(
        args.list("inputs"),
        args.int("completed"),
        args.text("checkpoint"),
        output,
      )
      println("\{frames} frames after checkpoint")
    }
    "stats" => {
      let e = @disk.energy(args.text("input"), block=args.int("block"))
      write_json(output, ToJson::to_json(e.stats(0L, e.frames)))
    }
    "pauses" => {
      let minimum = args.int64("frames")
      let gap = args.int64("gap")
      let e = @disk.energy(args.text("input"), block=args.int("block"))
      write_json(output, ToJson::to_json(e.pauses(minimum, gap~)))
    }
    "clips" => {
      let runs = @disk.clips(
        args.text("input"),
        args.double("amplitude"),
        args.int64("frames"),
      )
      write_json(output, ToJson::to_json(runs))
    }
    "balance" => {
      let pair = @disk.balance(
        args.text("input"),
        args.int("first"),
        args.int("second"),
      )
      write_json(output, ToJson::to_json(pair))
    }
    "quality" => {
      let report = @disk.quality(args.text("input"), block=args.int("block"))
      write_json(output, ToJson::to_json(report))
    }
    "bbc" => {
      let bits = args.int("bits")
      guard output.has_suffix(".dat") || output.has_suffix(".json") else {
        fail("output: choose a .json or .dat file")
      }
      let index = @disk.load_wav(args.text("input"))
      let wave = @pt.Waveform::from_index(index, bits)
      if output.has_suffix(".dat") {
        @fs.write_binary(output, wave.binary(), create_mode=CreateNew)
      } else {
        @fs.write_text(output, wave.json(), create_mode=CreateNew)
      }
    }
    _ => fail("unhandled command \{name}")
  }
}

///|
/// Commands that read an open MPT2 index.
async fn run_index(name : String, args : Args) -> Unit {
  let reader = @disk.Reader::open(args.text("index"))
  defer reader.close()
  match name {
    "verify" => {
      reader.verify()
      println(
        "Verified \{reader.frames} frames, \{reader.rate} Hz, \{reader.channels} channels",
      )
    }
    "audit" => {
      reader.audit()
      println("Checked every level for \{reader.frames} frames")
    }
    "window" => {
      let end = args.end(reader.frames)
      let cols = reader.query(args.int64("start"), end, args.int("width"))
      write_json(args.text("output"), ToJson::to_json(cols))
    }
    "time" => {
      let cols = reader.query_ms(
        args.int64("start"),
        args.int64("end"),
        args.int("width"),
      )
      write_json(args.text("output"), ToJson::to_json(cols))
    }
    "preview" => {
      let end = args.end(reader.frames)
      let image = reader.preview(args.int64("start"), end, args.int("width"))
      @fs.write_text(args.text("output"), image, create_mode=CreateNew)
    }
    "quiet" => {
      let spans = reader.quiet(args.double("amplitude"), args.int64("frames"))
      write_json(args.text("output"), ToJson::to_json(spans))
    }
    "batch" => {
      let windows = reader.batch(args.spans(reader.frames)[:])
      write_json(args.text("output"), ToJson::to_json(windows))
    }
    "splice" => {
      let cuts = args.spans(reader.frames)
      let frames = reader.splice(cuts[:], args.text("output"))
      println("\{frames} frames assembled")
    }
    _ => fail("unhandled command \{name}")
  }
}

///|
/// Size is checked first so that oversized input is never loaded.
async fn convert(src : String, dest : String) -> Unit {
  let bytes = @fs.file_size(src)
  guard bytes <= 40000000L else {
    fail("\{src}: \{bytes} bytes exceeds the 40000000 byte conversion limit")
  }
  if src.has_suffix(".dat") && dest.has_suffix(".json") {
    let wave = @pt.Waveform::parse_binary(@fs.read_binary(src))
    @fs.write_text(dest, wave.json(), create_mode=CreateNew)
  } else if src.has_suffix(".json") && dest.has_suffix(".dat") {
    let wave = @pt.Waveform::parse_json(@fs.read_text(src))
    @fs.write_binary(dest, wave.binary(), create_mode=CreateNew)
  } else {
    fail("convert .dat to .json or .json to .dat")
  }
}

///|
async fn run(name : String, args : Args) -> Unit {
  match name {
    "json" | "svg" => {
      let index = read_mpt1(args.text("index"))
      let end = args.end(index.frames.to_int64())
      let start = args.int64("start")
      guard start >= 0L && start < end && end <= index.frames.to_int64() else {
        fail("expected 0 <= start < end <= \{index.frames} frames")
      }
      let cols = index.query(start.to_int(), end.to_int(), args.int("width"))
      if name == "svg" {
        @fs.write_text(args.text("output"), svg(cols), create_mode=CreateNew)
      } else {
        write_json(args.text("output"), ToJson::to_json(cols))
      }
    }
    "pack" => @disk.pack(read_mpt1(args.text("index")), args.text("output"))
    "recover" => {
      let frames = @disk.recover(args.text("index"), args.text("output"))
      println("Rebuilt zoom levels for \{frames} frames")
    }
    "check-sources" => {
      @disk.check_sources(args.list("inputs"), args.text("index"))
      println("Index and ordered sources match")
    }
    "convert" => convert(args.text("input"), args.text("output"))
    "verify"
    | "audit"
    | "window"
    | "time"
    | "preview"
    | "quiet"
    | "batch"
    | "splice" => run_index(name, args)
    _ => run_audio(name, args)
  }
}

///|
/// Exit status 0 on success, 1 for failed work and 2 for a bad command line.
async fn main {
  let argv = @env.args()[1:].to_owned()
  match @argparse.parse_outcome(command_line(), argv~) {
    Help(text) | Version(text) => println(text)
    Failed(e) => {
      @stdio.stderr.text.write("\{e}\n")
      @env.exit(2)
    }
    Parsed(matches) => {
      guard matches.subcommand is Some((name, sub)) else { @env.exit(2) }
      run(name, { values: sub.values, }) catch {
        e => {
          @stdio.stderr.text.write("peaks \{name}: \{@disk.describe(e)}\n")
          @env.exit(1)
        }
      }
    }
  }
}
