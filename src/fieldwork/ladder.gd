extends RefCounted
const Words = preload("vocabulary.gd")
static var distances: Dictionary

## Breadth-first search uses the same dictionary as the move validator.
static func par(start: String, target: String) -> int:
	var key := start + ":" + target
	if distances.has(key):
		return distances[key]
	var frontier := [start]
	var visited := {start: true}
	var steps := 0
	while not frontier.is_empty():
		steps += 1
		var next := []
		for word: String in frontier:
			for i in word.length():
				for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
					var candidate := word.left(i) + letter + word.substr(i+1)
					if visited.has(candidate) or not Words.accepts(candidate):
						continue
					if candidate == target:
						distances[key] = steps
						return steps
					visited[candidate] = true
					next.append(candidate)
		frontier = next
	return -1

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String, _context: Dictionary = {}) -> Dictionary:
	var pair: Array = catalog.ladders[rng.randi_range(0, catalog.ladders.size()-1)]
	return {"path": [pair[0]], "target": pair[1], "par": par(pair[0], pair[1])}

static func prepare(sheet: Dictionary) -> void:
	if not sheet.has("par"):
		sheet.par = par(sheet.path.front(), sheet.target)
	if sheet.path.size()-1 >= sheet.par+2 and sheet.status == "open":
		sheet.status = "closed"

static func move(sheet: Dictionary, input: Variant) -> String:
	prepare(sheet)
	if sheet.status != "open":
		return "No moves left."
	var word := str(input).strip_edges().to_upper()
	var last: String = sheet.path.back()
	if word.length() != last.length() or not Words.accepts(word):
		return "Enter a dictionary word of %d letters." % last.length()
	var changed := 0
	for i in last.length():
		if word[i] != last[i]:
			changed += 1
	if changed != 1 or word in sheet.path:
		return "Change one letter and use a new word."
	sheet.path.append(word)
	var extra: int = sheet.path.size()-1-int(sheet.par)
	if word == sheet.target:
		sheet.status = "solved"
		sheet.credit = (3-clampi(extra, 0, 2)) / 3.0
	elif extra >= 2:
		sheet.status = "closed"
	return ""
