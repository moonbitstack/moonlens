// Deterministic sampling predicate and online evaluator hook.

///|
/// Deterministic hash-based trace sampling rule targeting `rate` in `[0.0, 1.0]`.
pub fn should_sample(trace_id : String, rate : Double) -> Bool {
  if rate <= 0.0 {
    return false
  }
  if rate >= 1.0 {
    return true
  }
  let mut h : UInt64 = 14695981039346656037UL
  for ch in trace_id {
    h = h ^ ch.to_int().to_uint64()
    h = h * 1099511628211UL
  }
  let bucket = (h % 10000UL).to_double() / 10000.0
  bucket < rate
}

///|
/// Online evaluator rule flagging sampled scores below `alert_threshold`.
pub(all) struct OnlineRule {
  name : String
  sample_rate : Double
  alert_threshold : Double
  scorer : (String) -> Double
}

///|
/// Evaluate a sampled trace output; returns `Some((score, alerted))` when
/// selected by `sample_rate`, or `None` when skipped.
pub fn OnlineRule::evaluate(
  self : OnlineRule,
  trace_id : String,
  output : String,
) -> (Double, Bool)? {
  if !should_sample(trace_id, self.sample_rate) {
    return None
  }
  let score = (self.scorer)(output)
  Some((score, score < self.alert_threshold))
}
