extends Control
## A procedurally drawn ID photograph for a person: sepia, three-quarter bust, dressed for their
## institution. The same person always gets the same face. Status stamps show assets and removals.
## Original artwork drawn in code; no external images.

const PAPER := Color("#e9dcbc")
const DARK := Color("#2b2219")
const SKIN := [Color("#e2c6a0"), Color("#d3b089"), Color("#bf966d"), Color("#a27a55"), Color("#7f5b3e"), Color("#5e412c")]
const HAIR := [Color("#1f1812"), Color("#3a2a1c"), Color("#5a4129"), Color("#86663f"), Color("#b39a74"), Color("#9c9a94")]
const CLOTHES := {"military": Color("#4f4a33"), "government": Color("#2c2924"), "media": Color("#6d5d47"), "intelligence": Color("#24211e")}
const STAMP := Color("#9b2e22")

var person: Dictionary = {}
var kind := "government"
var show_stamp := true
var _rng := RandomNumberGenerator.new()
var _face := {}

## Makes a portrait for a person dictionary (see CovertLayer) of an institution kind.
static func make(person_data: Dictionary, institution_kind: String, size_px: Vector2, stamp: bool = true) -> Control:
	var portrait: Control = load("res://src/ui/agent_portrait.gd").new()
	portrait.person = person_data
	portrait.kind = institution_kind
	portrait.show_stamp = stamp
	portrait.custom_minimum_size = size_px
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.clip_contents = true
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	portrait.tooltip_text = ""
	portrait._roll()
	return portrait

func _roll() -> void:
	_rng.seed = hash(str(person.get("name", "")) + str(person.get("id", "")))
	var r := _rng
	var rank := int(person.get("rank", 1))
	_face = {
		"width": r.randf_range(0.86, 1.08), "jaw": r.randf_range(0.0, 1.0), "skin": SKIN[r.randi() % SKIN.size()],
		"hair": HAIR[mini(HAIR.size() - 1, r.randi() % 5 + (1 if rank == 3 and r.randf() < 0.5 else 0))],
		"style": r.randi() % 7, "brow": r.randf_range(-0.25, 0.25), "eye_gap": r.randf_range(6.0, 8.0),
		"nose": r.randf_range(0.8, 1.25), "mouth": r.randf_range(-0.8, 0.8), "glasses": r.randf() < 0.28,
		"moustache": r.randf() < 0.22, "beard": r.randf() < 0.12, "lines": rank == 3 or r.randf() < 0.2,
		"tilt": r.randf_range(-2.5, 2.5), "tone": r.randf_range(-0.04, 0.04), "cap": kind == "military" and rank >= 2 and r.randf() < 0.75,
		"tie": r.randf() < 0.7,
	}
	if _face.style == 6:
		_face.glasses = false

func _draw() -> void:
	var s := size / Vector2(100, 125)
	var k := minf(s.x, s.y)
	var offset := (size - Vector2(100, 125) * k) / 2.0
	draw_set_transform(offset, 0.0, Vector2(k, k))
	var f := _face
	var gone: bool = person.get("status", "") == "gone"
	# Photo backing with a soft studio gradient.
	draw_rect(Rect2(0, 0, 100, 125), _tone(PAPER.darkened(0.12)))
	for band in 10:
		draw_rect(Rect2(0, band * 12.5, 100, 12.5), _tone(PAPER.darkened(0.04 + 0.018 * band)), true)
	draw_circle(Vector2(54, 46), 44, _tone(Color(PAPER.lightened(0.15), 0.35)))
	# Tighter head-and-shoulders crop: the figure is drawn zoomed around the face.
	var zoom := 1.32
	var focus := Vector2(50, 64)
	draw_set_transform(offset + focus * k * (1.0 - zoom), 0.0, Vector2(k * zoom, k * zoom))
	var skin: Color = f.skin
	var hair: Color = f.hair
	var cx: float = 50.0 + f.tilt
	# Hair that falls behind the head.
	if f.style in [3, 4]:
		_ellipse(Vector2(cx, 56), Vector2(22 * f.width, 30), _tone(hair))
		if f.style == 3:
			draw_rect(Rect2(cx - 21 * f.width, 52, 42 * f.width, 34), _tone(hair))
	# Shoulders and clothes.
	var cloth: Color = CLOTHES.get(kind, CLOTHES.government)
	var body := PackedVector2Array([Vector2(4, 125), Vector2(10, 98), Vector2(28, 86), Vector2(72, 86), Vector2(90, 98), Vector2(96, 125)])
	draw_colored_polygon(body, _tone(cloth))
	draw_rect(Rect2(cx - 7, 66, 14, 22), _tone(skin.darkened(0.12)))
	_clothes_detail(cx, cloth)
	# Head.
	var head_w: float = 17.0 * f.width
	_ellipse(Vector2(cx - head_w + 1, 54), Vector2(3, 5), _tone(skin.darkened(0.08)))
	_ellipse(Vector2(cx + head_w - 1, 54), Vector2(3, 5), _tone(skin.darkened(0.08)))
	var jaw: float = lerpf(0.82, 1.0, f.jaw)
	var head := _ellipse_points(Vector2(cx, 52), Vector2(head_w, 22), 28)
	for i in head.size():
		if head[i].y > 52:
			head[i].x = cx + (head[i].x - cx) * jaw
	draw_colored_polygon(head, _tone(skin))
	# Shadow on the far cheek.
	var shade := _ellipse_points(Vector2(cx + head_w * 0.55, 56), Vector2(head_w * 0.45, 17), 18)
	draw_colored_polygon(shade, _tone(Color(skin.darkened(0.25), 0.35)))
	_hair_top(cx, head_w, hair)
	# Features.
	var eye_y := 52.0
	var gap: float = f.eye_gap
	for side in [-1, 1]:
		var eye := Vector2(cx + side * gap, eye_y)
		_ellipse(eye, Vector2(3.2, 1.7), _tone(Color("#efe6d2")))
		draw_circle(eye + Vector2(0.4, 0.2), 1.3, _tone(DARK))
		var brow_y: float = eye_y - 5.0 + side * f.brow
		draw_line(Vector2(eye.x - 4, brow_y + 0.6), Vector2(eye.x + 4, brow_y - 0.4 * side * f.brow * 4), _tone(hair.darkened(0.3)), 1.6)
		if f.lines:
			draw_line(eye + Vector2(side * 4, 2.5), eye + Vector2(side * 6, 3.5), _tone(skin.darkened(0.3)), 0.7)
	var nose: float = f.nose
	draw_polyline(PackedVector2Array([Vector2(cx + 0.5, eye_y + 1), Vector2(cx - 1.5, eye_y + 8 * nose), Vector2(cx + 2, eye_y + 8.5 * nose)]),
		_tone(skin.darkened(0.35)), 1.0)
	var mouth_y := eye_y + 14.0
	var curve: float = f.mouth
	draw_polyline(PackedVector2Array([Vector2(cx - 5, mouth_y + curve * 0.6), Vector2(cx, mouth_y - curve * 0.4), Vector2(cx + 5, mouth_y + curve * 0.6)]),
		_tone(Color("#6b3b2c").darkened(0.1)), 1.4)
	if f.lines:
		draw_line(Vector2(cx - 7, mouth_y - 4), Vector2(cx - 8, mouth_y + 1), _tone(skin.darkened(0.25)), 0.7)
		draw_line(Vector2(cx + 7, mouth_y - 4), Vector2(cx + 8, mouth_y + 1), _tone(skin.darkened(0.25)), 0.7)
	if f.moustache:
		draw_colored_polygon(PackedVector2Array([Vector2(cx - 6, mouth_y - 2), Vector2(cx, mouth_y - 4), Vector2(cx + 6, mouth_y - 2), Vector2(cx, mouth_y - 1.5)]), _tone(hair))
	if f.beard:
		var beard := PackedVector2Array()
		for point in _ellipse_points(Vector2(cx, 60), Vector2(head_w * jaw, 14), 20):
			if point.y > 62:
				beard.append(point)
		beard.append(Vector2(cx + 6, mouth_y + 2))
		beard.append(Vector2(cx - 6, mouth_y + 2))
		if beard.size() >= 3:
			draw_colored_polygon(beard, _tone(Color(hair, 0.9)))
	if f.glasses:
		for side in [-1, 1]:
			draw_arc(Vector2(cx + side * gap, eye_y), 4.6, 0, TAU, 18, _tone(DARK), 1.1)
		draw_line(Vector2(cx - gap + 4.6, eye_y), Vector2(cx + gap - 4.6, eye_y), _tone(DARK), 1.0)
	if f.cap:
		_cap(cx, head_w)
	# Vignette and edge wear.
	draw_set_transform(offset, 0.0, Vector2(k, k))
	for i in 6:
		var a := 0.07 + i * 0.025
		draw_rect(Rect2(i, i, 100 - i * 2, 125 - i * 2), Color(0.17, 0.13, 0.08, a), false, 1.0)
	_grain()
	draw_set_transform(Vector2.ZERO)
	if gone:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.3, 0.28, 0.25, 0.55))
		draw_line(Vector2(4, 4), size - Vector2(4, 4), STAMP, 3.0)
		draw_line(Vector2(size.x - 4, 4), Vector2(4, size.y - 4), STAMP, 3.0)
	elif show_stamp and person.get("status", "") == "asset":
		_stamp("ASSET")
	draw_rect(Rect2(Vector2.ZERO, size), Color("#5b5244"), false, 1.0)

func _clothes_detail(cx: float, cloth: Color) -> void:
	var collar := cloth.darkened(0.25)
	match kind:
		"military":
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 10, 84), Vector2(cx, 96), Vector2(cx + 10, 84), Vector2(cx + 7, 82), Vector2(cx - 7, 82)]), _tone(collar))
			for side in [-1, 1]:
				draw_rect(Rect2(cx + side * 30 - 8, 87, 16, 4), _tone(Color("#a48a4e")))
				draw_rect(Rect2(cx + side * 9 - 2.5, 86, 5, 4), _tone(Color("#7b2a22")))
			for i in 3:
				draw_circle(Vector2(cx, 102 + i * 9), 1.4, _tone(Color("#b49a5e")))
			var rank := int(person.get("rank", 1))
			for i in rank:
				draw_circle(Vector2(cx - 24 + i * 4, 110), 1.3, _tone(Color("#c8b27a")))
		"government":
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 9, 84), Vector2(cx, 104), Vector2(cx + 9, 84)]), _tone(Color("#ece5d6")))
			if _face.tie:
				draw_colored_polygon(PackedVector2Array([Vector2(cx - 2, 86), Vector2(cx + 2, 86), Vector2(cx + 3, 102), Vector2(cx, 106), Vector2(cx - 3, 102)]), _tone(Color("#5a2c27")))
			draw_line(Vector2(cx - 9, 84), Vector2(cx - 3, 118), _tone(collar), 1.5)
			draw_line(Vector2(cx + 9, 84), Vector2(cx + 3, 118), _tone(collar), 1.5)
		"media":
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 10, 84), Vector2(cx - 2, 98), Vector2(cx, 92), Vector2(cx + 2, 98), Vector2(cx + 10, 84)]), _tone(Color("#d9d0bd")))
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 4, 86), Vector2(cx + 4, 86), Vector2(cx, 94)]), _tone(_face.skin.darkened(0.1)))
		_:
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 12, 82), Vector2(cx + 12, 82), Vector2(cx + 9, 92), Vector2(cx - 9, 92)]), _tone(collar))
			draw_line(Vector2(cx - 14, 92), Vector2(cx - 26, 125), _tone(collar.lightened(0.1)), 1.5)
			draw_line(Vector2(cx + 14, 92), Vector2(cx + 26, 125), _tone(collar.lightened(0.1)), 1.5)

func _hair_top(cx: float, head_w: float, hair: Color) -> void:
	var style: int = _face.style
	if style == 6:
		# Bald with a fringe at the sides.
		for side in [-1, 1]:
			_ellipse(Vector2(cx + side * (head_w - 2), 47), Vector2(3, 6), _tone(hair))
		return
	var points := PackedVector2Array()
	var top := 23.0 + (3.0 if style == 5 else 0.0)
	for i in 21:
		var angle := PI + PI * i / 20.0
		points.append(Vector2(cx + cos(angle) * (head_w + 1.5), 50 + sin(angle) * top))
	# The fringe line, from right temple back to the left.
	var fringe_y := 38.0 + (4.0 if style in [1, 4] else 0.0)
	match style:
		0:
			points.append(Vector2(cx + head_w * 0.6, fringe_y))
			points.append(Vector2(cx - head_w * 0.7, fringe_y - 1))
		1:
			points.append(Vector2(cx + head_w * 0.5, fringe_y - 3))
			points.append(Vector2(cx - head_w * 0.2, fringe_y))
			points.append(Vector2(cx - head_w * 0.9, fringe_y - 2))
		2:
			points.append(Vector2(cx + head_w * 0.8, fringe_y + 2))
			points.append(Vector2(cx + head_w * 0.1, fringe_y - 4))
			points.append(Vector2(cx - head_w * 0.8, fringe_y + 1))
		_:
			points.append(Vector2(cx + head_w * 0.7, fringe_y + 1))
			points.append(Vector2(cx, fringe_y - 2))
			points.append(Vector2(cx - head_w * 0.7, fringe_y + 1))
	draw_colored_polygon(points, _tone(hair))
	if style == 4:
		_ellipse(Vector2(cx, 26), Vector2(8, 6), _tone(hair))
	if style == 5:
		for i in 7:
			draw_circle(Vector2(cx - head_w + i * head_w / 3.0, 31 + (i % 2) * 2), 4, _tone(hair))

func _cap(cx: float, head_w: float) -> void:
	var cap := Color("#3d3a28")
	draw_colored_polygon(PackedVector2Array([Vector2(cx - head_w - 3, 37), Vector2(cx - head_w - 1, 24), Vector2(cx - 4, 18),
		Vector2(cx + head_w + 5, 22), Vector2(cx + head_w + 3, 37)]), _tone(cap))
	draw_rect(Rect2(cx - head_w - 3, 33, head_w * 2 + 6, 4), _tone(Color("#7b2a22")))
	_ellipse(Vector2(cx + 1, 38.5), Vector2(head_w + 3, 3), _tone(DARK))
	draw_circle(Vector2(cx, 28), 3, _tone(Color("#b8a06a")))

func _stamp(text: String) -> void:
	var font := ThemeDB.fallback_font
	var theme_font := get_theme_font("font", "Label")
	if theme_font:
		font = theme_font
	var font_size := int(size.x * 0.2)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_set_transform(Vector2(size.x * 0.5, size.y * 0.82), -0.2)
	var frame := Rect2(-width / 2.0 - 4, -font_size * 0.85, width + 8, font_size * 1.15)
	draw_rect(frame, Color(STAMP, 0.85), false, 2.0)
	draw_string(font, Vector2(-width / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(STAMP, 0.9))
	draw_set_transform(Vector2.ZERO)

func _grain() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = _rng.seed
	for i in 60:
		draw_rect(Rect2(r.randf() * 100, r.randf() * 125, 0.7, 0.7), Color(0.2, 0.15, 0.1, r.randf_range(0.05, 0.18)))

## Pulls every colour towards one sepia print, with a little per-photo variation.
func _tone(color: Color) -> Color:
	var gray := color.get_luminance()
	var sepia := Color(gray * 1.07 + 0.04, gray * 0.95 + 0.025, gray * 0.78)
	var mixed := color.lerp(sepia, 0.62)
	mixed = mixed.lightened(_face.get("tone", 0.0)) if _face.get("tone", 0.0) > 0 else mixed.darkened(-_face.get("tone", 0.0))
	mixed.a = color.a
	if person.get("status", "") == "gone":
		var g := mixed.get_luminance()
		return Color(g, g, g, color.a)
	return mixed

func _ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	draw_colored_polygon(_ellipse_points(center, radius, 24), color)

func _ellipse_points(center: Vector2, radius: Vector2, count: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in count:
		var angle := TAU * i / count
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	return points
