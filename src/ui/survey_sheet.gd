extends RefCounted
## A local GeoJSON sheet. Coordinates project to a small equirectangular city plan.
const UI = preload("res://src/ui/operations_theme.gd")
const FILLS := {"field": "#d9ccaa", "airstrip": "#aca593", "pier": "#a3997c", "paper": "#e4dbc1", "park": "#c6c8aa", "water": "#a9b8af", "building": "#b6aa91", "landmark": "#887556"}
const LINES := {"furrow": "#c3b694", "tide": "#93a69e", "road": "#81745f", "street": "#b3a892", "contour": "#aba98e"}
var shapes: Array[Dictionary] = []
var sites := {}
var site_details := {}
var width_metres := 0.0
var extent := Vector2.ONE

func _init(scenario: String) -> void:
	var path := "res://content/maps/%s.json" % scenario
	if not FileAccess.file_exists(path):
		path = "res://content/maps/novara.json"
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	var bounds := Rect2()
	var first := true
	for feature: Dictionary in data.features:
		var geom: Dictionary = feature.geometry
		var layer: String = feature.properties.get("layer", "")
		var coordinates: Array
		match geom.type:
			"Point": coordinates = [geom.coordinates]
			"LineString": coordinates = geom.coordinates
			"Polygon": coordinates = geom.coordinates[0].slice(0,-1)
			_: continue
		var points := PackedVector2Array()
		for pair: Array in coordinates:
			var point := Vector2(pair[0], -pair[1])
			points.append(point)
			bounds = Rect2(point, Vector2.ZERO) if first else bounds.expand(point)
			first = false
		shapes.append({"layer":layer, "points":points, "properties":feature.properties})
	extent = Vector2(bounds.size.x * cos(deg_to_rad(bounds.get_center().y)), bounds.size.y)
	width_metres = extent.x * 111320.0
	extent *= 1000.0 / maxf(extent.x, 0.00001)
	for shape in shapes:
		var points: PackedVector2Array = shape.points
		var center := Vector2.ZERO
		for i in points.size():
			points[i] = (points[i] - bounds.position) / bounds.size
			center += points[i]
		shape.points = points
		if shape.properties.has("institution"):
			sites[shape.properties.institution] = center / points.size()
			site_details[shape.properties.institution] = shape.properties

func paint(canvas: Control, rect: Rect2) -> void:
	var pixels := Transform2D(Vector2(rect.size.x, 0), Vector2(0, rect.size.y), rect.position)
	var scale_factor := rect.size.x / extent.x
	for shape in shapes:
		var layer: String = shape.layer
		var local: PackedVector2Array = pixels * shape.points
		if FILLS.has(layer) and local.size() >= 3:
			canvas.draw_colored_polygon(local, Color(FILLS[layer]))
			if layer in ["building","landmark"]:
				local.append(local[0])
				canvas.draw_polyline(local, Color("#7e735d"), maxf(0.7, 0.65 * scale_factor), true)
		elif LINES.has(layer) and local.size() >= 2:
			canvas.draw_polyline(local, Color(LINES[layer]), (4.8 if layer == "road" else 1.1) * scale_factor, true)
			if layer == "road":
				canvas.draw_polyline(local, Color("#f1e7cc"), 2.9 * scale_factor, true)
	for shape in shapes:
		if shape.layer == "label" or (shape.layer == "street_label" and scale_factor >= 2.0):
			var at: Vector2 = rect.position + rect.size * shape.points[0]
			canvas.draw_string(UI.DISPLAY, at, shape.properties.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#66583f"))

func institution_at(position: Vector2, institutions: Dictionary) -> String:
	for shape in shapes:
		var id: String = shape.properties.get("institution", "")
		if institutions.has(id) and Geometry2D.is_point_in_polygon(position, shape.points):
			return id
	return ""
