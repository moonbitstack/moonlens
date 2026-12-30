///|
fn sq_dist(a : ArrayView[Double], b : ArrayView[Double]) -> Double {
  let mut s = 0.0
  for i = 0; i < a.length(); i = i + 1 {
    let d = a[i] - b[i]
    s = s + d * d
  }
  s
}

///|
/// Exact recursive closed-form K-Nearest-Neighbor Data Shapley (Jia et al., 2019)
/// measuring each training point's marginal contribution to validation accuracy.
pub fn knn_shapley(
  train_x : Array[Array[Double]],
  train_y : ArrayView[Int32],
  test_x : Array[Array[Double]],
  test_y : ArrayView[Int32],
  k~ : Int32 = 3,
) -> Array[Double] raise Refused {
  let n = train_x.length()
  let m = test_x.length()
  if n == 0 || m == 0 || train_y.length() != n || test_y.length() != m {
    raise Refused::ShapeMismatch("knn_shapley train/test size mismatch")
  }
  let eff_k = if k < 1 { 1 } else if k > n { n } else { k }
  let values = Array::make(n, 0.0)
  for t = 0; t < m; t = t + 1 {
    let order : Array[Int32] = []
    let dists = Array::make(n, 0.0)
    for i = 0; i < n; i = i + 1 {
      order.push(i)
      dists[i] = sq_dist(train_x[i][:], test_x[t][:])
    }
    order.sort_by(fn(a, b) {
      if dists[a] < dists[b] {
        -1
      } else if dists[a] > dists[b] {
        1
      } else {
        0
      }
    })
    let s = Array::make(n, 0.0)
    let last_idx = order[n - 1]
    s[last_idx] = (if train_y[last_idx] == test_y[t] { 1.0 } else { 0.0 }) /
      n.to_double()
    for pos = n - 2; pos >= 0; pos = pos - 1 {
      let cur = order[pos]
      let nxt = order[pos + 1]
      let hit_cur = if train_y[cur] == test_y[t] { 1.0 } else { 0.0 }
      let hit_nxt = if train_y[nxt] == test_y[t] { 1.0 } else { 0.0 }
      let rank = pos + 1
      let min_kr = if eff_k < rank { eff_k } else { rank }
      s[cur] = s[nxt] +
        (hit_cur - hit_nxt) /
        eff_k.to_double() *
        (min_kr.to_double() / rank.to_double())
    }
    for i = 0; i < n; i = i + 1 {
      values[i] = values[i] + s[i]
    }
  }
  let inv_m = 1.0 / m.to_double()
  values.map(v => v * inv_m)
}

///|
/// First-order checkpoint gradient inner-product influence estimation (`TracIn`,
/// Pruthi et al., NeurIPS 2020) across multiple saved checkpoints.
pub fn tracin_influence(
  test_grads : Array[Array[Double]],
  train_grads : Array[Array[Array[Double]]],
  learning_rates : ArrayView[Double],
) -> Array[Double] raise Refused {
  let n_ckpt = test_grads.length()
  if n_ckpt == 0 ||
    train_grads.length() != n_ckpt ||
    learning_rates.length() != n_ckpt {
    raise Refused::ShapeMismatch("TracIn checkpoint count mismatch")
  }
  let n_train = train_grads[0].length()
  let scores = Array::make(n_train, 0.0)
  for c = 0; c < n_ckpt; c = c + 1 {
    let lr = learning_rates[c]
    let tg = test_grads[c]
    let d = tg.length()
    for i = 0; i < n_train; i = i + 1 {
      let gi = train_grads[c][i]
      if gi.length() != d {
        raise Refused::ShapeMismatch("TracIn gradient dim mismatch")
      }
      let mut dot = 0.0
      for j = 0; j < d; j = j + 1 {
        dot = dot + gi[j] * tg[j]
      }
      scores[i] = scores[i] + lr * dot
    }
  }
  scores
}
