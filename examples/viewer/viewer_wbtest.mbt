///|
test "a narrow plot preserves opposite transients and the final partial pixel" {
  let b = @pt.PeakBuilder::new(8000, 1)
  let pcm = Array::make(129, 0.0)
  pcm[0] = 0.5
  pcm[128] = -1.0
  b.push(pcm[:])
  let w = @pt.Waveform::from_index(b.finish(), 16)
  assert_eq(draw(w, 0, 3, 0, 1), "M0.5 51V198")
  assert_true((Some(draw(w, 0, 3, 1, 1)) catch { _ => None }) is None)
}
