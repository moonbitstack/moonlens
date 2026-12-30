///|
/// Browser-facing replay engine for the moonlens documentation site.
///
/// Every exported function takes and returns plain strings or numbers so the page
/// can drive the real library without knowing MoonBit data shapes.

///|
fn json_error(message : String) -> String {
  @json.Json::object(
    Map([
      ("ok", @json.Json::boolean(false)),
      ("error", @json.Json::string(message)),
    ]),
  ).stringify()
}

///|
fn span_bytes(trace_id : Bytes, span_id : Bytes) -> @trace.TraceContext {
  {
    trace_id,
    span_id,
    flags: b'\x01',
    state: @trace.empty_trace_state,
    remote: false,
  }
}

///|
fn sample_span(
  trace_id : Bytes,
  span_id : Bytes,
  parent : Bytes?,
  name : String,
  start : Int64,
  end : Int64,
  tokens : Int64,
) -> @trace.SpanData {
  {
    context: span_bytes(trace_id, span_id),
    parent,
    name,
    kind: @trace.SpanKind::Internal,
    start,
    end,
    attributes: [("gen_ai.usage.total_tokens", @trace.Value::Int(tokens))],
    events: [],
    links: [],
    status: @trace.Status::Ok,
    dropped: @trace.dropped_nothing,
  }
}

///|
/// The input fixtures for the browser replay workbench. The traces are encoded
/// by moontel/otlp itself, and the training JSONL mirrors the rows moondl writes.
#export_name("sample_inputs")
pub fn sample_inputs() -> String {
  let trace_id = b"\xaa\xbb\xcc\xdd\xee\xff\x00\x11\x22\x33\x44\x55\x66\x77\x88\x99"
  let root_id = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  let llm_id = b"\x11\x12\x13\x14\x15\x16\x17\x18"
  let tool_id = b"\x21\x22\x23\x24\x25\x26\x27\x28"
  let spans = [
    sample_span(
      trace_id,
      root_id,
      None,
      "agent.run",
      1_000_000_000L,
      1_250_000_000L,
      120L,
    ),
    sample_span(
      trace_id,
      llm_id,
      Some(root_id),
      "llm.chat",
      1_020_000_000L,
      1_170_000_000L,
      90L,
    ),
    sample_span(
      trace_id,
      tool_id,
      Some(llm_id),
      "tool.search",
      1_050_000_000L,
      1_100_000_000L,
      30L,
    ),
  ]
  let otlp_json = @otlp.encode_traces(spans)
  let losses = [2.0, 1.62, 1.38, 1.18, 1.02, 0.88, 0.76, 0.65, 0.55, 0.42]
  let grads = [1.84, 1.51, 1.29, 1.12, 0.97, 0.84, 0.73, 0.62, 0.53, 0.41]
  let sb = StringBuilder()
  for i, loss in losses {
    let grad = grads[i]
    let lr = 0.001 - 0.00006 * i.to_double()
    let throughput = 812.5 + 18.0 * i.to_double()
    sb.write_string(
      "{\"run_id\":\"r1\",\"step\":\{i},\"loss\":\{loss},\"grad_norm\":\{grad},\"lr\":\{lr},\"throughput\":\{throughput}}\n",
    )
  }
  @json.Json::object(
    Map([
      ("otlp", @json.Json::string(otlp_json)),
      ("trace_id", @json.Json::string("aabbccddeeff00112233445566778899")),
      ("jsonl", @json.Json::string(sb.to_string())),
      ("run_id", @json.Json::string("r1")),
      ("metric", @json.Json::string("loss")),
      ("alpha", @json.Json::number(0.5)),
      ("eval_total", @json.Json::number(20.0)),
      ("eval_candidate", @json.Json::number(18.0)),
    ]),
  ).stringify()
}

///|
fn solver(
  total : Int32,
  passed : Int32,
) -> (@json.Json) -> @mooneval.EvalOutput raise {
  fn(input) {
    let index = match input {
      @json.Json::Number(n, ..) => n.to_int()
      _ => -1
    }
    let answer = if index >= 0 && index < total && index < passed {
      "answer-\{index}"
    } else {
      "miss"
    }
    @mooneval.EvalOutput::new(@json.Json::string(answer))
  }
}

///|
fn evaluate_run(
  dataset : String,
  total : Int32,
  passed : Int32,
) -> @mooneval.Report raise {
  let cases : Array[@mooneval.Case] = []
  for i = 0; i < total; i = i + 1 {
    cases.push(
      @mooneval.Case::new(
        "q\{i}",
        @json.Json::number(i.to_double()),
        expected=@json.Json::string("answer-\{i}"),
      ),
    )
  }
  @mooneval.evaluate_sync(
    solver(total, passed),
    cases,
    [@mooneval.exact_scorer()],
    dataset_name=dataset,
  )
}

///|
fn op_json(op : @pane_surf.CanvasOp) -> @json.Json {
  match op {
    @pane_surf.CanvasOp::FillRect(x~, y~, w~, h~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("fill_rect")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("w", @json.Json::number(w)),
          ("h", @json.Json::number(h)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::StrokeRect(x~, y~, w~, h~, width~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("stroke_rect")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("w", @json.Json::number(w)),
          ("h", @json.Json::number(h)),
          ("width", @json.Json::number(width)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::FillCircle(cx~, cy~, r~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("fill_circle")),
          ("cx", @json.Json::number(cx)),
          ("cy", @json.Json::number(cy)),
          ("r", @json.Json::number(r)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::DrawText(x~, y~, text~, size~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("draw_text")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("text", @json.Json::string(text)),
          ("size", @json.Json::number(size)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::FillSelectionRect(x~, y~, w~, h~, rtl~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("fill_selection")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("w", @json.Json::number(w)),
          ("h", @json.Json::number(h)),
          ("rtl", @json.Json::boolean(rtl)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::DrawCaret(x~, y~, h~, rtl~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("draw_caret")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("h", @json.Json::number(h)),
          ("rtl", @json.Json::boolean(rtl)),
          ("color", @json.Json::string(color)),
        ]),
      )
    @pane_surf.CanvasOp::DrawPreedit(x~, y~, w~, h~, text~, color~) =>
      @json.Json::object(
        Map([
          ("op", @json.Json::string("draw_preedit")),
          ("x", @json.Json::number(x)),
          ("y", @json.Json::number(y)),
          ("w", @json.Json::number(w)),
          ("h", @json.Json::number(h)),
          ("text", @json.Json::string(text)),
          ("color", @json.Json::string(color)),
        ]),
      )
  }
}

///|
fn dashboard_ops(
  app : @egui_surf.EguiApp,
  width : Double,
  height : Double,
) -> @json.Json raise {
  let vp = @surf_spec.Viewport::new(width, height)
  let raw = @surf_spec.RawInput::new(vp)
  let frame = @egui_surf.step_for_target(
    app,
    raw,
    @egui_surf.TargetProfile::WebHtml,
  )
  let back = @pane_surf.SurfCanvasBackend::new(vp)
  @surf_spec.Backend::present(back, frame)
  let ops : Array[@json.Json] = []
  for op in back.last_ops() {
    ops.push(op_json(op))
  }
  @json.Json::object(
    Map([
      ("width", @json.Json::number(width)),
      ("height", @json.Json::number(height)),
      ("ops", @json.Json::array(ops)),
    ]),
  )
}

///|
/// Run the whole unified replay through one MemLensStore: OTLP traces, a
/// mooneval regression comparison, and moondl training JSONL, then render the
/// SVG charts and all three moonegui dashboard tabs.
#export_name("replay_all")
pub fn replay_all(
  otlp_json : String,
  trace_id : String,
  jsonl : String,
  run_id : String,
  metric : String,
  alpha : Double,
  eval_total : Int32,
  eval_candidate : Int32,
) -> String {
  let store = @moonlens.MemLensStore::new()
  let trace_count = @moonlens.ingest_otlp_traces(store, otlp_json) catch {
    e => return json_error("otlp: \{Show::to_string(e)}")
  }
  let spans = store.get_trace_spans(trace_id) catch {
    e => return json_error("store: \{Show::to_string(e)}")
  }
  let (wf_rows, total_tokens) = @moonlens.build_waterfall(spans[:])
  let wf_svg = @moonlens.render_span_waterfall_svg(
    wf_rows[:],
    width=720.0,
    height=300.0,
  )
  let metric_count = @moonlens.ingest_training_jsonl(store, jsonl) catch {
    e => return json_error("training: \{Show::to_string(e)}")
  }
  let metric_points = store.get_run_metrics(run_id, metric) catch {
    e => return json_error("store: \{Show::to_string(e)}")
  }
  let summary = @moonlens.summarize_run(
    run_id,
    metric,
    metric_points[:],
    alpha~,
  ) catch {
    e => return json_error("summary: \{Show::to_string(e)}")
  }
  let loss_svg = @moonlens.render_loss_curve_svg(
    store,
    [run_id],
    metric,
    width=720.0,
    height=300.0,
  ) catch {
    e => return json_error("plot: \{Show::to_string(e)}")
  }
  let total = if eval_total < 1 { 1 } else { eval_total }
  let passed = if eval_candidate < 0 {
    0
  } else if eval_candidate > total {
    total
  } else {
    eval_candidate
  }
  let baseline_passed = total * 3 / 4
  let eval_a = evaluate_run("mmlu-demo", total, baseline_passed) catch {
    e => return json_error("eval: \{Show::to_string(e)}")
  }
  let eval_b = evaluate_run("mmlu-demo", total, passed) catch {
    e => return json_error("eval: \{Show::to_string(e)}")
  }
  let eval_a_count = @moonlens.ingest_eval_report(store, "run-a", eval_a) catch {
    e => return json_error("eval ingest: \{Show::to_string(e)}")
  }
  let eval_b_count = @moonlens.ingest_eval_report(store, "run-b", eval_b) catch {
    e => return json_error("eval ingest: \{Show::to_string(e)}")
  }
  let eval_rows = @moonlens.LensStore::list_eval_rows(store) catch {
    e => return json_error("store: \{Show::to_string(e)}")
  }
  let eval_svg = @moonlens.render_eval_regression_svg(
    eval_rows[:],
    width=720.0,
    height=300.0,
  )
  let traces_app = @moonlens.build_dashboard_app(
    store,
    tab=@lens_ui.LensTab::Traces,
    trace_id~,
  )
  let evals_app = @moonlens.build_dashboard_app(
    store,
    tab=@lens_ui.LensTab::Evals,
  )
  let experiments_app = @moonlens.build_dashboard_app(
    store,
    tab=@lens_ui.LensTab::Experiments,
    run_id~,
    metric~,
  )
  let traces_ops = dashboard_ops(traces_app, 720.0, 360.0) catch {
    e => return json_error("dashboard: \{Show::to_string(e)}")
  }
  let evals_ops = dashboard_ops(evals_app, 720.0, 360.0) catch {
    e => return json_error("dashboard: \{Show::to_string(e)}")
  }
  let experiments_ops = dashboard_ops(experiments_app, 720.0, 360.0) catch {
    e => return json_error("dashboard: \{Show::to_string(e)}")
  }
  let dashboards = @json.Json::object(
    Map([
      ("traces", traces_ops),
      ("evals", evals_ops),
      ("experiments", experiments_ops),
    ]),
  )
  let waterfall_json = @json.Json::object(
    Map([
      ("ingested", @json.Json::number(trace_count.to_double())),
      ("total_tokens", @json.Json::number(total_tokens.to_double())),
      ("rows", @json.ToJson::to_json(wf_rows)),
      ("svg", @json.Json::string(wf_svg)),
    ]),
  )
  let training_json = @json.Json::object(
    Map([
      ("ingested", @json.Json::number(metric_count.to_double())),
      ("points", @json.Json::number(metric_points.length().to_double())),
      ("summary", @json.ToJson::to_json(summary)),
      ("svg", @json.Json::string(loss_svg)),
    ]),
  )
  let eval_json = @json.Json::object(
    Map([
      ("baseline_passed", @json.Json::number(baseline_passed.to_double())),
      ("candidate_passed", @json.Json::number(passed.to_double())),
      ("total", @json.Json::number(total.to_double())),
      (
        "ingested",
        @json.Json::number((eval_a_count + eval_b_count).to_double()),
      ),
      ("rows", @json.ToJson::to_json(eval_rows)),
      ("svg", @json.Json::string(eval_svg)),
    ]),
  )
  @json.Json::object(
    Map([
      ("ok", @json.Json::boolean(true)),
      ("waterfall", waterfall_json),
      ("eval", eval_json),
      ("training", training_json),
      ("dashboards", dashboards),
    ]),
  ).stringify()
}
