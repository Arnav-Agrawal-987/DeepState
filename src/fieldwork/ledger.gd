extends RefCounted

static func begin(rng: RandomNumberGenerator, _catalog: Dictionary, _tip: String) -> Dictionary:
	var slips := []
	for i in 6:
		slips.append(5 * rng.randi_range(2, 16))
	var first := rng.randi_range(0, 2)
	var second := rng.randi_range(3, 5)
	return {"slips": slips, "target": slips[first] + slips[second], "selected": []}

static func total(sheet: Dictionary) -> int:
	var sum := 0
	for i: int in sheet.selected:
		sum += int(sheet.slips[i])
	return sum

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is int and input >= 0 and input < sheet.slips.size():
		if input in sheet.selected:
			sheet.selected.erase(input)
		else:
			sheet.selected.append(input)
	elif input is String and input == "file":
		if total(sheet) != sheet.target:
			return "The entries must add up to the requested total."
		sheet.status = "solved"
	return ""
