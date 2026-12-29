///|
test "hysteresis, exact exit, bridging and shortest final block" {
  let b = @peaktiles.EnergyBuilder::new(8000, 1, block=2)
  b.push([0.01, 0.01, 0.03, 0.03, 0.04, 0.04, 0.01][:])
  let e = b.finish()
  let r = e.pauses(1L)
  assert_eq(r.noise_rms, 0.01)
  assert_eq((r.enter, r.leave), (0.02, 0.04))
  assert_eq(r.pauses.map(p => (p.start, p.end)), [(0L, 4L), (6L, 7L)])
  assert_eq(e.pauses(7L, gap=1L).pauses.length(), 0)
  assert_eq(e.pauses(7L, gap=2L).pauses.length(), 1)
  assert_true((Some(e.pauses(1L, gap=-1L)) catch { _ => None }) is None)
}

///|
test "loud stationary signal on one channel is not silence" {
  let b = @peaktiles.EnergyBuilder::new(48000, 2, block=1)
  b.push([0.0, 0.4, 0.0, -0.4][:])
  assert_eq(b.finish().pauses(1L).pauses.length(), 0)
  b.push([0.0, 0.0, 0.0, 0.0][:])
  let p = b.finish().pauses(2L)
  assert_eq(p.noise_rms, 0.0)
  assert_eq(p.pauses[0].start, 2L)
}

///|
test "at most 65536 pauses are reported" {
  let b = @peaktiles.EnergyBuilder::new(8000, 1, block=1)
  b.push(Array::makei(131072, i => (i % 2).to_double() / 2.0)[:])
  assert_eq(b.finish().pauses(1L).pauses.length(), 65536)
  b.push([0.0, 0.5][:])
  let e = b.finish()
  let result = Ok(e.pauses(1L)) catch { error => Err(error) }
  guard result is Err(error) && "\{error}".contains("too many pauses") else {
    fail("expected an error instead of a longer list")
  }
  // One bridged pause covers the recording up to its final loud frame.
  assert_eq(e.pauses(1L, gap=1L).pauses.map(p => p.end), [131073L])
}
