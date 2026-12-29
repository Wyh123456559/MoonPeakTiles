# Changelog

## 0.2.1

### Fixed

- Integer PCM of any depth up to 32 bits is read with a plain header too, such as
  12 or 20 bits. Before, such samples needed an extensible header.
- `pauses` and `quality` stop with an error after 65536 pauses, like the other
  event lists. `EnergyIndex::pauses` takes another `limit`.
- Checkouts keep LF line endings on Windows, where formatting the sources could
  make the command line check fail.

## 0.2.0

Requires MoonBit 1.0.0-rc3.

### Added

- RIFF files with extensible headers, which FFmpeg and many recorders write for
  24 and 32-bit samples and for more than two channels. Version 0.1.0 rejected
  these files and accepted the same samples only as RF64.
- Integer samples with fewer valid bits than their container, such as 24 in 32.
- RF64 files from FFmpeg whose data length includes the final pad byte.
- RIFF and RF64 files that FFmpeg writes to a pipe, where the sizes stay open.
- `PeakIndex::from_wav` indexes a WAV file held in memory and `WavReader` decodes
  one from byte ranges, so Wasm-GC and JS programs can read recordings too.
- `load_wav`, `build` and `bbc` accept RF64.
- BBC version 1 files, the default output of audiowaveform.
- `peaks --help`, help for every command, `--version` and spelling suggestions.
- `@disk.describe` returns the text of any error without source locations, and
  `AudioError` implements `Show`.
- The waveform inspector opens WAV files, plays them, measures selections, lists
  pauses and full-scale runs and exports BBC data and SVG. It is published at
  <https://wyh123456559.github.io/MoonPeakTiles/>.
- A quickstart example and guides whose code runs as tests.

### Changed

- Mono BBC `.dat` output uses the version 1 header, as audiowaveform does.
  Multichannel output is unchanged.
- An invalid command line exits with status 2. Other failures still exit with 1.
- Format errors include the byte offset of the offending chunk.
- RIFF and RF64 share one decoder. MoonWavKit is no longer a dependency.

### Fixed

- Errors in resumed recordings count segments from the start of the full list.

Existing MPT1, MPT2 and source records remain valid. Indexes built from input
that 0.1.0 accepted are byte for byte the same.

## 0.1.0

First release on mooncakes.io: MPT1 and MPT2 indexes, RF64 input, append,
resume, splice and recovery, source records, energy and level measurements,
BBC version 2 exchange, the review report and the waveform inspector.
