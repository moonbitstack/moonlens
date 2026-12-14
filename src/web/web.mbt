///|
/// Mount the MoonLens observability dashboard onto moonpane HTML and Canvas backends (JS target).
pub fn mount_web_dashboard(
  store : &@store.LensStore,
  tab~ : @ui.LensTab = Traces,
  width~ : Double = 960.0,
  height~ : Double = 640.0,
) -> (String, Array[@pane_surf.CanvasOp]) raise {
  let app = @ui.build_dashboard_app(store, tab~)
  let vp = @surf_spec.Viewport::new(width, height)
  let raw = @surf_spec.RawInput::new(vp)
  let frame = @egui_surf.step_for_target(
    app,
    raw,
    @egui_surf.TargetProfile::WebHtml,
  )
  let html_back = @pane_surf.SurfHtmlBackend::new(vp)
  let canvas_back = @pane_surf.SurfCanvasBackend::new(vp)
  @surf_spec.Backend::present(html_back, frame)
  @surf_spec.Backend::present(canvas_back, frame)
  (html_back.last_html(), canvas_back.last_ops())
}
