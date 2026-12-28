///|
const VERSION = "0.2.0"

///|
fn one(name : String, about : String) -> @argparse.PositionArg {
  PositionArg(name, about~, num_args=@argparse.ValueRange::single())
}

///|
fn many(
  name : String,
  about : String,
  least~ : Int32 = 1,
) -> @argparse.PositionArg {
  PositionArg(name, about~, num_args=@argparse.ValueRange(lower=least))
}

///|
/// Every command writes to new paths only. Positions follow the README.
fn command_line() -> @argparse.Command {
  let wav = one("input", "RIFF or RF64 recording")
  let wavs = many("inputs", "recordings in timeline order")
  let index = one("index", "MPT2 index")
  let paged = one("output", "new MPT2 index")
  let json = one("output", "new JSON file")
  let start = one("start", "first frame, a multiple of 64")
  let end = one("end", "exclusive end frame, a multiple of 64 or eof")
  let width = one("width", "number of columns")
  let ranges = many(
    "ranges",
    "START END pairs in frames, eof for the end",
    least=2,
  )
  let block = one("block", "frames per energy block")
  fn cmd(
    name : String,
    about : String,
    positionals : Array[@argparse.PositionArg],
  ) -> @argparse.Command {
    Command(name, about~, positionals~, disable_version_flag=true)
  }

  Command(
    "peaks",
    about="Build, query and check multiresolution audio waveform indexes.",
    version=VERSION,
    subcommand_required=true,
    arg_required_else_help=true,
    subcommands=[
      cmd("build", "index one recording as MPT1", [
        wav,
        one("output", "new MPT1 index"),
      ]),
      cmd("json", "write MPT1 columns as JSON", [
        one("index", "MPT1 index"),
        start,
        end,
        width,
        json,
      ]),
      cmd("svg", "draw MPT1 columns", [
        one("index", "MPT1 index"),
        start,
        end,
        width,
        one("output", "new SVG file"),
      ]),
      cmd("stream", "index recordings as paged MPT2", [paged, wavs]),
      cmd("pack", "convert MPT1 to MPT2", [one("index", "MPT1 index"), paged]),
      cmd("window", "write MPT2 columns as JSON", [
        index, start, end, width, json,
      ]),
      cmd("preview", "draw MPT2 columns with channel labels", [
        index,
        start,
        end,
        width,
        one("output", "new SVG file"),
      ]),
      cmd("time", "write MPT2 columns of a millisecond interval", [
        index,
        one("start", "first millisecond"),
        one("end", "exclusive end millisecond"),
        width,
        json,
      ]),
      cmd("batch", "summarize many MPT2 ranges in one pass", [
        index, json, ranges,
      ]),
      cmd("quiet", "list MPT2 spans below a peak amplitude", [
        index,
        one("amplitude", "linear threshold"),
        one("frames", "minimum duration in frames"),
        json,
      ]),
      cmd("append", "extend an MPT2 index with new recordings", [
        index, paged, wavs,
      ]),
      cmd("resume", "index a session through a reusable checkpoint", [
        one("checkpoint", "MPT2 index of the finished recordings"),
        one("completed", "number of recordings in the checkpoint"),
        paged,
        wavs,
      ]),
      cmd("splice", "assemble an MPT2 index from ranges of another", [
        index, paged, ranges,
      ]),
      cmd("recover", "rebuild damaged MPT2 zoom levels", [index, paged]),
      cmd("verify", "check all MPT2 page checksums", [index]),
      cmd("audit", "check MPT2 checksums and zoom levels", [index]),
      cmd("track", "index recordings with a source record", [paged, wavs]),
      cmd("check-sources", "compare an index with its source record", [
        index, wavs,
      ]),
      cmd("stats", "measure DC, peak, RMS and crest per channel", [
        wav, block, json,
      ]),
      cmd("clips", "list sustained peaks per channel", [
        wav,
        one("amplitude", "linear threshold"),
        one("frames", "minimum duration in frames"),
        json,
      ]),
      cmd("pauses", "estimate pauses from an adaptive noise floor", [
        wav,
        block,
        one("frames", "minimum duration in frames"),
        one("gap", "longest interruption to bridge in frames"),
        json,
      ]),
      cmd("balance", "compare the level and phase of two channels", [
        wav,
        one("first", "channel number from 1"),
        one("second", "channel number from 1"),
        json,
      ]),
      cmd("quality", "combine stats, balance, clips and pauses", [
        wav, block, json,
      ]),
      cmd("bbc", "export BBC audiowaveform data", [
        wav,
        one("bits", "8 or 16"),
        one("output", "new .dat or .json file"),
      ]),
      cmd("convert", "convert BBC .dat to .json or back", [
        one("input", ".dat or .json file"),
        one("output", "new .json or .dat file"),
      ]),
    ],
  )
}

///|
/// Values of one parsed command. Errors name the argument as in the help.
priv struct Args {
  values : Map[String, Array[String]]
}

///|
fn Args::list(self : Args, name : String) -> Array[String] raise {
  guard self.values.get(name) is Some(items) else { fail("missing \{name}") }
  items
}

///|
fn Args::text(self : Args, name : String) -> String raise {
  guard self.list(name) is [item, ..] else { fail("missing \{name}") }
  item
}

///|
fn integer(name : String, text : String) -> Int64 raise {
  @string.parse_int64(text) catch {
    _ => fail("\{name}: expected an integer, got \"\{text}\"")
  }
}

///|
fn Args::int64(self : Args, name : String) -> Int64 raise {
  integer(name, self.text(name))
}

///|
fn Args::int(self : Args, name : String) -> Int32 raise {
  let n = self.int64(name)
  guard n >= -2147483648L && n <= 2147483647L else {
    fail("\{name}: \{n} is out of range")
  }
  n.to_int()
}

///|
fn Args::double(self : Args, name : String) -> Double raise {
  let text = self.text(name)
  @string.parse_double(text) catch {
    _ => fail("\{name}: expected a number, got \"\{text}\"")
  }
}

///|
fn frame_end(name : String, text : String, frames : Int64) -> Int64 raise {
  if text == "eof" {
    frames
  } else {
    @string.parse_int64(text) catch {
      _ => fail("\{name}: expected a frame number or eof, got \"\{text}\"")
    }
  }
}

///|
fn Args::end(self : Args, frames : Int64) -> Int64 raise {
  frame_end("end", self.text("end"), frames)
}

///|
fn Args::spans(self : Args, frames : Int64) -> Array[@disk.Span] raise {
  let items = self.list("ranges")
  guard items.length() % 2 == 0 else {
    fail("ranges: supply START END pairs, got \{items.length()} values")
  }
  Array::makei(items.length() / 2, i => {
    let name = "range \{i+1}"
    {
      start: integer(name, items[2 * i]),
      end: frame_end(name, items[2 * i + 1], frames),
    }
  })
}
