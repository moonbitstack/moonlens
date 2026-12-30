///|
/// Render mooneval regression comparison across runs as SVG via moonplot.
pub fn render_eval_regression_svg(
  rows : ArrayView[@store.EvalComparisonRow],
  width~ : Double = 720.0,
  height~ : Double = 360.0,
) -> String {
  let labels : Array[String] = []
  let scores : Array[Double] = []
  for r in rows {
    labels.push("\{r.run_id}:\{r.metric}")
    scores.push(r.mean)
  }
  let p = @moonplot.plot()
    .title("Eval Regression Comparison")
    .geom_bar(labels, scores, name="mean")
  @moonplot.svg(p, width~, height~)
}
