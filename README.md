<p align="center"><img src="docs/assets/logo.svg" width="96" height="96" alt="moonlens logo"></p>

<h1 align="center">moonlens</h1>

<p align="center"><strong>Self-hosted OTLP observability and experiment comparison for MoonBit.</strong><br>
One store and one terminal-style dashboard for agent traces, evaluation regressions and training curves.</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonlens/"><strong>Homepage</strong></a> &nbsp;·&nbsp;
  <a href="https://moonbitstack.github.io/moonlens/guide.html"><strong>Guide</strong></a> &nbsp;·&nbsp;
  <a href="https://moonbitstack.github.io/moonlens/api.html"><strong>API</strong></a> &nbsp;·&nbsp;
  <a href="https://mooncakes.io/docs/moonbitstack/moonlens"><strong>Mooncakes</strong></a>
</p>

`moonlens` brings three kinds of telemetry into one store: `moontel` OTLP agent spans, `mooneval` regression reports and `moondl` training JSONL. It produces SVG waterfalls, evaluation deltas and loss curves with `moonplot`, mounts an interactive `moonegui` dashboard, and sits on `moondb`/`moonorm` for persistent storage.

## What it does

- **OTLP traces** — accept `moontel/otlp` JSON on `POST /v1/traces`, store spans, and compute depth, offset, duration and share for every span in `build_waterfall`.
- **Training curves** — ingest `moondl`-style JSONL (`loss`, `grad_norm`, `lr`, `throughput`) on `POST /v1/experiments/jsonl` and summarise any metric with `summarize_run` (min, max, last, EMA).
- **Eval regressions** — ingest `mooneval.Report` values into comparison rows and query them from `GET /api/compare`.
- **Charts** — render Loss curves, span waterfalls and eval regression bars as SVG strings with `moonplot`.
- **Dashboard** — build a three-tab `moonegui` app (`Traces`, `Evals`, `Experiments`), rasterise it with `moongfx`, mount it on `moonpane` in the browser (`web`) or into a `moonapp` window (`desktop`).
- **Storage** — use the in-memory `MemLensStore`, the `moondb`-backed `DbLensStore`, or generate SQL DDL for four tables with `schema_ddl`.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `moonlens` | Root re-exports of the store, ingest and UI surfaces |
| `moonlens/store` | `LensStore`, `MemLensStore`, `DbLensStore`, `schema_ddl`, `build_waterfall`, `summarize_run` |
| `moonlens/ingest` | OTLP trace, training JSONL and `mooneval.Report` ingestion; `moonapi` routes and ASGI adapter |
| `moonlens/ui` | `moonplot` SVG renderers, `moonegui` dashboard app, `moongfx` rasterisation |
| `moonlens/web` | JS target: `mount_web_dashboard` on `moonpane` HTML and Canvas backends |
| `moonlens/desktop` | Native target: `step_native_frame` into a `moonapp` RGBA frame |
| `moonlens/laws` | Formally proved span, depth, token, step and delta invariants |

## Quick start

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

The [guide](https://moonbitstack.github.io/moonlens/guide.html) walks through OTLP ingestion, waterfalls, eval reports, SVG rendering, rasterisation and SQL DDL; the [workbench](https://moonbitstack.github.io/moonlens/demo.html) runs the compiled library live in the browser.

## HTTP endpoints

| Method | Path | Purpose |
| :---: | :--- | :--- |
| `POST` | `/v1/traces` | Ingest OTLP protobuf-JSON traces; returns `ingested_spans` |
| `POST` | `/v1/experiments/jsonl` | Ingest training JSONL; returns `ingested_points` |
| `GET` | `/api/traces/{trace_id}/waterfall` | Waterfall rows and total tokens for a trace |
| `GET` | `/api/compare` | Evaluation comparison rows |

Mount the routes with `build_api(store)` or adapt them to an ASGI server with `to_asgi(store)`.

## Storage schema

`schema_ddl(dialect)` creates four tables: `lens_spans`, `lens_runs`, `lens_metrics` and `lens_evals`. `DbLensStore::init_schema(dialect)` executes the statements through a `moondb.Driver`.

## Conformance

CI verifies all targets on `ubuntu-26.04`, `macos-26`, and `windows-2025`, and runs a parallel `conformance` job covering `moon prove src/laws` formal invariants, `scripts/verify_lens_ref.py`, `moon test` conformance suite.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
