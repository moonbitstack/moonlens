// Human-in-the-loop (HITL) annotation queue and dataset export for feedback loops.

///|
/// Pending or completed human review record linked to an observed trace.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct AnnotItem {
  id : String
  trace_id : String
  input : String
  output : String
  score : Double
  expected : String?
  reviewed : Bool
  note : String
}

///|
/// Queue collecting low-scoring or high-latency traces for human review and
/// exporting corrected items as JSONL compatible with `@moondata.CaseDataset`.
pub struct AnnotQueue {
  items : Array[AnnotItem]
}

///|
/// Create an empty [`AnnotQueue`].
pub fn AnnotQueue::new() -> AnnotQueue {
  { items: [], }
}

///|
/// Enqueue a trace observation for review.
pub fn AnnotQueue::push(
  self : AnnotQueue,
  id : String,
  trace_id : String,
  input : String,
  output : String,
  score~ : Double = 0.0,
) -> Unit {
  self.items.push({
    id,
    trace_id,
    input,
    output,
    score,
    expected: None,
    reviewed: false,
    note: "",
  })
}

///|
/// Record a human review correction and score for item `id`. Returns `true`
/// when a matching item was updated.
pub fn AnnotQueue::review(
  self : AnnotQueue,
  id : String,
  expected : String,
  score : Double,
  note~ : String = "",
) -> Bool {
  for i = 0; i < self.items.length(); i = i + 1 {
    if self.items[i].id == id {
      self.items[i] = {
        ..self.items[i],
        expected: Some(expected),
        score,
        reviewed: true,
        note,
      }
      return true
    }
  }
  false
}

///|
/// Return items whose score is at or below `max_score` and are not yet reviewed.
pub fn AnnotQueue::pending_below(
  self : AnnotQueue,
  max_score : Double,
) -> Array[AnnotItem] {
  let out : Array[AnnotItem] = []
  for item in self.items {
    if !item.reviewed && item.score <= max_score {
      out.push(item)
    }
  }
  out
}

///|
/// Export reviewed items as newline-delimited JSON compatible with `mooneval`
/// and `moonkoog/tune` dataset loaders.
pub fn AnnotQueue::export_jsonl(self : AnnotQueue) -> String {
  let lines : Array[String] = []
  for item in self.items {
    if item.reviewed {
      let obj : Json = {
        "id": Json::string(item.id),
        "input": Json::string(item.input),
        "expected": Json::string(item.expected.unwrap_or(item.output)),
        "context": Json::array([]),
        "meta": {
          "trace_id": Json::string(item.trace_id),
          "note": Json::string(item.note),
        },
      }
      lines.push(@moonjson.dumps(obj))
    }
  }
  lines.join("\n")
}

///|
/// Convert reviewed annotation records directly into a `moondata` `DataFrame`
/// for downstream evaluation or fine-tuning dataset pipelines.
pub fn AnnotQueue::to_dataframe(
  self : AnnotQueue,
) -> @col.DataFrame raise @col.Refused {
  let ndjson = self.export_jsonl()
  @moondata.read_ndjson(ndjson[:])
}
