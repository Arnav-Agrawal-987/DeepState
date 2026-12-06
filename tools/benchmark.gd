extends SceneTree
## godot --headless --path . --script tools/benchmark.gd -- --scenario=novara --bot=all
##
## Optional: --adaptive=on|static|off   brains learn, act on fixed priors, or are absent (legacy rules)
##           --params=PATH              JSON object of brain parameter overrides (used by the tuner);
##                                      an optional "scenario_tuning" object overrides scenario rules,
##                                      an optional "operations" object replaces operations by key,
##                                      and "crisis_exposure" sets each crisis response's exposure
##           --weights=PATH             JSON object of reader weights (reader / best_response bots)
##           --quiet=1                  print only per-policy summaries

const EARLY_DAYS := 15
const LATE_DAYS := 35

func _initialize() -> void:
	var options := _parse_arguments(OS.get_cmdline_user_args())
	if options.is_empty():
		quit(2)
		return
	var scenario := ScenarioDefinition.load_id(options.scenario)
	if not scenario:
		quit(2)
		return
	var overrides := {}
	if not options.params.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(options.params))
		if not parsed is Dictionary:
			push_error("--params must name a JSON object file")
			quit(2)
			return
		overrides = parsed
	# Experiments may also adjust scenario rules, under "scenario_tuning".
	var rules: Dictionary = overrides.get("scenario_tuning", {})
	overrides.erase("scenario_tuning")
	for key: String in rules:
		if not scenario.tuning.has(key):
			push_error("Unknown scenario tuning key " + key)
			quit(2)
			return
		scenario.tuning[key] = float(rules[key])
	# ... and replace operation definitions, under "operations".
	var operations: Dictionary = overrides.get("operations", {})
	overrides.erase("operations")
	for key: String in operations:
		scenario.operations[key] = operations[key]
	# ... and the global effects of crisis responses, under "crisis_exposure": {crisis id: [exposure per choice]}.
	var exposures: Dictionary = overrides.get("crisis_exposure", {})
	overrides.erase("crisis_exposure")
	for crisis: String in exposures:
		var choices: Array = scenario.crises[crisis].choices
		for index in choices.size():
			choices[index].effects.global.exposure = float(exposures[crisis][index])
	var problem := scenario.override_adaptive(options.adaptive, overrides)
	if not problem.is_empty():
		push_error(problem)
		quit(2)
		return
	var custom_weights := {}
	if not options.weights.is_empty():
		custom_weights = SimulationBot.load_weights(options.weights)
	var policies: Array = SimulationBot.POLICIES if options.bot == "all" else options.bot.split(",")
	for policy: String in policies:
		var total_days := 0.0
		var total_crises := 0.0
		var losses := 0
		for index in options.runs:
			var result := _play(scenario, policy, options.seed + index, options.days, custom_weights)
			if not options.quiet:
				print(JSON.stringify(result))
			total_days += result.days_survived
			total_crises += result.crises_survived
			losses += int(result.lost)
		print(JSON.stringify({"type": "summary", "scenario": scenario.id, "bot": policy,
			"adaptive": scenario.adaptive.mode if scenario.adaptive.enabled else "off",
			"runs": options.runs, "mean_days_survived": total_days / options.runs,
			"mean_crises_survived": total_crises / options.runs, "losses": losses}))
	quit()

func _parse_arguments(args: PackedStringArray) -> Dictionary:
	var options := {"scenario": ScenarioDefinition.DEFAULT_ID, "bot": "all",
		"runs": 1, "days": 60, "seed": 1, "adaptive": "", "params": "", "weights": "", "quiet": 0}
	for arg: String in args:
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if not arg.begins_with("--") or pair.size() != 2 or not options.has(pair[0]):
			push_error("Expected --scenario=ID --bot=all|NAME[,NAME] --runs=N --days=N --seed=N "
				+ "[--adaptive=on|static|off] [--params=PATH] [--weights=PATH] [--quiet=1]")
			return {}
		var key: String = pair[0]
		if options[key] is int and (not pair[1].is_valid_int() or (key not in ["seed", "quiet"] and int(pair[1]) < 1)):
			push_error("Invalid value for " + key)
			return {}
		options[key] = int(pair[1]) if options[key] is int else pair[1]
	if options.bot != "all":
		for name: String in options.bot.split(","):
			if name not in SimulationBot.POLICIES:
				push_error("Unknown bot: " + name)
				return {}
	return options

func _play(scenario: ScenarioDefinition, policy: String, seed_value: int, day_limit: int,
		custom_weights: Dictionary) -> Dictionary:
	var run := SimulationRun.new(scenario, null, seed_value)
	var bot := SimulationBot.new(policy, seed_value, custom_weights)
	var operations: Dictionary = {}
	var bottlenecks := {"no_legal_order_days": 0, "no_order_taken_days": 0,
		"cash_blocked_orders": 0, "bandwidth_blocked_orders": 0, "requirement_blocked_orders": 0,
		"fallback_only_crises": 0}
	var crises: Array[Dictionary] = []
	var exposure := 0.0
	var contact_orders := {"early": 0, "late": 0}
	while not run.is_finished() and run.state.current_day <= day_limit:
		var legal := run.legal_orders()
		if legal.is_empty():
			bottlenecks.no_legal_order_days += 1
		for id: String in scenario.institutions.keys() + [SimulationRun.NETWORK]:
			for key: String in scenario.operations:
				if run.operation_is_network(key) != (id == SimulationRun.NETWORK):
					continue
				var reason := run.order_problem(id, key)
				if reason.begins_with("Insufficient cash"):
					bottlenecks.cash_blocked_orders += 1
				elif reason.begins_with("Insufficient bandwidth"):
					bottlenecks.bandwidth_blocked_orders += 1
				elif reason.begins_with("Requires"):
					bottlenecks.requirement_blocked_orders += 1
		var orders := bot.choose_orders(run)
		if orders.is_empty():
			bottlenecks.no_order_taken_days += 1
		for order: Dictionary in SimulationBot.apply_orders(run, orders):
			var label := SimulationBot.order_label(order)
			operations[label] = operations.get(label, 0) + 1
			if label == "cultivate":
				var window := _window(run.state.current_day + 1)
				if not window.is_empty():
					contact_orders[window] += 1
		run.advance_day()
		exposure += run.state.get_currency("exposure")
		if not run.state.active_crisis.is_empty():
			var responses := run.legal_responses()
			if responses.size() == 1:
				bottlenecks.fallback_only_crises += 1
			var index := bot.choose_response(run)
			var choice: Dictionary = run.crisis_choices()[index]
			crises.append({"day": run.state.current_day, "crisis": run.state.active_crisis.node,
				"epicenter": run.state.active_crisis.epicenter, "response_index": index,
				"response": choice.get("id", choice.get("outcome", choice.title)),
				"available_responses": responses.size(),
				"projected_margin": snappedf(run.projected_relevance(choice) - run.required_relevance(), 0.01)})
			run.resolve_crisis(index)
	var days := run.state.current_day - 1
	return {"type": "run", "scenario": scenario.id, "bot": policy, "seed": seed_value,
		"adaptive": scenario.adaptive.mode if scenario.adaptive.enabled else "off",
		"days_survived": days, "crises_survived": run.state.crises_survived, "lost": run.state.is_lost,
		"case_closed": run.state.case_closed,
		"mean_exposure": snappedf(exposure / maxf(days, 1), 0.01),
		"operations": operations, "bottlenecks": bottlenecks, "crises": crises,
		"brain_actions": run.telemetry.actions, "rely_refused": run.telemetry.refused,
		"adaptation": _adaptation(run, contact_orders), "covert": run.state.covert.get("stats", {})}

func _window(day: int) -> String:
	if day <= EARLY_DAYS:
		return "early"
	if day <= LATE_DAYS:
		return "late"
	return ""

## Net influence a cultivate order is worth in each window: gains after vigilance, minus audit purges.
func _adaptation(run: SimulationRun, contact_orders: Dictionary) -> Dictionary:
	var result := {}
	for window: String in ["early", "late"]:
		var gain := 0.0
		var purge := 0.0
		for entry: Dictionary in run.telemetry.influence_gain:
			if _window(entry.day) == window:
				gain += entry.amount
		for entry: Dictionary in run.telemetry.purge:
			if _window(entry.day) == window:
				purge += entry.amount
		result[window + "_orders"] = contact_orders[window]
		result[window + "_gain"] = snappedf(gain, 0.01)
		result[window + "_purge"] = snappedf(purge, 0.01)
		result[window + "_net_per_order"] = snappedf((gain - purge) / contact_orders[window], 0.001) \
			if contact_orders[window] > 0 else null
	return result
