extends RefCounted
## Talking points. Six lines for the meeting; take three. Each line plays on one motive, and the
## person's file says how much of each motive they have. Appeals to duty backfire on the loyal.
## Pull = sum of the person's motive for each line (duty lines subtract loyalty).
##   pull >= spec.certain_at  -> "certain": they are yours
##   pull <  spec.refuse_below -> "refused": they walk out
##   otherwise the order runs at its odds plus spec.chance.

const MOTIVES := ["ideology", "ambition", "greed", "fear", "loyalty"]
const HAND := 3

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String, context: Dictionary = {}) -> Dictionary:
	var run: SimulationRun = context.get("run")
	var person: Dictionary = run.state.people.get(context.get("person", ""), {}) if run else {}
	var motives := {}
	for motive: String in MOTIVES:
		motives[motive] = float(person.get(motive, rng.randf()))
	var lead_motive: String = {"persuade": "ideology", "flatter": "ambition"}.get(context.get("action", ""), "ideology")
	var deal: Array = [lead_motive, lead_motive]
	for motive: String in MOTIVES:
		if motive != lead_motive:
			deal.append(motive)
	var lines: Dictionary = catalog.get("approach_lines", {})
	var cards := []
	var used := {}
	for motive: String in deal:
		var pool: Array = lines.get(motive, ["(%s)" % motive])
		var text: String = pool[rng.randi_range(0, pool.size()-1)]
		var guard := 0
		while used.has(text) and guard < 10:
			text = pool[rng.randi_range(0, pool.size()-1)]
			guard += 1
		used[text] = true
		cards.append({"text": text, "motive": motive})
	for i in range(cards.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Dictionary = cards[i]
		cards[i] = cards[j]
		cards[j] = swap
	return {"cards": cards, "motives": motives, "selected": [], "name": person.get("name", "the contact")}

static func value(sheet: Dictionary, index: int) -> float:
	var motive: String = sheet.cards[index].motive
	var amount := float(sheet.motives.get(motive, 0.0))
	return -amount if motive == "loyalty" else amount

static func pull(sheet: Dictionary, picks: Array = []) -> float:
	var total := 0.0
	for index: int in (picks if not picks.is_empty() else sheet.selected):
		total += value(sheet, index)
	return total

static func best(sheet: Dictionary) -> float:
	var values := []
	for i in sheet.cards.size():
		values.append(value(sheet, i))
	values.sort()
	values.reverse()
	return values[0] + values[1] + values[2]

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is int and input >= 0 and input < sheet.cards.size():
		if input in sheet.selected:
			sheet.selected.erase(input)
		elif sheet.selected.size() < HAND:
			sheet.selected.append(input)
		else:
			return "Three talking points. Strike one first."
	elif input is String and input == "file":
		if sheet.selected.size() != HAND:
			return "Choose three talking points."
		sheet.pull = snappedf(pull(sheet), 0.01)
		sheet.best = snappedf(best(sheet), 0.01)
		sheet.status = "solved"
		if sheet.pull >= float(sheet.spec.get("certain_at", 2.0)):
			sheet.verdict = "certain"
		elif sheet.pull < float(sheet.spec.get("refuse_below", 1.0)):
			sheet.verdict = "refused"
		else:
			sheet.verdict = ""
	return ""
