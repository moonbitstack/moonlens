///|
/// Synchronous SQL-backed store using any `@moondb.Driver` and `@moondb.DialectSpec`.
pub struct DbLensStore {
  driver : &@moondb.Driver
  dialect : @moondb.DialectSpec
}

///|
pub fn DbLensStore::new(
  driver : &@moondb.Driver,
  dialect~ : @moondb.DialectSpec = @moondb.sqlite_spec,
) -> DbLensStore {
  { driver, dialect, }
}

///|
/// Create the four moonlens tables in the configured SQL dialect.
pub fn DbLensStore::init_schema(
  self : DbLensStore,
  dialect? : @moondb.DialectSpec,
) -> Unit raise Refused {
  let spec = dialect.unwrap_or(self.dialect)
  for stmt in schema_ddl(spec) {
    let _ = self.driver.execute(stmt, []) catch {
      e => raise Refused::Storage(e.to_string())
    }
  }
}

///|
fn row_str(row : @moondb.Row, idx : Int32) -> String {
  let v = row.get(idx) catch { _ => return "" }
  match v {
    @moondb.Value::Text(s) => s
    _ => ""
  }
}

///|
fn row_i64(row : @moondb.Row, idx : Int32) -> Int64 {
  let v = row.get(idx) catch { _ => return 0L }
  match v {
    @moondb.Value::Int64(n) => n
    @moondb.Value::Int(n) => n.to_int64()
    _ => 0L
  }
}

///|
fn row_f64(row : @moondb.Row, idx : Int32) -> Double {
  let v = row.get(idx) catch { _ => return 0.0 }
  match v {
    @moondb.Value::Double(d) => d
    @moondb.Value::Float(f) => f.to_double()
    @moondb.Value::Int64(n) => n.to_double()
    @moondb.Value::Int(n) => n.to_double()
    _ => 0.0
  }
}

///|
fn placeholders(spec : @moondb.DialectSpec, n : Int32) -> String {
  let parts : Array[String] = []
  for i = 1; i <= n; i = i + 1 {
    parts.push(spec.placeholder(i))
  }
  parts.join(", ")
}

///|
fn insert_span_sql(spec : @moondb.DialectSpec) -> String {
  "INSERT INTO lens_spans (span_id, trace_id, parent_span_id, name, start_ns, end_ns, tokens, status) VALUES (" +
  placeholders(spec, 8) +
  ")"
}

///|
fn span_params(span : SpanRecord) -> Array[@moondb.Value] {
  [
    @moondb.Value::Text(span.span_id),
    @moondb.Value::Text(span.trace_id),
    @moondb.Value::Text(span.parent_span_id),
    @moondb.Value::Text(span.name),
    @moondb.Value::Int64(span.start_ns),
    @moondb.Value::Int64(span.end_ns),
    @moondb.Value::Int(span.tokens),
    @moondb.Value::Text(span.status),
  ]
}

///|
fn decode_span_row(row : @moondb.Row) -> SpanRecord {
  {
    span_id: row_str(row, 0),
    trace_id: row_str(row, 1),
    parent_span_id: row_str(row, 2),
    name: row_str(row, 3),
    start_ns: row_i64(row, 4),
    end_ns: row_i64(row, 5),
    tokens: row_i64(row, 6).to_int(),
    status: row_str(row, 7),
    attributes: Map([]),
  }
}

///|
fn decode_metric_row(row : @moondb.Row) -> MetricPoint {
  {
    run_id: row_str(row, 0),
    metric: row_str(row, 1),
    step: row_i64(row, 2).to_int(),
    value: row_f64(row, 3),
  }
}

///|
fn decode_eval_row(row : @moondb.Row) -> EvalComparisonRow {
  {
    run_id: row_str(row, 0),
    dataset_name: row_str(row, 1),
    metric: row_str(row, 2),
    mean: row_f64(row, 3),
    pass_rate: row_f64(row, 4),
    count: row_i64(row, 5).to_int(),
  }
}

///|
pub impl LensStore for DbLensStore with fn put_span(self, span) {
  if span.end_ns < span.start_ns {
    raise Refused::InvalidSpan("span end_ns < start_ns")
  }
  let _ = self.driver.execute(insert_span_sql(self.dialect), span_params(span)) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub impl LensStore for DbLensStore with fn get_trace_spans(self, trace_id) {
  let sql = "SELECT span_id, trace_id, parent_span_id, name, start_ns, end_ns, tokens, status FROM lens_spans WHERE trace_id = " +
    self.dialect.placeholder(1)
  let rows = self.driver.query(sql, [@moondb.Value::Text(trace_id)]) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_span_row)
}

///|
pub impl LensStore for DbLensStore with fn put_run(self, run) {
  let sql = "INSERT INTO lens_runs (run_id, kind, model_name, params_json) VALUES (" +
    placeholders(self.dialect, 4) +
    ")"
  let params_json = @moonjson.dumps(@json.ToJson::to_json(run.params))
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(run.run_id),
    @moondb.Value::Text(run.kind),
    @moondb.Value::Text(run.model_name),
    @moondb.Value::Text(params_json),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub impl LensStore for DbLensStore with fn put_metric(self, pt) {
  let sql = "INSERT INTO lens_metrics (run_id, metric, step, value) VALUES (" +
    placeholders(self.dialect, 4) +
    ")"
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(pt.run_id),
    @moondb.Value::Text(pt.metric),
    @moondb.Value::Int(pt.step),
    @moondb.Value::Double(pt.value),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub impl LensStore for DbLensStore with fn get_run_metrics(self, run_id, metric) {
  let sql = "SELECT run_id, metric, step, value FROM lens_metrics WHERE run_id = " +
    self.dialect.placeholder(1) +
    " AND metric = " +
    self.dialect.placeholder(2) +
    " ORDER BY step ASC"
  let rows = self.driver.query(sql, [
    @moondb.Value::Text(run_id),
    @moondb.Value::Text(metric),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_metric_row)
}

///|
pub impl LensStore for DbLensStore with fn put_eval_row(self, row) {
  let sql = "INSERT INTO lens_evals (run_id, dataset_name, metric, mean, pass_rate, count) VALUES (" +
    placeholders(self.dialect, 6) +
    ")"
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(row.run_id),
    @moondb.Value::Text(row.dataset_name),
    @moondb.Value::Text(row.metric),
    @moondb.Value::Double(row.mean),
    @moondb.Value::Double(row.pass_rate),
    @moondb.Value::Int(row.count),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub impl LensStore for DbLensStore with fn list_eval_rows(self) {
  let sql = "SELECT run_id, dataset_name, metric, mean, pass_rate, count FROM lens_evals"
  let rows = self.driver.query(sql, []) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_eval_row)
}

///|
/// Asynchronous SQL-backed store using any `@moondb.AsyncDriver` and
/// `@moondb.DialectSpec` (supports SQLite, Postgres, ClickHouse, DuckDB, etc.).
pub struct AsyncDbLensStore {
  driver : &@moondb.AsyncDriver
  dialect : @moondb.DialectSpec
}

///|
pub fn AsyncDbLensStore::new(
  driver : &@moondb.AsyncDriver,
  dialect~ : @moondb.DialectSpec = @moondb.sqlite_spec,
) -> AsyncDbLensStore {
  { driver, dialect, }
}

///|
pub async fn AsyncDbLensStore::init_schema(
  self : AsyncDbLensStore,
  dialect? : @moondb.DialectSpec,
) -> Unit raise Refused {
  let spec = dialect.unwrap_or(self.dialect)
  for stmt in schema_ddl(spec) {
    let _ = self.driver.execute(stmt, []) catch {
      e => raise Refused::Storage(e.to_string())
    }
  }
}

///|
pub async fn AsyncDbLensStore::put_span(
  self : AsyncDbLensStore,
  span : SpanRecord,
) -> Unit raise Refused {
  if span.end_ns < span.start_ns {
    raise Refused::InvalidSpan("span end_ns < start_ns")
  }
  let _ = self.driver.execute(insert_span_sql(self.dialect), span_params(span)) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub async fn AsyncDbLensStore::get_trace_spans(
  self : AsyncDbLensStore,
  trace_id : String,
) -> Array[SpanRecord] raise Refused {
  let sql = "SELECT span_id, trace_id, parent_span_id, name, start_ns, end_ns, tokens, status FROM lens_spans WHERE trace_id = " +
    self.dialect.placeholder(1)
  let rows = self.driver.query(sql, [@moondb.Value::Text(trace_id)]) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_span_row)
}

///|
pub async fn AsyncDbLensStore::put_run(
  self : AsyncDbLensStore,
  run : ExperimentRun,
) -> Unit raise Refused {
  let sql = "INSERT INTO lens_runs (run_id, kind, model_name, params_json) VALUES (" +
    placeholders(self.dialect, 4) +
    ")"
  let params_json = @moonjson.dumps(@json.ToJson::to_json(run.params))
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(run.run_id),
    @moondb.Value::Text(run.kind),
    @moondb.Value::Text(run.model_name),
    @moondb.Value::Text(params_json),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub async fn AsyncDbLensStore::put_metric(
  self : AsyncDbLensStore,
  pt : MetricPoint,
) -> Unit raise Refused {
  let sql = "INSERT INTO lens_metrics (run_id, metric, step, value) VALUES (" +
    placeholders(self.dialect, 4) +
    ")"
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(pt.run_id),
    @moondb.Value::Text(pt.metric),
    @moondb.Value::Int(pt.step),
    @moondb.Value::Double(pt.value),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub async fn AsyncDbLensStore::get_run_metrics(
  self : AsyncDbLensStore,
  run_id : String,
  metric : String,
) -> Array[MetricPoint] raise Refused {
  let sql = "SELECT run_id, metric, step, value FROM lens_metrics WHERE run_id = " +
    self.dialect.placeholder(1) +
    " AND metric = " +
    self.dialect.placeholder(2) +
    " ORDER BY step ASC"
  let rows = self.driver.query(sql, [
    @moondb.Value::Text(run_id),
    @moondb.Value::Text(metric),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_metric_row)
}

///|
pub async fn AsyncDbLensStore::put_eval_row(
  self : AsyncDbLensStore,
  row : EvalComparisonRow,
) -> Unit raise Refused {
  let sql = "INSERT INTO lens_evals (run_id, dataset_name, metric, mean, pass_rate, count) VALUES (" +
    placeholders(self.dialect, 6) +
    ")"
  let _ = self.driver.execute(sql, [
    @moondb.Value::Text(row.run_id),
    @moondb.Value::Text(row.dataset_name),
    @moondb.Value::Text(row.metric),
    @moondb.Value::Double(row.mean),
    @moondb.Value::Double(row.pass_rate),
    @moondb.Value::Int(row.count),
  ]) catch {
    e => raise Refused::Storage(e.to_string())
  }
}

///|
pub async fn AsyncDbLensStore::list_eval_rows(
  self : AsyncDbLensStore,
) -> Array[EvalComparisonRow] raise Refused {
  let sql = "SELECT run_id, dataset_name, metric, mean, pass_rate, count FROM lens_evals"
  let rows = self.driver.query(sql, []) catch {
    e => raise Refused::Storage(e.to_string())
  }
  rows.map(decode_eval_row)
}
