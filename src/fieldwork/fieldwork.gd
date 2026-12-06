class_name Fieldwork
extends RefCounted
## Optional preparation attached to an order, play stage or press dispatch.
## Each rules module implements begin(rng, catalog, tip) and move(sheet, input).
const RULES := {
	"cipher": preload("cipher.gd"), "ladder": preload("ladder.gd"),
	"ledger": preload("ledger.gd"), "queens": preload("queens.gd"),
	"word": preload("press_word.gd")
}
static var catalog: Dictionary

static func data() -> Dictionary:
	if catalog.is_empty():
		catalog = JSON.parse_string(FileAccess.get_file_as_string("res://content/fieldwork.json"))
	return catalog

static func assignment(action: String, stage: int = -1) -> Dictionary:
	var spec: Dictionary = data().assignments.get(action, {})
	return spec if int(spec.get("stage", -1)) == stage else {}

## Headless entry points. Queuing an action and advancing with no sheet delegates it.
static func for_order(run: SimulationRun, institution: String) -> Dictionary:
	if not run.is_planning():
		return {}
	var action: String = run.state.orders.get(institution, "")
	var spec := assignment(action)
	if spec.is_empty():
		return {}
	if not run.state.order_fieldwork.has(institution):
		run.state.order_fieldwork[institution] = {}
	return open(run.state.order_fieldwork[institution], spec, hash([run.state.rng_seed, run.state.current_day, institution, action]))

static func for_covert(run: SimulationRun, owner: String, is_play: bool) -> Dictionary:
	if not run.is_planning() or not CovertLayer.enabled(run):
		return {}
	var record: Dictionary = {}
	if is_play:
		for play: Dictionary in run.state.covert.plays:
			if play.id == owner:
				record = play
				break
	else:
		record = run.state.covert.orders.get(owner, {})
	if record.is_empty():
		return {}
	var action: String = record.get("verb", record.get("play", ""))
	var spec := assignment(action, int(record.get("stage", -1)))
	if spec.is_empty():
		return {}
	return open(record, spec, hash([run.state.rng_seed, record.get("started", run.state.current_day), owner, action]))

static func for_tip(run: SimulationRun, item: Dictionary) -> Dictionary:
	var tip: String = item.get("tip", "")
	if item not in run.state.dispatches or not data().tips.has(tip):
		return {}
	if not run.state.press_fieldwork.has(tip):
		run.state.press_fieldwork[tip] = {}
	return open(run.state.press_fieldwork[tip], {"game": "word"}, 0, tip)

static func open(record: Dictionary, spec: Dictionary, seed_value: int, tip: String = "") -> Dictionary:
	if record.has("sheet"):
		return record.sheet
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sheet: Dictionary = RULES[spec.game].begin(rng, data(), tip)
	sheet.game = spec.game
	sheet.status = "open"
	sheet.spec = spec.duplicate(true)
	record.sheet = sheet
	return sheet

static func move(sheet: Dictionary, input: Variant) -> String:
	if sheet.get("status") != "open":
		return "This file is closed."
	return RULES[sheet.game].move(sheet, input)

static func benefit(record: Dictionary, key: String, fallback: float = 0.0, stage: int = -1) -> float:
	var sheet: Dictionary = record.get("sheet", {})
	if sheet.get("status") == "solved" and int(sheet.spec.get("stage", -1)) == stage:
		return float(sheet.spec.get(key, fallback))
	return fallback
