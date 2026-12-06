extends RefCounted
## Shared presentation styles and layout primitives for the player screens.

const BG := Color("#222829")
const SURFACE := Color("#e9e1cc")
const EDGE := Color("#8b826c")
const INK := Color("#201f1a")
const MUTED := Color("#504b40")
const ACCENT := Color("#6c5010")
const ALERT := Color("#785216")
const DANGER := Color("#84372e")
const TYPEWRITER := preload("res://assets/fonts/CourierPrime-Regular.ttf")
const DISPLAY := preload("res://assets/fonts/OldStandard-Bold.ttf")
const TYPEWRITER_BOLD := preload("res://assets/fonts/CourierPrime-Bold.ttf")
const STENCIL_FACE := preload("res://assets/fonts/BigShouldersStencilDisplay.ttf")
## Newsprint: Old Standard TT (SIL OFL), cut after late-1800s newspaper and book type. Body text and
## headings use it; the typewriter faces stay for field sheets, ciphers and the map.
const NEWSPRINT := preload("res://assets/fonts/OldStandard-Regular.ttf")
const NEWSPRINT_BOLD := preload("res://assets/fonts/OldStandard-Bold.ttf")

static func body() -> Font:
	return NEWSPRINT

## A theme that sets the typewriter face for everything below a node: sheets, files, letters.
static func paper_theme() -> Theme:
	var paper := Theme.new()
	paper.default_font = TYPEWRITER
	paper.set_font("font", "Label", TYPEWRITER)
	return paper

## Big Shoulders Stencil Display (SIL OFL) at a given weight, 100 to 900: crate-stencil lettering for titles.
static func stencil(weight: int = 800) -> FontVariation:
	var face := FontVariation.new()
	face.base_font = STENCIL_FACE
	face.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return face

static func box(fill: Color, border: Color, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(1)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style

static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = body()
	theme.default_font_size = 17
	theme.set_color("font_color", "Label", INK)
	theme.set_stylebox("panel", "PanelContainer", box(SURFACE, EDGE, 15))
	var focus := box(Color.TRANSPARENT, ACCENT)
	focus.set_border_width_all(2)
	for kind in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", kind, box(Color("#e3dbc4"), EDGE, 9))
		theme.set_stylebox("hover", kind, box(Color("#eed89d"), ACCENT, 9))
		theme.set_stylebox("pressed", kind, box(Color("#debd68"), ACCENT, 9))
		theme.set_stylebox("disabled", kind, box(Color("#ded8c9"), EDGE, 9))
		theme.set_stylebox("focus", kind, focus)
		for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			theme.set_color(state, kind, INK)
		theme.set_color("font_disabled_color", kind, MUTED)
	theme.set_stylebox("panel", "Tree", box(Color("#eee8d8"), EDGE, 6))
	theme.set_color("font_color", "Tree", INK)
	theme.set_constant("v_separation", "Tree", 7)
	theme.set_stylebox("panel", "ItemList", box(SURFACE, EDGE, 6))
	theme.set_color("font_color", "ItemList", INK)
	return theme

static func illustration(parent: Control, art: Texture2D, dimensions: Vector2) -> void:
	var plate := TextureRect.new()
	plate.texture = art
	plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plate.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	plate.custom_minimum_size = dimensions
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(plate)

static func fill(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

static func background(parent: Control) -> void:
	var backdrop := ColorRect.new()
	backdrop.color = BG
	var paper := ShaderMaterial.new()
	paper.shader = preload("res://src/ui/paper.gdshader")
	backdrop.material = paper
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(backdrop)
	fill(backdrop)

static func stack(parent: Node, gap: int = 10) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", gap)
	parent.add_child(column)
	return column

static func row(parent: Node, gap: int = 10) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	parent.add_child(line)
	return line

static func panel(parent: Node, gap: int = 10, padding: int = 15) -> VBoxContainer:
	var frame := PanelContainer.new()
	if padding != 15:
		frame.add_theme_stylebox_override("panel", box(SURFACE, EDGE, padding))
	parent.add_child(frame)
	return stack(frame, gap)

static func label(parent: Node, value: String, size: int = 15, color: Color = INK, heading: bool = false) -> Label:
	var result := Label.new()
	result.text = value
	result.add_theme_font_size_override("font_size", size)
	result.add_theme_color_override("font_color", color)
	if heading:
		result.add_theme_font_override("font", DISPLAY)
	parent.add_child(result)
	return result

static func wrap(parent: Node, value: String, size: int = 15, color: Color = MUTED) -> Label:
	var result := label(parent, value, size, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result

static func button(parent: Node, value: String, command: Callable, primary: bool = false) -> Button:
	var result := Button.new()
	result.text = value
	result.custom_minimum_size.y = 34
	result.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		result.add_theme_stylebox_override("normal", box(Color("#dfbe70"), ACCENT, 9))
	result.pressed.connect(command)
	parent.add_child(result)
	return result

static func scroll(parent: Node) -> ScrollContainer:
	var result := ScrollContainer.new()
	result.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	result.follow_focus = true
	parent.add_child(result)
	return result

static func clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
