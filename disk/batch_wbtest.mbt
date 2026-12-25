///|
async test "batch plans before reading, deduplicates pages and preserves caller order" {
  let dir = @fs.tmpdir(prefix="batch")
  defer @fs.remove(dir, recursive=true)
  @fs.write_binary(dir + "/a", fixture(33003, 8000))
  let path = dir + "/p"
  ignore(build_wav([dir + "/a"], path))
  let r = Reader::open(path)
  defer r.close()
  let spans : Array[Span] = [
    { start: 64L, end: 128L, },
    { start: 0L, end: 64L, },
    { start: 64L, end: 128L, },
  ]
  assert_eq(r.batch([]).length(), 0)
  spans.push({ start: 1L, end: 64L, })
  assert_true((Some(r.batch(spans[:])) catch { _ => None }) is None)
  assert_eq(r.cache_stats(), (0L, 0L, 0))
  ignore(spans.pop())
  let simple = r.batch(spans[:])
  assert_eq(r.cache_stats(), (0L, 1L, 0))
  assert_eq(simple[0], simple[2])
  spans.push({ start: 0L, end: r.frames, })
  spans.push({ start: 16320L, end: 32832L, })
  spans.push({ start: 64L, end: 32896L, })
  let out = r.batch(spans[:])
  for i, s in spans {
    assert_eq(out[i], r.query(s.start, s.end, 1)[0])
  }
  let many = Array::makei(4097, i => spans[i % spans.length()])
  for n in [4095, 4096] {
    let results = r.batch(many[:n])
    assert_eq(results.length(), n)
    for i, item in results {
      assert_eq(item, out[i % out.length()])
    }
  }
  let before = r.cache_stats()
  assert_true((Some(r.batch(many[:])) catch { _ => None }) is None)
  assert_eq(r.cache_stats(), before)
  assert_eq(r.batch(many[:1])[0], out[0])
}
