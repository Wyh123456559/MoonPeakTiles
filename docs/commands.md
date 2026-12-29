# Commands

The examples use the checkout as working directory and the Wasm build. Define a
shortcut first, or replace `peaks` by the full command:

```sh
peaks() { moon run cmd/peaks --target wasm -- "$@"; }
```

Commands create new files only. Frame positions are half-open ranges from zero.
Both ends are multiples of 64, and `eof` stands for the end of the recording.
Channels and segments are numbered from one. JSON written from MPT2 indexes
holds 64-bit frame numbers as decimal strings.

## Index recordings

```sh
peaks stream session.mpt2 examples/piano.wav examples/piano.wav
peaks window session.mpt2 705536 705664 2 join.json
```

`stream` joins recordings of the same rate and channel count without padding.
The result covers 1,411,200 frames, and the two columns of `join.json` straddle
the join. Memory use does not grow with the duration. Budget about half a byte
per frame and channel on disk. In MoonBit call `@disk.build_wav`.

`append BASE NEW INPUT...` (`@disk.append_wav`) copies the complete pages of a
trusted index, continues the partial bin and decodes only the new recordings.

`resume CHECKPOINT COUNT NEW INPUT...` (`@disk.resume_wav`) stores an index of
the first COUNT recordings together with a source record. When the same command
runs again after an interruption, it verifies those recordings by content and
decodes only the rest. Pass the complete list in order each time and a fresh
NEW path. There is no restart within a single file.

`track NEW INPUT...` (`@disk.build_tracked`) writes `NEW.sources` next to the
index. `check-sources INDEX INPUT...` (`@disk.check_sources`) then fails if the
content or order of the recordings changed. Renaming a recording is fine. The
record detects stale caches and does not authenticate their origin.

Writers work on `NEW.partial`, synchronize it, reopen and check it, and rename
it without replacing an existing file. Handled errors remove the partial file.
After a crash, inspect leftovers and use a fresh path. Keep recordings unchanged
while a command reads them.

## Read an index

```sh
peaks window session.mpt2 0 eof 960 overview.json
peaks time session.mpt2 1250 3000 256 view.json
peaks batch session.mpt2 regions.json 64 128 0 eof 64 128
peaks preview session.mpt2 0 eof 960 session.svg
peaks quiet session.mpt2 0.01 22050 quiet.json
```

- `window` divides the range evenly. The width is at most 65536 and at most the
  number of bins in the range. Column i ends at floor((i + 1) × bins / width).
- `time` takes milliseconds and widens the interval to whole bins. The output
  states the frames it covers.
- `batch` returns one column per range in request order, up to 4096 ranges. It
  reads each required page once, also for overlapping ranges.
- `preview` draws up to 8192 columns with one lane per channel and a shared
  scale of at least ±1.
- `quiet` lists spans whose samples stay within the linear amplitude on every
  channel for at least the given number of frames. One loud sample excludes its
  64-frame bin.

`Reader::cached(path, pages)` keeps up to 256 recently used pages between
queries. `Reader::open` keeps none. Do not change a file while it is open.

## Maintain an index

```sh
peaks verify session.mpt2
peaks audit session.mpt2
peaks recover session.mpt2 restored.mpt2
peaks splice session.mpt2 edit.mpt2 705600 eof 0 705600
```

- `verify` checks every page checksum. `audit` also recomputes each zoom level
  from the one below, which finds stale data under valid checksums.
- `recover` rebuilds all zoom levels from intact leaves. It accepts damaged or
  truncated upper levels. Damaged leaves require the original recording.
- `splice` assembles an index from ranges in the given order, for example to
  preview a cut list. Only the last range may end on a partial bin.

## Measure audio

```sh
peaks stats examples/piano.wav 1024 levels.json
peaks clips examples/piano.wav 0.999 3 clips.json
peaks pauses examples/piano.wav 441 22050 882 pauses.json
peaks balance examples/piano.wav 1 2 pair.json
peaks quality examples/piano.wav 441 quality.json
```

- `stats` reports mean (DC offset), absolute sample peak, RMS, crest factor and
  dBFS relative to 1.0. Silence has null dBFS and crest factor.
- `clips` lists runs of at least the given number of frames at or above the
  threshold. The bundled recording has none at 0.999.
- `pauses` takes the block size, the minimum duration and the longest
  interruption to bridge, all in frames. Above, blocks last 10 ms. It estimates
  the noise floor as the lower tenth percentile of block RMS, enters a pause at
  up to twice that level and leaves it at four times. The report includes these
  thresholds. A constant loud signal is not a pause because the entry level is
  capped at 0.02.
- `balance` reports the level difference and the correlation of two channels
  without delay correction. A correlation of -0.9 or lower sets
  `inversion_risk`. Values that are undefined for silence are null.
- `quality` decodes once and combines all four: every channel pair, runs of
  three frames at 0.999, and pauses of half a second with gaps up to 20 ms.

Energy blocks hold 1–1048576 frames, with up to 1,000,000 channel blocks per
recording. Event lists stop with an error after 65536 entries. The library calls
accept other limits.

## Exchange BBC waveform data

```sh
peaks bbc examples/piano.wav 16 piano.dat
peaks convert piano.dat piano.json
peaks convert piano.json copy.dat
```

`bbc` writes 8 or 16-bit data with 64 frames per pixel, rounding to nearest.
`convert` handles files from other tools with any number of frames per pixel, up
to 40,000,000 bytes. `copy.dat` equals `piano.dat`.

The [waveform inspector](https://wyh123456559.github.io/MoonPeakTiles/) opens
`piano.json`, `piano.dat` and WAV files in the browser. To run it from the
checkout, build it with `moon build examples/viewer --target js --release` and
open [examples/viewer/index.html](../examples/viewer/index.html).

## Small in-memory indexes

```sh
peaks build examples/piano.wav piano.mpt
peaks json piano.mpt 64 256 2 detail.json
peaks svg piano.mpt 0 eof 960 overview.svg
peaks pack piano.mpt piano.mpt2
```

These commands use the MPT1 format, which is loaded completely and limited to
about 24 minutes of 44.1 kHz stereo. `pack` converts it to MPT2.

## Errors

Messages go to standard error. They name the segment and file and, where one
exists, the byte offset of the problem:

```text
peaks stream: segment 2 (take.wav), byte 20: format 6 with 8 bits is unsupported, expected PCM 8/16/24/32 or 32-bit float
```

In MoonBit, match `@disk.NonFinite` for the position of a NaN or infinite sample
and `@disk.InvalidInput` for other problems with a recording. Pass any error to
`@disk.describe` for display.
