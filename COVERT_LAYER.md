# Covert layer: people, leverage, secrets, plays, calendar, crisis trees and favours

This layer adds a second scale of play under the institution-level operations. The player works
on named **people** inside institutions, using four kinds of **leverage**, trades in **secrets**,
runs **plays** that take several days, times them against a public **calendar**, handles
**crises that unfold over several steps**, and accepts or refuses **favours** that people ask for.

Institutions remain local and selfish. Each sees only what happens inside its own walls (the
traces left on its own staff), what is public (exposure, the calendar) and its own stress. It
adapts faster when the network is exposed and when it is itself under stress.

All rules are data in `content/covert.json`. A scenario enables the layer with
`"covert": {"enabled": true}` and may override any value. Every number below is the shipped
default. Every state variable has a stated range, and the engine clamps to it on every write.

## 1. People

Each institution has a roster of five people, generated from the run seed:

| Rank | Title (by institution type) | Count | Loyalty |
| --- | --- | --- | --- |
| 3 | Chief (minister, chief of staff, director, editor-in-chief) | 1 | 0.55–0.90 |
| 2 | Officer (deputy, colonel, section head, senior editor) | 2 | 0.30–0.70 |
| 1 | Clerk (aide, adjutant, analyst, reporter) | 2 | 0.10–0.55 |

Traits are drawn uniformly in [0, 1]: **greed**, **ideology**, **fear**, **ambition**.
Names come from the scenario's name pools.

Per-person state:

| Field | Range | Meaning |
| --- | --- | --- |
| `status` | neutral, asset, gone | Whether the person is unowned, working for the player, or removed |
| `hold` | 0–100 | How securely an asset is held. It decays daily. Below 15 the asset lapses back to neutral. |
| `heat` | 0–100 | Suspicion attached to this person. Audits catch assets in proportion to it. |
| `leverage` | money, ideology, coercion, ego | How the asset was recruited |
| `secrets` | 1–2 initial secrets | Each generated official draws from the common pool. Story dossiers can supply their own leads. Successful digs can uncover each remaining common kind once. |

A person who is removed (leaked, caught or exfiltrated) is replaced after 3 days by a new person of
the same rank, drawn with the same rules.

### Asset upkeep, each day

```
hold  ← clamp(hold − decay[leverage], 0, 100)    decay: money 1.2, ideology 0.4, coercion 1.0, ego 0.9
heat  ← clamp(heat − 1.5, 0, 100)
drip  = 0.30 × rank × hold / 100                  influence per day, per asset
```

The drip into one institution is capped at 1.5 influence per day, and influence stays clamped to
[0, 100]. If hold falls below 15, the asset lapses to neutral and its heat rises by 10.

A rank-2 asset with hold 60 drips 0.36 influence per day, about 11 per month. A cultivate yields +9
influence for 95 cash and 20 bandwidth, so one asset is worth about one cultivate a month. Its real
value is access: it unlocks plays, crisis options, favours and the inside view (§2.4).

## 2. Leverage: the person verbs

At most **2 person orders per day** (`agent_slots`), each on a different person. Each costs cash and
bandwidth. An order resolves the next morning, before institutions decide.

Success chance, clamped to [0.03, 0.90]:

```
p = base + trait_weight × trait − loyalty_weight × loyalty − 0.5 × resist[method] + calendar bonus
```

| Verb | Cost (cash / bw) | base | Trait (weight) | Loyalty weight | Success | Failure | Trace |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `bribe` (money) | (60 + 50 × rank) / 10 | 0.25 | greed (0.55) | 0.35 | asset, hold 55 | heat +15, exposure +2 | money 1.0 (fail 1.5) |
| `persuade` (ideology) | 20 / 15 | 0.10 | ideology (0.55) | 0.30 | asset, hold 80 | heat +5 | ideology 0.4 (0.6) |
| `coerce` (coercion) | 0 / 15, needs a known secret on the person | 0.30 + 0.08 × severity | fear (0.50) | 0.25 | asset, hold 70 | heat +25, exposure +4, secret burned | coercion 1.2 (1.8) |
| `flatter` (ego) | 50 / 10 | 0.15 | ambition (0.55) | 0.30 | asset, hold 45 | heat +8 | ego 0.6 (0.9) |
| `intimidate` (coercion) | 0 / 12, no secret required | 0.12 | fear (0.45) | 0.35 | asset, hold 30 | heat +20, exposure +5 | coercion 1.4 (2.1) |
| `dig` | 40 / 10 | 0.40, +0.20 with an asset in the same institution | – | – | reveals one hidden secret | nothing found | coercion 0.3 |
| `handle` (asset only) | 30 / 5 | always | – | – | hold +20, heat −5 | – | none |
| `exfiltrate` (asset only) | 150 / 10 | always | – | – | person removed; no penalty | – | none |
| `burn` (asset only) | 0 / 5 | always | – | – | person removed, exposure −8, institution stress +3 | – | none |

A successful recruit raises the person's heat by 5 and gives +2 × rank influence at their institution
at once.

Killing an asset costs $90 and 12 bandwidth, removes the source, and publishes a death notice. Exposure falls by 14 and tension rises by 6. At their institution influence falls by 8 and stress rises by 8. The order can be cancelled before advancing the day.

### 2.1 Secrets

| Field | Range |
| --- | --- |
| `kind` | A key from `covert.secret_kinds`. `common_secrets` lists the kinds available to every official. |
| `severity` | 1–3 |
| `known` | Whether the player has found it |
| `expires` | 25 days after discovery. A stale secret has no use. |

Uses of a known secret, as person orders on the secret's subject:

| Verb | Cost | Effect |
| --- | --- | --- |
| `leak` | 20 / 10 | The subject is removed. Their institution takes stress +6 × severity. Exposure +3. If media influence is at least 30, the stress is ×1.5. If the subject was an asset, the institution also gets coercion trace 1.0. |
| `sell` | 0 / 5 | Cash +110 × severity, exposure +3. The secret is consumed. |
| `coerce` | see the table above | |

### 2.2 Traces: how institutions notice

Every person verb leaves a **trace** of its method inside the target's institution, as in the table
above. Traces are the only thing an institution learns about person-level play. It never sees who
made them. Traces feed the brain in two ways:

1. **As contact evidence:** `evidence.contact += 0.5 × Σ traces today`. Person-level play raises
   suspicion like a cultivate does, and so draws audits.
2. **As a method profile:** `methods[m] ← methods[m] + r × (min(trace[m], 2) − methods[m])`, with
   `r = clamp(0.30 × speed, 0, 0.9)`.

### 2.3 Adaptation: method resistance and speed

Each institution keeps a **resistance** per method, in [0, 0.8]:

```
resist[m] ← clamp(resist[m] + rate × (min(methods[m], 0.8) − resist[m]), 0, 0.8)
rate      = 0.12 × speed
speed     = 1 + 1.0 × exposure / 100 + 0.6 × min(pressure, 1.5)        clamped to [1, 4]
```

Here `exposure` is the public exposure level and `pressure` is the institution's own stress over its
strength. Both are local or public. With the shipped weights (`speed_exposure` 1.0, `speed_stress`
0.6 in `adaptive.params`), speed runs from 1 (quiet, calm) to 2.9 (fully exposed, at its stress
ceiling). A stricter scenario can raise the weights; the clamp keeps speed at most 4. **Institutions change faster when the network is exposed and when they are under
stress.** Speed also scales, with bounds:

| Parameter | Effective value | Bound |
| --- | --- | --- |
| Threat memory | `threat_memory × speed` | ≤ 0.9 |
| Vigilance step | `vigilance_step × (0.5 + 0.5 × speed)` | ≤ 0.5 |
| Calibration rate | `calibration_rate × speed` | ≤ 0.9 |
| Resistance rate | `0.12 × speed` | ≤ 0.9 (0.35 with shipped weights) |

Resistance cuts that method's success chance by 0.5 × resist, so at most 0.40. The best answer to an
adapting institution is to switch method, which is the design goal: no single leverage dominates.

**Audits catch assets.** When an institution audits, each asset inside it is caught with chance

```
p_catch = 0.6 × heat / 100 × (0.5 + 0.5 × vigilance)        in [0, 0.6]
```

A caught asset is removed. Its institution loses 3 × rank influence and exposure rises by 5.

**Stress reshuffles.** An institution above pressure 0.8 replaces one random person a day with
chance `0.05 × (pressure − 0.8) / 0.7`, at most 0.05. Stressed institutions churn staff, which can
cost the player assets.

### 2.4 Inside view

An asset of rank 2 or more shows the player that institution's true vigilance, method resistance
and suspicion (rounded). Without one, the player has only the public estimate.

### 2.5 Handling a file personally (fieldwork)

A queued verb, order or play stage may have a sheet (`content/fieldwork.json`, `src/fieldwork/`).
The director handles at most two new sheets a day (`Fieldwork.DAILY_ATTENTION`). Sheets are built
from the run, and their verdict is honoured by the engine:

- `_chance` returns `Fieldwork.forced_chance(order)`: 1.0 for `certain`, 0.0 for `refused`.
- `_resolve_verb` calls `Fieldwork.settle_verb` (botched heat and exposure, the envelope's cash)
  and, for a dig, reveals the secret the intercept named (`Fieldwork.dig_lead`).
- `play_risk` multiplies by `Fieldwork.stage_factor(play)`: 0 when certain, `fail_risk` when botched.
- `_advance_plays` calls `Fieldwork.play_intel` so a read wiretap intercept confirms its secret.
- Settlement calls `Fieldwork.settle_order` for institutional and network orders (ledger cash,
  mole hunt exposure and heat).

## 3. Plays: operations that take several days

A play runs in **stages**. Each stage lasts some days and costs cash when it starts. A running play
holds bandwidth each day (`upkeep`). At most 2 plays run at once. Each day of a stage carries a risk
of discovery:

```
risk/day = stage_risk × (1 + vigilance + 0.5 × mean(resist)) × calendar risk modifier,  clamped to [0, 0.6]
```

On discovery the play aborts. Exposure rises by the play's `exposure_on_fail`, the asset running it
gets heat +30, and the institution gets the play's method trace. On success after the last stage,
the play's effects apply, clamped like every other effect.

| Play | Requires | Stages (days, cash, risk) | Upkeep (bw/day) | Success | Fail exposure |
| --- | --- | --- | --- | --- | --- |
| Install a loyalist | asset rank ≤ 2 in target | groundwork (2, 80, 0.04), lobbying (2, 120, 0.06), appointment (1, 0, 0.08) | 5 | asset rank +1; influence +6 | 8 |
| Plant a story | asset in media | sourcing (1, 40, 0.03), drafting (2, 60, 0.05) | 4 | exposure −12; target institution stress +14 | 6 |
| Skim contracts | asset rank ≥ 2 in government | arrange (2, 50, 0.05), divert (2, 0, 0.08), launder (1, 60, 0.06) | 6 | cash +900 | 12 |
| Wiretap | asset in intelligence | install (2, 100, 0.05), listen (3, 0, 0.04) | 5 | reveals every hidden secret in the target institution | 8 |
| Fund riots (`stir_unrest`) | none (network) | appropriation (2, 150, 0.04), night edition (1, 100, 0.07) | 6 | tension +35 (brings the crisis forward, at a time you choose) | 10 |

## 4. Calendar

A cycle of 30 days repeats, and each event is announced 3 days ahead. Events change success chances,
play risk and institutional behaviour. Every institution knows its own calendar, so it is a fair
input to the brain.

| Days in cycle | Event | Where | Effects |
| --- | --- | --- | --- |
| 6–9 | Budget season | Government | `bribe` +0.15; the institution cannot audit; stress +2/day |
| 13–15 | Military exercises | Armed forces | play risk ×1.5; vigilance +0.1 at the start |
| 19–21 | Press awards | Media | `leak` stress ×1.5; `flatter` +0.15 |
| 25–28 | Parliamentary session | Government, security bureau | `persuade` +0.15; stress +2/day |

## 5. Crises that unfold over several steps

A crisis choice may name a `next` crisis node. Taking it moves the crisis to that node, without the
relevance check and without resetting tension. The check runs only when a final choice (one without
`next`) resolves. Intermediate nodes must offer a free, unconditional choice, and the fallback
response appears only on final nodes. Choices may require assets: `"requires_assets":
{"military_novara": 2}` means an asset of rank 2 or more in the armed forces.

Novara's two crises gain an opening stage. The constitutional crisis opens with *Street protests*:
fund the organisers, use an asset to brief the cabinet, or stay out. The military crisis opens with
*Barracks rumours*: tip off the general staff through an asset, buy a colonel's silence, or wait.
Each leads to the existing final responses, made cheaper or stronger by the opening move.

## 6. Favours (missions)

People ask for favours. Every 3 days a new offer appears with chance 0.7, from a random person (an
asset with chance 0.6). At most 3 offers are open at once, and an unaccepted offer expires after 3
days.

**Accepting costs exposure at once:** `2 + rank` if the person is an asset, `4 + rank` if not.
Each favour has a deadline. When it is met, the reward applies. When the deadline passes, the penalty
applies: exposure +4, and if the person is an asset, hold −25 (it may lapse).

| Favour | Ask | Deadline | Reward |
| --- | --- | --- | --- |
| Pay a debt | pay 250 cash (a person order `pay`) | 4 | a neutral person becomes an asset with hold 50, or an asset's hold +30 |
| Leak a rival | leak any secret on someone in another institution | 7 | exposure −10 |
| Push my promotion | complete *Install a loyalist* for this person | 12 | influence +8 at their institution |
| Quiet period | keep exposure below 20 at the end of each of 5 days | 5 | cash +400 |
| Open a door | cultivate a named institution twice | 6 | influence +6 at the giver's institution |
| Cover for me | pay 150 cash (a person order `pay`) | 5 | the person's heat −30, exposure −6 |

## 7. Bounds, checked every day by `tools/verify_bounds.gd`

| Quantity | Range |
| --- | --- |
| cash | [0, max] |
| bandwidth | [0, 100] |
| exposure | [0, 100] |
| tension | [0, 250] |
| influence, capacity | [0, 100] |
| strength | [25, 150] |
| stress | [0, 1.5 × strength] |
| dependency weight | [0, 1] |
| vigilance | [0, 1] |
| brain budget | [0, budget_max] |
| suspected | [0, 100] |
| threat, methods | [0, 2] |
| resist | [0, 0.8] |
| hold, heat | [0, 100] |
| success and catch chances | [0.03, 0.90] |
| play risk | [0, 0.6] |
| speed | [1, 4] (at most 2.9 with shipped weights) |
| roster | at most 5 people per institution, at least 4 present |
| person orders | ≤ 2 a day |
| running plays | ≤ 2 |
| open favours | ≤ 3 offers, ≤ 3 accepted |

The fuzz check plays random legal moves, person orders, plays and favours over many seeds. Each day
it asserts every bound above, and asserts that no value is NaN or infinite.

## 8. Engine API (for the UI)

Everything is in [covert_layer.gd](src/simulation/covert_layer.gd) as static functions that take
the run. The UI does not need to know the rules: every action has a `*_problem` function that
returns a reason it is blocked, or an empty string.

| Purpose | Call |
| --- | --- |
| Is the layer on? | `CovertLayer.enabled(run)` |
| People in an institution (dossier: name, title, rank, traits, status, hold, heat, leverage, known secrets) | `CovertLayer.people_at(run, institution)` |
| Your assets | `CovertLayer.assets(run, institution = "")` |
| Person actions | `CovertLayer.verb_problem(run, person_id, verb)`, `verb_cost(...)`, `queue_verb(...)`, `cancel_verb(run, person_id)` |
| Chance shown to the player (true resistance only with an inside view) | `CovertLayer.estimated_chance(run, person_id, verb)` |
| Known, usable secrets | `CovertLayer.known_secrets(run)`; secret text is `scenario.covert.secret_kinds[kind]` |
| Inside view of an institution | `CovertLayer.inside_view(run, institution)` (empty without a rank-2 asset) |
| Plays | `CovertLayer.legal_plays(run)`, `play_problem(run, play, person, target)`, `start_play(...)`; running plays are in `run.state.covert.plays` (stage, day) and their risk is `play_risk(run, play)` |
| Favours | `CovertLayer.offers(run)`, `favours(run)`, `accept_exposure(run, offer)`, `offer_problem(run, id)`, `accept_offer(run, id)`, `decline_offer(run, id)` |
| Calendar | `CovertLayer.events_at(run, institution)`, `upcoming(run)`, `cycle_day(run)` |
| Crisis stages | `run.crisis_choices()` as before. A choice with `next` leads to another stage; `requires_assets` shows up in `run.crisis_problem(choice)` |

Person-level news is recorded in `run.state.dispatches` with kind `covert`, and in `run_history`.

### 8.1 Where it appears in the game

[covert_desk.gd](src/ui/covert_desk.gd) builds the views; [operations_board.gd](src/ui/operations_board.gd) only opens them.

- **Personnel** (button in an institution's dossier). It shows the inside view or why you have none, and calendar events in force there. Below that is a roster of photographs, one per person, with name, title, rank and standing. Click one to open their file: a large photograph, the story biography for plot characters, trait bars, hold, heat and leverage on assets, a usable secret and how long it lasts, favours you owe them, and their order for tomorrow with Cancel. It also has action buttons with the estimated chance and cost. A blocked action is greyed out with its reason in the tooltip, and reasons other than cost are written under the file.
- Photographs are drawn by [agent_portrait.gd](src/ui/agent_portrait.gd): sepia ID photos generated from the person's ID and name, dressed for their institution, stamped ASSET or crossed out when removed. They are original artwork drawn in code.
- **Field desk** (header button; its count is offers plus favours owed). In a scenario with a plot, its first tab is **Operation**: the story summary, the vote countdown, the chapter strip, the current chapter's briefing and objectives with progress, and the cast as clickable photographs. It also has three more tabs:
  - **Agenda**: favours asked of you, with Accept (showing the exposure it costs) and Decline. Favours you owe, with progress and a Pay shortcut. The calendar, soonest first.
  - **Plays**: running plays, with stage, day, today's discovery risk and upkeep. Every play, with its total cost and duration, its success effects, and either a runner and target picker or what it still needs.
  - **Field reports**: the latest `covert` dispatches, each linking to the personnel file.
- The handler briefing on the map shows the vote countdown and the current chapter's checklist. The daily bulletin gains **Operation file (n)** for story news and a **Field reports (n)** button. The advance button counts person orders, and the footer shows how many plays are running.
- In a crisis, a choice that leads to another stage shows its **best reachable relevance** across the following stages.

`godot --path . --script tools/ui_snapshots.gd -- --out=<folder> [--days=N] [--seed=N]` plays a few days with the operative bot. It saves a screenshot of each view at 1280×720, and of personnel and agenda after pressing an action. It needs a window, not `--headless`.

## 9. Balance with the layer on (held-out seeds; [results/final_ladder.md](results/final_ladder.md))

Novara runs with `speed_exposure` 1.0, `speed_stress` 0.6 and daily tension 6.2 (from 6.6). Those
were chosen from four variants so the ladder keeps its shape after the faster adaptation.

| Bot | n | Static brains (days) | Learning brains (days) | Change |
| --- | --- | --- | --- | --- |
| idle | 200 | 15.0 | 15.0 | 0% |
| random | 200 | 17.8 | 16.6 | −7% |
| financier | 200 | 75.6 | 24.1 | **−68%** |
| turtle | 200 | 57.5 | 34.9 | **−39%** |
| spammer | 200 | 40.3 | 38.8 | −4% |
| reader | 200 | 72.4 | 41.2 | **−43%** |
| rotator | 200 | 78.9 | 44.9 | **−43%** |
| greedy | 60 | 82.8 | 64.3 | −22% |
| planner | 30 | – | 69.4 | – |
| **operative** | 200 | 117.4 (86% reach the cap) | 73.7 (2% reach the cap) | **−37%** |
| Monte Carlo | 30 | – | 77.9 | – |
| best response | 200 | 103.0 | 86.0 | −17% |

- **Random play now loses easily:** 98% of runs are lost by day 30, which meets the ≥95% target for
  the first time. Careless favours and plays cost exposure.
- **The person layer is powerful, and adaptation is what holds it in check.** Against institutions
  that do not learn, the operative survives to the cap in 86% of runs. Against learning institutions,
  which build resistance to the methods used on them and audit hot assets, it survives 74 days and
  reaches the cap in 2% of runs.
- **Skill still pays:** the operative, a simple heuristic over the new systems, sits between
  greedy and best response. Best response does not use the person layer yet. A best response
  trained on the new verbs is the next exploitability probe.
- Every bound in §7 held over 430,528 checks (`tools/verify_bounds.gd`), and `verify_locality.gd`
  reports 0 failures.

