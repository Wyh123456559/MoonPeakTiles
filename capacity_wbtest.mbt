///|
test "channel counts round the MPT1 capacity down to complete frames" {
  for c in 1..<=8 {
    let b = PeakBuilder::new(48000, c)
    let limit = 2000000 / c * 64
    // The next frame starts a leaf, so no prefix sample is needed.
    b.frames = limit - 64
    let block = Array::make(65 * c, 0.5)
    assert_true((Some(b.push(block[:])) catch { _ => None }) is None)
    assert_eq(b.frames, limit - 64)
    assert_eq(b.bins.length(), 0)
    assert_eq(wave_size(48000, c, 64, 16, limit / 64), limit / 64 * c * 2)
    assert_true(
      (Some(wave_size(48000, c, 64, 16, limit / 64 + 1)) catch { _ => None })
      is None,
    )
  }
}

///|
#cfg(target="native")
test "full MPT1 snapshot survives a rejected push and reopens at the exact leaf limit" {
  let b = PeakBuilder::new(48000, 1)
  // Seed the silent prefix to avoid feeding 127,999,936 identical frames.
  b.frames = 127999936
  for _ in 0..<1999999 {
    b.bins.push({ low: 0.0, high: 0.0, })
  }
  b.push(Array::make(63, -0.25)[:])
  assert_eq(b.frames, 127999999)
  assert_true((Some(b.push([1.0, 1.0][:])) catch { _ => None }) is None)
  b.push([0.75][:])
  assert_true((Some(b.push([1.0][:])) catch { _ => None }) is None)
  let bytes = b.finish().encode()
  assert_eq(bytes.length(), 32000020)
  let idx = PeakIndex::open(bytes)
  assert_eq(idx.frames, 128000000)
  let p = idx.query(127999936, 128000000, 1)[0].peaks[0]
  assert_eq(p.low, -0.25)
  assert_eq(p.high, 0.75)
  let w = Waveform::from_index(idx, 16)
  let raw = w.binary()
  // 20-byte mono header and two 16-bit extrema per leaf.
  assert_eq(raw.length(), 8000020)
  let back = Waveform::parse_binary(raw)
  assert_eq(back.pixel(1999999, 0), p)
  assert_eq(back.binary(), raw)
}
