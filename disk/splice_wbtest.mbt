///|
async test "reordered overlapping cuts reproduce a fresh PCM rebuild across page boundaries" {
  let dir = @fs.tmpdir(prefix="cuts")
  defer @fs.remove(dir, recursive=true)
  let pcm = Array::makei(66002, i => (i % 197).to_double() - 89.0)
  let b = @pt.PeakBuilder::new(8000, 2)
  b.push(pcm[:])
  pack(b.finish(), dir + "/src")
  let r = Reader::open(dir + "/src")
  defer r.close()
  let dest = dir + "/dest"
  let tail : Span = { start: 32960L, end: 33001L, }
  let first : Span = { start: 0L, end: 16448L, }
  let mid : Span = { start: 16320L, end: 16512L, }
  for
    bad in [
      [tail, first],
      [{ start: 1L, end: 64L, }],
      [],
      [{ start: 0L, end: 33024L, }],
    ] {
    assert_true((Some(r.splice(bad[:], dest)) catch { _ => None }) is None)
    assert_false(@fs.exists(dest))
  }
  let cuts = [mid, first, mid, tail]
  let expect = @pt.PeakBuilder::new(8000, 2)
  for s in cuts {
    expect.push(pcm[s.start.to_int() * 2:s.end.to_int() * 2])
  }
  assert_eq(r.splice(cuts[:], dest), 16873L)
  pack(expect.finish(), dir + "/expected")
  assert_eq(@fs.read_binary(dest), @fs.read_binary(dir + "/expected"))
  assert_true((Some(r.splice(cuts[:], dest)) catch { _ => None }) is None)
}
