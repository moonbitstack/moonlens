///|
/// Single decoded vocabulary candidate produced by `LogitLens` or `TunedLens`.
#derive(Eq, @debug.Debug)
pub(all) struct LensToken {
  token_id : Int32
  prob : Double
}

///|
/// Per-layer residual stream decoding summary including entropy and KL to final.
#derive(Eq, @debug.Debug)
pub(all) struct LogitLensStep {
  layer : Int32
  top_k : Array[LensToken]
  entropy : Double
  kl_to_final : Double
}

///|
/// Affine translator pair `(weight, bias)` calibrating hidden state at layer `l`
/// for `TunedLens` (Belrose et al., 2023).
pub struct TunedLens {
  weights : Array[@moonvec.NDArray]
  biases : Array[@moonvec.NDArray]
}

///|
/// Create a [`TunedLens`] from per-layer affine weights `[d, d]` and biases `[d]`.
pub fn TunedLens::new(
  weights : Array[@moonvec.NDArray],
  biases : Array[@moonvec.NDArray],
) -> TunedLens raise Refused {
  if weights.length() != biases.length() {
    raise Refused::ShapeMismatch("weights and biases length mismatch")
  }
  { weights, biases, }
}

///|
/// Construct an identity [`TunedLens`] (equivalent to raw `LogitLens`).
pub fn TunedLens::identity(
  n_layers : Int32,
  dim : Int32,
) -> TunedLens raise Refused {
  let ws : Array[@moonvec.NDArray] = []
  let bs : Array[@moonvec.NDArray] = []
  for _l = 0; _l < n_layers; _l = _l + 1 {
    let w = @moonvec.eye(n=dim) catch {
      e => raise Refused::ShapeMismatch(Show::to_string(e))
    }
    let b = @moonvec.zeros([dim]) catch {
      e => raise Refused::ShapeMismatch(Show::to_string(e))
    }
    ws.push(w)
    bs.push(b)
  }
  { weights: ws, biases: bs, }
}

///|
/// Apply layer `l`'s affine calibration `W_l * h + b_l` to residual vector `h`.
pub fn TunedLens::apply(
  self : TunedLens,
  layer : Int32,
  h : @moonvec.NDArray,
) -> @moonvec.NDArray raise Refused {
  if layer < 0 || layer >= self.weights.length() {
    raise Refused::InvalidParam("layer out of bounds")
  }
  let wh = @moonvec.matmul(self.weights[layer], h) catch {
    e => raise Refused::ShapeMismatch(Show::to_string(e))
  }
  @moonvec.add(wh, self.biases[layer]) catch {
    e => raise Refused::ShapeMismatch(Show::to_string(e))
  }
}

///|
fn softmax_probs(logits : ArrayView[Double]) -> Array[Double] {
  if logits.length() == 0 {
    return []
  }
  let mut max_l = logits[0]
  for v in logits {
    if v > max_l {
      max_l = v
    }
  }
  let exps = Array::make(logits.length(), 0.0)
  let mut sum = 0.0
  for i = 0; i < logits.length(); i = i + 1 {
    let e = @math.exp(logits[i] - max_l)
    exps[i] = e
    sum = sum + e
  }
  if sum <= 1.0e-15 {
    return Array::make(logits.length(), 1.0 / logits.length().to_double())
  }
  exps.map(e => e / sum)
}

///|
fn kl_div(p : ArrayView[Double], q : ArrayView[Double]) -> Double {
  let eps = 1.0e-12
  let mut kl = 0.0
  for i = 0; i < p.length(); i = i + 1 {
    let pi = if p[i] < eps { eps } else { p[i] }
    let qi = if q[i] < eps { eps } else { q[i] }
    kl = kl + pi * @math.ln(pi / qi)
  }
  if kl < 0.0 {
    0.0
  } else {
    kl
  }
}

///|
fn dist_entropy(p : ArrayView[Double]) -> Double {
  let eps = 1.0e-12
  let mut h = 0.0
  for v in p {
    if v > eps {
      h = h - v * @math.ln(v)
    }
  }
  h
}

///|
fn top_k_tokens(probs : ArrayView[Double], k : Int32) -> Array[LensToken] {
  let pairs : Array[LensToken] = []
  for i = 0; i < probs.length(); i = i + 1 {
    pairs.push({ token_id: i, prob: probs[i], })
  }
  pairs.sort_by(fn(a, b) {
    if a.prob > b.prob {
      -1
    } else if a.prob < b.prob {
      1
    } else {
      0
    }
  })
  let take = if k < pairs.length() { k } else { pairs.length() }
  pairs[:take].to_owned()
}

///|
/// Decode each layer's residual vector `[d]` through `unembed` `[vocab, d]`
/// (optionally calibrated by a [`TunedLens`]) into vocabulary probabilities,
/// entropies, and KL divergence relative to the final layer distribution.
pub fn logit_lens(
  residuals : Array[@moonvec.NDArray],
  unembed : @moonvec.NDArray,
  tuned? : TunedLens,
  top_k~ : Int32 = 5,
) -> Array[LogitLensStep] raise Refused {
  if residuals.is_empty() {
    return []
  }
  let all_probs : Array[Array[Double]] = []
  for l = 0; l < residuals.length(); l = l + 1 {
    let h = match tuned {
      Some(tl) => tl.apply(l, residuals[l])
      None => residuals[l]
    }
    let logits_nd = @moonvec.matmul(unembed, h) catch {
      e => raise Refused::ShapeMismatch(Show::to_string(e))
    }
    let logits = logits_nd.to_doubles() catch {
      e => raise Refused::ShapeMismatch(Show::to_string(e))
    }
    all_probs.push(softmax_probs(logits[:]))
  }
  let final_p = all_probs[all_probs.length() - 1]
  let out : Array[LogitLensStep] = []
  for l = 0; l < all_probs.length(); l = l + 1 {
    let p = all_probs[l]
    out.push({
      layer: l,
      top_k: top_k_tokens(p[:], top_k),
      entropy: dist_entropy(p[:]),
      kl_to_final: kl_div(final_p[:], p[:]),
    })
  }
  out
}
