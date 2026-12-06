extends SceneTree
## Plays a scenario's plot with one bot over many seeds and reports how often it wins, how far it
## gets, and on which day each chapter closes.
## godot --headless --path . --script tools/plot_bench.gd -- [--scenario=novara] [--bot=walkthrough] [--runs=N] [--seed=N] [--verbose]

func _initialize() -> void:
	var options := {"scenario": "novara", "bot": "walkthrough", "runs": "40", "seed": "8000", "verbose": "", "days": "90"}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		options[pair[0]] = pair[1] if pair.size() == 2 else "1"
	var scenario := ScenarioDefinition.load_id(options.scenario)
	if not scenario or not Plot.enabled(scenario_run(scenario)):
		push_error("Scenario has no plot.")
		quit(1)
		return
	var wins := 0
	var win_days := []
	var reached := {}
	var chapter_days := {}
	var endings := {}
	var fired := {}
	for index in int(options.runs):
		var seed_value := int(options.seed) + index
		var run := SimulationRun.new(scenario, null, seed_value)
		var bot := SimulationBot.new(options.bot, seed_value)
		var closed := {}
		while not run.is_finished() and run.state.current_day <= int(options.days):
			SimulationBot.apply_orders(run, bot.choose_orders(run))
			run.advance_day()
			var steps := 0
			while not run.state.active_crisis.is_empty() and not run.is_finished() and steps < 8:
				run.resolve_crisis(bot.choose_response(run))
				steps += 1
			for chapter_id: String in run.state.plot.done:
				if not closed.has(chapter_id):
					closed[chapter_id] = run.state.current_day
					chapter_days[chapter_id] = chapter_days.get(chapter_id, []) + [run.state.current_day]
		var furthest: String = Plot.chapter(run).get("id", "finale")
		var ending := "won" if Plot.is_won(run) else ("lost: deadline" if run.state.current_day > Plot.deadline(run) else ("lost" if run.state.is_lost else "running"))
		if Plot.is_won(run):
			wins += 1
			win_days.append(run.state.current_day)
		else:
			reached[furthest] = reached.get(furthest, 0) + 1
		endings[ending] = endings.get(ending, 0) + 1
		for event_id: String in run.state.plot.get("fired", {}):
			fired[event_id] = fired.get(event_id, 0) + 1
		if options.verbose:
			print("seed %d: %s on day %d at %s; chapters %s; %s" % [seed_value, ending, run.state.current_day, furthest, closed, run.state.run_history[0]])
	var summary := {"bot": options.bot, "runs": int(options.runs), "wins": wins, "win_rate": float(wins) / int(options.runs),
		"mean_win_day": _mean(win_days), "endings": endings, "stuck_at": reached, "chapter_day_mean": {}, "events_fired": fired}
	for chapter_id: String in chapter_days:
		summary.chapter_day_mean[chapter_id] = [_mean(chapter_days[chapter_id]), chapter_days[chapter_id].size()]
	print(JSON.stringify(summary))
	quit(0)

func scenario_run(scenario: ScenarioDefinition) -> SimulationRun:
	return SimulationRun.new(scenario, null, 1)

func _mean(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += float(value)
	return snappedf(total / values.size(), 0.1)
