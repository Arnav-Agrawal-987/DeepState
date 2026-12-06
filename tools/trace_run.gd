extends SceneTree
## godot --headless --path . --script tools/trace_run.gd -- --bot=financier --seed=1 [--params=PATH] [--days=30]
##
## Prints one run day by day: orders, currencies, influence per institution and, at each crisis,
## the projected relevance of every response against the requirement.

func _initialize() -> void:
	var options := {"bot": "financier", "seed": "1", "params": "", "days": "30"}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if pair.size() == 2 and options.has(pair[0]):
			options[pair[0]] = pair[1]
	var scenario := ScenarioDefinition.load_id("novara")
	if not options.params.is_empty():
		var overrides: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(options.params))
		for key: String in overrides.get("operations", {}):
			scenario.operations[key] = overrides.operations[key]
		for crisis: String in overrides.get("crisis_exposure", {}):
			for index in scenario.crises[crisis].choices.size():
				scenario.crises[crisis].choices[index].effects.global.exposure = float(overrides.crisis_exposure[crisis][index])
		for key: String in overrides.get("scenario_tuning", {}):
			scenario.tuning[key] = float(overrides.scenario_tuning[key])
	var run := SimulationRun.new(scenario, null, int(options.seed))
	var bot := SimulationBot.new(options.bot, int(options.seed))
	while not run.is_finished() and run.state.current_day <= int(options.days):
		var names := []
		for order: Dictionary in SimulationBot.apply_orders(run, bot.choose_orders(run)):
			var where: String = order.get("institution", order.get("person", order.get("target", "")))
			names.append("%s:%s" % [SimulationBot.order_label(order), where.trim_suffix("_novara")])
		run.advance_day()
		var influence := []
		for id: String in run.state.institutions:
			influence.append("%s %.0f" % [id.trim_suffix("_novara"), run.state.institutions[id].influence])
		print("day %d  cash %.0f bw %.0f exp %.0f tension %.0f | %s | %s" % [run.state.current_day,
			run.state.get_currency("cash"), run.state.get_currency("bandwidth"), run.state.get_currency("exposure"),
			run.state.global_tension, ", ".join(influence), " ".join(names)])
		if not run.state.active_crisis.is_empty():
			var choices := run.crisis_choices()
			for index in choices.size():
				var problem := run.crisis_problem(choices[index])
				print("   crisis option %-36s %s" % [choices[index].title, problem if not problem.is_empty()
					else "relevance %.1f / %.1f" % [run.projected_relevance(choices[index]), run.required_relevance()]])
			run.resolve_crisis(bot.choose_response(run))
	print("days survived %d" % (run.state.current_day - 1))
	quit()
