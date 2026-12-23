///|
async test "public errors locate a bad sample in the second stereo frame" {
  let dir = @fs.tmpdir(prefix="diagnostic")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/audio.wav"
  let data = Buffer()
  data.write_bytesview(b"RIFF")
  data.write_int_le(52)
  data.write_bytesview(b"WAVEfmt ")
  data.write_int_le(16)
  data.write_int_le(0x20003)
  data.write_int_le(8000)
  data.write_int_le(64000)
  data.write_int_le(0x200008)
  data.write_bytesview(b"data")
  data.write_int_le(16)
  data.write_int64_le(0L)
  data.write_int_le(0)
  data.write_int_le(0x7fc00000)
  @fs.write_binary(path, data.to_bytes())
  let result = Ok(@disk.load_wav(path)) catch { e => Err(e) }
  guard result
    is Err(@disk.NonFinite(path=p, segment=1, frame=1L, channel=2, offset=56L)) else {
    fail("expected sample coordinates")
  }
  assert_eq(p, path)
  let corrected = data.to_bytes().to_array()
  for i in 56..<60 {
    corrected[i] = b'\x00'
  }
  @fs.write_binary(path, Bytes::from_array(corrected[:]))
  let index = @disk.load_wav(path)
  let output = dir + "/audio.mpt"
  @disk.save(index, output)
  assert_eq(@fs.read_binary(output), index.encode())
  assert_true((Some(@disk.save(index, output)) catch { _ => None }) is None)
  assert_eq(@fs.read_binary(output), index.encode())
}
