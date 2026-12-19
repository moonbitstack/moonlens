///|
fn test_span(
  trace_id : String,
  span_id : String,
  parent_span_id : String,
  name : String,
  start_ns : Int64,
  end_ns : Int64,
  tokens : Int32,
) -> @moonlens.SpanRecord {
  {
    trace_id,
    span_id,
    parent_span_id,
    name,
    start_ns,
    end_ns,
    tokens,
    status: "OK",
    attributes: Map([]),
  }
}

///|
test "waterfall handles empty input, orphans, cycles and zero length traces" {
  let no_spans : Array[@moonlens.SpanRecord] = []
  let (empty_rows, empty_tokens) = @moonlens.build_waterfall(no_spans[:])
  assert_eq(empty_rows.length(), 0)
  assert_eq(empty_tokens, 0)
  let store = @moonlens.MemLensStore::new()
  store.put_span(
    test_span("t1", "s1", "missing-parent", "orphan", 500L, 600L, 7),
  )
  let (rows, tokens) = @moonlens.build_waterfall(store.get_trace_spans("t1")[:])
  assert_eq(rows.length(), 1)
  assert_eq(tokens, 7)
  assert_eq(rows[0].depth, 0)
  assert_eq(rows[0].offset_ms, 0.0)
  assert_eq(rows[0].duration_ms, 0.0001)
  assert_eq(rows[0].share, 1.0)
  let cyclic = [
    test_span("t2", "a", "b", "a", 0L, 1_000_000L, 1),
    test_span("t2", "b", "a", "b", 0L, 1_000_000L, 1),
  ]
  let (cyclic_rows, cyclic_tokens) = @moonlens.build_waterfall(cyclic[:])
  assert_eq(cyclic_rows[0].depth, 64)
  assert_eq(cyclic_rows[1].depth, 64)
  assert_eq(cyclic_tokens, 2)
  let zero = [test_span("t3", "z", "", "zero", 42L, 42L, 0)]
  let (zero_rows, _) = @moonlens.build_waterfall(zero[:])
  assert_eq(zero_rows[0].share, 0.0)
  assert_eq(zero_rows[0].duration_ms, 0.0)
}

///|
test "summarize_run sorts out-of-order steps, honours alpha and refuses empty series" {
  let store = @moonlens.MemLensStore::new()
  let n = @moonlens.ingest_training_jsonl(
    store, "{\"run_id\":\"r\",\"step\":3,\"loss\":0.0}\n{\"run_id\":\"r\",\"step\":1,\"loss\":1.5}\n{\"run_id\":\"r\",\"step\":2,\"loss\":0.5}\n",
  )
  assert_eq(n, 3)
  let points = store.get_run_metrics("r", "loss")
  assert_eq(points[0].step, 1)
  assert_eq(points[1].step, 2)
  assert_eq(points[2].step, 3)
  let summary = @moonlens.summarize_run("r", "loss", points[:], alpha=0.5)
  assert_eq(summary.count, 3)
  assert_eq(summary.min_val, 0.0)
  assert_eq(summary.max_val, 1.5)
  assert_eq(summary.last_val, 0.0)
  assert_true((summary.ema - 0.5).abs() < 1.0e-12)
  let flat = @moonlens.summarize_run("r", "loss", points[:], alpha=1.0)
  assert_eq(flat.ema, 0.0)
  let missing = Ok(@moonlens.summarize_run("r", "loss", [])) catch {
    e => Err(e)
  }
  assert_true(missing is Err(_))
}

///|
test "training jsonl counts each metric, ignores blank lines and rejects malformed input" {
  let store = @moonlens.MemLensStore::new()
  let n = @moonlens.ingest_training_jsonl(
    store, "\n{\"run_id\":\"r2\",\"step\":2,\"loss\":1.0,\"grad_norm\":0.5,\"lr\":0.01,\"throughput\":100}\n   \n",
  )
  assert_eq(n, 4)
  let points = store.get_run_metrics("r2", "grad_norm")
  assert_eq(points.length(), 1)
  assert_eq(points[0].value, 0.5)
  let empty = @moonlens.ingest_training_jsonl(
    store, "{\"run_id\":\"r3\",\"step\":0}\n",
  )
  assert_eq(empty, 0)
  let bad = Ok(@moonlens.ingest_training_jsonl(store, "not json")) catch {
    e => Err(e)
  }
  assert_true(bad is Err(_))
  let bad_shape = Ok(@moonlens.ingest_training_jsonl(store, "[1,2]")) catch {
    e => Err(e)
  }
  assert_true(bad_shape is Err(_))
}

///|
test "store rejects invalid spans and malformed otlp documents" {
  let store = @moonlens.MemLensStore::new()
  let rejected = Ok(
    store.put_span(test_span("t1", "s1", "", "bad", 200L, 100L, 1)),
  ) catch {
    e => Err(e)
  }
  assert_true(rejected is Err(_))
  assert_eq(store.spans.length(), 0)
  let bad_json = Ok(@moonlens.ingest_otlp_traces(store, "{")) catch {
    e => Err(e)
  }
  assert_true(bad_json is Err(_))
  let missing = Ok(@moonlens.ingest_otlp_traces(store, "{}")) catch {
    e => Err(e)
  }
  assert_true(missing is Err(_))
  assert_eq(@moonlens.ingest_otlp_traces(store, "{\"resourceSpans\":[]}"), 0)
  let tid = b"\xaa\xbb\xcc\xdd\xee\xff\x00\x11\x22\x33\x44\x55\x66\x77\x88\x99"
  let sid = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  let inverted : @trace.SpanData = {
    context: {
      trace_id: tid,
      span_id: sid,
      flags: b'\x01',
      state: @trace.empty_trace_state,
      remote: false,
    },
    parent: None,
    name: "bad.span",
    kind: @trace.SpanKind::Internal,
    start: 200L,
    end: 100L,
    attributes: [],
    events: [],
    links: [],
    status: @trace.Status::Ok,
    dropped: @trace.dropped_nothing,
  }
  let inverted_json = @otlp.encode_traces([inverted])
  let refused = Ok(@moonlens.ingest_otlp_traces(store, inverted_json)) catch {
    e => Err(e)
  }
  assert_true(refused is Err(_))
  assert_eq(store.spans.length(), 0)
}

///|
test "eval ingestion stores every scorer summary and renders regression bars" {
  let store = @moonlens.MemLensStore::new()
  let c1 = @mooneval.Case::new(
    "q1",
    Json::string("a"),
    expected=Json::string("a"),
  )
  let c2 = @mooneval.Case::new(
    "q2",
    Json::string("b"),
    expected=Json::string("b"),
  )
  let report = @mooneval.evaluate_sync(
    fn(input) { @mooneval.EvalOutput::new(input) },
    [c1, c2],
    [
      @mooneval.exact_scorer(name="exact_a"),
      @mooneval.exact_scorer(name="exact_b"),
    ],
    dataset_name="demo",
  )
  assert_eq(@moonlens.ingest_eval_report(store, "run-a", report), 2)
  let rows = @moonlens.LensStore::list_eval_rows(store)
  assert_eq(rows.length(), 2)
  assert_eq(rows[0].run_id, "run-a")
  assert_eq(rows[0].dataset_name, "demo")
  assert_eq(rows[0].mean, 1.0)
  assert_eq(rows[0].pass_rate, 1.0)
  assert_eq(rows[0].count, 2)
  assert_true(rows[0].metric != rows[1].metric)
  let svg = @moonlens.render_eval_regression_svg(
    rows[:],
    width=640.0,
    height=320.0,
  )
  assert_true(svg.contains("<svg"))
  assert_true(svg.contains("Eval Regression Comparison"))
}

///|
test "svg renderers, schema ddl and api routes are exposed" {
  let store = @moonlens.MemLensStore::new()
  let _ = @moonlens.ingest_training_jsonl(
    store, "{\"run_id\":\"r1\",\"step\":1,\"loss\":2.0}\n{\"run_id\":\"r1\",\"step\":2,\"loss\":1.0}\n",
  )
  store.put_span(test_span("t1", "s1", "", "agent.run", 0L, 1_000_000L, 12))
  let (rows, tokens) = @moonlens.build_waterfall(store.get_trace_spans("t1")[:])
  assert_eq(tokens, 12)
  let wf_svg = @moonlens.render_span_waterfall_svg(
    rows[:],
    width=400.0,
    height=200.0,
  )
  let loss_svg = @moonlens.render_loss_curve_svg(store, ["r1"], "loss")
  assert_true(wf_svg.contains("<svg"))
  assert_true(loss_svg.contains("<svg"))
  assert_true(loss_svg.contains("Experiment Curve: loss"))
  let ddls = @moonlens.schema_ddl(@orm_query.Dialect::Sqlite)
  assert_eq(ddls.length(), 4)
  let joined = ddls.join("\n")
  assert_true(joined.contains("lens_spans"))
  assert_true(joined.contains("lens_runs"))
  assert_true(joined.contains("lens_metrics"))
  assert_true(joined.contains("lens_evals"))
  let app = @moonlens.build_api(store)
  let routes = app.routes()
  let paths : Array[String] = []
  for route in routes {
    paths.push(route.path)
  }
  assert_true(paths.contains("/v1/traces"))
  assert_true(paths.contains("/v1/experiments/jsonl"))
  assert_true(paths.contains("/api/traces/{trace_id}/waterfall"))
  assert_true(paths.contains("/api/compare"))
}
