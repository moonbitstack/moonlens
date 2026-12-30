///|
/// Render a training metric curve across one or more runs as SVG via moonplot.
pub fn render_loss_curve_svg(
  store : &@store.LensStore,
  run_ids : ArrayView[String],
  metric : String,
  width~ : Double = 720.0,
  height~ : Double = 360.0,
) -> String raise @store.Refused {
  let mut p = @moonplot.plot()
    .title("Experiment Curve: \{metric}")
    .x_label("step")
    .y_label(metric)
  for rid in run_ids {
    let pts = store.get_run_metrics(rid, metric)
    let xs : Array[Double] = []
    let ys : Array[Double] = []
    for pt in pts {
      xs.push(pt.step.to_double())
      ys.push(pt.value)
    }
    if xs.length() > 0 {
      p = p.geom_line(xs, ys, name=rid)
    }
  }
  @moonplot.svg(p, width~, height~)
}

///|
/// Render parallel-coordinate style multi-metric run profiles as SVG via moonplot.
pub fn render_parallel_coords_svg(
  axis_labels : ArrayView[String],
  run_profiles : ArrayView[(String, Array[Double])],
  width~ : Double = 720.0,
  height~ : Double = 360.0,
) -> String {
  let xs : Array[Double] = []
  for i = 0; i < axis_labels.length(); i = i + 1 {
    xs.push(i.to_double())
  }
  let mut p = @moonplot.plot()
    .title("Hyperparameter Parallel Coordinates")
    .x_label("axis")
    .y_label("value")
  for entry in run_profiles {
    let (run_name, vals) = entry
    let n = if vals.length() < xs.length() {
      vals.length()
    } else {
      xs.length()
    }
    if n > 0 {
      p = p.geom_line(xs[:n].to_owned(), vals[:n].to_owned(), name=run_name)
    }
  }
  @moonplot.svg(p, width~, height~)
}
