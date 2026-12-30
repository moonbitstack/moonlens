///|
/// Causal activation patching recovery record for a single `(layer, pos)` site.
#derive(Eq, @debug.Debug)
pub(all) struct PatchResult {
  layer : Int32
  pos : Int32
  patched_score : Double
  recovery : Double
}

///|
/// Normalized causal recovery score `(patched - corrupt) / (clean - corrupt)`.
pub fn patch_recovery(
  clean_score : Double,
  corrupt_score : Double,
  patched_score : Double,
) -> Double {
  let denom = clean_score - corrupt_score
  if denom.abs() < 1.0e-12 {
    0.0
  } else {
    (patched_score - corrupt_score) / denom
  }
}

///|
/// Perform dual-run causal activation patching across `layers` and `positions`.
/// `eval_patched(layer, pos, clean_cache, corrupt_cache)` returns the model
/// metric after transplanting the clean activation at `(layer, pos)` into the
/// corrupted forward pass.
pub fn activation_patch(
  clean_score : Double,
  corrupt_score : Double,
  layers : ArrayView[Int32],
  positions : ArrayView[Int32],
  eval_patched : (Int32, Int32) -> Double raise Refused,
) -> Array[PatchResult] raise Refused {
  let out : Array[PatchResult] = []
  for l in layers {
    for p in positions {
      let patched = eval_patched(l, p)
      out.push({
        layer: l,
        pos: p,
        patched_score: patched,
        recovery: patch_recovery(clean_score, corrupt_score, patched),
      })
    }
  }
  out
}

///|
/// Mean-ablate a single attention head output vector in `[n_heads][head_dim]`.
pub fn ablate_head(
  heads : Array[Array[Double]],
  head_idx : Int32,
  mean_vec : ArrayView[Double],
) -> Array[Array[Double]] raise Refused {
  if head_idx < 0 || head_idx >= heads.length() {
    raise Refused::InvalidParam("head_idx out of bounds")
  }
  if heads[head_idx].length() != mean_vec.length() {
    raise Refused::ShapeMismatch("mean_vec length != head_dim")
  }
  let out : Array[Array[Double]] = []
  for i = 0; i < heads.length(); i = i + 1 {
    if i == head_idx {
      out.push(mean_vec.to_owned())
    } else {
      out.push(heads[i].copy())
    }
  }
  out
}
