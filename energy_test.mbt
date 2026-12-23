///|
test "hierarchical RMS matches direct scans across uneven chunks and partial EOF" {
  let pcm = Array::makei(206, i => (i % 13 - 6).to_double() / 8.0)
  let b = @peaktiles.EnergyBuilder::new(44100, 2, block=7)
  b.push(pcm[:6])
  let first = b.finish()
  b.push(pcm[6:])
  let e = b.finish()
  assert_eq(first.frames, 3L)
  for start in 0..<15 {
    for stop in (start + 1)..<16 {
      let a = start * 7
      let z = (stop * 7).min(103)
      let rms = e.rms(a.to_int64(), z.to_int64())
      for ch in 0..<2 {
        let mut sum = 0.0
        for i in a..<z {
          let x = pcm[i * 2 + ch]
          sum += x * x
        }
        assert_true(
          (rms[ch] - (sum / (z - a).to_double()).sqrt()).abs() < 1.0e-12,
        )
      }
    }
  }
  assert_true((Some(e.rms(1L, 7L)) catch { _ => None }) is None)
}

///|
test "energy rejects invalid blocks before changing state" {
  let b = @peaktiles.EnergyBuilder::new(8000, 2)
  for bad in [[1.0], [0.5, 1.0 / 0.0], [0.0, 1.0e100]] {
    assert_true((Some(b.push(bad[:])) catch { _ => None }) is None)
  }
  b.push([0.5, 0.0][:])
  assert_eq(b.finish().rms(0L, 1L), [0.5, 0.0])
}
