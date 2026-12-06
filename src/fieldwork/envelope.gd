extends RefCounted
## Sealed offer. Five envelopes; the person has a price, worked out from rank and what their file
## says about greed and loyalty, less a discount if you hold a secret on them.
##   under the price -> "refused" (insulted: the bribe fails)
##   at or over     -> "certain"; the envelope's contents are paid when the order resolves.

const BASE := {1: 60, 2: 100, 3: 140}
const STEP := 20

static func price_of(rank: int, greed: float, loyalty: float, leverage: bool) -> int:
	var price: int = BASE.get(clampi(rank, 1, 3), 100)
	match Fieldwork.band(greed):
		"strong": price -= 20
		"little": price += 40
	match Fieldwork.band(loyalty):
		"strong": price += 40
		"little": price -= 20
	if leverage:
		price -= 20
	return maxi(20, price)

static func begin(rng: RandomNumberGenerator, _catalog: Dictionary, _tip: String, context: Dictionary = {}) -> Dictionary:
	var run: SimulationRun = context.get("run")
	var person: Dictionary = run.state.people.get(context.get("person", ""), {}) if run else {}
	var rank := int(person.get("rank", rng.randi_range(1, 3)))
	var greed := float(person.get("greed", rng.randf()))
	var loyalty := float(person.get("loyalty", rng.randf()))
	var leverage := run != null and not person.is_empty() and not CovertLayer.usable_secret(run, person).is_empty()
	var price := price_of(rank, greed, loyalty, leverage)
	var offset := rng.randi_range(0, 4)
	var offers := []
	for i in 5:
		offers.append(maxi(10, price + (i - offset) * STEP))
	return {"offers": offers, "price": price, "rank": rank, "greed": Fieldwork.band(greed),
		"loyalty": Fieldwork.band(loyalty), "leverage": leverage, "name": person.get("name", "the contact")}

static func move(sheet: Dictionary, input: Variant) -> String:
	if not (input is int) or input < 0 or input >= sheet.offers.size():
		return "Choose one envelope."
	sheet.chosen = int(sheet.offers[input])
	sheet.status = "solved"
	sheet.verdict = "certain" if sheet.chosen >= int(sheet.price) else "refused"
	return ""
