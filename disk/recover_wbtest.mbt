///|
async test "corrupt and truncated parents recover without mutating the source" {
  let dir = @fs.tmpdir(prefix="recover")
  defer @fs.remove(dir, recursive=true)
  let b = @pt.PeakBuilder::new(48000, 2)
  b.push(Array::makei(66002, i => (i % 241).to_double())[:])
  pack(b.finish(), dir + "/source")
  let original = @fs.read_binary(dir + "/source")
  let boundary = layout(48000, 2, 33001L).levels[1].offset.to_int()
  let damaged = original.to_array()
  damaged[boundary] = damaged[boundary] ^ b'\x04'
  let src = dir + "/broken"
  let dest = dir + "/fixed"
  for
    data in [
      Bytes::from_array(damaged[:]),
      original[:boundary].to_owned(),
      original[:original.length() - 1].to_owned(),
    ] {
    @fs.write_binary(src, data)
    assert_eq(recover(src, dest), 33001L)
    assert_eq(@fs.read_binary(dest), original)
    assert_eq(@fs.read_binary(src), data)
    assert_true((Some(recover(src, dest)) catch { _ => None }) is None)
    assert_eq(@fs.read_binary(dest), original)
    @fs.remove(dest)
  }
  damaged[boundary - 1] = damaged[boundary - 1] ^ b'\x01'
  let extra = original.to_array()
  extra.push(b'\x00')
  for
    data in [
      Bytes::from_array(damaged[:]),
      original[:boundary - 1].to_owned(),
      Bytes::from_array(extra[:]),
      b"MPT2",
    ] {
    @fs.write_binary(src, data)
    assert_true((Some(recover(src, dest)) catch { _ => None }) is None)
    assert_false(@fs.exists(dest))
  }
}
