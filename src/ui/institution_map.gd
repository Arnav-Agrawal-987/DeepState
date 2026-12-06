extends Control
## Renders geographic positions and live institution markers supplied by the board.

signal lead_opened(source: String, target: String)
var drawing_lead := false
var first_pin := ""
var show_leads := true
var pencil: Button
signal institution_selected(id: String)

const UI = preload("res://src/ui/operations_theme.gd")
const Sheet = preload("res://src/ui/survey_sheet.gd")
var sheet: Sheet
const MAP_INK := Color("#27251f")

var markers: Dictionary = {}
var _points: Dictionary = {}
var _hypotheses: Dictionary = {}
var _selected := ""
var _pin_targets: Dictionary = {}
var _orders: Dictionary = {}
var _zoom := 1.0
var _pan := Vector2.ZERO
var _dragging := false
var _press_point := Vector2.ZERO
var _art_rect := Rect2()
var _font := UI.TYPEWRITER

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_place_markers)

func configure(scenario_id: String, institutions: Dictionary) -> void:
	sheet = Sheet.new(scenario_id)
	var layout: Dictionary = sheet.sites
	var index := 0
	for id: String in institutions:
		var phase := TAU * float(index) / institutions.size() - PI / 2.0
		var fallback := Vector2(0.48 + cos(phase) * 0.26, 0.5 + sin(phase) * 0.24)
		_points[id] = layout.get(id, fallback)
		var marker := UI.button(self, institutions[id].title, _pick_pin.bind(id))
		marker.alignment = HORIZONTAL_ALIGNMENT_LEFT
		marker.add_theme_font_size_override("font_size", 14)
		marker.toggle_mode = true
		marker.set_meta("title", institutions[id].title)
		marker.add_theme_stylebox_override("normal", UI.box(Color("#f0e7cee8"), Color("#655d4d"), 7))
		markers[id] = marker
		var pin := Button.new()
		pin.flat = true
		pin.focus_mode = Control.FOCUS_NONE
		pin.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		pin.pressed.connect(_pick_pin.bind(id))
		add_child(pin)
		_pin_targets[id] = pin
		index += 1
	var controls := UI.row(self, 2)
	controls.position = Vector2(12, 10)
	tooltip_text = "Wheel to zoom. Drag to pan. Dashed lines are your hypotheses."
	UI.button(controls, "-", _zoom_center.bind(0.8))
	UI.button(controls, "+", _zoom_center.bind(1.25))
	UI.button(controls, "Fit", _reset_view)
	var tools := UI.row(self, 4)
	tools.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tools.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tools.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tools.offset_right = -8
	tools.offset_bottom = -8
	pencil = UI.button(tools, "Draw lead", _toggle_pencil)
	var visibility_button := Button.new()
	visibility_button.text = "Show leads"
	visibility_button.toggle_mode = true
	visibility_button.button_pressed = true
	visibility_button.toggled.connect(func(value: bool):
		show_leads = value
		queue_redraw())
	tools.add_child(visibility_button)
	_place_markers()

func update_state(selected: String, hypotheses: Dictionary, institutions: Dictionary, orders: Dictionary) -> void:
	_selected = selected
	_hypotheses = hypotheses
	_orders = orders
	for id: String in markers:
		var marker: Button = markers[id]
		var influence: float = institutions[id].influence
		marker.set_pressed_no_signal(id == selected)
		marker.text = str(marker.get_meta("title")) + (" [QUEUED]" if orders.has(id) else "")
		marker.tooltip_text = "Influence %.0f / 100" % influence
		if orders.has(id):
			marker.tooltip_text += "\nOperation queued for tomorrow"
	_place_markers()

func focus_marker(id: String) -> void:
	if markers.has(id):
		markers[id].grab_focus()

func _place_markers() -> void:
	_art_rect = Rect2(Vector2.ZERO, size)
	if sheet and size.x > 0.0 and size.y > 0.0:
		var art_size := sheet.extent
		var scale_factor := maxf(size.x / art_size.x, size.y / art_size.y)
		art_size *= scale_factor * _zoom
		var limit := (art_size - size).max(Vector2.ZERO) * 0.5
		_pan = _pan.clamp(-limit, limit)
		_art_rect = Rect2((size - art_size) * 0.5 + _pan, art_size)
	for id: String in markers:
		var marker: Button = markers[id]
		marker.size = marker.get_combined_minimum_size() + Vector2(10, 0)
		var point := _position(id)
		var pin: Button = _pin_targets[id]
		pin.size = Vector2(24, 24)
		pin.visible = Rect2(Vector2.ZERO, size).has_point(point)
		marker.visible = pin.visible
		pin.position = point - pin.size * 0.5
		var label_x := point.x + 13.0
		if label_x + marker.size.x > size.x - 8.0:
			label_x = point.x - marker.size.x - 13.0
		marker.position = Vector2(maxf(8.0, label_x), point.y - marker.size.y * 0.5)
	queue_redraw()

func _position(id: String) -> Vector2:
	var point := _art_rect.position + _art_rect.size * Vector2(_points[id])
	return point

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#d2c8ad"))
	if sheet:
		sheet.paint(self, _art_rect)
	draw_rect(Rect2(Vector2.ZERO, size), Color("#c9b88c12"))
	for i in range(1, 10):
		var x := _art_rect.position.x + _art_rect.size.x * i / 10.0
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color("#51493426"))
	for i in range(1, 7):
		var y := _art_rect.position.y + _art_rect.size.y * i / 7.0
		draw_line(Vector2(0, y), Vector2(size.x, y), Color("#51493426"))
	if show_leads:
		_draw_hypotheses()
	for id: String in _points:
		var point := _position(id)
		var color := UI.ACCENT if id == _selected else MAP_INK
		draw_circle(point, 10.0 if id == _selected else 8.0, Color("#edd393"), true, -1.0, true)
		draw_arc(point, 10.0 if id == _selected else 8.0, 0, TAU, 24, color, 1.5, true)
		draw_circle(point, 3.1, UI.ALERT if _orders.has(id) else color, true, -1.0, true)
	draw_rect(Rect2(Vector2(142, 11), Vector2(175, 29)), Color("#f3ead3ec"))
	draw_string(_font, Vector2(151, 30), "NOVARA  /  FIELD MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MAP_INK)
	var north := Vector2(size.x - 26, 18)
	draw_string(_font, north + Vector2(-4, 0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, MAP_INK)
	draw_colored_polygon(PackedVector2Array([north + Vector2(0, 5), north + Vector2(-5, 17), north + Vector2(5, 17)]), MAP_INK)
	if sheet and sheet.width_metres > 0.0:
		var pixels_per_metre := _art_rect.size.x / sheet.width_metres
		var metres := 1000 if pixels_per_metre < 0.15 else (250 if pixels_per_metre < 0.5 else 100)
		var origin := Vector2(18, size.y - 19)
		var length := metres * pixels_per_metre
		draw_rect(Rect2(origin - Vector2(7, 19), Vector2(maxf(length, 55) + 16, 31)), UI.SURFACE)
		draw_string(_font, origin - Vector2(0, 4), "%d m" % metres, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, MAP_INK)
		draw_line(origin, origin + Vector2(length, 0), MAP_INK, 2)
		for end in [0.0, length]:
			draw_line(origin + Vector2(end,-2), origin + Vector2(end,4), MAP_INK, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), UI.EDGE, false, 1.0)

func _draw_hypotheses() -> void:
	for source: String in _hypotheses:
		if not _points.has(source):
			continue
		for target: String in _hypotheses[source]:
			if not _points.has(target) or source == target:
				continue
			var direction := _position(source).direction_to(_position(target))
			if direction == Vector2.ZERO:
				continue
			var side := direction.orthogonal()
			var start := _position(source) + direction * 12.0 + side * 4.0
			var end := _position(target) - direction * 12.0 + side * 4.0
			var color := Color("#763e2e")
			draw_dashed_line(start, end, color, 2.0, 7.0, true, true)
			var arrow := start.lerp(end, 0.67)
			draw_line(arrow, arrow - direction * 9.0 + side * 5.0, color, 2.0, true)
			draw_line(arrow, arrow - direction * 9.0 - side * 5.0, color, 2.0, true)

func _zoom_center(factor: float) -> void:
	_zoom_at(size * 0.5, factor)

func _zoom_at(anchor: Vector2, factor: float) -> void:
	var next := clampf(_zoom * factor, 1.0, 12.0)
	_pan = anchor - size * 0.5 - (anchor - size * 0.5 - _pan) * (next / _zoom)
	_zoom = next
	_place_markers()

func _reset_view() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_place_markers()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_press_point = event.position
			elif _dragging and event.button_index == MOUSE_BUTTON_LEFT and _press_point.distance_to(event.position) < 4.0:
				var id := sheet.institution_at((event.position - _art_rect.position) / _art_rect.size, markers)
				if not id.is_empty():
					_pick_pin(id)
				elif show_leads and not drawing_lead:
					_open_line(event.position)
			_dragging = event.pressed
			accept_event()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_at(get_local_mouse_position(), 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_pan += event.relative
		_place_markers()
		accept_event()

func focus_site(id: String) -> void:
	if not _points.has(id):
		return
	_zoom = 5.0
	_place_markers()
	_pan += size * 0.5 - _position(id)
	_place_markers()

func _toggle_pencil() -> void:
	drawing_lead = not drawing_lead
	first_pin = ""
	pencil.text = "Cancel: pick first pin" if drawing_lead else "Draw lead"

func _pick_pin(id: String) -> void:
	if not drawing_lead:
		institution_selected.emit(id)
	elif first_pin.is_empty():
		first_pin = id
		pencil.text = "Cancel: pick second pin"
	elif id != first_pin:
		var source := first_pin
		_toggle_pencil()
		lead_opened.emit(source, id)

func _open_line(point: Vector2) -> void:
	var best := 8.0
	var origin := ""
	var partner := ""
	for source: String in _hypotheses:
		for target: String in _hypotheses[source]:
			var start := _position(source)
			var end := _position(target)
			var side := start.direction_to(end).orthogonal() * 4.0
			var nearest := Geometry2D.get_closest_point_to_segment(point, start + side, end + side)
			var distance := point.distance_to(nearest)
			if distance < best:
				best = distance
				origin = source
				partner = target
	if not origin.is_empty():
		lead_opened.emit(origin, partner)
