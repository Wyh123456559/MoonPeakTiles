///|
/// Expand a millisecond interval to whole bins, returning actual frame bounds.
pub async fn Reader::query_ms(
  self : Reader,
  start_ms : Int64,
  end_ms : Int64,
  width : Int32,
) -> Array[Window] {
  let rate = self.rate.to_int64()
  let duration = (self.frames * 1000L + rate - 1L) / rate
  guard start_ms >= 0L && start_ms < end_ms && end_ms <= duration else {
    fail("expected 0 <= start < end <= \{duration} milliseconds")
  }
  // Bound times before multiplication. Even the largest supported index fits.
  let left = start_ms * rate / 64000L * 64L
  let right = ((end_ms * rate + 63999L) / 64000L * 64L).min(self.frames)
  self.query(left, right, width)
}
