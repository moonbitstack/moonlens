///|
test "annot: HITL review queue, JSONL export, and deterministic online sampling" {
  let q = @annot.AnnotQueue::new()
  q.push("c1", "t1", "hi", "bad", score=0.2)
  q.push("c2", "t2", "ok", "good", score=0.9)
  assert_eq(q.pending_below(0.5).length(), 1)
  assert_true(q.review("c1", "hello", 1.0, note="fixed"))
  assert_eq(q.pending_below(0.5).length(), 0)
  let jsonl = q.export_jsonl()
  assert_true(jsonl.contains("\"id\":\"c1\""))
  assert_true(jsonl.contains("\"expected\":\"hello\""))
  assert_false(@annot.should_sample("t1", 0.0))
  assert_true(@annot.should_sample("t1", 1.0))
  let rule : @annot.OnlineRule = {
    name: "len",
    sample_rate: 1.0,
    alert_threshold: 0.5,
    scorer: fn(s) { if s.length() > 3 { 1.0 } else { 0.1 } },
  }
  assert_eq(rule.evaluate("t1", "no"), Some((0.1, true)))
  assert_eq(rule.evaluate("t2", "valid"), Some((1.0, false)))
}
