extends RefCounted
const Words = preload("vocabulary.gd")

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String) -> Dictionary:
	var pair: Array = catalog.ladders[rng.randi_range(0, catalog.ladders.size()-1)]
	return {"path": [pair[0]], "target": pair[1]}

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is String and input == "<":
		if sheet.path.size() > 1:
			sheet.path.pop_back()
		return ""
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
	if word == sheet.target:
		sheet.status = "solved"
	return ""
