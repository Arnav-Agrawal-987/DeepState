extends RefCounted
## The person-level layer of play: people inside institutions, four kinds of leverage, secrets,
## plays that take several days, a public calendar, and favours people ask of the network.
##
## Rules are data in content/covert.json (merged with a scenario's "covert" block). The design and
## every bound are in COVERT_LAYER.md. This is engine code: it reads the true state (including each
## institution's resistance) to settle what the player does. Institutions learn about person-level
## play only through the traces it leaves inside their own walls (state.covert.traces), which the
## run passes to each brain in its local observation.
class_name CovertLayer

const METHODS := ["money", "ideology", "coercion", "ego"]
const RECRUIT_VERBS := ["bribe", "persuade", "coerce", "flatter", "intimidate"]
const ASSET := "asset"
const NEUTRAL := "neutral"
const GONE := "gone"

# --- Setup and queries --------------------------------------------------------------------------

static func enabled(run: SimulationRun) -> bool:
	return run.scenario.covert.get("enabled", false)

static func params(run: SimulationRun) -> Dictionary:
	return run.scenario.covert.params

## Fills in missing state for a new or older save, and generates rosters once.
static func ensure(run: SimulationRun) -> void:
	if not enabled(run):
		return
	var defaults := {"next_id": 1, "orders": {}, "cancelled_sheets": {}, "plays": [], "offers": [], "favours": [], "traces": {},
		"replacements": [], "next_play": 1, "next_offer": 1, "stats": {}}
	for key: String in defaults:
		if not run.state.covert.has(key):
			run.state.covert[key] = defaults[key]
	if run.state.people.is_empty():
		for id: String in run.scenario.institutions:
			for rank: Variant in params(run).ranks:
				_new_person(run, id, int(rank))

static func _new_person(run: SimulationRun, institution: String, rank: int) -> Dictionary:
	var covert: Dictionary = run.state.covert
	var pid := "p%d" % int(covert.next_id)
	covert.next_id = int(covert.next_id) + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run.state.rng_seed, "person", pid])
	var data: Dictionary = run.scenario.covert
	var given: Array = data.names.given
	var family: Array = data.names.family
	var loyalty: Array = params(run).loyalty[str(rank)]
	var person := {
		"id": pid, "name": _unique_name(run, rng, given, family),
		"institution": institution, "rank": rank, "title": _title(run, institution, rank),
		"loyalty": snappedf(rng.randf_range(float(loyalty[0]), float(loyalty[1])), 0.01),
		"greed": snappedf(rng.randf(), 0.01), "ideology": snappedf(rng.randf(), 0.01),
		"fear": snappedf(rng.randf(), 0.01), "ambition": snappedf(rng.randf(), 0.01),
		"status": NEUTRAL, "hold": 0.0, "heat": 0.0, "leverage": "", "since": run.state.current_day,
		"running": "", "secrets": [],
	}
	var kinds: Array = data.common_secrets.duplicate()
	var first := _secret(rng, kinds, pid, 1)
	person.secrets.append(first)
	kinds.erase(first.kind)
	if not kinds.is_empty() and rng.randf() < params(run).second_secret_chance:
		person.secrets.append(_secret(rng, kinds, pid, 2))
	run.state.people[pid] = person
	return person

## A generated name whose surname no living person or story character already has, so every
## surname names one person.
static func _unique_name(run: SimulationRun, rng: RandomNumberGenerator, given: Array, family: Array) -> String:
	var taken := {}
	for data: Dictionary in run.scenario.plot.get("characters", {}).values():
		taken[str(data.name).get_slice(" ", 1)] = true
	for person: Dictionary in run.state.people.values():
		if person.status != GONE:
			taken[str(person.name).get_slice(" ", 1)] = true
	var name := ""
	for attempt in 24:
		var surname: String = family[rng.randi() % family.size()]
		name = "%s %s" % [given[rng.randi() % given.size()], surname]
		if not taken.has(surname):
			break
	return name

static func _secret(rng: RandomNumberGenerator, kinds: Array, pid: String, index: int) -> Dictionary:
	return {"id": "%s_s%d" % [pid, index], "kind": kinds[rng.randi() % kinds.size()],
		"severity": rng.randi_range(1, 3), "known": false, "found_day": -1, "used": false}

## Additional leads are sampled without replacement after the dossier's authored leads.
static func _remaining_common(run: SimulationRun, person: Dictionary) -> Array:
	var kinds: Array = run.scenario.covert.common_secrets.duplicate()
	for secret: Dictionary in person.secrets:
		kinds.erase(secret.kind)
	return kinds

static func _title(run: SimulationRun, institution: String, rank: int) -> String:
	var code := str(int(run.scenario.institutions[institution].get("type", 2)))
	return run.scenario.covert.roles.get(code, {}).get(str(rank), "Official")

## The institution's kind (government, military, media, intelligence), from its type.
static func kind(run: SimulationRun, institution: String) -> String:
	var code := str(int(run.scenario.institutions[institution].get("type", 2)))
	return run.scenario.covert.kinds.get(code, "")

static func people_at(run: SimulationRun, institution: String) -> Array:
	var result := []
	for person: Dictionary in run.state.people.values():
		if person.institution == institution and person.status != GONE:
			result.append(person)
	return result

static func assets(run: SimulationRun, institution: String = "") -> Array:
	var result := []
	for person: Dictionary in run.state.people.values():
		if person.status == ASSET and (institution.is_empty() or person.institution == institution):
			result.append(person)
	return result

static func has_asset(run: SimulationRun, institution: String, min_rank: int = 1) -> bool:
	for person: Dictionary in assets(run, institution):
		if int(person.rank) >= min_rank:
			return true
	return false

## A known, unused, unexpired secret on this person, or {}.
static func usable_secret(run: SimulationRun, person: Dictionary, days_ahead: int = 0) -> Dictionary:
	var best := {}
	for secret: Dictionary in person.secrets:
		if secret.known and not secret.used \
				and run.state.current_day + days_ahead - int(secret.found_day) <= int(params(run).secret_lifetime):
			if best.is_empty() or int(secret.severity) > int(best.severity):
				best = secret
	return best

static func known_secrets(run: SimulationRun) -> Array:
	var result := []
	for person: Dictionary in run.state.people.values():
		if person.status == GONE:
			continue
		var secret := usable_secret(run, person)
		if not secret.is_empty():
			result.append({"person": person.id, "secret": secret})
	return result

## What an asset of rank inside_view_rank or more lets the player see of an institution. {} without one.
static func inside_view(run: SimulationRun, institution: String) -> Dictionary:
	if not enabled(run) or not has_asset(run, institution, int(params(run).inside_view_rank)):
		return {}
	if not run.brains_active() or not run.state.brains.has(institution):
		return {"routine": true, "resist": {}, "lock_days": 0}
	var brain: Dictionary = run.state.brains[institution]
	var resist := {}
	for method: String in METHODS:
		resist[method] = snappedf(brain.get("resist", {}).get(method, 0.0), 0.05)
	return {"vigilance": snappedf(brain.vigilance, 0.05), "suspected": roundf(brain.suspected),
		"resist": resist, "lock_days": brain.lock_days}

# --- Calendar ----------------------------------------------------------------------------------

static func cycle_day(run: SimulationRun, day: int = -1) -> int:
	var cycle := int(params(run).calendar_cycle)
	return ((day if day > 0 else run.state.current_day) - 1) % cycle + 1

## Calendar events in force at an institution today.
static func events_at(run: SimulationRun, institution: String, day: int = -1) -> Array:
	var result := []
	if not enabled(run):
		return result
	var today := cycle_day(run, day)
	var here := kind(run, institution)
	for event: Dictionary in run.scenario.covert.calendar:
		if here in event.get("kinds", []) and today >= int(event.start) and today <= int(event.end):
			result.append(event)
	return result

## Events starting within the notice period, for briefings: [{event, days}].
static func upcoming(run: SimulationRun) -> Array:
	var result := []
	var today := cycle_day(run)
	var cycle := int(params(run).calendar_cycle)
	for event: Dictionary in run.scenario.covert.calendar:
		var days := (int(event.start) - today + cycle) % cycle
		if days <= int(params(run).calendar_notice):
			result.append({"event": event, "days": days})
	return result

static func no_audit(run: SimulationRun, institution: String) -> bool:
	for event: Dictionary in events_at(run, institution):
		if event.get("no_audit", false):
			return true
	return false

static func _verb_bonus(run: SimulationRun, institution: String, verb: String) -> float:
	var bonus := 0.0
	for event: Dictionary in events_at(run, institution):
		bonus += float(event.get("verb_bonus", {}).get(verb, 0.0))
	return bonus

# --- Person orders ------------------------------------------------------------------------------

static func verb_cost(run: SimulationRun, pid: String, verb: String) -> Dictionary:
	var definition: Dictionary = run.scenario.covert.verbs[verb]
	var cost: Dictionary = definition.get("cost", {}).duplicate()
	var person: Dictionary = run.state.people.get(pid, {})
	if definition.has("cash_per_rank") and not person.is_empty():
		cost.cash = float(cost.get("cash", 0.0)) + float(definition.cash_per_rank) * int(person.rank)
	if verb == "pay":
		cost.cash = float(_favour_for(run, pid, "pay").get("amount", 0.0))
	return cost

static func verb_problem(run: SimulationRun, pid: String, verb: String) -> String:
	if not enabled(run):
		return "This scenario has no covert operations."
	if not run.is_planning():
		return "Resolve the crisis first."
	var person: Dictionary = run.state.people.get(pid, {})
	if person.is_empty() or person.status == GONE:
		return "Unknown person."
	var verbs: Dictionary = run.scenario.covert.verbs
	if not verbs.has(verb):
		return "Unknown action."
	var orders: Dictionary = run.state.covert.orders
	if orders.has(pid):
		return "%s already has an order today." % person.name
	if orders.size() >= int(params(run).agent_slots):
		return "Your field officers are all busy today (%d per day)." % int(params(run).agent_slots)
	var definition: Dictionary = verbs[verb]
	if definition.get("asset_only", false) and person.status != ASSET:
		return "Only for your assets."
	if verb in RECRUIT_VERBS and person.status == ASSET:
		return "%s already works for you." % person.name
	if definition.get("requires_secret", false) and usable_secret(run, person).is_empty():
		return "You need a usable secret on %s." % person.name
	if definition.get("requires_secret", false) and usable_secret(run, person, 1).is_empty():
		return "The evidence expires before tomorrow's operation."
	if verb == "dig" and _remaining_common(run, person).is_empty() and person.secrets.all(func(s): return s.known):
		return "All available leads on this person have been uncovered."
	if verb == "pay" and _favour_for(run, pid, "pay").is_empty():
		return "%s has asked you for no payment." % person.name
	if verb in ["exfiltrate", "burn", "kill_asset"] and not str(person.running).is_empty():
		return "%s is running a play." % person.name
	return run.cost_problem(verb_cost(run, pid, verb))

static func queue_verb(run: SimulationRun, pid: String, verb: String) -> bool:
	if not verb_problem(run, pid, verb).is_empty():
		return false
	var cost := verb_cost(run, pid, verb)
	run.pay(cost)
	run.state.covert.orders[pid] = {"verb": verb, "cost": cost}
	var prior: Dictionary = run.state.covert.cancelled_sheets.get(pid, {})
	if prior.has(verb):
		run.state.covert.orders[pid].sheet = prior[verb]
	return true

static func cancel_verb(run: SimulationRun, pid: String) -> void:
	if not run.is_planning() or not run.state.covert.get("orders", {}).has(pid):
		return
	var order: Dictionary = run.state.covert.orders[pid]
	if order.has("sheet"):
		if not run.state.covert.cancelled_sheets.has(pid):
			run.state.covert.cancelled_sheets[pid] = {}
		run.state.covert.cancelled_sheets[pid][order.verb] = order.sheet
	var cost: Dictionary = order.cost
	for currency in ["cash", "bandwidth"]:
		run.change_currency(currency, cost.get(currency, 0.0))
	run.state.covert.orders.erase(pid)

static func legal_verbs(run: SimulationRun) -> Array:
	var result := []
	if not enabled(run) or not run.is_planning():
		return result
	for pid: String in run.state.people:
		for verb: String in run.scenario.covert.verbs:
			if verb_problem(run, pid, verb).is_empty():
				result.append({"person": pid, "verb": verb})
	return result

## True chance that a verb works, including the institution's hidden resistance.
static func chance(run: SimulationRun, pid: String, verb: String) -> float:
	return _chance(run, pid, verb, _resist(run, run.state.people[pid].institution))

## What the player can estimate: the same formula with resistance as given (0 without inside view).
static func estimated_chance(run: SimulationRun, pid: String, verb: String) -> float:
	var institution: String = run.state.people[pid].institution
	return _chance(run, pid, verb, inside_view(run, institution).get("resist", {}), 1)

static func _resist(run: SimulationRun, institution: String) -> Dictionary:
	return run.state.brains.get(institution, {}).get("resist", {})

static func _chance(run: SimulationRun, pid: String, verb: String, resist: Dictionary, days_ahead: int = 0) -> float:
	var definition: Dictionary = run.scenario.covert.verbs[verb]
	var person: Dictionary = run.state.people[pid]
	var p := params(run)
	var queued: Dictionary = run.state.covert.orders.get(pid, {})
	var bonus := Fieldwork.benefit(queued, "chance") if queued.get("verb") == verb else 0.0
	# A finished sheet can decide the attempt outright (the intercept named the secret, the pitch landed).
	var forced := Fieldwork.forced_chance(queued) if queued.get("verb") == verb else -1.0
	if forced >= 0.0:
		return forced
	if verb == "dig":
		var value: float = definition.base + (definition.asset_bonus if has_asset(run, person.institution) else 0.0)
		return clampf(value + bonus, p.chance_min, p.chance_max)
	if verb not in RECRUIT_VERBS:
		return 1.0
	var value: float = definition.base + definition.trait_weight * float(person[definition.trait]) \
		- definition.loyalty_weight * float(person.loyalty) \
		- p.resist_effect * float(resist.get(definition.method, 0.0)) + _verb_bonus(run, person.institution, verb)
	if verb == "coerce":
		value += definition.severity_weight * int(usable_secret(run, person, days_ahead).get("severity", 0))
	return clampf(value + bonus, p.chance_min, p.chance_max)

static func _trace(run: SimulationRun, institution: String, method: String, amount: float) -> void:
	if method.is_empty() or amount <= 0.0:
		return
	var traces: Dictionary = run.state.covert.traces
	var here: Dictionary = traces.get(institution, {})
	here[method] = minf(10.0, float(here.get(method, 0.0)) + amount)
	traces[institution] = here

static func _add_stat(run: SimulationRun, institution: String, stat: String, amount: float) -> void:
	run.apply_effects({"institutions": {institution: {stat: amount}}}, "")

static func _add_heat(person: Dictionary, amount: float) -> void:
	person.heat = clampf(float(person.heat) + amount, 0.0, 100.0)

static func _set_hold(person: Dictionary, value: float) -> void:
	person.hold = clampf(value, 0.0, 100.0)

static func _resolve_verb(run: SimulationRun, pid: String, verb: String) -> void:
	var person: Dictionary = run.state.people[pid]
	if person.status == GONE:
		return
	var definition: Dictionary = run.scenario.covert.verbs[verb]
	var institution: String = person.institution
	var p := params(run)
	_count(run, verb)
	var order: Dictionary = run.state.covert.orders.get(pid, {})
	if order.get("verb") == verb:
		Fieldwork.settle_verb(run, pid, order)
	if verb == "coerce" and usable_secret(run, person).is_empty():
		_tell(run, institution, "The evidence on %s expired before the meeting. No approach was made." % person.name)
		return
	if verb in RECRUIT_VERBS:
		var method: String = definition.method
		if run.roll("verb:%s:%s" % [pid, verb]) < chance(run, pid, verb):
			person.status = ASSET
			person.leverage = method
			_set_hold(person, definition.hold)
			_add_heat(person, p.recruit_heat)
			_add_stat(run, institution, "influence", p.recruit_influence * int(person.rank))
			_trace(run, institution, method, definition.trace)
			_count(run, "recruited")
			var report := "%s, %s, now works for the network." % [person.name, person.title]
			if definition.has("success_report"):
				report = str(definition.success_report) % person.name
			_tell(run, institution, report)
		else:
			_add_heat(person, definition.fail_heat)
			run.change_currency("exposure", definition.fail_exposure)
			_trace(run, institution, method, definition.trace * 1.5)
			if verb == "coerce":
				usable_secret(run, person).used = true
				_tell(run, institution, "%s refused and reported the approach. The evidence used is spent." % person.name)
			else:
				_tell(run, institution, str(definition.get("failure_report", "%s turned down the approach.")) % person.name)
		return
	match verb:
		"dig":
			_trace(run, institution, definition.method, definition.trace)
			var hidden: Array = person.secrets.filter(func(s: Dictionary): return not s.known)
			if run.roll("verb:%s:dig" % pid) >= chance(run, pid, verb):
				_tell(run, institution, "Nothing usable turned up on %s." % person.name)
				return
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([run.state.rng_seed, pid, "lead", run.state.current_day])
			var secret: Dictionary
			var lead := Fieldwork.dig_lead(order) if order.get("verb") == verb else {}
			for known: Dictionary in hidden:
				if known.id == lead.get("id", ""):
					secret = known
			if secret.is_empty() and lead.has("kind") and lead.kind in _remaining_common(run, person):
				secret = _secret(rng, [lead.kind], pid, person.secrets.size()+1)
				person.secrets.append(secret)
			if not secret.is_empty():
				pass  # The intercept already named it.
			elif not hidden.is_empty():
				# Story files are written in reveal order (e.g. Brankovic's debts first).
				secret = hidden.front() if person.has("character") else hidden[rng.randi_range(0, hidden.size()-1)]
			else:
				var kinds := _remaining_common(run, person)
				if kinds.is_empty():
					_tell(run, institution, "The leads on %s are exhausted." % person.name)
					return
				secret = _secret(rng, kinds, pid, person.secrets.size()+1)
				person.secrets.append(secret)
			secret.known = true
			secret.found_day = run.state.current_day
			_tell(run, institution, "%s %s." % [person.name, run.scenario.covert.secret_kinds.get(secret.kind, "has a secret")])
		"handle":
			_set_hold(person, float(person.hold) + definition.hold_gain)
			_add_heat(person, -definition.heat_relief)
		"exfiltrate":
			_remove(run, person, "was quietly moved abroad")
		"kill_asset":
			_remove(run, person, "was killed on the network’s orders")
			run.apply_effects(definition.effects, institution)
			run._record_dispatch("press", institution, "Death of %s under investigation" % person.name,
				"The office of the %s confirmed the death this morning. A replacement has yet to be named." % person.title)
		"burn":
			_remove(run, person, "was given up to the authorities")
			run.change_currency("exposure", definition.exposure)
			_add_stat(run, institution, "stress", definition.stress)
		"leak":
			var secret := usable_secret(run, person)
			# The secret can go stale overnight between the order and the morning.
			if secret.is_empty():
				_tell(run, institution, "The secret on %s went stale before it could be used." % person.name)
				return
			secret.used = true
			var amplify := 1.0
			if _media_influence(run) >= p.media_amplify_influence:
				amplify *= p.media_amplify
			for id: String in run.scenario.institutions:
				for event: Dictionary in events_at(run, id):
					amplify *= float(event.get("leak_amplify", 1.0))
			_add_stat(run, institution, "stress", definition.stress_per_severity * int(secret.severity) * minf(amplify, 2.25))
			run.change_currency("exposure", definition.exposure)
			if person.status == ASSET:
				_trace(run, institution, "coercion", definition.asset_trace)
			_remove(run, person, "resigned after a scandal broke")
			_favour_event(run, "leak_other", {"institution": institution})
		"sell":
			var secret := usable_secret(run, person)
			# The secret can go stale overnight between the order and the morning.
			if secret.is_empty():
				_tell(run, institution, "The secret on %s went stale before it could be used." % person.name)
				return
			secret.used = true
			run.change_currency("cash", definition.cash_per_severity * int(secret.severity))
			run.change_currency("exposure", definition.exposure)
		"pay":
			var favour := _favour_for(run, pid, "pay")
			if not favour.is_empty():
				_complete_favour(run, favour)

static func _media_influence(run: SimulationRun) -> float:
	var best := 0.0
	for id: String in run.scenario.institutions:
		if kind(run, id) == "media":
			best = maxf(best, run.state.institutions[id].influence)
	return best

## Removes a person. A replacement of the same rank arrives later.
static func _remove(run: SimulationRun, person: Dictionary, reason: String) -> void:
	if person.status == GONE:
		return
	var was_asset: bool = person.status == ASSET
	person.status = GONE
	person.gone_day = run.state.current_day
	person.exit_reason = reason
	run.state.covert.replacements.append({"institution": person.institution, "rank": person.rank,
		"day": run.state.current_day + int(params(run).replacement_days)})
	for play: Dictionary in run.state.covert.plays.duplicate():
		if play.person == person.id:
			_end_play(run, play)
			_tell(run, person.institution, "%s collapsed without its runner." % run.scenario.covert.plays[play.play].title)
	for favour: Dictionary in run.state.covert.favours.duplicate():
		if favour.person == person.id:
			run.state.covert.favours.erase(favour)
	run.state.covert.offers = run.state.covert.offers.filter(func(o: Dictionary): return o.person != person.id)
	if was_asset:
		_count(run, "assets_lost")
	_tell(run, person.institution, "%s, %s, %s." % [person.name, person.title, reason])

# --- Plays ---------------------------------------------------------------------------------------

## The institution a play works on, given its runner and chosen target.
static func play_target(run: SimulationRun, play_id: String, pid: String, target: String) -> String:
	var definition: Dictionary = run.scenario.covert.plays[play_id]
	if definition.get("scope", "") == "network":
		return ""
	if definition.get("target_self", false) and run.state.people.has(pid):
		return run.state.people[pid].institution
	return target

static func play_problem(run: SimulationRun, play_id: String, pid: String = "", target: String = "") -> String:
	if not enabled(run):
		return "This scenario has no covert operations."
	if not run.is_planning():
		return "Resolve the crisis first."
	var plays: Dictionary = run.scenario.covert.plays
	if not plays.has(play_id):
		return "Unknown play."
	if run.state.covert.plays.size() >= int(params(run).max_plays):
		return "You can run at most %d plays at once." % int(params(run).max_plays)
	var definition: Dictionary = plays[play_id]
	var requires: Dictionary = definition.get("requires", {})
	var network: bool = definition.get("scope", "") == "network"
	if not network:
		var person: Dictionary = run.state.people.get(pid, {})
		if person.is_empty() or person.status != ASSET:
			return "This play needs one of your assets to run it."
		if not str(person.running).is_empty():
			return "%s is already running a play." % person.name
		if requires.has("asset_in") and kind(run, person.institution) != requires.asset_in:
			return "The runner must work in %s." % requires.asset_in
		if int(person.rank) < int(requires.get("min_rank", 1)):
			return "The runner must hold rank %d or higher." % int(requires.min_rank)
		if int(person.rank) > int(requires.get("max_rank", 3)):
			return "%s cannot rise any higher." % person.name
		var where := play_target(run, play_id, pid, target)
		if not run.scenario.institutions.has(where):
			return "Choose a target institution."
	else:
		for play: Dictionary in run.state.covert.plays:
			if play.play == play_id:
				return "This play is already running."
	var stage: Dictionary = definition.stages[0]
	return run.cost_problem({"cash": stage.cash, "bandwidth": definition.get("upkeep", 0.0)})

static func start_play(run: SimulationRun, play_id: String, pid: String = "", target: String = "") -> bool:
	if not play_problem(run, play_id, pid, target).is_empty():
		return false
	var definition: Dictionary = run.scenario.covert.plays[play_id]
	var covert: Dictionary = run.state.covert
	run.change_currency("cash", -float(definition.stages[0].cash))
	var play := {"id": "play%d" % int(covert.next_play), "play": play_id, "person": pid,
		"target": play_target(run, play_id, pid, target), "stage": 0, "day": 0, "paid": true,
		"started": run.state.current_day}
	covert.next_play = int(covert.next_play) + 1
	covert.plays.append(play)
	if not pid.is_empty():
		run.state.people[pid].running = play.id
	_count(run, "plays_started")
	return true

static func legal_plays(run: SimulationRun) -> Array:
	var result := []
	if not enabled(run) or not run.is_planning():
		return result
	for play_id: String in run.scenario.covert.plays:
		if run.scenario.covert.plays[play_id].get("scope", "") == "network":
			if play_problem(run, play_id).is_empty():
				result.append({"play": play_id, "person": "", "target": ""})
			continue
		for person: Dictionary in assets(run):
			for target: String in run.scenario.institutions:
				if play_target(run, play_id, person.id, target) != target:
					continue
				if play_problem(run, play_id, person.id, target).is_empty():
					result.append({"play": play_id, "person": person.id, "target": target})
	return result

## Discovery risk per day for a stage, from the target's (or the network's) posture.
static func play_risk(run: SimulationRun, play: Dictionary) -> float:
	var definition: Dictionary = run.scenario.covert.plays[play.play]
	var stage: Dictionary = definition.stages[mini(int(play.stage), definition.stages.size() - 1)]
	var targets: Array = [play.target] if not str(play.target).is_empty() else run.scenario.institutions.keys()
	var vigilance := 0.0
	var resist := 0.0
	var modifier := 1.0
	for id: String in targets:
		var brain: Dictionary = run.state.brains.get(id, {})
		vigilance += float(brain.get("vigilance", 0.0))
		for method: String in METHODS:
			resist += float(brain.get("resist", {}).get(method, 0.0)) / METHODS.size()
		for event: Dictionary in events_at(run, id):
			modifier = maxf(modifier, float(event.get("play_risk", 1.0)))
	vigilance /= targets.size()
	resist /= targets.size()
	var stage_factor := Fieldwork.stage_factor(play)
	return stage_factor * clampf(float(stage.risk) * (1.0 + vigilance + 0.5 * resist) * modifier, 0.0, params(run).play_risk_max)

static func _advance_plays(run: SimulationRun) -> void:
	for play: Dictionary in run.state.covert.plays.duplicate():
		var definition: Dictionary = run.scenario.covert.plays[play.play]
		var upkeep: float = definition.get("upkeep", 0.0)
		if run.state.get_currency("bandwidth") < upkeep:
			_tell(run, play.target, "%s stalled: no bandwidth to keep it running." % definition.title)
			continue
		if not play.paid:
			var due: float = definition.stages[int(play.stage)].cash
			if run.state.get_currency("cash") < due:
				_tell(run, play.target, "%s stalled: waiting for %d cash." % [definition.title, int(due)])
				continue
			run.change_currency("cash", -due)
			play.paid = true
		run.change_currency("bandwidth", -upkeep)
		if run.roll("play:%s" % play.id) < play_risk(run, play):
			_fail_play(run, play)
			continue
		Fieldwork.play_intel(run, play)
		play.day = int(play.day) + 1
		if play.day < int(definition.stages[int(play.stage)].days):
			continue
		play.stage = int(play.stage) + 1
		play.day = 0
		if play.stage >= definition.stages.size():
			_succeed_play(run, play)
		else:
			play.paid = float(definition.stages[int(play.stage)].cash) <= 0.0

static func _end_play(run: SimulationRun, play: Dictionary) -> void:
	run.state.covert.plays.erase(play)
	if run.state.people.has(play.person):
		run.state.people[play.person].running = ""

static func _fail_play(run: SimulationRun, play: Dictionary) -> void:
	var definition: Dictionary = run.scenario.covert.plays[play.play]
	_end_play(run, play)
	run.change_currency("exposure", definition.get("exposure_on_fail", 0.0))
	var where: String = play.target
	if run.state.people.has(play.person):
		var person: Dictionary = run.state.people[play.person]
		_add_heat(person, params(run).play_fail_heat)
		where = person.institution
	if not where.is_empty():
		_trace(run, where, definition.get("method", ""), 1.5)
	_count(run, "plays_failed")
	_tell(run, where, "%s was discovered and abandoned." % definition.title)

static func _succeed_play(run: SimulationRun, play: Dictionary) -> void:
	var definition: Dictionary = run.scenario.covert.plays[play.play]
	var success: Dictionary = definition.get("success", {})
	_end_play(run, play)
	if success.get("promote", false) and run.state.people.has(play.person):
		_promote(run, run.state.people[play.person])
		_favour_event(run, "promote", {"person": play.person})
	if success.get("reveal_secrets", false):
		for person: Dictionary in people_at(run, play.target):
			for secret: Dictionary in person.secrets:
				if not secret.known:
					secret.known = true
					secret.found_day = run.state.current_day
	run.apply_effects(ScenarioDefinition.plain_effects(success), play.target)
	run._publish(definition, play.target)
	_count(run, "plays_succeeded")
	_count(run, "won_" + str(play.play))
	_tell(run, play.target, "%s succeeded." % definition.title)

## Moves a person up a rank. Someone at the new rank who is not an asset steps down to make room.
static func _promote(run: SimulationRun, person: Dictionary) -> void:
	var new_rank := mini(3, int(person.rank) + 1)
	if new_rank == int(person.rank):
		return
	# Someone at the new rank steps down to make room: a non-asset if there is one, else one of yours.
	var displaced := {}
	for other: Dictionary in people_at(run, person.institution):
		if other.id != person.id and int(other.rank) == new_rank and (displaced.is_empty() or displaced.status == ASSET):
			displaced = other
	if not displaced.is_empty():
		displaced.rank = int(person.rank)
		displaced.title = _title(run, displaced.institution, displaced.rank)
	person.rank = new_rank
	person.title = _title(run, person.institution, new_rank)

# --- Favours -------------------------------------------------------------------------------------

static func offers(run: SimulationRun) -> Array:
	return run.state.covert.get("offers", []) if enabled(run) else []

static func favours(run: SimulationRun) -> Array:
	return run.state.covert.get("favours", []) if enabled(run) else []

## Exposure that accepting this offer costs now.
static func accept_exposure(run: SimulationRun, offer: Dictionary) -> float:
	var person: Dictionary = run.state.people.get(offer.person, {})
	var base: float = params(run).accept_exposure_asset if person.get("status", "") == ASSET \
		else params(run).accept_exposure_stranger
	return base + int(person.get("rank", 1))

static func offer_problem(run: SimulationRun, offer_id: String) -> String:
	if not enabled(run) or not run.is_planning():
		return "Not now."
	if _find(offers(run), offer_id).is_empty():
		return "That offer is no longer open."
	if favours(run).size() >= int(params(run).max_favours):
		return "You already owe %d favours." % int(params(run).max_favours)
	return ""

static func accept_offer(run: SimulationRun, offer_id: String) -> bool:
	if not offer_problem(run, offer_id).is_empty():
		return false
	var offer := _find(offers(run), offer_id)
	run.state.covert.offers.erase(offer)
	run.change_currency("exposure", accept_exposure(run, offer))
	var definition: Dictionary = run.scenario.covert.favours[offer.kind]
	offer.deadline = run.state.current_day + int(definition.deadline)
	offer.progress = 0
	run.state.covert.favours.append(offer)
	_count(run, "favours_accepted")
	return true

static func decline_offer(run: SimulationRun, offer_id: String) -> void:
	var offer := _find(offers(run), offer_id)
	if not offer.is_empty():
		run.state.covert.offers.erase(offer)

static func _find(entries: Array, entry_id: String) -> Dictionary:
	for entry: Dictionary in entries:
		if entry.id == entry_id:
			return entry
	return {}

static func _favour_for(run: SimulationRun, pid: String, ask: String) -> Dictionary:
	for favour: Dictionary in favours(run):
		if favour.person == pid and run.scenario.covert.favours[favour.kind].ask == ask:
			return favour
	return {}

## Called when an institution-level operation lands, so favours can count it.
static func on_operation(run: SimulationRun, institution: String, operation: String) -> void:
	if enabled(run) and operation == "cultivate":
		_favour_event(run, "cultivate", {"institution": institution})

static func _favour_event(run: SimulationRun, ask: String, detail: Dictionary) -> void:
	for favour: Dictionary in favours(run).duplicate():
		var definition: Dictionary = run.scenario.covert.favours[favour.kind]
		if definition.ask != ask:
			continue
		match ask:
			"cultivate":
				if detail.institution == favour.target:
					favour.progress = int(favour.progress) + 1
					if favour.progress >= int(definition.get("count", 1)):
						_complete_favour(run, favour)
			"leak_other":
				if detail.institution != favour.institution:
					_complete_favour(run, favour)
			"promote":
				if detail.person == favour.person:
					_complete_favour(run, favour)

static func _complete_favour(run: SimulationRun, favour: Dictionary) -> void:
	run.state.covert.favours.erase(favour)
	var definition: Dictionary = run.scenario.covert.favours[favour.kind]
	var reward: Dictionary = definition.get("reward", {})
	var person: Dictionary = run.state.people.get(favour.person, {})
	if not person.is_empty() and person.status != GONE:
		if reward.has("recruit") and person.status == NEUTRAL:
			person.status = ASSET
			person.leverage = "money"
			_set_hold(person, reward.recruit)
			_count(run, "recruited")
		elif reward.has("hold") and person.status == ASSET:
			_set_hold(person, float(person.hold) + float(reward.hold))
		if reward.has("heat"):
			_add_heat(person, reward.heat)
	run.apply_effects(ScenarioDefinition.plain_effects(reward), favour.institution)
	_count(run, "favours_done")
	_tell(run, favour.institution, "Favour delivered: %s. %s is grateful." % [definition.title, person.get("name", "Your contact")])

static func _fail_favour(run: SimulationRun, favour: Dictionary) -> void:
	run.state.covert.favours.erase(favour)
	var definition: Dictionary = run.scenario.covert.favours[favour.kind]
	run.change_currency("exposure", params(run).favour_fail_exposure)
	var person: Dictionary = run.state.people.get(favour.person, {})
	if person.get("status", "") == ASSET:
		_set_hold(person, float(person.hold) - params(run).favour_fail_hold)
	_count(run, "favours_failed")
	_tell(run, favour.institution, "You let %s down: %s. Word gets around." % [person.get("name", "a contact"), definition.title])

static func _generate_offer(run: SimulationRun) -> void:
	var p := params(run)
	var covert: Dictionary = run.state.covert
	if run.state.current_day % int(p.offer_interval) != 0 or covert.offers.size() >= int(p.max_offers):
		return
	if run.roll("offer") >= p.offer_chance:
		return
	var pool: Array = assets(run)
	if pool.is_empty() or run.roll("offer:asset") >= p.offer_asset_chance:
		pool = []
		for person: Dictionary in run.state.people.values():
			if person.status == NEUTRAL:
				pool.append(person)
	if pool.is_empty():
		return
	var person: Dictionary = pool[int(run.roll("offer:person") * pool.size()) % pool.size()]
	var kinds: Array = []
	for favour_id: String in run.scenario.covert.favours:
		var definition: Dictionary = run.scenario.covert.favours[favour_id]
		if definition.get("assets_only", false) and person.status != ASSET:
			continue
		if int(person.rank) > int(definition.get("max_rank", 3)):
			continue
		kinds.append(favour_id)
	if kinds.is_empty():
		return
	var kind_id: String = kinds[int(run.roll("offer:kind") * kinds.size()) % kinds.size()]
	var definition: Dictionary = run.scenario.covert.favours[kind_id]
	var target := ""
	if definition.ask == "cultivate":
		var others: Array = run.scenario.institutions.keys().filter(func(id: String): return id != person.institution)
		target = others[int(run.roll("offer:target") * others.size()) % others.size()]
	var amount := int(definition.get("amount", 0))
	var text: String = definition.text
	var body := text % [person.name, amount] if definition.ask == "pay" \
		else text % [person.name, run.institution_name(target)] if definition.ask == "cultivate" \
		else text % person.name
	covert.offers.append({"id": "offer%d" % int(covert.next_offer), "kind": kind_id, "person": person.id,
		"institution": person.institution, "target": target, "amount": amount, "text": body,
		"expires": run.state.current_day + int(p.offer_days)})
	covert.next_offer = int(covert.next_offer) + 1
	_tell(run, person.institution, "A favour is asked: " + body)

# --- Daily steps (called by SimulationRun.advance_day) -----------------------------------------------

## Morning, after institution orders land and before incidents: resolve person orders, run plays,
## apply the calendar, seat replacements. Stress added here is public news.
static func morning(run: SimulationRun) -> void:
	ensure(run)
	var covert: Dictionary = run.state.covert
	covert.traces = {}
	for pid: String in covert.orders.keys():
		_resolve_verb(run, pid, covert.orders[pid].verb)
	covert.orders.clear()
	covert.cancelled_sheets.clear()
	_advance_plays(run)
	var today := cycle_day(run)
	for event: Dictionary in run.scenario.covert.calendar:
		if today == int(event.start) - int(params(run).calendar_notice):
			_tell(run, "", "%s begins in %d days. %s" % [event.title, int(params(run).calendar_notice), event.get("description", "")])
	for id: String in run.scenario.institutions:
		for event: Dictionary in events_at(run, id):
			if event.has("daily"):
				run.apply_effects({"institutions": {id: event.daily}}, "")
	for entry: Dictionary in covert.replacements.duplicate():
		if run.state.current_day >= int(entry.day):
			covert.replacements.erase(entry)
			if people_at(run, entry.institution).size() < int(params(run).roster_size):
				var newcomer := _new_person(run, entry.institution, int(entry.rank))
				_tell(run, entry.institution, "%s joins as %s." % [newcomer.name, newcomer.title])

## Evening, after stress and tension update and before institutions decide: asset upkeep,
## staff churn under stress, favour deadlines and new offers.
static func evening(run: SimulationRun) -> void:
	var p := params(run)
	var drip := {}
	for person: Dictionary in run.state.people.values():
		if person.status == GONE:
			continue
		_add_heat(person, -p.heat_decay)
		if person.status != ASSET:
			continue
		_set_hold(person, float(person.hold) - float(p.hold_decay.get(person.leverage, 1.0)))
		if person.hold < p.hold_lapse:
			person.status = NEUTRAL
			person.leverage = ""
			_add_heat(person, p.lapse_heat)
			_count(run, "assets_lapsed")
			_tell(run, person.institution, "%s has stopped answering your calls." % person.name)
			continue
		drip[person.institution] = float(drip.get(person.institution, 0.0)) + p.drip * int(person.rank) * person.hold / 100.0
	for id: String in drip:
		_add_stat(run, id, "influence", minf(drip[id], p.drip_cap))
	for id: String in run.scenario.institutions:
		var inst: Dictionary = run.state.institutions[id]
		var pressure: float = inst.stress / inst.strength
		if pressure <= p.reshuffle_pressure:
			continue
		var odds := minf(p.reshuffle_rate, p.reshuffle_rate * (pressure - p.reshuffle_pressure) / 0.7)
		if run.roll("reshuffle:" + id) < odds:
			var staff := people_at(run, id)
			if staff.size() > 1:
				var person: Dictionary = staff[int(run.roll("reshuffle-who:" + id) * staff.size()) % staff.size()]
				_remove(run, person, "was moved aside in a reshuffle")
	for favour: Dictionary in favours(run).duplicate():
		var definition: Dictionary = run.scenario.covert.favours[favour.kind]
		if definition.ask == "quiet":
			favour.progress = int(favour.progress) + 1 if run.state.get_currency("exposure") < float(definition.threshold) else 0
			if favour.progress >= int(definition.days):
				_complete_favour(run, favour)
				continue
		if run.state.current_day >= int(favour.deadline):
			_fail_favour(run, favour)
	run.state.covert.offers = run.state.covert.offers.filter(func(o: Dictionary): return run.state.current_day < int(o.expires))
	_generate_offer(run)

## When an institution audits, each asset inside may be caught, in proportion to its heat.
static func on_audit(run: SimulationRun, institution: String) -> void:
	if not enabled(run):
		return
	var p := params(run)
	var vigilance: float = run.state.brains.get(institution, {}).get("vigilance", 0.0)
	for person: Dictionary in assets(run, institution):
		var odds := clampf(p.catch_rate * float(person.heat) / 100.0 * (0.5 + 0.5 * vigilance), 0.0, p.catch_rate)
		if run.roll("catch:" + person.id) < odds:
			_add_stat(run, institution, "influence", -p.caught_influence * int(person.rank))
			run.change_currency("exposure", p.caught_exposure)
			_count(run, "assets_caught")
			_remove(run, person, "was caught by an internal audit")

## Planning models see dossiers, never undiscovered secrets.
static func scrub_for_player(people: Dictionary) -> void:
	for person: Dictionary in people.values():
		person.secrets = person.secrets.filter(func(s: Dictionary): return s.known)

static func _count(run: SimulationRun, key: String) -> void:
	var stats: Dictionary = run.state.covert.get("stats", {})
	stats[key] = int(stats.get(key, 0)) + 1
	run.state.covert.stats = stats

static func _tell(run: SimulationRun, institution: String, message: String) -> void:
	run.report(message)
	run._record_dispatch("covert", institution, run.institution_name(institution) if run.scenario.institutions.has(institution) else "Network", message)
