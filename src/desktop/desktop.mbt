///|
/// Render one MoonLens dashboard frame into a native moonapp RGBA Frame (Native target).
pub fn step_native_frame(
  store : &@store.LensStore,
  bridge : @app_surf.EventBridge,
  events : Array[@moonapp.Event],
  tab~ : @ui.LensTab = Traces,
) -> @moonapp.Frame raise {
  let app = @ui.build_dashboard_app(store, tab~)
  let raw = bridge.feed(events)
  let frame = @egui_surf.step_for_target(
    app,
    raw,
    @egui_surf.TargetProfile::DesktopSoft,
  )
  let vp = bridge.viewport()
  let back = @gfx_surf.SoftSurfBackend::new(vp)
  @surf_spec.Backend::present(back, frame)
  @app_surf.blit_rgba_to_frame(
    back.pixels(),
    vp.width.to_int(),
    vp.height.to_int(),
  )
}
