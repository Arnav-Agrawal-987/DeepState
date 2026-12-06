extends RefCounted
const Words = preload("vocabulary.gd")

static func begin(_rng: RandomNumberGenerator, catalog: Dictionary, tip: String, _context: Dictionary = {}) -> Dictionary:
	var sheet: Dictionary = catalog.tips[tip].duplicate()
	sheet.guesses = []
	return sheet

static func marks(word: String, answer: String) -> Array:
	var remaining := {}
	var result := []
	for i in answer.length():
		if word[i] == answer[i]:
			result.append("exact")
		else:
			result.append("absent")
			remaining[answer[i]] = int(remaining.get(answer[i], 0)) + 1
	for i in word.length():
		if result[i] == "absent" and remaining.get(word[i], 0) > 0:
			result[i] = "present"
			remaining[word[i]] -= 1
	return result

## Preserve the strongest evidence across guesses and duplicate letters.
static func keyboard(sheet: Dictionary) -> Dictionary:
	var keys := {}
	var strength := ["absent", "present", "exact"]
	for word: String in sheet.guesses:
		var row := marks(word, sheet.answer)
		for i in word.length():
			if strength.find(row[i]) > strength.find(keys.get(word[i], "")):
				keys[word[i]] = row[i]
	return keys

static func move(sheet: Dictionary, input: Variant) -> String:
	var word := str(input).strip_edges().to_upper()
	if word.length() != 5 or not Words.accepts(word):
		return "Enter a five-letter dictionary word."
	if word in sheet.guesses:
		return "That guess is already on the page."
	sheet.guesses.append(word)
	if word == sheet.answer:
		sheet.status = "solved"
	elif sheet.guesses.size() == 4:
		sheet.status = "closed"
	return ""
