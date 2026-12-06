extends RefCounted
## Site photography and field-file layout belong exclusively to the player view.
const UI = preload("res://src/ui/operations_theme.gd")
const SERIF = preload("res://assets/fonts/AbrilFatface-Regular.ttf")
const PLATES := {
	"parliament": preload("res://assets/briefing/parliament.jpg"),
	"airfield": preload("res://assets/briefing/airfield.jpg"),
	"bureau": preload("res://assets/briefing/bureau.jpg"),
	"press": preload("res://assets/briefing/press.jpg")
}

static func photo(plate: String) -> Texture2D:
	return PLATES.get(plate)

static func picture(parent: Control, dimensions: Vector2) -> TextureRect:
	var result := TextureRect.new()
	result.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	result.custom_minimum_size = dimensions
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(result)
	return result

static func open(parent: Control, id: String, title: String, site: Dictionary, events: Array[Dictionary], entries: Dictionary, names: Dictionary, clip: Callable) -> void:
	var head := UI.row(parent, 18)
	var image := photo(site.get("plate", ""))
	if image:
		picture(head, Vector2(180, 140)).texture = image
	var identity := UI.stack(head, 6)
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.wrap(identity, title, 26, UI.INK).add_theme_font_override("font", SERIF)
	if site.has("address"):
		UI.wrap(identity, site.address, 16, UI.ACCENT)
	if site.has("description"):
		UI.wrap(identity, site.description, 15)
	parent.add_child(HSeparator.new())
	UI.label(parent, "On record", 19, UI.INK, true)
	var found := false
	for i in range(events.size() - 1, -1, -1):
		var item := events[i]
		if str(item.source) != id:
			continue
		found = true
		var card := UI.panel(parent, 5, 8)
		var channel := "Press clipping" if item.kind == "press" else "Correspondence"
		UI.label(card, "Day %02d  /  %s" % [item.day, channel], 14, UI.ACCENT, true)
		if item.kind == "press":
			UI.wrap(card, item.title, 17, UI.INK)
		UI.wrap(card, item.body)
		UI.button(card, "Quote in notebook", clip.bind(item))
	if not found:
		UI.wrap(parent, "No dispatches filed for this institution.")
	UI.label(parent, "Your notes", 19, UI.INK, true)
	var any_notes := false
	for origin: String in entries:
		for partner: String in entries[origin]:
			if (origin != id and partner != id) or not names.has(origin) or not names.has(partner):
				continue
			any_notes = true
			if origin != partner:
				UI.wrap(parent, "%s to %s (suspected)" % [names[origin], names[partner]], 15, UI.ACCENT)
			var record: Dictionary = entries[origin][partner]
			if not str(record.theory).is_empty():
				UI.wrap(parent, record.theory, 15, UI.INK)
			for item: Dictionary in record.clippings:
				UI.wrap(parent, "Day %02d | %s" % [item.day, item.title], 14)
	if not any_notes:
		UI.wrap(parent, "No observations filed.")
