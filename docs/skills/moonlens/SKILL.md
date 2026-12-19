---
name: moonlens
description: "Self-hosted OTLP observability and experiment comparison platform for MoonBit: ingest moontel traces, mooneval reports and moondl training JSONL, then render SVG charts and a moonegui dashboard."
---

# moonlens

Use `moonbitstack/moonlens` when an application needs one place to store and inspect agent traces, evaluation regressions and training curves. Add `"moonbitstack/moonlens"` to `moon.mod`, then import the root package as `@moonlens`.

## Store training metrics and render a Loss curve

`MemLensStore` is the zero-configuration store. `ingest_training_jsonl` accepts one JSON object per line and counts every recognised metric (`loss`, `grad_norm`, `lr`, `throughput`).

```mbt
test "skill training and loss curve" {
  let store = @moonlens.MemLensStore::new()
  let n = @moonlens.ingest_training_jsonl(
    store,
    "{\"run_id\":\"r1\",\"step\":1,\"loss\":2.0}\n{\"run_id\":\"r1\",\"step\":2,\"loss\":1.0}\n",
  )
  assert_eq(n, 2)
  let summary = @moonlens.summarize_run("r1", "loss", store.get_run_metrics("r1", "loss")[:])
  assert_eq(summary.last_val, 1.0)
  let svg = @moonlens.render_loss_curve_svg(store, ["r1"], "loss")
  assert_eq(svg.contains("<svg"), true)
}
```

## Ingest OTLP spans and build a waterfall

Construct `moontel/trace.SpanData`, encode it with `moontel/otlp`, then pass the JSON to `ingest_otlp_traces`. `build_waterfall` returns rows with `depth`, `offset_ms`, `duration_ms`, `share` and `tokens`, plus the trace token total.

```mbt
test "skill otlp waterfall" {
  let store = @moonlens.MemLensStore::new()
  let tid = b"\xaa\xbb\xcc\xdd\xee\xff\x00\x11\x22\x33\x44\x55\x66\x77\x88\x99"
  let sid = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  let sp : @trace.SpanData = {
    context: { trace_id: tid, span_id: sid, flags: b'\x01', state: @trace.empty_trace_state, remote: false },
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
  let ingested = @moonlens.ingest_otlp_traces(store, otlp_json)
  assert_eq(ingested, 1)
  let (rows, tokens) = @moonlens.build_waterfall(store.get_trace_spans("aabbccddeeff00112233445566778899")[:])
  assert_eq(rows.length(), 1)
  assert_eq(tokens, 150)
}
```

## Ingest an evaluation report

Evaluate cases with `mooneval`, then store the report under a run identifier. Each metric summary becomes one `EvalComparisonRow`.

<!-- snippet imports: "moonbitlang/core/json" @json -->

```mbt
test "skill eval report" {
  let store = @moonlens.MemLensStore::new()
  let c = @mooneval.Case::new("q1", @json.Json::string("a"), expected=@json.Json::string("a"))
  let report = @mooneval.evaluate_sync(
    fn(_) { @mooneval.EvalOutput::new(@json.Json::string("a")) },
    [c],
    [@mooneval.exact_scorer()],
    dataset_name="demo",
  )
  assert_eq(@moonlens.ingest_eval_report(store, "run-a", report), 1)
  let rows = @moonlens.LensStore::list_eval_rows(store)
  let svg = @moonlens.render_eval_regression_svg(rows[:])
  assert_eq(svg.contains("<svg"), true)
}
```

## Serve the HTTP endpoints

`build_api(store)` returns a `moonapi.App` with `POST /v1/traces`, `POST /v1/experiments/jsonl`, `GET /api/traces/{trace_id}/waterfall` and `GET /api/compare`. Use `to_asgi(store)` when an ASGI server should host the same routes.

## Things to watch

- `build_waterfall` expects spans for one trace; filter with `store.get_trace_spans(trace_id)` first.
- `summarize_run` raises `Refused::NotFound` for an empty metric series and sorts points by `step` before computing the EMA; its default `alpha` is `0.5`.
- OTLP token counts are read from `gen_ai.usage.total_tokens` or `tokens`; spans with `end_ns < start_ns` are rejected as `Refused::InvalidSpan`.
- `ingest_training_jsonl` counts every metric it stores, so one line with four metrics adds four to the returned total.
- On the JS target use `@moonlens/web.mount_web_dashboard`; on native use `@moonlens/desktop.step_native_frame`.
