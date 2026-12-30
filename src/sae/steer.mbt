///|
/// Inference-time latent feature steering hook supporting multiplicative scaling
/// and optional hard clamping on a single monosemantic SAE feature.
#derive(Eq, @debug.Debug)
pub(all) struct SteeringHook {
  feature_idx : Int32
  scale : Double
  clamp_val : Double?
}

///|
/// Create a steering hook that scales latent `feature_idx` by `scale`.
pub fn SteeringHook::scale_feature(
  feature_idx : Int32,
  scale : Double,
) -> SteeringHook {
  { feature_idx, scale, clamp_val: None, }
}

///|
/// Create a steering hook that clamps latent `feature_idx` to `value`.
pub fn SteeringHook::clamp_feature(
  feature_idx : Int32,
  value : Double,
) -> SteeringHook {
  { feature_idx, scale: 1.0, clamp_val: Some(value), }
}

///|
/// Apply this steering intervention to a latent vector `latents`, returning a
/// new intervened vector without mutating the input.
pub fn SteeringHook::apply(
  self : SteeringHook,
  latents : ArrayView[Double],
) -> Array[Double] {
  let out = latents.to_owned()
  if self.feature_idx >= 0 && self.feature_idx < out.length() {
    out[self.feature_idx] = match self.clamp_val {
      Some(v) => v
      None => out[self.feature_idx] * self.scale
    }
  }
  out
}

///|
/// Apply a sequence of steering hooks in order to a latent vector.
pub fn apply_steering_chain(
  hooks : ArrayView[SteeringHook],
  latents : ArrayView[Double],
) -> Array[Double] {
  let mut cur = latents.to_owned()
  for h in hooks {
    cur = h.apply(cur[:])
  }
  cur
}
