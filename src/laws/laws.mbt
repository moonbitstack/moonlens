///|
/// Span duration is non-negative when end_ns >= start_ns.
pub fn law_span_duration_nonneg(
  start_ns : Int64,
  end_ns : Int64,
) -> Int64 where {
  proof_require: end_ns >= start_ns,
  proof_ensure: d => d >= 0L,
} {
  end_ns - start_ns
}

///|
/// Waterfall nesting depth is bounded by span count.
pub fn law_waterfall_depth_bounded(
  depth : Int32,
  span_count : Int32,
) -> Bool where {
  proof_require: span_count >= 0 && depth >= 0 && depth <= span_count,
  proof_ensure: res => res,
} {
  depth <= span_count
}

///|
/// Total token sum across two spans is non-negative.
pub fn law_token_sum_nonneg(
  a : Int32,
  b : Int32,
) -> Int32 where {
  proof_require: a >= 0 && b >= 0,
  proof_ensure: s => s >= a && s >= b,
} {
  a + b
}

///|
/// Metric step monotonically increases across training epochs.
pub fn law_metric_step_monotonic(
  prev : Int32,
  delta : Int32,
) -> Bool where {
  proof_require: prev >= 0 && delta >= 1,
  proof_ensure: res => res,
} {
  prev + delta > prev
}

///|
/// Eval comparison delta is antisymmetric: (cand - base) + (base - cand) == 0.
pub fn law_eval_delta_antisymmetric(
  cand_milli : Int32,
  base_milli : Int32,
) -> Int32 where {
  proof_ensure: r => r == 0,
} {
  cand_milli - base_milli + (base_milli - cand_milli)
}

///|
/// Percentile monotonicity: p50 <= p95 <= p99.
pub fn law_percentiles_ordered(
  p50 : Int32,
  p95 : Int32,
  p99 : Int32,
) -> Bool where {
  proof_require: p50 <= p95 && p95 <= p99,
  proof_ensure: res => res,
} {
  p50 <= p99
}

///|
/// Prompt registry version strictly increases after each commit.
pub fn law_version_monotonic(
  prev : Int32,
) -> Int32 where {
  proof_require: prev >= 0 && prev < 1000000,
  proof_ensure: next => next > prev,
} {
  prev + 1
}
