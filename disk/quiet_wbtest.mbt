///|
async test "all channels, inclusive threshold, cross-page run and short tail" {
  let dir = @fs.tmpdir(prefix="quiet")
  defer @fs.remove(dir, recursive=true)
  let b = @pt.PeakBuilder::new(8000, 2)
  let samples = Array::make(16518 * 2, 0.125)
  samples[1] = -0.5
  samples[16448 * 2] = 0.5
  b.push(samples[:])
  pack(b.finish(), dir + "/q")
  let r = Reader::open(dir + "/q")
  defer r.close()
  let spans : Array[Span] = [
    { start: 64L, end: 16448L, },
    { start: 16512L, end: 16518L, },
  ]
  assert_eq(r.quiet(0.125, 6L), spans)
  assert_eq(r.quiet(0.125, 7L), [spans[0]])
  assert_true((Some(r.quiet(0.125, 6L, limit=1)) catch { _ => None }) is None)
  assert_true((Some(r.quiet(-1.0, 1L)) catch { _ => None }) is None)
  assert_eq(r.quiet(0.0, 1L).length(), 0)
  assert_eq(r.quiet(0.5, 1L)[0].end, 16518L)
}
