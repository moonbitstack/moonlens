///|
/// Errors raised by `LensStore` implementations and summary helpers.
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
/// Normalized OTLP span record stored in moonlens.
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
/// Metadata record for a training or evaluation experiment run.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct ExperimentRun {
  run_id : String
  kind : String
  model_name : String
  params : Map[String, String]
}

///|
/// Single scalar telemetry point for an experiment run.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct MetricPoint {
  run_id : String
  metric : String
  step : Int32
  value : Double
}

///|
/// Flattened evaluation summary row for cross-run regression comparison.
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
/// Derived waterfall layout entry computed from a trace's spans.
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
/// Aggregated statistics for a training or evaluation metric series.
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
/// Generate DDL statements for lens_spans, lens_runs, lens_metrics, and lens_evals
/// using an open `@moondb.DialectSpec`.
pub fn schema_ddl(dialect : @moondb.DialectSpec) -> Array[String] {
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
