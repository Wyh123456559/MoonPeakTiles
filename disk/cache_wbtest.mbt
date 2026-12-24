///|
async test "hits promote pages, eviction is bounded and closed readers reject hits" {
  let dir = @fs.tmpdir(prefix="cache")
  defer @fs.remove(dir, recursive=true)
  @fs.write_binary(dir + "/a", fixture(33000, 8000))
  let path = dir + "/p"
  ignore(build_wav([dir + "/a"], path))
  let r = Reader::cached(path, 2)
  defer r.close()
  for start in [0L, 16384L, 0L, 32768L, 16384L] {
    ignore(r.query(start, start + 64L, 1))
  }
  assert_eq(r.cache_stats(), (1L, 4L, 2))
  r.audit()
  assert_eq(r.cache_stats(), (1L, 4L, 2))
  r.close()
  assert_true((Some(r.query(16384L, 16448L, 1)) catch { _ => None }) is None)
  assert_true((Some(Reader::cached(path, 0)) catch { _ => None }) is None)
}
