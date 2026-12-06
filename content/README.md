# DeepState content and balance

For a playable example from first edit through playtest, follow [Make a playable case](AUTHORING.md).

The simulation uses the same turn order, effect rules and survival calculation in every scenario. The game scene builds its institution list, operation buttons and crisis choices from the loaded scenario. Bots receive the same legal commands as a human player. See the [architecture and implementation record](../GAME_ARCHITECTURE.md) for the turn order, development history, save format and verification.

## Add a scenario

1. Copy [novara.json](scenarios/novara.json) to a new file under `content/scenarios/`. Set its `id` to the filename without `.json`. Use a simple identifier such as `port_republic`.
2. Write the scenario title, intro, institutions and dependency weights. Institution IDs are local to the scenario. Each institution has a title and starting capacity, strength, stress and influence. If set, `type` is 0 for military, 1 for civilian, 2 for policy or 3 for intelligence.
3. Add incident headlines and effects. The game rotates through the incident array at the configured `incident_interval` in days. An empty list disables scheduled incidents.
4. Write crises, their responses and their outcomes. A response can point to an `outcome` ID. The eligible crisis with the highest `minimum_tension` wins, with the first listed winning ties. If none qualifies, the game uses `fallback_crisis`. Each crisis gets a free fallback response. A scenario can override the shared withdrawal response.
5. Choose **Start scenario** on the scenario card in the main menu. Invalid files are reported in Godot's output by filename. When exporting a Godot build, include `content/*.json, content/scenarios/*.json, content/maps/*.json` in the non-resource export filter.

Keep scenario and institution IDs stable for saved runs. A save contains the scenario ID and current simulation state. It uses the current JSON definitions when continued. The legacy region and institution resources under `assets/regions/` and `assets/institutions/` belong to the earlier event-tree implementation.

## Write effects and tune difficulty

Use `global` for cash, bandwidth, exposure and tension. Use `target` for the selected institution or crisis epicenter, `all` for every institution, and `institutions` for named institutions. Institutional effects can change capacity, strength, stress and influence. Positive numbers add and negative numbers subtract.

```json
{
  "title": "Negotiate a temporary accord",
  "description": "Spend reserves to give the city a day to regroup.",
  "cost": {"cash": 120, "bandwidth": 20},
  "minimum_stats": {"council": {"influence": 25}},
  "effects": {
    "global": {"tension": -12, "exposure": 5},
    "target": {"stress": -8},
    "institutions": {"council": {"influence": 3}}
  }
}
```

Use `minimum_stats` on crises and their responses, keyed by institution ID. Operations use `minimum_target_stats` on whichever institution the player selects. Operations can also set `once_per_day` to limit use across the whole scenario.

Set `scope` to `network` to put an operation in the **Network** menu. One network order can be queued alongside institutional orders. Network orders use the same cash and bandwidth and resolve with other orders. For a network order that affects a specific institution, use its ID under `effects.institutions`.

Edit [rules.json](rules.json) to adjust the shared costs, operation definitions and tuning values. In a scenario you can override individual `tuning` values or add and replace operation definitions under `operations`. Replacing an operation uses the whole definition. You can combine existing effects and conditions in JSON. A new kind of effect changes the shared rules in [simulation_run.gd](../src/simulation/simulation_run.gd).

## Write a case with institutional reactions

[The Oversight Inquiry](scenarios/oversight_inquiry.json) is a short example with three institutions, an intake deadline and a hearing that closes the run. Omit `hearing` for the regular tension-driven survival loop.

- Declare fact IDs under `facts` with reader-facing labels. An `effects.facts` array records those facts on the day the effects resolve. Use `requires_facts` with `true` for facts that must be present and `false` for facts that must be absent.
- Add `reactions` with a unique ID and a headline. Each can fire once after the day's orders and stress updates. Use `from_day`, `days_since_facts`, and `minimum_stats` to govern when an institution responds. The game checks reactions in file order.
- Use `effects.dependencies` for signed changes to a source's link to another institution. For example, `{"committee": {"ledger": 0.12}}` raises the committee's dependency on the Ledger by 12 percentage points. Changes apply to the live graph.
- Give a case an optional `hearing` with a day, institution, crisis ID, and briefing. The hearing replaces automatic tension crises for that run. Operations can name a fixed `target` and a `last_day` on which the player can schedule them. Set `include_shared_operations` to `false` for a case that uses its own moves.

Run the case regression checks with `godot --headless --path . --script tools/verify_inquiry.gd`.

## Give institutions a response policy

Declare a signal under `public_signals` with a `public_fact` and a confidence between 0 and 1. Use a fact that can legitimately be known by every institution. A private player order can change the situation but does not create a signal unless its effects make a public fact true.

Under `institution_policies`, give an institution a private starting budget and author responses keyed by ID. Each response names a `signal`, a `cost`, an optional `after_days` delay, public headline, effects, and scoring weights. The scoring inputs are `base` (always 1), `confidence`, `pressure` (the institution's own stress divided by strength), `time_remaining` (days until the public hearing, or 0 outside a case), and `cost_fraction` (share of remaining budget). An institution picks its highest positive affordable response, spends its budget, and handles that signal once. The simulation collects the institutions' choices before applying any of their effects.

The existing planning bots use an estimated institutional budget in their forecasts. The benchmark records the result of executing those choices against the actual hidden budgets.

## Give institutions adaptive brains

Set `"adaptive": {"enabled": true}` in a scenario to give every institution a local, selfish brain ([institution_brain.gd](../src/simulation/institution_brain.gd)). Shared defaults live under `adaptive` in [rules.json](rules.json). A scenario may override `mode`, `incident_noise`, any value in `params`, and `personalities`.

- `mode`: `on` (brains learn during a run), `static` (the same reasoning, but no forecasting of interference and no calibration: the ablation baseline), or `off` (no brains, legacy rules).
- `incident_noise`: scheduled incidents vary in severity by up to this fraction, drawn from the run seed.
- `params`: brain parameters. `utility` weighs the institution's own stress, capacity, budget, suspected infiltration and stress imported from partners. `costs` prices each action from the institution's private budget. Other values set how fast evidence is believed, how strong audits and vigilance are, how readily partners agree to support each other, and how the planner explores.
- `personalities`: per-institution parameter overrides. `utility_scale` multiplies the shared utility weights, so tuning the shared weights keeps each institution's character.

Each day, after pressure updates, a brain reads only its own `local_observation()`: its stats, its links, its neighbours' public stress and capacity, the day's public incident, and the rules. From what it cannot explain, it infers interference. It never sees the player's resources, orders or influence. It then plans one action by projecting its own utility a week ahead: `hold`, `recover`, `harden`, `vigilance_up` or `vigilance_down`, `audit`, `lock_treasury`, `distance` (weaken a link it imports strain from), `rely` (strengthen support from a partner, who must consent), or `warn` (message neighbours). All institutions commit before any action settles.

Brains change the operations that target them. Vigilance turns away part of a `cultivate`'s influence. A locked treasury pays out less from `fundraise`, which otherwise drains the institution's budget. An audit removes influence, twice as much when it catches a contact being cultivated that day. Deeply captured institutions sometimes decline to act against the network. Visible actions are recorded in `public_log` and reported in History. A player's planning model reconstructs institutions only from that log.

Run `godot --headless --path . --script tools/verify_locality.gd` after changing brains. It checks that observations and decisions ignore hidden state, that actions write only to the acting institution and its own links, that strengthened links had consent, and that planning models leak nothing.

A learning brain also adapts faster when the network is exposed and when it is itself under stress: `speed = 1 + speed_exposure × exposure / 100 + speed_stress × min(pressure, 1.5)` scales its threat memory, vigilance steps, calibration and resistance. Exposure is public, so it is part of every observation.

## Add people, plays, a calendar and favours

Set `"covert": {"enabled": true}` in a scenario to add the person-level layer. The rules, formulas and every bound are in [COVERT_LAYER.md](../COVERT_LAYER.md). Shared defaults live in [covert.json](covert.json), and a scenario's `covert` block may override any part of it:

- `params`: roster shape, decay and drip rates, chance bounds, favour pacing.
- `names`, `roles` (title by institution type and rank) and `secret_kinds`: the generated people and what can be found on them.
- `verbs`: person actions (`bribe`, `persuade`, `coerce`, `flatter`, `dig`, `handle`, `exfiltrate`, `burn`, `leak`, `sell`, `pay`) with costs, trait weights and traces.
- `plays`: operations that take several days, with stages, daily risk, upkeep, requirements and success effects.
- `calendar`: events in a repeating cycle, by institution kind, with verb bonuses, play risk, daily stress or no audits.
- `favours`: what people ask for, deadlines and rewards. Accepting a favour costs exposure.

Person-level play leaves **traces** inside the target institution, by method (money, ideology, coercion, ego). A brain sees only its own traces. They count as contact evidence, and a learning brain builds resistance to each method used on it, so the player has to vary their approach.

Crises can unfold over several stages: a choice with `"next": "<crisis id>"` moves to that stage (which must be marked `"follow_up": true`), and relevance is judged only at the end. A stage that leads on needs a free, unconditional choice. Any choice may require assets: `"requires_assets": {"military_novara": 2}`.

Run `godot --headless --path . --script tools/verify_bounds.gd` after changing these rules. It plays random and skilled bots with every kind of order and checks every bound each day.

## Write a plot

A scenario can tell a story with a `plot` block. [novara.json](scenarios/novara.json) has a complete one, and [NOVARA_WALKTHROUGH.md](../NOVARA_WALKTHROUGH.md) plays it. The engine is [plot.gd](../src/simulation/plot.gd).

- `title`, `summary`, `deadline` (the last day; after it the run is lost), `defeat` text and `victory` (`title`, `description`).
- `characters`: named people placed into the generated rosters at a given `institution` and `rank`, with a `bio`, `traits` (0–1) and `secrets` (kinds from `secret_kinds`). If one leaves post, a generated replacement takes the place.
- `chapters`, in order. Each has an `id`, `title`, `briefing` and `objectives`, plus optional `deadline` with `late` effects and `late_text`, `reward` effects with `complete_text`, a news `article`, and a `focus` institution for target effects. A chapter closes on the first evening on which every objective is met, then the next one opens.
- Objective `type`s:
  - `assets` (`count`, optional `min_rank`), `asset_in` (`institution`, `min_rank`), `character_asset` (`character`);
  - `secrets` (`count`), `secret_on` (`character`), `play` (`play`, `count` of successes);
  - `influence` (`institution`, `min`), `relevance` (`institution`, `min` or `margin` over the crisis requirement), `exposure_below` (`max`), `cash` (`min`);
  - `crises` (`count`), `favours` (`count`), and `any` (`of`: a list of objectives).

  Each needs a `label`. A met objective stays met unless it has `"hold": true`.
- `finale`: `crisis` (a crisis marked `follow_up`, so it is never drawn at random), `institution`, the vote `day`, `retry_days`, and a `warning` posted `notice` days before. The finale opens on its day whether or not the chapters are done. A choice with `"wins": true` that survives the relevance check wins the run. Any other ending schedules another attempt.
- Any crisis choice can require finished chapters: `"requires_chapters": ["ledger"]`.
- A chapter can carry a `hint`: plain directions to the buttons that do the job. It shows on the map's tracker and in a highlighted box in the Operation tab. The [tutorial](scenarios/tutorial.json) uses one per chapter.
- At the vote, a failed relevance check ends the run like any crisis; only a vote you survive without winning is called again. The warning posted before the vote states the finale institution's relevance and what it needs.

### Events and decisions

`plot.events` make the characters react. Each evening, after the chapters advance, every event whose conditions hold fires once (or again after `cooldown` days):

```json
{"id": "rusu_price", "title": "The Colonel's price", "focus": "military_novara", "dilemma": "dilemma_rusu_price",
 "when": {"day_min": 16, "status": {"rusu": "asset"}, "chance": 0.4},
 "body": "Colonel Rusu has worked out what he is worth to you. He wants it in writing."}
```

- `when` conditions, all of which must hold: `day_min`, `day_max`, `chapter` (the current one), `chapters_done`, `status` (character → `asset`, `neutral`, `gone`, `not_asset` or `present`), `rank_min` (character → rank), `secret_known` (characters), `exposure_min`, `exposure_max`, `tension_min`, `assets_min`, `flags`, `not_flags`, `after` (event → days since it fired), `plays_won` (play → count), `has_asset` and `lacks_asset` (institution → rank), `running_play`, `calendar` (a calendar event in progress) and `chance`.
- What it does: a `body` posted to the operation file, an optional `article` in the press, `effects` (applied at `focus`), `people` changes, and `set_flags`.
- `people` maps a character id, or a selector (`@hottest_asset`, `@lowest_asset`, `@random_asset`, `@newest_asset`), to changes: `heat`, `hold`, `loyalty`, `recruit` (with `leverage`), `reveal_secrets`, `secret_days_left` (a known secret expires) and `remove`.
- `dilemma` names a crisis marked `"dilemma": true` and `"follow_up": true`. It opens as a story decision at the event's `focus`: no relevance check, no fallback, and tension is not reset. Its choices have `cost`, `effects`, `people`, `set_flags` and an `aftermath` line, and at least one choice must be free. The board lists each choice's consequences.

The loader checks every event, condition, character and selector. `plot_bench.gd` reports how many runs each event fired in, so an event that never fires stands out.

Check a plot with `godot --headless --path . --script tools/plot_bench.gd -- --bot=walkthrough --runs=40`. It reports the win rate, where losing runs stopped, and the mean day each chapter closed.

## Player interface

The main menu lists valid scenarios and opens the operations board in
`src/ui/operations_board.gd`. The field map in `src/ui/institution_map.gd` draws institution pins and the player's own suspected connections. Field notes are stored per scenario under user://, independently of simulation saves. Shared presentation styles live in
`src/ui/operations_theme.gd`. The board displays run state and sends commands
to `SimulationRun`, which also serves bots and can run without a scene tree. The menu puts the tutorial first, marked *Start here*, and its **How to play** button opens a one-page primer (`HOW_TO_PLAY` in `src/ui/main_menu.gd`). With the covert layer on, an institution's dossier has a **Personnel** button (a roster of photographs and each person's file) and the header has a **Field desk** (the operation file when there is a plot, agenda and favours, plays, field reports); see [COVERT_LAYER.md §8.1](../COVERT_LAYER.md).

## Run bot benchmarks

From the project directory with Godot 4.5.1:

```powershell
godot --headless --path . --script tools/benchmark.gd -- --scenario=novara --bot=all --runs=5 --days=60 --seed=42
```

Use the path to the Godot console executable if `godot` is outside PATH. Each run emits JSON with survival days, crisis margins, legal response counts, operation usage, average exposure and blocks due to cash, bandwidth or requirements. A summary follows each bot's runs. Budget blocks count unavailable choices at the start of each planning day, and a run can finish at the day limit without a loss.

- **Idle** advances days and uses the free crisis response.
- **Random** samples legal operations and responses with a seeded generator.
- **Spammer**, **Turtle**, **Drainer** and **Rotator** are fixed patterns: cultivate the hub daily, mostly lie low, milk every institution for cash, or cultivate each institution in turn.
- **Financier** plays for cash sensibly: it banks a war chest from one favour a day, builds the footholds that expensive crisis responses require, and buys the strongest response that still clears the requirement.

To try a rule change before editing a scenario, list variants in a JSON file and run `python tools/probe_operations.py --variants FILE`. Each variant may replace `operations`, set `crisis_exposure` per crisis response, or change `scenario_tuning`. `tools/trace_run.gd` prints a single run day by day.
- **Greedy** tests one-day outcomes and adds orders that improve its score.
- **Planner** keeps several candidate order combinations and looks two days ahead.
- **Reader** models institutions from the public record. It avoids vigilant and recently audited institutions, relieves the likely epicenter, and paces exposure.
- **Monte Carlo** compares a few candidate plans by rolling each out over sampled versions of the hidden brains.
- **Best response** is the reader with weights trained against frozen institutions by `tools/train_best_response.py`. It is the exploitability probe.

Benchmark options: `--adaptive=on|static|off`, `--params=PATH` (brain parameter overrides as JSON), `--weights=PATH` (reader weights), `--bot=name1,name2` and `--quiet=1`. The run seed now drives incident noise and brain decisions, so every bot varies with the seed.

For many seeds in parallel, with confidence intervals, Mann-Whitney tests between ladder neighbours, learning-versus-static ablation and an adaptation index:

```powershell
python tools/run_ladder.py --seeds 200 --modes on,static --out results/ladder
```

`python tools/tune_brains.py` tunes brain parameters, and the scenario's `daily_tension`, `relevance_step` and `turnover_step`, against target bands of days survived per bot (§5 and §9 of [the plan](../ADAPTIVE_INSTITUTIONS_PLAN.md)). Best response trains with the league. Planner, Monte Carlo and reader are held out. To apply the result, copy `scenario_tuning` from `results/tune/chosen_params.json` into the scenario's `tuning` block, and the remaining keys into `adaptive.params`. `tools/inspect_brains.gd` prints each brain's beliefs and planned action values during a run.

Add policies in [simulation_bot.gd](../tools/simulation_bot.gd). Use `legal_orders()`, `legal_responses()` and `player_planning_fork()` to evaluate moves from a player planning model, then submit them with `queue_order()`, `advance_day()` and `resolve_crisis()`.

## Drawing city maps

Open the GeoJSON FeatureCollection in `content/maps/novara.json` in [geojson.io](https://geojson.io/). Use the polygon, line and point tools to move buildings, trace a shoreline, or draw a new street. Edit each feature's properties, then export GeoJSON and save it as `content/maps/<scenario_id>.json`. Scenarios without a dedicated sheet use Novara. The browser editor is only needed for authoring.

Use a rectangular `paper` polygon for the sheet extent. Draw filled polygons with a `layer` of `park`, `field`, `water`, `building`, `landmark`, `airstrip` or `pier`. Lines take `road`, `street`, `contour`, `furrow` or `tide`. A point with `layer: label` and a `name` prints a district name. Set `institution` on a landmark polygon to the institution ID in the scenario. Its footprint supplies the marker position. Put background features first. Use single-ring polygons and simple lines in longitude/latitude coordinates, over a local city-sized area. The painter reads features in file order and applies the same ink palette at every zoom.

## Newspaper and institutional mail

An optional `opening_article` has a `title` and `body`. Add an `article` with the same fields to an operation, incident, policy response or reaction to publish it when the simulation resolves that event. Incidents without article copy use their existing headline. Policy messages and reaction headlines go into the private inbox. Set a reaction's `sender` to an institution ID to enable Locate. The save retains the latest 100 dispatches across both channels.
