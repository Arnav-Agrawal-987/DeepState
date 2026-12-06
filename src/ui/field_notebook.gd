extends RefCounted
## The player's own records, shared by playthroughs of one scenario.

const UI = preload("res://src/ui/operations_theme.gd")
signal changed

var entries: Dictionary = {}
var scenario: String
var load_error := false
var pending_clip: Dictionary = {}
var clip_label: Label
var old_readings: Dictionary = {}
var path: String
var names: Dictionary = {}
var source: OptionButton
var target: OptionButton
var note: TextEdit
var feedback: Label
var remove: Button
var records: VBoxContainer

func _init(scenario_id: String, institutions: Dictionary) -> void:
	scenario = scenario_id
	path = "user://field_notes_%s.json" % scenario
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and data.get("scenario") == scenario and data.get("entries") is Dictionary:
			entries = data.entries
		else:
			load_error = true
	else:
		var legacy := ConfigFile.new()
		var old_path := "user://field_notes_%s.cfg" % scenario
		if FileAccess.file_exists(old_path) and legacy.load(old_path) == OK:
			for id in legacy.get_sections():
				entries[id] = {}
				for key in legacy.get_section_keys(id):
					entries[id][key] = {"theory": legacy.get_value(id, key, ""), "clippings": []}
	for id: String in institutions:
		names[id] = institutions[id].title

func hypotheses() -> Dictionary:
	var result := {}
	for id: String in entries:
		if not names.has(id):
			continue
		for partner: String in entries[id]:
			if partner != id and names.has(partner):
				if not result.has(id):
					result[id] = []
				result[id].append(partner)
	return result

func open(parent: Control, selected: String, day: int, readings: Dictionary, previous: Dictionary = {}, partner: String = "", clipping: Dictionary = {}) -> void:
	pending_clip = clipping.duplicate(true)
	old_readings = previous
	UI.wrap(parent, "Record observations or draw a suspected connection. Your notes are kept across plays of this scenario.")
	var line := UI.row(parent)
	source = _picker(line, "Institution")
	target = _picker(line, "Suspected influence on")
	source.item_selected.connect(func(_i): _set_targets(""))
	target.item_selected.connect(func(_i): _read_entry())
	for id: String in names:
		_add_item(source, names[id], id)
		if selected == id:
			source.select(source.item_count - 1)
	note = TextEdit.new()
	note.placeholder_text = "What happened? What would you try next?"
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.custom_minimum_size.y = 76
	parent.add_child(note)
	clip_label = UI.wrap(parent, "", 14, UI.ACCENT)
	var buttons := UI.row(parent)
	UI.button(buttons, "Insert reading", _insert_reading.bind(day, readings))
	UI.button(buttons, "Save entry", _save.bind(false), true)
	remove = UI.button(buttons, "Delete entry", _save.bind(true))
	feedback = UI.wrap(parent, "", 14)
	records = UI.stack(parent, 4)
	_set_targets(partner)
	_list_entries()

func _insert_reading(day: int, readings: Dictionary) -> void:
	var id: String = source.get_selected_metadata()
	var stats: Dictionary = readings[id]
	var reading := "Day %d | %s: stress %.1f, strength %.1f, capacity %.1f, influence %.1f." % [
		day, names[id], stats.stress, stats.strength, stats.capacity, stats.influence]
	if old_readings.has(id):
		reading += " Previous day: stress %.1f, influence %.1f." % [old_readings[id].stress, old_readings[id].influence]
	note.text += ("\n" if not note.text.is_empty() else "") + reading

func _picker(parent: Control, caption: String) -> OptionButton:
	var column := UI.stack(parent, 4)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(column, caption, 14)
	var picker := OptionButton.new()
	column.add_child(picker)
	return picker

func _add_item(picker: OptionButton, title: String, id: String) -> void:
	picker.add_item(title)
	picker.set_item_metadata(picker.item_count - 1, id)

func _set_targets(partner: String) -> void:
	target.clear()
	_add_item(target, "Observation only", "")
	for id: String in names:
		if id != source.get_selected_metadata():
			_add_item(target, names[id], id)
			if id == partner:
				target.select(target.item_count - 1)
	_read_entry()

func _read_entry() -> void:
	var id: String = source.get_selected_metadata()
	var partner: String = target.get_selected_metadata()
	var key := id if partner.is_empty() else partner
	var record: Dictionary = entries.get(id, {}).get(key, {})
	remove.disabled = record.is_empty()
	note.text = record.get("theory", "")
	var clips: Array = record.get("clippings", []).duplicate()
	if not pending_clip.is_empty() and not clips.has(pending_clip):
		clips.append(pending_clip)
	var lines := PackedStringArray()
	for clip: Dictionary in clips:
		lines.append("Day %02d | %s | %s" % [clip.day, "Chronicle" if clip.kind == "press" else "Mail", clip.title])
		if not str(clip.body).is_empty():
			lines.append(clip.body)
	clip_label.text = "\n".join(lines)
	clip_label.visible = not lines.is_empty()
	feedback.text = "Cannot read the existing notebook JSON." if load_error else ""

func _save(erase: bool) -> void:
	if load_error:
		return
	var id: String = source.get_selected_metadata()
	var partner: String = target.get_selected_metadata()
	var key := id if partner.is_empty() else partner
	var updated := entries.duplicate(true)
	var section: Dictionary = updated.get(id, {})
	if erase:
		section.erase(key)
	else:
		var clips: Array = section.get(key, {}).get("clippings", [])
		if not pending_clip.is_empty() and not clips.has(pending_clip):
			clips.append(pending_clip.duplicate(true))
		if clips.is_empty() and note.text.strip_edges().is_empty() and partner.is_empty():
			feedback.text = "Write an observation first."
			return
		section[key] = {"theory":note.text.strip_edges(), "clippings":clips}
	if section.is_empty():
		updated.erase(id)
	else:
		updated[id] = section
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify({"scenario":scenario, "entries":updated}, "\t")):
		feedback.text = "Could not write the notebook."
		return
	file.close()
	if DirAccess.rename_absolute(temporary, path) != OK:
		feedback.text = "Could not replace the saved notebook."
		return
	entries = updated
	pending_clip = {}
	_read_entry()
	feedback.text = "Entry deleted." if erase else "Entry saved."
	_list_entries()
	changed.emit()

func _list_entries() -> void:
	UI.clear(records)
	for id: String in entries:
		if not names.has(id):
			continue
		for key: String in entries[id]:
			if not names.has(key):
				continue
			var title: String = names[id] if key == id else "%s → %s ?" % [names[id], names[key]]
			UI.button(records, title, _select_entry.bind(id, key))

func _select_entry(id: String, key: String) -> void:
	for index in source.item_count:
		if source.get_item_metadata(index) == id:
			source.select(index)
			break
	_set_targets(key)
