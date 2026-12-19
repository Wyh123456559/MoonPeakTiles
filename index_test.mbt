///|
test "irregular partitions and windows agree with a direct PCM scan" {
  let pcm = Array::makei(2051 * 2, i => {
    (i * 139 % 983 - 491).to_double() / 512.0
  })
  let b = @peaktiles.PeakBuilder::new(48000, 2)
  b.push(pcm[:94])
  let snap = b.finish()
  let frozen = snap.encode()
  b.push(pcm[94:346])
  b.push(pcm[346:])
  assert_eq(frozen, snap.encode())
  let all = @peaktiles.PeakBuilder::new(48000, 2)
  all.push(pcm[:])
  let bytes = b.finish().encode()
  assert_eq(bytes, all.finish().encode())
  let idx = @peaktiles.PeakIndex::open(bytes)
  assert_eq(idx.encode(), bytes)
  for left in 0..<33 {
    for width in 1..<(34 - left) {
      let cols = idx.query(left * 64, 2051, width)
      assert_eq(cols.length(), width)
      let mut cursor = left * 64
      for col in cols {
        assert_eq(cursor, col.start)
        assert_true(col.end > cursor)
        for ch in 0..<2 {
          let mut low = 2.0
          let mut high = -2.0
          for frame in cursor..<col.end {
            let x = pcm[frame * 2 + ch]
            if x < low {
              low = x
            }
            if x > high {
              high = x
            }
          }
          assert_eq(col.peaks[ch].low, low)
          assert_eq(col.peaks[ch].high, high)
        }
        cursor = col.end
      }
      assert_eq(cursor, 2051)
    }
  }
}

///|
fn rejects(f : () -> Unit raise) -> Unit raise {
  f() catch {
    _ => return
  }
  fail("expected rejection")
}

///|
test "invalid push is atomic and a query error does not poison the index" {
  rejects(() => ignore(@peaktiles.PeakBuilder::new(0, 1)))
  rejects(() => ignore(@peaktiles.PeakBuilder::new(1, 9)))
  let b = @peaktiles.PeakBuilder::new(44100, 2)
  rejects(() => ignore(b.finish()))
  b.push([0.25, -0.25])
  rejects(() => b.push([1.0]))
  rejects(() => b.push([5.0, 0.0 / 0.0]))
  rejects(() => b.push([1.0 / 0.0, -4.0]))
  b.push([0.50, -0.50])
  let idx = b.finish()
  assert_eq(idx.frames, 2)
  rejects(() => ignore(idx.query(-64, 2, 1)))
  rejects(() => ignore(idx.query(0, 1, 1)))
  rejects(() => ignore(idx.query(0, 2, 2)))
  rejects(() => ignore(idx.query(0, 2, 0)))
  assert_eq(idx.query(0, 2, 1)[0].peaks[1].low, -0.5)
}

///|
test "reject every truncation, extension and one-bit corruption" {
  let b = @peaktiles.PeakBuilder::new(8000, 1)
  b.push(Array::make(65, -0.75)[:])
  let data = b.finish().encode()
  for i in 0..<data.length() {
    rejects(() => ignore(@peaktiles.PeakIndex::open(data[:i].to_owned())))
    let bad = data.to_array()
    bad[i] = bad[i] ^ b'\x01'
    rejects(() => ignore(@peaktiles.PeakIndex::open(Bytes::from_array(bad[:]))))
  }
  let extra = data.to_array()
  extra.push(b'\x00')
  rejects(() => ignore(@peaktiles.PeakIndex::open(Bytes::from_array(extra[:]))))
  let idx = @peaktiles.PeakIndex::open(data)
  assert_eq(idx.query(64, 65, 1)[0].peaks[0].high, -0.75)
}
