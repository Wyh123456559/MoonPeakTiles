///|
async test "readback failure discards only owned candidates and permits retry" {
  let dir = @fs.tmpdir(prefix="publish")
  defer @fs.remove(dir, recursive=true)
  let dest = dir + "/index"
  let temp = dest + ".partial"
  let failed = try {
    publish(dest, file => file.write(b"MPT2"), path => {
      guard !@fs.exists(dest) else { fail("premature destination") }
      verify_paged(path)
    })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_false(@fs.exists(temp))
  assert_false(@fs.exists(dest))
  let src = dir + "/source"
  @fs.write_binary(src, fixture(65, 48000))
  @fs.write_binary(temp, b"other")
  assert_true((Some(build_wav([src], dest)) catch { _ => None }) is None)
  assert_eq(@fs.read_binary(temp), b"other")
  @fs.remove(temp)
  assert_eq(build_wav([src], dest), 65L)
  assert_false(@fs.exists(temp))
  verify_paged(dest)
}

///|
async test "a destination created during validation is never replaced" {
  let dir = @fs.tmpdir(prefix="race")
  defer @fs.remove(dir, recursive=true)
  let dest = dir + "/index"
  let failed = try {
    publish(dest, file => file.write(b"ours"), _ => {
      @fs.write_binary(dest, b"other", create_mode=CreateNew)
    })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_eq(@fs.read_binary(dest), b"other")
  assert_false(@fs.exists(dest + ".partial"))
}
