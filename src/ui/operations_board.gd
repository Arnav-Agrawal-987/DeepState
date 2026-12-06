extends Control
## Player-facing adapter. Commands and validation belong to SimulationRun.
class_name SimulationRoot

const UI = preload("res://src/ui/operations_theme.gd")
const MAP = preload("res://src/ui/institution_map.gd")
const MAIN_MENU := "res://scenes/menu/main_menu.tscn"
const STAT_NAMES := ["Capacity", "Strength", "Stress", "Influence"]
const STAT_HELP := ["Capacity helps relieve stress each day.", "When stress reaches strength, an institution is under pressure.", "Pressure can spread along dependency links.", "Influence contributes to the network's relevance."]

var run: SimulationRun
var board: VBoxContainer
var case_briefing: Label
var day_label: Label
var metrics: Dictionary = {}
const Notebook = preload("res://src/ui/field_notebook.gd")
var notebook: Notebook
var field_map: MAP
var selected_id := ""
const SiteFile = preload("res://src/ui/site_file.gd")
var site_thumb: TextureRect
var street_address: Label
var institution_title: Label
var influence_meter: ProgressBar
var institution_stats: HBoxContainer
var stat_values: Array[Label] = []
var institution_dossier: VBoxContainer
var map_briefing: VBoxContainer
var briefing_text: Label
var operation_scroll: ScrollContainer
var operation_list: VBoxContainer
var action_buttons: Dictionary = {}
const Desk = preload("res://src/ui/dispatch_desk.gd")
const Covert = preload("res://src/ui/covert_desk.gd")
const AgentPortrait = preload("res://src/ui/agent_portrait.gd")
var covert_button: Button
var covert_line: Label
var covert_view := ""
var covert_person := ""
var plot_tracker: Label
var bulletin: HBoxContainer
var acknowledged_day := -1
var network_button: Button
var network_buttons: Dictionary = {}
var operation_reasons: Dictionary = {}
var operation_cards: Dictionary = {}
var empty_operations: Label
var cancel_button: Button
const Sheet = preload("res://src/ui/fieldwork_sheet.gd")
var prepare_order: Button
var scheduled: Label
var status: Label
var next_day: Label
var advance_button: Button
var modal: Control
var modal_title: Label
var modal_content: VBoxContainer
var modal_footer: HBoxContainer
var crisis_choices: VBoxContainer
var response_buttons: Dictionary = {}
var modal_kind := ""
var previous_focus: Control

func _ready() -> void:
	theme = UI.make_theme()
	UI.background(self)
	var scenario_id: String = get_tree().get_meta("scenario_id", ScenarioDefinition.DEFAULT_ID)
	var saved: RegionSaveState
	if get_tree().has_meta("scenario_id"):
		get_tree().remove_meta("scenario_id")
	if get_tree().has_meta("continue_run"):
		get_tree().remove_meta("continue_run")
		saved = SimulationRun.read_save()
		if saved:
			scenario_id = saved.region_id
	var definition := ScenarioDefinition.load_id(scenario_id)
	if not definition:
		var error := UI.panel(self)
		UI.label(error, "Cannot open scenario " + scenario_id)
		UI.button(error, "Main menu", _main_menu)
		return
	run = SimulationRun.new(definition, saved)
	notebook = Notebook.new(run.scenario.id, run.scenario.institutions)
	notebook.changed.connect(_refresh_actions)
	_build_board()
	_build_modal()
	_refresh()
	_show_crisis()


func _build_board() -> void:
	var inset := MarginContainer.new()
	add_child(inset)
	UI.fill(inset)
	for side in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 14)
	board = UI.stack(inset, 8)

	var mast := PanelContainer.new()
	mast.add_theme_stylebox_override("panel", UI.box(Color("#302f28"), UI.INK, 6))
	board.add_child(mast)
	var header := UI.row(mast)
	UI.illustration(header, preload("res://icon.svg"), Vector2(42, 42))
	var identity := UI.stack(header, 0)
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var wordmark := UI.label(identity, "DEEPSTATE  /  OPERATIONS", 15, Color("#dcc383"))
	wordmark.add_theme_font_override("font", UI.stencil(700))
	UI.label(identity, run.scenario.title, 24, UI.SURFACE, true)
	day_label = UI.label(header, "", 21, Color("#dcc383"), true)
	day_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if not run.network_operations().is_empty():
		network_button = UI.button(header, "Network", _show_network)
	if CovertLayer.enabled(run):
		covert_button = UI.button(header, "Field desk", _show_covert.bind("story" if Plot.enabled(run) else "agenda"))
	UI.button(header, "Briefing", _show_briefing)
	UI.button(header, "Notebook", _show_notebook)
	UI.button(header, "Press", _show_edition)
	UI.button(header, "Run menu", _show_menu)

	var summary := UI.row(board, 8)
	_add_metric(summary, "Cash", "Funds available for operations.")
	_add_metric(summary, "Bandwidth", "Effort available for operations. It replenishes each day.")
	_add_metric(summary, "Exposure", "Higher exposure reduces network relevance.")
	if run.scenario.hearing.is_empty():
		_add_metric(summary, "Tension", "A crisis begins when tension reaches the displayed threshold.")
	_add_metric(summary, "Relevance", "Influence across the region and near the response site, reduced by exposure.")

	var workspace := UI.row(board, 10)
	workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	field_map = MAP.new()
	field_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workspace.add_child(field_map)
	field_map.configure(run.scenario.id, run.scenario.institutions)
	field_map.institution_selected.connect(_select_institution)
	field_map.lead_opened.connect(_open_lead)

	var operations := UI.panel(workspace, 8)
	var inspector := operations.get_parent() as PanelContainer
	inspector.custom_minimum_size.x = 410
	map_briefing = UI.stack(operations, 10)
	var handler := UI.row(map_briefing, 12)
	UI.illustration(handler, preload("res://assets/noir/handler.svg"), Vector2(80, 58))
	UI.label(handler, "Handler briefing", 21, UI.INK, true)
	case_briefing = UI.wrap(map_briefing, "", 14, UI.ACCENT)
	briefing_text = UI.wrap(map_briefing, "", 15)
	plot_tracker = UI.wrap(map_briefing, "", 13, UI.INK)
	plot_tracker.visible = Plot.enabled(run)
	if Plot.enabled(run):
		UI.button(map_briefing, "Open the operation file", _show_covert.bind("story"))
	if not Plot.enabled(run):
		UI.wrap(map_briefing, "Select an institution on the map to see your influence there and plan an operation.", 14)

	institution_dossier = UI.stack(operations, 8)
	institution_dossier.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dossier_header := UI.row(institution_dossier)
	UI.button(dossier_header, "Site file", _show_site_file).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if CovertLayer.enabled(run):
		UI.button(dossier_header, "Personnel", _show_covert.bind("personnel"), true)
	UI.button(dossier_header, "Locate", func(): field_map.focus_site(selected_id))
	UI.button(dossier_header, "Close", _select_institution.bind(""))
	var site_line := UI.row(institution_dossier, 10)
	site_thumb = SiteFile.picture(site_line, Vector2(86, 63))
	var identity_column := UI.stack(site_line, 2)
	identity_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	institution_title = UI.wrap(identity_column, "", 21, UI.INK)
	street_address = UI.wrap(identity_column, "", 13, UI.ACCENT)
	institution_title.add_theme_font_override("font", SiteFile.SERIF)
	influence_meter = ProgressBar.new()
	influence_meter.show_percentage = false
	influence_meter.custom_minimum_size.y = 5
	influence_meter.add_theme_stylebox_override("background", UI.box(Color("#d0c7af"), UI.EDGE))
	influence_meter.add_theme_stylebox_override("fill", UI.box(UI.ACCENT, UI.ACCENT))
	institution_dossier.add_child(influence_meter)
	institution_stats = UI.row(institution_dossier, 8)
	_build_institution_stats()
	covert_line = UI.wrap(institution_dossier, "", 13, UI.ACCENT)
	covert_line.visible = CovertLayer.enabled(run)
	UI.label(institution_dossier, "Operations", 18, UI.INK, true)
	operation_scroll = UI.scroll(institution_dossier)
	operation_list = UI.stack(operation_scroll, 7)
	operation_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	empty_operations = UI.wrap(operation_list, "No operations are available for this institution.")
	for key: String in run.scenario.operations:
		if not run.operation_is_network(key):
			_add_operation(key)
	scheduled = UI.wrap(institution_dossier, "", 14, UI.ACCENT)
	prepare_order = UI.button(institution_dossier, "Handle personally", _prepare_order)
	cancel_button = UI.button(institution_dossier, "Cancel operation", _cancel_order)

	status = UI.wrap(operations, "", 13, UI.MUTED)
	status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	status.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	status.custom_minimum_size.y = 39
	status.max_lines_visible = 2
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var footer := UI.row(board, 12)
	bulletin = UI.row(footer, 6)
	next_day = UI.label(footer, "", 14, UI.SURFACE)
	next_day.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_day.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	next_day.clip_text = true
	next_day.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	advance_button = UI.button(footer, "Advance day", _advance_day, true)
	advance_button.custom_minimum_size.x = 190

func _add_metric(parent: Node, title: String, hint: String) -> void:
	var frame := UI.panel(parent, 0, 6)
	frame.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.get_parent().tooltip_text = hint
	var tile := UI.row(frame, 8)
	var caption := UI.label(tile, title.to_upper(), 12, UI.MUTED, true)
	caption.tooltip_text = hint
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := UI.label(tile, "", 18, UI.INK, true)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.tooltip_text = hint
	metrics[title] = value

func _build_institution_stats() -> void:
	for i in STAT_NAMES.size():
		var column := UI.stack(institution_stats, 1)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(column, STAT_NAMES[i], 12, UI.MUTED).tooltip_text = STAT_HELP[i]
		var value := UI.label(column, "", 18, UI.INK, true)
		value.tooltip_text = STAT_HELP[i]
		stat_values.append(value)

func _add_operation(key: String) -> void:
	var action: Dictionary = run.scenario.operations[key]
	var card := UI.panel(operation_list, 4, 8)
	var button := UI.button(card, action.title, _queue_order.bind(key))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.tooltip_text = "\n".join(_effect_details(action.get("effects", {})))
	UI.label(card, _cost(action), 13, UI.ACCENT, true)
	UI.wrap(card, action.description, 14)
	operation_reasons[key] = UI.wrap(card, "", 13, UI.ALERT)
	action_buttons[key] = button
	operation_cards[key] = card.get_parent()

func _select_institution(id: String) -> void:
	var previous := selected_id
	selected_id = id
	_refresh_actions()
	operation_scroll.scroll_vertical = 0
	if id.is_empty():
		field_map.focus_marker(previous)

func _queue_order(key: String) -> void:
	if run.queue_order(selected_id, key):
		_sound("stamp")
		_refresh()
		cancel_button.grab_focus()

func _prepare_order() -> void:
	var sheet := Fieldwork.for_order(run, selected_id)
	if not sheet.is_empty():
		_show_sheet(sheet, _close_modal)

func _prepare_network_order() -> void:
	var sheet := Fieldwork.for_order(run, SimulationRun.NETWORK)
	if not sheet.is_empty():
		_show_sheet(sheet, _show_network)

func _open_covert_sheet(owner: String, is_play: bool) -> void:
	var sheet := Fieldwork.for_covert(run, owner, is_play)
	if not sheet.is_empty():
		_show_sheet(sheet, _show_covert.bind(covert_view))

func _open_tip(item: Dictionary) -> void:
	var sheet := Fieldwork.for_tip(run, item)
	if sheet.is_empty():
		return
	_show_sheet(sheet, _show_edition.bind(int(item.day)))
	var pin := UI.button(modal_footer, "File source note", func():
		var clip := item.duplicate()
		clip.title = "Source note / " + str(item.title)
		clip.body = sheet.lead
		_quote_dispatch(clip))
	pin.visible = sheet.status == "solved"
	var view := modal_content.get_child(0)
	view.changed.connect(func(): pin.visible = sheet.status == "solved")

func _show_sheet(sheet: Dictionary, back: Callable) -> void:
	_open_modal("fieldwork", Sheet.TITLES[sheet.game])
	var view := Sheet.new()
	modal_content.add_child(view)
	view.show_sheet(sheet)
	UI.button(modal_footer, "Put down sheet", back)

func _cancel_order() -> void:
	run.cancel_order(selected_id)
	_refresh()
	field_map.focus_marker(selected_id)

func _advance_day() -> void:
	var reports := run.state.dispatches.size()
	if run.advance_day():
		_sound("advance")
		# One cue for the night's news, after the teletype bell. A crisis or decision has its own.
		var sound := get_node_or_null("/root/Sound")
		if sound and run.is_planning():
			var cue: String = sound.news_cue(run.state.dispatches.slice(reports))
			if not cue.is_empty():
				sound.play(cue, 0.75)
		_refresh()
		_show_crisis()

func _refresh() -> void:
	var state := run.state
	_music_for_state()
	var hearing := run.scenario.hearing
	var center: String = run.epicenter() if hearing.is_empty() else hearing.institution
	day_label.text = "Day %02d" % state.current_day
	metrics.Cash.text = "$%.0f" % state.get_currency("cash")
	metrics.Bandwidth.text = "%.0f / %.0f" % [state.get_currency("bandwidth"), run.scenario.currencies.bandwidth.max]
	metrics.Exposure.text = "%.0f%%" % state.get_currency("exposure")
	metrics.Relevance.text = "%.1f / %.1f" % [run.relevance(center), run.required_relevance()]
	metrics.Relevance.add_theme_color_override("font_color", UI.ACCENT if run.relevance(center) >= run.required_relevance() else UI.ALERT)
	if hearing.is_empty():
		metrics.Tension.text = "%.0f / %.0f" % [state.global_tension, run.tuning.tension_limit]
		case_briefing.text = "Likely crisis epicenter  /  %s" % run.institution_name(center)
		briefing_text.text = run.scenario.intro
	else:
		case_briefing.text = "Hearing on day %d" % int(hearing.day)
		briefing_text.text = hearing.briefing
	status.text = state.run_history[0]
	if Plot.enabled(run):
		plot_tracker.text = Covert.tracker(run)
	status.tooltip_text = status.text
	_refresh_bulletin()
	var forecast := "Next day  /  +$%.0f cash  ·  +%.0f bandwidth" % [run.tuning.daily_cash, run.tuning.daily_bandwidth]
	var network_order: String = state.orders.get(SimulationRun.NETWORK, "")
	if not network_order.is_empty():
		forecast += "  ·  Network: " + str(run.scenario.operations[network_order].title)
	if network_button:
		network_button.disabled = not run.is_planning()
		network_button.text = "Network" if network_order.is_empty() else "Network (1)"
	next_day.text = forecast if run.is_planning() else "Resolve the current response to continue."
	advance_button.disabled = not run.is_planning()
	var count := state.orders.size()
	if CovertLayer.enabled(run):
		count += state.covert.orders.size()
		var waiting := CovertLayer.offers(run).size()
		var owed := CovertLayer.favours(run).size()
		covert_button.text = "Field desk" if waiting + owed == 0 else "Field desk (%d)" % (waiting + owed)
		covert_button.disabled = not run.is_planning()
		if not state.covert.plays.is_empty():
			forecast += "  ·  %d plays running" % state.covert.plays.size()
			next_day.text = forecast if run.is_planning() else next_day.text
	advance_button.text = "Advance day" if count == 0 else "Advance day  /  %d queued" % count
	_refresh_actions()

func _refresh_actions() -> void:
	var id := selected_id
	field_map.update_state(id, notebook.hypotheses(), run.state.institutions, run.state.orders)
	map_briefing.visible = id.is_empty()
	institution_dossier.visible = not id.is_empty()
	status.visible = id.is_empty()
	status.size_flags_vertical = Control.SIZE_EXPAND_FILL if id.is_empty() else Control.SIZE_FILL
	if id.is_empty():
		return
	var site: Dictionary = field_map.sheet.site_details.get(id, {})
	site_thumb.texture = SiteFile.plate(site.get("plate", ""))
	site_thumb.visible = site_thumb.texture != null
	street_address.text = site.get("address", "")
	street_address.visible = not street_address.text.is_empty()
	institution_title.text = run.institution_name(id)
	var stats := run.state.get_institution_state(id)
	for i in STAT_NAMES.size():
		var stat: String = STAT_NAMES[i].to_lower()
		stat_values[i].text = "%.0f" % stats[stat]
		if run.state.previous_readings.has(id):
			var previous: float = run.state.previous_readings[id][stat]
			if roundi(previous) != roundi(stats[stat]):
				stat_values[i].text = "%.0f → %.0f" % [previous, stats[stat]]
			stat_values[i].tooltip_text = "Yesterday %.1f / Today %.1f" % [previous, stats[stat]]
	stat_values[2].add_theme_color_override("font_color", UI.DANGER if stats.stress >= stats.strength else UI.INK)
	stat_values[3].add_theme_color_override("font_color", UI.ACCENT)
	influence_meter.value = stats.influence
	if CovertLayer.enabled(run):
		covert_line.text = Covert.dossier_line(run, id)
	influence_meter.tooltip_text = "Influence %.0f / 100" % stats.influence
	var queued: String = run.state.orders.get(id, "")
	scheduled.text = "Scheduled for tomorrow  /  " + str(run.scenario.operations[queued].title) if not queued.is_empty() else "Queued operations resolve the next day."
	prepare_order.visible = run.is_planning() and not Fieldwork.assignment(queued).is_empty()
	var desk_time := Fieldwork.attention_problem(run, run.state.order_fieldwork.get(id, {}))
	prepare_order.disabled = not desk_time.is_empty()
	prepare_order.tooltip_text = desk_time if not desk_time.is_empty() else "%d of %d personal files left today." % [Fieldwork.attention_left(run), Fieldwork.DAILY_ATTENTION]
	cancel_button.visible = not queued.is_empty()
	cancel_button.disabled = not run.is_planning()
	var count := 0
	var available_index := 0
	for key: String in action_buttons:
		var action: Dictionary = run.scenario.operations[key]
		var matches: bool = not id.is_empty() and action.get("target", id) == id
		operation_cards[key].visible = matches
		if not matches:
			continue
		count += 1
		var reason := run.order_problem(id, key)
		if reason.is_empty() or queued == key:
			operation_list.move_child(operation_cards[key], available_index)
			available_index += 1
		action_buttons[key].disabled = not reason.is_empty()
		operation_reasons[key].text = "Scheduled" if queued == key else reason
		operation_reasons[key].visible = queued == key or not reason.is_empty()
	empty_operations.visible = count == 0

func _build_modal() -> void:
	modal = Control.new()
	add_child(modal)
	UI.fill(modal)
	var dim := ColorRect.new()
	dim.color = Color("#211e17c9")
	modal.add_child(dim)
	UI.fill(dim)
	var center := CenterContainer.new()
	modal.add_child(center)
	UI.fill(center)
	var shell := UI.panel(center, 12)
	shell.get_parent().custom_minimum_size = Vector2(960, 640)
	modal_title = UI.label(shell, "", 25, UI.INK, true)
	var scroll := UI.scroll(shell)
	modal_content = UI.stack(scroll, 9)
	modal_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_footer = UI.row(shell)
	modal.hide()

func _open_modal(kind: String, title: String) -> void:
	if kind != "crisis" and (not modal.visible or kind != modal_kind):
		_sound("paper")
	if not modal.visible:
		previous_focus = get_viewport().gui_get_focus_owner()
	modal_kind = kind
	modal_title.text = title
	UI.clear(modal_content)
	UI.clear(modal_footer)
	board.process_mode = Node.PROCESS_MODE_DISABLED
	modal.show()
	var scroll := modal_content.get_parent() as ScrollContainer
	scroll.scroll_vertical = 0

func _close_modal(restore_focus: bool = true) -> void:
	modal.hide()
	modal_kind = ""
	board.process_mode = Node.PROCESS_MODE_INHERIT
	if restore_focus and is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():
		previous_focus.grab_focus()

func _show_menu() -> void:
	_open_modal("menu", "Run menu")
	UI.wrap(modal_content, "Save your current run to resume it from the main menu. Leaving without saving discards progress since your last save.")
	UI.button(modal_content, "Save run  /  Ctrl+S", _save_run)
	UI.button(modal_content, "Load saved run  /  Ctrl+R", _load_run)
	UI.button(modal_content, "Main menu", _main_menu)
	UI.button(modal_content, "Quit to desktop", get_tree().quit)
	var sound := get_node_or_null("/root/Sound")
	if sound:
		sound.add_toggles(UI.row(modal_content))
	_close_button("Resume")

func _show_briefing() -> void:
	_open_modal("briefing", "Scenario briefing")
	UI.label(modal_content, case_briefing.text, 16, UI.ACCENT, true)
	UI.wrap(modal_content, briefing_text.text, 17, UI.INK)
	_close_button("Back to map")

func _refresh_bulletin() -> void:
	UI.clear(bulletin)
	var notices := 0
	var reports := 0
	var story := 0
	var headline := ""
	for item in run.state.dispatches:
		if item.day != run.state.current_day:
			continue
		if item.kind == "notice":
			notices += 1
		elif item.kind == "covert":
			reports += 1
		elif item.kind == "plot":
			story += 1
		else:
			headline = item.title
	bulletin.visible = acknowledged_day != run.state.current_day and (notices > 0 or reports > 0 or story > 0 or not headline.is_empty())
	if not bulletin.visible:
		return
	if story > 0:
		UI.button(bulletin, "Operation file (%d)" % story, _show_covert.bind("story"), true)
	if notices > 0:
		UI.button(bulletin, "Institutional mail (%d)" % notices, _show_inbox, true)
	if reports > 0:
		UI.button(bulletin, "Field reports (%d)" % reports, _show_covert.bind("reports"), true)
	if not headline.is_empty():
		var clipping := UI.button(bulletin, "Extra / " + headline, _show_edition)
		clipping.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		clipping.custom_minimum_size.x = 220
		clipping.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		clipping.clip_text = true
		clipping.tooltip_text = headline
	UI.button(bulletin, "Dismiss", func():
		acknowledged_day = run.state.current_day
		bulletin.hide())

func _show_edition(day: int = -1) -> void:
	var days: Array[int] = []
	for item in run.state.dispatches:
		if item.kind == "press" and item.day not in days:
			days.append(item.day)
	if day < 0:
		day = days.back() if not days.is_empty() else run.state.current_day
	_open_modal("press", "Press archive")
	Desk.edition(modal_content, run.state.dispatches, day, _quote_dispatch, false, _open_tip)
	if days.size() > 1:
		UI.button(modal_content, "Compare editions", _compare_editions.bind(days, day))
	var index := days.find(day)
	if index > 0:
		UI.button(modal_footer, "Earlier edition", _show_edition.bind(days[index - 1]))
	if index >= 0 and index + 1 < days.size():
		UI.button(modal_footer, "Later edition", _show_edition.bind(days[index + 1]))
	UI.button(modal_footer, "Private mail", _show_inbox)
	UI.button(modal_footer, "Run history", _show_history)
	_close_button("Back to map")

func _compare_editions(days: Array[int], day: int) -> void:
	_open_modal("compare", "Compare editions")
	Desk.comparison(modal_content, run.state.dispatches, days, day, _quote_dispatch)
	UI.button(modal_footer, "Return to edition", _show_edition.bind(day))
	_close_button("Back to map")

func _show_inbox() -> void:
	_open_modal("inbox", "Institutional correspondence")
	Desk.inbox(modal_content, run.state.dispatches, _locate_sender)
	UI.button(modal_footer, "Newspaper", _show_edition)
	_close_button("Back to map")

func _locate_sender(id: String) -> void:
	_close_modal(false)
	_select_institution(id)
	field_map.focus_site(id)

func _show_history() -> void:
	_open_modal("history", "Run history")
	for message: String in run.state.run_history:
		UI.wrap(UI.panel(modal_content, 0), message, 15, UI.INK)
	_close_button("Back to map")

func _show_network() -> void:
	_open_modal("network", "Network operations")
	network_buttons.clear()
	UI.wrap(modal_content, "Queue one network operation alongside your institutional moves. Both draw from the same cash and bandwidth.")
	var queued: String = run.state.orders.get(SimulationRun.NETWORK, "")
	for key in run.network_operations():
		var entry: Dictionary = run.scenario.operations[key]
		var card := UI.panel(modal_content, 6)
		var button := UI.button(card, "%s  /  %s" % [entry.title, _cost(entry)], _queue_network_order.bind(key))
		var reason := run.order_problem(SimulationRun.NETWORK, key)
		button.disabled = not reason.is_empty()
		button.tooltip_text = "\n".join(_effect_details(entry.get("effects", {})))
		network_buttons[key] = button
		UI.wrap(card, entry.description, 14)
		if queued == key:
			if not Fieldwork.assignment(key).is_empty():
				var handle := UI.button(card, "Handle personally", _prepare_network_order)
				var desk_time := Fieldwork.attention_problem(run, run.state.order_fieldwork.get(SimulationRun.NETWORK, {}))
				handle.disabled = not desk_time.is_empty() or (Fieldwork.assignment(key).game == "mole" and CovertLayer.assets(run).size() < 3)
				handle.tooltip_text = desk_time if not desk_time.is_empty() else "Needs at least three assets to hunt among."
			UI.button(card, "Cancel scheduled operation", _cancel_network_order)
		elif not reason.is_empty():
			UI.wrap(card, reason, 13, UI.ALERT)
	_close_button("Back to map")

func _queue_network_order(key: String) -> void:
	if run.queue_order(SimulationRun.NETWORK, key):
		_sound("stamp")
		_refresh()
		_show_network()

func _cancel_network_order() -> void:
	run.cancel_order(SimulationRun.NETWORK)
	_refresh()
	_show_network()

func _show_site_file() -> void:
	_open_modal("site_file", "Institution file")
	var site: Dictionary = field_map.sheet.site_details.get(selected_id, {})
	SiteFile.open(modal_content, selected_id, run.institution_name(selected_id), site,
		run.state.dispatches, notebook.entries, notebook.names, _quote_dispatch)
	UI.button(modal_footer, "Write observation", _show_notebook)
	_close_button("Back to map")

func _quote_dispatch(item: Dictionary) -> void:
	var origin: String = item.source if notebook.names.has(item.source) else selected_id
	_open_notebook(origin, "", item)

func _open_lead(origin: String, partner: String) -> void:
	_open_notebook(origin, partner)

func _show_notebook() -> void:
	_open_notebook(selected_id)

func _open_notebook(origin: String, partner: String = "", clipping: Dictionary = {}) -> void:
	_open_modal("notebook", "Field notebook")
	notebook.open(modal_content, origin, run.state.current_day, run.state.institutions,
		run.state.previous_readings, partner, clipping)
	_close_button("Back to map")

## The field desk: personnel files for the selected institution, plays, the agenda and field reports.
func _show_covert(view: String) -> void:
	if view == "personnel" and selected_id.is_empty():
		view = "agenda"
	var scroll := modal_content.get_parent() as ScrollContainer
	var keep := scroll.scroll_vertical if modal_kind == "covert" and view == covert_view else 0
	covert_view = view
	var titles := {"story": "Operation file  /  " + str(run.scenario.plot.get("title", "")),
		"personnel": "Personnel  /  " + (run.institution_name(selected_id) if not selected_id.is_empty() else ""),
		"plays": "Field desk  /  Plays", "agenda": "Field desk  /  Agenda and favours", "reports": "Field desk  /  Field reports"}
	_open_modal("covert", titles[view])
	var tabs := UI.row(modal_content, 6)
	var keys := ["story", "agenda", "plays", "reports"] if Plot.enabled(run) else ["agenda", "plays", "reports"]
	for key: String in keys:
		var tab := UI.button(tabs, {"story": "Operation", "agenda": "Agenda", "plays": "Plays (%d)" % run.state.covert.plays.size(), "reports": "Reports"}[key],
			_show_covert.bind(key), key == view)
		tab.disabled = key == view
	if not selected_id.is_empty():
		var tab := UI.button(tabs, "Staff: " + run.institution_name(selected_id), _show_covert.bind("personnel"), view == "personnel")
		tab.disabled = view == "personnel"
		tab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_content.add_child(HSeparator.new())
	match view:
		"story":
			Covert.story(modal_content, run, _open_person)
		"personnel":
			Covert.personnel(modal_content, run, selected_id, _covert_act, covert_person, _select_person, _open_covert_sheet)
		"plays":
			Covert.plays(modal_content, run, _covert_act, _open_covert_sheet)
		"agenda":
			Covert.agenda(modal_content, run, _covert_act)
		"reports":
			Covert.field_reports(modal_content, run, _open_personnel)
	_close_button("Back to map")
	if keep > 0:
		await get_tree().process_frame
		scroll.scroll_vertical = keep

## Runs a covert command, then refreshes the board and the open view.
func _covert_act(command: Callable) -> void:
	_sound("stamp")
	command.call()
	_refresh()
	_show_covert(covert_view)

func _select_person(pid: String) -> void:
	covert_person = pid
	_show_covert("personnel")

func _open_person(institution: String, pid: String) -> void:
	covert_person = pid
	_open_personnel(institution)

func _open_personnel(id: String) -> void:
	_select_institution(id)
	field_map.focus_site(id)
	_show_covert("personnel")

## Effects and music go through the Sound autoload, which is absent in some tools.
func _sound(cue: String) -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound:
		sound.play(cue)

func _mood(name: String) -> void:
	var sound := get_node_or_null("/root/Sound")
	if sound:
		sound.mood(name)

## Calm while planning; tense when tension nears its limit, in a crisis, or in the days before a finale.
func _music_for_state() -> void:
	if run.is_finished():
		return
	var near_vote := Plot.enabled(run) and Plot.finale_pending(run) and run.state.current_day >= Plot.vote_day(run) - 3
	var danger: bool = not run.state.active_crisis.is_empty() and not run.crisis_node().get("dilemma", false)
	var tense: bool = danger or near_vote or run.state.global_tension >= 0.75 * float(run.tuning.tension_limit)
	_mood("tense" if tense else "calm")

func _close_button(title: String) -> void:
	UI.button(modal_footer, title, _close_modal, true).grab_focus()

func _show_crisis() -> void:
	if run.is_planning():
		_close_modal(false)
		return
	if run.is_finished():
		var ending := "Network dismantled" if run.state.is_lost else "The network survives"
		if Plot.is_won(run):
			ending = str(run.scenario.plot.get("victory", {}).get("title", "Victory")) + "  /  You won"
		_open_modal("crisis", ending)
		_mood("")
		var lost: bool = run.state.is_lost and not Plot.is_won(run)
		var sound := get_node_or_null("/root/Sound")
		if sound:
			sound.play_once("defeat" if lost else "victory", "end:%d" % run.state.current_day)
		UI.wrap(modal_content, run.state.run_history[0], 18, UI.INK)
		if Plot.is_won(run):
			UI.label(modal_content, "Won on day %d  /  Crises survived  %d  /  Assets  %d" % [run.state.current_day,
				run.state.crises_survived, CovertLayer.assets(run).size()], 16, UI.ACCENT, true)
			UI.label(modal_content, "The people who decided the night", 17, UI.INK, true)
			var cabinet := HFlowContainer.new()
			cabinet.add_theme_constant_override("h_separation", 10)
			modal_content.add_child(cabinet)
			var senior := CovertLayer.assets(run).filter(func(p: Dictionary): return int(p.rank) >= 2)
			senior.sort_custom(func(a: Dictionary, b: Dictionary): return int(a.rank) > int(b.rank))
			for person: Dictionary in senior.slice(0, 6):
				var column := UI.stack(cabinet, 2)
				column.add_child(AgentPortrait.make(person, CovertLayer.kind(run, person.institution), Vector2(104, 130)))
				UI.label(column, person.name, 13, UI.INK, true)
				UI.label(column, person.title, 11, UI.MUTED)
		elif run.scenario.hearing.is_empty():
			UI.label(modal_content, "Days survived  %d  /  Crises survived  %d" % [run.state.high_score, run.state.crises_survived], 16, UI.MUTED)
			if Plot.enabled(run):
				UI.label(modal_content, "%s  /  chapters finished %d of %d  /  %s day %d" % [run.scenario.plot.title,
					run.state.plot.done.size(), Plot.chapters(run).size(), Plot.finale_label(run).to_lower(), Plot.vote_day(run)], 15, UI.ACCENT)
				UI.wrap(modal_content, "The walkthrough in NOVARA_WALKTHROUGH.md explains each chapter and the common ways runs are lost.", 14)
		UI.button(modal_footer, "Retry scenario", _restart, true).grab_focus()
		UI.button(modal_footer, "Main menu", _main_menu)
		return

	var node := run.crisis_node()
	var center: String = run.state.active_crisis.epicenter
	_open_modal("crisis", node.title)
	var sound := get_node_or_null("/root/Sound")
	if sound:
		# A crisis sounds the alarm; a story decision rings the phone. Once per stage.
		sound.play_once("phone" if node.get("dilemma", false) else "crisis", "%d:%s" % [run.state.current_day, node.id])
	UI.wrap(modal_content, node.description, 16, UI.INK)
	if node.get("dilemma", false):
		UI.wrap(modal_content, "A decision  /  %s  /  no relevance check" % run.institution_name(center), 15, UI.ACCENT)
	else:
		UI.wrap(modal_content, "%s  /  %.1f current relevance  /  %.1f required" % [
			run.institution_name(center), run.relevance(center), run.required_relevance()], 15, UI.ACCENT)
	crisis_choices = UI.stack(modal_content, 8)
	var focus_target: Button
	var responses := run.crisis_choices()
	var indices := run.legal_responses()
	for index in responses.size():
		if not indices.has(index):
			indices.append(index)
	response_buttons.clear()
	for index in indices:
		var response: Dictionary = responses[index]
		var card := UI.panel(crisis_choices, 5, 8)
		var button := UI.button(card, "%s  /  %s" % [response.title, _cost(response)], _resolve_crisis.bind(index))
		response_buttons[index] = button
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UI.wrap(card, response.description, 14)
		var reason := run.crisis_problem(response)
		button.disabled = not reason.is_empty()
		if button.disabled:
			UI.wrap(card, reason, 13, UI.ALERT)
		elif node.get("dilemma", false):
			var consequences := _effect_details(response.get("effects", {}))
			var people := Plot.describe_people(run, response.get("people", {}))
			if not people.is_empty():
				consequences.append(people)
			UI.wrap(card, "Consequences  /  " + ("; ".join(consequences) if not consequences.is_empty() else "none you can see"), 14, UI.ACCENT)
			if not focus_target:
				focus_target = button
		else:
			var score := run.projected_relevance(response)
			var survives := score >= run.required_relevance()
			var staged: bool = response.has("next")
			UI.wrap(card, "%s%.1f %s  /  %s" % ["Leads to the next stage  /  " if staged else "", score,
				"best reachable relevance" if staged else "projected relevance",
				("Survival still possible" if survives else "Network lost whatever follows") if staged
				else ("Network survives" if survives else "Network lost")], 14, UI.ACCENT if survives else UI.DANGER)
			if not focus_target:
				focus_target = button
		var details := _effect_details(response.get("effects", {}))
		var outcome: Dictionary = run.scenario.outcomes.get(response.get("outcome", ""), {})
		details.append_array(_effect_details(outcome.get("effects", {})))
		button.tooltip_text = "\n".join(details)
	if focus_target:
		focus_target.grab_focus()

func _resolve_crisis(index: int) -> void:
	if run.resolve_crisis(index):
		_refresh()
		_show_crisis()
		if run.is_planning():
			advance_button.grab_focus()

func _restart() -> void:
	acknowledged_day = -1
	run = SimulationRun.new(run.scenario)
	selected_id = ""
	_refresh()
	_show_crisis()

func _main_menu() -> void:
	get_tree().change_scene_to_file(MAIN_MENU)

func _save_run() -> void:
	if run.is_finished():
		return
	var result := run.save_run()
	if modal_kind == "menu":
		_close_modal()
	status.show()
	status.text = "Run saved." if result == OK else "Save failed (%s)." % error_string(result)
	status.tooltip_text = status.text

func _load_run() -> void:
	var saved := SimulationRun.read_save()
	if saved and saved.region_id == run.scenario.id:
		acknowledged_day = -1
		run = SimulationRun.new(run.scenario, saved)
		_refresh()
		_show_crisis()
		field_map.focus_marker(selected_id)
	else:
		var message := "No saved run for this scenario. Use Continue to load the last saved scenario."
		if modal_kind == "menu":
			_close_modal()
		status.show()
		status.text = message
		status.tooltip_text = message

func _unhandled_input(event: InputEvent) -> void:
	if not run:
		return
	if event.is_action_pressed("ui_cancel"):
		if modal_kind == "crisis":
			return
		if modal.visible:
			_close_modal()
		else:
			_show_menu()
	elif event.is_action_pressed("ui_save"):
		_save_run()
	elif event.is_action_pressed("ui_load"):
		_load_run()
	else:
		return
	get_viewport().set_input_as_handled()

func _cost(entry: Dictionary) -> String:
	var cost: Dictionary = entry.get("cost", {})
	return "$%.0f / %.0f BW" % [cost.get("cash", 0.0), cost.get("bandwidth", 0.0)]
func _effect_details(effects: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for scope: String in effects:
		if scope in ["facts", "dependencies"]:
			continue
		if scope == "institutions":
			for id: String in effects[scope]:
				for stat: String in effects[scope][id]:
					lines.append("%s %+.0f at %s" % [stat.capitalize(), effects[scope][id][stat], run.institution_name(id)])
			continue
		var label: String = {"all": " at all institutions", "target": " at target", "global": ""}[scope]
		for stat: String in effects[scope]:
			lines.append("%s %+.0f%s" % [stat.capitalize(), effects[scope][stat], label])
	return lines


