///|
async test "valid checksums cannot hide a stale reduction on an odd last page" {
  let dir = @fs.tmpdir(prefix="audit")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/p"
  let b = @pt.PeakBuilder::new(44100, 2)
  b.push(Array::make(65538, 0.25)[:])
  pack(b.finish(), path)
  let meta = layout(44100, 2, 32769L)
  let (off, _) = location(meta.levels[1], 1L, 2)
  let file = @fs.open(path, mode=ReadWrite)
  let fake : Array[@pt.Peak] = [
    { low: 0.25, high: 0.25, },
    { low: 0.0, high: 0.25, },
  ]
  file.at(off).write(encode_page(fake[:], off))
  file.close()
  let r = Reader::open(path)
  defer r.close()
  r.verify()
  assert_true((Some(r.audit()) catch { _ => None }) is None)
  ignore(recover(path, dir + "/fixed"))
  let restored = Reader::open(dir + "/fixed")
  defer restored.close()
  restored.audit()
}

///|
async test "single bin still gets page validation" {
  let dir = @fs.tmpdir(prefix="audit")
  defer @fs.remove(dir, recursive=true)
  let b = @pt.PeakBuilder::new(1, 1)
  b.push([0.5])
  pack(b.finish(), dir + "/p")
  let bad = @fs.read_binary(dir + "/p").to_array()
  bad[24] = bad[24] ^ b'\x01'
  @fs.write_binary(dir + "/bad", Bytes::from_array(bad[:]))
  let r = Reader::open(dir + "/bad")
  defer r.close()
  assert_true((Some(r.audit()) catch { _ => None }) is None)
}
