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
