extends RefCounted
## Layout for a public edition or the player's private institutional mail.
const UI = preload("res://src/ui/operations_theme.gd")
const HEADLINE = preload("res://assets/fonts/AbrilFatface-Regular.ttf")

static func edition(parent: Control, events: Array[Dictionary], day: int, clip: Callable, compact: bool = false, open_tip: Callable = Callable()) -> void:
	var rule := HSeparator.new()
	parent.add_child(rule)
	var masthead := UI.label(parent, "The Novara Chronicle", 22 if compact else 41)
	masthead.add_theme_font_override("font", HEADLINE)
	masthead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var date := UI.label(parent, "CAPITAL EDITION     /     DAY %02d" % day, 14, UI.MUTED, true)
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(HSeparator.new())
	var printed := false
	for item in events:
		if item.kind != "press" or item.day != day:
			continue
		var title := UI.wrap(parent, item.title, 20 if compact else 27, UI.INK)
		title.add_theme_font_override("font", HEADLINE)
		if not str(item.body).is_empty():
			UI.wrap(parent, item.body, 15 if compact else 18, UI.INK)
		if open_tip.is_valid() and item.has("tip") and Fieldwork.data().tips.has(item.tip):
			UI.button(parent, "Classifieds / Missing word", open_tip.bind(item))
		UI.button(parent, "File clipping", clip.bind(item))
		parent.add_child(HSeparator.new())
		printed = true
	if not printed:
		UI.wrap(parent, "No public dispatches have reached the press for this edition.")

static func inbox(parent: Control, events: Array[Dictionary], open_site: Callable) -> void:
	var found := false
	for index in range(events.size() - 1, -1, -1):
		var item := events[index]
		if item.kind != "notice":
			continue
		found = true
		var letter := UI.panel(parent, 6)
		UI.label(letter, "DAY %02d  /  %s" % [item.day, item.title], 16, UI.ACCENT, true)
		UI.wrap(letter, item.body, 16, UI.INK)
		if not str(item.source).is_empty():
			UI.button(letter, "Locate institution", open_site.bind(item.source))
	if not found:
		UI.wrap(parent, "No institutional messages have arrived.")

static func comparison(parent: Control, events: Array[Dictionary], days: Array[int], selected: int, clip: Callable) -> void:
	var columns := UI.row(parent, 14)
	for initial in [days[maxi(0, days.find(selected) - 1)] if selected != days.front() else days[1], selected]:
		var column := UI.stack(columns, 6)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var picker := OptionButton.new()
		column.add_child(picker)
		for day in days:
			picker.add_item("Edition / Day %02d" % day, day)
		picker.select(days.find(initial))
		var paper := UI.stack(column)
		edition(paper, events, initial, clip, true)
		picker.item_selected.connect(func(index: int):
			UI.clear(paper)
			edition(paper, events, days[index], clip, true))
