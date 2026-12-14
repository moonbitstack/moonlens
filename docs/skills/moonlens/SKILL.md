---
name: moonlens
description: Self-hosted OTLP observability and experiment comparison platform for MoonBit unifying moontel traces, mooneval regressions, and moondl training curves.
---

# moonlens

Use `moonbitstack/moonlens` to ingest OTLP traces, `mooneval` reports, and `moondl` training JSONL into a unified store and dashboard.

```mbt
test "skill lens" {
  let store = @moonlens.MemLensStore::new()
  let n = @moonlens.ingest_training_jsonl(store, "{\"run_id\":\"r1\",\"step\":1,\"loss\":0.5}\n")
  assert_eq(n, 1)
}
```
