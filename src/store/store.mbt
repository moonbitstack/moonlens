///|
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  NotFound(String)
  InvalidSpan(String)
  Storage(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    NotFound(m) => logger.write_string("Refused::NotFound(\{m})")
    InvalidSpan(m) => logger.write_string("Refused::InvalidSpan(\{m})")
    Storage(m) => logger.write_string("Refused::Storage(\{m})")
  }
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct SpanRecord {
  trace_id : String
  span_id : String
  parent_span_id : String
  name : String
  start_ns : Int64
  end_ns : Int64
  tokens : Int32
  status : String
  attributes : Map[String, String]
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct ExperimentRun {
  run_id : String
  kind : String
  model_name : String
  params : Map[String, String]
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct MetricPoint {
  run_id : String
  metric : String
  step : Int32
  value : Double
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct EvalComparisonRow {
  run_id : String
  dataset_name : String
  metric : String
  mean : Double
  pass_rate : Double
  count : Int32
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct WaterfallRow {
  span_id : String
  parent_span_id : String
  name : String
  depth : Int32
  offset_ms : Double
  duration_ms : Double
  share : Double
  tokens : Int32
  status : String
}

///|
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct RunSummary {
  run_id : String
  metric : String
  count : Int32
  min_val : Double
  max_val : Double
  last_val : Double
  ema : Double
}

///|
/// Open storage contract for moonlens telemetry, evaluations, and training runs.
pub(open) trait LensStore {
  fn put_span(Self, SpanRecord) -> Unit raise Refused
  fn get_trace_spans(Self, String) -> Array[SpanRecord] raise Refused
  fn put_run(Self, ExperimentRun) -> Unit raise Refused
  fn put_metric(Self, MetricPoint) -> Unit raise Refused
  fn get_run_metrics(Self, String, String) -> Array[MetricPoint] raise Refused
  fn put_eval_row(Self, EvalComparisonRow) -> Unit raise Refused
  fn list_eval_rows(Self) -> Array[EvalComparisonRow] raise Refused
}

///|
pub struct MemLensStore {
  spans : Array[SpanRecord]
  runs : Map[String, ExperimentRun]
  metrics : Array[MetricPoint]
  evals : Array[EvalComparisonRow]
}

///|
pub fn MemLensStore::put_span(
  self : MemLensStore,
  span : SpanRecord,
) -> Unit raise Refused {
  LensStore::put_span(self, span)
}

///|
pub fn MemLensStore::get_trace_spans(
  self : MemLensStore,
  trace_id : String,
) -> Array[SpanRecord] raise Refused {
  LensStore::get_trace_spans(self, trace_id)
}

///|
pub fn MemLensStore::get_run_metrics(
  self : MemLensStore,
  run_id : String,
  metric : String,
) -> Array[MetricPoint] raise Refused {
  LensStore::get_run_metrics(self, run_id, metric)
}

///|
pub fn MemLensStore::new() -> MemLensStore {
  { spans: [], runs: Map([]), metrics: [], evals: [], }
}

///|
pub impl LensStore for MemLensStore with fn put_span(self, span) {
  if span.end_ns < span.start_ns {
    raise Refused::InvalidSpan("span end_ns < start_ns")
  }
  self.spans.push(span)
}

///|
pub impl LensStore for MemLensStore with fn get_trace_spans(self, trace_id) {
  let out : Array[SpanRecord] = []
  for s in self.spans {
    if s.trace_id == trace_id {
      out.push(s)
    }
  }
  out
}

///|
pub impl LensStore for MemLensStore with fn put_run(self, run) {
  self.runs[run.run_id] = run
}

///|
pub impl LensStore for MemLensStore with fn put_metric(self, pt) {
  self.metrics.push(pt)
}

///|
pub impl LensStore for MemLensStore with fn get_run_metrics(
  self,
  run_id,
  metric,
) {
  let out : Array[MetricPoint] = []
  for m in self.metrics {
    if m.run_id == run_id && m.metric == metric {
      out.push(m)
    }
  }
  out.sort_by(fn(a, b) { a.step.compare(b.step) })
  out
}

///|
pub impl LensStore for MemLensStore with fn put_eval_row(self, row) {
  self.evals.push(row)
}

///|
pub impl LensStore for MemLensStore with fn list_eval_rows(self) {
  self.evals.copy()
}

///|
/// SQL-backed store backed by any moondb Driver.
pub struct DbLensStore {
  driver : &@moondb.Driver
}

///|
pub fn DbLensStore::new(driver : &@moondb.Driver) -> DbLensStore {
  { driver, }
}

///|
/// Generate DDL statements for lens_spans, lens_runs, lens_metrics, and lens_evals via moonorm/schema.
pub fn schema_ddl(dialect : @orm_query.Dialect) -> Array[String] {
  let spans_tbl = @orm_schema.create_table_sql(
    "lens_spans",
    [
      @orm_schema.column(
        "span_id",
        @orm_schema.ColumnType::TextType,
        primary_key=true,
      ),
      @orm_schema.column("trace_id", @orm_schema.ColumnType::TextType),
      @orm_schema.column("parent_span_id", @orm_schema.ColumnType::TextType),
      @orm_schema.column("name", @orm_schema.ColumnType::TextType),
      @orm_schema.column("start_ns", @orm_schema.ColumnType::BigIntType),
      @orm_schema.column("end_ns", @orm_schema.ColumnType::BigIntType),
      @orm_schema.column("tokens", @orm_schema.ColumnType::IntType),
      @orm_schema.column("status", @orm_schema.ColumnType::TextType),
    ],
    dialect,
    if_not_exists=true,
  )
  let runs_tbl = @orm_schema.create_table_sql(
    "lens_runs",
    [
      @orm_schema.column(
        "run_id",
        @orm_schema.ColumnType::TextType,
        primary_key=true,
      ),
      @orm_schema.column("kind", @orm_schema.ColumnType::TextType),
      @orm_schema.column("model_name", @orm_schema.ColumnType::TextType),
      @orm_schema.column("params_json", @orm_schema.ColumnType::JsonType),
    ],
    dialect,
    if_not_exists=true,
  )
  let metrics_tbl = @orm_schema.create_table_sql(
    "lens_metrics",
    [
      @orm_schema.column("run_id", @orm_schema.ColumnType::TextType),
      @orm_schema.column("metric", @orm_schema.ColumnType::TextType),
      @orm_schema.column("step", @orm_schema.ColumnType::IntType),
      @orm_schema.column("value", @orm_schema.ColumnType::RealType),
    ],
    dialect,
    if_not_exists=true,
  )
  let evals_tbl = @orm_schema.create_table_sql(
    "lens_evals",
    [
      @orm_schema.column("run_id", @orm_schema.ColumnType::TextType),
      @orm_schema.column("dataset_name", @orm_schema.ColumnType::TextType),
      @orm_schema.column("metric", @orm_schema.ColumnType::TextType),
      @orm_schema.column("mean", @orm_schema.ColumnType::RealType),
      @orm_schema.column("pass_rate", @orm_schema.ColumnType::RealType),
      @orm_schema.column("count", @orm_schema.ColumnType::IntType),
    ],
    dialect,
    if_not_exists=true,
  )
  [spans_tbl, runs_tbl, metrics_tbl, evals_tbl]
}

///|
pub fn DbLensStore::init_schema(
  self : DbLensStore,
  dialect : @orm_query.Dialect,
) -> Unit raise Refused {
  for stmt in schema_ddl(dialect) {
    let _ = self.driver.execute(stmt, []) catch {
      e => raise Refused::Storage(e.to_string())
    }
  }
}

///|
/// Build nested span waterfall rows with offset_ms, duration_ms, and critical-path share.
pub fn build_waterfall(
  spans : ArrayView[SpanRecord],
) -> (Array[WaterfallRow], Int32) {
  if spans.length() == 0 {
    return ([], 0)
  }
  let by_id : Map[String, SpanRecord] = Map([])
  let mut t0 = spans[0].start_ns
  let mut t1 = spans[0].end_ns
  let mut total_tokens : Int32 = 0
  for s in spans {
    by_id[s.span_id] = s
    if s.start_ns < t0 {
      t0 = s.start_ns
    }
    if s.end_ns > t1 {
      t1 = s.end_ns
    }
    total_tokens = total_tokens + s.tokens
  }
  let total_ms = (t1 - t0).to_double() / 1_000_000.0
  let rows : Array[WaterfallRow] = []
  for s in spans {
    let mut depth : Int32 = 0
    let mut cur = s.parent_span_id
    while cur != "" && by_id.contains(cur) && depth < 64 {
      depth = depth + 1
      cur = by_id.get(cur).unwrap().parent_span_id
    }
    let dur_ms = (s.end_ns - s.start_ns).to_double() / 1_000_000.0
    let off_ms = (s.start_ns - t0).to_double() / 1_000_000.0
    let share = if total_ms > 0.0 { dur_ms / total_ms } else { 0.0 }
    rows.push({
      span_id: s.span_id,
      parent_span_id: s.parent_span_id,
      name: s.name,
      depth,
      offset_ms: off_ms,
      duration_ms: dur_ms,
      share,
      tokens: s.tokens,
      status: s.status,
    })
  }
  (rows, total_tokens)
}

///|
/// Summarize a training/eval metric curve (min, max, last, and exponential moving average).
pub fn summarize_run(
  run_id : String,
  metric : String,
  points : ArrayView[MetricPoint],
  alpha~ : Double = 0.5,
) -> RunSummary raise Refused {
  if points.length() == 0 {
    raise Refused::NotFound("no points for \{run_id}/\{metric}")
  }
  let sorted : Array[MetricPoint] = []
  for p in points {
    sorted.push(p)
  }
  sorted.sort_by(fn(a, b) { a.step.compare(b.step) })
  let mut min_v = sorted[0].value
  let mut max_v = sorted[0].value
  let mut ema = sorted[0].value
  for i = 1; i < sorted.length(); i = i + 1 {
    let v = sorted[i].value
    if v < min_v {
      min_v = v
    }
    if v > max_v {
      max_v = v
    }
    ema = alpha * v + (1.0 - alpha) * ema
  }
  {
    run_id,
    metric,
    count: sorted.length(),
    min_val: min_v,
    max_val: max_v,
    last_val: sorted[sorted.length() - 1].value,
    ema,
  }
}
