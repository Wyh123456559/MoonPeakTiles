///|
async test "paged SVG keeps a common scale, finite coordinates and 64-bit labels" {
  let dir = @fs.tmpdir(prefix="svg")
  defer @fs.remove(dir, recursive=true)
  let b = @pt.PeakBuilder::new(44100, 2)
  b.push(Array::makei(40002, i => if i == 33001 { -2.5 } else { 0.0 })[:])
  pack(b.finish(), dir + "/p")
  let r = Reader::open(dir + "/p")
  defer r.close()
  let s = r.preview(16320L, 20001L, 16)
  assert_true(
    s.contains("CH 2") && s.contains("±2.5") && s.contains("20001 fr"),
  )
  assert_eq(s, r.preview(16320L, 20001L, 16))
  assert_true((Some(r.preview(0L, 20001L, 8193)) catch { _ => None }) is None)
  assert_true((Some(r.preview(1L, 20001L, 1)) catch { _ => None }) is None)
}
