///|
/// Spatial Grad-CAM heatmap over channel-first feature maps `[C][H*W]` and
/// corresponding upstream gradients `[C][H*W]`.
pub fn grad_cam(
  activations : Array[Array[Double]],
  grads : Array[Array[Double]],
  height : Int32,
  width : Int32,
) -> Array[Double] raise Refused {
  let c = activations.length()
  let hw = height * width
  if c == 0 || grads.length() != c || hw <= 0 {
    raise Refused::ShapeMismatch("GradCAM channel/spatial mismatch")
  }
  let cam = Array::make(hw, 0.0)
  for ch = 0; ch < c; ch = ch + 1 {
    let act = activations[ch]
    let gr = grads[ch]
    if act.length() != hw || gr.length() != hw {
      raise Refused::ShapeMismatch("GradCAM map length != height * width")
    }
    let mut w = 0.0
    for i = 0; i < hw; i = i + 1 {
      w = w + gr[i]
    }
    w = w / hw.to_double()
    for i = 0; i < hw; i = i + 1 {
      cam[i] = cam[i] + w * act[i]
    }
  }
  let mut max_v = 0.0
  for i = 0; i < hw; i = i + 1 {
    if cam[i] < 0.0 {
      cam[i] = 0.0
    }
    if cam[i] > max_v {
      max_v = cam[i]
    }
  }
  if max_v > 1.0e-12 {
    for i = 0; i < hw; i = i + 1 {
      cam[i] = cam[i] / max_v
    }
  }
  cam
}

///|
/// Gradient-free EigenCAM projecting activations `[C, H*W]` onto the top right
/// singular vector via `@moonvec/linalg.svd`.
pub fn eigen_cam(activations : @moonvec.NDArray) -> Array[Double] raise Refused {
  let shape = activations.shape()
  if shape.length() != 2 {
    raise Refused::ShapeMismatch("EigenCAM expects 2D array [C, H*W]")
  }
  let hw = shape[1]
  let (_, _, vt) = @linalg.svd(activations) catch {
    e => raise Refused::Numerical(@debug.Debug::to_repr(e).to_string())
  }
  let vt_data = nd_to_vec(vt)
  let out = Array::make(hw, 0.0)
  let mut max_v = 0.0
  for i = 0; i < hw; i = i + 1 {
    let v = vt_data[i].abs()
    out[i] = v
    if v > max_v {
      max_v = v
    }
  }
  if max_v > 1.0e-12 {
    for i = 0; i < hw; i = i + 1 {
      out[i] = out[i] / max_v
    }
  }
  out
}

///|
/// Residual-adjusted Attention Rollout across layers `[L][T][T]` (Abnar & Zuidema, ACL 2020).
/// Each layer attention matrix is blended `0.5 * A + 0.5 * I` and row-normalized
/// before matrix multiplication.
pub fn attention_rollout(
  layers : Array[Array[Array[Double]]],
) -> Array[Array[Double]] raise Refused {
  let n_layers = layers.length()
  if n_layers == 0 {
    raise Refused::InvalidParam("empty attention layers")
  }
  let t = layers[0].length()
  if t == 0 {
    raise Refused::InvalidParam("empty token sequence")
  }
  let acc : Array[Array[Double]] = []
  for i = 0; i < t; i = i + 1 {
    let row = Array::make(t, 0.0)
    row[i] = 1.0
    acc.push(row)
  }
  for l = 0; l < n_layers; l = l + 1 {
    let a = layers[l]
    if a.length() != t {
      raise Refused::ShapeMismatch("layer attention size mismatch")
    }
    let blended : Array[Array[Double]] = []
    for i = 0; i < t; i = i + 1 {
      if a[i].length() != t {
        raise Refused::ShapeMismatch("layer attention row width mismatch")
      }
      let row = Array::make(t, 0.0)
      let mut s = 0.0
      for j = 0; j < t; j = j + 1 {
        let eye = if i == j { 1.0 } else { 0.0 }
        let v = 0.5 * a[i][j] + 0.5 * eye
        row[j] = v
        s = s + v
      }
      if s > 1.0e-12 {
        for j = 0; j < t; j = j + 1 {
          row[j] = row[j] / s
        }
      }
      blended.push(row)
    }
    let next : Array[Array[Double]] = []
    for i = 0; i < t; i = i + 1 {
      let row = Array::make(t, 0.0)
      for j = 0; j < t; j = j + 1 {
        let mut sum = 0.0
        for k = 0; k < t; k = k + 1 {
          sum = sum + blended[i][k] * acc[k][j]
        }
        row[j] = sum
      }
      next.push(row)
    }
    for i = 0; i < t; i = i + 1 {
      acc[i] = next[i]
    }
  }
  acc
}

///|
/// Attention Flow max-flow attribution between `source_tok` (layer 0) and
/// `target_tok` (final layer), delegated directly to `@moongraph/flow.max_flow_value`.
pub fn attention_flow(
  layers : Array[Array[Array[Double]]],
  source_tok : Int32,
  target_tok : Int32,
) -> Double raise Refused {
  let n_layers = layers.length()
  if n_layers == 0 {
    raise Refused::InvalidParam("empty attention layers")
  }
  let t = layers[0].length()
  if source_tok < 0 || source_tok >= t || target_tok < 0 || target_tok >= t {
    raise Refused::InvalidParam("token index out of bounds")
  }
  let g : @moongraph.Graph[Int32, Double] = @moongraph.Graph::new(directed=true)
  let total_nodes = (n_layers + 1) * t
  for idx = 0; idx < total_nodes; idx = idx + 1 {
    let _ = g.add_node(idx)
  }
  let caps : Array[Double] = []
  for l = 0; l < n_layers; l = l + 1 {
    let a = layers[l]
    for i = 0; i < t; i = i + 1 {
      for j = 0; j < t; j = j + 1 {
        let eye = if i == j { 1.0 } else { 0.0 }
        let w = 0.5 * a[i][j] + 0.5 * eye
        if w > 0.0 {
          let u = (l + 1) * t + i
          let v = l * t + j
          let _ = g.add_edge(v, u, w)
          caps.push(w)
        }
      }
    }
  }
  let src = source_tok
  let dst = n_layers * t + target_tok
  @flow.max_flow_value(g, src, dst, capacity=fn(e) { caps[e] }) catch {
    e => raise Refused::Numerical(@debug.Debug::to_repr(e).to_string())
  }
}
