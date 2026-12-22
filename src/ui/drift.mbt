// Population Stability Index (PSI) and Jensen-Shannon divergence drift checks.

///|
fn normalize_hist(counts : ArrayView[Double]) -> Array[Double] {
  let eps = 1.0e-9
  let mut total = 0.0
  for v in counts {
    total = total + (if v > 0.0 { v } else { 0.0 }) + eps
  }
  if total <= 0.0 {
    return Array::make(counts.length(), 0.0)
  }
  counts.map(v => ((if v > 0.0 { v } else { 0.0 }) + eps) / total)
}

///|
/// Population Stability Index (PSI) measuring shift between baseline and current
/// bucket counts. Values `< 0.1` indicate stability; `>= 0.25` indicate drift.
pub fn drift_psi(
  baseline : ArrayView[Double],
  current : ArrayView[Double],
) -> Double {
  let m = if baseline.length() < current.length() {
    baseline.length()
  } else {
    current.length()
  }
  if m == 0 {
    return 0.0
  }
  let p = normalize_hist(baseline[:m])
  let q = normalize_hist(current[:m])
  let mut psi = 0.0
  for i = 0; i < m; i = i + 1 {
    psi = psi + (q[i] - p[i]) * @math.ln(q[i] / p[i])
  }
  psi
}

///|
/// Symmetric Jensen-Shannon divergence in `[0.0, ln(2)]`.
pub fn jensen_shannon(
  baseline : ArrayView[Double],
  current : ArrayView[Double],
) -> Double {
  let m = if baseline.length() < current.length() {
    baseline.length()
  } else {
    current.length()
  }
  if m == 0 {
    return 0.0
  }
  let p = normalize_hist(baseline[:m])
  let q = normalize_hist(current[:m])
  let mut kl_pm = 0.0
  let mut kl_qm = 0.0
  for i = 0; i < m; i = i + 1 {
    let mid = 0.5 * (p[i] + q[i])
    kl_pm = kl_pm + p[i] * @math.ln(p[i] / mid)
    kl_qm = kl_qm + q[i] * @math.ln(q[i] / mid)
  }
  0.5 * (kl_pm + kl_qm)
}

///|
/// Render baseline vs current distribution buckets as SVG via `@moonplot.svg`.
pub fn render_drift_svg(
  labels : ArrayView[String],
  baseline : ArrayView[Double],
  current : ArrayView[Double],
  width~ : Double = 720.0,
  height~ : Double = 360.0,
) -> String {
  let p = @moonplot.plot()
    .title("Distribution Drift (Baseline vs Current)")
    .geom_bar(labels.to_owned(), baseline.to_owned(), name="baseline")
    .geom_bar(labels.to_owned(), current.to_owned(), name="current")
  @moonplot.svg(p, width~, height~)
}
