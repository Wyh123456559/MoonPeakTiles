///|
async test "append preserves exact bins at both sides of page boundaries" {
  let dir = @fs.tmpdir(prefix="append")
  defer @fs.remove(dir, recursive=true)
  let a = dir + "/a"
  let b = dir + "/b"
  @fs.write_binary(b, wrap_rf64(fixture(90, 8000), 90))
  for n in [1, 63, 64, 65, 16383, 16384, 16385, 65537] {
    let path = dir + "/\{n}"
    @fs.write_binary(a, fixture(n, 8000))
    ignore(build_wav([a], path))
    let original = @fs.read_binary(path)
    assert_eq(append_wav(path, [b], path + "x"), n.to_int64() + 90L)
    ignore(build_wav([a, b], path + "y"))
    assert_eq(@fs.read_binary(path + "x"), @fs.read_binary(path + "y"))
    assert_eq(@fs.read_binary(path), original)
  }
  @fs.write_binary(b, fixture(2, 16000))
  assert_true(
    (Some(append_wav(dir + "/1", [b], dir + "/bad")) catch { _ => None })
    is None,
  )
  assert_false(@fs.exists(dir + "/bad"))
}
