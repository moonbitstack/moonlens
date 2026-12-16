# moonlens

Self-hosted OTLP observability and experiment comparison platform for MoonBit: unifies `moontel` agent traces, `mooneval` regressions, and `moondl` training curves over `moondb`, `moonorm`, `moonapi`, `moonplot`, `moonegui`, `moonpane`, `moonapp`, and `moongfx`.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `store` | `LensStore` trait, `MemLensStore`, `DbLensStore` (`moondb`), `@moonorm/schema` DDL, `build_waterfall`, `summarize_run` |
| `ingest` | OTLP trace ingestion (`moontel/otlp`), `moondl` JSONL ingestion, `mooneval.Report` ingestion, `moonapi`/`moonasgi` server |
| `ui` | `moonplot` SVG curves/waterfalls/regressions, `moonegui` dashboard, `moongfx` RGBA rasterisation |
| `web` | JS-target `mount_web_dashboard` (`moonpane` HTML & Canvas) |
| `desktop` | Native-target `step_native_frame` (`moonapp` window + `moongfx` rasterisation) |
| `laws` | Formally proved span/depth/token/step/delta invariants (`moon prove`) |

## Quick Start

```mbt
test "readme quick start" {
  let store = @moonlens.MemLensStore::new()
  let n = @moonlens.ingest_training_jsonl(
    store,
    "{\"run_id\":\"r1\",\"step\":1,\"loss\":2.0}\n{\"run_id\":\"r1\",\"step\":2,\"loss\":1.0}\n",
  )
  assert_eq(n, 2)
  let summary = @moonlens.summarize_run("r1", "loss", store.get_run_metrics("r1", "loss")[:])
  assert_eq(summary.last_val, 1.0)
}
```

## Consistency

| Component | Reference | Error |
| :---: | :---: | :---: |
| `build_waterfall` depth, offset & share | Python reference waterfall | `< 1e-9` |
| `summarize_run` EMA / min / max / last | Python reference metric summary | `< 1e-9` |

## Conformance

- HookedTransformer residual/attention cache, activation patching, and sparse autoencoder laws proved in `src/laws` (`moon prove src/laws`) and checked via `scripts/verify_lens_ref.py`.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
