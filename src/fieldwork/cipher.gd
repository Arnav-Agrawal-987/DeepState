extends RefCounted

static func shift(message: String, steps: int) -> String:
	var output := ""
	for ch in message:
		output += String.chr(65 + posmod(ch.unicode_at(0) - 65 + steps, 26)) if ch >= "A" and ch <= "Z" else ch
	return output

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String) -> Dictionary:
	var key := rng.randi_range(1, 25)
	var line: String = catalog.messages[rng.randi_range(0, catalog.messages.size()-1)]
	return {"key": key, "ciphertext": shift(line, key), "dial": 0}

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is int and input >= 0 and input < 26:
		sheet.dial = input
	elif input is String and input == "file":
		if sheet.dial != sheet.key:
			return "The intercept still reads as code."
		sheet.status = "solved"
	return ""
