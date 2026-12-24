///|
test "BBC stereo byte order, signed limits and exact round trips" {
  let b = @peaktiles.PeakBuilder::new(48000, 2)
  b.push([-1.0, -0.5, 1.0, 0.5][:])
  for bits in [8, 16] {
    let w = @peaktiles.Waveform::from_index(b.finish(), bits)
    let raw = w.binary()
    if bits == 8 {
      assert_true(raw[24:] == b"\x80\x7f\xc0\x40")
    } else {
      assert_true(raw[24:] == b"\x00\x80\xff\x7f\x00\xc0\x00\x40")
    }
    let parsed = @peaktiles.Waveform::parse_binary(raw)
    assert_eq(parsed.pixel(0, 1).low, -0.5)
    assert_eq(@peaktiles.Waveform::parse_json(parsed.json()).binary(), raw)
    for size in 0..<raw.length() {
      assert_true(
        (Some(@peaktiles.Waveform::parse_binary(raw[:size].to_owned())) catch {
          _ => None
        })
        is None,
      )
    }
  }
}

///|
test "BBC rejects extension fields, duplicate keys and illegal pairs" {
  let prefix = "{\"version\":2,\"channels\":1,\"sample_rate\":8000,\"samples_per_pixel\":5,\"bits\":8,\"length\":1,\"data\":"
  for
    tail in [
      "[0,0],\"foo\":1}", "[0,0],\"bits\":8}", "[0.5,1]}", "[1,0]}", "[-129,0]}",
      "[1]}",
    ] {
    assert_true(
      (Some(@peaktiles.Waveform::parse_json(prefix + tail)) catch { _ => None })
      is None,
    )
  }
}
