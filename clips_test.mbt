///|
test "clip runs span pushes, include equality and flush only qualifying tails" {
  let d = @peaktiles.ClipDetector::new(2, 1.0, 2L)
  d.push([1.0, 0.0, -1.1, 1.0][:])
  assert_eq(d.finish().length(), 1)
  assert_true((Some(d.push([1.0][:])) catch { _ => None }) is None)
  d.push([0.0, 1.0, 1.0, 1.5][:])
  let runs = d.finish()
  assert_eq(runs.length(), 2)
  assert_eq(
    (runs[0].channel, runs[0].start, runs[0].end, runs[0].peak),
    (1, 0L, 2L, 1.1),
  )
  assert_eq(
    (runs[1].channel, runs[1].start, runs[1].end, runs[1].peak),
    (2, 1L, 4L, 1.5),
  )
}

///|
test "rejected clip event overflow leaves a reusable detector" {
  let d = @peaktiles.ClipDetector::new(1, 0.5, 1L, limit=1)
  d.push([0.5][:])
  assert_true((Some(d.push([0.0, 1.0, 0.0][:])) catch { _ => None }) is None)
  d.push([0.6][:])
  assert_eq(d.finish()[0].end, 2L)
}
