///|
test "ui: drift PSI and Jensen-Shannon detect distribution shift" {
  let base = [50.0, 40.0, 10.0]
  let shifted = [5.0, 15.0, 80.0]
  assert_true(@ui.drift_psi(base, base) < 1.0e-6)
  assert_true(@ui.drift_psi(base, shifted) > 0.25)
  assert_true(@ui.jensen_shannon(base, base) < 1.0e-6)
  assert_true(@ui.jensen_shannon(base, shifted) > 0.1)
  let svg = @ui.render_drift_svg(["a", "b", "c"], base, shifted)
  assert_true(svg.contains("<svg"))
}
