# Library guide

`Wyh123456559/peaktiles` works on samples that you supply and runs on Wasm,
Wasm-GC, JS and native. Every example below is a test. To read WAV files or use
indexes larger than memory, see the [disk guide](disk/README.mbt.md).

## Build and query an index

Push interleaved samples in blocks of any number of complete frames. A block
that fails validation changes nothing. `finish` takes a snapshot, so a live
recording can continue afterwards.

```mbt check
///|
test "find the loudest part of a recording" {
  let builder = @peaktiles.PeakBuilder::new(48000, 2)
  for block in 0..<10 {
    // The left channel fades in, the right channel stays at -0.25.
    let level = block.to_double() / 10.0
    builder.push(
      Array::makei(960, i => if i % 2 == 0 { level } else { -0.25 })[:],
    )
  }
  let index = builder.finish()
  inspect(index.frames, content="4800")

  // Two columns. Bounds are multiples of 64 or the end of the recording.
  let columns = index.query(0, index.frames, 2)
  inspect(columns[0].end, content="2368")
  inspect(columns[0].peaks[0].high, content="0.4")
  inspect(columns[1].peaks[0].high, content="0.9")
  inspect(columns[1].peaks[1].low, content="-0.25")

  // Indexes survive a round trip through bytes with a checksum.
  let copy = @peaktiles.PeakIndex::open(index.encode())
  assert_eq(copy.query(0, copy.frames, 2), columns)
}
```

## Measure levels

`EnergyBuilder` keeps sums per block, so statistics of any aligned range need no
second pass over the samples.

```mbt check
///|
test "statistics and pauses" {
  let builder = @peaktiles.EnergyBuilder::new(8000, 1, block=80)
  let tone = Array::makei(8000, i => if i % 2 == 0 { 0.5 } else { -0.5 })
  builder.push(tone[:])
  builder.push(Array::make(4000, 0.0)[:])
  builder.push(tone[:])
  let energy = builder.finish()

  let stats = energy.stats(0L, 8000L)[0]
  inspect(stats.rms, content="0.5")
  assert_eq(stats.crest, Some(1.0))

  // Half a second of silence, found from the noise floor of the recording.
  let report = energy.pauses(2000L)
  inspect(report.pauses.length(), content="1")
  inspect(report.pauses[0].start, content="8000")
  inspect(report.pauses[0].end, content="12000")
}
```

`ClipDetector` finds runs at or above a level across block boundaries, and
`PairMeter` compares two channels.

```mbt check
///|
test "sustained peaks and inverted channels" {
  let clips = @peaktiles.ClipDetector::new(1, 0.999, 3L)
  clips.push([0.2, 1.0, 1.0][:])
  clips.push([1.0, 0.1][:])
  let found = clips.finish()
  inspect(found.length(), content="1")
  assert_eq((found[0].start, found[0].end), (1L, 4L))

  let pair = @peaktiles.PairMeter::new(2, 1, 2)
  pair.push([0.5, -0.5, -0.5, 0.5, 0.25, -0.25][:])
  let balance = pair.finish()
  assert_eq(balance.difference_db, Some(0.0))
  inspect(balance.inversion_risk, content="true")
}
```

## Exchange BBC waveform data

```mbt check
///|
test "export a waveform and read it back" {
  let builder = @peaktiles.PeakBuilder::new(44100, 1)
  builder.push([-1.0, 0.5][:])
  let wave = @peaktiles.Waveform::from_index(builder.finish(), 8)
  inspect(
    wave.json(),
    content=(
      #|{"version":2,"channels":1,"sample_rate":44100,"samples_per_pixel":64,"bits":8,"length":1,"data":[-128,64]}
    ),
  )
  let copy = @peaktiles.Waveform::parse_binary(wave.binary())
  inspect(copy.pixel(0, 0).high, content="0.5")
}
```
