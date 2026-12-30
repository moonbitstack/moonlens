///|
/// In-memory `LensStore` with optional bounded FIFO whole-trace ring eviction.
/// When `max_traces > 0`, adding a new trace beyond capacity evicts the oldest
/// trace atomically so no orphan spans are left behind.
pub struct MemLensStore {
  spans : Array[SpanRecord]
  runs : Map[String, ExperimentRun]
  metrics : Array[MetricPoint]
  evals : Array[EvalComparisonRow]
  trace_order : Array[String]
  max_traces : Int32
}

///|
/// Create an unbounded in-memory store (or bounded when `max_traces > 0`).
pub fn MemLensStore::new(max_traces~ : Int32 = 0) -> MemLensStore {
  {
    spans: [],
    runs: Map([]),
    metrics: [],
    evals: [],
    trace_order: [],
    max_traces,
  }
}

///|
/// Number of distinct traces currently retained in insertion order.
pub fn MemLensStore::trace_count(self : MemLensStore) -> Int32 {
  self.trace_order.length()
}

///|
/// Evict the oldest trace and all of its spans atomically. Returns the evicted
/// `trace_id`, or `None` when empty.
pub fn MemLensStore::evict_oldest_trace(self : MemLensStore) -> String? {
  if self.trace_order.is_empty() {
    return None
  }
  let oldest = self.trace_order.remove(0)
  let kept : Array[SpanRecord] = []
  for s in self.spans {
    if s.trace_id != oldest {
      kept.push(s)
    }
  }
  self.spans.clear()
  for s in kept {
    self.spans.push(s)
  }
  Some(oldest)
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
pub impl LensStore for MemLensStore with fn put_span(self, span) {
  if span.end_ns < span.start_ns {
    raise Refused::InvalidSpan("span end_ns < start_ns")
  }
  if !self.trace_order.contains(span.trace_id) {
    if self.max_traces > 0 && self.trace_order.length() >= self.max_traces {
      let _ = self.evict_oldest_trace()
    }
    self.trace_order.push(span.trace_id)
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
