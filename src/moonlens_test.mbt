///|
test "differential parity vs python reference waterfall nesting and ema summary" {
  let store = @moonlens.MemLensStore::new()
  store.put_span(@moonlens.SpanRecord::{
    trace_id: "t1",
    span_id: "s1",
    parent_span_id: "",
    name: "agent.run",
    start_ns: 1_000_000_000L,
    end_ns: 1_250_000_000L,
    tokens: 120,
    status: "OK",
    attributes: Map([]),
  })
  store.put_span(@moonlens.SpanRecord::{
    trace_id: "t1",
    span_id: "s2",
    parent_span_id: "s1",
    name: "llm.chat",
    start_ns: 1_020_000_000L,
    end_ns: 1_170_000_000L,
    tokens: 90,
    status: "OK",
    attributes: Map([]),
  })
  store.put_span(@moonlens.SpanRecord::{
    trace_id: "t1",
    span_id: "s3",
    parent_span_id: "s2",
    name: "tool.search",
    start_ns: 1_050_000_000L,
    end_ns: 1_100_000_000L,
    tokens: 30,
    status: "OK",
    attributes: Map([]),
  })
  let (wf, total_tokens) = @moonlens.build_waterfall(
    store.get_trace_spans("t1")[:],
  )
  assert_eq(total_tokens, 240)
  assert_eq(wf[0].depth, 0)
  assert_eq(wf[1].depth, 1)
  assert_eq(wf[2].depth, 2)
  assert_true((wf[0].duration_ms - 250.0).abs() < 1.0e-9)
  assert_true((wf[1].offset_ms - 20.0).abs() < 1.0e-9)
  assert_true((wf[1].share - 0.6).abs() < 1.0e-9)
  assert_true((wf[2].duration_ms - 50.0).abs() < 1.0e-9)
  assert_true((wf[2].share - 0.2).abs() < 1.0e-9)
  let _ = @moonlens.ingest_training_jsonl(
    store, "{\"run_id\":\"runA\",\"step\":1,\"loss\":2.0}\n{\"run_id\":\"runA\",\"step\":2,\"loss\":1.2}\n{\"run_id\":\"runA\",\"step\":3,\"loss\":0.8}\n{\"run_id\":\"runA\",\"step\":4,\"loss\":0.5}\n",
  )
  let summary = @moonlens.summarize_run(
    "runA",
    "loss",
    store.get_run_metrics("runA", "loss")[:],
    alpha=0.5,
  )
  assert_true((summary.min_val - 0.5).abs() < 1.0e-9)
  assert_true((summary.max_val - 2.0).abs() < 1.0e-9)
  assert_true((summary.last_val - 0.5).abs() < 1.0e-9)
  assert_true((summary.ema - 0.85).abs() < 1.0e-9)
}

///|
test "otlp round-trip from moontel, mooneval ingest, moonorm ddl and moongfx raster" {
  let store = @moonlens.MemLensStore::new()
  let tid = b"\xaa\xbb\xcc\xdd\xee\xff\x00\x11\x22\x33\x44\x55\x66\x77\x88\x99"
  let sid = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  let sp : @trace.SpanData = {
    context: {
      trace_id: tid,
      span_id: sid,
      flags: b'\x01',
      state: @trace.empty_trace_state,
      remote: false,
    },
    parent: None,
    name: "root.span",
    kind: @trace.SpanKind::Server,
    start: 2_000_000_000L,
    end: 2_100_000_000L,
    attributes: [("gen_ai.usage.total_tokens", @trace.Value::Int(42L))],
    events: [],
    links: [],
    status: @trace.Status::Ok,
    dropped: @trace.dropped_nothing,
  }
  let otlp_json = @otlp.encode_traces([sp])
  let ingested = @moonlens.ingest_otlp_traces(store, otlp_json)
  assert_eq(ingested, 1)
  assert_eq(store.spans[0].name, "root.span")
  assert_eq(store.spans[0].tokens, 42)
  let ddls = @moonlens.schema_ddl(@orm_query.Dialect::Sqlite)
  assert_eq(ddls.length(), 4)
  assert_true(ddls[0].contains("lens_spans"))
  let c = @mooneval.Case::new(
    "c1",
    Json::string("a"),
    expected=Json::string("a"),
  )
  let rep = @mooneval.evaluate_sync(
    fn(_) { @mooneval.EvalOutput::new(Json::string("a")) },
    [c],
    [@mooneval.exact_scorer()],
  )
  assert_eq(@moonlens.ingest_eval_report(store, "eval1", rep), 1)
  let app = @moonlens.build_dashboard_app(store, tab=Evals)
  let (frame, pixels) = @moonlens.rasterize_dashboard(
    app,
    width=160,
    height=120,
  )
  assert_true(frame.draw.length() > 0)
  assert_eq(pixels.length(), 160 * 120 * 4)
}
