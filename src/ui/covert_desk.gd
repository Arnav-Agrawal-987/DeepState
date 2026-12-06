extends RefCounted
## Layouts for the person-level layer: personnel files, plays, the agenda (calendar and favours) and
## field reports. Every command goes through CovertLayer; `act` runs a command, then the board
## refreshes and rebuilds the current view.
const UI = preload("res://src/ui/operations_theme.gd")

const VERB_ORDER := ["bribe", "persuade", "flatter", "coerce", "intimidate", "dig", "leak", "sell", "pay", "handle", "exfiltrate", "burn", "kill_asset"]
const ASSET_VERBS := ["handle", "dig", "leak", "sell", "pay", "exfiltrate", "burn", "kill_asset"]
const NEUTRAL_VERBS := ["bribe", "persuade", "flatter", "coerce", "intimidate", "dig", "leak", "sell", "pay"]
const TRAITS := ["loyalty", "greed", "ideology", "fear", "ambition"]
const METHOD_NAMES := {"money": "Money", "ideology": "Ideology", "coercion": "Coercion", "ego": "Ego"}
const HOT := 50.0
const Portrait = preload("res://src/ui/agent_portrait.gd")
const TRAIT_HELP := {"loyalty": "Loyal people resist every approach.", "greed": "Greedy people take bribes.",
	"ideology": "Believers can be persuaded.", "fear": "Fearful people give in to coercion.", "ambition": "The ambitious respond to flattery."}

# --- Personnel -----------------------------------------------------------------------------------

static func personnel(parent: Control, run: SimulationRun, institution: String, act: Callable, selected: String, select: Callable, fieldwork: Callable) -> void:
	var covert: Dictionary = run.state.covert
	var used: int = covert.orders.size()
	var slots := int(CovertLayer.params(run).agent_slots)
	var status := "Field officers  %d / %d committed  ·  $%d  ·  %d bandwidth  ·  Orders resolve tomorrow morning" % [
		used, slots, int(run.state.get_currency("cash")), int(run.state.get_currency("bandwidth"))]
	if used >= slots:
		status = "Every field officer has an order for tomorrow. Cancel one to approach someone else."
	elif run.state.get_currency("bandwidth") < 15.0:
		status += "  ·  Bandwidth is low"
	UI.wrap(parent, status, 14, UI.ACCENT if used < slots else UI.ALERT)
	_inside_view(parent, run, institution)
	_events_line(parent, run, institution)
	var staff := CovertLayer.people_at(run, institution)
	staff.sort_custom(func(a: Dictionary, b: Dictionary): return int(a.rank) > int(b.rank))
	if staff.is_empty():
		return
	var chosen: Dictionary = staff[0]
	for person: Dictionary in staff:
		if person.id == selected:
			chosen = person
	var roster := HBoxContainer.new()
	roster.add_theme_constant_override("separation", 8)
	parent.add_child(roster)
	for person: Dictionary in staff:
		_agent_card(roster, run, person, person.id == chosen.id, select)
	_person_file(parent, run, chosen, act, fieldwork)
	var gone := run.state.people.values().filter(func(p: Dictionary): return p.institution == institution and p.status == CovertLayer.GONE)
	if not gone.is_empty():
		var names := PackedStringArray()
		for person: Dictionary in gone.slice(maxi(0, gone.size() - 4)):
			names.append("%s (%s)" % [person.name, person.get("exit_reason", person.title)])
		UI.wrap(parent, "No longer in post  /  " + ", ".join(names), 13)

## A small, clickable roster card: photograph, name, title, rank and standing.
static func _agent_card(parent: Control, run: SimulationRun, person: Dictionary, chosen: bool, select: Callable) -> void:
	var frame := PanelContainer.new()
	var style := UI.box(Color("#f6efdc") if chosen else UI.SURFACE, UI.ACCENT if chosen else UI.EDGE, 6)
	if chosen:
		style.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", style)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.tooltip_text = "Open %s's file" % person.name
	frame.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			select.call(person.id))
	parent.add_child(frame)
	var column := UI.stack(frame, 3)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var photo := Portrait.make(person, CovertLayer.kind(run, person.institution), Vector2(124, 150))
	photo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(photo)
	var name := UI.label(column, person.name, 14, UI.INK, true)
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var title := UI.label(column, "%s  %s" % [_pips(int(person.rank)), person.title], 12, UI.MUTED)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var standing := _standing(run, person)
	UI.label(column, standing[0], 12, standing[1], true)
	for child in column.get_children():
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE

static func _pips(rank: int) -> String:
	return "|".repeat(rank) + ".".repeat(3 - rank)

## A one-line status and its colour: your asset, queued order, a secret, wary, or the story role.
static func _standing(run: SimulationRun, person: Dictionary) -> Array:
	if run.state.covert.orders.has(person.id):
		return ["Tomorrow: " + str(run.scenario.covert.verbs[run.state.covert.orders[person.id].verb].title), UI.ACCENT]
	if person.status == CovertLayer.ASSET:
		return ["Hold %d · Heat %d" % [roundi(person.hold), roundi(person.heat)], UI.DANGER if person.heat >= HOT or person.hold < 25.0 else UI.ACCENT]
	if not CovertLayer.usable_secret(run, person).is_empty():
		return ["Secret known", UI.DANGER]
	if person.heat >= 10.0:
		return ["Wary · heat %d" % roundi(person.heat), UI.ALERT]
	if person.has("character"):
		return ["Person of interest", UI.ACCENT]
	return ["Unapproached", UI.MUTED]

## The selected person's file: large photograph, story notes, traits, standing and actions.
static func _person_file(parent: Control, run: SimulationRun, person: Dictionary, act: Callable, fieldwork: Callable) -> void:
	var card := UI.panel(parent, 6, 10)
	var top := UI.row(card, 14)
	top.add_child(Portrait.make(person, CovertLayer.kind(run, person.institution), Vector2(150, 188)))
	var info := UI.stack(top, 5)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(info, person.name, 22, UI.INK, true)
	UI.label(info, "%s, %s  /  rank %d" % [person.title, run.institution_name(person.institution), int(person.rank)], 13, UI.MUTED)
	if not str(person.get("bio", "")).is_empty():
		UI.wrap(info, person.bio, 14, UI.INK)
	var bars := GridContainer.new()
	bars.columns = 4
	bars.add_theme_constant_override("h_separation", 8)
	bars.add_theme_constant_override("v_separation", 3)
	info.add_child(bars)
	for key: String in TRAITS:
		UI.label(bars, key.capitalize(), 12, UI.MUTED)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(110, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.value = float(person[key]) * 100.0
		bar.add_theme_stylebox_override("background", UI.box(Color("#d0c7af"), UI.EDGE))
		bar.add_theme_stylebox_override("fill", UI.box(UI.DANGER if key == "loyalty" else UI.ACCENT, UI.ACCENT))
		bar.tooltip_text = "%s %d. %s" % [key.capitalize(), roundi(bar.value), TRAIT_HELP[key]]
		bars.add_child(bar)
	var asset: bool = person.status == CovertLayer.ASSET
	if asset:
		var line := "YOUR ASSET  /  %s leverage  ·  Hold %d  ·  Heat %d" % [METHOD_NAMES.get(person.leverage, "?"),
			roundi(person.hold), roundi(person.heat)]
		if not str(person.running).is_empty():
			line += "  ·  Running a play"
		UI.wrap(info, line, 14, UI.DANGER if person.heat >= HOT or person.hold < 25.0 else UI.ACCENT)
	elif person.heat >= 10.0:
		UI.wrap(info, "Wary of approaches  /  Heat %d" % roundi(person.heat), 13, UI.ALERT)
	var secret := CovertLayer.usable_secret(run, person)
	for evidence: Dictionary in person.secrets:
		if not evidence.known:
			continue
		var left := int(CovertLayer.params(run).secret_lifetime) - (run.state.current_day - int(evidence.found_day))
		var standing := "Spent" if evidence.used else ("Expired" if left < 0 else "Expires today")
		if not evidence.used and left > 0:
			standing = "%d days left" % left
			if evidence == CovertLayer.usable_secret(run, person, 1):
				standing += " / selected for the next approach"
		UI.wrap(info, "Evidence  /  %s %s. Severity %d. %s." % [person.name.split(" ")[0],
			run.scenario.covert.secret_kinds.get(evidence.kind, "has a secret"), int(evidence.severity), standing], 14, UI.INK)
	for favour: Dictionary in CovertLayer.favours(run):
		if favour.person == person.id:
			UI.wrap(info, "You owe a favour  /  %s, due day %d" % [run.scenario.covert.favours[favour.kind].title, int(favour.deadline)], 13, UI.ALERT)
	var queued: Dictionary = run.state.covert.orders.get(person.id, {})
	if not queued.is_empty():
		var row := UI.row(card, 8)
		var tomorrow := UI.label(row, "Tomorrow  /  " + str(run.scenario.covert.verbs[queued.verb].title), 15, UI.ACCENT, true)
		tomorrow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_field_button(card, queued, queued.verb, person.id, fieldwork, -1, run)
		UI.button(row, "Cancel order", act.bind(func(): CovertLayer.cancel_verb(run, person.id)))
		return
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	card.add_child(actions)
	var reasons := PackedStringArray()
	for verb: String in (ASSET_VERBS if asset else NEUTRAL_VERBS):
		var definition: Dictionary = run.scenario.covert.verbs[verb]
		if definition.get("requires_secret", false) and secret.is_empty():
			continue
		if verb == "pay" and not _owes_payment(run, person.id):
			continue
		var problem := CovertLayer.verb_problem(run, person.id, verb)
		var button := UI.button(actions, _verb_text(run, person.id, verb), act.bind(func(): CovertLayer.queue_verb(run, person.id, verb)))
		button.tooltip_text = str(definition.get("description", "")) + ("\n" + problem if not problem.is_empty() else "")
		button.disabled = not problem.is_empty()
		var cost_ok := run.cost_problem(CovertLayer.verb_cost(run, person.id, verb)).is_empty()
		if not problem.is_empty() and cost_ok and not problem.begins_with("Your field officers"):
			reasons.append("%s: %s" % [definition.title, problem])
	if not reasons.is_empty():
		UI.wrap(card, "  ·  ".join(reasons), 12, UI.ALERT)

static func _inside_view(parent: Control, run: SimulationRun, institution: String) -> void:
	var view := CovertLayer.inside_view(run, institution)
	var card := UI.panel(parent, 4, 8)
	if view.is_empty():
		UI.label(card, "No inside view", 15, UI.INK, true)
		UI.wrap(card, "Without an asset of rank %d here you cannot see how this institution has hardened. Odds shown below ignore its resistance." % int(CovertLayer.params(run).inside_view_rank), 13)
		return
	UI.label(card, "Inside view", 15, UI.INK, true)
	if view.get("routine", false):
		UI.wrap(card, "Your source reports routine security. The treasury is open and staff have no additional resistance to approaches.", 14, UI.INK)
		return
	var resist := PackedStringArray()
	for method: String in view.resist:
		resist.append("%s %d%%" % [METHOD_NAMES[method], roundi(view.resist[method] * 100.0)])
	UI.wrap(card, "Vigilance %d%%  ·  Suspected infiltration %d  ·  Treasury %s" % [roundi(view.vigilance * 100.0),
		int(view.suspected), "locked" if int(view.lock_days) > 0 else "open"], 14, UI.INK)
	UI.wrap(card, "Staff resistance  /  " + "  ·  ".join(resist), 14, UI.ACCENT)

static func _events_line(parent: Control, run: SimulationRun, institution: String) -> void:
	for event: Dictionary in CovertLayer.events_at(run, institution):
		UI.wrap(parent, "In force  /  %s: %s" % [event.title, event_effects(event)], 14, UI.ALERT)

static func _owes_payment(run: SimulationRun, pid: String) -> bool:
	for favour: Dictionary in CovertLayer.favours(run):
		if favour.person == pid and run.scenario.covert.favours[favour.kind].ask == "pay":
			return true
	return false

static func _verb_text(run: SimulationRun, pid: String, verb: String) -> String:
	var definition: Dictionary = run.scenario.covert.verbs[verb]
	var cost := CovertLayer.verb_cost(run, pid, verb)
	var text: String = definition.title
	if verb in CovertLayer.RECRUIT_VERBS or verb == "dig":
		text += "  %d%%" % roundi(CovertLayer.estimated_chance(run, pid, verb) * 100.0)
	return "%s  ·  $%d / %d" % [text, int(cost.get("cash", 0.0)), int(cost.get("bandwidth", 0.0))]

## Short description of a calendar event's effects.
static func event_effects(event: Dictionary) -> String:
	var parts := PackedStringArray()
	for verb: String in event.get("verb_bonus", {}):
		parts.append("%s %+d%%" % [verb.capitalize(), roundi(float(event.verb_bonus[verb]) * 100.0)])
	if event.get("no_audit", false):
		parts.append("no internal audits")
	if event.has("play_risk"):
		parts.append("plays %.1fx riskier" % float(event.play_risk))
	if event.has("start_vigilance"):
		parts.append("vigilance +%d%% when it begins" % roundi(float(event.start_vigilance) * 100.0))
	if event.has("leak_amplify"):
		parts.append("leaks hit %.1fx harder" % float(event.leak_amplify))
	for stat: String in event.get("daily", {}):
		parts.append("%s %+d a day" % [stat, int(event.daily[stat])])
	return ", ".join(parts) if not parts.is_empty() else str(event.get("description", ""))

# --- Plays ---------------------------------------------------------------------------------------

static func plays(parent: Control, run: SimulationRun, act: Callable, fieldwork: Callable) -> void:
	var running: Array = run.state.covert.plays
	UI.label(parent, "In motion  /  %d of %d" % [running.size(), int(CovertLayer.params(run).max_plays)], 19, UI.INK, true)
	if running.is_empty():
		UI.wrap(parent, "No plays running. Each play runs in stages over several days, holds bandwidth every day, and may be discovered.")
	for play: Dictionary in running:
		var definition: Dictionary = run.scenario.covert.plays[play.play]
		var card := UI.panel(parent, 4, 9)
		UI.label(card, definition.title, 17, UI.INK, true)
		var stage: Dictionary = definition.stages[mini(int(play.stage), definition.stages.size() - 1)]
		var runner: String = run.state.people[play.person].name if run.state.people.has(play.person) else "the network"
		var where: String = run.institution_name(play.target) if run.scenario.institutions.has(play.target) else "the capital"
		UI.wrap(card, "Run by %s against %s" % [runner, where], 14)
		UI.wrap(card, "Stage %d of %d  /  %s, day %d of %d%s" % [int(play.stage) + 1, definition.stages.size(), stage.title,
			int(play.day) + 1, int(stage.days), "" if play.paid else "  ·  waiting for $%d" % int(stage.cash)], 14, UI.ACCENT)
		UI.wrap(card, "Discovery risk today %d%%  ·  Holds %d bandwidth a day  ·  If discovered: exposure +%d" % [
			roundi(CovertLayer.play_risk(run, play) * 100.0), int(definition.get("upkeep", 0)), int(definition.get("exposure_on_fail", 0))],
			13, UI.DANGER if CovertLayer.play_risk(run, play) >= 0.1 else UI.MUTED)
		_field_button(card, play, play.play, play.id, fieldwork, int(play.stage), run)
	parent.add_child(HSeparator.new())
	UI.label(parent, "Available plays", 19, UI.INK, true)
	var options := CovertLayer.legal_plays(run)
	for play_id: String in run.scenario.covert.plays:
		var definition: Dictionary = run.scenario.covert.plays[play_id]
		var card := UI.panel(parent, 4, 9)
		UI.label(card, definition.title, 17, UI.INK, true)
		UI.wrap(card, definition.description, 14)
		UI.wrap(card, _play_summary(run, definition), 13, UI.ACCENT)
		var choices: Array = options.filter(func(o: Dictionary): return o.play == play_id)
		if choices.is_empty():
			UI.wrap(card, _play_requirement(run, play_id), 13, UI.ALERT)
			continue
		var line := UI.row(card, 8)
		var picker := OptionButton.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.clip_text = true
		for choice: Dictionary in choices:
			picker.add_item(_play_choice_text(run, choice))
		line.add_child(picker)
		if choices.size() == 1:
			picker.disabled = true
		UI.button(line, "Start", _start_play.bind(run, choices, picker, act), true)

static func _field_button(parent: Control, record: Dictionary, action: String, owner: String, open: Callable, stage: int = -1, run: SimulationRun = null) -> void:
	var spec := Fieldwork.assignment(action, stage)
	if spec.is_empty():
		return
	var label: String = {"solved": "Filed preparation", "closed": "Review closed file"}.get(record.get("sheet", {}).get("status"), "Handle personally")
	var button := UI.button(parent, label, open.bind(owner, stage >= 0))
	if run:
		var problem := Fieldwork.attention_problem(run, record)
		button.disabled = not problem.is_empty()
		button.tooltip_text = problem if not problem.is_empty() else "%d of %d personal files left today." % [Fieldwork.attention_left(run), Fieldwork.DAILY_ATTENTION]

static func _start_play(run: SimulationRun, choices: Array, picker: OptionButton, act: Callable) -> void:
	var choice: Dictionary = choices[clampi(picker.selected, 0, choices.size() - 1)]
	act.call(func(): CovertLayer.start_play(run, choice.play, choice.person, choice.target))

static func _play_summary(run: SimulationRun, definition: Dictionary) -> String:
	var days := 0
	var cash := 0.0
	var low := 1.0
	var high := 0.0
	for stage: Dictionary in definition.stages:
		days += int(stage.days)
		cash += float(stage.cash)
		low = minf(low, float(stage.risk))
		high = maxf(high, float(stage.risk))
	return "%d stages over %d days  ·  $%d in total  ·  %d BW a day  ·  base risk %d–%d%% a day  ·  Success: %s" % [
		definition.stages.size(), days, int(cash), int(definition.get("upkeep", 0)), roundi(low * 100.0), roundi(high * 100.0),
		_success_text(run, definition.get("success", {}))]

static func _success_text(run: SimulationRun, success: Dictionary) -> String:
	var parts := PackedStringArray()
	if success.get("promote", false):
		parts.append("your asset rises a rank")
	if success.get("reveal_secrets", false):
		parts.append("every secret at the target is revealed")
	for stat: String in success.get("global", {}):
		parts.append("%s %+d" % [stat, int(success.global[stat])])
	for stat: String in success.get("target", {}):
		parts.append("%s %+d at the target" % [stat, int(success.target[stat])])
	return ", ".join(parts)

static func _play_requirement(run: SimulationRun, play_id: String) -> String:
	var definition: Dictionary = run.scenario.covert.plays[play_id]
	var requires: Dictionary = definition.get("requires", {})
	var problem := CovertLayer.play_problem(run, play_id)
	if definition.get("scope", "") == "network":
		return problem
	var needs := "Needs one of your assets"
	if requires.has("asset_in"):
		needs += " in %s" % requires.asset_in
	if requires.has("min_rank"):
		needs += " of rank %d or higher" % int(requires.min_rank)
	if requires.has("max_rank"):
		needs += " of rank %d or lower" % int(requires.max_rank)
	needs += ", free to run it"
	if run.state.covert.plays.size() >= int(CovertLayer.params(run).max_plays):
		needs = "You can run at most %d plays at once" % int(CovertLayer.params(run).max_plays)
	return needs + "."

static func _play_choice_text(run: SimulationRun, choice: Dictionary) -> String:
	if str(choice.person).is_empty():
		return "The network"
	var person: Dictionary = run.state.people[choice.person]
	var text := "%s (%s)" % [person.name, person.title]
	if not str(choice.target).is_empty() and choice.target != person.institution:
		text += "  →  " + run.institution_name(choice.target)
	return text

# --- Agenda: calendar and favours -----------------------------------------------------------------

static func agenda(parent: Control, run: SimulationRun, act: Callable) -> void:
	var p := CovertLayer.params(run)
	var offers := CovertLayer.offers(run)
	UI.label(parent, "Favours asked of you  /  %d" % offers.size(), 19, UI.INK, true)
	UI.wrap(parent, "Accepting costs exposure at once. Deliver before the deadline for the reward; failing costs exposure and your contact's trust.", 13)
	if offers.is_empty():
		UI.wrap(parent, "Nobody is asking for anything right now. New requests arrive every few days.")
	for offer: Dictionary in offers:
		var definition: Dictionary = run.scenario.covert.favours[offer.kind]
		var card := UI.panel(parent, 4, 9)
		var person: Dictionary = run.state.people.get(offer.person, {})
		UI.label(card, definition.title, 17, UI.INK, true)
		UI.wrap(card, offer.text, 15, UI.INK)
		UI.wrap(card, "From %s, %s, %s  ·  %s  ·  %d days to deliver once accepted  ·  Offer lapses day %d" % [
			person.get("name", "?"), person.get("title", ""), run.institution_name(offer.institution),
			"your asset" if person.get("status", "") == CovertLayer.ASSET else "not yet yours",
			int(definition.deadline), int(offer.expires)], 13)
		UI.wrap(card, "Reward  /  " + _reward_text(run, definition.get("reward", {})), 13, UI.ACCENT)
		var line := UI.row(card, 8)
		var problem := CovertLayer.offer_problem(run, offer.id)
		var accept := UI.button(line, "Accept  ·  exposure +%d" % roundi(CovertLayer.accept_exposure(run, offer)),
			act.bind(func(): CovertLayer.accept_offer(run, offer.id)), true)
		accept.disabled = not problem.is_empty()
		accept.tooltip_text = problem
		UI.button(line, "Decline", act.bind(func(): CovertLayer.decline_offer(run, offer.id)))
	parent.add_child(HSeparator.new())
	var owed := CovertLayer.favours(run)
	UI.label(parent, "Favours you owe  /  %d of %d" % [owed.size(), int(p.max_favours)], 19, UI.INK, true)
	if owed.is_empty():
		UI.wrap(parent, "You owe nobody anything.")
	for favour: Dictionary in owed:
		var definition: Dictionary = run.scenario.covert.favours[favour.kind]
		var card := UI.panel(parent, 4, 9)
		var left := int(favour.deadline) - run.state.current_day
		UI.label(card, "%s  /  due day %d (%d days left)" % [definition.title, int(favour.deadline), left], 16,
			UI.DANGER if left <= 1 else UI.INK, true)
		UI.wrap(card, favour.text, 14)
		UI.wrap(card, _progress_text(run, favour, definition), 13, UI.ACCENT)
		if definition.ask == "pay":
			var problem := CovertLayer.verb_problem(run, favour.person, "pay")
			var queued: bool = run.state.covert.orders.has(favour.person)
			var pay := UI.button(card, "Queued for tomorrow" if queued else "Pay $%d tomorrow" % int(favour.amount),
				act.bind(func(): CovertLayer.queue_verb(run, favour.person, "pay")))
			pay.disabled = not problem.is_empty()
			pay.tooltip_text = problem
	parent.add_child(HSeparator.new())
	UI.label(parent, "Calendar  /  day %d of a %d-day cycle" % [CovertLayer.cycle_day(run), int(p.calendar_cycle)], 19, UI.INK, true)
	var today := CovertLayer.cycle_day(run)
	var events: Array = run.scenario.covert.calendar.duplicate()
	var cycle := int(p.calendar_cycle)
	events.sort_custom(func(a: Dictionary, b: Dictionary):
		return _until(today, a, cycle) < _until(today, b, cycle))
	for event: Dictionary in events:
		var card := UI.panel(parent, 3, 8)
		var head := UI.row(card, 8)
		var title := UI.label(head, event.title, 16, UI.INK, true)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var active: bool = today >= int(event.start) and today <= int(event.end)
		var until := (int(event.start) - today + int(p.calendar_cycle)) % int(p.calendar_cycle)
		UI.label(head, "IN FORCE" if active else ("tomorrow" if until == 1 else "in %d days" % until), 14, UI.ALERT if active else UI.MUTED, true)
		var places := PackedStringArray()
		for kind: String in event.get("kinds", []):
			places.append(kind)
		UI.wrap(card, "Days %d–%d  ·  %s  ·  %s" % [int(event.start), int(event.end), ", ".join(places), event_effects(event)], 13)

## Days until an event starts; 0 while it is in force.
static func _until(today: int, event: Dictionary, cycle: int) -> int:
	if today >= int(event.start) and today <= int(event.end):
		return 0
	return (int(event.start) - today + cycle) % cycle

static func _progress_text(run: SimulationRun, favour: Dictionary, definition: Dictionary) -> String:
	match definition.ask:
		"pay":
			return "Pay $%d through a person order." % int(favour.amount)
		"quiet":
			return "Exposure below %d at the end of the day: %d of %d days in a row." % [int(definition.threshold), int(favour.progress), int(definition.days)]
		"cultivate":
			return "Cultivate contacts at %s: %d of %d." % [run.institution_name(favour.target), int(favour.progress), int(definition.get("count", 1))]
		"leak_other":
			return "Leak a secret on anyone outside %s." % run.institution_name(favour.institution)
		"promote":
			return "Complete Install a loyalist with this person as the runner."
	return ""

static func _reward_text(run: SimulationRun, reward: Dictionary) -> String:
	var parts := PackedStringArray()
	if reward.has("recruit"):
		parts.append("they work for you (hold %d), or their hold rises %d if they already do" % [int(reward.recruit), int(reward.get("hold", 0))])
	elif reward.has("hold"):
		parts.append("hold +%d" % int(reward.hold))
	if reward.has("heat"):
		parts.append("their heat %+d" % int(reward.heat))
	for stat: String in reward.get("global", {}):
		parts.append("%s %+d" % [stat, int(reward.global[stat])])
	for stat: String in reward.get("target", {}):
		parts.append("%s %+d at their institution" % [stat, int(reward.target[stat])])
	return ", ".join(parts)

# --- Field reports -------------------------------------------------------------------------------

static func field_reports(parent: Control, run: SimulationRun, open_site: Callable) -> void:
	var shown := 0
	for index in range(run.state.dispatches.size() - 1, -1, -1):
		var item: Dictionary = run.state.dispatches[index]
		if item.kind != "covert" and item.kind != "plot":
			continue
		var card := UI.panel(parent, 4, 8)
		var head := UI.row(card, 8)
		var title := UI.label(head, "DAY %02d  /  %s%s" % [item.day, "STORY  /  " if item.kind == "plot" else "", item.title], 14,
			UI.DANGER if item.kind == "plot" else UI.ACCENT, true)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if run.scenario.institutions.has(item.source):
			UI.button(head, "Personnel file", open_site.bind(item.source))
		UI.wrap(card, item.body, 15, UI.INK)
		shown += 1
		if shown >= 40:
			break
	if shown == 0:
		UI.wrap(parent, "No field reports yet. Your officers report here on approaches, secrets, plays and favours.")

## One line for the dossier: assets here and events in force.
static func dossier_line(run: SimulationRun, institution: String) -> String:
	var staff := CovertLayer.people_at(run, institution)
	var mine := CovertLayer.assets(run, institution)
	var parts := PackedStringArray(["People %d  ·  Your assets %d" % [staff.size(), mine.size()]])
	for event: Dictionary in CovertLayer.events_at(run, institution):
		parts.append(event.title)
	if not CovertLayer.inside_view(run, institution).is_empty():
		parts.append("inside view")
	return "  ·  ".join(parts)

# --- Story: the plot's chapters, objectives and cast ------------------------------------------------

static func story(parent: Control, run: SimulationRun, open_person: Callable) -> void:
	var plot: Dictionary = run.scenario.plot
	var day := run.state.current_day
	var head := UI.row(parent, 10)
	var title := UI.label(head, plot.title, 22, UI.INK, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(head, countdown(run), 15, UI.DANGER if Plot.vote_day(run) - day <= 5 else UI.ACCENT, true)
	UI.wrap(parent, plot.get("summary", ""), 15, UI.INK)
	var line := UI.row(parent, 6)
	for index in Plot.chapters(run).size():
		var entry: Dictionary = Plot.chapters(run)[index]
		var done: bool = entry.id in run.state.plot.done
		var current := index == int(run.state.plot.chapter)
		var mark := "[x] " if done else ("[>] " if current else "[ ] ")
		var chip := UI.label(line, mark + entry.title, 13, UI.ACCENT if done else (UI.INK if current else UI.MUTED), current)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var current := Plot.chapter(run)
	var card := UI.panel(parent, 6, 10)
	if current.is_empty():
		UI.label(card, "Every chapter is done", 19, UI.INK, true)
		UI.wrap(card, "Hold your people and your relevance until the vote. Keep cash and bandwidth for the night itself: the winning moves cost money and bandwidth.", 15, UI.INK)
		_hint_box(card, hold_hint(run))
	else:
		var top := UI.row(card, 10)
		var chapter_title := UI.label(top, "Chapter %d  /  %s" % [int(run.state.plot.chapter) + 1, current.title], 19, UI.INK, true)
		chapter_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if current.has("deadline"):
			var late: bool = day > int(current.deadline)
			UI.label(top, "Behind schedule" if late else "Due day %d" % int(current.deadline), 14, UI.DANGER if late else UI.MUTED, true)
		UI.wrap(card, current.briefing, 15, UI.INK)
		for entry: Dictionary in Plot.objectives(run):
			var objective: Dictionary = entry.objective
			UI.wrap(card, "%s %s  /  %s" % ["[x]" if entry.met else "[ ]", objective.label, entry.progress], 14,
				UI.ACCENT if entry.met else UI.INK)
		if current.has("hint"):
			_hint_box(card, current.hint)
		if current.has("reward"):
			UI.wrap(card, "On completion  /  " + current.get("complete_text", ""), 13)
	UI.label(parent, "Persons of interest", 19, UI.INK, true)
	var cast := HFlowContainer.new()
	cast.add_theme_constant_override("h_separation", 8)
	cast.add_theme_constant_override("v_separation", 8)
	parent.add_child(cast)
	for cid: String in plot.get("characters", {}):
		var person := Plot.character(run, cid)
		var data: Dictionary = plot.characters[cid]
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", UI.box(UI.SURFACE, UI.EDGE, 5))
		frame.custom_minimum_size.x = 176
		frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		frame.tooltip_text = data.get("bio", "")
		frame.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				open_person.call(data.institution, person.get("id", "")))
		cast.add_child(frame)
		var row := UI.row(frame, 7)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shown := person if not person.is_empty() else {"id": cid, "name": data.name, "rank": data.rank, "status": CovertLayer.GONE}
		row.add_child(Portrait.make(shown, CovertLayer.kind(run, data.institution), Vector2(56, 70), false))
		var column := UI.stack(row, 1)
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UI.label(column, data.name, 13, UI.INK, true).mouse_filter = Control.MOUSE_FILTER_IGNORE
		var role := UI.label(column, shown.get("title", "Out of post") if not person.is_empty() else "Out of post", 11, UI.MUTED)
		role.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var standing: Array = _standing(run, person) if not person.is_empty() else ["Removed", UI.MUTED]
		UI.label(column, standing[0], 11, standing[1], true).mouse_filter = Control.MOUSE_FILTER_IGNORE

## "Vote in 12 days" style countdown for headers.
static func countdown(run: SimulationRun) -> String:
	var day := run.state.current_day
	var vote := Plot.vote_day(run)
	var retry := int(run.state.plot.get("retry_day", -1))
	var name := Plot.finale_label(run)
	if Plot.is_won(run):
		return "Won on day %d" % day
	if retry > day:
		return "Next %s day %d  ·  last chance day %d" % [name.to_lower(), retry, Plot.deadline(run)]
	if day < vote:
		return "%s on day %d  ·  %d days" % [name, vote, vote - day]
	return "%s under way  ·  deadline day %d" % [name, Plot.deadline(run)]

## Compact chapter tracker for the board's briefing panel.
static func tracker(run: SimulationRun) -> String:
	var lines := PackedStringArray([countdown(run)])
	var current := Plot.chapter(run)
	if current.is_empty():
		lines.append("All chapters done. Hold on until the vote.")
		lines.append(hold_hint(run))
		return "\n".join(lines)
	lines.append("Chapter %d  /  %s" % [int(run.state.plot.chapter) + 1, current.title])
	for entry: Dictionary in Plot.objectives(run):
		lines.append("[x] " + entry.objective.label if entry.met else "[ ] %s  (%s)" % [entry.objective.label, entry.progress])
	if current.has("hint"):
		lines.append("How  /  " + str(current.hint))
	return "\n".join(lines)

## What to do between the last chapter and the vote, with the live numbers that decide it.
static func hold_hint(run: SimulationRun) -> String:
	var where: String = run.scenario.plot.finale.institution
	var score := run.relevance(where)
	var need := run.required_relevance()
	return "%s relevance %.1f, need %.1f at the vote%s. Cultivate there and Handle assets whose hold is slipping." % [
		run.institution_name(where), score, need, "" if score >= need + 3.0 else " (too close)"]

static func _hint_box(parent: Control, text: String) -> void:
	var box := UI.panel(parent, 4, 8)
	UI.wrap(box, "How to do it  /  " + text, 14, UI.ACCENT)
