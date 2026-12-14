///|
#derive(Eq)
pub(all) enum LensTab {
  Traces
  Evals
  Experiments
}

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
/// Render span waterfall durations as a horizontal/categorical bar chart SVG via moonplot.
pub fn render_span_waterfall_svg(
  rows : ArrayView[@store.WaterfallRow],
  width~ : Double = 720.0,
  height~ : Double = 360.0,
) -> String {
  let labels : Array[String] = []
  let durs : Array[Double] = []
  for r in rows {
    labels.push(r.name)
    durs.push(r.duration_ms)
  }
  let p = @moonplot.plot()
    .title("Trace Waterfall (ms)")
    .geom_bar(labels, durs, name="duration_ms")
  @moonplot.svg(p, width~, height~)
}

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

///|
/// Build an interactive moonegui dashboard app for Traces / Evals / Experiments.
pub fn build_dashboard_app(
  store : &@store.LensStore,
  tab~ : LensTab = Traces,
  trace_id~ : String = "",
  run_id~ : String = "",
  metric~ : String = "loss",
) -> @egui_surf.EguiApp {
  let spans = if trace_id != "" {
    store.get_trace_spans(trace_id) catch {
      _ => []
    }
  } else {
    []
  }
  let (wf_rows, total_tokens) = @store.build_waterfall(spans[:])
  let evals = store.list_eval_rows() catch { _ => [] }
  let pts = if run_id != "" {
    store.get_run_metrics(run_id, metric) catch {
      _ => []
    }
  } else {
    []
  }
  @egui_surf.EguiApp::new(
    fn(ui) {
      let _ = @egui_widget.heading(ui, "MoonLens Observability Hub")
      match tab {
        Traces => {
          let _ = @egui_widget.badge(
            ui,
            "Traces: \{wf_rows.length()} spans, \{total_tokens} tokens",
          )
          for r in wf_rows {
            let _ = @egui_widget.label(
              ui,
              "[d=\{r.depth}] \{r.name}: \{r.duration_ms}ms",
            )
          }
        }
        Evals => {
          let _ = @egui_widget.badge(ui, "Evals: \{evals.length()} rows")
          for e in evals {
            let _ = @egui_widget.label(
              ui,
              "\{e.run_id} / \{e.metric}: mean=\{e.mean}",
            )
          }
        }
        Experiments => {
          let _ = @egui_widget.badge(
            ui,
            "Run \{run_id} (\{metric}): \{pts.length()} steps",
          )
          for pt in pts {
            let _ = @egui_widget.label(ui, "step=\{pt.step}: \{pt.value}")
          }
        }
      }
    },
    title=Some("MoonLens"),
  )
}

///|
/// Render a dashboard EguiApp into a moonsurf Frame and rasterize RGBA bytes via moongfx.
pub fn rasterize_dashboard(
  app : @egui_surf.EguiApp,
  width~ : Int32 = 800,
  height~ : Int32 = 480,
) -> (@surf_spec.Frame, Array[Byte]) raise {
  let vp = @surf_spec.Viewport::new(width.to_double(), height.to_double())
  let raw = @surf_spec.RawInput::new(vp)
  let frame = @egui_surf.step_for_target(
    app,
    raw,
    @egui_surf.TargetProfile::DesktopSoft,
  )
  let back = @gfx_surf.SoftSurfBackend::new(vp)
  @surf_spec.Backend::present(back, frame)
  (frame, back.pixels())
}
