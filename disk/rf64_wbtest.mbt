///|
/// Fold a standard mono fixture into RF64 with two oversized-marker
/// metadata chunks of the same ID, including an odd payload and pad.
fn wrap_rf64(wav : Bytes, frames : Int32) -> Bytes {
  let b = Buffer()
  b.write_bytesview(b"RF64")
  b.write_int_le(-1)
  b.write_bytesview(b"WAVEds64")
  b.write_int_le(52)
  b.write_int64_le(wav.length().to_int64() + 74L)
  b.write_int64_le((wav.length() - 44).to_int64())
  b.write_int64_le(frames.to_int64())
  b.write_int_le(2)
  for n in [1L, 4L] {
    b.write_bytesview(b"JUNK")
    b.write_int64_le(n)
  }
  for payload in [b"x\x00", b"abcd"] {
    b.write_bytesview(b"JUNK")
    b.write_int_le(-1)
    b.write_bytesview(payload)
  }
  b.write_bytesview(wav[12:40])
  b.write_int_le(-1)
  b.write_bytesview(wav[44:])
  b.to_bytes()
}

///|
async test "RF64 table order, odd padding, mixed segments and RIFF equality" {
  let dir = @fs.tmpdir(prefix="rf64")
  defer @fs.remove(dir, recursive=true)
  let riff = dir + "/riff"
  let rf = dir + "/rf"
  let data = fixture(33013, 44100)
  @fs.write_binary(riff, data)
  let raw = wrap_rf64(data, 33013)
  @fs.write_binary(rf, raw)
  let left = energy(riff, block=64)
  let right = energy(rf, block=64)
  assert_eq(left.rms(64L, left.frames), right.rms(64L, right.frames))
  assert_eq(build_wav([rf, riff], dir + "/a"), 66026L)
  assert_eq(build_wav([riff, riff], dir + "/b"), 66026L)
  assert_eq(@fs.read_binary(dir + "/a"), @fs.read_binary(dir + "/b"))
  for i in [4, 8, 12, 16, 20, 28, 35, 36, 44, 48, 52, 76, 94, 106, 114, 122] {
    let bytes = raw.to_array()
    bytes[i] = bytes[i] ^ b'\x01'
    @fs.write_binary(rf, Bytes::from_array(bytes[:]))
    assert_true(
      (Some(build_wav([rf], dir + "/bad")) catch { _ => None }) is None,
    )
    assert_false(@fs.exists(dir + "/bad"))
  }
  @fs.write_binary(
    rf,
    wrap_rf64(fixture(1, 8000, float=true, value=0x7f800000), 1),
  )
  assert_true((Some(build_wav([rf], dir + "/bad")) catch { _ => None }) is None)
  @fs.write_binary(
    rf,
    wrap_rf64(fixture(1, 8000, float=true, value=0x3f000000), 1),
  )
  assert_eq(build_wav([rf], dir + "/bad"), 1L)
  @fs.write_binary(
    rf,
    wrap_rf64(fixture(1, 44100, float=true, value=0x7fc00000), 1),
  )
  let result = Ok(build_wav([riff, rf], dir + "/invalid")) catch { e => Err(e) }
  guard result
    is Err(NonFinite(segment=2, frame=0L, channel=1, offset=126L, ..)) else {
    fail("expected position in the second segment")
  }
  assert_false(@fs.exists(dir + "/invalid"))
}

///|
test "signed PCM limits and extensible subformat validation" {
  for width in 1..<5 {
    let f : Format = {
      channels: 1,
      rate: 48000,
      stride: width,
      width,
      float: false,
    }
    let min = Bytes::makei(width, i => {
      if i == width - 1 && width > 1 {
        b'\x80'
      } else {
        b'\x00'
      }
    })
    assert_eq(decode(min, 0, f), -1.0)
    let max = Bytes::makei(width, i => {
      if i == width - 1 && width > 1 {
        b'\x7f'
      } else {
        b'\xff'
      }
    })
    assert_true(decode(max, 0, f) > 0.99 && decode(max, 0, f) < 1.0)
  }
  let b = Buffer()
  b.write_int_le(0x1fffe)
  b.write_int_le(48000)
  b.write_int_le(192000)
  b.write_int_le(0x200004)
  b.write_int_le(0x200016)
  b.write_int_le(4)
  b.write_int_le(1)
  b.write_bytesview(b"\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71")
  let bytes = b.to_bytes()
  assert_eq(parse_format(bytes, 0L).width, 4)
  let bad = bytes.to_array()
  bad[39] = b'\x00'
  assert_true(
    (Some(parse_format(Bytes::from_array(bad[:]), 0L)) catch { _ => None })
    is None,
  )
}

///|
/// Mono 24-bit RF64 with the given ds64 length and sample count.
fn small_rf64(pcm : Bytes, length : Int64, frames : Int64) -> Bytes {
  let b = Buffer()
  b.write_bytesview(b"RF64\xff\xff\xff\xffWAVEds64")
  b.write_int_le(28)
  b.write_int64_le((96 + pcm.length()).to_int64())
  b.write_int64_le(length)
  b.write_int64_le(frames)
  b.write_int_le(0)
  b.write_bytesview(format_chunk(0xfffe, 1, 24)[:])
  b.write_bytesview(b"data\xff\xff\xff\xff")
  b.write_bytesview(pcm)
  b.to_bytes()
}

///|
async test "a pad byte counted in ds64 is dropped only when the sample count proves it" {
  let dir = @fs.tmpdir(prefix="pad")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in.wav"
  // Three frames with a pad byte of 0x80, which must never reach a sample.
  let pcm = b"\x00\x00\x40\x00\x00\xe0\x00\x00\x20\x80"
  for length in [9L, 10L] {
    @fs.write_binary(path, small_rf64(pcm, length, 3L))
    let index = load_wav(path)
    assert_eq(index.frames, 3)
    let peak = index.query(0, 3, 1)[0].peaks[0]
    assert_eq((peak.low, peak.high), (-0.25, 0.5))
  }
  for (length, frames) in [(10L, 0L), (10L, 2L), (10L, 4L), (9L, 2L), (8L, 3L)] {
    @fs.write_binary(path, small_rf64(pcm, length, frames))
    assert_true((Some(load_wav(path)) catch { _ => None }) is None)
  }
}
