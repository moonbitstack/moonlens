///|
pub using @store {
  build_waterfall,
  latency_percentiles,
  schema_ddl,
  summarize_run,
  trace_token_totals,
  trait LensStore,
  type AsyncDbLensStore,
  type DbLensStore,
  type EvalComparisonRow,
  type ExperimentRun,
  type MemLensStore,
  type MetricPoint,
  type RunSummary,
  type SpanRecord,
  type WaterfallRow,
}

///|
pub using @ingest {
  build_api,
  ingest_eval_report,
  ingest_otlp_traces,
  ingest_training_jsonl,
  to_asgi,
  type LensConfig,
  type SpanBatch,
}

///|
pub using @ui {
  build_dashboard_app,
  drift_psi,
  jensen_shannon,
  rasterize_dashboard,
  render_drift_svg,
  render_eval_regression_svg,
  render_logit_lens_svg,
  render_loss_curve_svg,
  render_parallel_coords_svg,
  render_patch_curve_svg,
  render_span_waterfall_svg,
  render_token_attr_svg,
  type LensTab,
}

///|
pub using @attr {
  attention_flow,
  attention_rollout,
  deep_lift,
  eigen_cam,
  grad_cam,
  integrated_gradients,
  kernel_shap,
  lime_explain,
  smooth_grad,
  tree_shap_explain,
  var_grad,
  trait DiffProbe,
  trait ModelProbe,
  type AttrResult,
  type ClosureDiffProbe,
  type ClosureProbe,
}

///|
pub using @mech {
  ablate_head,
  activation_patch,
  logit_lens,
  patch_recovery,
  trait HookFilter,
  type ActivationCache,
  type HookPoint,
  type LensToken,
  type LogitLensStep,
  type PatchResult,
  type TunedLens,
}

///|
pub using @sae {
  apply_steering_chain,
  encode_nd,
  type FeatureDict,
  type SaeDict,
  type SaeKind,
  type SaeMetrics,
  type SteeringHook,
}

///|
pub using @explain {
  dpp_diversity,
  fit_concept_vector,
  generate_dice,
  knn_shapley,
  tcav_score,
  tcav_significance,
  tracin_influence,
  type ConceptVector,
  type DiceConfig,
  type DiceResult,
  type TcavReport,
}
