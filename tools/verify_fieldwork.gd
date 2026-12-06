extends SceneTree
const SheetView = preload("res://src/ui/fieldwork_sheet.gd")
const Press = preload("res://src/fieldwork/press_word.gd")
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
	var baseline := run.fork()
	for i in sheet.slips.size():
		for j in range(i+1, sheet.slips.size()):
			if sheet.slips[i]+sheet.slips[j] == sheet.target and sheet.status == "open":
				widget.submit(i)
				widget.submit(j)
				widget.submit("file")
	check(sheet.status == "solved", "Ledger UI balances")
	run.advance_day()
	baseline.advance_day()
	check(is_equal_approx(run.state.get_currency("cash")-baseline.state.get_currency("cash"), 45), "Overnight ledger benefit")
	check(run.state.order_fieldwork.is_empty(), "Spent order sheet removed")

	var fresh := SimulationRun.new(run.scenario, null, 81)
	var pid: String = fresh.state.people.keys()[0]
	check(CovertLayer.queue_verb(fresh, pid, "dig"), "Queued search")
	var chance := CovertLayer.chance(fresh, pid, "dig")
	sheet = Fieldwork.for_covert(fresh, pid, false)
	board._show_sheet(sheet, board._close_modal)
	widget = board.modal_content.get_child(0) as SheetView
	widget.submit(sheet.key)
	widget.submit("file")
	check(CovertLayer.chance(fresh, pid, "dig") > chance, "Cipher increases dig chance")
	CovertLayer.cancel_verb(fresh, pid)
	check(Fieldwork.for_covert(fresh, pid, false).is_empty(), "Cancelled verb has no sheet")

	check(CovertLayer.queue_verb(fresh, pid, "persuade"), "Queue persuasion")
	check(Fieldwork.for_covert(fresh, pid, false).game == "ladder", "Persuasion opens a ladder")
	CovertLayer.cancel_verb(fresh, pid)
	fresh.state.people[pid].status = CovertLayer.ASSET
	fresh.state.people[pid].rank = 1
	check(CovertLayer.start_play(fresh, "install_loyalist", pid), "Start appointment play")
	var play: Dictionary = fresh.state.covert.plays[0]
	var risk := CovertLayer.play_risk(fresh, play)
	var appointments := Fieldwork.for_covert(fresh, play.id, true)
	_fill_appointments(appointments, 0)
	check(is_equal_approx(CovertLayer.play_risk(fresh, play), risk*0.6), "Solved board lowers stage risk")
	play.stage = 1
	check(Fieldwork.for_covert(fresh, play.id, true).is_empty(), "Completed stage closes")
	check(Fieldwork.benefit(play, "risk_factor", 1, 1) == 1, "Risk benefit expires")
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
		var queens := {"game":"queens","status":"open","spec":{"stage":0,"risk_factor":0.6},"board":districts,"selected":[],"crosses":[]}
		board._show_sheet(queens, board._close_modal)
		var solutions := _queens_solutions(queens, 0)
		check(solutions == 1, "District board has exactly one solution")
	check(Fieldwork.assignment("wiretap", 0).is_empty() and Fieldwork.assignment("wiretap", 1).game == "cipher", "Stage availability")
	print("Fieldwork checks: %d failures" % failures)
	quit(failures)

func _queens_solutions(sheet: Dictionary, row: int) -> int:
	if row == sheet.board.size():
		var candidate := sheet.duplicate(true)
		Fieldwork.move(candidate, "file")
		return int(candidate.status == "solved")
	var count := 0
	for col in sheet.board.size():
		var cell: int = row * sheet.board.size() + col
		Fieldwork.move(sheet, cell)
		count += _queens_solutions(sheet, row+1)
		Fieldwork.move(sheet, cell)
	return count


func _fill_appointments(sheet: Dictionary, row: int) -> bool:
	if row == sheet.board.size():
		Fieldwork.move(sheet, "file")
		return sheet.status == "solved"
	for col in sheet.board.size():
		var cell: int = row * sheet.board.size() + col
		Fieldwork.move(sheet, cell)
		if _fill_appointments(sheet, row+1):
			return true
		Fieldwork.move(sheet, cell)
	return false
