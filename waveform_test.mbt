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

///|
test "BBC diagnostics identify the offending field, element or byte" {
  let good = "{\"version\":2,\"channels\":1,\"sample_rate\":8000,\"samples_per_pixel\":64,\"bits\":8,\"length\":1,\"data\":[-5,3]}"
  for
    (old, replacement, expected) in [
      ("\"channels\":1,", "", "missing field channels"),
      ("\"channels\":1", "\"channels\":null", "channels: expected"),
      ("\"channels\":1", "\"channels\":0", "channels: expected 1..8"),
      ("\"channels\":1", "\"channels\":\"1\"", "channels: expected"),
      ("\"bits\":8", "\"bits\":8,\"ext\":0", "unknown field \"ext\""),
      ("8000", "0", "sample_rate:"),
      ("64", "-1", "samples_per_pixel:"),
      ("\"bits\":8", "\"bits\":32", "bits:"),
      ("\"length\":1", "\"length\":2000001", "length:"),
      ("[-5,3]", "null", "data: expected an array"),
      ("[-5,3]", "[0]", "data: expected 2"),
      ("[-5,3]", "[-5,null]", "data[1]"),
      ("[-5,3]", "[-129,3]", "data[0]"),
      ("[-5,3]", "[4,3]", "data[1]: maximum"),
    ] {
    let msg = try {
      ignore(
        @peaktiles.Waveform::parse_json(good.replace_all(old~, new=replacement)),
      )
      ""
    } catch {
      e => e.to_string()
    }
    assert_true(msg.contains(expected))
  }
  let bytes = @peaktiles.Waveform::parse_json(good).binary().to_array()
  bytes[20] = 4
  let msg = try {
    ignore(@peaktiles.Waveform::parse_binary(Bytes::from_array(bytes[:])))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(msg.contains("data[1] at byte 21"))
}

///|
test "BBC version 1 mono files round trip without a channel field" {
  // Header fields from DataFormat.md: version, flags, rate, step, length.
  let low = b"\x01\x00\x00\x00\x01\x00\x00\x00\x40\x1f\x00\x00\x00\x01\x00\x00\x02\x00\x00\x00\x80\x7f\xfe\x02"
  let high = b"\x01\x00\x00\x00\x00\x00\x00\x00\x40\x1f\x00\x00\x00\x01\x00\x00\x01\x00\x00\x00\x00\x80\xff\x7f"
  for raw in [low, high] {
    let w = @peaktiles.Waveform::parse_binary(raw)
    assert_eq((w.rate, w.channels, w.step), (8000, 1, 256))
    assert_eq(w.pixel(0, 0).low, -1.0)
    assert_eq(w.binary(), raw)
    let text = w.json()
    assert_eq(@peaktiles.Waveform::parse_json(text).binary(), raw)
    let old = text.replace_all(
      old="\"version\":2,\"channels\":1",
      new="\"version\":1",
    )
    assert_true(old != text)
    assert_eq(@peaktiles.Waveform::parse_json(old).binary(), raw)
    for size in 0..<raw.length() {
      let part = raw[:size].to_owned()
      assert_true(
        (Some(@peaktiles.Waveform::parse_binary(part)) catch { _ => None })
        is None,
      )
    }
  }
  // The same samples under a version 2 header describe the same waveform.
  let v2 = b"\x02" +
    low[1:20].to_owned() +
    b"\x01\x00\x00\x00" +
    low[20:].to_owned()
  assert_eq(@peaktiles.Waveform::parse_binary(v2).binary(), low)
  let stereo = "{\"version\":1,\"channels\":2,\"sample_rate\":8000,\"samples_per_pixel\":64,\"bits\":8,\"length\":1,\"data\":[0,0,0,0]}"
  for
    bad in [
      stereo,
      stereo.replace_all(old="\"version\":1", new="\"version\":3"),
    ] {
    assert_true(
      (Some(@peaktiles.Waveform::parse_json(bad)) catch { _ => None }) is None,
    )
  }
}
