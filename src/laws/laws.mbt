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

///|
/// TopK SAE exact sparsity bound: active latent count is <= min(k, d_sae).
pub fn law_topk_sae_l0_bounded(
  l0 : Int32,
  k : Int32,
  d_sae : Int32,
) -> Bool where {
  proof_require: k >= 0 && d_sae >= 0 && l0 >= 0 && l0 <= k && l0 <= d_sae,
  proof_ensure: res => res,
} {
  l0 <= k && l0 <= d_sae
}

///|
/// Integrated Gradients completeness residual is identically zero on a single
/// linear feature `w * x + b`.
pub fn law_ig_linear_zero_residual(
  w : Int32,
  x : Int32,
  x0 : Int32,
  b : Int32,
) -> Int32 where {
  proof_require: w >= -1000 &&
  w <= 1000 &&
  x >= -1000 &&
  x <= 1000 &&
  x0 >= -1000 &&
  x0 <= 1000 &&
  b >= -1000 &&
  b <= 1000,
  proof_ensure: r => r == 0,
} {
  let ig = w * (x - x0)
  let delta_f = w * x + b - (w * x0 + b)
  ig - delta_f
}

///|
/// Bounded ring store eviction keeps retained trace count <= capacity.
pub fn law_ring_eviction_bounded(
  current : Int32,
  cap : Int32,
) -> Int32 where {
  proof_require: cap >= 1 && current >= 0 && current <= cap,
  proof_ensure: next => next >= 1 && next <= cap,
} {
  if current >= cap {
    cap
  } else {
    current + 1
  }
}

///|
/// Atomic whole-trace eviction never increases total retained span count.
pub fn law_ring_eviction_no_orphans(
  total_spans : Int32,
  evicted_spans : Int32,
) -> Int32 where {
  proof_require: total_spans >= 0 &&
  evicted_spans >= 0 &&
  evicted_spans <= total_spans,
  proof_ensure: rem => rem >= 0 && rem <= total_spans,
} {
  total_spans - evicted_spans
}

///|
/// KernelSHAP efficiency identity: baseline + sum_attributions == target when balanced.
pub fn law_shap_efficiency_balanced(
  baseline : Int32,
  phi1 : Int32,
  phi2 : Int32,
  target : Int32,
) -> Bool where {
  proof_require: baseline >= -10000 &&
  baseline <= 10000 &&
  phi1 >= -10000 &&
  phi1 <= 10000 &&
  phi2 >= -10000 &&
  phi2 <= 10000 &&
  target == baseline + phi1 + phi2,
  proof_ensure: res => res,
} {
  baseline + phi1 + phi2 == target
}

///|
/// Clamped steering hook output always stays inside `[lo, hi]`.
pub fn law_steer_clamp_bounded(
  v : Int32,
  lo : Int32,
  hi : Int32,
) -> Int32 where {
  proof_require: lo <= hi,
  proof_ensure: out => out >= lo && out <= hi,
} {
  if v < lo {
    lo
  } else if v > hi {
    hi
  } else {
    v
  }
}

///|
/// Attention flow max-flow value is bounded by total source capacity.
pub fn law_attention_flow_bounded(
  flow : Int32,
  cap : Int32,
) -> Bool where {
  proof_require: cap >= 0 && flow >= 0 && flow <= cap,
  proof_ensure: res => res,
} {
  flow >= 0 && flow <= cap
}

///|
/// DiCE immutable feature constraint preserves exact original value.
pub fn law_dice_immutable_preserved(
  orig : Int32,
  cf : Int32,
  immutable : Bool,
) -> Int32 where {
  proof_ensure: out => !immutable || out == orig,
} {
  if immutable {
    orig
  } else {
    cf
  }
}
