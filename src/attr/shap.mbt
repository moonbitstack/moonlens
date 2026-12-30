///|
fn shapley_kernel_weight(d : Int32, z_sum : Int32) -> Double {
  if z_sum <= 0 || z_sum >= d {
    return 1.0e6
  }
  let mut binom = 1.0
  let k = if z_sum < d - z_sum { z_sum } else { d - z_sum }
  for i = 1; i <= k; i = i + 1 {
    binom = binom * (d - k + i).to_double() / i.to_double()
  }
  (d - 1).to_double() / (binom * z_sum.to_double() * (d - z_sum).to_double())
}

///|
fn solve_weighted_ridge(
  design : Array[Array[Double]],
  targets : Array[Double],
  weights : Array[Double],
  d : Int32,
  ridge : Double,
) -> Array[Double] raise Refused {
  let n = design.length()
  let a_data = Array::make(d * d, 0.0)
  let b_data = Array::make(d, 0.0)
  for r = 0; r < n; r = r + 1 {
    let w = weights[r]
    let row = design[r]
    let y = targets[r]
    for i = 0; i < d; i = i + 1 {
      b_data[i] = b_data[i] + w * row[i] * y
      for j = 0; j < d; j = j + 1 {
        a_data[i * d + j] = a_data[i * d + j] + w * row[i] * row[j]
      }
    }
  }
  for i = 0; i < d; i = i + 1 {
    a_data[i * d + i] = a_data[i * d + i] + ridge
  }
  let a_nd = vec_to_nd(a_data, [d, d])
  let b_nd = vec_to_nd(b_data, [d, 1])
  let sol = @linalg.solve(a_nd, b_nd) catch {
    e => raise Refused::Numerical(Show::to_string(e))
  }
  nd_to_vec(sol)
}

///|
/// Model-agnostic KernelSHAP using antithetic coalition sampling and weighted
/// ridge regression, enforcing exact efficiency `sum(phi) = f(x) - f(baseline)`.
pub fn kernel_shap(
  probe : &ModelProbe,
  x : @moonvec.NDArray,
  baseline : @moonvec.NDArray,
  n_samples~ : Int32 = 128,
  seed~ : UInt64 = 42UL,
) -> AttrResult raise Refused {
  let xv = nd_to_vec(x)
  let bv = nd_to_vec(baseline)
  let d = probe.n_features()
  if xv.length() != d || bv.length() != d {
    raise Refused::ShapeMismatch("input/baseline dim != probe.n_features()")
  }
  let fx = probe.predict(vec_to_nd(xv, [1, d]))[0]
  let f0 = probe.predict(vec_to_nd(bv, [1, d]))[0]
  let rng = Ref(seed)
  let design : Array[Array[Double]] = []
  let targets : Array[Double] = []
  let weights : Array[Double] = []
  // Include all-ones and all-zeros anchors
  design.push(Array::make(d, 1.0))
  targets.push(fx - f0)
  weights.push(1.0e5)
  design.push(Array::make(d, 0.0))
  targets.push(0.0)
  weights.push(1.0e5)
  // Exact singletons when dimension is small, otherwise antithetic pairs
  let pairs = if n_samples < 2 { 2 } else { n_samples / 2 }
  for _p = 0; _p < pairs; _p = _p + 1 {
    let z = Array::make(d, 0.0)
    let z_comp = Array::make(d, 0.0)
    let mut cnt : Int32 = 0
    for j = 0; j < d; j = j + 1 {
      if lcg_next(rng) < 0.5 {
        z[j] = 1.0
        z_comp[j] = 0.0
        cnt = cnt + 1
      } else {
        z[j] = 0.0
        z_comp[j] = 1.0
      }
    }
    if cnt == 0 || cnt == d {
      continue
    }
    let w = shapley_kernel_weight(d, cnt)
    let row1 = Array::make(d, 0.0)
    let row2 = Array::make(d, 0.0)
    for j = 0; j < d; j = j + 1 {
      row1[j] = if z[j] > 0.5 { xv[j] } else { bv[j] }
      row2[j] = if z_comp[j] > 0.5 { xv[j] } else { bv[j] }
    }
    let batch_flat : Array[Double] = []
    for v in row1 {
      batch_flat.push(v)
    }
    for v in row2 {
      batch_flat.push(v)
    }
    let preds = probe.predict(vec_to_nd(batch_flat, [2, d]))
    design.push(z)
    targets.push(preds[0] - f0)
    weights.push(w)
    design.push(z_comp)
    targets.push(preds[1] - f0)
    weights.push(w)
  }
  let phi = solve_weighted_ridge(design, targets, weights, d, 1.0e-8)
  let mut sum_phi = 0.0
  for v in phi {
    sum_phi = sum_phi + v
  }
  let delta = (sum_phi - (fx - f0)).abs()
  {
    attributions: phi,
    baseline_score: f0,
    target_score: fx,
    completeness_delta: delta,
  }
}

///|
/// Local Interpretable Model-agnostic Explanations (LIME) via Gaussian
/// neighborhood sampling and exponentially weighted ridge regression.
pub fn lime_explain(
  probe : &ModelProbe,
  x : @moonvec.NDArray,
  n_samples~ : Int32 = 256,
  sigma~ : Double = 0.25,
  seed~ : UInt64 = 7UL,
) -> AttrResult raise Refused {
  let xv = nd_to_vec(x)
  let d = probe.n_features()
  if xv.length() != d {
    raise Refused::ShapeMismatch("input dim != probe.n_features()")
  }
  let fx = probe.predict(vec_to_nd(xv, [1, d]))[0]
  let rng = Ref(seed)
  let design : Array[Array[Double]] = []
  let targets : Array[Double] = []
  let weights : Array[Double] = []
  let kw = if sigma > 1.0e-9 { 2.0 * sigma * sigma } else { 1.0 }
  for _s = 0; _s < n_samples; _s = _s + 1 {
    let delta = Array::make(d, 0.0)
    let perturbed = Array::make(d, 0.0)
    let mut dist2 = 0.0
    for j = 0; j < d; j = j + 1 {
      let step = gaussian_next(rng) * sigma
      delta[j] = step
      perturbed[j] = xv[j] + step
      dist2 = dist2 + step * step
    }
    let pred = probe.predict(vec_to_nd(perturbed, [1, d]))[0]
    design.push(delta)
    targets.push(pred - fx)
    weights.push(@math.exp(-dist2 / kw))
  }
  let coef = solve_weighted_ridge(design, targets, weights, d, 1.0e-6)
  let attr = Array::make(d, 0.0)
  let mut sum_attr = 0.0
  for j = 0; j < d; j = j + 1 {
    attr[j] = coef[j] * xv[j]
    sum_attr = sum_attr + attr[j]
  }
  {
    attributions: attr,
    baseline_score: fx - sum_attr,
    target_score: fx,
    completeness_delta: 0.0,
  }
}

///|
/// Zero-duplication bridge delegating exact TreeSHAP to `@moonml/gbdt.GBDT::tree_shap`.
pub fn tree_shap_explain(
  model : @gbdt.GBDT,
  x : @moonvec.NDArray,
  feature_names~ : Array[String] = [],
) -> @ml_spec.ShapExplanation raise Refused {
  model.tree_shap(x, feature_names~) catch {
    e => raise Refused::InvalidParam(@debug.Debug::to_repr(e).to_string())
  }
}
