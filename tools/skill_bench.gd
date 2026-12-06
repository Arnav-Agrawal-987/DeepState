extends SceneTree
## Measures what fieldwork skill is worth. A bot plays the scenario; before each night a "desk"
## handles the day's personal files: none, an expert who solves every sheet, or a novice who
## fills sheets at random.
## godot --headless --path . --script tools/skill_bench.gd -- [--scenario=novara] [--bot=walkthrough] [--desk=expert|novice|none] [--runs=N] [--seed=N]

const Queens = preload("res://src/fieldwork/queens.gd")
const Approach = preload("res://src/fieldwork/approach.gd")

func _initialize() -> void:
	var options := {"scenario": "novara", "bot": "walkthrough", "desk": "expert", "runs": "40", "seed": "8000", "days": "90"}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		options[pair[0]] = pair[1] if pair.size() == 2 else "1"
	var scenario := ScenarioDefinition.load_id(options.scenario)
	var wins := 0
	var sheets := 0
	var verdicts := {}
	for index in int(options.runs):
		var seed_value := int(options.seed) + index
		var run := SimulationRun.new(scenario, null, seed_value)
		var bot := SimulationBot.new(options.bot, seed_value)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		while not run.is_finished() and run.state.current_day <= int(options.days):
			SimulationBot.apply_orders(run, bot.choose_orders(run))
			if options.desk != "none":
				for sheet: Dictionary in _desk(run):
					if options.desk == "expert":
						_solve(sheet)
					else:
						_scribble(sheet, rng)
					sheets += 1
					var key := "%s:%s" % [sheet.game, sheet.get("verdict", "")]
					verdicts[key] = verdicts.get(key, 0) + 1
			run.advance_day()
			var steps := 0
			while not run.state.active_crisis.is_empty() and not run.is_finished() and steps < 8:
				run.resolve_crisis(bot.choose_response(run))
				steps += 1
		var won := Plot.is_won(run) if Plot.enabled(run) else not run.state.is_lost
		wins += int(won)
	print(JSON.stringify({"bot": options.bot, "desk": options.desk, "runs": int(options.runs), "wins": wins,
		"win_rate": float(wins) / int(options.runs), "sheets_per_run": float(sheets) / int(options.runs), "verdicts": verdicts}))
	quit(0)

## Opens today's files in priority order (recruitment and digs, then plays, then accounts).
func _desk(run: SimulationRun) -> Array:
	var opened := []
	if CovertLayer.enabled(run):
		for pid: String in run.state.covert.orders.keys():
			var sheet := Fieldwork.for_covert(run, pid, false)
			if not sheet.is_empty() and sheet.status == "open":
				opened.append(sheet)
		for play: Dictionary in run.state.covert.plays:
			var sheet := Fieldwork.for_covert(run, play.id, true)
			if not sheet.is_empty() and sheet.status == "open":
				opened.append(sheet)
	for id: String in run.state.orders.keys():
		var sheet := Fieldwork.for_order(run, id)
		if not sheet.is_empty() and sheet.status == "open":
			opened.append(sheet)
	return opened

func _solve(sheet: Dictionary) -> void:
	match sheet.game:
		"cipher":
			Fieldwork.move(sheet, sheet.answer)
		"approach":
			var ranked: Array = range(sheet.cards.size())
			ranked.sort_custom(func(a: int, b: int): return Approach.value(sheet, a) > Approach.value(sheet, b))
			for i: int in ranked.slice(0, 3):
				Fieldwork.move(sheet, i)
			Fieldwork.move(sheet, "file")
		"envelope":
			Fieldwork.move(sheet, sheet.offers.find(int(sheet.price)))
		"ledger":
			Fieldwork.move(sheet, int(sheet.forged))
			Fieldwork.move(sheet, "file")
		"mole":
			for i in sheet.suspects.size():
				if sheet.suspects[i].id == sheet.answer:
					Fieldwork.move(sheet, i)
			Fieldwork.move(sheet, "file")
		"queens":
			for cell: int in _layout(sheet.board):
				Fieldwork.move(sheet, cell)
			Fieldwork.move(sheet, "file")

func _scribble(sheet: Dictionary, rng: RandomNumberGenerator) -> void:
	match sheet.game:
		"cipher":
			# A novice reads one intercept in three; otherwise files three wrong guesses.
			if rng.randf() < 0.33:
				Fieldwork.move(sheet, sheet.answer)
			else:
				var words: PackedStringArray = str(sheet.answer).split(" ")
				for letter in ["X", "Y", "Z"]:
					Fieldwork.move(sheet, letter.repeat(words[0].length()) + " " + letter.repeat(words[1].length()))
		"approach":
			var picks: Array = range(sheet.cards.size())
			picks.shuffle()
			for i: int in picks.slice(0, 3):
				Fieldwork.move(sheet, i)
			Fieldwork.move(sheet, "file")
		"envelope":
			Fieldwork.move(sheet, rng.randi_range(0, sheet.offers.size() - 1))
		"ledger", "mole":
			Fieldwork.move(sheet, rng.randi_range(0, (sheet.slips if sheet.game == "ledger" else sheet.suspects).size() - 1))
			Fieldwork.move(sheet, "file")
		"queens":
			for attempt in Queens.FILINGS:
				sheet.selected = range(sheet.board.size())
				Fieldwork.move(sheet, "file")

func _layout(board: Array, row: int = 0, cols: Array = []) -> Array:
	var size := board.size()
	if row == size:
		var cells := []
		var regions := {}
		for r in size:
			cells.append(r * size + int(cols[r]))
			regions[board[r][int(cols[r])]] = true
		return cells if regions.size() == size else []
	for col in size:
		if col in cols or (row > 0 and absi(int(cols[row - 1]) - col) <= 1):
			continue
		var found := _layout(board, row + 1, cols + [col])
		if not found.is_empty():
			return found
	return []
