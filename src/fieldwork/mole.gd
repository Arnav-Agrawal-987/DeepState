extends RefCounted
## Mole hunt. Counter-intelligence chatter describes one of your sources: the asset drawing the most
## attention. The clues are true of that asset; together they rule out every other one. Name them.
##   right -> "certain": exposure falls further and the leak's heat drops
##   wrong -> "botched": the accused asset resents it

const MIN_ASSETS := 3

static func available(context: Dictionary) -> bool:
	var run: SimulationRun = context.get("run")
	return run != null and CovertLayer.enabled(run) and CovertLayer.assets(run).size() >= MIN_ASSETS

static func begin(rng: RandomNumberGenerator, _catalog: Dictionary, _tip: String, context: Dictionary = {}) -> Dictionary:
	var run: SimulationRun = context.get("run")
	var suspects := []
	var leak := {}
	for person: Dictionary in CovertLayer.assets(run):
		var entry := {"id": person.id, "name": person.name, "where": run.institution_name(person.institution),
			"method": str(person.leverage), "rank": int(person.rank), "title": person.title}
		suspects.append(entry)
		if leak.is_empty() or float(person.heat) > float(run.state.people[leak.id].heat):
			leak = entry
	suspects.sort_custom(func(a: Dictionary, b: Dictionary): return a.name < b.name)
	var clues := []
	var facts := _facts(leak, suspects)
	for i in range(facts.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Dictionary = facts[i]
		facts[i] = facts[j]
		facts[j] = swap
	# Negative facts first: they make the reader cross names off.
	facts.sort_custom(func(a: Dictionary, b: Dictionary): return a.negative and not b.negative)
	var standing := suspects.duplicate()
	for fact: Dictionary in facts:
		if standing.size() <= 1:
			break
		var after := standing.filter(fact.test)
		if after.size() < standing.size():
			clues.append(fact.text)
			standing = after
	if standing.size() > 1:
		clues.append("Of those who fit, it is the one running hottest. Check their heat.")
	return {"suspects": suspects, "clues": clues, "answer": leak.id}

static func _facts(leak: Dictionary, suspects: Array) -> Array:
	var facts := []
	var places := {}
	var methods := {}
	for suspect: Dictionary in suspects:
		places[suspect.where] = true
		methods[suspect.method] = true
	for place: String in places:
		if place == leak.where:
			facts.append({"text": "The source works at %s." % place, "negative": false,
				"test": func(s: Dictionary): return s.where == place})
		else:
			facts.append({"text": "Nobody at %s is involved." % place, "negative": true,
				"test": func(s: Dictionary): return s.where != place})
	var verbs := {"money": "was bought", "ideology": "was won over by conviction", "coercion": "was frightened into it", "ego": "was flattered into it"}
	for method: String in methods:
		if method == leak.method:
			facts.append({"text": "The source %s." % verbs.get(method, "was recruited"), "negative": false,
				"test": func(s: Dictionary): return s.method == method})
		else:
			facts.append({"text": "Whoever it is never %s." % str(verbs.get(method, "was recruited")).trim_prefix("was "), "negative": true,
				"test": func(s: Dictionary): return s.method != method})
	var rank := int(leak.rank)
	if rank > 1:
		facts.append({"text": "The source is not a junior.", "negative": true, "test": func(s: Dictionary): return int(s.rank) > 1})
	if rank < 3:
		facts.append({"text": "The source is not head of their institution.", "negative": true, "test": func(s: Dictionary): return int(s.rank) < 3})
	facts.append({"text": "The source holds rank %d." % rank, "negative": false, "test": func(s: Dictionary): return int(s.rank) == rank})
	return facts

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is int and input >= 0 and input < sheet.suspects.size():
		sheet.selected = input
		return ""
	if input is String and input == "file":
		if not sheet.has("selected"):
			return "Name one source."
		sheet.chosen = sheet.suspects[int(sheet.selected)].id
		sheet.status = "solved" if sheet.chosen == sheet.answer else "closed"
		sheet.verdict = "certain" if sheet.chosen == sheet.answer else "botched"
	return ""
