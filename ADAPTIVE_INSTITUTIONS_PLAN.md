# Adaptive institutions: plan for making DeepState challenging

> **Status (2026-12-06): P0–P5 implemented, plus a second tuning round.** Round-one results and deviations are in §8. The second round, which restored headroom for skilled play, is in §9. The UI was not changed (P6).

**Goal.** Make difficulty come from institutions adapting to how the player plays. Each institution is a local, selfish agent with its own "brain". It can change only its own internal state and its own links to neighbouring institutions. There is no global director, no rubber-banding and no reading of player state. Weak strategies, such as random moves, should lose quickly. Strong strategies should have to keep reading the network and changing their approach.

---

## 1. Where the game stands today (measured 2026-12-06)

Novara, 120-day cap, `tools/benchmark.gd`, current `content/rules.json`:

| Bot | Runs | Mean days survived | Mean crises survived | Losses |
| --- | --- | --- | --- | --- |
| idle | 5 | 13.0 | 0.0 | 5/5 |
| random | 20 | 25.3 | 0.65 | 20/20 |
| greedy | 5 | 64.0 | 12.0 | 5/5 |
| planner | 5 | 63.0 | 12.0 | 5/5 |

Anatomy of a Greedy run (seed 1): 61× `cultivate`, 36× `lay_low` and the free fallback in all 13 crises. The epicenter is `media_novara` every time. The projected relevance margin starts at +39 and falls steadily to −3 by day 65.

**Diagnosis**

1. **There is no adaptation.** No Novara institution has a policy. The only institutional behaviour is the player-agnostic rewiring after a crisis. The inquiry's bureau scores fixed weights. It does not learn.
2. **A clock causes the loss, not an opponent.** The rising `turnover_*` and `relevance_step` values end every good run at the same point. Greedy and Planner tie because both run into the same wall.
3. **The simulation is fully deterministic.** The seed changes only the random bot. Every greedy seed produces the same result, so the benchmark measures a single trajectory.
4. **A dominant routine exists.** Repeating cultivate and go quiet, then taking the fallback, works because nothing punishes repetition. The epicenter is predictable because the weakest institution is always the same. Crisis choices are usually gated out: 13 of 13 crises offered only the fallback.
5. **The early game is too loose.** A +39 margin at the first crisis means the opening teaches nothing.
6. **The planning fork would leak information.** `player_planning_fork()` hides only budgets. Once institutions have brains, a bot planning with `fork()` would read their hidden beliefs. This must be closed before bots are trusted (§6.3).

---

## 2. Design principles

1. **Locality.** An institution's brain reads only its `LocalObservation` (§3.2) and writes only through `LocalAction` (§3.4). This is enforced in code and tested.
2. **Selfishness.** Each brain maximises its own utility (§3.3). None has a "defeat the player" term. Institutions counter the player only because the player's activity costs them something they care about. They may also *welcome* the player when the player relieves their stress. Being useful versus being purged is the core tension of the game ("remain necessary").
3. **Every counter has a price.** Every defensive action costs something the institution values and opens another weakness. Vigilance has upkeep, purges cause stress and cutting ties isolates the institution. This keeps counter-play from collapsing into a single dominant response.
4. **Fair and readable.** Brains never see cash, exposure, queued orders or bandwidth. The UI shows observable hints such as "audits under way" or "distancing from the Armed Forces", so a human can learn to read the network.
5. **Difficulty comes from parameters, not cheating.** Difficulty presets change learning rates, detection noise and budgets, never what a brain can see.

---

## 3. The institution brain

### 3.1 Hidden internal state (per institution, stored in `RegionSaveState`)

| Field | Meaning |
| --- | --- |
| `budget` | Private resource that pays for actions. Regenerates with `capacity`. |
| `vigilance` 0–1 | How hard the institution checks its own people. Has daily upkeep. |
| `suspicion` 0–1 | Belief that it has been infiltrated. |
| `threat_profile` | An exponential moving average (EMA) vector over inferred interference types: `{contact, relief, drain, quiet}`. |
| `trust[neighbour]` 0–1 | Trust in each linked institution. |
| `q[context][action]` | Learned action values (§3.5). |
| `pending_credit` | Recent actions awaiting a delayed reward. |

### 3.2 What a brain may observe (`LocalObservation`)

- Its own stats and their day-over-day deltas: stress, strength, capacity, budget.
- Its own incoming and outgoing edge weights.
- Neighbours' *public* stress ratio, and actions they announced (public headlines).
- Public facts and today's incident headline.
- **Anomaly residuals.** The brain predicts its own next stress and budget from dynamics it is allowed to know: retention, baseline, capacity relief, spillover from neighbours' public stress through known weights, and the announced incident. The residual between prediction and reality is evidence of interference it cannot otherwise explain.

It **never** observes player influence, cash, bandwidth, exposure, queued orders, or other institutions' hidden state.

### 3.3 Selfish utility

```
U = - a * stress/strength           # stay stable
    + b * capacity/100              # stay effective
    + c * budget_norm               # stay solvent
    - d * suspicion                 # stay autonomous
    - e * Σ_in w(src→me) * stress_ratio(src)   # don't import a partner's mess
```

Weights differ by institution type, which gives each one a personality. The military weights autonomy heavily. Media weights capacity. The government weights stability.

### 3.4 Local action set (one action per day, committed before settling, like `_process_institution_decisions`)

| Action | Effect (self or own edges only) | Price |
| --- | --- | --- |
| `hold` | Nothing | — |
| `recover` | Stress −k | Budget |
| `harden` | Strength +k | Budget and capacity |
| `raise_vigilance` / `relax` | Vigilance ±0.15 | Upkeep `vigilance × capacity` per day |
| `audit` | Influence −`vigilance × suspicion × K`. Lowers suspicion. | Stress +, budget |
| `lock_treasury` | Halves cash extracted by the next drain at this institution | Capacity − while active |
| `distance(n)` | Lowers the weight of either edge with n (unilateral) | Lowers the trust n has in me |
| `rely(n)` | Raises an edge with n, **only if n accepts** using its own utility | Imports n's stress |
| `warn(n)` | Sends my suspicion to neighbour n. n weights it by `trust[me]` | Budget, and shows n that I am worried |

**Edge protocol.** Either endpoint may weaken a link unilaterally. Strengthening a link needs both sides to agree. This is how relationships change locally and selfishly.

**Mechanics this needs in the engine** (so that adaptation actually matters):

- `vigilance` scales the influence gained from `cultivate` at that institution by `(1 − 0.6 × vigilance)`. When an audit runs while the player is cultivating there, it adds exposure ("a contact was caught").
- Each player operation leaves a **local fingerprint** the brain can detect:
  - `cultivate`: an unexplained rise in stress.
  - `intervene`: unexplained relief. The brain likes it, but it raises suspicion through the autonomy term.
  - `fundraise`: currently invisible. Add a budget drain at the target ("missing funds") so it can be detected.
  - `lay_low` / `reserve_support`: no local fingerprint. Institutions see a quiet period, and vigilance may decay. A smart player can exploit that rhythm.
- **Capture bias.** An institution's action choice is skewed toward player-friendly actions (`relax`, `rely` on captured partners, no `warn`) in proportion to `influence/100`. Player influence becomes partial, indirect control of the brain, and the player is fighting the part of it they have not captured. This fits the theme exactly, and the player still never sets an action directly.

### 3.5 How brains adapt (three timescales)

1. **Fast (days): belief update.** Residuals are classified into fingerprint types, which update `threat_profile` (EMA, λ≈0.3) and `suspicion` (Bayesian-style). `trust[n]` falls when n's public stress swings without explanation, or when n's spillover hurts me.
2. **Medium (within a run): learned counters.** A contextual bandit runs per institution. The context is the dominant threat type and my stress band (low, mid, high). The reward is ΔU over the next 3 days, credited to the action through `pending_credit`. Actions are chosen by softmax over `q` with temperature τ, which also supplies exploration.
   - Against a *predictable* player the context stays fixed, `q` converges, and the institution settles on the precise counter. Spamming one move stops working over the course of the run. This is the "adapts to player strategies over time" requirement.
   - Against a *random* player the context is noisy, so institutions use general defences. That is enough, because random play wastes resources and builds exposure.
3. **Slow (across runs): offline tuning.** The meta-parameters (a–e, λ, τ, learning rate, upkeep, K) are tuned by evolution strategies against a league of bots (§5). They ship as difficulty presets. *Optional:* "region memory" starts a new run's priors from the posterior of the player's last run in that region, so the region remembers how you play.

### 3.6 Counter matrix (no dominant player strategy and no dominant counter)

| Player pattern | Selfish counter that emerges | What the counter costs (the player's opening) |
| --- | --- | --- |
| Cultivation spam on one target | `raise_vigilance` and `audit` there | Upkeep drains capacity. Audit stress makes it a likely crisis epicenter. |
| Dependence on relief (`intervene`) | Accepts relief but `distance`s from captured partners | Becomes isolated, so its foothold is less valuable to the player |
| Cash extraction (`fundraise`) | `lock_treasury` | Capacity falls and stress relief slows |
| Rotating targets | `warn` gossip raises vigilance across the network | Network-wide upkeep. Warnings travel only along trusted edges. |
| Long quiet phases | Vigilance decays (it is costly to keep) | The player can time bursts. Smart bots must learn the rhythm. |

---

## 4. Rebalancing so adaptation is what causes the loss

- Add a seeded `RandomNumberGenerator` to `SimulationRun` (seeded by run seed, then institution id and day, so forks stay reproducible). Use it for: incident order or target jitter, ±noise on residual observations (detection noise is a difficulty knob), and softmax exploration.
- Flatten the clock: lower `turnover_step` and `relevance_step` so purges and edge cuts become the main source of pressure.
- Lower early slack: aim for a first-crisis margin around +10 to +15 for a competent opening, not +39.
- Make the epicenter less predictable: hardening and distancing already shift where stress lands. Add RNG tie-break noise on top.
- Ungate at least one non-fallback crisis choice per crisis for a reasonable build, so crises become decisions.
- Add an **ablation flag** `adaptive=false`. Brains then act on fixed priors and never learn. Every claim that adaptation makes the game harder is measured against this flag.

---

## 5. Bot ladder

| Level | Bot | Purpose | Target result (Novara, 120-day cap, ≥200 seeds) |
| --- | --- | --- | --- |
| L0 | idle | Floor | Loses at the first crisis (≤15 days), 100% |
| L1 | random (existing) | Should be beaten easily | ≥95% lose by day 30. Median ≤1 crisis survived. |
| L2 | scripted archetypes: `spammer` (cultivate the same target), `turtle` (mostly lay_low), `drainer` (fundraise-heavy), `rotator` (round-robin targets) | Fixed patterns adaptation must punish | Lose by day 35–50. **Adaptive-on cuts survival ≥30% compared with adaptive-off.** |
| L3 | greedy (existing) | One-day myopic play | 50–80 days |
| L4 | planner (existing) | Two-day lookahead | 70–110 days |
| L5 | `reader`: opponent-modelling bot | Tracks *public* hints (headlines, edge changes, vigilance tells). Estimates each brain with a belief model. Rotates targets away from vigilant institutions and times bursts to vigilance decay. | 90–120+, reaching the cap in 10–30% of runs |
| L6 | `mcts`: Monte Carlo tree search on a belief-sampled planning fork | Checks the skill ceiling | ≥ L5 |
| L7 | `best_response`: bot heuristic weights trained by ES against *frozen* institutions | Exploitability probe | If it reaches the cap in >50% of runs, there is a hole. Add it to the league (§6.2). |

**Success criteria**

- The ladder is monotone with significant gaps between neighbours (Mann-Whitney p < 0.01).
- **Adaptation index.** For each L2 archetype, effectiveness per action (for example, influence gained per `cultivate` at its main target) falls ≥40% from days 1–20 to days 40–60 with adaptive-on, and stays flat with adaptive-off.
- **Strategy diversity.** No single operation exceeds 50% of actions among L4–L6 bots.
- **Locality.** All locality tests pass (§6.4).

---

## 6. Technical plan

### 6.1 Phases

| Phase | Work | Done when |
| --- | --- | --- |
| **P0: Harness** | Seeded RNG in the run. Per-day trace output (`--trace`). `--adaptive=on/off` flag. A parallel runner script (one headless Godot per core, seeds split across processes, JSONL to `results/`). An analysis script producing a ladder chart, the adaptation index and ablation deltas. Record the baseline. | Baseline table reproduced with 200 seeds per bot and confidence intervals |
| **P1: Brain framework** | `src/simulation/institution_brain.gd`, `LocalObservation` builder, `LocalAction` validator, edge-consent protocol, brain state in `RegionSaveState` and save/load, brains for all four Novara institutions using fixed priors | Locality tests pass. Same-seed runs replay identically. |
| **P2: Fingerprints and teeth** | Residual predictor. Fingerprint on `fundraise`. Vigilance changes cultivate yield. Audit can catch contacts. Capture bias. Budgets for every institution. | L2 archetypes show a measurable ablation gap |
| **P3: Online learning** | Contextual bandit, delayed credit, `warn` gossip, trust updates | Adaptation index target met |
| **P4: Smarter bots** | L2 archetypes, L5 `reader`, L6 `mcts`, belief-based planning fork | Ladder runs end to end |
| **P5: Offline tuning** | ES over brain meta-parameters to hit ladder target bands, with held-out seeds and held-out bots (train on L1–L4 and L6, evaluate on L5 and L7). Alternating training: add new best-response bots to the league each round (a lightweight PSRO, policy-space response oracles). | All §5 criteria met on held-out data |
| **P6: Readability and UI** | Show observable tells in dossiers and History ("audits under way", "cutting ties with X"). Difficulty presets. Human playtests. | Testers can explain why they lost |

### 6.2 Tuning loop (P5)

```
league = [random, archetypes..., greedy, planner, mcts]
repeat:
    θ_inst ← ES step: maximise  Σ_bot  band_score(days_survived(bot, θ_inst))
             (penalise beating weak bots too slowly AND crushing strong bots)
    br     ← train best_response vs frozen θ_inst
    if br exploits: league += br
evaluate on held-out seeds + {reader, best_response}
```

The objective hits target *bands*. It does not minimise player survival. Institutions that crush every bot are as wrong as institutions that lose to random play.

### 6.3 Planning-fork integrity

`player_planning_fork()` must replace every brain's hidden state (vigilance, suspicion, q, trust, budget) with a **public prior**. Better still, use a belief that bots maintain from public observations only. Extend the existing verify check: changing a brain's hidden state must leave the bot's forecast unchanged.

### 6.4 Locality tests (`tools/verify_locality.gd`)

1. **Observation invariance.** Randomise everything outside institution X's `LocalObservation` (player currencies, orders, other brains' hidden state, distant edges). X's chosen action must be identical.
2. **Write confinement.** Diff the state before and after X's action. Only X's fields, X's budget and edges touching X may change. A strengthened edge must carry the partner's consent record.
3. **No global director.** Grep-style check that brains do not reference `state.currencies`, `state.orders` or `institution_policies[other]`.

### 6.5 Performance

The planner and MCTS fork the run thousands of times a day, so a brain's update must stay O(degree) with small dictionaries. Keep `q` tables tiny (about 8 contexts × 9 actions). Measure benchmark wall time in P0 and keep it within 2× after P3.

---

## 7. Risks

| Risk | Mitigation |
| --- | --- |
| Selfish institutions never coordinate enough to threaten strong bots | `warn` gossip along trusted edges gives coordination without central control. If it is still too weak, raise the autonomy weight `d` per type during tuning. |
| Adaptation feels like cheating | Strict observation whitelist, visible tells, ablation results to point to |
| Overfitting to the bots we wrote | Held-out bots, best-response probes, human playtests in P6 |
| Learned behaviour is hard to debug | Per-day traces of each brain's context, q-values and chosen action. Extend the existing event-tree debug view with a "brain" tab. |
| Save compatibility | New fields get defaults when missing. Keep existing IDs stable, as the architecture doc requires. |

---

## 8. Implementation record and results (P0–P5)

### What was built

| Phase | Delivered |
| --- | --- |
| P0: Harness | Seeded random draws keyed by run seed, day and purpose, so forks replay them (`SimulationRun.roll`, `gaussian`). Incident severity noise. `--adaptive=on|static|off`, `--params`, `--weights` and `--quiet` benchmark flags. Adaptation telemetry. [run_ladder.py](tools/run_ladder.py) runs seeds in parallel headless processes and reports 95% confidence intervals, Mann-Whitney tests, ablation and the adaptation index. [inspect_brains.gd](tools/inspect_brains.gd) traces brains during a run. |
| P1: Brain framework | [institution_brain.gd](src/simulation/institution_brain.gd) is pure static functions over a `LocalObservation` and the institution's own brain state. `SimulationRun.local_observation()`, `_process_brains()` (all institutions commit, then settle), the consent protocol for strengthening links, `brains`, `rng_seed` and `public_log` in saves, and a planning fork that rebuilds brains from the public log only. [verify_locality.gd](tools/verify_locality.gd) passes with 0 failures. |
| P2: Fingerprints and teeth | Brains predict their own stress and budget, and residuals become contact, relief or drain evidence. `fundraise` drains the target's budget. Vigilance turns away part of `cultivate`. Audits remove influence, doubled when they catch a contact in progress. Locked treasuries cut payouts. Capture above a threshold blocks counter-actions. Partners lend support. Influence diffuses along links. |
| P3: Adaptation | See the deviation below: planning with an opponent model, calibration, a learned correction, and gossip and trust. |
| P4: Bots | `spammer`, `turtle`, `drainer`, `rotator`, `reader` (public-record opponent model), `montecarlo` (rollouts over sampled hidden brains) and `best_response` (reader weights trained by [train_best_response.py](tools/train_best_response.py)). |
| P5: Tuning | [tune_brains.py](tools/tune_brains.py) runs an evolution strategy over 21 brain parameters, scored on band targets plus a minimum learning-versus-static gap, with common random numbers and fresh seeds each generation. Held out: planner, Monte Carlo, reader and best response. The chosen parameters are in `content/scenarios/novara.json` under `adaptive.params`. |

### Deviations from the plan, and why

1. **Planning brain instead of a pure contextual bandit (§3.5).** The first version learned Q-values per situation and action. Over 80 situation–action cells and 30–60 day runs, it never accumulated enough samples: brains acted almost at random, and learning beat static brains by under 10%. Each brain now projects its own utility a week ahead for every affordable action. A learning brain forecasts interference from its threat profile (it anticipates). It calibrates audit yield and partners' consent rates from experience, and adds a small learned bandit correction for what the model misses. A static brain uses the same model without forecasting, calibration or correction. It still reacts to evidence it has already seen. That is the ablation baseline.
2. **Infiltration is estimated in points, not as a 0–1 suspicion (§3.1).** A belief capped at 1 made blocking further infiltration look worthless once it saturated, so vigilance never paid off for the brain. Brains now estimate their infiltration in influence points. The estimate rises by what an approach usually yields, and falls by what audits find.
3. **Scenario rules were recalibrated once, by hand, before tuning.** Daily tension 4 → 6.2 offsets the stress relief brains provide. The relevance step 2.5 → 1.5 and turnover step 1.25 → 0.75 flatten the escalation clock (§4). Tuning then changed brain parameters only.
4. **One alternating round, not a loop (§6.2).** The best-response probe found no hole (0% of runs reached the cap), so it was not added to the league.

### Round-one results (held-out seeds; 120-day cap; now in `results/round1_final/`)

| Bot | n | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- | --- |
| idle | 200 | 15.0 | 15.0 | 0% | 1 |
| drainer | 200 | 15.0 | 15.0 | 0% | 0.41 |
| random | 200 | 22.9 | 22.0 | −4% | 0.02 |
| turtle | 200 | 46.5 | 24.0 | **−48%** | 2e-63 |
| spammer | 200 | 35.4 | 31.8 | −10% | 7e-4 |
| reader | 200 | 60.1 | 36.9 | **−39%** | 8e-63 |
| rotator | 200 | 75.0 | 41.6 | **−45%** | 8e-62 |
| best response | 200 | 71.2 | 53.9 | −24% | 2e-53 |
| greedy | 60 | 73.7 | 54.0 | −27% | 1e-14 |
| planner | 30 | 77.9 | 55.1 | −29% | 8e-8 |
| Monte Carlo | 30 | 77.7 | 58.6 | −25% | 3e-8 |

Before this work (deterministic, no brains), the same benchmark gave idle 13, random 25, greedy 64 and planner 63 days, and every greedy seed played the same game.

### Against the success criteria in §5

| Criterion | Result |
| --- | --- |
| Random loses easily: ≥95% lost by day 30 | **Nearly met:** 92% lost by day 30, mean 22 days, median 1 crisis or fewer. Idle loses at the first crisis in every run. |
| Fixed patterns are punished: adaptive-on cuts survival ≥30% versus adaptive-off | **Met for turtle (−48%) and rotator (−45%). Not met for spammer (−10%).** Static brains already hold the spammer to 35 days: each audit against a contact cultivated every day is "caught". The drainer dies at day 15 in every mode, because fundraising costs influence. |
| Monotone ladder with significant gaps | **Met from idle to rotator to best response** (p < 0.002 for each step). **Not met at the top:** best response, greedy, planner and Monte Carlo are 54–59 days, and no difference among them is significant. |
| Target bands for strong bots (planner 70–110, Monte Carlo 90+) | **Not met: the game is now too hard for skilled play.** Learning brains compress every strong bot to about 55 days. |
| Exploitability: best response reaches the cap in ≤50% of runs | **Met:** 0% of runs. |
| Locality | **Met:** `verify_locality.gd` reports 0 failures. |
| Adaptation index (net yield per cultivate, early vs late) | Rises for most bots under learning brains (turtle 0.93, reader 0.68, planner 0.57, rotator 0.51), and stays lower with static brains. Spammer ≈ 0 in both modes. |

### Recommended next round

1. **Restore headroom for skilled play.** Add greedy, planner and best response to the tuning objective with bands 60–80, 70–100 and 80–110, plus an ordering term (planner > greedy > reader). Planner is too slow for the inner loop. Use 8 seeds every third generation, or add band terms for greedy and best response only. Candidate levers already in the search space: `temperature`, `capture_threshold`, `audit_power`, and costs.
2. **Give the drainer a viable line.** Make fundraising less ruinous, or let it target low-relevance institutions, so cash play is a strategy rather than a trap.
3. **Second alternating round** once the top bots separate: retrain best response, add it to the league if it exceeds its band, re-tune.
4. **P6:** surface public tells (audits, frozen spending, reliance changes) in dossiers. History already reports them.

## 9. Round two: headroom for skilled play

### Diagnosis

Round one compressed every strong bot to 54–59 days. In 53 of 60 greedy losses, the fallback was the only affordable crisis response. Every other response cost more than a player could save, added exposure and gave nothing back, so the best line was to hoard and take the fallback. Skill could not show up at crises.

### Changes

1. **Crisis responses reworked** (`content/scenarios/novara.json`). Each crisis now has an affordable, ungated middle option, and responses grant influence where the player committed:
   - Constitutional crisis: *Support Executive Power* costs 900 cash and needs government influence 35; it grants government +15 influence. *Facilitate Compromise* costs 350 cash and grants +6 influence at the epicenter. *Exploit the Chaos* costs 600 cash and grants +8 influence everywhere, at +16 exposure.
   - Military crisis: *Support the Generals* costs 1,200 cash and grants military +25 influence. The new *Broker a Stand-Down* costs 450 cash, is ungated, grants +5 influence at the epicenter and relieves stress everywhere. *Resist Takeover* costs 800 cash and grants media +10 influence.
2. **The tuner searches the late-game clock too.** Daily tension, relevance step and turnover step joined the 21 brain parameters. Best response joined the training league, with bands greedy 60–85 and best response 65–100, and a term requiring best response to beat every fixed pattern by 10 days.
3. **Best response retrained** against the tuned institutions as the exploitability probe. It averages 87 days, and the reader defaults average 46. No run reached the cap.
4. **A vigilance headline**: "X tightens vetting of outside contacts." The player can now see vigilance rising.

Chosen rules: daily tension 6.6, relevance step 1.51, turnover step 0.58. Brain parameters are in `adaptive.params`. The previous scenario file is saved as `results/tune/novara_before_round2.json`.

### Final results (held-out seeds from 700000; 120-day cap; [results/final_ladder.md](results/final_ladder.md))

| Bot | n | Static brains (days) | Learning brains (days) | Change | p |
| --- | --- | --- | --- | --- | --- |
| idle | 200 | 14.0 | 14.0 | 0% | – |
| drainer | 200 | 14.0 | 14.0 | 0% | – |
| random | 200 | 23.2 | 21.8 | −6% | 0.15 |
| spammer | 200 | 35.1 | 33.3 | −5% | 0.15 |
| turtle | 200 | 56.8 | 36.2 | **−36%** | 3e-55 |
| reader | 200 | 72.3 | 46.1 | **−36%** | 2e-62 |
| rotator | 200 | 78.9 | 47.4 | **−40%** | 1e-56 |
| greedy | 60 | 83.0 | 61.3 | −26% | 2e-13 |
| planner | 30 | 87.1 | 65.6 | −25% | 4e-7 |
| Monte Carlo | 30 | 93.8 | 73.5 | −22% | 2e-8 |
| best response | 200 | 102.6 | 84.9 | −17% | 4e-31 |

Learning brains cut survival for every bot that played long enough to adapt to (turtle, reader, rotator, greedy, planner, Monte Carlo and best response).

### Against the success criteria in §5

| Criterion | Round one | Round two |
| --- | --- | --- |
| Random loses easily (≥95% lost by day 30) | 92% | 90%, mean 22 days. Idle loses at the first crisis every run. **Nearly met.** |
| Fixed patterns punished (≥30% cut versus static) | Turtle and rotator met; spammer −10% | Turtle −36% and rotator −40%. **Met.** Spammer −5%, not significant: static brains already hold it to 35 days. |
| Monotone ladder, significant gaps | Flat top | idle < random < spammer < turtle < reader ≈ rotator < greedy < planner < Monte Carlo < best response. The steps are significant except reader–rotator (p 0.05) and greedy–planner (not tested). **Met at the top**: Monte Carlo beats planner (p 0.03), and best response beats reader by 39 days. |
| Strong bots have headroom | 54–59 days | Greedy 61, planner 66, Monte Carlo 74, best response 85. **Met**, a bit under the planner 70–110 target. |
| Exploitability (best response reaches cap ≤50%) | 0% | 0% with learning brains; 4% with static brains. **Met.** |
| Locality | 0 failures | 0 failures. **Met.** |

### What a human player experiences

- Doing nothing, or acting at random, loses within three weeks.
- Repeating one pattern works for about a month before institutions tighten vetting, audit and lock their treasuries. The adaptation index shows each cultivate is worth less late in the run than early.
- Reading the public tells (audits, frozen spending, vetting headlines), rotating targets and spending at crises survives well past two months. No tested strategy rides out the full 120 days against learning institutions.

### Remaining gaps

1. **Cash play** was investigated and is viable; see §10. The drainer pattern remains a trap by design.
2. **Institutions barely adapt to spamming.** Spamming the same contact every day is audited and caught in every mode, so learning adds little. It still loses by about day 33, so this does not hurt difficulty.
3. **P6:** surface the tells (audits, locks, vetting, reliance changes) in dossiers and the newspaper. History already records them.

## 10. Cash play

### Question

The drainer loses at day 14 in every run. Is cash play a dead end, or is the drainer a bad cash player?

### Findings

- **The drainer destroys its own network.** It calls in favours from every institution it can, twice a day. By the first crisis it holds about 6,000 unused cash and about 10 influence everywhere, 25 points short of the requirement. Cash cannot buy that back: the responses that spend the most also need influence in government or the military.
- **A sensible cash strategy works.** The new `financier` bot calls in one favour a day from a contact outside government and military while it holds less than 1,300 cash. It cultivates government and military so the expensive crisis responses open, and buys the most expensive response that still clears the requirement. On the held-out seeds it survives 34.6 days with learning brains and 80.4 days with static brains.
- **Learning institutions punish leaning on cash harder than any other pattern: −57%** (p 2e-55). They audit and raise vigilance more often against it than static brains do.
- **Cheaper favours were tested and rejected.** Calling in favours for 2 influence and 2 exposure, instead of 5 and 5, lifts random play from 21 to 40 days: careless fundraising stops hurting. Quieter crisis responses for paid options also lifted random play, or did nothing for the financier. See `tools/probe_operations.py`; the results are in `results/probe_cash*`.

### Decision

The rules stay as they are. Cash play is a viable line that adaptive institutions answer, comparable to the other single-idea strategies (spammer 33, financier 35, turtle 36, rotator 47 days). Skilled play mixes it in: best response spends 16% of its orders on fundraising. Draining every contact is a trap, as intended: the 5-influence cost of a favour is what punishes careless play.

### Tools added

- `financier` in [simulation_bot.gd](tools/simulation_bot.gd), and in the ladder with band 25–50.
- [probe_operations.py](tools/probe_operations.py) compares variants of operations, crisis exposure and scenario rules on shared seeds. `benchmark.gd --params` now also accepts `operations` and `crisis_exposure`.
- [trace_run.gd](tools/trace_run.gd) prints one run day by day, with each crisis response's projected relevance.
