///|
fn chunk(id : Bytes, body : Bytes, pad~ : Bool = true) -> Bytes {
  let b = Buffer()
  b.write_bytesview(id)
  b.write_int_le(body.length())
  b.write_bytesview(body)
  if pad && body.length() % 2 == 1 {
    b.write_byte(b'\x00')
  }
  b.to_bytes()
}

///|
/// Tag 0xfffe selects the 40-byte extensible layout with PCM as subformat.
fn format_chunk(
  tag : Int32,
  channels : Int32,
  bits : Int32,
  valid~ : Int32 = bits,
) -> Bytes {
  let stride = channels * (bits / 8)
  let b = Buffer()
  b.write_int_le(tag | (channels << 16))
  b.write_int_le(8000)
  b.write_int_le(8000 * stride)
  b.write_int_le(stride | (bits << 16))
  if tag == 0xfffe {
    b.write_int_le(22 | (valid << 16))
    b.write_int_le(0)
    b.write_int_le(1)
    b.write_bytesview(b"\x00\x00\x10\x00\x80\x00\x00\xaa\x00\x38\x9b\x71")
  }
  chunk(b"fmt ", b.to_bytes())
}

///|
fn riff(chunks : Array[Bytes]) -> Bytes {
  let body = Buffer()
  body.write_bytesview(b"WAVE")
  for c in chunks {
    body.write_bytesview(c)
  }
  let b = Buffer()
  b.write_bytesview(b"RIFF")
  b.write_int_le(body.length())
  b.write_bytesview(body.to_bytes())
  b.to_bytes()
}

///|
async test "extensible RIFF keeps 24-bit scale, container width and channel order" {
  let dir = @fs.tmpdir(prefix="riff")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in.wav"
  let surround = Buffer()
  for i in 0..<12 {
    // Two frames of six channels, sample i holds (i - 6) / 8.
    surround.write_int_le((i - 6) << 28)
  }
  for
    (name, bytes, expected) in [
      (
        "24-bit stereo",
        riff([
          format_chunk(0xfffe, 2, 24),
          chunk(b"data", b"\x00\x00\x80\xff\xff\x7f\x00\x00\x40\x01\x00\x00"),
        ]),
        [(-1.0, 0.5), (1.0 / 8388608.0, 8388607.0 / 8388608.0)],
      ),
      (
        "24 valid bits in 32",
        riff([
          format_chunk(0xfffe, 1, 32, valid=24),
          chunk(b"data", b"\x00\x00\x00\x80\x00\xff\xff\x7f"),
        ]),
        [(-1.0, 8388607.0 / 8388608.0)],
      ),
      (
        "six channels",
        riff([format_chunk(0xfffe, 6, 32), chunk(b"data", surround.to_bytes())]),
        Array::makei(6, ch => ((ch - 6).to_double() / 8.0, ch.to_double() / 8.0)),
      ),
    ] {
    @fs.write_binary(path, bytes)
    let index = load_wav(path)
    let actual = index.query(0, index.frames, 1)[0].peaks.map(p => {
      (p.low, p.high)
    })
    guard actual == expected else { fail("\{name}: unexpected peaks") }
    let dest = dir + "/index"
    assert_eq(build_wav([path], dest), index.frames.to_int64())
    @fs.remove(dest)
  }
}

///|
async test "chunks around the audio are skipped, the final RIFF pad is optional" {
  let dir = @fs.tmpdir(prefix="riff")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in.wav"
  let list = chunk(b"LIST", b"INFOx")
  let fmt = format_chunk(1, 1, 8)
  for
    bytes in [
      riff([list, fmt, list, chunk(b"data", b"\x00\x80\xff"), list]),
      riff([fmt, chunk(b"data", b"\x00\x80\xff")]),
      riff([fmt, chunk(b"data", b"\x00\x80\xff", pad=false)]),
    ] {
    @fs.write_binary(path, bytes)
    let index = load_wav(path)
    assert_eq(index.frames, 3)
    let peak = index.query(0, 3, 1)[0].peaks[0]
    assert_eq((peak.low, peak.high), (-1.0, 127.0 / 128.0))
  }
}

///|
async test "malformed RIFF reports the byte of the offending chunk" {
  let dir = @fs.tmpdir(prefix="riff")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in.wav"
  let fmt = format_chunk(1, 2, 16)
  let data = chunk(b"data", b"\x00\x00\x00\x00")
  let good = riff([fmt, data])
  for
    (bytes, offset, text) in [
      (b"RIFF", 0L, "too short"),
      (b"RIFX" + good[4:].to_owned(), 0L, "expected a RIFF or RF64"),
      (good + b"\x00", 4L, "declares 48 bytes but the file has 49"),
      (riff([data, fmt]), 12L, "after fmt"),
      (riff([fmt, data, data]), 48L, "one data chunk"),
      (riff([fmt, fmt, data]), 36L, "repeated fmt"),
      (riff([fmt]), 36L, "missing fmt or data"),
      (riff([fmt, chunk(b"data", b"\x00\x00")]), 44L, "inside a frame"),
      (riff([fmt, chunk(b"data", b"")]), 44L, "no audio frames"),
      (riff([fmt, data, b"LIST"]), 48L, "truncated chunk header"),
      (riff([fmt, b"data\xff\xff\xff\xff"]), 36L, "beyond the end"),
      (riff([format_chunk(6, 1, 8), data]), 20L, "format 6 with 8 bits"),
      (riff([format_chunk(3, 1, 64), data]), 20L, "format 3 with 64 bits"),
      (riff([format_chunk(1, 9, 16), data]), 20L, "1..8 channels"),
    ] {
    @fs.write_binary(path, bytes)
    let result = Ok(load_wav(path)) catch { e => Err(e) }
    guard result is Err(InvalidInput(segment=1, offset=Some(at), reason~, ..)) else {
      fail("accepted input expected to fail with \{text}")
    }
    guard at == offset && reason.contains(text) else {
      fail("expected \{text} at \{offset}, got \{reason} at \{at}")
    }
  }
}

///|
/// The header of a file written to a pipe, where the sizes stay unknown.
fn open_sizes(chunks : Array[Bytes], pcm : Bytes, rf64~ : Bool) -> Bytes {
  let b = Buffer()
  b.write_bytesview(if rf64 { b"RF64" } else { b"RIFF" })
  b.write_int_le(-1)
  b.write_bytesview(b"WAVE")
  if rf64 {
    b.write_bytesview(chunk(b"ds64", Bytes::make(28, b'\x00')))
  }
  for c in chunks {
    b.write_bytesview(c)
  }
  b.write_bytesview(b"data")
  b.write_int_le(-1)
  b.write_bytesview(pcm)
  b.to_bytes()
}

///|
async test "audio written to a pipe extends to the end of the file" {
  let dir = @fs.tmpdir(prefix="riff")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/in.wav"
  let list = chunk(b"LIST", b"INFOx")
  // 201 frames of 24-bit mono give an odd length, which FFmpeg does not pad.
  let fmt = format_chunk(0xfffe, 1, 24)
  let pcm = Bytes::makei(603, i => (i * 89 % 251).to_byte())
  @fs.write_binary(path, riff([fmt, list, chunk(b"data", pcm)]))
  let expected = load_wav(path).encode()
  for rf64 in [false, true] {
    @fs.write_binary(path, open_sizes([fmt, list], pcm, rf64~))
    assert_eq(load_wav(path).encode(), expected)
    let dest = dir + "/index"
    assert_eq(build_wav([path, path], dest), 402L)
    @fs.remove(dest)
    let start = if rf64 { 118L } else { 82L }
    for
      (pcm, text) in [
        (pcm[:602].to_owned(), "inside a frame"),
        (b"", "no audio frames"),
      ] {
      @fs.write_binary(path, open_sizes([fmt, list], pcm, rf64~))
      let result = Ok(load_wav(path)) catch { e => Err(e) }
      guard result is Err(InvalidInput(offset=Some(at), reason~, ..)) &&
        at == start &&
        reason.contains(text) else {
        fail("expected \{text}")
      }
    }
  }
}
