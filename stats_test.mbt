///|
test "silence, DC, over-range levels and signed mean" {
  let b = @peaktiles.EnergyBuilder::new(48000, 2, block=2)
  b.push([0.0, 0.5, 0.0, -0.5, 0.0, -2.0][:])
  let e = b.finish()
  let all = e.stats(0L, 3L)
  assert_eq(all[0].crest, None)
  assert_eq(all[0].peak_dbfs, None)
  assert_eq(all[0].rms_dbfs, None)
  assert_true(
    ToJson::to_json(all[0])
    is { "peak_dbfs": Null, "rms_dbfs": Null, "crest": Null, .. },
  )
  assert_eq(all[1].mean, -2.0 / 3.0)
  assert_eq(all[1].rms, 1.5.sqrt())
  assert_eq(all[1].peak, 2.0)
  assert_true((all[1].peak_dbfs.unwrap() - 6.02059991328).abs() < 1.0e-9)
  let head = e.stats(0L, 2L)[1]
  assert_eq(head.crest, Some(1.0))
  assert_true(
    ToJson::to_json(head)
    is { "crest": Number(_), "peak_dbfs": Number(_), "rms_dbfs": Number(_), .. },
  )
  assert_eq(head.mean, 0.0)
  assert_true((head.rms_dbfs.unwrap() + 6.02059991328).abs() < 1.0e-9)
}
