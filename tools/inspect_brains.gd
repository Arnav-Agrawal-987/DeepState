extends SceneTree
## Plays one bot for a number of days and prints each institution's brain: beliefs and learned values.
## godot --headless --path . --script tools/inspect_brains.gd -- --bot=spammer --days=40 --seed=1

func _initialize() -> void:
	var options := {"bot": "spammer", "days": 40, "seed": 1, "adaptive": "on", "every": 10}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if pair.size() == 2 and options.has(pair[0]):
			options[pair[0]] = int(pair[1]) if options[pair[0]] is int else pair[1]
	var scenario := ScenarioDefinition.load_id("novara")
	scenario.override_adaptive(options.adaptive, {})
	var run := SimulationRun.new(scenario, null, options.seed)
	var bot := SimulationBot.new(options.bot, options.seed)
	while not run.is_finished() and run.state.current_day <= options.days:
		for order in bot.choose_orders(run):
			run.queue_order(order.institution, order.operation)
		run.advance_day()
		if run.state.current_day % options.every == 0:
			_print_brains(run)
		if not run.state.active_crisis.is_empty():
			run.resolve_crisis(bot.choose_response(run))
	print("Ended on day %d, lost: %s" % [run.state.current_day, run.state.is_lost])
	quit()

func _print_brains(run: SimulationRun) -> void:
	print("=== Day %d  tension %.0f  exposure %.0f" % [run.state.current_day, run.state.global_tension,
		run.state.get_currency("exposure")])
	for id: String in run.state.brains:
		var brain: Dictionary = run.state.brains[id]
		var inst: Dictionary = run.state.institutions[id]
		var obs := run.local_observation(id)
		var situation := InstitutionBrain.context(brain, obs, run.scenario.brain_params(id))
		var row: Dictionary = InstitutionBrain.evaluate(brain, obs, run.scenario.brain_params(id), run.scenario.adaptive.mode == "on")
		var ranked: Array = row.keys()
		ranked.sort_custom(func(a: String, b: String): return row[a] > row[b])
		var top := []
		for action: String in ranked.slice(0, 4):
			top.append("%s=%.2f" % [action, row[action]])
		print("%-16s infl %4.1f stress %5.1f/%5.1f cap %4.1f | budget %4.1f vig %.2f susp %4.1f threat c%.2f r%.2f d%.2f | %s: %s" % [
			id, inst.influence, inst.stress, inst.strength, inst.capacity, brain.budget, brain.vigilance,
			brain.suspected, brain.threat.contact, brain.threat.relief, brain.threat.drain, situation, ", ".join(top)])
