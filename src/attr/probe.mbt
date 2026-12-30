///|
/// Errors raised by attribution probes and explanation algorithms.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  ShapeMismatch(String)
  InvalidParam(String)
  Numerical(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    ShapeMismatch(m) => logger.write_string("Refused::ShapeMismatch(\{m})")
    InvalidParam(m) => logger.write_string("Refused::InvalidParam(\{m})")
    Numerical(m) => logger.write_string("Refused::Numerical(\{m})")
  }
}

///|
/// Attribution vector paired with baseline/target scores and completeness residual
/// `|sum(attributions) - (target_score - baseline_score)|`.
#derive(Eq, @debug.Debug)
pub(all) struct AttrResult {
  attributions : Array[Double]
  baseline_score : Double
  target_score : Double
  completeness_delta : Double
}

///|
/// Black-box forward model probe over `@moonvec.NDArray` batches of shape `[n, d]`.
/// Keeps `attr` strictly zero-UI, zero-DB, and zero-`moondl` dependent.
pub(open) trait ModelProbe {
  fn n_features(Self) -> Int32
  fn predict(Self, @moonvec.NDArray) -> Array[Double] raise Refused
}

///|
/// Differentiable model probe returning scalar output and input gradient for a
/// single vector `x` of shape `[d]`.
pub(open) trait DiffProbe {
  fn n_features(Self) -> Int32
  fn predict_with_grad(Self, @moonvec.NDArray) -> (Double, Array[Double]) raise Refused
}

///|
/// Adapter wrapping a plain prediction closure as a [`ModelProbe`].
pub struct ClosureProbe {
  dim : Int32
  eval : (@moonvec.NDArray) -> Array[Double] raise Refused
}

///|
pub fn ClosureProbe::new(
  dim : Int32,
  eval : (@moonvec.NDArray) -> Array[Double] raise Refused,
) -> ClosureProbe {
  { dim, eval, }
}

///|
pub impl ModelProbe for ClosureProbe with fn n_features(self) {
  self.dim
}

///|
pub impl ModelProbe for ClosureProbe with fn predict(self, x) {
  (self.eval)(x)
}

///|
/// Adapter wrapping a value-and-gradient closure as a [`DiffProbe`].
pub struct ClosureDiffProbe {
  dim : Int32
  eval : (@moonvec.NDArray) -> (Double, Array[Double]) raise Refused
}

///|
pub fn ClosureDiffProbe::new(
  dim : Int32,
  eval : (@moonvec.NDArray) -> (Double, Array[Double]) raise Refused,
) -> ClosureDiffProbe {
  { dim, eval, }
}

///|
pub impl DiffProbe for ClosureDiffProbe with fn n_features(self) {
  self.dim
}

///|
pub impl DiffProbe for ClosureDiffProbe with fn predict_with_grad(self, x) {
  (self.eval)(x)
}

///|
fn vec_to_nd(
  vals : Array[Double],
  shape : Array[Int32],
) -> @moonvec.NDArray raise Refused {
  @moonvec.from_doubles(vals, shape) catch {
    e => raise Refused::ShapeMismatch(Show::to_string(e))
  }
}

///|
fn nd_to_vec(arr : @moonvec.NDArray) -> Array[Double] raise Refused {
  arr.to_doubles() catch {
    e => raise Refused::ShapeMismatch(Show::to_string(e))
  }
}

///|
fn lcg_next(state : Ref[UInt64]) -> Double {
  state.val = state.val * 6364136223846793005UL + 1442695040888963407UL
  let bits = state.val >> 11
  bits.to_double() / 9007199254740992.0
}

///|
fn gaussian_next(state : Ref[UInt64]) -> Double {
  let u1 = lcg_next(state)
  let u2 = lcg_next(state)
  let safe_u1 = if u1 < 1.0e-12 { 1.0e-12 } else { u1 }
  (-2.0 * @math.ln(safe_u1)).sqrt() * @math.cos(2.0 * @math.PI * u2)
}
