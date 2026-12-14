///|
fn main {
  let store = @moonlens.MemLensStore::new()
  let tid = b"\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10"
  let sid = b"\x11\x12\x13\x14\x15\x16\x17\x18"
  let sp : @trace.SpanData = {
    context: {
      trace_id: tid,
      span_id: sid,
      flags: b'\x01',
      state: @trace.empty_trace_state,
      remote: false,
    },
    parent: None,
    name: "agent.run",
    kind: @trace.SpanKind::Internal,
    start: 1_000_000_000L,
    end: 1_200_000_000L,
    attributes: [("gen_ai.usage.total_tokens", @trace.Value::Int(150L))],
    events: [],
    links: [],
    status: @trace.Status::Ok,
    dropped: @trace.dropped_nothing,
  }
  let otlp_json = @otlp.encode_traces([sp])
  let n_spans = try! @moonlens.ingest_otlp_traces(store, otlp_json)
  let n_pts = try! @moonlens.ingest_training_jsonl(
    store, "{\"run_id\":\"r1\",\"step\":1,\"loss\":1.5}\n{\"run_id\":\"r1\",\"step\":2,\"loss\":0.8}\n",
  )
  let c = @mooneval.Case::new(
    "c1",
    Json::string("hi"),
    expected=Json::string("hi"),
  )
  let rep = try! @mooneval.evaluate_sync(
    fn(_) { @mooneval.EvalOutput::new(Json::string("hi")) },
    [c],
    [@mooneval.exact_scorer()],
  )
  let n_eval = try! @moonlens.ingest_eval_report(store, "r1", rep)
  let svg = try! @moonlens.render_loss_curve_svg(store, ["r1"], "loss")
  let app = @moonlens.build_dashboard_app(
    store,
    tab=Experiments,
    run_id="r1",
    metric="loss",
  )
  let (_, pixels) = try! @moonlens.rasterize_dashboard(
    app,
    width=320,
    height=200,
  )
  println(
    "01-observability-hub OK: spans=\{n_spans}, pts=\{n_pts}, evals=\{n_eval}, svg_len=\{svg.length()}, px=\{pixels.length()}",
  )
}
