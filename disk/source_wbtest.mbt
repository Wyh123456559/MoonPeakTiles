///|
async test "unchanged extrema cannot conceal stale sources, edits or a swapped index" {
  let dir = @fs.tmpdir(prefix="sources")
  defer @fs.remove(dir, recursive=true)
  let a = dir + "/a"
  let b = dir + "/b"
  let index = dir + "/track"
  let original = fixture(33013, 44100)
  @fs.write_binary(a, original)
  @fs.write_binary(b, fixture(65, 44100))
  assert_eq(build_tracked([a, b], index), 33078L)
  check_sources([a, b], index)
  for changed in [[b, a], [a], [a, b, b]] {
    assert_true(
      (Some(check_sources(changed, index)) catch { _ => None }) is None,
    )
  }
  let modified = original.to_array()
  modified[44 + 20] = modified[44 + 20] ^ b'\x01'
  @fs.write_binary(a, Bytes::from_array(modified[:]))
  ignore(build_wav([a, b], dir + "/other"))
  assert_eq(@fs.read_binary(index), @fs.read_binary(dir + "/other"))
  assert_true((Some(check_sources([a, b], index)) catch { _ => None }) is None)
  @fs.write_binary(a, original)
  check_sources([a, b], index)
  @fs.write_binary(index, b"bad")
  assert_true((Some(check_sources([a, b], index)) catch { _ => None }) is None)
}

///|
async test "old index, truncated record and destination conflicts fail closed" {
  let dir = @fs.tmpdir(prefix="stale")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/file"
  let index = dir + "/index"
  @fs.write_binary(path, fixture(1, 8000))
  ignore(build_wav([path], index))
  assert_true((Some(check_sources([path], index)) catch { _ => None }) is None)
  @fs.write_binary(index + ".sources", b"old")
  assert_true((Some(check_sources([path], index)) catch { _ => None }) is None)
  @fs.remove(index)
  assert_true((Some(build_tracked([path], index)) catch { _ => None }) is None)
  assert_false(@fs.exists(index))
  assert_eq(@fs.read_binary(index + ".sources"), b"old")
}
