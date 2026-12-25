///|
test "AnnotQueue::to_dataframe exports reviewed items to moondata DataFrame" {
  let q = @annot.AnnotQueue::new()
  q.push("a1", "tr-1", "What is 2+2?", "5", score=0.0)
  q.push("a2", "tr-2", "Capital of France?", "Paris", score=1.0)
  assert_true(q.review("a1", "4", 1.0, note="fixed arithmetic"))
  let df = q.to_dataframe()
  assert_eq(df.height(), 1)
}

///|
test "detect_score_drift flags shifted score distribution via moonstat" {
  let base : Array[Double] = [
    0.80, 0.82, 0.84, 0.86, 0.88, 0.90, 0.92, 0.94, 0.81, 0.83, 0.85, 0.87, 0.89,
    0.91, 0.93, 0.95,
  ]
  let same : Array[Double] = [
    0.80, 0.82, 0.84, 0.86, 0.88, 0.90, 0.92, 0.94, 0.81, 0.83, 0.85, 0.87, 0.89,
    0.91, 0.93, 0.95,
  ]
  let shifted : Array[Double] = [
    0.10, 0.12, 0.14, 0.16, 0.18, 0.20, 0.22, 0.24, 0.11, 0.13, 0.15, 0.17, 0.19,
    0.21, 0.23, 0.25,
  ]
  let (_, _, drifted_same) = @annot.detect_score_drift(base[:], same[:], bins=4)
  assert_false(drifted_same)
  let (psi_v, p_v, drifted_shift) = @annot.detect_score_drift(
    base[:],
    shifted[:],
    bins=4,
  )
  assert_true(drifted_shift)
  assert_true(psi_v > 0.25 || p_v < 0.05)
}

///|
test "cluster_trace_embeddings groups dense embedding clusters via moonml DBSCAN" {
  let embs : Array[Array[Double]] = [
    [0.0, 0.0],
    [0.1, 0.0],
    [0.0, 0.1],
    [10.0, 10.0],
    [10.1, 10.0],
    [10.0, 10.1],
  ]
  let labels = @annot.cluster_trace_embeddings(embs, eps=0.5, min_samples=2)
  assert_eq(labels.length(), 6)
  assert_eq(labels[0], labels[1])
  assert_eq(labels[3], labels[4])
  assert_true(labels[0] != labels[3])
}
