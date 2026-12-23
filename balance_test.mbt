///|
test "selected channels keep order, level and anticorrelation across blocks" {
  let meter = @peaktiles.PairMeter::new(3, 3, 1)
  meter.push([-1.0, 0.4, 0.5, 0.0, 0.4, 0.0][:])
  assert_true((Some(meter.push([0.0][:])) catch { _ => None }) is None)
  meter.push([1.0, 0.4, -0.5][:])
  let r = meter.finish()
  assert_eq(r.frames, 3L)
  assert_true(r.inversion_risk)
  assert_true(
    ToJson::to_json(r)
    is {
      "correlation": Number(_),
      "difference_db": Number(_),
      "silent_channel": Null,
      ..
    },
  )
  assert_true((r.correlation.unwrap() + 1.0).abs() < 1.0e-12)
  assert_true((r.difference_db.unwrap() + 6.02059991328).abs() < 1.0e-9)
}

///|
test "silent and constant channels give undefined correlation" {
  for x in [0.0, 0.5] {
    let m = @peaktiles.PairMeter::new(2, 1, 2)
    m.push([x, 0.3, x, -0.4][:])
    let r = m.finish()
    assert_eq(r.correlation, None)
    assert_true(ToJson::to_json(r) is { "correlation": Null, .. })
    assert_false(r.inversion_risk)
    assert_eq(r.silent_channel, if x == 0.0 { Some(1) } else { None })
    assert_eq(r.difference_db is None, x == 0.0)
  }
  assert_true(
    (Some(@peaktiles.PairMeter::new(2, 2, 2)) catch { _ => None }) is None,
  )
}

///|
test "centered correlation is insensitive to DC" {
  let m = @peaktiles.PairMeter::new(2, 1, 2)
  m.push([0.0, 0.5, 0.25, 0.75, 0.5, 1.0][:])
  assert_true((m.finish().correlation.unwrap() - 1.0).abs() < 1.0e-12)
}
