"""Trains a best-response player against frozen institution brains: an exploitability probe.

    python tools/train_best_response.py --params results/tune/chosen_params.json --generations 12

Searches the reader bot's weights with an evolution strategy to maximise days survived while the
institutions keep fixed parameters (they still learn within each run, as in play). Writes the weights
to tools/best_response_weights.json, which the "best_response" bot loads. If the trained bot reaches
the day cap in most runs, the institutions have a hole: add it to the tuning league and re-tune.
"""
from __future__ import annotations

import argparse
import concurrent.futures as futures
import json
import random
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_ladder import ROOT, godot_path, run_shard  # noqa: E402

# name, low, high (linear)
SPACE = [
    ("quiet_exposure", 8.0, 40.0), ("cash_floor", 80.0, 600.0), ("fund_margin", 0.0, 25.0),
    ("target_influence", 25.0, 95.0), ("vig_avoid", 0.1, 1.0), ("audit_memory", 1.0, 10.0),
    ("audit_risk", 0.0, 2.0), ("hub_weight", 0.0, 3.0), ("epicenter_weight", 0.0, 4.0),
    ("relief_pressure", 0.3, 1.2), ("max_cultivate", 1.0, 4.0), ("min_score", -0.5, 1.0),
    ("support_cash", 200.0, 1500.0), ("exposure_headroom", 0.0, 30.0),
]
DEFAULTS = {"quiet_exposure": 22.0, "cash_floor": 260.0, "fund_margin": 6.0, "target_influence": 60.0,
            "vig_avoid": 0.5, "audit_memory": 5.0, "audit_risk": 0.6, "hub_weight": 1.0, "epicenter_weight": 1.5,
            "relief_pressure": 0.75, "max_cultivate": 2.0, "min_score": 0.15, "support_cash": 600.0,
            "exposure_headroom": 10.0}


def to_unit(w: dict) -> list[float]:
    return [(min(max(w[n], lo), hi) - lo) / (hi - lo) for n, lo, hi in SPACE]


def from_unit(x: list[float]) -> dict:
    return {n: round(lo + min(max(u, 0.0), 1.0) * (hi - lo), 4) for (n, lo, hi), u in zip(SPACE, x)}


def evaluate(godot: str, weights: list[dict], params: str | None, seed: int, seeds: int, jobs: int,
             workdir: Path, tag: str) -> list[dict]:
    tasks = []
    for i, w in enumerate(weights):
        path = workdir / f"{tag}_{i}.json"
        path.write_text(json.dumps(w), encoding="utf-8")
        for start in range(0, seeds, 10):
            tasks.append((i, seed + start, min(10, seeds - start), str(path)))
    groups: list[list[dict]] = [[] for _ in weights]
    with futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        pending = {pool.submit(run_shard, godot, "best_response", "on", s, n, 120, params, path, "novara"): i
                   for i, s, n, path in tasks}
        for future in futures.as_completed(pending):
            groups[pending[future]].extend(future.result())
    return [{"days": statistics.fmean(r["days_survived"] for r in g),
             "cap": sum(1 for r in g if not r["lost"]) / len(g)} for g in groups]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--params", help="frozen institution parameters (JSON); default: shipped rules")
    parser.add_argument("--generations", type=int, default=12)
    parser.add_argument("--population", type=int, default=12)
    parser.add_argument("--sigma", type=float, default=0.15)
    parser.add_argument("--seeds", type=int, default=40)
    parser.add_argument("--jobs", type=int, default=20)
    parser.add_argument("--seed", type=int, default=3)
    parser.add_argument("--godot")
    parser.add_argument("--out", default="results/best_response")
    args = parser.parse_args()

    rng = random.Random(args.seed)
    out = ROOT / args.out
    out.mkdir(parents=True, exist_ok=True)
    godot = godot_path(args.godot)
    mean = to_unit(DEFAULTS)
    sigma = args.sigma
    best = {"days": -1.0}
    for generation in range(args.generations):
        noise = []
        for _ in range(args.population // 2):
            eps = [rng.gauss(0, 1) for _ in SPACE]
            noise += [eps, [-e for e in eps]]
        points = [mean] + [[m + sigma * e for m, e in zip(mean, eps)] for eps in noise]
        points = [[min(max(u, 0.0), 1.0) for u in p] for p in points]
        scores = evaluate(godot, [from_unit(p) for p in points], args.params, 70000 + generation * 1000,
                          args.seeds, args.jobs, out, f"g{generation}")
        ranked = sorted(range(len(points)), key=lambda i: -scores[i]["days"])
        mu = max(2, len(points) // 3)
        mean = [statistics.fmean(points[ranked[r]][k] for r in range(mu)) for k in range(len(SPACE))]
        sigma *= 0.95
        top = ranked[0]
        print(f"gen {generation:2d}  incumbent {scores[0]['days']:6.1f}  best {scores[top]['days']:6.1f} "
              f"(cap {scores[top]['cap']:.0%})", flush=True)
        if scores[top]["days"] > best["days"]:
            best = {"days": scores[top]["days"], "cap": scores[top]["cap"], "weights": from_unit(points[top])}
    final = from_unit(mean)
    confirm = evaluate(godot, [final, best["weights"], DEFAULTS], args.params, 880000, args.seeds * 2, args.jobs,
                       out, "confirm")
    chosen = final if confirm[0]["days"] >= confirm[1]["days"] else best["weights"]
    (ROOT / "tools/best_response_weights.json").write_text(json.dumps(chosen, indent=2), encoding="utf-8")
    report = {"final_mean": confirm[0], "best": confirm[1], "reader_defaults": confirm[2],
              "chosen": "final_mean" if chosen is final else "best", "weights": chosen}
    (out / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
