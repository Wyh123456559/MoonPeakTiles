///|
async test "retry with corrected tail reuses only the matching ordered prefix" {
  let dir = @fs.tmpdir(prefix="resume")
  defer @fs.remove(dir, recursive=true)
  let cp = dir + "/cp"
  let target = dir + "/output"
  let a = dir + "/a"
  let b = dir + "/b"
  let c = dir + "/c"
  let paths = [a, b, c]
  @fs.write_binary(a, fixture(65, 8000))
  @fs.write_binary(b, fixture(63, 8000))
  @fs.write_binary(c, b"RIFF")
  let result = Ok(resume_wav(paths, 2, cp, target)) catch { e => Err(e) }
  guard result is Err(InvalidInput(path=p, segment=3, offset=Some(0L), ..)) &&
    p == c else {
    fail("expected the position of the broken file in the full list")
  }
  assert_false(@fs.exists(target))
  check_sources([a, b], cp)
  let saved = @fs.read_binary(cp)
  @fs.write_binary(c, fixture(7, 8000))
  assert_true(
    (Some(resume_wav([b, a, c], 2, cp, target)) catch { _ => None }) is None,
  )
  assert_true(
    (Some(resume_wav(paths, 1, cp, target)) catch { _ => None }) is None,
  )
  assert_false(@fs.exists(target))
  assert_eq(resume_wav(paths, 2, cp, target), 135L)
  ignore(build_wav(paths, dir + "/fresh"))
  assert_eq(@fs.read_binary(target), @fs.read_binary(dir + "/fresh"))
  assert_eq(@fs.read_binary(cp), saved)
  @fs.write_binary(cp, b"damaged")
  assert_true(
    (Some(resume_wav(paths, 2, cp, dir + "/bad")) catch { _ => None }) is None,
  )
  assert_false(@fs.exists(dir + "/bad"))
}
