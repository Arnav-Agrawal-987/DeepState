extends SceneTree
## Checks that institution brains are local and selfish.
## godot --headless --path . --script tools/verify_locality.gd
##
## 1. Observation invariance: changing anything outside an institution's LocalObservation (player
##    resources and orders, other brains, its own true infiltration, distant links) changes neither
##    its observation nor its decision.
## 2. Purity: the brain module has no route to the run, the player or other institutions.
## 3. Write confinement: an institution's action changes only itself, its own brain, links it is an
##    endpoint of (strengthening needs the partner's consent), neighbours' inboxes and the public log.
## 4. Planning fork: a player's model never contains an institution's private beliefs.
## 5. Determinism: the same seed and policy replay the same run. Static brains never learn.

var failures := 0

func _initialize() -> void:
	var scenario := ScenarioDefinition.load_id("novara")
	var run := _played(scenario, "spammer", 11, 14)
	_verify_observation_invariance(run)
	_verify_purity()
	_verify_write_confinement(scenario)
	_verify_planning_fork(run)
	_verify_determinism(scenario)
	print("Locality verification failures: ", failures)
	quit(1 if failures else 0)

func _played(scenario: ScenarioDefinition, policy: String, seed_value: int, days: int) -> SimulationRun:
	var run := SimulationRun.new(scenario, null, seed_value)
	var bot := SimulationBot.new(policy, seed_value)
	while run.state.current_day < days and not run.is_finished():
		SimulationBot.apply_orders(run, bot.choose_orders(run))
		run.advance_day()
		if not run.state.active_crisis.is_empty():
			run.resolve_crisis(bot.choose_response(run))
	_check(run.state.current_day >= 8, "The locality fixture should run for at least a week.")
	return run

func _verify_observation_invariance(run: SimulationRun) -> void:
	for id: String in run.scenario.institutions:
		var params := run.scenario.brain_params(id)
		var before_obs := run.local_observation(id)
		var before_decision := InstitutionBrain.decide(run.state.brains[id].duplicate(true), before_obs, params, 0.37)
		var saved := run.state.duplicate(true) as RegionSaveState
		# Everything below is outside what this institution may know.
		run.state.currencies = {"cash": 12345.0, "bandwidth": 1.0, "exposure": run.state.get_currency("exposure")}
		run.state.covert.orders = {}
		for person: Dictionary in run.state.people.values():
			person.heat = 42.0
		run.state.orders = {SimulationRun.NETWORK: "lay_low"}
		run.state.global_tension = 3.0
		run.state.institutions[id].influence = 100.0 - run.state.institutions[id].influence
		for other: String in run.state.brains:
			if other == id:
				continue
			var brain: Dictionary = run.state.brains[other]
			brain.suspected = 77.0
			brain.budget = 1.0
			brain.vigilance = 0.9
			brain.audit_calibration = 3.3
			run.state.institutions[other].influence = 5.0
		for source: String in run.state.dependency_graph:
			for target: String in run.state.dependency_graph[source].keys():
				if source != id and target != id:
					run.state.dependency_graph[source][target] = 0.99
		var after_obs := run.local_observation(id)
		var after_decision := InstitutionBrain.decide(run.state.brains[id].duplicate(true), after_obs, params, 0.37)
		_check(after_obs == before_obs, "%s's observation changed with hidden state." % id)
		_check(after_decision.action == before_decision.action and after_decision.partner == before_decision.partner,
			"%s's decision changed with hidden state." % id)
		run.state = saved

func _verify_purity() -> void:
	var source := ""
	for line in FileAccess.get_file_as_string("res://src/simulation/institution_brain.gd").split("
"):
		var code := line.split("#")[0]
		source += code + "
"
	for forbidden in ["SimulationRun", "RegionSaveState", "ScenarioDefinition", "state.", "currencies", "orders",
			"get_tree", "Engine.", "load(", "preload("]:
		_check(not source.contains(forbidden), "The brain module must not reference '%s'." % forbidden)
	_check(not source.contains("influence"), "The brain module must not read true infiltration.")

func _verify_write_confinement(scenario: ScenarioDefinition) -> void:
	for action: String in InstitutionBrain.ACTIONS:
		for id: String in scenario.institutions:
			var run := _played(scenario, "rotator", 5, 9)
			run.state.brains[id].budget = 80.0
			var obs := {}
			for other: String in scenario.institutions:
				obs[other] = run.local_observation(other)
			var partner := InstitutionBrain.partner_for(action, run.state.brains[id], obs[id])
			if action in ["distance", "rely"] and partner.is_empty():
				continue
			var consent := true
			if action == "rely":
				consent = InstitutionBrain.consents(run.state.brains[partner], obs[partner], scenario.brain_params(partner), id)
			var before := run.state.duplicate(true) as RegionSaveState
			var decision := {"action": action, "partner": partner, "context": "calm/low", "utility": 0.0, "planned": 0.0}
			run._settle_brain_action(id, decision, {}, obs)
			_compare_writes(before, run.state, id, action, consent)

func _compare_writes(before: RegionSaveState, after: RegionSaveState, id: String, action: String, consent: bool) -> void:
	var label := "%s by %s" % [action, id]
	_check(before.currencies == after.currencies and before.orders == after.orders
		and is_equal_approx(before.global_tension, after.global_tension), label + " touched global player state.")
	for other: String in before.institutions:
		if other != id:
			_check(before.institutions[other] == after.institutions[other], label + " changed " + other + ".")
	for other: String in before.brains:
		if other == id:
			continue
		var a: Dictionary = before.brains[other].duplicate(true)
		var b: Dictionary = after.brains[other].duplicate(true)
		a.erase("inbox")
		b.erase("inbox")
		_check(a == b, label + " changed %s's private brain." % other)
		if action != "warn":
			_check(before.brains[other].inbox == after.brains[other].inbox, label + " sent an unexpected message.")
	for source: String in after.dependency_graph:
		for target: String in after.dependency_graph[source]:
			var old: float = before.dependency_graph.get(source, {}).get(target, 0.0)
			var new: float = after.dependency_graph[source][target]
			if is_equal_approx(old, new):
				continue
			_check(source == id or target == id, label + " changed a link it is not part of.")
			if new > old:
				_check(action == "rely" and consent, label + " strengthened a link without consent.")
	for source: String in before.dependency_graph:
		for target: String in before.dependency_graph[source]:
			if not after.dependency_graph.get(source, {}).has(target):
				_check(source == id or target == id, label + " removed a link it is not part of.")

func _verify_planning_fork(run: SimulationRun) -> void:
	var model_a := run.player_planning_fork()
	var altered := run.fork()
	for brain: Dictionary in altered.state.brains.values():
		brain.suspected = 91.0
		brain.budget = 3.0
		brain.audit_calibration = 2.5
		brain.q["contact/low"]["audit"] = 9.0
		brain.threat.contact = 1.7
	var model_b := altered.player_planning_fork()
	_check(model_a.state.brains == model_b.state.brains,
		"A player's planning model must not depend on private brain state.")
	_check(model_a.state.rng_seed != run.state.rng_seed, "A player's planning model must not know the run's seed.")

func _verify_determinism(scenario: ScenarioDefinition) -> void:
	var first := _played(scenario, "reader", 21, 30)
	var second := _played(scenario, "reader", 21, 30)
	_check(first.state.brains == second.state.brains and first.state.institutions == second.state.institutions
		and first.state.dependency_graph == second.state.dependency_graph, "The same seed must replay the same run.")
	var other := _played(scenario, "reader", 22, 30)
	_check(other.state.institutions != first.state.institutions, "Different seeds should produce different runs.")
	scenario.override_adaptive("static", {})
	var frozen := _played(scenario, "spammer", 21, 30)
	scenario.override_adaptive("on", {})
	for brain: Dictionary in frozen.state.brains.values():
		_check(brain.q == InstitutionBrain.empty_values() and brain.audit_calibration == 1.0 and brain.consent_rate.is_empty(),
			"Static brains must not learn.")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
