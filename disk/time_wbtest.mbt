///|
async test "millisecond bounds expand outwards, including partial EOF" {
  let dir = @fs.tmpdir(prefix="viewport")
  defer @fs.remove(dir, recursive=true)
  let b = @pt.PeakBuilder::new(44100, 1)
  b.push(Array::make(442, 0.5)[:])
  pack(b.finish(), dir + "/p")
  let r = Reader::open(dir + "/p")
  defer r.close()
  assert_eq(r.query_ms(2L, 5L, 3), r.query(64L, 256L, 3))
  assert_eq(r.query_ms(10L, 11L, 1), r.query(384L, 442L, 1))
  for (a, z) in [(-1L, 1L), (1L, 1L), (0L, 12L), (1L, 9223372036854775807L)] {
    assert_true((Some(r.query_ms(a, z, 1)) catch { _ => None }) is None)
  }
}
