extends SceneTree
const SheetView = preload("res://src/ui/fieldwork_sheet.gd")
const Press = preload("res://src/fieldwork/press_word.gd")
const Ledger = preload("res://src/fieldwork/ledger.gd")
const Queens = preload("res://src/fieldwork/queens.gd")
const Approach = preload("res://src/fieldwork/approach.gd")
var failures := 0

func check(value: bool, label: String) -> void:
	if not value:
		push_error(label)
		failures += 1

func _initialize() -> void:
	call_deferred("_verify")

func _verify() -> void:
	set_meta("scenario_id", "novara")
	change_scene_to_file("res://scenes/simulation/simulation.tscn")
	await scene_changed
	var board := current_scene as SimulationRoot
	var run := board.run
	var article: Dictionary = run.state.dispatches[0]
	board._show_edition(1)
	board._open_tip(article)
	var widget := board.modal_content.get_child(0) as SheetView
	widget.submit("AARON")
	check(widget.sheet.guesses.is_empty(), "Names do not spend a guess")
	var entry := widget.find_children("*","LineEdit",true,false)[0] as LineEdit
	entry.clear()
	var typed := false
	for key: Button in widget.find_children("*","Button",true,false):
		if key.text == "A":
			key.pressed.emit()
			typed = entry.text == "A"
	check(typed, "Clicking a typewriter key enters a letter")
	widget.submit("ALLEY")
	check(widget.sheet.guesses.size() == 1, "Valid guess accepted")
	var path := "user://fieldwork_test_%d.tres" % Time.get_ticks_usec()
	check(ResourceSaver.save(run.state, path) == OK, "Save partial puzzle")
	var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as RegionSaveState
	DirAccess.remove_absolute(path)
	var resumed := SimulationRun.new(run.scenario, saved)
	check(Fieldwork.for_tip(resumed, resumed.state.dispatches[0]).guesses == ["ALLEY"], "Reload newspaper progress")
	widget.submit("PRESS")
	check(widget.sheet.status == "solved" and board.modal_footer.get_child(1).visible, "Source clipping unlocked")
	check(Press.marks("SHEEP", "PRESS") == ["present","absent","exact","absent","present"], "Repeated-letter accounting")
	board._close_modal()

	var id := "govt_novara"
	run.state.institutions[id].influence = 40.0
	board._select_institution(id)
	board._queue_order("fundraise")
	board._prepare_order()
	widget = board.modal_content.get_child(0) as SheetView
	var sheet := widget.sheet
	check(sheet.kind == "forgery" and sheet.slips.size() == 6, "Fundraising opens a forged counterfoil")
	var forged: Dictionary = sheet.slips[sheet.forged]
	check(int(forged.day) % 7 == 0, "The forgery is dated on a Sunday")
	var twins: Array = sheet.slips.filter(func(slip: Dictionary): return slip.amount == forged.amount)
	check(twins.size() == 2 and Ledger.overrun(sheet) == forged.amount, "Two slips match the overrun")
	var baseline := run.fork()
	widget.submit(int(sheet.forged))
	widget.submit("file")
	check(sheet.status == "solved" and sheet.verdict == "certain", "Striking the forgery files the ledger")
	run.advance_day()
	baseline.advance_day()
	check(is_equal_approx(run.state.get_currency("cash")-baseline.state.get_currency("cash"), 45), "Overnight ledger benefit")
	check(run.state.order_fieldwork.is_empty(), "Spent order sheet removed")

	var wrong := SimulationRun.new(run.scenario, null, 12)
	wrong.state.institutions[id].influence = 40.0
	check(wrong.queue_order(id, "fundraise"), "Queue second fundraise")
	sheet = Fieldwork.for_order(wrong, id)
	var plain := wrong.fork()
	plain.state.order_fieldwork.clear()
	Fieldwork.move(sheet, (int(sheet.forged) + 1) % sheet.slips.size())
	Fieldwork.move(sheet, "file")
	check(sheet.verdict == "botched", "Striking an honest slip botches the ledger")
	wrong.advance_day()
	plain.advance_day()
	check(wrong.state.get_currency("exposure") > plain.state.get_currency("exposure"), "Botched books raise exposure")

	var fresh := SimulationRun.new(run.scenario, null, 81)
	var pid: String = fresh.state.people.keys()[0]
	var person: Dictionary = fresh.state.people[pid]
	check(CovertLayer.queue_verb(fresh, pid, "dig"), "Queued search")
	var chance := CovertLayer.chance(fresh, pid, "dig")
	sheet = Fieldwork.for_covert(fresh, pid, false)
	check(str(sheet.answer).begins_with(str(person.name).split(" ")[-1].to_upper()), "The intercept names the dig target")
	board._show_sheet(sheet, board._close_modal)
	widget = board.modal_content.get_child(0) as SheetView
	var groups: PackedStringArray = sheet.ciphertext.split(" ")
	var decoded := []
	for i in range(groups.size()-2,groups.size()):
		var channel := i % 2
		var crib := "FROM" if channel == 0 else "DESK"
		var offset := groups[channel].unicode_at(0) - crib.unicode_at(0)
		decoded.append(SheetView.Cipher.shift(groups[i],-offset))
	widget.submit(["wheel", 0, -(groups[0].unicode_at(0) - "F".unicode_at(0))])
	check(SheetView.Cipher.preview(sheet).begins_with("FROM"), "Turning the strip decodes the odd words")
	widget.submit(" ".join(decoded))
	check(chance < 1.0 and CovertLayer.chance(fresh, pid, "dig") == 1.0, "A read intercept makes the dig certain")
	var named: Dictionary = sheet.lead_secret
	var dug := fresh.fork()
	dug.advance_day()
	var found := false
	for secret: Dictionary in dug.state.people[pid].secrets:
		found = found or (secret.known and (secret.id == named.get("id", "") or secret.kind == named.get("kind", "")))
	check(found, "The dig finds the secret the intercept named")
	CovertLayer.cancel_verb(fresh, pid)
	check(Fieldwork.for_covert(fresh, pid, false).is_empty(), "Cancelled verb has no sheet")

	check(CovertLayer.queue_verb(fresh, pid, "persuade"), "Queue persuasion")
	sheet = Fieldwork.for_covert(fresh, pid, false)
	check(sheet.game == "approach" and sheet.cards.size() == 6, "Persuasion opens talking points")
	check(Fieldwork.attention_left(fresh) == 0, "Two personal files spend the day's desk time")
	var spare: String = fresh.state.people.keys()[1]
	check(CovertLayer.queue_verb(fresh, spare, "dig"), "Queue another search")
	check(Fieldwork.for_covert(fresh, spare, false).is_empty(), "A third file waits for tomorrow")
	check(not Fieldwork.for_covert(fresh, pid, false).is_empty(), "An open file can be reopened")
	check(not Fieldwork.for_tip(fresh, fresh.state.dispatches[0]).is_empty(), "Newspapers cost no desk time")
	var ranked: Array = range(6)
	ranked.sort_custom(func(a: int, b: int): return Approach.value(sheet, a) > Approach.value(sheet, b))
	for i: int in ranked.slice(0, 3):
		Fieldwork.move(sheet, i)
	Fieldwork.move(sheet, "file")
	check(is_equal_approx(sheet.pull, sheet.best), "Best talking points reach the best pull")
	var expected := 1.0 if sheet.verdict == "certain" else (0.0 if sheet.verdict == "refused" else -1.0)
	check(expected < 0 or CovertLayer.chance(fresh, pid, "persuade") == expected, "A decided pitch fixes the odds")
	CovertLayer.cancel_verb(fresh, pid)
	CovertLayer.cancel_verb(fresh, spare)

	var buyer := SimulationRun.new(run.scenario, null, 83)
	var mark: String = buyer.state.people.keys()[0]
	buyer.state.set_currency("cash", 2000.0)
	check(CovertLayer.queue_verb(buyer, mark, "bribe"), "Queue bribe")
	sheet = Fieldwork.for_covert(buyer, mark, false)
	check(sheet.game == "envelope" and int(sheet.price) in sheet.offers, "Bribe opens a sealed offer with the price on the table")
	var low := buyer.fork()
	var cheap: int = sheet.offers.find(int(sheet.price) - 20)
	Fieldwork.move(sheet, sheet.offers.find(int(sheet.price)))
	check(CovertLayer.chance(buyer, mark, "bribe") == 1.0, "The right envelope makes the bribe certain")
	var before := buyer.state.get_currency("cash")
	var unprepared := buyer.fork()
	unprepared.state.covert.orders[mark].erase("sheet")
	buyer.advance_day()
	unprepared.advance_day()
	check(buyer.state.people[mark].status == CovertLayer.ASSET, "Sealed offer recruits")
	check(is_equal_approx(unprepared.state.get_currency("cash") - buyer.state.get_currency("cash"), float(sheet.price)), "The envelope is paid at resolution")
	if cheap >= 0:
		Fieldwork.move(low.state.covert.orders[mark].sheet, cheap)
		check(CovertLayer.chance(low, mark, "bribe") == 0.0, "An insulting envelope fails")

	fresh = SimulationRun.new(run.scenario, null, 81)
	pid = fresh.state.people.keys()[0]
	fresh.state.people[pid].status = CovertLayer.ASSET
	fresh.state.people[pid].rank = 1
	check(CovertLayer.start_play(fresh, "install_loyalist", pid), "Start appointment play")
	var play: Dictionary = fresh.state.covert.plays[0]
	var risk := CovertLayer.play_risk(fresh, play)
	var appointments := Fieldwork.for_covert(fresh, play.id, true)
	check(appointments.board.size() == Queens.SIZE and Queens.solutions(appointments.board) == 1, "Generated district sheet has one solution")
	var botched := appointments.duplicate(true)
	for attempt in Queens.FILINGS:
		botched.selected = range(Queens.SIZE)
		Fieldwork.move(botched, "file")
	check(botched.status == "closed" and botched.verdict == "botched", "Three bad filings close the sheet")
	for cell: int in _solve(appointments.board):
		Fieldwork.move(appointments, cell)
	Fieldwork.move(appointments, "file")
	check(appointments.verdict == "certain" and CovertLayer.play_risk(fresh, play) == 0.0, "Solved board makes the stage undiscoverable")
	play.sheet = botched
	check(is_equal_approx(CovertLayer.play_risk(fresh, play), risk * 1.3), "Botched board raises stage risk")
	play.stage = 1
	check(Fieldwork.for_covert(fresh, play.id, true).is_empty(), "Completed stage closes")
	check(Fieldwork.benefit(play, "risk_factor", 1, 1) == 1, "Risk benefit expires")

	var hunt := SimulationRun.new(run.scenario, null, 85)
	var hot := ""
	var index := 0
	for key: String in hunt.state.people:
		if index < 4:
			hunt.state.people[key].status = CovertLayer.ASSET
			hunt.state.people[key].leverage = ["money", "ego", "coercion", "money"][index]
			hunt.state.people[key].heat = 10.0 + index * 3
			hot = key
		index += 1
	hunt.state.people[hot].heat = 60.0
	hunt.state.set_currency("exposure", 30.0)
	check(hunt.queue_order(SimulationRun.NETWORK, "lay_low"), "Queue lay low")
	sheet = Fieldwork.for_order(hunt, SimulationRun.NETWORK)
	check(sheet.game == "mole" and sheet.answer == hot, "The mole hunt points at the hottest asset")
	var standing: Array = []
	for suspect: Dictionary in sheet.suspects:
		standing.append(suspect.id)
	check(not sheet.clues.is_empty(), "The chatter gives clues")
	var quiet := hunt.fork()
	quiet.state.order_fieldwork.clear()
	for i in sheet.suspects.size():
		if sheet.suspects[i].id == hot:
			Fieldwork.move(sheet, i)
	Fieldwork.move(sheet, "file")
	check(sheet.verdict == "certain", "Naming the leak files the hunt")
	hunt.advance_day()
	quiet.advance_day()
	check(hunt.state.get_currency("exposure") < quiet.state.get_currency("exposure"), "Plugging the leak lowers exposure further")
	check(hunt.state.people[hot].heat < quiet.state.people[hot].heat, "The leak cools down")

	var tap := SimulationRun.new(run.scenario, null, 86)
	var target: String = tap.scenario.institutions.keys()[0]
	var intercept := Fieldwork.open({}, {"game": "cipher", "stage": 1}, 7, "", {"run": tap, "target": target, "action": "wiretap"})
	check(intercept.has("lead_secret") and tap.state.people[intercept.lead_secret.person].institution == target, "A wiretap intercept overhears someone at the target")
	var tip := Fieldwork.for_tip(tap, tap.state.dispatches[0])
	check(str(tip.lead).contains("Desk note"), "Newspaper leads carry live desk notes")
	for route: Array in [["COLD","CORD","CARD","WARD","WARM"],["HEAD","HEAL","TEAL","TELL","TALL","TAIL"],["LEAD","LOAD","GOAD","GOLD"]]:
		var ladder := {"game":"ladder","status":"open","spec":{"chance":0.12},"path":[route[0]],"target":route.back()}
		board._show_sheet(ladder, board._close_modal)
		widget = board.modal_content.get_child(0) as SheetView
		widget.submit("XXXX")
		check(ladder.path.size() == 1, "Invalid ladder step rejected")
		for word in route.slice(1):
			widget.submit(word)
		check(ladder.status == "solved", "Authored ladder reachable")
	for districts: Array in Fieldwork.data().districts:
		check(Queens.solutions(districts) == 1, "Authored fallback board has exactly one solution")
	check(Fieldwork.assignment("wiretap", 0).is_empty() and Fieldwork.assignment("wiretap", 1).game == "cipher", "Stage availability")
	_personnel_checks()
	_scoring_checks()
	print("Fieldwork checks: %d failures" % failures)
	quit(failures)

func _solve(board: Array, row: int = 0, cols: Array = []) -> Array:
	var size := board.size()
	if row == size:
		var cells := []
		for r in size:
			cells.append(r * size + int(cols[r]))
		var regions := {}
		for cell: int in cells:
			regions[board[cell / size][cell % size]] = true
		return cells if regions.size() == size else []
	for col in size:
		if col in cols or (row > 0 and absi(int(cols[row - 1]) - col) <= 1):
			continue
		var found := _solve(board, row + 1, cols + [col])
		if not found.is_empty():
			return found
	return []


func _scoring_checks() -> void:
	var routes := [["CORD","CARD","WARD","WARM"], ["CORD","CORE","CARE","WARE","WARM"],
		["CORD","CORE","CARE","CARD","WARD","WARM"], ["CORD","CORE","CARE","CARD","WARD","WART"]]
	for idx in routes.size():
		var sheet := {"game":"ladder","status":"open","spec":{"chance":0.12},"target":"WARM","path":["COLD"]}
		Fieldwork.move(sheet, "XXZZ")
		check(sheet.path.size() == 1 and sheet.par == 4, "Par is shortest path and invalid guesses cost no move")
		for word in routes[idx]:
			Fieldwork.move(sheet, word)
		check(sheet.status == ("closed" if idx == 3 else "solved"), "Ladder closes at the limit")
		check(is_equal_approx(Fieldwork.benefit({"sheet":sheet},"chance"), 0.12-idx*0.04), "Graded ladder bonus")
	var keys := Press.keyboard({"answer":"PRESS","guesses":["SHEEP","GHOST"]})
	check(keys.E == "exact" and keys.P == "present" and keys.H == "absent", "Keys retain strongest letter evidence")
	var cipher := Fieldwork.open({}, {"game":"cipher"}, 31)
	for pair in ["APPLE APPLE","APPLE PEARS","PEARS PEARS"]:
		Fieldwork.move(cipher,pair)
	check(cipher.status == "closed", "Three distinct wrong transcriptions close the intercept")

func _personnel_checks() -> void:
	var scenario := ScenarioDefinition.load_id("tutorial")
	var run := SimulationRun.new(scenario, null, 704)
	var vida := Plot.character(run,"vida")
	check(vida.rank == 2 and CovertLayer.inside_view(run,vida.institution).is_empty(), "Rank alone gives no access")
	vida.status = CovertLayer.ASSET
	check(CovertLayer.inside_view(run,vida.institution).get("routine",false), "Vida reports routine security in tutorial")
	check(CovertLayer.inside_view(run,"media_novara").is_empty(), "Source covers only own institution")
	for person: Dictionary in run.state.people.values():
		check(not person.secrets.is_empty(), "Every official starts with a lead")
	var ivo := Plot.character(run,"brankovic")
	var evidence: Dictionary = ivo.secrets[0]
	check(evidence.kind == "debts", "Story evidence has priority")
	evidence.known = true
	evidence.found_day = run.state.current_day
	var outcomes := {}
	for seed_value in 100:
		var trial := run.fork()
		trial.state.rng_seed = seed_value
		var agent := Plot.character(trial,"brankovic")
		check(CovertLayer.queue_verb(trial,agent.id,"coerce"), "Evidence authorizes coercion")
		trial.advance_day()
		outcomes[agent.status] = true
		if agent.status == CovertLayer.NEUTRAL:
			check(agent.secrets[0].used, "Refusal spends evidence")
		if outcomes.size() == 2:
			break
	check(outcomes.has(CovertLayer.NEUTRAL) and outcomes.has(CovertLayer.ASSET), "Coercion can recruit or be refused")
	evidence.found_day = run.state.current_day-int(CovertLayer.params(run).secret_lifetime)
	check(not CovertLayer.queue_verb(run,ivo.id,"coerce"), "Reject evidence that expires before resolution")
	ivo.secrets.clear()
	run.scenario.covert.params.chance_min = 1.0
	run.scenario.covert.params.chance_max = 1.0
	for kind in run.scenario.covert.common_secrets:
		CovertLayer._resolve_verb(run,ivo.id,"dig")
	var distinct := {}
	for secret: Dictionary in ivo.secrets:
		distinct[secret.kind] = true
	check(distinct.size() == run.scenario.covert.common_secrets.size(), "Empty legacy dossier can discover every common lead once")
	check(not CovertLayer.verb_problem(run,ivo.id,"dig").is_empty(), "Exhausted leads are visible")
