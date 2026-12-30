///|
/// Errors raised by concept, counterfactual, and data valuation algorithms.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  ShapeMismatch(String)
  InvalidParam(String)
  SolverErr(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    ShapeMismatch(m) => logger.write_string("Refused::ShapeMismatch(\{m})")
    InvalidParam(m) => logger.write_string("Refused::InvalidParam(\{m})")
    SolverErr(m) => logger.write_string("Refused::SolverErr(\{m})")
  }
}

///|
/// Linear Concept Activation Vector (CAV) learned at a target hidden layer.
#derive(Eq, @debug.Debug)
pub(all) struct ConceptVector {
  name : String
  layer : Int32
  normal : Array[Double]
  bias : Double
}

///|
/// TCAV score paired with statistical significance test against random concepts.
#derive(Eq, @debug.Debug)
pub(all) struct TcavReport {
  concept_name : String
  score : Double
  p_value : Double
  significant : Bool
}

///|
/// Fit a unit-norm Concept Activation Vector separating `positives` from
/// `negatives` via normalized centroid difference (fast, exact on isotropic
/// Gaussian concept clusters).
pub fn fit_concept_vector(
  positives : Array[Array[Double]],
  negatives : Array[Array[Double]],
  name : String,
  layer : Int32,
) -> ConceptVector raise Refused {
  if positives.is_empty() || negatives.is_empty() {
    raise Refused::InvalidParam("concept pos/neg sets must be non-empty")
  }
  let d = positives[0].length()
  if d == 0 || negatives[0].length() != d {
    raise Refused::ShapeMismatch("concept vector dim mismatch")
  }
  let mp = Array::make(d, 0.0)
  let mn = Array::make(d, 0.0)
  for v in positives {
    for i = 0; i < d; i = i + 1 {
      mp[i] = mp[i] + v[i]
    }
  }
  for v in negatives {
    for i = 0; i < d; i = i + 1 {
      mn[i] = mn[i] + v[i]
    }
  }
  let np = positives.length().to_double()
  let nn = negatives.length().to_double()
  let diff = Array::make(d, 0.0)
  let mut norm2 = 0.0
  for i = 0; i < d; i = i + 1 {
    let dv = mp[i] / np - mn[i] / nn
    diff[i] = dv
    norm2 = norm2 + dv * dv
  }
  let norm = norm2.sqrt()
  if norm < 1.0e-12 {
    raise Refused::InvalidParam("concept sets have zero separation")
  }
  let normal = diff.map(v => v / norm)
  let mut bias = 0.0
  for i = 0; i < d; i = i + 1 {
    bias = bias - normal[i] * 0.5 * (mp[i] / np + mn[i] / nn)
  }
  { name, layer, normal, bias, }
}

///|
/// Compute directional-derivative TCAV score: fraction of target-class sample
/// gradients aligned positively with `concept.normal`.
pub fn tcav_score(
  concept : ConceptVector,
  layer_grads : Array[Array[Double]],
) -> Double raise Refused {
  if layer_grads.is_empty() {
    raise Refused::InvalidParam("empty layer gradients")
  }
  let d = concept.normal.length()
  let mut pos_count : Int32 = 0
  for g in layer_grads {
    if g.length() != d {
      raise Refused::ShapeMismatch("gradient dim != concept dim")
    }
    let mut dot = 0.0
    for i = 0; i < d; i = i + 1 {
      dot = dot + g[i] * concept.normal[i]
    }
    if dot > 0.0 {
      pos_count = pos_count + 1
    }
  }
  pos_count.to_double() / layer_grads.length().to_double()
}

///|
/// Evaluate TCAV significance comparing a set of concept-run scores against
/// random baseline concept scores via `@moonstat.mann_whitney_u`.
pub fn tcav_significance(
  concept_name : String,
  concept_scores : ArrayView[Double],
  random_scores : ArrayView[Double],
  alpha~ : Double = 0.05,
) -> TcavReport raise Refused {
  if concept_scores.length() == 0 || random_scores.length() == 0 {
    raise Refused::InvalidParam("score arrays must be non-empty")
  }
  let mut mean = 0.0
  for s in concept_scores {
    mean = mean + s
  }
  mean = mean / concept_scores.length().to_double()
  let res = @moonstat.mann_whitney_u(
    concept_scores,
    random_scores,
    alternative=@stat_spec.Alternative::TwoSided,
  ) catch {
    e => raise Refused::SolverErr(@debug.Debug::to_repr(e).to_string())
  }
  {
    concept_name,
    score: mean,
    p_value: res.p_value,
    significant: res.p_value < alpha,
  }
}
