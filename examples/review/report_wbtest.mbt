///|
test "partitions align without gaps through the final partial bin" {
  for total in [1L, 64L, 65L, 705600L, 1099511627775L] {
    let n = ((total + 61439L) / 61440L).min(16L).to_int()
    let mut pos = 0L
    for i in 0..<n {
      let part = section(total, i, n)
      assert_eq(pos, part.start)
      assert_eq(part.start % 64L, 0L)
      assert_true(part.end > part.start)
      pos = part.end
    }
    assert_eq(pos, total)
  }
  assert_eq(clock(705600L, 44100), "0:00:16.000")
  assert_eq(clock(360000099L, 1000), "100:00:00.099")
}

///|
async test "peak links select the first matching section for each channel" {
  let dir = @fs.tmpdir(prefix="review")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/p"
  let b = @pt.PeakBuilder::new(48000, 2)
  let data = Array::make(128000, 0.0)
  data[1] = -0.25
  data[127998] = 0.75
  data[127999] = 0.25
  b.push(data[:])
  @disk.pack(b.finish(), path)
  let r = @disk.Reader::open(path)
  defer r.close()
  let html = report(r)
  assert_true(html.contains("CH 1 &nbsp; <b>0.75</b> &nbsp; <a href='#s1'>"))
  assert_true(html.contains("CH 2 &nbsp; <b>0.25</b> &nbsp; <a href='#s0'>"))
  assert_true(html.contains("<details id='s1' open>"))
  assert_eq(html, report(r))
}
