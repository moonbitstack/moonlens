// Waterfall reconstruction, training metric summaries, latency percentiles, and token aggregation.

///|
/// Build nested span waterfall rows with offset_ms, duration_ms, and critical-path share.
pub fn build_waterfall(
  spans : ArrayView[SpanRecord],
) -> (Array[WaterfallRow], Int32) {
  if spans.length() == 0 {
    return ([], 0)
  }
  let by_id : Map[String, SpanRecord] = Map([])
  let mut t0 = spans[0].start_ns
  let mut t1 = spans[0].end_ns
  let mut total_tokens : Int32 = 0
  for s in spans {
    by_id[s.span_id] = s
    if s.start_ns < t0 {
      t0 = s.start_ns
    }
    if s.end_ns > t1 {
      t1 = s.end_ns
    }
    total_tokens = total_tokens + s.tokens
  }
  let total_ms = (t1 - t0).to_double() / 1_000_000.0
  let rows : Array[WaterfallRow] = []
  for s in spans {
    let mut depth : Int32 = 0
    let mut cur = s.parent_span_id
    while cur != "" && by_id.contains(cur) && depth < 64 {
      depth = depth + 1
      cur = by_id.get(cur).unwrap().parent_span_id
    }
    let dur_ms = (s.end_ns - s.start_ns).to_double() / 1_000_000.0
    let off_ms = (s.start_ns - t0).to_double() / 1_000_000.0
    let share = if total_ms > 0.0 { dur_ms / total_ms } else { 0.0 }
    rows.push({
      span_id: s.span_id,
      parent_span_id: s.parent_span_id,
      name: s.name,
      depth,
      offset_ms: off_ms,
      duration_ms: dur_ms,
      share,
      tokens: s.tokens,
      status: s.status,
    })
  }
  (rows, total_tokens)
}

///|
/// Summarize a training/eval metric curve (min, max, last, and exponential moving average).
pub fn summarize_run(
  run_id : String,
  metric : String,
  points : ArrayView[MetricPoint],
  alpha~ : Double = 0.5,
) -> RunSummary raise Refused {
  if points.length() == 0 {
    raise Refused::NotFound("no points for \{run_id}/\{metric}")
  }
  let sorted : Array[MetricPoint] = []
  for p in points {
    sorted.push(p)
  }
  sorted.sort_by(fn(a, b) { a.step.compare(b.step) })
  let mut min_v = sorted[0].value
  let mut max_v = sorted[0].value
  let mut ema = sorted[0].value
  for i = 1; i < sorted.length(); i = i + 1 {
    let v = sorted[i].value
    if v < min_v {
      min_v = v
    }
    if v > max_v {
      max_v = v
    }
    ema = alpha * v + (1.0 - alpha) * ema
  }
  {
    run_id,
    metric,
    count: sorted.length(),
    min_val: min_v,
    max_val: max_v,
    last_val: sorted[sorted.length() - 1].value,
    ema,
  }
}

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
