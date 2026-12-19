///|
async test "paged windows agree with MPT1 across odd page and channel boundaries" {
  let dir = @fs.tmpdir(prefix="peaktiles")
  defer @fs.remove(dir, recursive=true)
  let dest = dir + "/test.mpt2"
  let b = @pt.PeakBuilder::new(44100, 2)
  b.push(Array::makei(100008, i => (i * 71 % 233 - 120).to_double())[:])
  let index = b.finish()
  pack(index, dest)
  let r = Reader::open(dest)
  defer r.close()
  r.verify()
  for
    (left, right, w) in [
      (0, 50004, 1),
      (0, 50004, 621),
      (16320, 32832, 258),
      (49984, 50004, 1),
      (64, 49984, 15),
    ] {
    let actual = r.query(left.to_int64(), right.to_int64(), w)
    let expected = index.query(left, right, w)
    assert_eq(actual.length(), w)
    for i, col in actual {
      assert_eq(col.start, expected[i].start.to_int64())
      assert_eq(col.end, expected[i].end.to_int64())
      assert_eq(col.peaks, expected[i].peaks)
    }
  }
  let bad = @fs.read_binary(dest).to_array()
  bad[24] = bad[24] ^ b'\x01'
  let broken = dir + "/bad"
  @fs.write_binary(broken, Bytes::from_array(bad[:]))
  let other = Reader::open(broken)
  defer other.close()
  assert_true((Some(other.query(0L, 64L, 1)) catch { _ => None }) is None)
  assert_true((Some(other.verify()) catch { _ => None }) is None)
  assert_eq(other.query(16384L, 16448L, 1), r.query(16384L, 16448L, 1))
  assert_true((Some(other.query(1L, 64L, 1)) catch { _ => None }) is None)
  assert_true((Some(other.query(0L, 64L, 2)) catch { _ => None }) is None)
}

///|
async test "bad lengths and header checksums fail before any queries" {
  let dir = @fs.tmpdir(prefix="peaktiles")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/bad"
  let data = header(layout(1, 1, 1L))
  @fs.write_binary(path, data)
  assert_true((Some(Reader::open(path)) catch { _ => None }) is None)
  let bytes = data.to_array()
  bytes[5] = b'\x01'
  @fs.write_binary(path, Bytes::from_array(bytes[:]))
  assert_true((Some(Reader::open(path)) catch { _ => None }) is None)
}
