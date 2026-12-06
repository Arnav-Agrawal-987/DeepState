"""Tunes institution brain parameters with an evolution strategy against a league of player bots.

    python tools/tune_brains.py --generations 20 --out results/tune

Brain parameters (adaptive.params) are searched, plus three scenario rules that set the late-game
clock (prefixed "scenario_tuning."). The objective asks for target bands of days survived per bot,
not for the hardest possible game: weak play must lose quickly, fixed patterns must be punished by
learning (compared with static brains), and skilled play must keep headroom. The best-response bot,
which acts only on public information with simple rules, stands in for a skilled human. Planner,
Monte Carlo and reader are held out for evaluation. Each generation uses fresh seeds, shared
by every candidate (common random numbers), and the incumbent is re-evaluated so a lucky draw cannot
stick.

The best parameters are written to <out>/best_params.json. Apply them by copying into the scenario's
"adaptive": {"params": ...} block.
"""
from __future__ import annotations

import argparse
import concurrent.futures as futures
import json
import math
import random
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_ladder import ROOT, godot_path, run_shard  # noqa: E402

# name, low, high, log scale
SPACE = [
    ("utility.suspicion", 0.5, 6.0, True),
    ("utility.stress", 0.3, 2.5, True),
    ("utility.capacity", 0.1, 2.0, True),
    ("utility.budget", 0.05, 1.0, True),
    ("audit_power", 0.15, 0.7, False),
    ("caught_multiplier", 1.0, 3.0, False),
    ("vigilance_block", 0.3, 0.9, False),
    ("vigilance_step", 0.1, 0.4, False),
    ("vigilance_upkeep", 0.1, 1.5, True),
    ("vigilance_decay", 0.01, 0.06, False),
    ("budget_regen", 0.05, 0.2, False),
    ("capture_strength", 0.1, 0.8, False),
    ("capture_threshold", 35.0, 85.0, False),
    ("temperature", 0.2, 1.5, True),
    ("threat_memory", 0.15, 0.6, False),
    ("audit_stress", 1.0, 10.0, False),
    ("lock_yield", 0.1, 0.8, False),
    ("drain_amount", 5.0, 25.0, False),
    ("influence_diffusion", 0.0, 0.04, False),
    ("contact_gain", 4.0, 14.0, False),
    ("support_rate", 1.0, 4.0, False),
    ("scenario_tuning.daily_tension", 4.5, 7.5, False),
    ("scenario_tuning.relevance_step", 0.3, 2.5, False),
    ("scenario_tuning.turnover_step", 0.2, 1.25, False),
]
TRAIN_ON = ["idle", "random", "spammer", "turtle", "drainer", "rotator", "greedy", "best_response"]
TRAIN_STATIC = ["spammer", "turtle", "rotator"]
ABLATION_WEIGHT = {"spammer": 3, "turtle": 8, "rotator": 8}
BANDS = {"idle": (0, 15), "random": (0, 30), "spammer": (25, 50), "turtle": (25, 50), "drainer": (12, 50),
         "rotator": (25, 50), "greedy": (60, 85), "best_response": (65, 100)}
WEIGHTS_PATH = str(ROOT / "tools/best_response_weights.json")
ABLATION_TARGET = 0.75  # learning brains should cut fixed-pattern survival to at most 75% of static


def defaults() -> dict:
    rules = json.loads((ROOT / "content/rules.json").read_text(encoding="utf-8-sig"))["adaptive"]["params"]
    scenario = json.loads((ROOT / "content/scenarios/novara.json").read_text(encoding="utf-8"))
    rules_override = scenario.get("adaptive", {}).get("params", {})
    for key, value in rules_override.items():
        if isinstance(value, dict):
            rules[key].update(value)
        else:
            rules[key] = value
    base_tuning = json.loads((ROOT / "content/rules.json").read_text(encoding="utf-8-sig"))["tuning"]
    base_tuning.update(scenario.get("tuning", {}))
    rules["scenario_tuning"] = base_tuning
    return rules


def get(params: dict, name: str) -> float:
    node = params
    for part in name.split("."):
        node = node[part]
    return float(node)


def to_unit(params: dict) -> list[float]:
    out = []
    for name, lo, hi, log in SPACE:
        v = min(max(get(params, name), lo), hi)
        out.append((math.log(v) - math.log(lo)) / (math.log(hi) - math.log(lo)) if log else (v - lo) / (hi - lo))
    return out


def from_unit(x: list[float]) -> dict:
    out: dict = {}
    for (name, lo, hi, log), u in zip(SPACE, x):
        u = min(max(u, 0.0), 1.0)
        v = math.exp(math.log(lo) + u * (math.log(hi) - math.log(lo))) if log else lo + u * (hi - lo)
        parts = name.split(".")
        if len(parts) == 2:
            out.setdefault(parts[0], {})[parts[1]] = round(v, 4)
        else:
            out[name] = round(v, 4)
    return out


def evaluate_many(godot: str, candidates: list[dict], seed: int, cheap_seeds: int, greedy_seeds: int,
                  jobs: int, workdir: Path, tag: str) -> list[dict]:
    tasks = []
    for index, params in enumerate(candidates):
        path = workdir / f"{tag}_{index}.json"
        path.write_text(json.dumps(params), encoding="utf-8")
        for bot in TRAIN_ON:
            if bot == "greedy":
                for start in range(0, greedy_seeds, 2):
                    tasks.append((index, bot, "on", seed + start, min(2, greedy_seeds - start), str(path)))
            elif bot == "best_response":
                for start in range(0, cheap_seeds, 10):
                    tasks.append((index, bot, "on", seed + start, min(10, cheap_seeds - start), str(path)))
            else:
                tasks.append((index, bot, "on", seed, cheap_seeds, str(path)))
        for bot in TRAIN_STATIC:
            tasks.append((index, bot, "static", seed, cheap_seeds, str(path)))
    results: list[dict] = [{} for _ in candidates]
    with futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        pending = {pool.submit(run_shard, godot, bot, mode, s, n, 120, path,
                               WEIGHTS_PATH if bot == "best_response" else None, "novara"): (i, bot, mode)
                   for i, bot, mode, s, n, path in tasks}
        for future in futures.as_completed(pending):
            i, bot, mode = pending[future]
            results[i].setdefault(f"{mode}/{bot}", []).extend(future.result())
    return [score(r) for r in results]


def score(groups: dict) -> dict:
    days = {k: statistics.fmean(r["days_survived"] for r in v) for k, v in groups.items() if v}
    lost30 = {k: sum(1 for r in v if r["lost"] and r["days_survived"] <= 30) / len(v) for k, v in groups.items() if v}
    penalty = 0.0
    parts = {}
    for bot, (lo, hi) in BANDS.items():
        d = days.get(f"on/{bot}")
        if d is None:
            penalty += 100
            continue
        miss = max(0.0, lo - d) + max(0.0, d - hi)
        parts[bot] = miss
        penalty += miss / 5 + (miss / 10) ** 2
    penalty += 10 * max(0.0, 0.95 - lost30.get("on/random", 0.0))
    for bot in TRAIN_STATIC:
        on, off = days.get(f"on/{bot}"), days.get(f"static/{bot}")
        if on and off:
            ratio = on / off
            parts[f"ablation_{bot}"] = ratio
            penalty += ABLATION_WEIGHT[bot] * max(0.0, ratio - ABLATION_TARGET)
    archetype_best = max(days.get(f"on/{b}", 0) for b in ["spammer", "turtle", "drainer", "rotator"])
    penalty += max(0.0, archetype_best - days.get("on/greedy", 0) + 5) / 5
    # Skill must pay: reading the institutions should clearly outlast any fixed pattern.
    penalty += max(0.0, archetype_best + 10 - days.get("on/best_response", 0)) / 5
    return {"penalty": penalty, "days": days, "parts": parts}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--generations", type=int, default=20)
    parser.add_argument("--population", type=int, default=10)
    parser.add_argument("--sigma", type=float, default=0.12)
    parser.add_argument("--cheap-seeds", type=int, default=40)
    parser.add_argument("--greedy-seeds", type=int, default=12)
    parser.add_argument("--jobs", type=int, default=20)
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument("--godot")
    parser.add_argument("--out", default="results/tune")
    args = parser.parse_args()

    rng = random.Random(args.seed)
    out = ROOT / args.out
    out.mkdir(parents=True, exist_ok=True)
    godot = godot_path(args.godot)
    mean = to_unit(defaults())
    sigma = args.sigma
    best = {"penalty": math.inf}
    log = open(out / "log.jsonl", "a", encoding="utf-8")
    for generation in range(args.generations):
        seed = 50000 + generation * 1000
        noise = []
        for _ in range(args.population // 2):
            eps = [rng.gauss(0, 1) for _ in SPACE]
            noise += [eps, [-e for e in eps]]
        points = [mean] + [[m + sigma * e for m, e in zip(mean, eps)] for eps in noise]
        points = [[min(max(u, 0.0), 1.0) for u in p] for p in points]
        scores = evaluate_many(godot, [from_unit(p) for p in points], seed, args.cheap_seeds, args.greedy_seeds,
                               args.jobs, out, f"g{generation}")
        ranked = sorted(range(len(points)), key=lambda i: scores[i]["penalty"])
        mu = max(2, len(points) // 3)
        weights = [math.log(mu + 0.5) - math.log(r + 1) for r in range(mu)]
        total = sum(weights)
        mean = [sum(weights[r] * points[ranked[r]][k] for r in range(mu)) / total for k in range(len(SPACE))]
        sigma *= 0.96
        top = ranked[0]
        record = {"generation": generation, "sigma": sigma, "incumbent_penalty": scores[0]["penalty"],
                  "best_penalty": scores[top]["penalty"], "best_days": scores[top]["days"],
                  "best_parts": scores[top]["parts"], "best_params": from_unit(points[top])}
        log.write(json.dumps(record) + "\n")
        log.flush()
        print(f"gen {generation:2d}  incumbent {scores[0]['penalty']:7.2f}  best {scores[top]['penalty']:7.2f}  "
              + "  ".join(f"{k.split('/')[1]}={v:.0f}" for k, v in sorted(scores[top]["days"].items()) if k.startswith("on/")),
              flush=True)
        # Keep the best seen so far, judged on its own generation's seeds.
        if scores[top]["penalty"] < best["penalty"]:
            best = {"penalty": scores[top]["penalty"], "params": from_unit(points[top]), "generation": generation,
                    "days": scores[top]["days"], "parts": scores[top]["parts"]}
            (out / "best_params.json").write_text(json.dumps(best["params"], indent=2), encoding="utf-8")
    final = from_unit(mean)
    (out / "final_mean_params.json").write_text(json.dumps(final, indent=2), encoding="utf-8")
    # Confirm the final mean and the best candidate on fresh seeds and pick the better one.
    confirm = evaluate_many(godot, [final, best["params"]], 990000, args.cheap_seeds * 2, args.greedy_seeds * 2,
                            args.jobs, out, "confirm")
    chosen = final if confirm[0]["penalty"] <= confirm[1]["penalty"] else best["params"]
    (out / "chosen_params.json").write_text(json.dumps(chosen, indent=2), encoding="utf-8")
    summary = {"final_mean": confirm[0], "best": confirm[1], "chosen": "final_mean" if chosen is final else "best"}
    (out / "confirm.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print("confirmation:", json.dumps({k: v["penalty"] for k, v in (("final_mean", confirm[0]), ("best", confirm[1]))}))


if __name__ == "__main__":
    main()
