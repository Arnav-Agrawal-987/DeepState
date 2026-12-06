extends SceneTree
const Book = preload("res://src/ui/field_notebook.gd")
var failed := 0

func _initialize() -> void:
	call_deferred("_verify")

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed += 1

func _verify() -> void:
	set_meta("scenario_id", "oversight_inquiry")
	change_scene_to_file("res://scenes/simulation/simulation.tscn")
	await scene_changed
	var screen := current_scene as SimulationRoot
	var unique := "verify_leads_%d" % Time.get_ticks_usec()
	var old := ConfigFile.new()
	old.set_value("ledger","bureau","Earlier theory")
	var cfg := "user://field_notes_%s.cfg" % unique
	old.save(cfg)
	var book := Book.new(unique, screen.run.scenario.institutions)
	screen.notebook = book
	book.changed.connect(screen._refresh_actions)
	check(book.entries.ledger.bureau.theory == "Earlier theory", "Import existing theory")
	screen._select_institution("bureau")
	screen._queue_order("share_with_ledger")
	screen._advance_day()
	check(screen.run.state.previous_readings.bureau.influence == 27.0, "Previous public reading")
	screen._show_edition()
	screen._compare_editions([1,2] as Array[int], 2)
	check(screen.modal_kind == "compare", "Compare editions")
	var article: Dictionary = screen.run.state.dispatches.filter(func(e): return e.kind == "press").back()
	screen._quote_dispatch(article)
	book._select_entry("ledger", "committee")
	book.note.text = "Did publication move the vote?"
	book._save(false)
	var reopened := Book.new(unique, screen.run.scenario.institutions)
	check(reopened.entries.ledger.committee.theory == book.note.text, "JSON theory round trip")
	check(reopened.entries.ledger.committee.clippings[0].body == article.body, "Clipping retains wording")
	screen._close_modal()
	var map := screen.field_map
	map._toggle_pencil()
	map._pick_pin("ledger")
	map._pick_pin("committee")
	check(screen.modal_kind == "notebook" and book.note.text == "Did publication move the vote?", "Draw lead from pins")
	screen._close_modal()
	await process_frame
	await process_frame
	var midpoint: Vector2 = (map._position("ledger") + map._position("committee")) * 0.5
	map._open_line(midpoint)
	check(screen.modal_kind == "notebook" and book.target.get_selected_metadata() == "committee", "Reopen line")
	book.note.text = "Revised"
	book._save(false)
	check(book.feedback.text == "Entry saved.", "Replace JSON on second save")
	book._save(true)
	check(not book.hypotheses().get("ledger", []).has("committee"), "Erase a line")
	DirAccess.remove_absolute(book.path)
	DirAccess.remove_absolute(cfg)
	print("Investigation checks: ", failed, " failures")
	quit(failed)
