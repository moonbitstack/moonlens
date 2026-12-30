///|
/// Axiomatic Integrated Gradients along the straight-line path from `baseline`
/// to `x`, returning per-feature attributions and the completeness residual
/// `|sum(IG) - (F(x) - F(baseline))|`.
pub fn integrated_gradients(
  probe : &DiffProbe,
  x : @moonvec.NDArray,
  baseline : @moonvec.NDArray,
  n_steps~ : Int32 = 32,
) -> AttrResult raise Refused {
  let xv = nd_to_vec(x)
  let bv = nd_to_vec(baseline)
  let d = probe.n_features()
  if xv.length() != d || bv.length() != d {
    raise Refused::ShapeMismatch("input/baseline dim != probe.n_features()")
  }
  if n_steps < 1 {
    raise Refused::InvalidParam("n_steps must be >= 1")
  }
  let (f0, _) = probe.predict_with_grad(vec_to_nd(bv, [d]))
  let (fx, _) = probe.predict_with_grad(vec_to_nd(xv, [d]))
  let avg_grad = Array::make(d, 0.0)
  // Midpoint Riemann rule gives exact integral for linear & quadratic polynomials
  for s = 0; s < n_steps; s = s + 1 {
    let alpha = (s.to_double() + 0.5) / n_steps.to_double()
    let pt = Array::make(d, 0.0)
    for j = 0; j < d; j = j + 1 {
      pt[j] = bv[j] + alpha * (xv[j] - bv[j])
    }
    let (_, g) = probe.predict_with_grad(vec_to_nd(pt, [d]))
    for j = 0; j < d; j = j + 1 {
      avg_grad[j] = avg_grad[j] + g[j]
    }
  }
  let inv = 1.0 / n_steps.to_double()
  let attr = Array::make(d, 0.0)
  let mut sum_attr = 0.0
  for j = 0; j < d; j = j + 1 {
    attr[j] = (xv[j] - bv[j]) * (avg_grad[j] * inv)
    sum_attr = sum_attr + attr[j]
  }
  let completeness_delta = (sum_attr - (fx - f0)).abs()
  {
    attributions: attr,
    baseline_score: f0,
    target_score: fx,
    completeness_delta,
  }
}

///|
/// Noise-averaged input gradients (`SmoothGrad`) reducing visual/numerical jitter.
pub fn smooth_grad(
  probe : &DiffProbe,
  x : @moonvec.NDArray,
  n_samples~ : Int32 = 32,
  sigma~ : Double = 0.1,
  seed~ : UInt64 = 13UL,
) -> Array[Double] raise Refused {
  let xv = nd_to_vec(x)
  let d = probe.n_features()
  if xv.length() != d {
    raise Refused::ShapeMismatch("input dim != probe.n_features()")
  }
  if n_samples < 1 {
    raise Refused::InvalidParam("n_samples must be >= 1")
  }
  let rng = Ref(seed)
  let acc = Array::make(d, 0.0)
  for _s = 0; _s < n_samples; _s = _s + 1 {
    let pt = Array::make(d, 0.0)
    for j = 0; j < d; j = j + 1 {
      pt[j] = xv[j] + gaussian_next(rng) * sigma
    }
    let (_, g) = probe.predict_with_grad(vec_to_nd(pt, [d]))
    for j = 0; j < d; j = j + 1 {
      acc[j] = acc[j] + g[j]
    }
  }
  let inv = 1.0 / n_samples.to_double()
  acc.map(v => v * inv)
}

///|
/// Variance of noisy input gradients (`VarGrad`) highlighting unstable regions.
pub fn var_grad(
  probe : &DiffProbe,
  x : @moonvec.NDArray,
  n_samples~ : Int32 = 32,
  sigma~ : Double = 0.1,
  seed~ : UInt64 = 13UL,
) -> Array[Double] raise Refused {
  let xv = nd_to_vec(x)
  let d = probe.n_features()
  if xv.length() != d {
    raise Refused::ShapeMismatch("input dim != probe.n_features()")
  }
  if n_samples < 2 {
    raise Refused::InvalidParam("n_samples must be >= 2")
  }
  let rng = Ref(seed)
  let mean = Array::make(d, 0.0)
  let m2 = Array::make(d, 0.0)
  for s = 0; s < n_samples; s = s + 1 {
    let pt = Array::make(d, 0.0)
    for j = 0; j < d; j = j + 1 {
      pt[j] = xv[j] + gaussian_next(rng) * sigma
    }
    let (_, g) = probe.predict_with_grad(vec_to_nd(pt, [d]))
    let k = (s + 1).to_double()
    for j = 0; j < d; j = j + 1 {
      let delta = g[j] - mean[j]
      mean[j] = mean[j] + delta / k
      m2[j] = m2[j] + delta * (g[j] - mean[j])
    }
  }
  let denom = (n_samples - 1).to_double()
  m2.map(v => v / denom)
}

///|
/// First-order rescale-rule DeepLIFT approximation comparing `x` to `baseline`
/// using endpoint secant gradients (exact on affine models).
pub fn deep_lift(
  probe : &DiffProbe,
  x : @moonvec.NDArray,
  baseline : @moonvec.NDArray,
) -> AttrResult raise Refused {
  let xv = nd_to_vec(x)
  let bv = nd_to_vec(baseline)
  let d = probe.n_features()
  if xv.length() != d || bv.length() != d {
    raise Refused::ShapeMismatch("input/baseline dim != probe.n_features()")
  }
  let (f0, g0) = probe.predict_with_grad(vec_to_nd(bv, [d]))
  let (fx, gx) = probe.predict_with_grad(vec_to_nd(xv, [d]))
  let attr = Array::make(d, 0.0)
  let mut sum_attr = 0.0
  for j = 0; j < d; j = j + 1 {
    attr[j] = (xv[j] - bv[j]) * 0.5 * (g0[j] + gx[j])
    sum_attr = sum_attr + attr[j]
  }
  {
    attributions: attr,
    baseline_score: f0,
    target_score: fx,
    completeness_delta: (sum_attr - (fx - f0)).abs(),
  }
}
