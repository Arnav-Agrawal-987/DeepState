extends SceneTree
## Opens the operations board, plays a few days with the operative bot so the covert layer has
## content, and saves screenshots of each field-desk view. Needs a window (not --headless).
## godot --path . --script tools/ui_snapshots.gd -- --out=<folder> [--scenario=id] [--days=N] [--seed=N] [--finish=1] [--run_seed=N]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var options := {"out": "user://snapshots", "days": "12", "seed": "4242"}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	DirAccess.make_dir_recursive_absolute(options.out)
	root.size = Vector2i(1280, 720)
	set_meta("scenario_id", options.get("scenario", "novara"))
	var board: Control = load("res://scenes/simulation/simulation.tscn").instantiate()
	root.add_child(board)
	await process_frame
	if options.has("run_seed"):
		board.run = SimulationRun.new(board.run.scenario, null, int(options.run_seed))
	var run: SimulationRun = board.run
	if not run:
		push_error("The board has no run.")
		quit(1)
		return
	var bot := SimulationBot.new("walkthrough", int(options.seed))
	while run.state.current_day < int(options.days) and not run.is_finished():
		SimulationBot.apply_orders(run, bot.choose_orders(run))
		run.advance_day()
		if options.has("decision") and run.crisis_node().get("dilemma", false):
			# Stop on the first story decision and photograph it as the player sees it.
			board._refresh()
			board._show_crisis()
			await _shot(board, options.out, "decision")
			quit(0)
			return
		while not run.state.active_crisis.is_empty() and not run.is_finished():
			run.resolve_crisis(bot.choose_response(run))
	SimulationBot.apply_orders(run, bot.choose_orders(run))
	var target: String = run.scenario.institutions.keys()[0]
	for person: Dictionary in CovertLayer.assets(run):
		target = person.institution
	board._refresh()
	await _shot(board, options.out, "board")
	board._select_institution(target)
	await _shot(board, options.out, "dossier")
	for view: String in ["story", "personnel", "plays", "agenda", "reports"]:
		board._show_covert(view)
		await _shot(board, options.out, view)
		var scroll := board.modal_content.get_parent() as ScrollContainer
		scroll.scroll_vertical = 520
		await _shot(board, options.out, view + "_2")
	# Press the first enabled person action and the first accept button, as a player would.
	board._show_covert("personnel")
	await _press(board, ["Dig", "Bribe", "Handle"])
	await _shot(board, options.out, "personnel_after")
	board._show_covert("agenda")
	await _press(board, ["Accept"])
	await _shot(board, options.out, "agenda_after")
	if options.has("finish"):
		board._close_modal(false)
		while not run.is_finished() and run.state.current_day < 80:
			SimulationBot.apply_orders(run, bot.choose_orders(run))
			run.advance_day()
			while not run.state.active_crisis.is_empty() and not run.is_finished():
				run.resolve_crisis(bot.choose_response(run))
		board._refresh()
		board._show_crisis()
		await _shot(board, options.out, "ending")
	print("Day %d, assets %d, plays %d, offers %d, favours %d" % [run.state.current_day, CovertLayer.assets(run).size(),
		run.state.covert.plays.size(), CovertLayer.offers(run).size(), CovertLayer.favours(run).size()])
	quit(0)

func _shot(board: Control, folder: String, name: String) -> void:
	for i in 3:
		await process_frame
	var image := root.get_texture().get_image()
	image.save_png(folder.path_join(name + ".png"))

func _press(board: Control, prefixes: Array) -> void:
	for button: Button in board.modal_content.find_children("*", "Button", true, false):
		if button.disabled:
			continue
		for prefix: String in prefixes:
			if button.text.begins_with(prefix):
				print("Pressing: ", button.text)
				button.pressed.emit()
				await process_frame
				return
	print("Nothing to press among ", prefixes)
