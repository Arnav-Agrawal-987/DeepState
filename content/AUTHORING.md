# Make a playable case

This walkthrough adds a public-records story to a copy of **The Oversight Inquiry**. It uses the existing hearing, institutions, currencies and endings so you can play the new branch immediately.

## 1. Create a scenario and its sheet

Copy `content/scenarios/oversight_inquiry.json` to `content/scenarios/records_request.json`. Change the top-level `id` to `records_request`, give it a new `title`, and rewrite the `intro` and `hearing.briefing` to tell the player about the missing register. Copy `content/maps/novara.json` to `content/maps/records_request.json`. The main menu discovers valid scenario files by filename.

## 2. Give the player a choice that leaves evidence

Add this member inside the scenario's `facts` object.

```json
"register_requested": "The clerk has received a request for the visitor register."
```

Add this member inside `operations`. The button appears at the Oversight Committee. Queuing it spends bandwidth. Advancing the day resolves it and dates the fact.

```json
"request_register": {
  "target": "committee",
  "title": "Request the visitor register",
  "description": "Ask the clerk for the public entries before intake closes.",
  "last_day": 3,
  "requires_facts": {"register_requested": false},
  "cost": {"bandwidth": 10},
  "effects": {"facts": ["register_requested"]}
}
```

Append this object to `reactions`. A request made on day 1 resolves on day 2. The one-day delay makes the reply arrive on day 3. The sender identifies the dossier. The article contains only the part a reader of the newspaper could know.

```json
{
  "id": "clerk_releases_register",
  "sender": "committee",
  "days_since_facts": {"register_requested": 1},
  "headline": "The clerk has left a copy of the public register at the west entrance.",
  "article": {
    "title": "Committee opens visitor register",
    "body": "Visitors can consult the public register at the west entrance before the oversight vote."
  }
}
```

For a private reply, omit `article`. To make this branch change the ending, declare a second fact, set it in the reaction's `effects.facts`, and add it to `requires_facts` on a hearing response. Preserve a free, unconditional fallback so every path can finish. The existing case demonstrates public inquiry, closed audit and sealed testimony paths.

## 3. Draw a place the player can visit

Open the copied map in [geojson.io](https://geojson.io/). Select the committee landmark, move its vertices, and edit its feature properties. Keep the geometry inside the rectangular paper feature. A site file reads properties like these directly.

```json
{
  "layer": "landmark",
  "institution": "committee",
  "address": "West entrance, Republic Square",
  "description": "Public records can be collected at the counter beside the hearing room.",
  "plate": "parliament"
}
```

The institution ID must match the scenario. A label point with `layer: street_label` and a `name` appears at close zoom. A `label` point names a district at city scale. Save the exported FeatureCollection back to the scenario's map JSON. Feature order is paint order. Put paper, parks and water first, then streets, buildings and landmarks. The [content reference](README.md#drawing-city-maps) lists the supported layers.

The institution plate keys are `parliament`, `airfield`, `bureau` and `press`. Put new graphics under `assets/noir/`, register the key in `src/ui/site_file.gd`, and document its source and license in [the artwork credits](../assets/noir/CREDITS.md). A missing plate leaves a text-only site file.

## 4. Play the branch

Launch the project, select the new scenario, click the committee, queue the request, and advance twice. Open institutional mail and locate its sender. Open **Press** and compare the new report with the opening edition. Use **File clipping**, choose the committee and optionally a second institution, add your theory and save. On the map, click the dashed line to reopen that entry.

If the case does not appear, check the Godot output for a mismatched filename, unknown ID or invalid condition. To exercise it without the UI, run from the project directory:

```powershell
godot --headless --path . --script tools/benchmark.gd -- --scenario=records_request --bot=idle --runs=1 --days=8 --seed=42
```

Idle tests the no-intervention ending. Play the request path separately to verify its timing. For exported builds include `content/*.json, content/scenarios/*.json, content/maps/*.json` in the non-resource export filter.

## Where player theories go

The notebook writes `user://field_notes_<scenario_id>.json` when the player chooses **Save entry**. In Godot use **Project → Open User Data Folder** to inspect it. Entries are keyed by source and target institution. Using the same ID twice stores a single-site observation. Each saved clipping carries its original day, channel, source, title and body.

```json
{
  "scenario": "records_request",
  "entries": {
    "committee": {
      "ledger": {
        "theory": "The paper may have timed its coverage around the clerk's release.",
        "clippings": [
          {
            "day": 3,
            "kind": "press",
            "source": "committee",
            "title": "Committee opens visitor register",
            "body": "Visitors can consult the public register at the west entrance before the oversight vote."
          }
        ]
      }
    }
  }
}
```

These are the player's records across plays of that scenario. Keep authored story conditions in the scenario file. Older CFG notebooks are read when a JSON notebook does not yet exist. The next entry save writes JSON and preserves the old CFG.

## Fieldwork and newspaper clues

Edit `content/fieldwork.json` to assign a puzzle to a queued action or a zero-based play stage. The `game` selects the rules and sheet: `cipher`, `approach`, `envelope`, `ledger`, `mole`, `queens`, `ladder` (kept for 0.1.1 saves) or `word`. Sheets are generated from the live run, so their content is true: an intercept names the secret a dig will find, talking points and envelopes read the person's traits, a mole hunt describes the player's hottest asset.

A finished sheet carries a verdict. `certain` makes a recruitment or dig succeed and makes a play stage undiscoverable. `refused` makes a recruitment fail. `botched` applies the spec's failure costs: `fail_heat` (on the person), `fail_exposure`, `fail_risk` (multiplies the stage's risk) and, for a mole hunt, `fail_hold` on the wrongly accused asset. Success keys: `cash` (extra settlement cash), `exposure` and `heat_relief` (mole hunt). An approach's `certain_at` and `refuse_below` set the pull thresholds; a solved approach between them adds `chance`. Legacy keys `chance` and `risk_factor` still grade 0.1.1 sheets. Players can handle `Fieldwork.DAILY_ATTENTION` (2) new sheets a day; newspaper words are free. Players can advance with the standard outcome by leaving the sheet unfinished.

`secret_words` gives the intercept word for each secret kind; `approach_lines` gives the talking points for each motive (ideology, ambition, greed, fear, and loyalty, which counts against the pitch).

Add uppercase English intercepts to `messages` and five-letter code words to `signal_groups`. Signals begin FROM DESK and alternate shifts by word. Add reachable word pairs to `ladders`, and square boards to `districts`. Each district uses a capital letter. Give a board exactly one placement with one stamp per row, column and district and no touching stamps. District sheets are generated (6×6, kept only with exactly one solution); the authored `districts` are a fallback. Run `godot --headless --script tools/verify_fieldwork.gd` to check the rules and the fallback boards, and `tools/skill_bench.gd -- --desk=expert|novice|none` to measure what solving sheets is worth. The shortest dictionary route sets par. Each of the next two moves reduces credit by one third. Include a valid route in the ladder test when adding a pair.

To attach a clue to a specific edition, give its article a `"tip": "my_tip"` field and define `my_tip` in the catalog's `tips` with a five-letter uppercase `answer`, a printed `prompt`, and a `lead` that can be clipped into the notebook. The same tip ID shares progress across reprints. Both word games accept four- and five-letter entries from the bundled 12Dicts vocabulary. Its pinned source and license are in `content/puzzle_words.json`.

Each rules script in `src/fieldwork/` implements `begin(rng, catalog, tip, context)` and `move`; `context` carries `run`, `person`, `target` and `action`. Register additional rules in `fieldwork.gd` and add their controls in `src/ui/fieldwork_sheet.gd`. Headless callers queue the ordinary action, obtain its sheet through `Fieldwork.for_order`, `for_covert`, or `for_tip`, then submit moves through `Fieldwork.move`. Skipping those calls delegates the action. Save files retain the generated board and entered moves.
