# MoonPeakTiles

Build an audio timeline once and query signed per-channel extrema at several zoom levels.
An editor can zoom into a cut, a podcast player can request an overview, and an
annotation tool can inspect the two channels separately without decoding the WAV again.

## Try it from the checkout

Use MoonBit 1.0.0-rc2+ca74ebe6d. Run `moon update` for the registry on first use.
Use fresh output paths on every run. The CLI refuses to overwrite files.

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

## Limits and storage

MPT1 stores ASCII magic, positive little-endian signed 32-bit rate, channel count
and frame count, then pairs of little-endian binary64 minima and maxima in
bin-major, channel-minor order. A little-endian Adler-32 of all preceding bytes
checks accidental damage. Opening rejects invalid dimensions, unsupported magic,
wrong lengths, checksum mismatch and invalid extrema. Rebuild from the original
after damage. Keep the source identity alongside the index in the host application.

WAV input streams in blocks. Opening loads the full index and rebuilds upper levels.
The cap is 2,000,000 leaf entries across 1–8 channels (about 24 minutes at
44.1 kHz stereo). The index retains extrema only. Keep the original for samples,
cue points and metadata. No audio is rewritten. Disk paging, longer tracks,
source-aware caching and BBC format interchange remain future work.

## Verification and sources

Run `moon fmt --check`, `moon info`, then `moon check` and `moon test` with
`--target wasm,wasm-gc,js,native --deny-warn`. CI compares indexes produced by
native and Wasm on Linux, macOS and Windows.

- CLI dependency [Ridge-Lab/moonwavkit 0.2.0](https://mooncakes.io/docs/Ridge-Lab/moonwavkit/)
  (MIT) supplies WAV decoding. The index and tests do not call its waveform helpers.
- [Emotional piano.wav](https://commons.wikimedia.org/wiki/File:Emotional_piano.wav)
  by triangelx, [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/),
  included unchanged as examples/piano.wav. SHA-256
  `9661f81d37c59f230b324b830ab68c0482336af3ec117c92e73108ffb4095f15`.
- Test vectors are generated in the test file. The project code is MIT licensed.
