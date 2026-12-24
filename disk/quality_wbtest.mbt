///|
async test "quality combines independent results and preserves mono silence" {
  let dir = @fs.tmpdir(prefix="quality")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in"
  @fs.write_binary(path, wrap_rf64(fixture(4000, 8000, float=true), 4000))
  let r = quality(path, block=80)
  assert_eq(r.quiet.pauses[0].end, 4000L)
  assert_eq(r.channels[0].peak, 0.0)
  assert_eq(r.pairs.length(), 0)
  @fs.write_binary(path, fixture(5000, 8000, float=true, value=0x3f800000))
  let hot = quality(path)
  assert_eq(hot.clips, clips(path, 0.999, 3L))
  assert_eq(hot.clips[0].end, 5000L)
  assert_eq(hot.channels, energy(path).stats(0L, 5000L))
  assert_eq(hot.quiet.pauses.length(), 0)
}
