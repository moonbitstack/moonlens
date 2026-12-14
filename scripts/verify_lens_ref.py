import json

# 1) Reference waterfall nesting, offset_ms, duration_ms, and critical-path share
spans = [
    {"span_id": "s1", "parent_id": "", "name": "agent.run", "start_ns": 1_000_000_000, "end_ns": 1_250_000_000, "tokens": 120},
    {"span_id": "s2", "parent_id": "s1", "name": "llm.chat", "start_ns": 1_020_000_000, "end_ns": 1_170_000_000, "tokens": 90},
    {"span_id": "s3", "parent_id": "s2", "name": "tool.search", "start_ns": 1_050_000_000, "end_ns": 1_100_000_000, "tokens": 30},
]
by_id = {s["span_id"]: s for s in spans}
t0 = min(s["start_ns"] for s in spans)
t1 = max(s["end_ns"] for s in spans)
total_ms = (t1 - t0) / 1e6

def depth_of(sid):
    d = 0
    cur = sid
    while by_id[cur]["parent_id"] in by_id and d < 64:
        cur = by_id[cur]["parent_id"]
        d += 1
    return d

waterfall = []
for s in spans:
    dur_ms = (s["end_ns"] - s["start_ns"]) / 1e6
    off_ms = (s["start_ns"] - t0) / 1e6
    waterfall.append({
        "span_id": s["span_id"],
        "depth": depth_of(s["span_id"]),
        "offset_ms": off_ms,
        "duration_ms": dur_ms,
        "share": dur_ms / total_ms,
    })

# 2) Reference EMA/min/max/last for training loss curve (alpha=0.5)
losses = [2.0, 1.2, 0.8, 0.5]
alpha = 0.5
ema = losses[0]
for v in losses[1:]:
    ema = alpha * v + (1.0 - alpha) * ema

print(json.dumps({
    "waterfall": waterfall,
    "total_tokens": sum(s["tokens"] for s in spans),
    "loss_min": min(losses),
    "loss_max": max(losses),
    "loss_last": losses[-1],
    "loss_ema": ema,
}, indent=2))
