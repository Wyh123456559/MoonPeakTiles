# MoonPeakTiles

Build an audio timeline once and query signed per-channel extrema at several zoom levels.
An editor can zoom into a cut, a podcast player can request an overview, and an
annotation tool can inspect the two channels separately without decoding the WAV again.

## Try it from the checkout

Use MoonBit 1.0.0-rc2+ca74ebe6d for formatting and interface generation.
CI also checks 1.0.0-rc3+59b6157b9, whose interface generator uses a
different comment header. PeakBuilder, EnergyBuilder, ClipDetector and
PairMeter are opaque types. Use their new, push and finish methods. Run `moon update` for the registry on first use.
Use fresh output paths on every run. The CLI refuses to overwrite files.

Generate an offline waveform report from a supported WAV or RF64 recording:

```sh
moon run examples/review --target wasm -- examples/piano.wav review.html
```

Open `review.html` in a browser. Each channel links to the first section
containing its largest absolute peak. Expand any of up to 16 sections to
inspect local detail. The report embeds SVG waveforms and contains no audio.

For separate index, SVG and JSON files:

```sh
moon run cmd/peaks --target wasm -- build examples/piano.wav piano.mpt
moon run cmd/peaks --target wasm -- svg piano.mpt 0 eof 960 overview.svg
moon run cmd/peaks --target wasm -- json piano.mpt 64 256 2 detail.json
```

Expect 705600 stereo frames at 44100 Hz. Open the SVG in a browser.
The JSON spans [64,128) and [128,256), with left and right extrema for each.
For example the first left channel runs from -0.01348876953125 to
0.014068603515625. Replace the sample with a RIFF/WAVE supported by
[MoonWavKit's sequential decoder](https://github.com/Ridge-Lab/MoonWavKit/blob/main/docs/API.md).
The CLI uses Wasm or native. Native Windows requires MSVC.

## Library

Import `Wyh123456559/peaktiles` as `@pt` in a local workspace. See
[public signatures](pkg.generated.mbti). The computation package targets Wasm,
Wasm-GC, JS and native. No registry release of this module is required for the demo.

```mbt
fn preview(samples : Array[Double]) -> Array[@pt.Column] raise {
  let builder = @pt.PeakBuilder::new(44100, 2)
  builder.push(samples[:])
  let saved = builder.finish().encode()
  let index = @pt.PeakIndex::open(saved)
  index.query(0, index.frames, 1)
}
```

Push finite interleaved doubles in complete frames. Failed pushes leave the
builder unchanged. Finish snapshots a nonempty track and permits further pushes.
Each leaf holds up to 64 frames. Successive levels combine adjacent pairs and
carry a final odd bin. Query decomposes each column into aligned tree nodes.
Bounds are half-open frame offsets, aligned to 64 except for the exclusive
end of the recording. Width is 1 through the smaller of 65536 and the number
of available bins. Column boundaries use floor(i × bins / width). Use the
returned offsets when annotating. SVG requires normalized audio in [-1,1].

## BBC waveform interchange

```sh
moon run cmd/peaks --target wasm -- bbc examples/piano.wav 16 piano.dat
moon run cmd/peaks --target wasm -- convert piano.dat piano.json
moon run cmd/peaks --target wasm -- convert piano.json copy.dat
```

Implements [BBC audiowaveform v2](https://github.com/bbc/audiowaveform/blob/master/doc/DataFormat.md)
from the format description. No upstream code or samples are bundled.
Use `Waveform::parse_binary` or `parse_json`, then `pixel`, `binary` or `json`.
Supports signed 8/16-bit pairs, 1–8 channels, positive signed 32-bit
dimensions and up to two million channel pixels. CLI conversion caps input
at 40,000,000 bytes including JSON whitespace. To exercise the limit, run
`moon build cmd/peaks --target wasm` followed by
`moon run --deny-warn checks/convert.mbtx`. The check reads back the signed
pair at 39,999,999 and 40,000,000 bytes and requires rejection without a
file at 40,000,001. Unknown fields and duplicate keys are rejected.
RIFF export uses MPT1 limits and 64 frames per pixel. Quantization rounds
to nearest (ties away from zero), saturating positive full scale. Peaks
outside ±1 are rejected. The format omits the exact final frame count.
JSON diagnostics name missing, unknown and invalid fields. Invalid extrema
include the zero-based data index and, for binary pairs, the byte offset.
Header and sample numbers must be exact integers in decimal notation.
Equivalent values such as 1, 1.00 and 10e-1 are accepted. Values such as
1.0000000000000001 and 1e-400 fail before writing, even when a floating-point
conversion would round them to integers. Pass the original JSON text to
Waveform::parse_json to retain this distinction.

To check a downstream reader, use Node.js 22 and a fresh dependency
directory outside the checkout. [BBC waveform-data 4.5.2](https://www.npmjs.com/package/waveform-data/v/4.5.2)
(LGPL-3.0) is a test-only dependency installed separately.

```sh
npm install --prefix ../bbc --ignore-scripts --no-save waveform-data@4.5.2
moon build cmd/peaks --target wasm --deny-warn
moon run --deny-warn checks/interop.mbtx -- ../bbc/node_modules/waveform-data
```

The check compares all 11,025 stereo pixels of the bundled recording in
both JSON and binary, at 8 and 16 bits. The external reader re-exports both
formats. The original binary must match both the external binary and the
result of converting the external JSON back to binary.

## Inspect a local waveform

After the conversion above, run `moon build examples/viewer --target js`
and open [the inspector](examples/viewer/index.html) from the checkout.
Choose `piano.json`. The two channels appear in separate lanes. Zoom with
the wheel, drag to select, switch to pan mode or isolate a channel.
Next hot peak selects a full-scale pixel on a visible channel. This is
a quantized peak marker, independent of the sustained clipping detector.
MoonBit validates and aggregates pixels for the current viewport. Browser
JavaScript handles local files, controls and SVG display. No server or
audio playback is required. Input is limited to 40 MB.

## Energy from PCM

Use `let e = @disk.energy(path, block=1024)` for one WAV or RF64 file.
Call `e.rms(0L, e.frames)` or select a half-open frame range aligned to
the block size. The last block can end at EOF. RMS uses the actual frame
count, including a partial tail. This in-memory index stores a hierarchy
of sums of squares. MPT1 and MPT2 remain peak-only formats.

For interleaved samples use `@pt.EnergyBuilder::new(rate, channels, block=1024)`,
then `push` and `finish`. Supply finite samples in float32 amplitude range
(zero or magnitudes from 1e-45 to float32 max), 1–8 channels, 1–1048576
frames per block and at most 1,000,000 channel bins. Increase the block
size for long recordings.

### Channel statistics

Run `moon run cmd/peaks --target wasm -- stats examples/piano.wav 1024 levels.json`.
The array follows channel order. `e.stats(start, end)` returns the signed
mean (DC offset), absolute sample peak, linear RMS, peak/RMS crest factor,
and dBFS relative to amplitude 1. Silence has null dBFS and crest factor.
Floating-point levels above full scale retain positive dBFS.

### Suspected clipping

Run `moon run cmd/peaks --target wasm -- clips examples/piano.wav 0.999 3 clips.json`.
The sample returns an empty list at this threshold. `@disk.clips(path, threshold, minimum)`
reports consecutive frames at or above the absolute linear threshold per
channel. Choose a level appropriate for the source encoding. These events
are candidates for inspection. They cannot establish the cause of saturation.
Channel numbers start at 1 and frame ranges are zero-based and half-open.
Events are returned in completion order, with a default limit of 65536.
Use `ClipDetector` to feed live PCM and snapshot runs including the open tail.

### Estimate pauses

Run `moon run cmd/peaks --target wasm -- pauses examples/piano.wav 441 22050 882 adaptive.json`.
Here blocks are 10 ms. Bridge gaps up to 20 ms and keep spans of at least
500 ms including those gaps. `e.pauses(minimum, gap=0L, ceiling=0.02)`
takes durations in frames. It measures the loudest channel RMS per block,
uses the lower tenth percentile as a recording-wide noise estimate and
enters quiet at or below twice that estimate (floor 0.00001, then capped by
the ceiling). It leaves at twice the entry level or higher. Inspect the
reported thresholds before treating the intervals as editing suggestions.
This is a level detector and cannot identify speech.

### Review a recording

`moon run cmd/peaks --target wasm -- quality examples/piano.wav 441 quality.json`
decodes a WAV or RF64 once. `@disk.quality(path, block=441)` reports
stats per channel, every distinct channel pair, suspected clipping
(absolute amplitude ≥0.999 for at least three frames) and adaptive pauses
of at least half a second after bridging gaps up to 20 ms. Energy and
event limits above apply. For the sample expect two channels, one pair
and no clips. These findings guide human review.

### Compare a channel pair

Run `moon run cmd/peaks --target wasm -- balance examples/piano.wav 1 2 pair.json`.
Use `@disk.balance(path, first, second)` or stream PCM through `PairMeter`.
Channel numbers start at one. The result includes two linear RMS values,
their difference in dB (first minus second) and zero-lag Pearson correlation.
The difference is null for zero energy on either side. A constant channel
makes correlation undefined (null). Exactly one silent side is identified
by channel number. A correlation at or below -0.9 flags possible inversion
for listening review. The meter applies no delay correction.

## Long recordings

Use `stream` to build MPT2 directly. Supply one WAV or an ordered sequence
of recording segments. Here the second take repeats the sample for a demo.

```sh
moon run cmd/peaks --target wasm -- stream session.mpt2 examples/piano.wav examples/piano.wav
moon run cmd/peaks --target wasm -- verify session.mpt2
moon run cmd/peaks --target wasm -- window session.mpt2 705536 705664 2 join.json
```

The output covers 1,411,200 frames. The two columns straddle the join.
In async MoonBit use `@disk.build_wav(paths, destination)` to get the Int64
frame count. This path bypasses the MPT1 cap. It consumes up to 64 KiB of
input per decoder feed and writes complete leaf pages. It folds the stored
pages into parent levels with bounded buffers and writes the header last.
Budget about half a byte per frame per channel plus checksums on disk.
Keep source and destination paths stable and wait for success before reading.
Index writers use a new sibling file with the suffix `.partial`. After syncing
and closing it, they reopen the result and check the MPT1 round trip or
audit the MPT2 hierarchy before a non-replacing rename. This adds read I/O.
The MPT1 library entry point is `@disk.save(index, dest)`.
Handled errors clean up owned temporary files. A process crash can leave
a partial file or a completed `.sources` record without an index. The two files
are published separately, with the index last. Use a fresh path for retry
or inspect leftover files after stopping all writers. Never reuse an
unverified pair.

Use nonempty regular RIFF/WAVE or RF64 files with identical sample rate and channel
count in matching channel order. No silence, resampling or padding is added
between segments. RIFF segments must fit their 32-bit size field.
Both `build` (`@disk.load_wav`) and `stream` check raw RIFF float32 samples to reject NaN and infinity
that the legacy WAV decoder maps to silence. The MPT2 layout caps total
frames at 2^40. This is a format bound, not a measured capacity.

For a two-hour stress run, pass the 16-second sample 450 times to one
`stream` command. Expect 317,520,000 frames and verify the entire file,
then query `317518272 eof 2`. This exercises repeated input, not a single
multi-gigabyte WAV. MPT2 supports JSON windows. Use preview for MPT2 SVG.

### Append new recordings

`moon run cmd/peaks --target wasm -- append session.mpt2 longer.mpt2 examples/piano.wav`
uses `@disk.append_wav(base, new_paths, dest)`. Supply only the additional
WAV/RF64 segments. The original index represents the trusted prefix.
Complete pages are copied with adjusted checksums, the partial bin continues
across the join and affected parent pages are rebuilt. Only new audio is
decoded. Copying and auditing still cost I/O proportional to index size.
The new index has no source record. Keep the original and use a fresh path.

### Restart a segmented session

```sh
moon run cmd/peaks --target wasm -- resume first.mpt2 1 rebuilt.mpt2 examples/piano.wav examples/piano.wav
```

`@disk.resume_wav(paths, completed, checkpoint, dest)` saves one checkpoint
after the selected number of whole files and before the last file.
On retry, supply the full list in order. The command rehashes the completed
sources and index against the saved record before skipping their decoding.
It restarts the remaining group from its beginning. An interrupted first
group or an orphaned temporary file requires a fresh path. Keep sources
stable during each call. The checkpoint and record remain for future use.
There is no restart within a single file.

## Check a cached recording

```sh
moon run cmd/peaks --target wasm -- track take.mpt2 examples/piano.wav
moon run cmd/peaks --target wasm -- check-sources take.mpt2 examples/piano.wav
```

`@disk.build_tracked(paths, dest)` creates a regular MPT2 and a 68-byte
`dest.sources` file. Call `@disk.check_sources(paths, dest)` before reuse.
It requires both files. A missing or stale record requires a fresh build.
The record contains `MPS1`, then two 32-byte SHA-256 digests for the ordered
sources and the index respectively. Each file contributes its 64-bit
little-endian byte length followed by all bytes, including metadata.
Renaming a source is fine. Reordering distinct files or changing samples
inside a peak range invalidates the record.

Keep input and output paths stable during each call. Tracking adds two full
source reads to construction and one to verification. The record detects
stale data in a trusted cache. It does not authenticate the producer.

### Input diagnostics

Catch `@disk.NonFinite(path~, segment~, frame~, channel~, offset~)` for bad
float samples. Segments and channels start at 1. Frame and byte positions
start at 0 within that file. Other segment failures use
`@disk.InvalidInput(path~, segment~, offset~, reason~)` with an optional byte
position. Use `AudioError::message` for display. The CLI writes diagnostics
to stderr and exits with status 1.

## RF64 input

The MPT2 `stream` command and `disk.build_wav` detect RF64 by signature.
Try a small file using FFmpeg with RF64 forced on.

```sh
ffmpeg -n -i examples/piano.wav -c:a pcm_s32le -rf64 always sample.wav
moon run cmd/peaks --target wasm -- stream sample.mpt2 sample.wav
moon run cmd/peaks --target wasm -- window sample.mpt2 0 eof 512 sample.json
```

The reader follows the [EBU Tech 3306 RF64 layout](https://tech.ebu.ch/docs/tech/tech3306v1_1.pdf).
It requires the RF64 size sentinel, a leading ds64 with exact file and
data lengths, up to 4096 table entries, one fmt and one nonempty data chunk.
Repeated metadata IDs consume their size entries in order. Non-audio chunks
are skipped with RIFF padding. The index describes samples only and does
not copy metadata or interpret speaker masks. Zero ds64 sample count means
unspecified. Nonzero counts must agree with the complete frame count.

Supported encodings are unsigned PCM8, signed little-endian PCM16/24/32
and finite IEEE float32 including 40-byte extensible formats with full
valid bits. Compressed streams, multiple data chunks, BW64 and Wave64 are
outside this profile. Legacy MPT1 `build` still takes RIFF only. The RF64
parser and block decoder use the format specification directly. Test inputs
are generated locally. FFmpeg is optional and is not linked to the library.

### Verify a single recording beyond 4 GiB

Install [FFmpeg and ffprobe](https://ffmpeg.org/download.html) on PATH.
Run from the repository root. The large check needs at least 5 GiB free in
the temporary directory and a filesystem supporting files larger than 4 GiB.

```sh
moon run --deny-warn checks/rf64.mbtx -- small
moon run --deny-warn checks/rf64.mbtx -- large
```

The large check uses FFmpeg to repeat the bundled CC0 recording 1,522
times into **one** mono PCM32 RF64 file at 44,100 Hz. Its audio payload
alone is 4,295,692,800 bytes. Container overhead varies by FFmpeg version.
The check compares the frame count with ffprobe, builds a Wasm MPT2 index
from that single path, verifies every page and queries the final 16 seconds
from frame 1,073,217,600 to 1,073,923,200. This window crosses the 4 GiB
byte boundary. A separate FFmpeg decode supplies 705,600 samples for an
exact comparison of both endpoints and extrema of all 11,025 columns.
Only this window receives an independent sample comparison. The small run
checks the same workflow with one 16-second recording.

Both runs remove temporary files on normal completion or a caught failure.
Linux CI selects the large run on push and the small run on pull requests.
The other systems run the generated RF64 fixtures in the disk package tests.

## Paged reads on Wasm and native

Convert an existing MPT1 file once. The new file stores every resolution.

```sh
moon run cmd/peaks --target wasm -- pack piano.mpt piano.mpt2
moon run cmd/peaks --target wasm -- window piano.mpt2 16320 32832 129 zoom.json
moon run cmd/peaks --target wasm -- verify piano.mpt2
```

Import `Wyh123456559/peaktiles/disk`. Call `pack(index, path)` or
`Reader::open(path)` in an async function and use `defer reader.close()`.
Keep the file immutable while open. Opening checks the header and file size.
`reader.query(start, end, width)` uses the same alignment and width rules
as MPT1 with Int64 frame offsets (decimal strings in JSON). It reads only
pages covering the selected tree nodes, retaining one page per level
per query. `reader.verify()` checks every page for corruption and invalid
extrema. It cannot certify that a file matches the source recording.

MPT2 has a 24-byte header. It contains the magic, Int32 rate and channel count,
Int64 frame count and a checksum. Levels run from leaves to root, rounding
the bin count up at each halving. Each page holds up to 256 bins in MPT1
ordering with no padding and a trailing checksum. Checksums use Adler-32
on the Int64 file offset followed by the header or page payload. All numbers
are little endian. A failed conversion removes its newly created output.

### Repeated timeline queries

Use `let r = @disk.Reader::cached(path, 32)` on an immutable MPT2 and
`defer r.close()`. Each reader retains up to 1–256 recently used pages.
`r.cache_stats()` returns shared cache hits, successful query page reads
and resident pages. Per-query shortcuts are excluded. Audit and verification
always reread the file. Reopen after any change. Ordinary `Reader::open`
retains no pages between calls.

### Batch interval summaries

`moon run cmd/peaks --target wasm -- batch session.mpt2 regions.json 64 128 0 eof 64 128`
returns three aggregate windows in request order. `reader.batch(spans[:])`
accepts up to 4096 aligned ranges, including overlaps and duplicates.
Each window corresponds to width 1. Validation precedes I/O. The planner
groups pyramid nodes by level and page so each required page is read at
most once per batch. The library also accepts an empty list.

## Millisecond viewports

For the interval from 1.25 to 3 seconds run
`moon run cmd/peaks --target wasm -- time session.mpt2 1250 3000 256 view.json`.
`reader.query_ms(start_ms, end_ms, width)` rounds the requested half-open
interval outward to whole bins and clips the last bin to EOF. JSON reports
actual frame bounds, so an editor can show the extra context. The largest
accepted end is the duration rounded up to a whole millisecond. The frame
API remains strict and width must fit the expanded interval.

## Locate quiet passages

For spans lasting at least half a second at 44.1 kHz, run
`moon run cmd/peaks --target wasm -- quiet session.mpt2 0.01 22050 pauses.json`.
`reader.quiet(threshold, min_frames)` scans leaves once and merges consecutive
bins whose samples in every channel stay within ±threshold (linear amplitude).
A loud sample excludes its entire bin. The final partial bin counts only its
actual frames. Results are half-open frame spans with decimal string offsets.
An empty array means no matches. More than 65,536 matches raises an error
unless the library caller supplies a higher `limit`. This measures amplitude
and makes no speech classification.

## Preview an edit without decoding audio

`moon run cmd/peaks --target wasm -- splice session.mpt2 edit.mpt2 705600 eof 0 705600`
swaps the two 16-second takes in the example. Use different recordings for
audibly distinct takes. The command writes a waveform index only.
`reader.splice(spans, destination)` copies checked leaf bins in the given
order, including overlaps and repeats, then rebuilds the zoom levels.
Each half-open range uses frame offsets. Align both ends to 64 frames.
Only the final range may end on a partial EOF bin. Unaligned edits need
the original PCM. The destination must be new.

## Recover lost zoom levels

`moon run cmd/peaks --target wasm -- recover session.mpt2 restored.mpt2`
recomputes all zoom levels from the original leaf pages. Run `verify` on the
new file. The library call `@disk.recover(source, destination)` returns
the frame count. Recovery accepts damaged parent pages or a truncated
parent section even when normal opening fails. It checks the header and
every leaf, refuses trailing bytes and never overwrites an existing file.
Missing or corrupt leaves require rebuilding from audio. Recovery assumes
that checksum-valid leaf data is authoritative and cannot recover PCM.

## Draw a paged waveform

`moon run cmd/peaks --target wasm -- preview session.mpt2 0 eof 960 session.svg`
renders an MPT2 overview without opening the audio. Use the same frame bounds
as `window` for a detail view. `reader.preview(start, end, width)` returns SVG
with separate lanes, frame labels and a shared scale of at least ±1 that
expands for over-range floating-point peaks. Width is capped at 8192 columns
and cannot exceed the number of bins.

## Check consistency across zoom levels

Run `moon run cmd/peaks --target wasm -- audit session.mpt2` or call
`reader.audit()` to validate checksums and recompute the extrema relationships
between every pair of adjacent levels. This reads intermediate levels twice
and retains a parent and child page at a time. A mismatch identifies the
zero-based parent level and bin and one-based channel. A valid checksum
alone cannot catch stale data from another build. Neither check proves
source identity. Use `recover` only if you trust the leaves.

## MPT1 limits and storage

MPT1 stores ASCII magic, positive little-endian signed 32-bit rate, channel count
and frame count, then pairs of little-endian binary64 minima and maxima in
bin-major, channel-minor order. A little-endian Adler-32 of all preceding bytes
checks accidental damage. Opening rejects invalid dimensions, unsupported magic,
wrong lengths, checksum mismatch and invalid extrema. Rebuild from the original
after damage. Keep the source identity alongside the index in the host application.

WAV input streams in blocks. Opening loads the full index and rebuilds upper levels.
The cap is 2,000,000 leaf entries across 1–8 channels (about 24 minutes at
44.1 kHz stereo). The native capacity test seeds a silent prefix, pushes the
last samples, rejects overflow, and reopens a 32,000,020-byte mono MPT1. The index retains extrema only. Keep the original for samples,
cue points and metadata. No audio is rewritten. For source verification
use tracked MPT2. BBC interchange is separate from index storage.

### Read older indexes

The hashes in `checks/piano.sha256` come from the Native CLI at
[`aa9f775`](https://github.com/Wyh123456559/MoonPeakTiles/commit/aa9f775)
using the unchanged CC0 stereo sample. Run the following in a fresh checkout
to compare the current writer against those bytes on Linux:

```sh
moon run cmd/peaks --target native -- build examples/piano.wav native.mpt
moon run cmd/peaks --target native -- pack native.mpt piano.mpt2
sha256sum --check checks/piano.sha256
moon run cmd/peaks --target wasm -- audit piano.mpt2
```

The same test applies to the historical files: the current reader must
accept the old MPT1, produce identical MPT2 bytes and audit the original
MPT2. This fixture covers a stereo recording with a partial final page.

## Measuring repeated timeline access

Build with `moon build examples/bench --target native --release`. On Linux run
`/usr/bin/time -f 'peak KiB %M' _build/native/release/build/examples/bench/bench.exe examples/piano.wav 30`.
Use 1 instead of 30 for the shorter run. The Wasm example is
`moon run examples/bench --target wasm -- examples/piano.wav 1`.

One local Linux x86-64 WSL run (i9-14900HX, MoonBit rc2+ca74ebe6d, native
release), repeating the same stereo input, including write and readback audit:

| Duration | Index bytes | Build ms | Peak process RSS KiB | Plain / cached / batch ms |
|---|---:|---:|---:|---:|
| 16 s | 706268 | 33 | 3828 | 378 / 1 / 1 |
| 480 s | 21178604 | 829 | 3348 | 416 / 2 / 2 |

The query workload revisits 32 overlapping 16384-frame spans 1024 times
in total. It checks each answer against a single-window query. Both runs
read 7648 pages without retention, 10 with a 32-page cache and 10 in one
batch. These count library reads, not physical disk accesses. This hot
region fits the cache. Timings use millisecond resolution in a fixed order
with uncontrolled OS caching. RSS covers the whole run. Individual readings
do not predict memory scaling or random access performance.

## Test the packaged library

From the repository root, run these commands with MoonBit and an archive
tool (Windows tar or Unix unzip). Only use a trusted local package.

```sh
moon package
moon run checks/consumer.mbtx -- _build/publish/Wyh123456559-peaktiles-0.1.0.zip wasm
```

Use `native` in place of `wasm` with a supported C toolchain. The check
extracts the zip into a fresh workspace beside an independent application.
The application imports the public root and disk packages, reads the bundled
sample, round-trips the index, checks two ranges and analyzes the channels.
Expect `Consumer verified 705600 frames and two channels`. This local
workspace test does not verify installation from the registry.

## Verification and sources

Run `moon fmt --check`, `moon info`, then `moon check` and `moon test` with
`--target wasm,wasm-gc,js,native --deny-warn`. CI compares indexes produced by
native and Wasm on Linux, macOS and Windows.

- [moonbitlang/x 0.5.7](https://github.com/moonbitlang/x) (Apache-2.0) supplies streaming SHA-256.
- [Ridge-Lab/moonwavkit 0.2.0](https://mooncakes.io/docs/Ridge-Lab/moonwavkit/)
  (MIT) supplies WAV decoding. The index and tests do not call its waveform helpers.
- [Emotional piano.wav](https://commons.wikimedia.org/wiki/File:Emotional_piano.wav)
  by triangelx, [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/),
  included unchanged as examples/piano.wav. SHA-256
  `9661f81d37c59f230b324b830ab68c0482336af3ec117c92e73108ffb4095f15`.
- Additional PCM and WAV vectors are generated in tests. The project code is MIT licensed.
