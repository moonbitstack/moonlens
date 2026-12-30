///|
test "bounded MemLensStore ring eviction drops oldest trace with zero orphans" {
  let store = @moonlens.MemLensStore::new(max_traces=2)
  store.put_span({
    trace_id: "t1",
    span_id: "s1a",
    parent_span_id: "",
    name: "root1",
    start_ns: 0L,
    end_ns: 100L,
    tokens: 10,
    status: "OK",
    attributes: Map([]),
  })
  store.put_span({
    trace_id: "t1",
    span_id: "s1b",
    parent_span_id: "s1a",
    name: "child1",
    start_ns: 10L,
    end_ns: 80L,
    tokens: 5,
    status: "OK",
    attributes: Map([]),
  })
  store.put_span({
    trace_id: "t2",
    span_id: "s2a",
    parent_span_id: "",
    name: "root2",
    start_ns: 0L,
    end_ns: 50L,
    tokens: 7,
    status: "OK",
    attributes: Map([]),
  })
  assert_eq(store.trace_count(), 2)
  // Adding t3 must atomically evict both spans of t1
  store.put_span({
    trace_id: "t3",
    span_id: "s3a",
    parent_span_id: "",
    name: "root3",
    start_ns: 0L,
    end_ns: 60L,
    tokens: 9,
    status: "OK",
    attributes: Map([]),
  })
  assert_eq(store.trace_count(), 2)
  assert_eq(store.get_trace_spans("t1").length(), 0)
  assert_eq(store.get_trace_spans("t2").length(), 1)
  assert_eq(store.get_trace_spans("t3").length(), 1)
  assert_eq(store.spans.length(), 2)
}

///|
test "LensConfig merges via moonknob and SpanBatch auto-flushes" {
  let base = @moonlens.LensConfig::default()
  let over : @moonlens.LensConfig = { ..base, max_traces: 500, sae_k: 8, }
  let merged = @moonlens.LensConfig::merge(base, over)
  assert_eq(merged.max_traces, 500)
  assert_eq(merged.sae_k, 8)
  assert_eq(merged.ig_steps, 32)
  let store = @moonlens.MemLensStore::new()
  let batch = @moonlens.SpanBatch::new(capacity=2)
  let sp1 : @moonlens.SpanRecord = {
    trace_id: "tb",
    span_id: "b1",
    parent_span_id: "",
    name: "op1",
    start_ns: 0L,
    end_ns: 10L,
    tokens: 1,
    status: "OK",
    attributes: Map([]),
  }
  let sp2 : @moonlens.SpanRecord = { ..sp1, span_id: "b2", name: "op2", }
  assert_eq(batch.push(store, sp1), 0)
  assert_eq(batch.len(), 1)
  assert_eq(batch.push(store, sp2), 2)
  assert_eq(batch.len(), 0)
  assert_eq(store.get_trace_spans("tb").length(), 2)
}

///|
test "schema_ddl supports multiple open DialectSpec backends" {
  let sqlite_ddls = @moonlens.schema_ddl(@moondb.sqlite_spec)
  let pg_ddls = @moonlens.schema_ddl(@moondb.postgres_spec)
  let ch_ddls = @moonlens.schema_ddl(@moondb.clickhouse_spec)
  assert_eq(sqlite_ddls.length(), 4)
  assert_eq(pg_ddls.length(), 4)
  assert_eq(ch_ddls.length(), 4)
  assert_true(pg_ddls[0].contains("lens_spans"))
}

///|
test "integrated_gradients achieves near-zero completeness residual on nonlinear model" {
  // f(x0, x1) = 3*x0^2 + 2*x1 + 1
  let probe = @moonlens.ClosureDiffProbe::new(2, fn(x) {
    let v = x.to_doubles() catch { _ => [0.0, 0.0] }
    let y = 3.0 * v[0] * v[0] + 2.0 * v[1] + 1.0
    (y, [6.0 * v[0], 2.0])
  })
  let x = @moonvec.from_doubles([2.0, 3.0], [2])
  let base = @moonvec.from_doubles([0.0, 0.0], [2])
  let res = @moonlens.integrated_gradients(probe, x, base, n_steps=64)
  assert_true((res.attributions[0] - 12.0).abs() < 1.0e-4)
  assert_true((res.attributions[1] - 6.0).abs() < 1.0e-4)
  assert_true(res.completeness_delta < 1.0e-4)
  let dl = @moonlens.deep_lift(probe, x, base)
  assert_true(dl.completeness_delta < 1.0e-4)
  let sg = @moonlens.smooth_grad(probe, x, n_samples=16, sigma=0.05)
  assert_eq(sg.length(), 2)
  assert_true((sg[1] - 2.0).abs() < 1.0e-9)
  let vg = @moonlens.var_grad(probe, x, n_samples=16, sigma=0.05)
  assert_true(vg[1] < 1.0e-12)
}

///|
test "kernel_shap and lime_explain recover linear model attributions" {
  // f(x) = 4*x0 - 2*x1 + 5
  let probe = @moonlens.ClosureProbe::new(2, fn(x) {
    let v = x.to_doubles() catch { _ => [] }
    let n = v.length() / 2
    let out : Array[Double] = []
    for i = 0; i < n; i = i + 1 {
      out.push(4.0 * v[i * 2] - 2.0 * v[i * 2 + 1] + 5.0)
    }
    out
  })
  let x = @moonvec.from_doubles([3.0, 1.5], [2])
  let base = @moonvec.from_doubles([0.0, 0.0], [2])
  let shap = @moonlens.kernel_shap(probe, x, base, n_samples=64)
  assert_true((shap.attributions[0] - 12.0).abs() < 1.0e-2)
  assert_true((shap.attributions[1] + 3.0).abs() < 1.0e-2)
  assert_true(shap.completeness_delta < 1.0e-2)
  let lime = @moonlens.lime_explain(probe, x, n_samples=128, sigma=0.2)
  assert_true((lime.attributions[0] - 12.0).abs() < 0.2)
  assert_true((lime.attributions[1] + 3.0).abs() < 0.2)
}

///|
test "tree_shap_explain bridges directly to moonml/gbdt" {
  let x = @moonvec.from_doubles([0.0, 1.0, 2.0, 3.0], [4, 1])
  let y = [1.0, 2.0, 3.0, 4.0]
  let model = @gbdt.GBDT::new(n_estimators=4, max_depth=2).fit(x, y)
  let exp = @moonlens.tree_shap_explain(model, x, feature_names=["f0"])
  assert_eq(exp.values.length(), 4)
  assert_eq(exp.feature_names[0], "f0")
}

///|
test "grad_cam, eigen_cam, attention_rollout and attention_flow work end-to-end" {
  let acts = [[0.0, 1.0, 0.0, 4.0]]
  let grads = [[1.0, 1.0, 1.0, 1.0]]
  let cam = @moonlens.grad_cam(acts, grads, 2, 2)
  assert_true((cam[3] - 1.0).abs() < 1.0e-9)
  assert_true((cam[1] - 0.25).abs() < 1.0e-9)
  let nd = @moonvec.from_doubles([0.0, 1.0, 0.0, 4.0, 0.0, 0.5, 0.0, 2.0], [
    2, 4,
  ])
  let ecam = @moonlens.eigen_cam(nd)
  assert_true(ecam[3] > ecam[1])
  let layers = [[[0.8, 0.2], [0.1, 0.9]], [[0.7, 0.3], [0.2, 0.8]]]
  let roll = @moonlens.attention_rollout(layers)
  assert_eq(roll.length(), 2)
  assert_true((roll[0][0] + roll[0][1] - 1.0).abs() < 1.0e-9)
  let flow = @moonlens.attention_flow(layers, 0, 1)
  assert_true(flow > 0.0)
}

///|
test "ActivationCache, activation_patch, LogitLens and TunedLens" {
  let cache = @moonlens.ActivationCache::new()
  let h0 = @moonvec.from_doubles([1.0, 0.0], [2])
  let h1 = @moonvec.from_doubles([0.0, 2.0], [2])
  cache.record(@moonlens.HookPoint::ResidPost(0), h0)
  cache.record(@moonlens.HookPoint::ResidPost(1), h1)
  assert_eq(cache.len(), 2)
  assert_true(cache.contains("blocks.0.hook_resid_post"))
  let got = cache["blocks.1.hook_resid_post"]
  assert_eq(got.shape(), [2])
  let patched = @moonlens.activation_patch(1.0, 0.0, [0, 1], [0], fn(l, _p) {
    if l == 1 {
      0.95
    } else {
      0.1
    }
  })
  assert_true((patched[1].recovery - 0.95).abs() < 1.0e-9)
  let ablated = @moonlens.ablate_head([[1.0, 2.0], [3.0, 4.0]], 0, [0.5, 0.5])
  assert_eq(ablated[0], [0.5, 0.5])
  assert_eq(ablated[1], [3.0, 4.0])
  let unembed = @moonvec.from_doubles([1.0, 0.0, 0.0, 1.0], [2, 2])
  let steps = @moonlens.logit_lens([h0, h1], unembed, top_k=2)
  assert_eq(steps.length(), 2)
  assert_true(steps[1].kl_to_final < 1.0e-9)
  assert_eq(steps[1].top_k[0].token_id, 1)
  let tl = @moonlens.TunedLens::identity(2, 2)
  let tsteps = @moonlens.logit_lens([h0, h1], unembed, tuned=tl, top_k=2)
  assert_true(tsteps[1].kl_to_final < 1.0e-9)
}

///|
test "TopK SAE enforces L0 <= k, normalizes decoder, and SteeringHook intervenes" {
  let w_enc = [[1.0, 0.0], [0.0, 1.0], [0.7, 0.7], [0.5, -0.5]]
  let b_enc = [0.0, 0.0, 0.0, 0.0]
  let w_dec = [[2.0, 0.0, 1.0, 1.0], [0.0, 2.0, 1.0, -1.0]]
  let b_dec = [0.0, 0.0]
  let sae = @moonlens.SaeDict::new(
    w_enc,
    b_enc,
    w_dec,
    b_dec,
    @moonlens.SaeKind::TopK(2),
  )
  sae.normalize_decoder()
  let z = sae.encode([3.0, 1.0])
  let mut active : Int32 = 0
  for v in z {
    if v > 0.0 {
      active = active + 1
    }
  }
  assert_true(active <= 2)
  let m = sae.metrics([[3.0, 1.0], [0.5, 2.5]])
  assert_true(m.l0 <= 2.0)
  let dict = @moonlens.FeatureDict::new()
  dict.record(0, "hello world", 3.0)
  assert_eq(dict.top_examples(0).length(), 1)
  let hooked = @moonlens.apply_steering_chain(
    [
      @moonlens.SteeringHook::scale_feature(0, 2.0),
      @moonlens.SteeringHook::clamp_feature(1, 0.0),
    ],
    z[:],
  )
  assert_true((hooked[0] - 2.0 * z[0]).abs() < 1.0e-9)
  assert_eq(hooked[1], 0.0)
}

///|
test "TCAV, DiCE, KnnShapley, TracIn and mech SVG renderers" {
  let pos = [[2.0, 0.1], [2.2, -0.1], [1.9, 0.2]]
  let neg = [[-2.0, 0.1], [-1.8, -0.1], [-2.1, 0.0]]
  let cav = @moonlens.fit_concept_vector(pos, neg, "horizontal", 3)
  let score = @moonlens.tcav_score(cav, [[1.0, 0.0], [0.8, 0.2], [0.5, -0.1]])
  assert_true((score - 1.0).abs() < 1.0e-9)
  let report = @moonlens.tcav_significance(
    "horizontal",
    [0.95, 0.92, 0.98, 0.91, 0.96],
    [0.48, 0.52, 0.50, 0.45, 0.55],
  )
  assert_true(report.significant)
  let cfg : @moonlens.DiceConfig = {
    k: 2,
    immutable_mask: [true, false, false],
    lower: [0.0, 0.0, 0.0],
    upper: [10.0, 10.0, 10.0],
    target_val: 5.0,
    margin: 0.1,
  }
  let dice = @moonlens.generate_dice(
    [1.0, 0.0, 0.0],
    [1.0, 2.0, 2.0],
    0.0,
    cfg,
  )
  assert_eq(dice.valid_count, 2)
  assert_eq(dice.samples[0][0], 1.0)
  assert_eq(dice.samples[1][0], 1.0)
  assert_true(dice.dpp_diversity > 0.0)
  // Poisoned sample index 3 (label 1) sitting directly inside cluster 0
  let train_x = [[0.0], [0.1], [0.2], [0.05], [5.0], [5.1]]
  let train_y = [0, 0, 0, 1, 1, 1]
  let test_x = [[0.05]]
  let test_y = [0]
  let vals = @moonlens.knn_shapley(train_x, train_y, test_x, test_y, k=3)
  assert_true(vals[3] < 0.0)
  assert_true(vals[3] < vals[0])
  let ti = @moonlens.tracin_influence(
    [[1.0, 0.0]],
    [[[2.0, 0.0], [-1.0, 0.0]]],
    [0.1],
  )
  assert_true(ti[0] > 0.0 && ti[1] < 0.0)
  let attr_svg = @moonlens.render_token_attr_svg(["a", "b"], [0.8, -0.2])
  let patch_svg = @moonlens.render_patch_curve_svg([0, 1, 2], [0.1, 0.9, 0.2])
  let lens_svg = @moonlens.render_logit_lens_svg([0, 1, 2], [1.5, 0.4, 0.0])
  let pc_svg = @moonlens.render_parallel_coords_svg(["lr", "loss"], [
    ("r1", [0.01, 0.5]),
    ("r2", [0.001, 0.3]),
  ])
  assert_true(attr_svg.contains("<svg"))
  assert_true(patch_svg.contains("<svg"))
  assert_true(lens_svg.contains("<svg"))
  assert_true(pc_svg.contains("<svg"))
}
