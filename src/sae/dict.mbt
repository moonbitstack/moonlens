///|
/// Errors raised by sparse autoencoder encoding, decoding, or validation.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  ShapeMismatch(String)
  InvalidParam(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    ShapeMismatch(m) => logger.write_string("Refused::ShapeMismatch(\{m})")
    InvalidParam(m) => logger.write_string("Refused::InvalidParam(\{m})")
  }
}

///|
/// Sparsity gating architecture for an overcomplete Sparse Autoencoder.
#derive(Eq, @debug.Debug)
pub(all) enum SaeKind {
  /// Exact top-k activation keeping at most `k` positive latents (Gao et al., 2024).
  TopK(Int32)
  /// JumpReLU straight-through threshold gating (Rajamanoharan et al., 2024).
  JumpRelu(Double)
  /// Standard ReLU gating with optional threshold offset.
  Relu(Double)
}

///|
/// Summary diagnostics evaluating an SAE batch or forward pass.
#derive(Eq, @debug.Debug)
pub(all) struct SaeMetrics {
  l0 : Double
  recon_mse : Double
  fve : Double
  dead_features : Int32
}

///|
/// Overcomplete Sparse Autoencoder dictionary storing encoder/decoder weights
/// as row-major 2D matrices (`w_enc: [d_sae, d_in]`, `w_dec: [d_in, d_sae]`).
pub struct SaeDict {
  d_in : Int32
  d_sae : Int32
  kind : SaeKind
  w_enc : Array[Array[Double]]
  b_enc : Array[Double]
  w_dec : Array[Array[Double]]
  b_dec : Array[Double]
}

///|
/// Construct a [`SaeDict`] from explicit encoder/decoder weights and biases.
pub fn SaeDict::new(
  w_enc : Array[Array[Double]],
  b_enc : Array[Double],
  w_dec : Array[Array[Double]],
  b_dec : Array[Double],
  kind : SaeKind,
) -> SaeDict raise Refused {
  let d_sae = w_enc.length()
  let d_in = b_dec.length()
  if d_sae == 0 || d_in == 0 {
    raise Refused::InvalidParam("SAE dimensions must be > 0")
  }
  if b_enc.length() != d_sae || w_dec.length() != d_in {
    raise Refused::ShapeMismatch("SAE weight/bias shape mismatch")
  }
  { d_in, d_sae, kind, w_enc, b_enc, w_dec, b_dec, }
}

///|
/// Normalize every column of `w_dec` to unit L2 norm to prevent scale cheating.
pub fn SaeDict::normalize_decoder(self : SaeDict) -> Unit {
  for j = 0; j < self.d_sae; j = j + 1 {
    let mut norm2 = 0.0
    for i = 0; i < self.d_in; i = i + 1 {
      let v = self.w_dec[i][j]
      norm2 = norm2 + v * v
    }
    let norm = norm2.sqrt()
    if norm > 1.0e-12 {
      for i = 0; i < self.d_in; i = i + 1 {
        self.w_dec[i][j] = self.w_dec[i][j] / norm
      }
    }
  }
}

///|
/// Encode a single residual vector `x` into sparse latent activations `z`.
pub fn SaeDict::encode(
  self : SaeDict,
  x : ArrayView[Double],
) -> Array[Double] raise Refused {
  if x.length() != self.d_in {
    raise Refused::ShapeMismatch("input dim != d_in")
  }
  let pre = Array::make(self.d_sae, 0.0)
  for j = 0; j < self.d_sae; j = j + 1 {
    let mut acc = self.b_enc[j]
    let row = self.w_enc[j]
    for i = 0; i < self.d_in; i = i + 1 {
      acc = acc + row[i] * (x[i] - self.b_dec[i])
    }
    pre[j] = acc
  }
  match self.kind {
    TopK(k) => {
      let limit = if k < 0 {
        0
      } else if k > self.d_sae {
        self.d_sae
      } else {
        k
      }
      let idx : Array[Int32] = []
      for j = 0; j < self.d_sae; j = j + 1 {
        idx.push(j)
      }
      idx.sort_by(fn(a, b) {
        if pre[a] > pre[b] {
          -1
        } else if pre[a] < pre[b] {
          1
        } else {
          0
        }
      })
      let out = Array::make(self.d_sae, 0.0)
      for r = 0; r < limit; r = r + 1 {
        let j = idx[r]
        if pre[j] > 0.0 {
          out[j] = pre[j]
        }
      }
      out
    }
    JumpRelu(theta) => pre.map(v => if v > theta { v } else { 0.0 })
    Relu(bias) => pre.map(v => if v - bias > 0.0 { v - bias } else { 0.0 })
  }
}

///|
/// Decode sparse latent activations `z` back into input space `x_hat`.
pub fn SaeDict::decode(
  self : SaeDict,
  z : ArrayView[Double],
) -> Array[Double] raise Refused {
  if z.length() != self.d_sae {
    raise Refused::ShapeMismatch("latent dim != d_sae")
  }
  let out = Array::make(self.d_in, 0.0)
  for i = 0; i < self.d_in; i = i + 1 {
    let mut acc = self.b_dec[i]
    let row = self.w_dec[i]
    for j = 0; j < self.d_sae; j = j + 1 {
      acc = acc + row[j] * z[j]
    }
    out[i] = acc
  }
  out
}

///|
/// Run a full encode-decode pass, returning `(latents, reconstruction)`.
pub fn SaeDict::forward(
  self : SaeDict,
  x : ArrayView[Double],
) -> (Array[Double], Array[Double]) raise Refused {
  let z = self.encode(x)
  let x_hat = self.decode(z[:])
  (z, x_hat)
}

///|
/// Compute sparsity `L0`, reconstruction MSE, fraction of variance explained
/// (`FVE`), and dead feature count over a batch of input vectors.
pub fn SaeDict::metrics(
  self : SaeDict,
  xs : Array[Array[Double]],
) -> SaeMetrics raise Refused {
  if xs.is_empty() {
    return { l0: 0.0, recon_mse: 0.0, fve: 1.0, dead_features: self.d_sae, }
  }
  let active = Array::make(self.d_sae, false)
  let mut total_l0 : Int32 = 0
  let mut total_mse = 0.0
  let mut total_var = 0.0
  let mean_x = Array::make(self.d_in, 0.0)
  for x in xs {
    for i = 0; i < self.d_in; i = i + 1 {
      mean_x[i] = mean_x[i] + x[i]
    }
  }
  let n_f = xs.length().to_double()
  for i = 0; i < self.d_in; i = i + 1 {
    mean_x[i] = mean_x[i] / n_f
  }
  for x in xs {
    let (z, x_hat) = self.forward(x[:])
    for j = 0; j < self.d_sae; j = j + 1 {
      if z[j] > 0.0 {
        total_l0 = total_l0 + 1
        active[j] = true
      }
    }
    for i = 0; i < self.d_in; i = i + 1 {
      let err = x[i] - x_hat[i]
      let dev = x[i] - mean_x[i]
      total_mse = total_mse + err * err
      total_var = total_var + dev * dev
    }
  }
  let mut dead : Int32 = 0
  for a in active {
    if !a {
      dead = dead + 1
    }
  }
  let fve = if total_var > 1.0e-12 { 1.0 - total_mse / total_var } else { 1.0 }
  {
    l0: total_l0.to_double() / n_f,
    recon_mse: total_mse / (n_f * self.d_in.to_double()),
    fve,
    dead_features: dead,
  }
}

///|
/// Convert a `@moonvec.NDArray` 1D vector into a `Double` array for SAE encoding.
pub fn encode_nd(
  sae : SaeDict,
  x : @moonvec.NDArray,
) -> Array[Double] raise Refused {
  let xv = x.to_doubles() catch {
    e => raise Refused::ShapeMismatch(Show::to_string(e))
  }
  sae.encode(xv[:])
}

///|
/// Index mapping monosemantic latent feature IDs to their top activating examples.
pub struct FeatureDict {
  entries : Map[Int32, Array[(String, Double)]]
}

///|
/// Create an empty [`FeatureDict`].
pub fn FeatureDict::new() -> FeatureDict {
  { entries: Map([]), }
}

///|
/// Record an activating snippet for `feature_idx`, keeping at most `top_k`.
pub fn FeatureDict::record(
  self : FeatureDict,
  feature_idx : Int32,
  context : String,
  activation : Double,
  top_k~ : Int32 = 5,
) -> Unit {
  let list = self.entries.get(feature_idx).unwrap_or([])
  list.push((context, activation))
  list.sort_by(fn(a, b) {
    if a.1 > b.1 {
      -1
    } else if a.1 < b.1 {
      1
    } else {
      0
    }
  })
  if list.length() > top_k {
    let trimmed = list[:top_k].to_owned()
    self.entries[feature_idx] = trimmed
  } else {
    self.entries[feature_idx] = list
  }
}

///|
/// Fetch the highest-activating contexts recorded for `feature_idx`.
pub fn FeatureDict::top_examples(
  self : FeatureDict,
  feature_idx : Int32,
) -> Array[(String, Double)] {
  self.entries.get(feature_idx).unwrap_or([])
}
