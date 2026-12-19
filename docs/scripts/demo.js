// moonlens workbench: drives the compiled engine and paints its outputs.
// No analytics, harvesting or charting logic lives here: the MoonBit module in
// docs/engine/moonlens.js computes every number and every SVG string, and the
// canvas painter only replays the CanvasOp list the library lowered.

const $ = (id) => document.getElementById(id);
const state = { engine: null, sample: null, result: null, dash: "traces" };

function lang() {
  return document.documentElement.dataset.lang === "zh" ? "zh" : "en";
}

function say(en, zh) {
  return lang() === "zh" ? zh : en;
}

function setStatus(html, kind) {
  const el = $("wb-status");
  if (!el) return;
  el.innerHTML = "";
  const span = document.createElement("span");
  span.className = kind || "";
  span.textContent = html;
  el.appendChild(span);
}

function fillInputs(sample) {
  $("in-otlp").value = sample.otlp;
  $("in-jsonl").value = sample.jsonl;
  $("in-trace-id").value = sample.trace_id;
  $("in-run-id").value = sample.run_id;
  $("in-metric").value = sample.metric;
  $("in-alpha").value = String(sample.alpha);
  $("alpha-val").textContent = Number(sample.alpha).toFixed(2);
  $("in-eval-total").value = String(sample.eval_total);
  const candidate = $("in-eval-candidate");
  candidate.max = String(sample.eval_total);
  candidate.value = String(sample.eval_candidate);
  $("cand-val").textContent = sample.eval_candidate + " / " + sample.eval_total;
}

function syncCandidateRange() {
  const total = Math.max(1, Math.min(200, Number($("in-eval-total").value) || 20));
  const candidate = $("in-eval-candidate");
  candidate.max = String(total);
  if (Number(candidate.value) > total) candidate.value = String(total);
  $("cand-val").textContent = candidate.value + " / " + total;
}

function makeTable(headers, rows) {
  const wrap = document.createElement("div");
  wrap.className = "table-scroll";
  const table = document.createElement("table");
  table.className = "term-table";
  const thead = document.createElement("thead");
  const tr = document.createElement("tr");
  headers.forEach((text, i) => {
    const th = document.createElement("th");
    th.textContent = text;
    if (i > 0) th.style.textAlign = "right";
    tr.appendChild(th);
  });
  thead.appendChild(tr);
  table.appendChild(thead);
  const tbody = document.createElement("tbody");
  rows.forEach((cells) => {
    const row = document.createElement("tr");
    cells.forEach((value, i) => {
      const td = document.createElement("td");
      td.textContent = value;
      if (i === 0) td.className = "run";
      else td.className = "num";
      row.appendChild(td);
    });
    tbody.appendChild(row);
  });
  table.appendChild(tbody);
  wrap.appendChild(table);
  return wrap;
}

function fmt(value, digits) {
  const number = Number(value);
  if (!Number.isFinite(number)) return "—";
  return number.toFixed(digits);
}

function renderWaterfall(wf, result) {
  $("wf-spans").textContent = String(wf.ingested);
  $("wf-tokens").textContent = String(wf.total_tokens);
  $("wf-trace").textContent = $("in-trace-id").value || "—";
  $("wf-svg").innerHTML = wf.svg;
  const rows = wf.rows.map((r) => [
    r.name + "  (d=" + r.depth + ")",
    fmt(r.offset_ms, 1) + " ms",
    fmt(r.duration_ms, 1) + " ms",
    fmt(r.share * 100, 1) + "%",
    String(r.tokens) + " tok",
    r.status
  ]);
  const host = $("wf-table");
  host.innerHTML = "";
  host.appendChild(makeTable(["SPAN", "OFFSET", "DURATION", "SHARE", "TOKENS", "STATUS"], rows));
}

function renderEval(ev) {
  $("ev-base").textContent = ev.baseline_passed + " / " + ev.total;
  $("ev-cand").textContent = ev.candidate_passed + " / " + ev.total;
  $("ev-total").textContent = String(ev.total);
  const rows = ev.rows;
  $("ev-svg").innerHTML = ev.svg;
  const byRun = {};
  rows.forEach((r) => { byRun[r.run_id] = r; });
  const a = byRun["run-a"];
  const b = byRun["run-b"];
  const delta = a && b ? b.mean - a.mean : 0;
  $("ev-delta").textContent = (delta >= 0 ? "+" : "") + fmt(delta, 3);
  const host = $("ev-table");
  host.innerHTML = "";
  host.appendChild(makeTable(
    ["RUN", "DATASET", "METRIC", "MEAN", "PASS RATE", "COUNT"],
    rows.map((r) => [r.run_id, r.dataset_name, r.metric, fmt(r.mean, 3), fmt(r.pass_rate, 3), String(r.count)])
  ));
}

function renderTraining(tr, metric) {
  const s = tr.summary;
  $("tr-metric").textContent = metric;
  $("tr-count").textContent = String(s.count);
  $("tr-last").textContent = fmt(s.last_val, 3);
  $("tr-ema").textContent = fmt(s.ema, 3);
  $("tr-minmax").textContent = fmt(s.min_val, 2) + " / " + fmt(s.max_val, 2);
  $("tr-svg").innerHTML = tr.svg;
}

function paintDashboard(key) {
  const canvas = $("egui-canvas");
  const data = state.result && state.result.dashboards && state.result.dashboards[key];
  if (!canvas || !data) return;
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const width = data.width;
  const height = data.height;
  canvas.width = Math.round(width * dpr);
  canvas.height = Math.round(height * dpr);
  canvas.style.aspectRatio = width + " / " + height;
  const ctx = canvas.getContext("2d");
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, width, height);
  for (const op of data.ops) {
    if (op.op === "fill_rect") {
      ctx.fillStyle = op.color;
      ctx.fillRect(op.x, op.y, op.w, op.h);
    } else if (op.op === "stroke_rect") {
      ctx.strokeStyle = op.color;
      ctx.lineWidth = op.width;
      ctx.strokeRect(op.x, op.y, op.w, op.h);
    } else if (op.op === "fill_circle") {
      ctx.fillStyle = op.color;
      ctx.beginPath();
      ctx.arc(op.cx, op.cy, op.r, 0, Math.PI * 2);
      ctx.fill();
    } else if (op.op === "draw_text") {
      ctx.fillStyle = op.color;
      ctx.textBaseline = "top";
      ctx.font = "500 " + op.size + 'px "JetBrains Mono", "Cascadia Mono", Consolas, monospace';
      ctx.fillText(op.text, op.x, op.y);
    } else if (op.op === "fill_selection") {
      ctx.fillStyle = op.color;
      ctx.fillRect(op.x, op.y, op.w, op.h);
    } else if (op.op === "draw_caret") {
      ctx.fillStyle = op.color;
      ctx.fillRect(op.x, op.y, 1.5, op.h);
    }
  }
}

function selectDashboard(key) {
  state.dash = key;
  document.querySelectorAll(".dash-tab").forEach((tab) => {
    const on = tab.dataset.dash === key;
    tab.classList.toggle("active", on);
    tab.setAttribute("aria-selected", on ? "true" : "false");
  });
  paintDashboard(key);
}

function replay() {
  const engine = state.engine;
  if (!engine) {
    setStatus(say("engine not built yet; run scripts/build_engine.py", "引擎尚未构建；请运行 scripts/build_engine.py"), "err");
    return;
  }
  const otlp = $("in-otlp").value;
  const jsonl = $("in-jsonl").value;
  const traceId = $("in-trace-id").value.trim();
  const runId = $("in-run-id").value.trim();
  const metric = $("in-metric").value;
  const alpha = Number($("in-alpha").value);
  const total = Math.max(1, Math.min(200, Number($("in-eval-total").value) || 20));
  const candidate = Math.max(0, Math.min(total, Number($("in-eval-candidate").value) || 0));
  syncCandidateRange();
  const t0 = performance.now();
  let raw;
  try {
    raw = engine.replay_all(otlp, traceId, jsonl, runId, metric, alpha, total, candidate);
  } catch (error) {
    setStatus("engine error: " + error, "err");
    return;
  }
  let result;
  try {
    result = JSON.parse(raw);
  } catch (error) {
    setStatus("malformed engine response", "err");
    return;
  }
  if (!result.ok) {
    setStatus(result.error || "replay refused", "err");
    return;
  }
  const ms = (performance.now() - t0).toFixed(1);
  state.result = result;
  renderWaterfall(result.waterfall, result);
  renderEval(result.eval);
  renderTraining(result.training, metric);
  selectDashboard(state.dash);
  setStatus(say(
    "replay ok · " + result.waterfall.ingested + " spans · " + result.eval.rows.length + " eval rows · " + result.training.points + " points · " + ms + " ms",
    "回放成功 · " + result.waterfall.ingested + " 个 Span · " + result.eval.rows.length + " 行评测 · " + result.training.points + " 个数据点 · " + ms + " ms"
  ), "ok");
  const badge = $("sb-engine");
  if (badge) badge.textContent = "READY";
}

function bind() {
  $("run-btn").addEventListener("click", replay);
  $("reset-btn").addEventListener("click", () => {
    if (!state.engine) return;
    const sample = JSON.parse(state.engine.sample_inputs());
    state.sample = sample;
    fillInputs(sample);
    replay();
  });
  $("in-alpha").addEventListener("input", () => {
    $("alpha-val").textContent = Number($("in-alpha").value).toFixed(2);
  });
  $("in-eval-total").addEventListener("input", syncCandidateRange);
  $("in-eval-candidate").addEventListener("input", () => {
    $("cand-val").textContent = $("in-eval-candidate").value + " / " + $("in-eval-total").value;
  });
  document.querySelectorAll(".dash-tab").forEach((tab) => {
    tab.addEventListener("click", () => selectDashboard(tab.dataset.dash));
  });
  window.addEventListener("moonlens-theme", () => paintDashboard(state.dash));
  window.addEventListener("moonlens-lang", () => {
    if (state.result) {
      setStatus(say(
        "replay ok · " + state.result.waterfall.ingested + " spans · " + state.result.eval.rows.length + " eval rows · " + state.result.training.points + " points",
        "回放成功 · " + state.result.waterfall.ingested + " 个 Span · " + state.result.eval.rows.length + " 行评测 · " + state.result.training.points + " 个数据点"
      ), "ok");
    }
  });
}

async function boot() {
  bind();
  try {
    const engine = await import("../engine/moonlens.js");
    if (typeof engine.replay_all !== "function" || typeof engine.sample_inputs !== "function") {
      throw new Error("engine exports are missing");
    }
    state.engine = engine;
    $("engine-state").textContent = "ready";
    $("sb-engine").textContent = "READY";
    const sample = JSON.parse(engine.sample_inputs());
    state.sample = sample;
    fillInputs(sample);
    replay();
  } catch (error) {
    $("engine-state").textContent = "not built";
    $("sb-engine").textContent = "NO ENGINE";
    setStatus(say(
      "engine ./engine/moonlens.js is not available; build it with python3 scripts/build_engine.py",
      "引擎 ./engine/moonlens.js 不可用；请运行 python3 scripts/build_engine.py"
    ), "err");
  }
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", boot);
} else {
  boot();
}
