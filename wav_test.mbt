///|
/// Stereo 16-bit RIFF at 8000 Hz. `open` leaves the sizes at -1 like a pipe.
fn stereo(samples : Array[Int32], open~ : Bool = false) -> Bytes {
  let n = samples.length() * 2
  let b = Buffer()
  b.write_bytesview(b"RIFF")
  b.write_int_le(if open { -1 } else { 36 + n })
  b.write_bytesview(b"WAVEfmt ")
  b.write_int_le(16)
  b.write_int_le(0x20001)
  b.write_int_le(8000)
  b.write_int_le(32000)
  b.write_int_le(0x100004)
  b.write_bytesview(b"data")
  b.write_int_le(if open { -1 } else { n })
  for x in samples {
    b.write_byte(x.to_byte())
    b.write_byte((x >> 8).to_byte())
  }
  b.to_bytes()
}

///|
test "a WAV held in memory gives the same index as its samples" {
  // 40000 frames span three 64 KiB blocks.
  let samples = Array::makei(80000, i => i * 7919 % 65536 - 32768)
  let builder = @peaktiles.PeakBuilder::new(8000, 2)
  builder.push(samples.map(x => x.to_double() / 32768.0)[:])
  let expected = builder.finish().encode()
  assert_eq(@peaktiles.PeakIndex::from_wav(stereo(samples)).encode(), expected)
  assert_eq(
    @peaktiles.PeakIndex::from_wav(stereo(samples, open=true)).encode(),
    expected,
  )
}

///|
test "the reader asks for the header, then for whole frames in order" {
  let file = stereo(Array::makei(40000, i => i - 20000))
  let reader = @peaktiles.WavReader::new(file.length().to_int64())
  let ranges = []
  let mut count = 0
  while reader.wants() is Some((at, n)) {
    assert_eq(reader.info() is Some(_), at >= 44L)
    ranges.push((at, n))
    let samples = reader.feed(file[at.to_int():at.to_int() + n].to_owned())
    count += samples.length()
  }
  assert_eq(ranges, [
    (0L, 12),
    (12L, 8),
    (20L, 16),
    (36L, 8),
    (44L, 65536),
    (65580L, 14464),
  ])
  assert_eq(count, 40000)
  guard reader.info() is Some(info) else { fail("missing properties") }
  assert_eq((info.rate, info.channels, info.frames), (8000, 2, 20000L))
}

///|
test "malformed files and wrong ranges report their position" {
  let file = stereo([1, 2, 3, 4])
  let message = bytes => {
    let result = Ok(@peaktiles.PeakIndex::from_wav(bytes)) catch { e => Err(e) }
    match result {
      Err(@peaktiles.Malformed(..) as e) => "\{e}"
      _ => fail("expected a WAV error")
    }
  }
  inspect(message(b"RIFF"), content="byte 0: too short for a WAV header")
  inspect(
    message(b"fLaC" + file[4:].to_owned()),
    content="byte 0: expected a RIFF or RF64 WAVE file",
  )
  inspect(
    message(file[:50].to_owned()),
    content="byte 4: RIFF header declares 52 bytes but the file has 50",
  )
  let reader = @peaktiles.WavReader::new(file.length().to_int64())
  let short = Ok(reader.feed(file[:4].to_owned())) catch { e => Err(e) }
  guard short is Err(e) else { fail("accepted a short range") }
  inspect(e, content="byte 0: expected 12 bytes, got 4")
}

///|
/// Mono RIFF with integer samples of `bits` valid bits in whole bytes.
fn mono(bits : Int32, data : Bytes) -> Bytes {
  let width = (bits + 7) / 8
  let b = Buffer()
  b.write_bytesview(b"RIFF")
  b.write_int_le(36 + data.length())
  b.write_bytesview(b"WAVEfmt ")
  b.write_int_le(16)
  b.write_int_le(0x10001)
  b.write_int_le(8000)
  b.write_int_le(8000 * width)
  b.write_int_le((bits << 16) | width)
  b.write_bytesview(b"data")
  b.write_int_le(data.length())
  b.write_bytesview(data)
  b.to_bytes()
}

///|
test "odd bit depths are left-justified in whole bytes" {
  let peak = (bits, data) => {
    let index = @peaktiles.PeakIndex::from_wav(mono(bits, data))
    let peak = index.query(0, index.frames, 1)[0].peaks[0]
    (peak.low, peak.high)
  }
  // -1 and the largest value of each depth. Up to 8 bits are unsigned.
  assert_eq(peak(5, b"\x00\xf8"), (-1.0, 15.0 / 16.0))
  assert_eq(peak(12, b"\x00\x80\xf0\x7f"), (-1.0, 2047.0 / 2048.0))
  assert_eq(peak(20, b"\x00\x00\x80\xf0\xff\x7f"), (-1.0, 524287.0 / 524288.0))
  assert_eq(peak(24, b"\x00\x00\x80\xf0\xff\x7f"), (-1.0, 524287.0 / 524288.0))
  for bits in [0, 33, 64] {
    let result = Ok(peak(bits, Bytes::make(8, 0))) catch { e => Err(e) }
    guard result is Err(e) && "\{e}".contains("with \{bits} bits") else {
      fail("accepted \{bits} bits")
    }
  }
}
