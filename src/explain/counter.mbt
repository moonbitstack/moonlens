///|
/// Constraints and targets for Diverse Counterfactual Explanations (`DiCE`).
#derive(Eq, @debug.Debug)
pub(all) struct DiceConfig {
  k : Int32
  immutable_mask : Array[Bool]
  lower : Array[Double]
  upper : Array[Double]
  target_val : Double
  margin : Double
}

///|
/// Generated diverse counterfactual set paired with DPP determinant diversity.
#derive(Eq, @debug.Debug)
pub(all) struct DiceResult {
  samples : Array[Array[Double]]
  predictions : Array[Double]
  dpp_diversity : Double
  valid_count : Int32
}

///|
/// Compute RBF Determinantal Point Process (DPP) diversity score `det(K)`
/// using `@moonvec/linalg.det`.
pub fn dpp_diversity(
  samples : Array[Array[Double]],
  sigma~ : Double = 1.0,
) -> Double {
  let k = samples.length()
  if k <= 1 {
    return if k == 1 { 1.0 } else { 0.0 }
  }
  let denom = if sigma > 1.0e-9 { 2.0 * sigma * sigma } else { 1.0 }
  let mat = Array::make(k * k, 0.0)
  for i = 0; i < k; i = i + 1 {
    for j = 0; j < k; j = j + 1 {
      let mut dist2 = 0.0
      for d = 0; d < samples[i].length(); d = d + 1 {
        let diff = samples[i][d] - samples[j][d]
        dist2 = dist2 + diff * diff
      }
      mat[i * k + j] = @math.exp(-dist2 / denom) +
        (if i == j { 1.0e-6 } else { 0.0 })
    }
  }
  let nd = @moonvec.from_doubles(mat, [k, k]) catch { _ => return 0.0 }
  let det_val = @linalg.det(nd) catch { _ => return 0.0 }
  if det_val < 0.0 {
    0.0
  } else {
    det_val
  }
}

///|
/// Generate `k` diverse feasible counterfactuals for a linear model
/// `f(x) = w · x + b >= target_val` using `@moonopt.solve` with exact box and
/// immutable-feature constraints.
pub fn generate_dice(
  x : ArrayView[Double],
  weights : ArrayView[Double],
  bias : Double,
  cfg : DiceConfig,
) -> DiceResult raise Refused {
  let d = x.length()
  if d == 0 ||
    weights.length() != d ||
    cfg.immutable_mask.length() != d ||
    cfg.lower.length() != d ||
    cfg.upper.length() != d {
    raise Refused::ShapeMismatch("DiCE dimension mismatch")
  }
  let samples : Array[Array[Double]] = []
  let preds : Array[Double] = []
  let mut valid : Int32 = 0
  let mutable_idx : Array[Int32] = []
  for j = 0; j < d; j = j + 1 {
    if !cfg.immutable_mask[j] {
      mutable_idx.push(j)
    }
  }
  let num_k = if cfg.k < 1 { 1 } else { cfg.k }
  for slot = 0; slot < num_k; slot = slot + 1 {
    let model = @opt_spec.OptModel::new(sense=@opt_spec.Sense::Minimize)
    let vars : Array[Int32] = []
    let fav = if mutable_idx.is_empty() {
      -1
    } else {
      mutable_idx[slot % mutable_idx.length()]
    }
    for j = 0; j < d; j = j + 1 {
      let (lo, hi) = if cfg.immutable_mask[j] {
        (x[j], x[j])
      } else {
        (cfg.lower[j], cfg.upper[j])
      }
      let vid = model.add_var("x_\{j}", lo, hi)
      vars.push(vid)
      // Encourage proximity to x while diversifying across mutable features
      let tilt = if cfg.immutable_mask[j] {
        0.0
      } else if j == fav {
        -0.15
      } else {
        0.05
      }
      model.set_obj_coeff(
        vid,
        (if weights[j] >= 0.0 { 1.0 } else { -1.0 }) + tilt,
      )
    }
    let terms : Array[(Int32, Double)] = []
    for j = 0; j < d; j = j + 1 {
      terms.push((vars[j], weights[j]))
    }
    model.add_constraint(
      "target_flip",
      terms,
      @opt_spec.RelOp::Ge,
      cfg.target_val + cfg.margin - bias,
    )
    let res = @moonopt.solve(model)
    if res.status is @opt_spec.OptStatus::Optimal {
      let cf = res.x.copy()
      // Hard-enforce immutability against solver rounding
      for j = 0; j < d; j = j + 1 {
        if cfg.immutable_mask[j] {
          cf[j] = x[j]
        }
      }
      let mut score = bias
      for j = 0; j < d; j = j + 1 {
        score = score + weights[j] * cf[j]
      }
      samples.push(cf)
      preds.push(score)
      if score >= cfg.target_val {
        valid = valid + 1
      }
    }
  }
  {
    samples,
    predictions: preds,
    dpp_diversity: dpp_diversity(samples),
    valid_count: valid,
  }
}
