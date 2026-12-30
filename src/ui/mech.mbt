///|
/// Render token-level feature attributions as a bar chart SVG via moonplot.
pub fn render_token_attr_svg(
  tokens : ArrayView[String],
  scores : ArrayView[Double],
  title~ : String = "Token Attribution",
  width~ : Double = 720.0,
  height~ : Double = 320.0,
) -> String {
  let n = if tokens.length() < scores.length() {
    tokens.length()
  } else {
    scores.length()
  }
  let p = @moonplot.plot()
    .title(title)
    .geom_bar(tokens[:n].to_owned(), scores[:n].to_owned(), name="attribution")
  @moonplot.svg(p, width~, height~)
}

///|
/// Render layer-level causal activation patch recovery profile as SVG via moonplot.
pub fn render_patch_curve_svg(
  layers : ArrayView[Int32],
  recoveries : ArrayView[Double],
  title~ : String = "Causal Activation Patching Recovery",
  width~ : Double = 720.0,
  height~ : Double = 320.0,
) -> String {
  let n = if layers.length() < recoveries.length() {
    layers.length()
  } else {
    recoveries.length()
  }
  let xs : Array[Double] = []
  let ys : Array[Double] = []
  for i = 0; i < n; i = i + 1 {
    xs.push(layers[i].to_double())
    ys.push(recoveries[i])
  }
  let p = @moonplot.plot()
    .title(title)
    .x_label("layer")
    .y_label("recovery")
    .geom_line(xs, ys, name="recovery")
  @moonplot.svg(p, width~, height~)
}

///|
/// Render `LogitLens` / `TunedLens` KL-to-final divergence across layers via moonplot.
pub fn render_logit_lens_svg(
  layers : ArrayView[Int32],
  kl_values : ArrayView[Double],
  title~ : String = "LogitLens KL-to-Final Trajectory",
  width~ : Double = 720.0,
  height~ : Double = 320.0,
) -> String {
  let n = if layers.length() < kl_values.length() {
    layers.length()
  } else {
    kl_values.length()
  }
  let xs : Array[Double] = []
  let ys : Array[Double] = []
  for i = 0; i < n; i = i + 1 {
    xs.push(layers[i].to_double())
    ys.push(kl_values[i])
  }
  let p = @moonplot.plot()
    .title(title)
    .x_label("layer")
    .y_label("KL(final || layer)")
    .geom_line(xs, ys, name="kl")
  @moonplot.svg(p, width~, height~)
}
