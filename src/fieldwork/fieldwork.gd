class_name Fieldwork
extends RefCounted
## Optional preparation attached to an order, play stage or press dispatch.
## Each rules module implements begin(rng, catalog, tip, context) and move(sheet, input).
##
## Sheets are built from the live run (context carries "run", "person", "target", "action"), so
## what a sheet says is true: an intercept names the secret a dig will find, a counterfoil names the
## institution auditing hardest, a mole hunt points at the asset drawing the most attention.
##
## A finished sheet carries a verdict that the simulation honours:
##   "certain"  the attempt succeeds (recruit, dig) or the stage cannot be discovered
##   "refused"  the approach was wrong for this person: the attempt fails
##   "botched"  the paperwork failed: the spec's fail_heat / fail_exposure / fail_risk apply
##   ""         no change beyond the spec's graded bonus
const RULES := {
	"cipher": preload("cipher.gd"), "ladder": preload("ladder.gd"),
	"ledger": preload("ledger.gd"), "queens": preload("queens.gd"),
	"word": preload("press_word.gd"), "approach": preload("approach.gd"),
	"envelope": preload("envelope.gd"), "mole": preload("mole.gd"),
}
## Files the director can handle personally each day. Newspaper words are free.
const DAILY_ATTENTION := 2
static var catalog: Dictionary

static func data() -> Dictionary:
	if catalog.is_empty():
		catalog = JSON.parse_string(FileAccess.get_file_as_string("res://content/fieldwork.json"))
	return catalog

static func assignment(action: String, stage: int = -1) -> Dictionary:
	var spec: Dictionary = data().assignments.get(action, {})
	return spec if int(spec.get("stage", -1)) == stage else {}

## Sheets first opened today, across orders, covert orders (kept or cancelled) and plays.
static func attention_used(run: SimulationRun) -> int:
	var sheets := []
	for record: Dictionary in run.state.order_fieldwork.values():
		sheets.append(record.get("sheet", {}))
	if CovertLayer.enabled(run):
		var covert: Dictionary = run.state.covert
		for record: Dictionary in covert.get("orders", {}).values():
			sheets.append(record.get("sheet", {}))
		for kept: Dictionary in covert.get("cancelled_sheets", {}).values():
			sheets.append_array(kept.values())
		for play: Dictionary in covert.get("plays", []):
			sheets.append(play.get("sheet", {}))
	var used := 0
	for sheet: Dictionary in sheets:
		if int(sheet.get("opened", -1)) == run.state.current_day and sheet.get("game") != "word":
			used += 1
	return used

static func attention_left(run: SimulationRun) -> int:
	return maxi(0, DAILY_ATTENTION - attention_used(run))

## Why this record cannot get a new sheet today, or "".
static func attention_problem(run: SimulationRun, record: Dictionary) -> String:
	if record.has("sheet") or attention_left(run) > 0:
		return ""
	return "Desk time spent: you can handle %d files personally a day." % DAILY_ATTENTION

## Headless entry points. Queuing an action and advancing with no sheet delegates it.
static func for_order(run: SimulationRun, institution: String) -> Dictionary:
	if not run.is_planning():
		return {}
	var action: String = run.state.orders.get(institution, "")
	var spec := assignment(action)
	if spec.is_empty():
		return {}
	var record: Dictionary = run.state.order_fieldwork.get(institution, {})
	if not attention_problem(run, record).is_empty():
		return {}
	var context := {"run": run, "target": institution, "action": action}
	var rng_seed := hash([run.state.rng_seed, run.state.current_day, institution, action])
	if spec.game == "mole" and not RULES.mole.available(context):
		return {}
	run.state.order_fieldwork[institution] = record
	return open(record, spec, rng_seed, "", context)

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
	if spec.is_empty() or not attention_problem(run, record).is_empty():
		return {}
	var context := {"run": run, "action": action,
		"person": record.get("person", owner), "target": record.get("target", "")}
	return open(record, spec, hash([run.state.rng_seed, record.get("started", run.state.current_day), owner, action]), "", context)

static func for_tip(run: SimulationRun, item: Dictionary) -> Dictionary:
	var tip: String = item.get("tip", "")
	if item not in run.state.dispatches or not data().tips.has(tip):
		return {}
	if not run.state.press_fieldwork.has(tip):
		run.state.press_fieldwork[tip] = {}
	return open(run.state.press_fieldwork[tip], {"game": "word"}, 0, tip, {"run": run})

static func open(record: Dictionary, spec: Dictionary, seed_value: int, tip: String = "", context: Dictionary = {}) -> Dictionary:
	if record.has("sheet"):
		return record.sheet
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sheet: Dictionary = RULES[spec.game].begin(rng, data(), tip, context)
	sheet.game = spec.game
	sheet.status = "open"
	sheet.spec = spec.duplicate(true)
	var run: SimulationRun = context.get("run")
	if run:
		sheet.opened = run.state.current_day
		var note := desk_note(run, spec.game)
		if not note.is_empty():
			sheet.lead = (str(sheet.lead) + "\n" if sheet.has("lead") else "") + note
	record.sheet = sheet
	return sheet

static func move(sheet: Dictionary, input: Variant) -> String:
	if sheet.get("status") != "open":
		return "This file is closed."
	return RULES[sheet.game].move(sheet, input)

static func benefit(record: Dictionary, key: String, fallback: float = 0.0, stage: int = -1) -> float:
	var sheet: Dictionary = record.get("sheet", {})
	if sheet.get("status") == "solved" and int(sheet.spec.get("stage", -1)) == stage:
		var credit := float(sheet.get("credit", 1.0))
		return lerpf(fallback, float(sheet.spec.get(key, fallback)), credit)
	return fallback

## The finished sheet's verdict for this stage ("" while open or for another stage).
static func verdict(record: Dictionary, stage: int = -1) -> String:
	var sheet: Dictionary = record.get("sheet", {})
	if sheet.is_empty() or sheet.status == "open" or int(sheet.spec.get("stage", -1)) != stage:
		return ""
	return str(sheet.get("verdict", ""))

## A recruitment or dig chance the sheet decides outright, or -1.
static func forced_chance(record: Dictionary) -> float:
	match verdict(record):
		"certain": return 1.0
		"refused": return 0.0
	return -1.0

## Multiplies a play stage's discovery risk.
static func stage_factor(play: Dictionary) -> float:
	var stage := int(play.get("stage", 0))
	match verdict(play, stage):
		"certain": return 0.0
		"botched": return float(play.sheet.spec.get("fail_risk", 1.0))
	return benefit(play, "risk_factor", 1.0, stage)

## Costs and side effects of a person order's sheet, applied as the order resolves.
static func settle_verb(run: SimulationRun, pid: String, order: Dictionary) -> void:
	var sheet: Dictionary = order.get("sheet", {})
	if sheet.is_empty() or sheet.status == "open":
		return
	var person: Dictionary = run.state.people.get(pid, {})
	if sheet.get("verdict") == "botched" and not person.is_empty():
		person.heat = clampf(float(person.heat) + float(sheet.spec.get("fail_heat", 0.0)), 0.0, 100.0)
		run.change_currency("exposure", float(sheet.spec.get("fail_exposure", 0.0)))
		CovertLayer._tell(run, person.institution, "The handling of %s was clumsy and noticed." % person.name)
	if sheet.game == "envelope" and sheet.has("chosen"):
		var paid := minf(float(sheet.chosen), run.state.get_currency("cash"))
		run.change_currency("cash", -paid)
		if not person.is_empty():
			CovertLayer._tell(run, person.institution, "An envelope with $%d went to %s." % [int(paid), person.name])

## The secret a solved dig intercept named, as {"id"} for an existing one or {"kind"} for a new one.
static func dig_lead(order: Dictionary) -> Dictionary:
	if verdict(order) != "certain":
		return {}
	return order.sheet.get("lead_secret", {})

## A solved wiretap intercept reveals the secret it named once the stage clears.
static func play_intel(run: SimulationRun, play: Dictionary) -> void:
	var sheet: Dictionary = play.get("sheet", {})
	if verdict(play, int(play.stage)) != "certain" or sheet.get("applied", false):
		return
	sheet.applied = true
	var lead: Dictionary = sheet.get("lead_secret", {})
	var person: Dictionary = run.state.people.get(lead.get("person", ""), {})
	for secret: Dictionary in person.get("secrets", []):
		if secret.id == lead.get("id", "") and not secret.known:
			secret.known = true
			secret.found_day = run.state.current_day
			CovertLayer._tell(run, person.institution, "The tap confirmed it: %s %s." % [person.name,
				run.scenario.covert.secret_kinds.get(secret.kind, "has a secret")])

## Cash, exposure and other effects of an institutional or network order's sheet at settlement.
static func settle_order(run: SimulationRun, id: String) -> void:
	var record: Dictionary = run.state.order_fieldwork.get(id, {})
	var sheet: Dictionary = record.get("sheet", {})
	if sheet.is_empty() or sheet.status == "open":
		return
	var spec: Dictionary = sheet.spec
	match str(sheet.get("verdict", "")):
		"":
			# A 0.1.1 ledger: balanced counterfoils pay their graded bonus.
			var extra := benefit(record, "cash")
			if extra > 0:
				run.change_currency("cash", extra)
				run.report("Balanced counterfoils brought in an extra $%d." % int(extra))
		"certain":
			if spec.has("cash"):
				run.change_currency("cash", float(spec.cash))
				run.report("The forged counterfoil was struck out; the books yielded an extra $%d." % int(spec.cash))
			if spec.has("exposure"):
				run.change_currency("exposure", float(spec.exposure))
			if sheet.game == "mole":
				var leak: Dictionary = run.state.people.get(sheet.answer, {})
				if not leak.is_empty():
					leak.heat = clampf(float(leak.heat) - float(spec.get("heat_relief", 0.0)), 0.0, 100.0)
					run.report("The leak was %s. The gap is closed and the network is quieter." % leak.name)
		"botched":
			run.change_currency("exposure", float(spec.get("fail_exposure", 0.0)))
			if sheet.game == "mole":
				var wrong: Dictionary = run.state.people.get(str(sheet.get("chosen", "")), {})
				if not wrong.is_empty():
					wrong.hold = clampf(float(wrong.hold) - float(spec.get("fail_hold", 0.0)), 0.0, 100.0)
					run.report("%s was questioned as the leak and resents it." % wrong.name)
			else:
				run.report("The doctored books drew questions from the auditors.")

## Live intelligence printed on a sheet: what the desk knows today that bears on this file.
static func desk_note(run: SimulationRun, game: String) -> String:
	match game:
		"word":
			var site := pressure_point(run)
			var guarded := guarded_institution(run)
			var lines := PackedStringArray()
			if not site.is_empty():
				lines.append("Desk note: stress is running highest at %s; that is where the next crisis is likely to break." % run.institution_name(site))
			if not guarded.is_empty():
				lines.append("%s is the most alert to %s approaches; try another method there." % [run.institution_name(guarded[0]), guarded[1]])
			return " ".join(lines)
		"ledger":
			var watcher := guarded_institution(run, "money")
			if not watcher.is_empty():
				return "Bureau note: auditors at %s are the sharpest on money. Bribes there leave the longest trail." % run.institution_name(watcher[0])
	return ""

## The institution under the most stress for its strength.
static func pressure_point(run: SimulationRun) -> String:
	var best := ""
	var highest := -1.0
	for id: String in run.scenario.institutions:
		var inst: Dictionary = run.state.institutions[id]
		var ratio := float(inst.stress) / maxf(1.0, float(inst.strength))
		if ratio > highest:
			highest = ratio
			best = id
	return best

## [institution, method] with the strongest learnt resistance, or [] before institutions learn.
static func guarded_institution(run: SimulationRun, only_method: String = "") -> Array:
	var best: Array = []
	var highest := 0.05
	for id: String in run.state.brains:
		var resist: Dictionary = run.state.brains[id].get("resist", {})
		for method: String in resist:
			if (only_method.is_empty() or method == only_method) and float(resist[method]) > highest:
				highest = float(resist[method])
				best = [id, METHOD_WORDS.get(method, method)]
	return best

const METHOD_WORDS := {"money": "money", "ideology": "ideological", "coercion": "coercive", "ego": "flattering"}

## Plain words for a 0..1 trait, as the personnel file would put it.
static func band(value: float) -> String:
	if value >= 0.65:
		return "strong"
	if value >= 0.35:
		return "some"
	return "little"
