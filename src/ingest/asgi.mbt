///|
/// Mount self-hosted OTLP ingest & query endpoints on moonapi/moonasgi.
pub fn build_api(store : &@store.LensStore) -> @moonapi.App {
  let app = @moonapi.App::new()
  app.post("/v1/traces", fn(ctx) {
    let n = ingest_otlp_traces(store, ctx.request.body.to_unchecked_string()) catch {
      e => return @moonapi.text(400, Show::to_string(e))
    }
    @moonapi.json(
      200,
      @json.Json::object(
        Map([("ingested_spans", @json.Json::number(n.to_double()))]),
      ),
    )
  })
  app.post("/v1/experiments/jsonl", fn(ctx) {
    let n = ingest_training_jsonl(store, ctx.request.body.to_unchecked_string()) catch {
      e => return @moonapi.text(400, Show::to_string(e))
    }
    @moonapi.json(
      200,
      @json.Json::object(
        Map([("ingested_points", @json.Json::number(n.to_double()))]),
      ),
    )
  })
  app.get("/api/traces/{trace_id}/waterfall", fn(ctx) {
    let tid = ctx.params.get("trace_id").unwrap_or("")
    let spans = store.get_trace_spans(tid) catch {
      e => return @moonapi.text(500, Show::to_string(e))
    }
    let (rows, tokens) = @store.build_waterfall(spans[:])
    @moonapi.json(
      200,
      @json.Json::object(
        Map([
          ("trace_id", @json.Json::string(tid)),
          ("total_tokens", @json.Json::number(tokens.to_double())),
          ("waterfall", @json.ToJson::to_json(rows)),
        ]),
      ),
    )
  })
  app.get("/api/compare", fn(_ctx) {
    let rows = store.list_eval_rows() catch {
      e => return @moonapi.text(500, Show::to_string(e))
    }
    @moonapi.json(200, @json.ToJson::to_json(rows))
  })
  app
}

///|
/// Convert the moonlens HTTP API into an ASGI application handler.
pub fn to_asgi(
  store : &@store.LensStore,
) -> async (
  @asgi_spec.Scope,
  async () -> @asgi_spec.Event,
  async (@asgi_spec.Event) -> Unit,
) -> Unit {
  build_api(store).to_asgi()
}
