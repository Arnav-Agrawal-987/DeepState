"""Runs the bot ladder in parallel headless Godot processes and analyses the results.

    python tools/run_ladder.py --seeds 200 --modes on,static --out results/ladder

Writes <out>.jsonl (one record per run) and <out>.md / <out>.json (summary). Set GODOT or pass
--godot to point at the Godot console executable.
"""
from __future__ import annotations

import argparse
import concurrent.futures as futures
import json
import math
import os
import statistics
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GODOT = Path.home() / "Downloads/Godot_v4.5.1-stable_win64.exe/Godot_v4.5.1-stable_win64_console.exe"
LADDER = ["idle", "random", "spammer", "turtle", "drainer", "financier", "rotator", "greedy", "planner",
          "reader", "montecarlo", "best_response", "operative"]
ARCHETYPES = ["spammer", "turtle", "drainer", "financier", "rotator"]
# Target bands for days survived (Novara, 120-day cap). See ADAPTIVE_INSTITUTIONS_PLAN.md section 5.
BANDS = {
    "idle": (0, 15), "random": (0, 30), "spammer": (25, 50), "turtle": (25, 50), "drainer": (15, 50), "financier": (25, 50),
    "rotator": (25, 50), "greedy": (50, 80), "planner": (70, 110), "reader": (80, 120),
    "montecarlo": (90, 121), "best_response": (90, 121), "operative": (65, 121),
}


def godot_path(explicit: str | None) -> str:
    return explicit or os.environ.get("GODOT") or str(DEFAULT_GODOT)


def run_shard(godot: str, bot: str, mode: str, seed: int, runs: int, days: int,
              params: str | None, weights: str | None, scenario: str) -> list[dict]:
    cmd = [godot, "--headless", "--path", str(ROOT), "--script", "tools/benchmark.gd", "--",
           f"--scenario={scenario}", f"--bot={bot}", f"--runs={runs}", f"--days={days}", f"--seed={seed}",
           f"--adaptive={mode}"]
    if params:
        cmd.append(f"--params={Path(params).resolve()}")
    if weights:
        cmd.append(f"--weights={Path(weights).resolve()}")
    out = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace",
                         cwd=ROOT, timeout=3600)
    records = []
    for line in out.stdout.splitlines():
        line = line.strip()
        if line.startswith("{") and '"type":"run"' in line:
            records.append(json.loads(line))
    if not records:
        sys.stderr.write(f"[warn] no runs from {bot}/{mode}/{seed}: {out.stderr[-400:]}\n")
    return records


def collect(godot: str, bots: list[str], modes: list[str], seeds: int, seed_start: int, days: int,
            params: str | None, weights: str | None, jobs: int, shard: int, scenario: str) -> list[dict]:
    tasks = []
    for mode in modes:
        for bot in bots:
            size = shard_size(bot, shard)
            for start in range(0, seeds, size):
                tasks.append((bot, mode, seed_start + start, min(size, seeds - start)))
    records: list[dict] = []
    with futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        pending = [pool.submit(run_shard, godot, b, m, s, n, days, params, weights, scenario) for b, m, s, n in tasks]
        for future in futures.as_completed(pending):
            records.extend(future.result())
    return records


def shard_size(bot: str, default: int) -> int:
    # Search bots are slow, so give each process fewer seeds.
    return max(1, default // 5) if bot in ("planner", "montecarlo", "greedy") else default


def mann_whitney(a: list[float], b: list[float]) -> tuple[float, float]:
    """Two-sided Mann-Whitney U with normal approximation and tie correction. Returns (U, p)."""
    if not a or not b:
        return float("nan"), float("nan")
    combined = sorted([(v, 0) for v in a] + [(v, 1) for v in b])
    ranks = [0.0] * len(combined)
    i = 0
    ties = 0.0
    while i < len(combined):
        j = i
        while j + 1 < len(combined) and combined[j + 1][0] == combined[i][0]:
            j += 1
        rank = (i + j) / 2 + 1
        for k in range(i, j + 1):
            ranks[k] = rank
        t = j - i + 1
        ties += t ** 3 - t
        i = j + 1
    n1, n2 = len(a), len(b)
    r1 = sum(r for r, (_, g) in zip(ranks, combined) if g == 0)
    u1 = r1 - n1 * (n1 + 1) / 2
    mu = n1 * n2 / 2
    n = n1 + n2
    sigma = math.sqrt(n1 * n2 / 12 * ((n + 1) - ties / (n * (n - 1)))) if n > 1 else 0
    if sigma == 0:
        return u1, 1.0
    z = (abs(u1 - mu) - 0.5) / sigma
    p = math.erfc(z / math.sqrt(2))
    return u1, p


def summarise(records: list[dict], days_cap: int) -> dict:
    groups: dict[tuple[str, str], list[dict]] = {}
    for r in records:
        groups.setdefault((r["adaptive"], r["bot"]), []).append(r)
    rows = {}
    for (mode, bot), runs in groups.items():
        days = [r["days_survived"] for r in runs]
        early = [r["adaptation"]["early_net_per_order"] for r in runs
                 if r["adaptation"]["early_net_per_order"] is not None and r["adaptation"]["late_net_per_order"] is not None]
        late = [r["adaptation"]["late_net_per_order"] for r in runs
                if r["adaptation"]["early_net_per_order"] is not None and r["adaptation"]["late_net_per_order"] is not None]
        ops: dict[str, int] = {}
        actions: dict[str, int] = {}
        for r in runs:
            for k, v in r["operations"].items():
                ops[k] = ops.get(k, 0) + v
            for k, v in r.get("brain_actions", {}).items():
                actions[k] = actions.get(k, 0) + v
        total_ops = sum(ops.values()) or 1
        mean_early = statistics.fmean(early) if early else None
        mean_late = statistics.fmean(late) if late else None
        index = (1 - mean_late / mean_early) if mean_early and mean_late is not None and mean_early > 0 else None
        sd = statistics.stdev(days) if len(days) > 1 else 0.0
        rows[f"{mode}/{bot}"] = {
            "mode": mode, "bot": bot, "n": len(runs),
            "mean_days": statistics.fmean(days), "ci95": 1.96 * sd / math.sqrt(len(days)),
            "median_days": statistics.median(days),
            "lost_by_30": sum(1 for r in runs if r["lost"] and r["days_survived"] <= 30) / len(runs),
            "reached_cap": sum(1 for r in runs if not r["lost"]) / len(runs),
            "mean_crises": statistics.fmean(r["crises_survived"] for r in runs),
            "adaptation_early": mean_early, "adaptation_late": mean_late, "adaptation_index": index,
            "max_op_share": max(ops.values()) / total_ops if ops else 0.0,
            "top_op": max(ops, key=ops.get) if ops else None,
            "brain_actions": actions,
            "in_band": BANDS.get(bot, (0, 1e9))[0] <= statistics.fmean(days) <= BANDS.get(bot, (0, 1e9))[1],
            "days": days,
        }
    comparisons = []
    for mode in sorted({k.split("/")[0] for k in rows}):
        present = [b for b in LADDER if f"{mode}/{b}" in rows]
        for lower, upper in zip(present, present[1:]):
            _, p = mann_whitney(rows[f"{mode}/{lower}"]["days"], rows[f"{mode}/{upper}"]["days"])
            comparisons.append({"mode": mode, "lower": lower, "upper": upper,
                                "delta": rows[f"{mode}/{upper}"]["mean_days"] - rows[f"{mode}/{lower}"]["mean_days"],
                                "p": p})
    ablation = []
    for bot in LADDER:
        on, off = rows.get(f"on/{bot}"), rows.get(f"static/{bot}")
        if on and off:
            _, p = mann_whitney(on["days"], off["days"])
            ablation.append({"bot": bot, "static_days": off["mean_days"], "on_days": on["mean_days"],
                             "change": on["mean_days"] / off["mean_days"] - 1 if off["mean_days"] else None, "p": p})
    return {"rows": rows, "ladder": comparisons, "ablation": ablation, "days_cap": days_cap}


def fmt(v, digits=1):
    if v is None:
        return "–"
    if isinstance(v, float):
        return f"{v:.{digits}f}"
    return str(v)


def markdown(summary: dict) -> str:
    lines = ["| Mode | Bot | n | Mean days ±95% | Median | Lost by 30 | Reached cap | Crises | "
             "Adaptation index | Top op (share) | In band |",
             "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    order = {b: i for i, b in enumerate(LADDER)}
    for key in sorted(summary["rows"], key=lambda k: (k.split("/")[0], order.get(k.split("/")[1], 99))):
        r = summary["rows"][key]
        lines.append(f"| {r['mode']} | {r['bot']} | {r['n']} | {r['mean_days']:.1f} ± {r['ci95']:.1f} | "
                     f"{r['median_days']:.0f} | {r['lost_by_30']:.0%} | {r['reached_cap']:.0%} | {r['mean_crises']:.1f} | "
                     f"{fmt(r['adaptation_index'], 2)} | {r['top_op']} ({r['max_op_share']:.0%}) | "
                     f"{'yes' if r['in_band'] else 'no'} |")
    if summary["ladder"]:
        lines += ["", "| Mode | Lower | Upper | Δ mean days | Mann-Whitney p |", "| --- | --- | --- | --- | --- |"]
        for c in summary["ladder"]:
            lines.append(f"| {c['mode']} | {c['lower']} | {c['upper']} | {c['delta']:+.1f} | {c['p']:.3g} |")
    if summary["ablation"]:
        lines += ["", "| Bot | Static brains (days) | Learning brains (days) | Change | p |",
                  "| --- | --- | --- | --- | --- |"]
        for a in summary["ablation"]:
            lines.append(f"| {a['bot']} | {a['static_days']:.1f} | {a['on_days']:.1f} | "
                         f"{fmt(a['change'] * 100 if a['change'] is not None else None)}% | {a['p']:.3g} |")
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bots", default=",".join(LADDER))
    parser.add_argument("--modes", default="on,static")
    parser.add_argument("--seeds", type=int, default=200)
    parser.add_argument("--seed-start", type=int, default=1000)
    parser.add_argument("--days", type=int, default=120)
    parser.add_argument("--params")
    parser.add_argument("--weights")
    parser.add_argument("--scenario", default="novara")
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) - 2))
    parser.add_argument("--shard", type=int, default=25)
    parser.add_argument("--godot")
    parser.add_argument("--out", default="results/ladder")
    args = parser.parse_args()

    records = collect(godot_path(args.godot), args.bots.split(","), args.modes.split(","), args.seeds,
                      args.seed_start, args.days, args.params, args.weights, args.jobs, args.shard, args.scenario)
    out = ROOT / args.out
    out.parent.mkdir(parents=True, exist_ok=True)
    with open(out.with_suffix(".jsonl"), "w", encoding="utf-8") as f:
        for r in records:
            f.write(json.dumps(r) + "\n")
    summary = summarise(records, args.days)
    for row in summary["rows"].values():
        row.pop("days")
    out.with_suffix(".json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    table = markdown_from_records(records, args.days)
    out.with_suffix(".md").write_text(table, encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8")
    print(table)


def markdown_from_records(records: list[dict], days_cap: int) -> str:
    return markdown(summarise(records, days_cap))


if __name__ == "__main__":
    main()
