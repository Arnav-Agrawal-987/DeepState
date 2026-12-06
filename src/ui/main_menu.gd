extends Control
class_name MainMenu

const UI = preload("res://src/ui/operations_theme.gd")
const SIMULATION := "res://scenes/simulation/simulation.tscn"

var scenario_buttons: Dictionary = {}

const TUTORIAL := "tutorial"
const HOW_TO_PLAY := [
	["The idea", "You run a hidden network inside a small country's institutions: the Government, the Armed Forces, the security service and State Media. Nobody votes for you. You win by owning the right people when it matters."],
	["A day", "Queue orders, then press Advance day. Overnight your orders resolve, the press reports, institutions react and the capital's tension rises. Cash and Bandwidth refill a little every morning."],
	["The top bar", "Cash pays for bribes and operations. Bandwidth is your officers' time: every order spends it. Exposure is how visible you are; it lowers your relevance everywhere. Tension fills toward a crisis. Relevance shows how much your network matters at the likely crisis, against what it needs."],
	["People", "Open the Field desk or an institution's Personnel to see its staff. Recruit with Bribe (greedy people), Persuade (believers), Flatter (the ambitious) or Coerce (anyone whose secret you hold; Dig finds secrets). Intimidate uses fear alone. A frightened source starts with a weak hold. Each card shows the odds. Assets have Hold, which slips over time (Handle restores it), and Heat, which draws their service's attention."],
	["Influence", "Click an institution on the map to open its dossier. Cultivate builds influence there; other operations change stress and strength. Influence where a crisis strikes is what keeps you relevant."],
	["Crises", "When tension fills, a crisis opens at one institution. Each response shows the relevance it would leave you. Pick one at or above the requirement, or the network is finished. The requirement rises with every crisis you survive."],
	["Decisions", "Story decisions are marked as such. They have no relevance check: read the consequences on each choice and pick the trade you can live with."],
	["Favours and plays", "People ask for favours (Field desk, Agenda): deliver and they think better of you, fail and word spreads. Plays (Field desk, Plays) are multi-day operations run through an asset, such as planting a story or wiretapping a rival."],
	["Handling files personally", "Some queued orders show Handle personally. The sheet is built from what is really going on: an intercept names the secret a dig will find, talking points and envelopes depend on the person's file, a mole hunt points at your leakiest source. Solve it and the attempt is settled in your favour; get it wrong and it costs you. You can handle two files a day. Leave a sheet alone and the order runs at its normal odds."],
	["Stories","Story scenarios have chapters with objectives, shown on the map and in the Operation tab, and a finale on a fixed day. Finish the chapters, keep your relevance up, and choose how to win on the night."],
	["Saving", "Ctrl+S saves and Ctrl+R loads; the Run menu has both. One run is kept at a time."],
]

func _ready() -> void:
	theme = UI.make_theme()
	UI.background(self)
	var center := CenterContainer.new()
	add_child(center)
	UI.fill(center)
	var layout := UI.row(center, 24)
	layout.custom_minimum_size.x = 1130
	var identity := UI.stack(layout, 12)
	identity.custom_minimum_size.x = 398
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	UI.illustration(identity, preload("res://assets/noir/night_desk.svg"), Vector2(398, 201))
	UI.label(identity, "REPUBLIC OF NOVARA", 15, Color("#dfbc78"), true)
	var title := UI.label(identity, "DEEPSTATE", 84, UI.SURFACE, true)
	title.add_theme_font_override("font", UI.stencil(800))
	UI.wrap(identity, "By morning the Chronicle will have a name for what happened. Tonight the orders are yours.", 16, UI.SURFACE)
	var tools := UI.row(identity)
	UI.button(tools, "How to play", _show_how_to_play, true)
	# A content-authoring tool, so release builds leave it out.
	UI.button(tools, "Event tree viewer", func(): get_tree().change_scene_to_file("res://scenes/menu/event_tree_viewer.tscn")).visible = OS.is_debug_build()
	UI.button(tools, "Quit", get_tree().quit)
	var sound := get_node_or_null("/root/Sound")
	if sound:
		sound.mood("calm")
		sound.add_toggles(UI.row(identity))

	var selection := UI.panel(layout, 13)
	selection.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(selection, "Choose a scenario", 26, UI.INK, true)
	var list_scroll := UI.scroll(selection)
	list_scroll.custom_minimum_size.y = 430
	var list := UI.stack(list_scroll, 13)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scenarios := ScenarioDefinition.available()
	# The tutorial comes first, then story scenarios, then the rest.
	scenarios.sort_custom(func(a: ScenarioDefinition, b: ScenarioDefinition) -> bool:
		return _menu_rank(a) < _menu_rank(b))
	for scenario in scenarios:
		var entry := UI.panel(list, 7)
		var heading := UI.row(entry)
		UI.label(heading, scenario.title, 22, UI.INK, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if scenario.id == TUTORIAL:
			UI.label(heading, "START HERE", 14, UI.DANGER, true)
		elif scenario.id in CAMPAIGN:
			UI.label(heading, "MISSION %d" % (CAMPAIGN.find(scenario.id) + 1), 14, UI.ACCENT, true)
		UI.wrap(entry, scenario.intro)
		var mode := "Endless campaign" if scenario.hearing.is_empty() else "Timed case  /  Hearing on day %d" % int(scenario.hearing.day)
		if not scenario.plot.is_empty():
			mode = "Story  /  %s  /  finale on day %d" % [scenario.plot.get("title", ""), int(scenario.plot.finale.day)]
		var footer := UI.row(entry)
		UI.label(footer, mode, 14, UI.ACCENT).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scenario_buttons[scenario.id] = UI.button(footer, "Start scenario", _start_scenario.bind(scenario.id), true)
	if scenario_buttons.is_empty():
		UI.wrap(selection, "No valid scenarios were found. Check the Godot output for details.", 15, UI.ALERT)

	var saved := SimulationRun.read_save()
	var can_continue := saved and not saved.is_lost and not saved.case_closed
	var resume := UI.button(selection, "Continue saved run", _continue)
	resume.disabled = not can_continue
	if can_continue:
		var definition := ScenarioDefinition.load_id(saved.region_id)
		resume.text = "Continue  /  %s  /  Day %d" % [definition.title, saved.current_day]
		resume.grab_focus()
	else:
		resume.tooltip_text = "There is no unfinished saved run."
		if scenario_buttons.has(TUTORIAL):
			scenario_buttons[TUTORIAL].grab_focus()
		elif not scenario_buttons.is_empty():
			scenario_buttons.values().front().grab_focus()

## Story order: the tutorial, then the campaign in sequence, then the standalone cases.
const CAMPAIGN := ["novara", "novara_files"]

static func _menu_rank(scenario: ScenarioDefinition) -> int:
	if scenario.id == TUTORIAL:
		return 0
	if scenario.id in CAMPAIGN:
		return 1 + CAMPAIGN.find(scenario.id)
	return 1 + CAMPAIGN.size() + (0 if not scenario.plot.is_empty() else 1)

## A one-page primer: the loop, the numbers on the top bar, and the words the game uses.
func _show_how_to_play() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	add_child(shade)
	UI.fill(shade)
	var center := CenterContainer.new()
	shade.add_child(center)
	UI.fill(center)
	var sheet := UI.panel(center, 10, 22)
	sheet.custom_minimum_size = Vector2(860, 600)
	UI.label(sheet, "How to play", 28, UI.INK, true)
	var body_scroll := UI.scroll(sheet)
	var body := UI.stack(body_scroll, 8)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry: Array in HOW_TO_PLAY:
		UI.label(body, entry[0], 18, UI.ACCENT, true)
		UI.wrap(body, entry[1], 15, UI.INK)
	var footer := UI.row(sheet)
	UI.button(footer, "Start the tutorial", func():
		shade.queue_free()
		_start_scenario(TUTORIAL), true).visible = scenario_buttons.has(TUTORIAL)
	UI.button(footer, "Close", shade.queue_free)

func _start_scenario(id: String) -> void:
	get_tree().set_meta("scenario_id", id)
	get_tree().change_scene_to_file(SIMULATION)

func _continue() -> void:
	get_tree().set_meta("continue_run", true)
	get_tree().change_scene_to_file(SIMULATION)
