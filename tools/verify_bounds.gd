extends SceneTree
## Plays many seeded runs with random and skilled bots, using every kind of order, and checks every
## bound in COVERT_LAYER.md §7 after each day and each crisis step. Also rejects NaN and infinity.
## godot --headless --path . --script tools/verify_bounds.gd -- [--runs=N] [--days=N]

var failures := 0
var checks := 0
var reported := {}

func _initialize() -> void:
	var options := {"runs": 40, "days": 120}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if pair.size() == 2 and options.has(pair[0]) and pair[1].is_valid_int():
			options[pair[0]] = int(pair[1])
	var scenario := ScenarioDefinition.load_id("novara")
	for index in options.runs:
		var policy: String = ["random", "operative", "random", "spammer", "walkthrough"][index % 5]
		_play(scenario, policy, 900 + index, options.days)
	print("Bounds checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures else 0)

func _play(scenario: ScenarioDefinition, policy: String, seed_value: int, days: int) -> void:
	var run := SimulationRun.new(scenario, null, seed_value)
	var bot := SimulationBot.new(policy, seed_value)
	_verify(run, "start")
	while not run.is_finished() and run.state.current_day <= days:
		SimulationBot.apply_orders(run, bot.choose_orders(run))
		_verify(run, "after orders")
		run.advance_day()
		_verify(run, "after day")
		var steps := 0
		while not run.state.active_crisis.is_empty() and not run.is_finished() and steps < 6:
			run.resolve_crisis(bot.choose_response(run))
			_verify(run, "after crisis step")
			steps += 1
		_check(run.state.active_crisis.is_empty() or run.is_finished(), "A crisis must resolve within a few steps.")

func _verify(run: SimulationRun, moment: String) -> void:
	var tuning := run.tuning
	var where := " (%s, day %d)" % [moment, run.state.current_day]
	for currency: String in ScenarioDefinition.CURRENCIES:
		_range(run.state.get_currency(currency), 0.0, run.scenario.currencies[currency].max, currency + where)
	_range(run.state.global_tension, 0.0, tuning.tension_max, "tension" + where)
	for id: String in run.state.institutions:
		var inst: Dictionary = run.state.institutions[id]
		_range(inst.strength, 25.0, 150.0, id + ".strength" + where)
		_range(inst.stress, 0.0, inst.strength * tuning.stress_ceiling_ratio, id + ".stress" + where)
		_range(inst.influence, 0.0, 100.0, id + ".influence" + where)
		_range(inst.capacity, 0.0, 100.0, id + ".capacity" + where)
	for source: String in run.state.dependency_graph:
		for target: String in run.state.dependency_graph[source]:
			_range(run.state.dependency_graph[source][target], 0.0, 1.0, "link" + where)
	for id: String in run.state.brains:
		var brain: Dictionary = run.state.brains[id]
		var params := run.scenario.brain_params(id)
		_range(brain.vigilance, 0.0, 1.0, id + ".vigilance" + where)
		_range(brain.budget, 0.0, params.budget_max, id + ".budget" + where)
		_range(brain.suspected, 0.0, 100.0, id + ".suspected" + where)
		_range(brain.get("speed", 1.0), 1.0, InstitutionBrain.SPEED_MAX, id + ".speed" + where)
		for threat: String in brain.threat:
			_range(brain.threat[threat], 0.0, 2.0, id + ".threat" + where)
		for method: String in brain.get("methods", {}):
			_range(brain.methods[method], 0.0, 2.0, id + ".methods" + where)
			_range(brain.resist[method], 0.0, params.resist_max, id + ".resist" + where)
	if not CovertLayer.enabled(run):
		return
	var p := CovertLayer.params(run)
	var covert: Dictionary = run.state.covert
	_check(covert.orders.size() <= int(p.agent_slots), "Too many person orders" + where)
	_check(covert.plays.size() <= int(p.max_plays), "Too many plays" + where)
	_check(covert.offers.size() <= int(p.max_offers), "Too many offers" + where)
	_check(covert.favours.size() <= int(p.max_favours), "Too many favours" + where)
	for id: String in run.scenario.institutions:
		var staff := CovertLayer.people_at(run, id).size()
		_check(staff <= int(p.roster_size) and staff >= int(p.roster_size) - 2,
			"%s has %d people%s" % [id, staff, where])
		var heads := CovertLayer.people_at(run, id).filter(func(person: Dictionary): return int(person.rank) == 3).size()
		_check(heads <= 1, "%s has %d people of rank 3%s" % [id, heads, where])
	for person: Dictionary in run.state.people.values():
		_range(person.hold, 0.0, 100.0, "hold" + where)
		_range(person.heat, 0.0, 100.0, "heat" + where)
		_check(int(person.rank) >= 1 and int(person.rank) <= 3, "rank out of range" + where)
		_check(person.status in [CovertLayer.ASSET, CovertLayer.NEUTRAL, CovertLayer.GONE], "bad status" + where)
		if person.status == CovertLayer.GONE:
			continue
		for verb: String in run.scenario.covert.verbs:
			var odds := CovertLayer.chance(run, person.id, verb)
			if verb in CovertLayer.RECRUIT_VERBS or verb == "dig":
				_range(odds, p.chance_min, p.chance_max, "chance " + verb + where)
	for play: Dictionary in covert.plays:
		_range(CovertLayer.play_risk(run, play), 0.0, p.play_risk_max, "play risk" + where)

func _range(value: float, low: float, high: float, label: String) -> void:
	checks += 1
	var ok := is_finite(value) and value >= low - 0.0001 and value <= high + 0.0001
	_check(ok, "%s = %s outside [%s, %s]" % [label, value, low, high])

func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	# Report each kind of failure once.
	var key := message.split(" (")[0]
	if not reported.has(key):
		reported[key] = true
		push_error(message)
