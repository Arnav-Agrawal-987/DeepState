extends RefCounted
## Forged counterfoil. The books run over the stated total by exactly one slip's amount, and two
## slips share that amount. The forgery is the one dated on a day the offices were shut (a
## Sunday: the 7th, 14th, 21st or 28th). One filing: strike out the right slip.
##
## Sheets from 0.1.1 (pick slips summing to a target) still load and play by their old rule.

const PAYEES := ["Harbour Works", "Rail Board", "Civic Printers", "Grain Office", "Water Authority", "Customs Hall"]

static func begin(rng: RandomNumberGenerator, _catalog: Dictionary, _tip: String, context: Dictionary = {}) -> Dictionary:
	var run: SimulationRun = context.get("run")
	var payees: Array = PAYEES.duplicate()
	if run:
		payees.clear()
		for id: String in run.scenario.institutions:
			payees.append(run.institution_name(id))
		for extra: String in PAYEES:
			payees.append(extra)
	# Dates are days of the month. The offices close on Sundays: the 7th, 14th, 21st and 28th.
	var sundays := [7, 14, 21, 28]
	var forged_day: int = sundays[rng.randi_range(0, 3)]
	var forged_amount := 10 * rng.randi_range(4, 18)
	var amounts := [forged_amount, forged_amount]
	while amounts.size() < 6:
		var amount := 10 * rng.randi_range(3, 20)
		if amount not in amounts:
			amounts.append(amount)
	var slips := []
	for i in amounts.size():
		var day := forged_day if i == 0 else _open_day(rng)
		slips.append({"payee": payees[rng.randi_range(0, payees.size()-1)], "amount": amounts[i], "day": day})
	# Red herring: one honest slip on another Sunday, with a different amount.
	slips[2 + rng.randi_range(0, 3)].day = sundays[posmod(sundays.find(forged_day) + rng.randi_range(1, 3), 4)]
	var order := range(slips.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	var shuffled := []
	for index: int in order:
		shuffled.append(slips[index])
	var total := 0
	for slip: Dictionary in shuffled:
		total += int(slip.amount)
	return {"slips": shuffled, "stated": total - forged_amount, "forged": order.find(0), "selected": [], "kind": "forgery"}

static func _open_day(rng: RandomNumberGenerator) -> int:
	var day := rng.randi_range(1, 27)
	return day if day % 7 != 0 else day + 1

static func total(sheet: Dictionary) -> int:
	var sum := 0
	for i: int in sheet.selected:
		sum += int(_amount(sheet.slips[i]))
	return sum

static func overrun(sheet: Dictionary) -> int:
	var sum := 0
	for slip: Variant in sheet.slips:
		sum += int(_amount(slip))
	return sum - int(sheet.get("stated", 0))

static func _amount(slip: Variant) -> int:
	return int(slip.amount) if slip is Dictionary else int(slip)

static func move(sheet: Dictionary, input: Variant) -> String:
	var forgery: bool = sheet.get("kind") == "forgery"
	if input is int and input >= 0 and input < sheet.slips.size():
		if input in sheet.selected:
			sheet.selected.erase(input)
		elif forgery:
			sheet.selected = [input]
		else:
			sheet.selected.append(input)
	elif input is String and input == "file":
		if not forgery:
			if total(sheet) != sheet.target:
				return "The entries must add up to the requested total."
			sheet.status = "solved"
			return ""
		if sheet.selected.size() != 1:
			return "Strike out exactly one counterfoil."
		if int(sheet.selected[0]) == int(sheet.forged):
			sheet.status = "solved"
			sheet.verdict = "certain"
		else:
			sheet.status = "closed"
			sheet.verdict = "botched"
	return ""
