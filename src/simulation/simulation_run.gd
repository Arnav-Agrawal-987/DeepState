extends RefCounted
## Applies the same turn rules to every scenario and every player.
class_name SimulationRun

# Keep the established location so existing Novara runs can still be continued.
const SAVE_PATH := "user://novara_run.tres"
const NETWORK := ""

var scenario: ScenarioDefinition
var state: RegionSaveState
var tuning: Dictionary
## Diagnostics for benchmarks. Not saved and not copied into forks.
var telemetry := {"influence_gain": [], "purge": [], "actions": {}, "refused": 0}
## What each institution could know about today's update, kept for its observation.
var _day_context: Dictionary = {}

func _init(definition: ScenarioDefinition, saved: RegionSaveState = null, seed_value: int = -1) -> void:
	scenario = definition
	tuning = scenario.tuning
	if saved:
		state = saved
		for id: String in state.orders.keys():
			if id != NETWORK and operation_is_network(state.orders[id]):
				state.orders[NETWORK] = state.orders[id]
				state.orders.erase(id)
		_initialize_policies()
		_initialize_brains()
		CovertLayer.ensure(self)
		Plot.ensure(self)
		return

	state = RegionSaveState.new()
	state.rng_seed = seed_value if seed_value >= 0 else randi()
	state.region_id = scenario.id
	state.dependency_graph = scenario.dependencies.duplicate(true)
	for currency in ScenarioDefinition.CURRENCIES:
		state.currencies[currency] = scenario.currencies[currency].initial
	for id: String in scenario.institutions:
		state.institutions[id] = scenario.institutions[id].duplicate()
	_initialize_policies()
	_initialize_brains()
	CovertLayer.ensure(self)
	report(scenario.intro)
	_publish({"article": scenario.opening_article}, "")
	Plot.ensure(self)

func _initialize_brains() -> void:
	if not scenario.brains_active():
		return
	for id: String in scenario.institutions:
		if not state.brains.has(id):
			state.brains[id] = InstitutionBrain.new_state(neighbors(id), scenario.brain_params(id))

func brains_active() -> bool:
	return scenario.brains_active() and not state.brains.is_empty()

## A uniform draw in [0, 1) that depends only on the run seed, the day and the purpose.
func roll(purpose: String) -> float:
	var generator := RandomNumberGenerator.new()
	generator.seed = hash([state.rng_seed, state.current_day, purpose])
	return generator.randf()

func gaussian(purpose: String) -> float:
	var generator := RandomNumberGenerator.new()
	generator.seed = hash([state.rng_seed, state.current_day, purpose])
	return generator.randfn(0.0, 1.0)

## Directed links into an institution: source -> weight.
func incoming(id: String) -> Dictionary:
	var result := {}
	for source: String in state.dependency_graph:
		if state.dependency_graph[source].has(id):
			result[source] = state.dependency_graph[source][id]
	return result

func neighbors(id: String) -> Array:
	var result: Array = incoming(id).keys()
	for target: String in state.dependency_graph.get(id, {}):
		if target not in result:
			result.append(target)
	return result

func _initialize_policies() -> void:
	for id: String in scenario.institution_policies:
		if state.institution_policies.has(id):
			continue
		var handled := {}
		for signal_id: String in scenario.public_signals:
			var legacy_fact: String = scenario.public_signals[signal_id].get("legacy_handled_fact", "")
			if state.facts.has(legacy_fact):
				handled[signal_id] = state.facts[legacy_fact]
		state.institution_policies[id] = {"budget": scenario.institution_policies[id].budget, "handled": handled}

func fork() -> SimulationRun:
	return SimulationRun.new(scenario, state.duplicate(true) as RegionSaveState)

func player_planning_fork() -> SimulationRun:
	var model := fork()
	# Announced responses are public. Reserve levels are estimates based on the costliest possible move.
	for id: String in scenario.institution_policies:
		var estimated_budget := 0.0
		for response: Dictionary in scenario.institution_policies[id].responses.values():
			estimated_budget = maxf(estimated_budget, response.cost)
		model.state.institution_policies[id].budget = estimated_budget
	# Brains are private. A planner knows the rules and what institutions did in public, nothing more.
	model.state.rng_seed = hash([state.rng_seed, "player model"])
	for id: String in model.state.brains:
		var estimate := public_brain_estimate(id)
		var brain := InstitutionBrain.new_state(model.neighbors(id), scenario.brain_params(id))
		brain.vigilance = estimate.vigilance
		brain.lock_days = estimate.lock_days
		model.state.brains[id] = brain
	# Dossiers are public to the player; secrets are known only once dug up.
	CovertLayer.scrub_for_player(model.state.people)
	return model

## What anyone can reconstruct about an institution's posture from its public actions.
func public_brain_estimate(id: String) -> Dictionary:
	var params := scenario.brain_params(id)
	var actions_by_day := {}
	for entry: Dictionary in state.public_log:
		if entry.institution == id:
			actions_by_day[int(entry.day)] = actions_by_day.get(int(entry.day), []) + [entry.action]
	var vigilance := 0.0
	var lock_days := 0
	for day in range(2, state.current_day + 1):
		vigilance = maxf(0.0, vigilance - params.vigilance_decay)
		lock_days = maxi(0, lock_days - 1)
		for action: String in actions_by_day.get(day, []):
			match action:
				"vigilance_up":
					vigilance = minf(1.0, vigilance + params.vigilance_step)
				"vigilance_down":
					vigilance = maxf(0.0, vigilance - params.vigilance_step)
				"lock_treasury":
					lock_days = int(params.lock_days)
	return {"vigilance": vigilance, "lock_days": lock_days}

func legal_orders() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in scenario.institutions:
		for key: String in scenario.operations:
			if order_problem(id, key).is_empty():
				result.append({"institution": id, "operation": key})
	for key: String in network_operations():
		if order_problem(NETWORK, key).is_empty():
			result.append({"institution": NETWORK, "operation": key})
	return result

func operation_is_network(key: String) -> bool:
	return scenario.operations.get(key, {}).get("scope", "institution") == "network"

func network_operations() -> Array[String]:
	var result: Array[String] = []
	for key: String in scenario.operations:
		if operation_is_network(key):
			result.append(key)
	return result

func legal_responses() -> Array[int]:
	var result: Array[int] = []
	if state.active_crisis.is_empty() or state.is_lost or state.case_closed:
		return result
	var choices := crisis_choices()
	for index in choices.size():
		if crisis_problem(choices[index]).is_empty():
			result.append(index)
	return result

func save_run() -> Error:
	return ResourceSaver.save(state, SAVE_PATH)

static func read_save() -> RegionSaveState:
	if not FileAccess.file_exists(SAVE_PATH):
		return null
	var saved := ResourceLoader.load(SAVE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as RegionSaveState
	if not saved:
		return null
	var definition := ScenarioDefinition.load_id(saved.region_id)
	if not definition or not _save_matches_scenario(saved, definition):
		push_error("Save references scenario content that is no longer available.")
		return null
	return saved

static func _save_matches_scenario(saved: RegionSaveState, definition: ScenarioDefinition) -> bool:
	if saved.institutions.size() != definition.institutions.size():
		return false
	for id in saved.institutions:
		if not definition.institutions.has(id):
			return false
	for id in saved.orders:
		if not definition.operations.has(saved.orders[id]):
			return false
		var network: bool = definition.operations[saved.orders[id]].get("scope", "institution") == "network"
		if (id == NETWORK and not network) or (id != NETWORK and not definition.institutions.has(id)):
			return false
	return saved.active_crisis.is_empty() or (
		definition.crises.has(saved.active_crisis.get("node"))
		and definition.institutions.has(saved.active_crisis.get("epicenter"))
	)

func report(message: String) -> void:
	state.run_history.push_front("Day %d | %s" % [state.current_day, message])
	if state.run_history.size() > 24:
		state.run_history.pop_back()

func _record_dispatch(kind: String, source: String, title: String, body: String) -> void:
	state.dispatches.append({"kind": kind, "day": state.current_day, "source": source, "title": title, "body": body})
	if state.dispatches.size() > 100:
		state.dispatches.pop_front()

func _publish(entry: Dictionary, source: String) -> void:
	var article: Dictionary = entry.get("article", {})
	if not article.is_empty():
		_record_dispatch("press", source, article.title, article.body)
		if article.has("tip"):
			state.dispatches.back()["tip"] = article.tip

func is_planning() -> bool:
	return state.active_crisis.is_empty() and not is_finished()

func is_finished() -> bool:
	return state.is_lost or state.case_closed

func order_problem(id: String, key: String) -> String:
	if not is_planning():
		return "Resolve the crisis first."
	if not scenario.operations.has(key) or (id != NETWORK and not state.institutions.has(id)):
		return "Unknown operation."
	if operation_is_network(key) != (id == NETWORK):
		return "This operation needs a different scope."
	if state.orders.has(id):
		return "A network operation is already scheduled." if id == NETWORK else "This institution already has an operation scheduled."
	var operation: Dictionary = scenario.operations[key]
	if operation.get("target", id) != id:
		return "Available at %s." % institution_name(operation.target)
	if state.current_day > operation.get("last_day", INF):
		return "The window for this operation closed on day %d." % int(operation.last_day)
	if operation.get("once_per_day", false) and key in state.orders.values():
		return "This operation is already scheduled for today."
	var condition := condition_problem(operation)
	if not condition.is_empty():
		return condition
	var problem := minimum_problem(id, operation.get("minimum_target_stats", {}))
	if not problem.is_empty():
		return problem
	return cost_problem(operation.get("cost", {}))

func minimum_problem(id: String, minimums: Dictionary) -> String:
	for stat: String in minimums:
		if state.institutions[id][stat] < minimums[stat]:
			return "Requires %.0f %s at %s." % [minimums[stat], stat, institution_name(id)]
	return ""

func meets_minimums(minimums: Dictionary) -> bool:
	for id: String in minimums:
		if not minimum_problem(id, minimums[id]).is_empty():
			return false
	return true

func condition_problem(entry: Dictionary) -> String:
	for fact: String in entry.get("requires_facts", {}):
		var required: bool = entry.requires_facts[fact]
		if state.facts.has(fact) != required:
			return "Requires: %s" % scenario.fact_labels[fact] if required else "Blocked by: %s" % scenario.fact_labels[fact]
	for id: String in entry.get("minimum_stats", {}):
		var problem := minimum_problem(id, entry.minimum_stats[id])
		if not problem.is_empty():
			return problem
	for chapter_id: String in entry.get("requires_chapters", []):
		if chapter_id not in state.plot.get("done", []):
			return "Requires the chapter: %s." % Plot.chapter_title(self, chapter_id)
	for id: String in entry.get("requires_assets", {}):
		if not CovertLayer.has_asset(self, id, int(entry.requires_assets[id])):
			return "Requires an asset of rank %d at %s." % [int(entry.requires_assets[id]), institution_name(id)]
	return ""

func queue_order(id: String, key: String) -> bool:
	if not order_problem(id, key).is_empty():
		return false
	pay(scenario.operations[key].get("cost", {}))
	state.orders[id] = key
	return true

func cancel_order(id: String) -> void:
	if not is_planning() or not state.orders.has(id):
		return
	var action: Dictionary = scenario.operations[state.orders[id]]
	for currency in ["cash", "bandwidth"]:
		change_currency(currency, action.get("cost", {}).get(currency, 0.0))
	state.orders.erase(id)
	state.order_fieldwork.erase(id)

func cost_problem(cost: Dictionary) -> String:
	if state.get_currency("cash") < cost.get("cash", 0.0):
		return "Insufficient cash."
	if state.get_currency("bandwidth") < cost.get("bandwidth", 0.0):
		return "Insufficient bandwidth."
	return ""

func pay(cost: Dictionary) -> void:
	for currency in ["cash", "bandwidth"]:
		change_currency(currency, -cost.get(currency, 0.0))

func change_currency(currency: String, delta: float) -> void:
	state.set_currency(currency, state.get_currency(currency) + delta, scenario.currencies[currency].max)

func apply_effects(effects: Dictionary, target: String) -> void:
	for fact: String in effects.get("facts", []):
		if not state.facts.has(fact):
			state.facts[fact] = state.current_day
	for source: String in effects.get("dependencies", {}):
		var outgoing: Dictionary = state.dependency_graph.get(source, {})
		for partner: String in effects.dependencies[source]:
			var weight := clampf(outgoing.get(partner, 0.0) + effects.dependencies[source][partner], 0.0, 1.0)
			if weight == 0.0:
				outgoing.erase(partner)
			else:
				outgoing[partner] = weight
		state.dependency_graph[source] = outgoing
	var global_effects: Dictionary = effects.get("global", {})
	for currency in ScenarioDefinition.CURRENCIES:
		if global_effects.has(currency):
			change_currency(currency, global_effects[currency])
	state.global_tension = clampf(state.global_tension + global_effects.get("tension", 0.0), 0.0, tuning.tension_max)
	var shared: Dictionary = effects.get("all", {})
	var targeted: Dictionary = effects.get("target", {})
	var institutions: Dictionary = effects.get("institutions", {})
	for id: String in state.institutions:
		var specific: Dictionary = institutions.get(id, {})
		var local: Dictionary = targeted if id == target else {}
		var inst: Dictionary = state.institutions[id]
		inst.strength = clampf(inst.strength + shared.get("strength", 0.0)
			+ specific.get("strength", 0.0) + local.get("strength", 0.0), 25.0, 150.0)
		for stat in ["stress", "capacity", "influence"]:
			var change: float = shared.get(stat, 0.0) + specific.get(stat, 0.0) + local.get(stat, 0.0)
			var limit: float = inst.strength * tuning.stress_ceiling_ratio if stat == "stress" else 100.0
			inst[stat] = clampf(inst[stat] + change, 0.0, limit)

func advance_day() -> bool:
	if not is_planning():
		return false
	state.previous_readings = state.institutions.duplicate(true)
	state.current_day += 1
	var brains := brains_active()
	# Each institution remembers how stressed it was last night.
	var previous := {}
	for id: String in state.institutions:
		previous[id] = state.institutions[id].stress
	var targeted := {}
	for id: String in state.orders:
		var key: String = state.orders[id]
		var operation: Dictionary = scenario.operations[key]
		apply_effects(_order_effects(id, operation) if brains else operation.get("effects", {}), id)
		var extra := Fieldwork.benefit(state.order_fieldwork.get(id, {}), "cash")
		if extra > 0:
			change_currency("cash", extra)
			report("Balanced counterfoils brought in an extra $%d." % int(extra))
		if id != NETWORK:
			targeted[id] = key
			CovertLayer.on_operation(self, id, key)
		var actor := "Network" if id == NETWORK else institution_name(id)
		report("%s — %s." % [actor, operation.title])
		_publish(operation, id)
	state.orders.clear()
	state.order_fieldwork.clear()
	# Person orders, plays and the calendar. Stress they add is public news to the institutions.
	var public_stress := {}
	var covert := CovertLayer.enabled(self)
	if covert:
		var before_covert := {}
		for id: String in state.institutions:
			before_covert[id] = state.institutions[id].stress
		CovertLayer.morning(self)
		for id: String in state.institutions:
			public_stress[id] = state.institutions[id].stress - before_covert[id]
	change_currency("cash", tuning.daily_cash)
	change_currency("bandwidth", tuning.daily_bandwidth)
	change_currency("exposure", -tuning.daily_exposure_decay)

	var incident := incident_for_day(state.current_day)
	var incident_stress := {}
	if not incident.is_empty():
		var effects: Dictionary = incident.get("effects", {})
		var noise: float = scenario.adaptive.get("incident_noise", 0.0) if scenario.adaptive.get("enabled", false) else 0.0
		if noise > 0.0:
			effects = _scaled_stress(effects, 1.0 + noise * (2.0 * roll("incident") - 1.0))
		var before := {}
		for id: String in state.institutions:
			before[id] = state.institutions[id].stress
		apply_effects(effects, incident.target)
		# The news is public: every institution knows what the incident did to it.
		for id: String in state.institutions:
			incident_stress[id] = state.institutions[id].stress - before[id]
		report(incident.headline)
		if incident.has("article"):
			_publish(incident, incident.target)
		else:
			_record_dispatch("press", incident.target, incident.headline, "")
	for id: String in public_stress:
		incident_stress[id] = incident_stress.get(id, 0.0) + public_stress[id]

	# Read every source before updating any target so cycles cannot multiply a day's shock.
	var snapshot := {}
	for id: String in state.institutions:
		var inst: Dictionary = state.institutions[id]
		snapshot[id] = {"stress": inst.stress, "capacity": inst.capacity, "pressure": inst.stress / inst.strength}
	var spillover: Dictionary = {}
	var support: Dictionary = {}
	for source: String in state.dependency_graph:
		var stress: float = state.institutions[source].stress
		for target: String in state.dependency_graph[source]:
			var weight: float = state.dependency_graph[source][target]
			spillover[target] = spillover.get(target, 0.0) + stress * weight * tuning.stress_spillover
			if brains:
				# Calm partners lend spare capacity to the institutions that depend on them.
				support[target] = support.get(target, 0.0) + weight * snapshot[source].capacity / 100.0 \
					* maxf(0.0, 1.0 - snapshot[source].pressure) * scenario.brain_params(target).support_rate

	var pressure := 0.0
	for id: String in state.institutions:
		var inst: Dictionary = state.institutions[id]
		inst.stress = clampf(inst.stress * tuning.stress_retention + tuning.stress_baseline - inst.capacity * tuning.capacity_relief
			+ spillover.get(id, 0.0) - support.get(id, 0.0), 0.0, inst.strength * tuning.stress_ceiling_ratio)
		pressure += inst.stress / inst.strength
		# Under public scrutiny, concentrated positions erode fastest.
		if state.get_currency("exposure") >= tuning.scrutiny_threshold:
			inst.influence = maxf(0.0, inst.influence - inst.influence * tuning.scrutiny_influence_loss)
	pressure /= state.institutions.size()
	state.global_tension = minf(tuning.tension_max, state.global_tension + tuning.daily_tension
		+ tuning.pressure_tension * pressure + minf(state.crises_survived, tuning.crisis_tension_cap) * tuning.crisis_tension_step)
	if covert:
		CovertLayer.evening(self)
	if brains:
		_update_institution_upkeep()
		_day_context = {"previous": previous, "incident": incident_stress, "snapshot": snapshot}
		_process_brains(targeted)
	_process_institution_decisions()
	_process_reactions()
	Plot.evening(self)
	if is_finished() or not state.active_crisis.is_empty():
		return true
	if not scenario.hearing.is_empty() and state.current_day >= scenario.hearing.day:
		_open_response(scenario.hearing.crisis, scenario.hearing.institution)
	elif scenario.hearing.is_empty() and state.global_tension >= tuning.tension_limit:
		open_crisis()
	return true

## Scales the stress parts of an effect, for incident severity noise.
func _scaled_stress(effects: Dictionary, factor: float) -> Dictionary:
	var result := effects.duplicate(true)
	for scope in ["target", "all"]:
		if result.has(scope) and result[scope].has("stress"):
			result[scope].stress *= factor
	for id: String in result.get("institutions", {}):
		if result.institutions[id].has("stress"):
			result.institutions[id].stress *= factor
	return result

## An operation's effects as the targeted institution's own posture lets them land.
func _order_effects(id: String, operation: Dictionary) -> Dictionary:
	var effects: Dictionary = operation.get("effects", {})
	if id == NETWORK or not state.brains.has(id):
		return effects
	effects = effects.duplicate(true)
	var brain: Dictionary = state.brains[id]
	var params := scenario.brain_params(id)
	var local: Dictionary = effects.get("target", {})
	if local.get("influence", 0.0) > 0.0:
		# Vigilant staff turn approaches away.
		local.influence *= 1.0 - params.vigilance_block * brain.vigilance
		telemetry.influence_gain.append({"day": state.current_day, "institution": id, "amount": local.influence})
	var global_effects: Dictionary = effects.get("global", {})
	if global_effects.get("cash", 0.0) > 0.0:
		# Favours are paid from the institution's own funds unless its treasury is locked.
		var factor: float = params.lock_yield if brain.lock_days > 0 else 1.0
		global_effects.cash *= factor
		brain.budget = maxf(0.0, brain.budget - params.drain_amount * factor)
	return effects

func _update_institution_upkeep() -> void:
	var levels := {}
	for id: String in state.institutions:
		levels[id] = state.institutions[id].influence
	for id: String in state.institutions:
		var inst: Dictionary = state.institutions[id]
		var params := scenario.brain_params(id)
		var base: float = scenario.institutions[id].capacity
		var recovery: float = clampf(base - inst.capacity, -params.capacity_recovery, params.capacity_recovery)
		inst.capacity = clampf(inst.capacity + recovery - state.brains[id].vigilance * params.vigilance_upkeep, 0.0, 100.0)
	# Contacts spread along dependencies into institutions that are not watching.
	for source: String in state.dependency_graph:
		for target: String in state.dependency_graph[source]:
			var gap: float = levels[source] - levels[target]
			if gap <= 0.0:
				continue
			var params := scenario.brain_params(target)
			var inst: Dictionary = state.institutions[target]
			inst.influence = minf(100.0, inst.influence + params.influence_diffusion * state.dependency_graph[source][target]
				* gap * (1.0 - params.vigilance_block * state.brains[target].vigilance))

## Everything one institution may know when it decides. Nothing about the player or other brains.
func local_observation(id: String) -> Dictionary:
	var inst: Dictionary = state.institutions[id]
	var params := scenario.brain_params(id)
	var snapshot: Dictionary = _day_context.get("snapshot", {})
	var nearby := {}
	for other: String in neighbors(id):
		var partner: Dictionary = state.institutions[other]
		nearby[other] = snapshot.get(other, {"stress": partner.stress, "capacity": partner.capacity,
			"pressure": partner.stress / partner.strength}).duplicate()
	var noise: float = params.observation_noise
	return {
		"day": state.current_day,
		"stress": inst.stress,
		"strength": inst.strength,
		"capacity": snapshot.get(id, inst).capacity,
		"base_capacity": scenario.institutions[id].capacity,
		"pressure": inst.stress / inst.strength,
		"previous_stress": _day_context.get("previous", {}).get(id, inst.stress),
		"incident_stress": _day_context.get("incident", {}).get(id, 0.0),
		"incoming": incoming(id),
		"outgoing": state.dependency_graph.get(id, {}).duplicate(),
		"neighbors": nearby,
		"rules": {
			"stress_retention": tuning.stress_retention, "stress_baseline": tuning.stress_baseline,
			"capacity_relief": tuning.capacity_relief, "stress_spillover": tuning.stress_spillover,
			"stress_ceiling_ratio": tuning.stress_ceiling_ratio, "support_rate": params.support_rate,
		},
		"noise": {"stress": gaussian("stress:" + id) * noise, "budget": gaussian("budget:" + id) * noise},
		# Public: how exposed the network is in the press. Local: traces on its own staff today.
		"exposure": state.get_currency("exposure"),
		"traces": state.covert.get("traces", {}).get(id, {}).duplicate(),
		"no_audit": CovertLayer.no_audit(self, id),
	}

func _process_brains(targeted: Dictionary) -> void:
	var learning: bool = scenario.adaptive.mode == "on"
	var observations := {}
	var decisions := {}
	for id: String in scenario.institutions:
		var params := scenario.brain_params(id)
		var brain: Dictionary = state.brains[id]
		var obs := local_observation(id)
		InstitutionBrain.observe(brain, obs, params, learning)
		InstitutionBrain.learn(brain, obs, params, learning)
		var decision := InstitutionBrain.decide(brain, obs, params, roll("decide:" + id), learning)
		# Deeply captured staff quietly decline to move against their handlers.
		var captured: float = params.capture_strength * maxf(0.0, state.institutions[id].influence
			- params.capture_threshold) / maxf(1.0, 100.0 - params.capture_threshold)
		if decision.action in InstitutionBrain.COUNTER_ACTIONS and roll("capture:" + id) < captured:
			decision.action = "vigilance_down" if brain.vigilance > 0.0 else "hold"
			decision.partner = ""
			decision.planned = 0.0
		observations[id] = obs
		decisions[id] = decision
	# Settle only after every institution has committed.
	for id: String in decisions:
		_settle_brain_action(id, decisions[id], targeted, observations)

const BRAIN_HEADLINES := {
	"audit": "%s opens an internal audit of its staff.",
	"vigilance_up": "%s tightens vetting of outside contacts.",
	"lock_treasury": "%s freezes discretionary spending.",
	"distance": "%s reviews its external commitments.",
	"rely": "%s revises its operating arrangements.",
}

func _settle_brain_action(id: String, decision: Dictionary, targeted: Dictionary, observations: Dictionary) -> void:
	var params := scenario.brain_params(id)
	var learning: bool = scenario.adaptive.mode == "on"
	var brain: Dictionary = state.brains[id]
	var inst: Dictionary = state.institutions[id]
	var action: String = decision.action
	var partner: String = decision.partner
	brain.budget = maxf(0.0, brain.budget - params.costs[action])
	match action:
		"recover":
			inst.stress = maxf(0.0, inst.stress - params.recover_stress)
		"harden":
			inst.strength = minf(150.0, inst.strength + params.harden_strength)
		"vigilance_up":
			brain.vigilance = minf(1.0, brain.vigilance + InstitutionBrain.vigilance_step(brain, params))
		"vigilance_down":
			brain.vigilance = maxf(0.0, brain.vigilance - InstitutionBrain.vigilance_step(brain, params))
		"audit":
			var purge: float = inst.influence * params.audit_power * (0.3 + 0.7 * brain.vigilance)
			var key: String = targeted.get(id, "")
			if not key.is_empty() and scenario.operations[key].get("effects", {}).get("target", {}).get("influence", 0.0) > 0.0:
				purge *= params.caught_multiplier
			purge = minf(purge, inst.influence)
			inst.influence -= purge
			inst.stress = minf(inst.strength * tuning.stress_ceiling_ratio, inst.stress + params.audit_stress)
			InstitutionBrain.after_audit(brain, purge + gaussian("audit:" + id) * params.observation_noise, params, learning)
			telemetry.purge.append({"day": state.current_day, "institution": id, "amount": purge})
			CovertLayer.on_audit(self, id)
		"lock_treasury":
			brain.lock_days = int(params.lock_days)
			inst.capacity = maxf(0.0, inst.capacity - params.lock_capacity)
		"distance":
			var weight: float = state.dependency_graph[partner][id] - params.distance_step
			if weight < 0.05:
				state.dependency_graph[partner].erase(id)
			else:
				state.dependency_graph[partner][id] = weight
		"rely":
			var accepted := InstitutionBrain.consents(state.brains[partner], observations[partner],
				scenario.brain_params(partner), id)
			InstitutionBrain.after_request(brain, partner, accepted, params, learning)
			if accepted:
				var links: Dictionary = state.dependency_graph.get(partner, {})
				links[id] = minf(1.0, links.get(id, 0.0) + params.rely_step)
				state.dependency_graph[partner] = links
			else:
				telemetry.refused += 1
				action = "rely_refused"
		"warn":
			for other: String in observations[id].neighbors:
				state.brains[other].inbox.append({"from": id, "suspected": brain.suspected})
	brain.expected_budget = brain.budget
	InstitutionBrain.remember(brain, decision, state.current_day)
	telemetry.actions[action] = telemetry.actions.get(action, 0) + 1
	if action != "hold":
		state.public_log.append({"day": state.current_day, "institution": id, "action": action, "partner": partner})
		if state.public_log.size() > 1500:
			state.public_log.pop_front()
	if BRAIN_HEADLINES.has(action):
		var statement: String = BRAIN_HEADLINES[action] % institution_name(id)
		report(statement)
		_record_dispatch("notice", id, institution_name(id), statement)


func institution_observation(id: String) -> Dictionary:
	var private_state: Dictionary = state.institution_policies[id]
	var observed := {}
	for signal_id: String in scenario.public_signals:
		var signal_data: Dictionary = scenario.public_signals[signal_id]
		if state.facts.has(signal_data.public_fact) and not private_state.handled.has(signal_id):
			observed[signal_id] = {
				"age": state.current_day - state.facts[signal_data.public_fact],
				"confidence": signal_data.confidence,
			}
	var institution: Dictionary = state.institutions[id]
	return {
		"signals": observed,
		"budget": private_state.budget,
		"pressure": institution.stress / institution.strength,
		"time_remaining": maxi(0, int(scenario.hearing.get("day", state.current_day)) - state.current_day),
	}

func _process_institution_decisions() -> void:
	var commitments := {}
	for id: String in scenario.institution_policies:
		var responses: Dictionary = scenario.institution_policies[id].responses
		var choice := InstitutionPolicy.choose(institution_observation(id), responses)
		if not choice.is_empty():
			commitments[id] = responses[choice]

	# Settle only after all institutions have committed, so actor order cannot reveal a move early.
	for id: String in commitments:
		var response: Dictionary = commitments[id]
		var private_state: Dictionary = state.institution_policies[id]
		private_state.budget -= response.cost
		private_state.handled[response.signal] = state.current_day
		apply_effects(response.get("effects", {}), id)
		report(response.headline)
		_record_dispatch("notice", id, institution_name(id), response.headline)
		_publish(response, id)

func _process_reactions() -> void:
	# A single pass in author order allows deliberate chains without repeated firing.
	for reaction: Dictionary in scenario.reactions:
		if reaction.id in state.fired_reactions or state.current_day < reaction.get("from_day", 2):
			continue
		if not condition_problem(reaction).is_empty():
			continue
		var ready := true
		for fact: String in reaction.get("days_since_facts", {}):
			if state.current_day - state.facts.get(fact, state.current_day) < reaction.days_since_facts[fact]:
				ready = false
				break
		if ready:
			state.fired_reactions.append(reaction.id)
			apply_effects(reaction.get("effects", {}), reaction.get("target", ""))
			report(reaction.headline)
			var sender: String = reaction.get("sender", reaction.get("target", ""))
			_record_dispatch("notice", sender, institution_name(sender) if scenario.institutions.has(sender) else "Field office", reaction.headline)
			_publish(reaction, sender)

func institution_name(id: String) -> String:
	return scenario.institutions[id].title

func incident_for_day(day: int) -> Dictionary:
	var interval := scenario.incident_interval
	if day < interval or day % interval != 0 or scenario.incidents.is_empty():
		return {}
	@warning_ignore("integer_division")
	var index := day / interval - 1
	return scenario.incidents[index % scenario.incidents.size()]

func epicenter() -> String:
	var highest := -1.0
	var selected := ""
	for id: String in scenario.institutions:
		var inst: Dictionary = state.institutions[id]
		var stress_ratio: float = inst.stress / inst.strength
		if brains_active():
			stress_ratio += 0.04 * roll("epicenter:" + id)
		if stress_ratio > highest:
			highest = stress_ratio
			selected = id
	return selected

func open_crisis() -> void:
	var chosen: Dictionary = scenario.crises[scenario.fallback_crisis]
	var best_threshold := -INF
	for node: Dictionary in scenario.crises.values():
		if node.get("follow_up", false):
			continue
		var threshold: float = node.get("minimum_tension", 0.0)
		if threshold <= best_threshold or threshold > state.global_tension:
			continue
		if meets_minimums(node.get("minimum_stats", {})):
			chosen = node
			best_threshold = threshold
	_open_response(chosen.id, epicenter())

func _open_response(node: String, institution: String) -> void:
	state.active_crisis = {"node": node, "epicenter": institution}
	report("%s begins at %s." % [scenario.crises[node].title, institution_name(institution)])

func crisis_node() -> Dictionary:
	return scenario.crises.get(state.active_crisis.get("node", ""), {})

func crisis_choices() -> Array:
	var node := crisis_node()
	var choices: Array = node.get("choices", []).duplicate()
	# The fallback ends a crisis, so it appears only at the last stage. Dilemmas have their own choices.
	if not ScenarioDefinition.is_intermediate(node) and not node.get("dilemma", false):
		choices.append(scenario.fallback_response)
	return choices

func crisis_problem(choice: Dictionary) -> String:
	var problem := condition_problem(choice)
	if not problem.is_empty():
		return problem
	return cost_problem(choice.get("cost", {}))

func relevance(center: String) -> float:
	var total := 0.0
	var local := 0.0
	var weights := 0.0
	for id: String in state.institutions:
		var influence: float = state.institutions[id].influence
		total += influence
		var weight: float = 1.0 if id == center else state.dependency_graph.get(center, {}).get(id, 0.0)
		local += influence * weight
		weights += weight
	var network := total / state.institutions.size()
	var foothold := local / maxf(weights, 1.0)
	return maxf(0.0, network * tuning.network_weight + foothold * tuning.local_weight
		- state.get_currency("exposure") * tuning.exposure_penalty)

func required_relevance() -> float:
	return tuning.starting_relevance_required + minf(state.crises_survived, tuning.relevance_cap) * tuning.relevance_step

## Relevance at the epicenter after this response. For a response that leads to another stage, the
## best relevance any response available at that stage would then reach.
func projected_relevance(choice: Dictionary) -> float:
	var projection := fork()
	if crisis_node().get("dilemma", false):
		projection._apply_dilemma(choice)
		return projection.relevance(projection.state.active_crisis.epicenter)
	projection.apply_response(choice)
	if not choice.has("next") or not scenario.crises.has(choice.next):
		return projection.relevance(projection.state.active_crisis.epicenter)
	projection.state.active_crisis.node = choice.next
	var best := -INF
	for index in projection.legal_responses():
		best = maxf(best, projection.projected_relevance(projection.crisis_choices()[index]))
	return best if best > -INF else projection.relevance(projection.state.active_crisis.epicenter)

## A story decision: costs and consequences, no relevance check, no tension reset.
func _apply_dilemma(choice: Dictionary) -> void:
	pay(choice.get("cost", {}))
	apply_effects(choice.get("effects", {}), state.active_crisis.epicenter)
	Plot.apply_choice(self, choice)

func apply_response(choice: Dictionary) -> Dictionary:
	var center: String = state.active_crisis.epicenter
	var outcome := scenario.outcomes.get(choice.get("outcome", ""), {}) as Dictionary
	pay(choice.get("cost", {}))
	if not choice.has("next"):
		state.global_tension = tuning.crisis_reset_tension
	apply_effects(choice.get("effects", {}), center)
	apply_effects(outcome.get("effects", {}), center)
	return outcome

func resolve_crisis(index: int) -> bool:
	if state.active_crisis.is_empty() or state.is_lost or state.case_closed:
		return false
	var choices := crisis_choices()
	if index < 0 or index >= choices.size():
		return false
	var choice: Dictionary = choices[index]
	if not crisis_problem(choice).is_empty():
		return false
	var center: String = state.active_crisis.epicenter
	var node_id: String = state.active_crisis.node
	if crisis_node().get("dilemma", false):
		_apply_dilemma(choice)
		report("%s: %s." % [crisis_node().title, choice.title])
		state.active_crisis.clear()
		return true
	var outcome := apply_response(choice)
	if choice.has("next"):
		# The crisis moves to its next stage at the same epicenter. Relevance is judged at the end.
		state.active_crisis.node = choice.next
		report("%s. %s" % [choice.title, scenario.crises[choice.next].title])
		return true
	state.active_crisis.clear()
	state.case_closed = not scenario.hearing.is_empty()
	var score := relevance(center)
	var required := required_relevance()
	var title: String = outcome.get("title", choice.title)
	if score < required:
		state.mark_lost(state.current_day - 1)
		var description: String = outcome.get("description", "")
		if choice.get("wins", false):
			# The winning outcome's text describes success; a failed attempt needs its own.
			title = "%s fails" % choice.title
			description = "You moved without the weight to carry it. Before dawn the deputies you counted on turn away, and the network is exposed."
		report("%s. %s The network lost relevance (%.1f / %.1f)." % [
			title, description, score, required])
		return true

	state.crises_survived += 1
	# Reforms displace established contacts, increasingly so as the run continues.
	var turnover := minf(tuning.turnover_base + state.crises_survived * tuning.turnover_step, tuning.turnover_cap)
	apply_effects({"all": {"influence": -turnover}}, center)
	# Institutions loosen their ties to stressed partners. Existing paths remain in play.
	for source: String in state.dependency_graph:
		for target: String in state.dependency_graph[source]:
			var partner: Dictionary = state.institutions[target]
			var ratio: float = partner.stress / partner.strength
			var weight: float = state.dependency_graph[source][target]
			state.dependency_graph[source][target] = clampf(weight + (tuning.stable_pressure - ratio) * tuning.dependency_adjustment, 0.1, 1.0)
	var consequence: String = outcome.get("description", "")
	if not state.case_closed:
		consequence += " Reforms cost %.1f influence per institution." % turnover
	report("%s. %s The network survived (%.1f / %.1f)." % [title, consequence.strip_edges(), score, required])
	Plot.on_crisis_end(self, node_id, choice)
	return true
