///|
test "BBC numbers preserve decimal integrality before narrowing" {
  let base = "{\"version\":2,\"channels\":1,\"sample_rate\":44100,\"samples_per_pixel\":64,\"length\":1,\"bits\":8,\"data\":[-128,127]}"
  let expected = @peaktiles.Waveform::parse_json(base).binary()
  for
    (old, new) in [
      ("[-128,127]", "[-128,1.0000000000000001]"),
      ("[-128,127]", "[-128,1e-400]"),
      ("[-128,127]", "[-128,127.000000000000001]"),
      ("[-128,127]", "[-128.000000000000001,127]"),
      ("[-128,127]", "[-128,-1e-9999999999999999999999]"),
      ("[-128,127]", "[-128,1e+9999999999999999999999]"),
      ("44100", "2147483647.00000000001"),
      ("44100", "2147483648"),
      ("44100", "440999999999999999999e-16"),
      ("\"version\":2", "\"version\":2.00000000000000001"),
      ("\"channels\":1", "\"channels\":1.00000000000000001"),
      ("\"bits\":8", "\"bits\":7.9999999999999999999"),
      ("64", "64.000000000000000001"),
      ("\"length\":1", "\"length\":1.0000000000000001"),
    ] {
    let bad = base.replace_all(old~, new~)
    guard (Some(@peaktiles.Waveform::parse_json(bad)) catch { _ => None })
      is None else {
      fail("accepted \{bad}")
    }
  }
  for
    (old, new) in [
      ("[-128,127]", "[-1.2800E+2,12700e-2]"),
      ("44100", "0.0044100e+000007"),
      ("44100", "441" + "0".repeat(400) + "e-398"),
      ("\"channels\":1", "\"channels\":1.0000000000000000"),
    ] {
    assert_eq(
      @peaktiles.Waveform::parse_json(base.replace_all(old~, new~)).binary(),
      expected,
    )
  }
  let zero = base.replace_all(old="127]", new="-0e+999999999999999999999]")
  assert_eq(@peaktiles.Waveform::parse_json(zero).pixel(0, 0).high, 0.0)
  let max = base.replace_all(old="44100", new="21474836470e-1")
  assert_eq(@peaktiles.Waveform::parse_json(max).rate, 2147483647)
}
