"""Compares operation variants on a few bots, with learning brains, on shared seeds.

    python tools/probe_operations.py --variants variants.json --bots drainer,financier,reader --seeds 40

The variants file maps a name to a params object for benchmark.gd (usually {"operations": {...}}).
An empty object is the shipped scenario.
"""
from __future__ import annotations

import argparse
import concurrent.futures as futures
import json
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_ladder import ROOT, godot_path, run_shard  # noqa: E402

SLOW = {"greedy", "planner", "montecarlo"}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--variants", required=True)
    parser.add_argument("--bots", default="drainer,financier,spammer,rotator,reader,best_response")
    parser.add_argument("--seeds", type=int, default=40)
    parser.add_argument("--seed-start", type=int, default=300000)
    parser.add_argument("--mode", default="on")
    parser.add_argument("--jobs", type=int, default=20)
    parser.add_argument("--godot")
    parser.add_argument("--out", default="results/probe")
    args = parser.parse_args()
    godot = godot_path(args.godot)
    variants = json.loads(Path(args.variants).read_text(encoding="utf-8"))
    out = ROOT / args.out
    out.mkdir(parents=True, exist_ok=True)
    weights = str(ROOT / "tools/best_response_weights.json")
    tasks = []
    for name, params in variants.items():
        path = out / f"variant_{name}.json"
        path.write_text(json.dumps(params), encoding="utf-8")
        for bot in args.bots.split(","):
            shard = 2 if bot in SLOW else 10
            for start in range(0, args.seeds, shard):
                tasks.append((name, bot, args.seed_start + start, min(shard, args.seeds - start), str(path)))
    results: dict = {}
    with futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        pending = {pool.submit(run_shard, godot, bot, args.mode, s, n, 120, path,
                               weights if bot == "best_response" else None, "novara"): (name, bot)
                   for name, bot, s, n, path in tasks}
        for future in futures.as_completed(pending):
            results.setdefault(pending[future], []).extend(future.result())
    bots = args.bots.split(",")
    print("variant".ljust(14) + "".join(b.rjust(15) for b in bots))
    summary = {}
    for name in variants:
        cells = []
        for bot in bots:
            runs = results.get((name, bot), [])
            days = statistics.fmean(r["days_survived"] for r in runs)
            crises = statistics.fmean(r["crises_survived"] for r in runs)
            summary[f"{name}/{bot}"] = {"days": days, "crises": crises, "n": len(runs)}
            cells.append(f"{days:6.1f} ({crises:3.1f}c)".rjust(15))
        print(name.ljust(14) + "".join(cells))
    (out / "summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
