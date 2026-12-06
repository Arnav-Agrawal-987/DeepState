extends RefCounted
static var words: Dictionary

static func accepts(word: String) -> bool:
	if words.is_empty():
		var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/puzzle_words.json"))
		for entry: String in source.words:
			words[entry] = true
	return words.has(word)
