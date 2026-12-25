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

///|
/// Monitor online evaluation score drift against a `baseline` distribution via
/// `moonstat` PSI and two-sample Kolmogorov-Smirnov test, returning
/// `(psi_value, ks_p_value, drifted)`.
pub fn detect_score_drift(
  baseline : ArrayView[Double],
  current : ArrayView[Double],
  alpha~ : Double = 0.05,
  bins~ : Int32 = 10,
) -> (Double, Double, Bool) raise @stat_spec.Refused {
  let psi_val = @moonstat.psi(baseline, current, bins~)
  let ks = @moonstat.ks_2samp(baseline, current)
  (psi_val, ks.p_value, ks.p_value < alpha || psi_val > 0.25)
}

///|
/// Cluster production query/trace embedding vectors into density clusters via
/// `moonml/cluster.DBSCAN`.
pub fn cluster_trace_embeddings(
  embeddings : Array[Array[Double]],
  eps~ : Double = 0.5,
  min_samples~ : Int32 = 2,
) -> Array[Int32] raise @ml_spec.Refused {
  if embeddings.is_empty() {
    return []
  }
  let mat = @ml_spec.matrix_from_rows(embeddings)
  let model = @cluster.DBSCAN::new(eps~, min_samples~)
  model.fit_predict(mat)
}
