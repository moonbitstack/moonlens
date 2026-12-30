///|
/// Errors raised during OTLP, JSONL, or evaluation report ingestion.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Malformed(String)
  StoreErr(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    Malformed(m) => logger.write_string("Refused::Malformed(\{m})")
    StoreErr(m) => logger.write_string("Refused::StoreErr(\{m})")
  }
}

///|
/// Layered runtime configuration for moonlens powered by `@moonknob.Merge`.
/// Supports `Preset < Config < Flat` precedence across ingest, storage, and
/// interpretability defaults.
#derive(Eq, @debug.Debug)
pub(all) struct LensConfig {
  max_traces : Int32
  batch_size : Int32
  sample_rate : Double
  retention_hours : Int32
  ig_steps : Int32
  sae_k : Int32
}

///|
/// Default production-safe configuration preset.
pub fn LensConfig::default() -> LensConfig {
  {
    max_traces: 10000,
    batch_size: 256,
    sample_rate: 1.0,
    retention_hours: 168,
    ig_steps: 32,
    sae_k: 16,
  }
}

///|
/// Merge a base configuration with an override configuration using `@moonknob.Merge`.
pub fn LensConfig::merge(
  base : LensConfig,
  over : LensConfig,
  wins~ : @moonknob.Wins = @moonknob.Wins::Extra,
) -> LensConfig {
  let m = @moonknob.Merge::new(wins)
  {
    max_traces: m.pick("max_traces", base.max_traces, Some(over.max_traces)),
    batch_size: m.pick("batch_size", base.batch_size, Some(over.batch_size)),
    sample_rate: m.pick("sample_rate", base.sample_rate, Some(over.sample_rate)),
    retention_hours: m.pick(
      "retention_hours",
      base.retention_hours,
      Some(over.retention_hours),
    ),
    ig_steps: m.pick("ig_steps", base.ig_steps, Some(over.ig_steps)),
    sae_k: m.pick("sae_k", base.sae_k, Some(over.sae_k)),
  }
}

///|
fn json_str(
  obj : Map[String, @json.Json],
  key : String,
  default~ : String = "",
) -> String {
  match obj.get(key) {
    Some(String(s)) => s
    _ => default
  }
}

///|
fn json_i64(obj : Map[String, @json.Json], key : String) -> Int64 {
  match obj.get(key) {
    Some(Number(n, ..)) => n.to_int64()
    Some(String(s)) => {
      let mut acc : Int64 = 0L
      for ch in s {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
        }
      }
      acc
    }
    _ => 0L
  }
}

///|
fn parse_otlp_attrs(arr : Array[@json.Json]) -> (Map[String, String], Int32) {
  let attrs : Map[String, String] = Map([])
  let mut tokens : Int32 = 0
  for item in arr {
    guard item is Object(m) else { continue }
    let k = json_str(m, "key")
    match m.get("value") {
      Some(Object(vm)) =>
        match vm.get("stringValue") {
          Some(String(sv)) => attrs[k] = sv
          _ =>
            match vm.get("intValue") {
              Some(Number(nv, ..)) => {
                let iv = nv.to_int()
                attrs[k] = iv.to_string()
                if k == "gen_ai.usage.total_tokens" || k == "tokens" {
                  tokens = tokens + iv
                }
              }
              Some(String(sv)) => {
                attrs[k] = sv
                if k == "gen_ai.usage.total_tokens" || k == "tokens" {
                  let parsed = json_i64(vm, "intValue").to_int()
                  tokens = tokens + parsed
                }
              }
              _ => ()
            }
        }
      _ => ()
    }
  }
  (attrs, tokens)
}

///|
/// Ingest standard OTLP traces JSON (compatible with moontel/otlp.encode_traces).
pub fn ingest_otlp_traces(
  store : &@store.LensStore,
  json_str_in : String,
) -> Int32 raise Refused {
  let root = @moonjson.loads(json_str_in, flavor=@moonjson.strict) catch {
    _ => raise Refused::Malformed("invalid OTLP JSON")
  }
  guard root is Object(rm) else {
    raise Refused::Malformed("expected OTLP JSON object")
  }
  let res_spans = match rm.get("resourceSpans") {
    Some(Array(a)) => a
    _ => raise Refused::Malformed("missing resourceSpans")
  }
  let mut count : Int32 = 0
  for rs in res_spans {
    guard rs is Object(rsm) else { continue }
    let scope_spans = match rsm.get("scopeSpans") {
      Some(Array(a)) => a
      _ => continue
    }
    for ss in scope_spans {
      guard ss is Object(ssm) else { continue }
      let spans = match ssm.get("spans") {
        Some(Array(a)) => a
        _ => continue
      }
      for sp in spans {
        guard sp is Object(spm) else { continue }
        let trace_id = json_str(spm, "traceId")
        let span_id = json_str(spm, "spanId")
        let parent_span_id = json_str(spm, "parentSpanId")
        let name = json_str(spm, "name")
        let start_ns = json_i64(spm, "startTimeUnixNano")
        let end_ns = json_i64(spm, "endTimeUnixNano")
        let (attrs, tokens) = match spm.get("attributes") {
          Some(Array(a)) => parse_otlp_attrs(a)
          _ => (Map([]), 0)
        }
        let status = match spm.get("status") {
          Some(Object(st)) => json_str(st, "code", default="UNSET")
          _ => "UNSET"
        }
        store.put_span({
          trace_id,
          span_id,
          parent_span_id,
          name,
          start_ns,
          end_ns,
          tokens,
          status,
          attributes: attrs,
        }) catch {
          e => raise Refused::StoreErr(Show::to_string(e))
        }
        count = count + 1
      }
    }
  }
  count
}

///|
/// Ingest moondl/JsonlCallback-compatible training experiment JSONL lines.
pub fn ingest_training_jsonl(
  store : &@store.LensStore,
  jsonl : String,
) -> Int32 raise Refused {
  let mut count : Int32 = 0
  for line_view in jsonl.split("\n") {
    let line = line_view.trim().to_owned()
    if line == "" {
      continue
    }
    let obj = @moonjson.loads(line, flavor=@moonjson.strict) catch {
      _ => raise Refused::Malformed("invalid JSONL line")
    }
    guard obj is Object(m) else {
      raise Refused::Malformed("expected JSON object line")
    }
    let run_id = json_str(m, "run_id", default="default-run")
    let step : Int32 = match m.get("step") {
      Some(Number(n, ..)) => n.to_int()
      _ => 0
    }
    for key in ["loss", "grad_norm", "lr", "throughput"] {
      match m.get(key) {
        Some(Number(v, ..)) => {
          store.put_metric({ run_id, metric: key, step, value: v, }) catch {
            e => raise Refused::StoreErr(Show::to_string(e))
          }
          count = count + 1
        }
        _ => ()
      }
    }
  }
  count
}

///|
/// Ingest a mooneval Report into the store's evaluation comparison table.
pub fn ingest_eval_report(
  store : &@store.LensStore,
  run_id : String,
  report : @mooneval.Report,
) -> Int32 raise Refused {
  let mut count : Int32 = 0
  for s in report.summaries {
    store.put_eval_row({
      run_id,
      dataset_name: report.dataset_name,
      metric: s.name,
      mean: s.mean,
      pass_rate: s.pass_rate,
      count: s.count,
    }) catch {
      e => raise Refused::StoreErr(Show::to_string(e))
    }
    count = count + 1
  }
  count
}
