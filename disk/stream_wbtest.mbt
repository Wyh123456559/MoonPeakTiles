///|
async test "RIFF inputs agree on finite samples, invalid floats and truncation" {
  let dir = @fs.tmpdir(prefix="finite")
  defer @fs.remove(dir, recursive=true)
  let src = dir + "/input.wav"
  let dest = dir + "/index"
  let valid = fixture(16385, 8000, float=true)
  for word in [0x7fc00000, 0x7f800000, 0xff800000] {
    let b = valid.to_array()
    for i in 0..<4 {
      b[b.length() - 4 + i] = (word >> (8 * i)).to_byte()
    }
    @fs.write_binary(src, Bytes::from_array(b[:]))
    assert_true((Some(load_wav(src)) catch { _ => None }) is None)
    assert_true((Some(build_wav([src], dest)) catch { _ => None }) is None)
    assert_false(@fs.exists(dest))
  }
  @fs.write_binary(src, valid[:valid.length() - 1])
  assert_true((Some(load_wav(src)) catch { _ => None }) is None)
  assert_true((Some(build_wav([src], dest)) catch { _ => None }) is None)
  @fs.write_binary(src, valid)
  let index = load_wav(src)
  assert_eq(index.query(0, index.frames, 1)[0].peaks[0].high, 0.0)
  pack(index, dir + "/expected")
  assert_eq(build_wav([src], dest), 16385L)
  assert_eq(@fs.read_binary(dest), @fs.read_binary(dir + "/expected"))
}

///|
fn fixture(
  n : Int32,
  rate : Int32,
  float~ : Bool = false,
  value~ : Int32 = 0,
) -> Bytes {
  let buf = Buffer()
  let stride = if float { 4 } else { 2 }
  buf.write_bytesview(b"RIFF")
  buf.write_int_le(36 + n * stride)
  buf.write_bytesview(b"WAVEfmt ")
  buf.write_int_le(16)
  buf.write_int_le(if float { 65539 } else { 65537 })
  buf.write_int_le(rate)
  buf.write_int_le(rate * stride)
  buf.write_int_le(stride | ((stride * 8) << 16))
  buf.write_bytesview(b"data")
  buf.write_int_le(n * stride)
  for i in 0..<n {
    if float {
      buf.write_int_le(value)
    } else {
      buf.write_byte((i - 5000).to_byte())
      buf.write_byte(((i - 5000) >> 8).to_byte())
    }
  }
  buf.to_bytes()
}

///|
async test "segment boundaries neither pad nor drop frames, rollback after failure" {
  let dir = @fs.tmpdir(prefix="segments")
  defer @fs.remove(dir, recursive=true)
  let a = dir + "/a"
  let b = dir + "/b"
  let result = dir + "/stream"
  @fs.write_binary(a, fixture(33013, 8000))
  for
    bad in [
      fixture(3, 16000),
      fixture(1, 8000, float=true, value=0x7fc00000),
      b"RIFF",
      fixture(0, 8000),
    ] {
    @fs.write_binary(b, bad)
    assert_true((Some(build_wav([a, b], result)) catch { _ => None }) is None)
    assert_false(@fs.exists(result))
  }
  @fs.write_binary(b, fixture(41, 8000))
  assert_eq(build_wav([a, b], result), 33054L)
  let builder = @pt.PeakBuilder::new(8000, 1)
  for n in [33013, 41] {
    builder.push(Array::makei(n, i => (i - 5000).to_double() / 32768.0)[:])
  }
  pack(builder.finish(), dir + "/expected")
  assert_eq(@fs.read_binary(result), @fs.read_binary(dir + "/expected"))
  @fs.write_binary(b, fixture(17000, 8000, float=true, value=0x3f000000))
  assert_eq(build_wav([b], dir + "/float"), 17000L)
  let r = Reader::open(dir + "/float")
  defer r.close()
  assert_eq(r.query(0L, 17000L, 1)[0].peaks[0].low, 0.5)
  assert_true((Some(build_wav([a], result)) catch { _ => None }) is None)
  assert_eq(@fs.read_binary(result), @fs.read_binary(dir + "/expected"))
}

///|
test "64-bit layout spans offsets above 4 GiB without wrapping" {
  let m = layout(48000, 8, 1099511627776L)
  let (off, len) = location(m.levels[0], 67108863L, 8)
  assert_true(off > 4294967296L)
  assert_eq(off + len.to_int64(), m.levels[1].offset)
  assert_eq(get64(header(m), 12), 1099511627776L)
  assert_true((Some(layout(1, 1, 1099511627777L)) catch { _ => None }) is None)
}
