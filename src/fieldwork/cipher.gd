extends RefCounted
## Signals intercept. Two Caesar alphabets alternate by word; the operator always opens FROM DESK,
## which gives one crib for each alphabet. The last two words are the intelligence: a surname and
## the word for what the file holds (DEBTS, AFFAIR...), or a code-group pair when nobody is named.

static func shift(message: String, steps: int) -> String:
	var output := ""
	for ch in message:
		output += String.chr(65 + posmod(ch.unicode_at(0) - 65 + steps, 26)) if ch >= "A" and ch <= "Z" else ch
	return output

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String, context: Dictionary = {}) -> Dictionary:
	var odd := rng.randi_range(1,25)
	var even := 1 + posmod(odd-1 + rng.randi_range(1,24), 25)
	var lead := _lead(rng, catalog, context)
	var payload: String = lead.get("payload", "")
	if payload.is_empty():
		var groups: Array = catalog.signal_groups
		var first: int = rng.randi_range(0, groups.size()-1)
		var second := posmod(first + rng.randi_range(1, groups.size()-1), groups.size())
		payload = "%s %s" % [groups[first], groups[second]]
	var text := "FROM DESK " + str(catalog.messages[rng.randi_range(0,catalog.messages.size()-1)]) + " " + payload
	var tokens := text.split(" ")
	for i in tokens.size():
		tokens[i] = shift(tokens[i], odd if i % 2 == 0 else even)
	var sheet := {"ciphertext":" ".join(tokens), "answer":payload, "attempts":[], "wheel":[0, 0]}
	if lead.has("secret"):
		sheet.lead_secret = lead.secret
		sheet.subject = lead.get("subject", "")
	return sheet

## Who the intercept is about. A dig reads the target's own file; a wiretap overhears whoever at
## the tapped institution has something to hide.
static func _lead(rng: RandomNumberGenerator, catalog: Dictionary, context: Dictionary) -> Dictionary:
	var run: SimulationRun = context.get("run")
	if not run or not CovertLayer.enabled(run):
		return {}
	var words: Dictionary = catalog.get("secret_words", {})
	if context.get("action") == "dig":
		var person: Dictionary = run.state.people.get(context.get("person", ""), {})
		if person.is_empty():
			return {}
		var surname := _surname(person)
		var hidden: Array = person.secrets.filter(func(s: Dictionary): return not s.known)
		if not hidden.is_empty():
			# Story files are written in reveal order; generated ones are read in any order.
			var secret: Dictionary = hidden.front() if person.has("character") else hidden[rng.randi_range(0, hidden.size()-1)]
			return {"payload": "%s %s" % [surname, _word(words, secret.kind)], "secret": {"person": person.id, "id": secret.id}}
		var kinds := CovertLayer._remaining_common(run, person)
		if kinds.is_empty():
			return {"payload": "%s NOTHING" % surname, "secret": {"person": person.id, "none": true}}
		var kind: String = kinds[rng.randi_range(0, kinds.size()-1)]
		return {"payload": "%s %s" % [surname, _word(words, kind)], "secret": {"person": person.id, "kind": kind}}
	var target: String = context.get("target", "")
	if target.is_empty():
		return {}
	var candidates := []
	for person: Dictionary in CovertLayer.people_at(run, target):
		for secret: Dictionary in person.secrets:
			if not secret.known:
				candidates.append([person, secret])
	if candidates.is_empty():
		return {}
	var pick: Array = candidates[rng.randi_range(0, candidates.size()-1)]
	return {"payload": "%s %s" % [_surname(pick[0]), _word(words, pick[1].kind)],
		"secret": {"person": pick[0].id, "id": pick[1].id}, "subject": pick[0].name}

static func _surname(person: Dictionary) -> String:
	var parts: PackedStringArray = str(person.name).split(" ", false)
	var word := ""
	for ch in parts[parts.size()-1].to_upper():
		if ch >= "A" and ch <= "Z":
			word += ch
	return word

static func _word(words: Dictionary, kind: String) -> String:
	return str(words.get(kind, kind.replace("_", "").to_upper()))

static func prepare(sheet: Dictionary) -> void:
	if not sheet.has("answer"):
		# An intercept already printed by 0.1.1 used a single alphabet.
		sheet.answer = shift(sheet.ciphertext, -int(sheet.key))
		sheet.attempts = []
		sheet.legacy = true
	if not sheet.has("wheel"):
		sheet.wheel = [0, 0]

## Input: a transcription string, or ["wheel", channel, delta] to turn an alphabet strip.
static func move(sheet: Dictionary, input: Variant) -> String:
	prepare(sheet)
	if input is Array and input.size() == 3 and input[0] == "wheel":
		var channel := clampi(int(input[1]), 0, 1)
		sheet.wheel[channel] = posmod(int(sheet.wheel[channel]) + int(input[2]), 26)
		return ""
	var guess := " ".join(str(input).to_upper().split(" ", false))
	var format: String = sheet.answer
	if guess.length() != format.length():
		return "Match the number and length of the final words."
	for i in format.length():
		if (format[i] == " " and guess[i] != " ") or (format[i] != " " and not guess[i] in "ABCDEFGHIJKLMNOPQRSTUVWXYZ"):
			return "Match the printed word breaks using letters only."
	if guess in sheet.attempts:
		return "That transcription is already in the log."
	sheet.attempts.append(guess)
	if guess == sheet.answer:
		sheet.status = "solved"
		sheet.verdict = "certain"
	elif sheet.attempts.size() >= 3:
		sheet.status = "closed"
		sheet.verdict = "botched"
	else:
		return "Checksum mismatch. Check both alphabet strips."
	return ""

## The ciphertext as read through the current wheel settings.
static func preview(sheet: Dictionary) -> String:
	var tokens: PackedStringArray = str(sheet.ciphertext).split(" ")
	for i in tokens.size():
		tokens[i] = shift(tokens[i], int(sheet.wheel[i % 2]))
	return " ".join(tokens)
