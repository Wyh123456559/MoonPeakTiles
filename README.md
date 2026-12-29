# MoonPeakTiles

[![Waveform checks](https://github.com/Wyh123456559/MoonPeakTiles/actions/workflows/check.yml/badge.svg)](https://github.com/Wyh123456559/MoonPeakTiles/actions/workflows/check.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-peaktiles-076560)](https://mooncakes.io/docs/Wyh123456559/peaktiles)

A [MoonBit](https://www.moonbitlang.com) library and command line that index a
recording once and then answer waveform queries at any zoom level without
decoding the audio again. An editor can zoom into a cut, a podcast player can
draw an overview, and an annotation tool can jump to quiet passages, all from
the same small file.

**[Try it in the browser](https://wyh123456559.github.io/MoonPeakTiles/)** with
the sample or your own WAV file, which is not uploaded.

[![Waveform inspector with a measured selection](https://raw.githubusercontent.com/Wyh123456559/MoonPeakTiles/main/docs/inspector.jpg)](https://wyh123456559.github.io/MoonPeakTiles/)

| Area | What it does |
|---|---|
| Input | RIFF and RF64 WAV, 1–8 channels, PCM 8/16/24/32-bit and 32-bit float, files beyond 4 GiB and files written to a pipe |
| Index | Exact signed minimum and maximum per channel in a pyramid of 64-frame bins, read page by page with checksums |
| Queries | Frame or millisecond windows, batches of ranges, quiet spans, JSON and SVG output |
| Editing | Append recordings, resume a session, preview a cut list, rebuild damaged zoom levels |
| Measurement | DC offset, RMS, crest factor, sustained peaks, pauses, channel balance and phase |
| Exchange | Reads and writes [BBC audiowaveform](https://github.com/bbc/audiowaveform) `.dat` and `.json` files |

## Install

MoonBit 1.0.0-rc3 or later is required. Add the library to your module:

```sh
moon update
moon add Wyh123456559/peaktiles
```

Or clone the repository to use the command line and the examples:

```sh
git clone https://github.com/Wyh123456559/MoonPeakTiles.git
cd MoonPeakTiles
moon update
moon run cmd/peaks --target wasm -- --help
```

The command line runs on Wasm and native. Native builds need a C compiler,
which is MSVC on Windows.

## Try it

The bundled recording is 16 seconds of stereo piano. Create an offline HTML
report and open `review.html` in a browser:

```sh
moon run examples/review --target wasm -- examples/piano.wav review.html
```

```text
Reviewed 705600 frames in 2 channels
```

Build an index, read two columns as JSON and draw an overview:

```sh
moon run cmd/peaks --target wasm -- stream piano.mpt2 examples/piano.wav
moon run cmd/peaks --target wasm -- window piano.mpt2 64 256 2 detail.json
moon run cmd/peaks --target wasm -- preview piano.mpt2 0 eof 960 overview.svg
```

The first command prints `705600 frames indexed`. `detail.json` covers frames
[64,128) and [128,256). Its first left channel runs from -0.01348876953125 to
0.014068603515625. Commands never overwrite files, so choose new output paths
when you run them again.

## Use the library

`moon.pkg`:

```text
import {
  "Wyh123456559/peaktiles/disk",
  "moonbitlang/core/env",
}

pkgtype(kind: "executable")

supported_targets = "+wasm+native"
```

`main.mbt`, also available as [examples/quickstart](examples/quickstart/main.mbt):

```moonbit
///|
async fn main {
  guard @env.args()[1:] is [wav, path] else {
    abort("usage: quickstart INPUT.wav NEW.mpt2")
  }
  // Decode the recording once. An existing index is never overwritten.
  let frames = @disk.build_wav([wav], path)
  println("indexed \{frames} frames")

  // Any later query reads a few pages of the index instead of the audio.
  let reader = @disk.Reader::cached(path, 32)
  defer reader.close()
  for column in reader.query(64L, 256L, 2) {
    let left = column.peaks[0]
    println("[\{column.start}, \{column.end}) left \{left.low} .. \{left.high}")
  }
}
```

```sh
moon run examples/quickstart --target wasm -- examples/piano.wav quickstart.mpt2
```

```text
indexed 705600 frames
[64, 128) left -0.01348876953125 .. 0.014068603515625
[128, 256) left -0.106292724609375 .. 0.090728759765625
```

| Package | Targets | Contents |
|---|---|---|
| `Wyh123456559/peaktiles` | Wasm, Wasm-GC, JS, native | WAV decoding from bytes, in-memory indexes, measurements and BBC data |
| `Wyh123456559/peaktiles/disk` | Wasm, native | Paged indexes on disk, joined recordings, everything that touches files |

The [library guide](guide.mbt.md) and the [disk guide](disk/README.mbt.md)
contain examples that run as part of the test suite. The
[review report](examples/review/main.mbt) and the
[waveform inspector](examples/viewer/main.mbt) are complete applications.

## Commands

Run `peaks help COMMAND` for the arguments. Details are in
[docs/commands.md](docs/commands.md).

| Task | Commands |
|---|---|
| Index recordings | `stream`, `append`, `resume`, `track`, `check-sources` |
| Read an index | `window`, `time`, `batch`, `preview`, `quiet` |
| Maintain an index | `verify`, `audit`, `recover`, `splice` |
| Measure audio | `stats`, `clips`, `pauses`, `balance`, `quality` |
| Exchange data | `bbc`, `convert` |
| Small in-memory index | `build`, `json`, `svg`, `pack` |

Exit status is 0 on success, 1 when a command fails and 2 for an invalid
command line. Messages name the file, segment, byte or argument at fault.

## Limits

- Compressed WAV, 64-bit float, BW64 and Wave64 are not supported. NaN and
  infinite samples are rejected with their position.
- Query bounds are multiples of 64 frames, except at the end of the recording.
- An index stores extrema only. Keep the recording for playback and samples.
- `quiet`, `pauses` and `clips` measure levels. They do not recognize speech
  or prove that a recording was clipped.

[docs/formats.md](docs/formats.md) specifies the accepted input and every file
format, with sizes and capacity limits.

## Development

```sh
moon fmt --check
moon check --target wasm,wasm-gc,js,native --deny-warn
moon build --target wasm,wasm-gc,js,native --deny-warn
moon test --target wasm,wasm-gc,js,native --deny-warn
moon run --deny-warn checks/cli.mbtx -- wasm
```

Without a C compiler, leave out `native`. The last command runs every `peaks`
command on the sample recording and checks the results. CI repeats all of this
on Linux and Windows with MoonBit 1.0.0-rc3 and requires identical files from
native and Wasm. The same steps run on macOS for pull requests and on demand. [docs/verification.md](docs/verification.md) describes
the comparisons with FFmpeg and BBC waveform-data, the single file beyond
4 GiB, older index files and the benchmark.

## License and sources

The code is [MIT licensed](LICENSE). See the [changelog](CHANGELOG.md) for
released versions.

- [moonbitlang/x 0.5.7](https://github.com/moonbitlang/x) (Apache-2.0) supplies
  streaming SHA-256 and is the only dependency.
- [Emotional piano.wav](https://commons.wikimedia.org/wiki/File:Emotional_piano.wav)
  by triangelx, [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/),
  is included unchanged as `examples/piano.wav`. SHA-256
  `9661f81d37c59f230b324b830ab68c0482336af3ec117c92e73108ffb4095f15`.
- RF64 support follows [EBU Tech 3306](https://tech.ebu.ch/docs/tech/tech3306v1_1.pdf)
  and BBC support follows the
  [audiowaveform format description](https://github.com/bbc/audiowaveform/blob/master/doc/DataFormat.md).
  No code or samples from either project are bundled.
