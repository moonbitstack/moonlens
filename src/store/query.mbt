// Latency percentiles (P50/P95/P99) and session token aggregation queries.

///|
/// Compute `(p50, p95, p99)` duration percentiles (in milliseconds) over a slice
/// of [`WaterfallRow`] entries using nearest-rank interpolation.
pub fn latency_percentiles(
  rows : ArrayView[WaterfallRow],
) -> (Double, Double, Double) {
  let n = rows.length()
  if n == 0 {
    return (0.0, 0.0, 0.0)
  }
  let durs = rows.map(r => r.duration_ms)
  durs.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
  let rank = fn(p : Double) -> Double {
    let idx = (p * (n - 1).to_double()).round().to_int()
    let clamped = if idx < 0 { 0 } else if idx >= n { n - 1 } else { idx }
    durs[clamped]
  }
  (rank(0.50), rank(0.95), rank(0.99))
}

///|
/// Aggregate total token usage grouped by `trace_id` across `spans`.
pub fn trace_token_totals(spans : ArrayView[SpanRecord]) -> Map[String, Int32] {
  let totals : Map[String, Int32] = Map([])
  for s in spans {
    let cur = totals.get(s.trace_id).unwrap_or(0)
    totals.set(s.trace_id, cur + s.tokens)
  }
  totals
}
