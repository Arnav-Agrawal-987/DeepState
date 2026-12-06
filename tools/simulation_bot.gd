extends RefCounted
## Player policies, from no play at all to opponent modelling and Monte Carlo planning.
##
## Every policy plans on `player_planning_fork()`, which replaces each institution's private brain
## with what the public record reveals. No policy reads an institution's hidden beliefs.
class_name SimulationBot

## Ordered weakest to strongest. This is the ladder the benchmark and the tuner use.
const POLICIES := ["idle", "random", "spammer", "turtle", "drainer", "financier", "rotator", "greedy", "planner",
	"reader", "montecarlo", "best_response", "operative", "walkthrough"]
const ARCHETYPES := ["spammer", "turtle", "drainer", "financier", "rotator"]
const SEARCH_WIDTH := 5
const ROLLOUTS := 4
const ROLLOUT_DAYS := 6
const BEST_RESPONSE_PATH := "res://tools/best_response_weights.json"

## Reader heuristics. The best-response bot is the same policy with trained weights.
const READER_DEFAULTS := {
	"quiet_exposure": 22.0, "cash_floor": 260.0, "fund_margin": 6.0, "target_influence": 60.0,
	"vig_avoid": 0.5, "audit_memory": 5.0, "audit_risk": 0.6, "hub_weight": 1.0, "epicenter_weight": 1.5,
	"relief_pressure": 0.75, "max_cultivate": 2.0, "min_score": 0.15, "support_cash": 600.0,
	"exposure_headroom": 10.0,
}

var policy: String
var weights: Dictionary
var random := RandomNumberGenerator.new()

func _init(name: String, seed_value: int, custom_weights: Dictionary = {}) -> void:
	policy = name
	random.seed = seed_value
	weights = READER_DEFAULTS.duplicate()
	# Monte Carlo rolls out with the strongest known reader weights.
	if name in ["best_response", "montecarlo"] and custom_weights.is_empty():
		custom_weights = load_weights(BEST_RESPONSE_PATH)
	for key: String in custom_weights:
		if weights.has(key):
			weights[key] = float(custom_weights[key])

static func load_weights(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

## Applies a bot's orders to the real run: institution operations, person orders, plays and accepted
## favours. Returns the orders that were accepted.
static func apply_orders(run: SimulationRun, orders: Array) -> Array:
	var applied := []
	for order: Dictionary in orders:
		var ok := false
		if order.has("accept"):
			ok = CovertLayer.accept_offer(run, order.accept)
		elif order.has("play"):
			ok = CovertLayer.start_play(run, order.play, order.get("person", ""), order.get("target", ""))
		elif order.has("verb"):
			ok = CovertLayer.queue_verb(run, order.person, order.verb)
		else:
			ok = run.queue_order(order.institution, order.operation)
		if ok:
			applied.append(order)
	return applied

## A short label for counting orders in benchmarks.
static func order_label(order: Dictionary) -> String:
	if order.has("accept"):
		return "favour"
	if order.has("play"):
		return "play:" + order.play
	if order.has("verb"):
		return "person:" + order.verb
	return order.operation

func choose_orders(run: SimulationRun) -> Array:
	var model := run.player_planning_fork()
	match policy:
		"idle":
			return []
		"random":
			return _random_orders(model)
		"spammer":
			return _spammer(model)
		"turtle":
			return _turtle(model)
		"drainer":
			return _drainer(model)
		"financier":
			return _financier(model)
		"rotator":
			return _rotator(model)
		"greedy":
			return _greedy_plan(model).orders
		"reader", "best_response":
			return _reader_orders(model)
		"operative":
			return _operative(run, model)
		"walkthrough":
			return _walkthrough(run, model)
		"montecarlo":
			return _montecarlo(model)
		_:
			return _lookahead_plan(model)

func choose_response(run: SimulationRun) -> int:
	run = run.player_planning_fork()
	var indices := run.legal_responses()
	if policy == "idle":
		return indices.back()
	if policy == "random":
		return indices[random.randi_range(0, indices.size() - 1)]
	if policy == "financier":
		return _financier_response(run)
	if policy == "walkthrough":
		return _walkthrough_response(run)
	if policy in ARCHETYPES or policy in ["reader", "best_response", "operative"]:
		return _relevance_response(run)
	var best_score := -INF
	var best_index: int = indices.front()
	for index in indices:
		var branch := run.fork()
		branch.resolve_crisis(index)
		var score := _score(branch)
		if policy in ["planner", "montecarlo"] and not branch.state.is_lost:
			score = score * 0.35 + _greedy_plan(branch).score * 0.65
		if score > best_score:
			best_index = index
			best_score = score
	return best_index

## The response with the best projected relevance. Cheap, and what a careful human would check first.
func _relevance_response(run: SimulationRun) -> int:
	var choices := run.crisis_choices()
	var best_index: int = run.legal_responses().back()
	var best := -INF
	for index in run.legal_responses():
		var value := run.projected_relevance(choices[index]) - run.required_relevance()
		if value > best + 0.5:
			best = value
			best_index = index
	return best_index

# --- Fixed patterns ----------------------------------------------------------------------------

func _try(plan: SimulationRun, orders: Array, id: String, key: String) -> bool:
	if plan.queue_order(id, key):
		orders.append({"institution": id, "operation": key})
		return true
	return false

## The institution most others depend on, from the opening graph.
func _hub(plan: SimulationRun) -> String:
	var selected := ""
	var best := -1.0
	for id: String in plan.scenario.institutions:
		var total := 0.0
		for weight: float in plan.scenario.dependencies.get(id, {}).values():
			total += weight
		if total > best:
			best = total
			selected = id
	return selected

func _by_influence(plan: SimulationRun, descending: bool) -> Array:
	var ids: Array = plan.scenario.institutions.keys()
	ids.sort_custom(func(a: String, b: String):
		var x: float = plan.state.institutions[a].influence
		var y: float = plan.state.institutions[b].influence
		return x > y if descending else x < y)
	return ids

## Cultivates the same hub every day.
func _spammer(plan: SimulationRun) -> Array:
	var orders := []
	var target := _hub(plan)
	if plan.state.get_currency("exposure") >= 30.0:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	if plan.state.get_currency("cash") < 200.0:
		_try(plan, orders, target, "fundraise")
	_try(plan, orders, target, "cultivate")
	return orders

## Stays quiet and cultivates only when nearly invisible.
func _turtle(plan: SimulationRun) -> Array:
	var orders := []
	_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	if plan.state.get_currency("exposure") < 8.0 and plan.state.get_currency("cash") > 400.0:
		_try(plan, orders, _by_influence(plan, false).front(), "cultivate")
	return orders

## Milks every institution it can for cash, and cultivates with what is left.
func _drainer(plan: SimulationRun) -> Array:
	var orders := []
	if plan.state.get_currency("exposure") >= 30.0:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	var ranked := _by_influence(plan, true)
	for id: String in ranked:
		_try(plan, orders, id, "fundraise")
	if plan.state.get_currency("cash") > 300.0:
		for id: String in ranked:
			if _try(plan, orders, id, "cultivate"):
				break
	return orders

## A cash strategy: banks a war chest by calling in favours, builds the footholds the expensive crisis
## responses require (government and military), and buys the strongest response it can afford.
const WAR_CHEST := 1300.0
const GATES := ["govt_novara", "military_novara"]

func _financier(plan: SimulationRun) -> Array:
	var orders := []
	var cash := plan.state.get_currency("cash")
	if plan.state.get_currency("exposure") >= 24.0:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	if cash < WAR_CHEST:
		for id: String in _by_influence(plan, true):
			if id not in GATES and plan.state.institutions[id].influence >= 20.0 \
					and _try(plan, orders, id, "fundraise"):
				break
	var gates: Array = GATES.filter(func(id: String): return plan.state.institutions.has(id))
	gates.sort_custom(func(a: String, b: String):
		return plan.state.institutions[a].influence < plan.state.institutions[b].influence)
	for id: String in gates + _by_influence(plan, false):
		if plan.state.get_currency("cash") - 95.0 >= minf(cash, WAR_CHEST) * 0.6:
			_try(plan, orders, id, "cultivate")
	return orders

## Buys the most expensive response that still clears the requirement, for its larger reset of tension.
func _financier_response(run: SimulationRun) -> int:
	var choices := run.crisis_choices()
	var best_index := _relevance_response(run)
	var best_cost := -1.0
	for index in run.legal_responses():
		var margin := run.projected_relevance(choices[index]) - run.required_relevance()
		var cost: float = choices[index].get("cost", {}).get("cash", 0.0)
		if margin >= 2.0 and cost > best_cost:
			best_cost = cost
			best_index = index
	return best_index

## Cultivates a different institution each day in a fixed order.
func _rotator(plan: SimulationRun) -> Array:
	var orders := []
	var ids: Array = plan.scenario.institutions.keys()
	if plan.state.get_currency("exposure") >= 30.0:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	if plan.state.get_currency("cash") < 200.0:
		_try(plan, orders, _by_influence(plan, true).front(), "fundraise")
	_try(plan, orders, ids[plan.state.current_day % ids.size()], "cultivate")
	return orders

func _random_orders(run: SimulationRun) -> Array:
	var plan := run.fork()
	var orders := []
	while random.randf() < 0.75:
		var legal := plan.legal_orders()
		if legal.is_empty():
			break
		var order := legal[random.randi_range(0, legal.size() - 1)]
		plan.queue_order(order.institution, order.operation)
		orders.append(order)
	if not CovertLayer.enabled(plan):
		return orders
	# Random person orders, plays and favours, with the same carelessness.
	while random.randf() < 0.5:
		var verbs := CovertLayer.legal_verbs(plan)
		if verbs.is_empty():
			break
		var order: Dictionary = verbs[random.randi_range(0, verbs.size() - 1)]
		CovertLayer.queue_verb(plan, order.person, order.verb)
		orders.append(order)
	if random.randf() < 0.15:
		var plays := CovertLayer.legal_plays(plan)
		if not plays.is_empty():
			var order: Dictionary = plays[random.randi_range(0, plays.size() - 1)]
			CovertLayer.start_play(plan, order.play, order.person, order.target)
			orders.append(order)
	for offer: Dictionary in CovertLayer.offers(plan).duplicate():
		if random.randf() < 0.3 and CovertLayer.accept_offer(plan, offer.id):
			orders.append({"accept": offer.id})
	return orders

# --- Operative: plays the person level with public dossiers and its own assets' inside view -------

const OPERATIVE := {"exposure_cap": 24.0, "cash_floor": 250.0, "min_chance": 0.3, "exfiltrate_heat": 65.0,
	"handle_hold": 35.0, "story_exposure": 18.0, "skim_cash": 450.0, "install_cash": 650.0}

## Reads institutions like the reader, then works people: protects assets, keeps its favours, uses
## secrets, recruits where the odds look best (switching method when an institution adapts), and runs
## plays. It uses only what a player sees: dossiers, found secrets and inside views from its assets.
func _operative(run: SimulationRun, plan: SimulationRun) -> Array:
	var orders := _reader_orders(plan)
	if not CovertLayer.enabled(plan):
		return orders
	var o := OPERATIVE
	var cash := func() -> float: return plan.state.get_currency("cash")
	var exposure := func() -> float: return plan.state.get_currency("exposure")
	var mine := CovertLayer.assets(plan)
	# 1. Protect assets.
	for person: Dictionary in mine:
		if person.heat >= o.exfiltrate_heat and cash.call() >= 150.0 + o.cash_floor:
			_try_verb(plan, orders, person.id, "exfiltrate")
		elif person.hold < o.handle_hold:
			_try_verb(plan, orders, person.id, "handle")
	# 2. Keep favours already accepted.
	for favour: Dictionary in CovertLayer.favours(plan):
		var ask: String = plan.scenario.covert.favours[favour.kind].ask
		if ask == "pay" and cash.call() - float(favour.amount) >= o.cash_floor:
			_try_verb(plan, orders, favour.person, "pay")
		elif ask == "cultivate":
			_try(plan, orders, favour.target, "cultivate")
		elif ask == "leak_other":
			for entry: Dictionary in CovertLayer.known_secrets(plan):
				var subject: Dictionary = plan.state.people[entry.person]
				if subject.institution != favour.institution and subject.status != CovertLayer.ASSET \
						and _try_verb(plan, orders, subject.id, "leak"):
					break
	# 3. Take favours that are affordable and achievable without much exposure.
	for offer: Dictionary in CovertLayer.offers(plan).duplicate():
		var ask: String = plan.scenario.covert.favours[offer.kind].ask
		var fits: bool = exposure.call() + CovertLayer.accept_exposure(plan, offer) <= o.exposure_cap
		var doable := false
		match ask:
			"pay":
				doable = cash.call() - float(offer.amount) >= o.cash_floor * 2.0
			"quiet":
				doable = exposure.call() < 8.0
			"cultivate":
				doable = cash.call() >= 300.0
			"leak_other":
				doable = CovertLayer.known_secrets(plan).any(func(e: Dictionary):
					return plan.state.people[e.person].institution != offer.institution)
			"promote":
				doable = cash.call() >= o.install_cash
		if fits and doable and CovertLayer.accept_offer(plan, offer.id):
			orders.append({"accept": offer.id})
	# 4. Use secrets: coerce the fearful, sell when short of cash.
	for entry: Dictionary in CovertLayer.known_secrets(plan):
		var subject: Dictionary = plan.state.people[entry.person]
		if subject.status != CovertLayer.NEUTRAL:
			continue
		if CovertLayer.estimated_chance(run, subject.id, "coerce") >= 0.55 and int(subject.rank) >= 2:
			_try_verb(plan, orders, subject.id, "coerce")
		elif cash.call() < o.cash_floor:
			_try_verb(plan, orders, subject.id, "sell")
	# 5. Recruit where the estimated odds per unit of cost are best.
	if exposure.call() < o.exposure_cap:
		var best := {}
		var best_value := 0.0
		for person: Dictionary in plan.state.people.values():
			if person.status != CovertLayer.NEUTRAL:
				continue
			for verb: String in ["bribe", "persuade", "flatter"]:
				if not CovertLayer.verb_problem(plan, person.id, verb).is_empty():
					continue
				var odds := CovertLayer.estimated_chance(run, person.id, verb)
				# Institutions harden against methods used on them: favour methods not yet used there.
				var used := 0
				for asset: Dictionary in CovertLayer.assets(plan, person.institution):
					if asset.leverage == plan.scenario.covert.verbs[verb].method:
						used += 1
				odds *= pow(0.75, used)
				var cost: float = CovertLayer.verb_cost(plan, person.id, verb).get("cash", 0.0) + 40.0
				var value: float = odds * int(person.rank) / cost
				if odds >= o.min_chance and value > best_value and cash.call() - cost >= o.cash_floor:
					best_value = value
					best = {"person": person.id, "verb": verb}
		if not best.is_empty():
			_try_verb(plan, orders, best.person, best.verb)
	# 6. Dig on senior people with nothing known yet.
	if cash.call() >= o.cash_floor + 150.0:
		for person: Dictionary in plan.state.people.values():
			if person.status == CovertLayer.NEUTRAL and int(person.rank) >= 2 \
					and CovertLayer.usable_secret(plan, person).is_empty() and _try_verb(plan, orders, person.id, "dig"):
				break
	# 7. Plays.
	for person: Dictionary in CovertLayer.assets(plan):
		var where := CovertLayer.kind(plan, person.institution)
		if where == "media" and exposure.call() >= o.story_exposure:
			_try_play(plan, orders, "plant_story", person.id, _calmest(plan))
		elif where == "government" and int(person.rank) >= 2 and cash.call() < o.skim_cash:
			_try_play(plan, orders, "skim_contracts", person.id, person.institution)
		elif int(person.rank) <= 2 and person.hold >= 50.0 and cash.call() >= o.install_cash:
			_try_play(plan, orders, "install_loyalist", person.id, person.institution)
	return orders

# --- Walkthrough: the route in content/scenarios/NOVARA_WALKTHROUGH.md --------------------------------

const WALK := {"exposure_cap": 26.0, "finale_exposure": 24.0, "war_chest": 900.0, "plant_exposure": 12.0}

## Follows the written walkthrough for a scenario with a plot: story targets first, chapter by
## chapter, then the operative's general play for the remaining slots. Uses only what a player sees.
func _walkthrough(run: SimulationRun, plan: SimulationRun) -> Array:
	var orders := []
	if not Plot.enabled(plan) or not CovertLayer.enabled(plan):
		return _operative(run, plan)
	if plan.scenario.id == "tutorial":
		return _tutorial(run, plan)
	if plan.scenario.id == "novara_files":
		return _files(run, plan)
	var w := WALK
	var stage: String = Plot.chapter(plan).get("id", "finale")
	var exposure := plan.state.get_currency("exposure")
	var cash := plan.state.get_currency("cash")
	var quiet: bool = exposure >= w.exposure_cap or (stage in ["long_session", "finale"] and exposure >= w.finale_exposure)
	if quiet:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	var person := func(cid: String) -> Dictionary: return Plot.character(plan, cid)
	var neutral := func(cid: String) -> bool:
		var p: Dictionary = person.call(cid)
		return not p.is_empty() and p.status == CovertLayer.NEUTRAL
	var asset := func(cid: String) -> bool:
		var p: Dictionary = person.call(cid)
		return not p.is_empty() and p.status == CovertLayer.ASSET
	# Keep what you have: handle assets whose hold is slipping, pull out burnt ones.
	for mine: Dictionary in CovertLayer.assets(plan):
		if mine.heat >= 65.0 and str(mine.running).is_empty() and mine.get("character", "") not in ["moraru", "varga", "rusu"]:
			_try_verb(plan, orders, mine.id, "exfiltrate")
		elif mine.hold < 35.0:
			_try_verb(plan, orders, mine.id, "handle")
	# Chapter 1: the two cheap doors.
	if not quiet:
		for cid: String in ["lazar", "babic"]:
			if neutral.call(cid):
				_try_verb(plan, orders, person.call(cid).id, "persuade")
	# Chapter 1: the secret everyone whispers about.
	if stage == "eyes_and_ears" and neutral.call("moraru") and CovertLayer.usable_secret(plan, person.call("moraru")).is_empty():
		_try_verb(plan, orders, person.call("moraru").id, "dig")
	# Chapter 2: plant a story from State Media.
	if stage == "the_paper":
		for mine: Dictionary in CovertLayer.assets(plan, "media_novara"):
			if exposure >= w.plant_exposure or plan.state.institutions.media_novara.influence < 55.0:
				_try_play(plan, orders, "plant_story", mine.id, _calmest(plan))
	# From chapter 2: Moraru (flatter) and Rusu (bribe or flatter) for later.
	if stage != "eyes_and_ears" and not quiet:
		if neutral.call("moraru"):
			_try_verb(plan, orders, person.call("moraru").id, "flatter")
		if neutral.call("rusu"):
			var rusu: Dictionary = person.call("rusu")
			var verb := "bribe" if CovertLayer.estimated_chance(run, rusu.id, "bribe") >= CovertLayer.estimated_chance(run, rusu.id, "flatter") \
				and cash >= 450.0 else "flatter"
			_try_verb(plan, orders, rusu.id, verb)
	# Chapter 3: wiretap the general staff from the Bureau; skim contracts for the war chest.
	if stage == "ledger" or stage == "long_session":
		var dobre: Dictionary = person.call("dobre")
		var ledger_known := false
		for secret: Dictionary in dobre.get("secrets", []):
			ledger_known = ledger_known or secret.known
		if stage == "ledger" and not ledger_known:
			for mine: Dictionary in CovertLayer.assets(plan, "intel_novara"):
				if _try_play(plan, orders, "wiretap", mine.id, "military_novara"):
					break
		for mine: Dictionary in CovertLayer.assets(plan, "govt_novara"):
			if int(mine.rank) >= 2 and cash < w.war_chest and mine.get("character", "") != "moraru":
				_try_play(plan, orders, "skim_contracts", mine.id, "govt_novara")
		if not asset.call("rusu") and not CovertLayer.has_asset(plan, "military_novara", 2):
			for other: Dictionary in CovertLayer.people_at(plan, "military_novara"):
				if other.status == CovertLayer.NEUTRAL and int(other.rank) >= 2 and not CovertLayer.usable_secret(plan, other).is_empty():
					_try_verb(plan, orders, other.id, "coerce")
	# Chapters 3 and 4: raise Moraru to Varga's chair.
	if stage in ["ledger", "long_session"] and asset.call("moraru") and int(person.call("moraru").rank) == 2 and cash >= 300.0:
		_try_play(plan, orders, "install_loyalist", person.call("moraru").id, "govt_novara")
	# Fallback for chapter 4: dig on Varga with an asset in government, then coerce him.
	if stage == "long_session" and not CovertLayer.has_asset(plan, "govt_novara", 3) and neutral.call("varga"):
		var varga: Dictionary = person.call("varga")
		if not CovertLayer.usable_secret(plan, varga).is_empty():
			_try_verb(plan, orders, varga.id, "coerce")
		elif not asset.call("moraru") or str(person.call("moraru").running).is_empty():
			_try_verb(plan, orders, varga.id, "dig")
	# Chapter 4: build relevance in the Government while staying quiet.
	if stage in ["long_session", "finale"] and not quiet and plan.relevance("govt_novara") < plan.required_relevance() + 4.0:
		_try(plan, orders, "govt_novara", "cultivate")
	# The rest of the day: the operative's general play, but never at the expense of exposure late on.
	if stage in ["long_session", "finale"] and exposure >= w.finale_exposure - 4.0:
		return orders
	orders.append_array(_operative(run, plan))
	return orders

## Does exactly what the tutorial's chapter hints say, the way a new player would.
func _tutorial(run: SimulationRun, plan: SimulationRun) -> Array:
	var orders := []
	var stage: String = Plot.chapter(plan).get("id", "finale")
	var vida := Plot.character(plan, "vida")
	var brankovic := Plot.character(plan, "brankovic")
	if stage == "first_contact" and vida.status == CovertLayer.NEUTRAL:
		_try_verb(plan, orders, vida.id, "persuade")
	if stage == "read_the_room":
		if CovertLayer.usable_secret(plan, brankovic).is_empty():
			_try_verb(plan, orders, brankovic.id, "dig")
		if plan.state.institutions.govt_novara.influence < 40.0:
			_try(plan, orders, "govt_novara", "cultivate")
	if stage == "leverage" and brankovic.status == CovertLayer.NEUTRAL:
		# Coerce with a secret; after a refusal the secret is spent, so dig for the next one.
		_try_verb(plan, orders, brankovic.id, "dig" if CovertLayer.usable_secret(plan, brankovic).is_empty() else "coerce")
	if stage in ["leverage", "finale"] and plan.relevance("govt_novara") < plan.required_relevance() + 4.0:
		_try(plan, orders, "govt_novara", "cultivate")
	for mine: Dictionary in CovertLayer.assets(plan):
		if mine.hold < 35.0:
			_try_verb(plan, orders, mine.id, "handle")
	return orders

## Follows The Novara Files' chapter hints, the way an attentive player would.
func _files(run: SimulationRun, plan: SimulationRun) -> Array:
	var orders := []
	var stage: String = Plot.chapter(plan).get("id", "finale")
	var exposure := plan.state.get_currency("exposure")
	var cash := plan.state.get_currency("cash")
	var quiet: bool = exposure >= WALK.exposure_cap or (stage in ["paper_walls", "finale"] and exposure >= WALK.finale_exposure)
	if quiet:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	var person := func(cid: String) -> Dictionary: return Plot.character(plan, cid)
	var neutral := func(cid: String) -> bool:
		var p: Dictionary = person.call(cid)
		return not p.is_empty() and p.status == CovertLayer.NEUTRAL
	for mine: Dictionary in CovertLayer.assets(plan):
		if mine.heat >= 65.0 and str(mine.running).is_empty() and mine.get("character", "") == "":
			_try_verb(plan, orders, mine.id, "exfiltrate")
		elif mine.hold < 35.0:
			_try_verb(plan, orders, mine.id, "handle")
	if stage == "loose_pages":
		if neutral.call("cazacu"):
			_try_verb(plan, orders, person.call("cazacu").id, "bribe")
		if neutral.call("sorin") and CovertLayer.usable_secret(plan, person.call("sorin")).is_empty():
			_try_verb(plan, orders, person.call("sorin").id, "dig")
	if stage == "the_source" and not quiet:
		if neutral.call("lazar"):
			_try_verb(plan, orders, person.call("lazar").id, "persuade")
		elif person.call("lazar").is_empty() and not CovertLayer.has_asset(plan, "intel_novara", 2):
			for other: Dictionary in CovertLayer.people_at(plan, "intel_novara"):
				if other.status == CovertLayer.NEUTRAL and int(other.rank) == 2:
					_try_verb(plan, orders, other.id, "dig" if CovertLayer.usable_secret(plan, other).is_empty() else "coerce")
					break
	if stage in ["the_source", "paper_walls", "finale"] and not quiet:
		if neutral.call("kral"):
			_try_verb(plan, orders, person.call("kral").id, "bribe")
		if neutral.call("ilic"):
			_try_verb(plan, orders, person.call("ilic").id, "flatter")
		if neutral.call("cazacu"):
			_try_verb(plan, orders, person.call("cazacu").id, "bribe")
	if stage in ["paper_walls", "finale"]:
		for mine: Dictionary in CovertLayer.assets(plan, "govt_novara"):
			if int(mine.rank) >= 2 and cash < WALK.war_chest:
				_try_play(plan, orders, "skim_contracts", mine.id, "govt_novara")
		if not quiet and plan.relevance("media_novara") < plan.required_relevance() + 4.0:
			_try(plan, orders, "media_novara", "cultivate")
	if stage in ["paper_walls", "finale"] and exposure >= WALK.finale_exposure - 4.0:
		return orders
	orders.append_array(_operative(run, plan))
	return orders

## A winning finale response when one survives; otherwise the best projected relevance.
func _walkthrough_response(run: SimulationRun) -> int:
	var choices := run.crisis_choices()
	for index in run.legal_responses():
		var choice: Dictionary = choices[index]
		if choice.get("wins", false) and run.projected_relevance(choice) >= run.required_relevance():
			return index
	for index in run.legal_responses():
		var choice: Dictionary = choices[index]
		if choice.has("next") and choice.get("requires_assets", {}).size() > 0 \
				and run.projected_relevance(choice) >= run.required_relevance():
			return index
	return _relevance_response(run)

func _try_verb(plan: SimulationRun, orders: Array, pid: String, verb: String) -> bool:
	if CovertLayer.queue_verb(plan, pid, verb):
		orders.append({"person": pid, "verb": verb})
		return true
	return false

func _try_play(plan: SimulationRun, orders: Array, play: String, pid: String, target: String) -> bool:
	if CovertLayer.start_play(plan, play, pid, target):
		orders.append({"play": play, "person": pid, "target": target})
		return true
	return false

## The least stressed institution: a story there costs the network least.
func _calmest(plan: SimulationRun) -> String:
	var best := ""
	var lowest := INF
	for id: String in plan.scenario.institutions:
		var inst: Dictionary = plan.state.institutions[id]
		if inst.stress / inst.strength < lowest:
			lowest = inst.stress / inst.strength
			best = id
	return best

# --- Reader: models institutions from the public record ----------------------------------------

func _recent_audits(plan: SimulationRun) -> Dictionary:
	var counts := {}
	for entry: Dictionary in plan.state.public_log:
		if entry.action == "audit" and plan.state.current_day - int(entry.day) < weights.audit_memory:
			counts[entry.institution] = counts.get(entry.institution, 0) + 1
	return counts

## Queues the reader's orders directly on `plan` and returns them.
func _reader_orders(plan: SimulationRun) -> Array:
	var orders := []
	var w := weights
	var exposure := plan.state.get_currency("exposure")
	if exposure >= w.quiet_exposure:
		_try(plan, orders, SimulationRun.NETWORK, "lay_low")
	var audits := _recent_audits(plan)
	var posture := {}
	for id: String in plan.scenario.institutions:
		posture[id] = plan.public_brain_estimate(id) if plan.brains_active() else {"vigilance": 0.0, "lock_days": 0}
	var epicenter := plan.epicenter()
	var hot: Dictionary = plan.state.institutions[epicenter]
	if hot.stress / hot.strength >= w.relief_pressure:
		_try(plan, orders, epicenter, "intervene")

	var importance := {}
	for id: String in plan.scenario.institutions:
		var inst: Dictionary = plan.state.institutions[id]
		var hub := 0.0
		for weight: float in plan.state.dependency_graph.get(id, {}).values():
			hub += weight
		importance[id] = 1.0 + w.hub_weight * hub + w.epicenter_weight * inst.stress / inst.strength

	if plan.state.get_currency("cash") < w.cash_floor:
		var donors: Array = plan.scenario.institutions.keys().filter(func(id: String):
			return plan.state.institutions[id].influence >= 15.0 + w.fund_margin and posture[id].lock_days == 0 \
				and id != epicenter)
		donors.sort_custom(func(a: String, b: String): return importance[a] < importance[b])
		for id: String in donors:
			if _try(plan, orders, id, "fundraise"):
				break

	var block: float = plan.scenario.brain_params(epicenter).vigilance_block if plan.brains_active() else 0.0
	var scored := []
	for id: String in plan.scenario.institutions:
		var inst: Dictionary = plan.state.institutions[id]
		var need: float = maxf(0.0, w.target_influence - inst.influence) / w.target_influence
		var gain: float = 1.0 - block * posture[id].vigilance
		var risk: float = w.audit_risk * audits.get(id, 0) + (1.0 if posture[id].vigilance > w.vig_avoid else 0.0)
		scored.append({"id": id, "score": need * importance[id] * gain - risk})
	scored.sort_custom(func(a: Dictionary, b: Dictionary): return a.score > b.score)
	var placed := 0
	for entry: Dictionary in scored:
		if placed >= int(w.max_cultivate) or entry.score < w.min_score:
			break
		if plan.state.get_currency("exposure") + 4.0 * (placed + 1) > w.quiet_exposure + w.exposure_headroom:
			break
		if _try(plan, orders, entry.id, "cultivate"):
			placed += 1

	if plan.state.get_currency("bandwidth") < 30.0 and plan.state.get_currency("cash") > w.support_cash:
		_try(plan, orders, SimulationRun.NETWORK, "reserve_support")
	return orders

# --- Monte Carlo: rollouts on sampled beliefs about the hidden brains ---------------------------

func _montecarlo(model: SimulationRun) -> Array:
	var candidates := [[], _reader_orders(model.fork()), _greedy_plan(model).orders]
	var quiet := model.fork()
	var quiet_orders := []
	_try(quiet, quiet_orders, SimulationRun.NETWORK, "lay_low")
	candidates.append(quiet_orders + _reader_orders(quiet))
	var unique := []
	for orders: Array in candidates:
		if orders not in unique:
			unique.append(orders)

	var best_orders: Array = []
	var best := -INF
	for orders: Array in unique:
		var tomorrow := model.fork()
		for order: Dictionary in orders:
			tomorrow.queue_order(order.institution, order.operation)
		var total := _advance_score(tomorrow) * ROLLOUTS
		for sample in ROLLOUTS:
			var world := _sample_world(model, sample)
			for order: Dictionary in orders:
				world.queue_order(order.institution, order.operation)
			for day in ROLLOUT_DAYS:
				if world.is_finished():
					break
				if day > 0:
					_reader_orders(world)
				world.advance_day()
				if not world.state.active_crisis.is_empty():
					world.resolve_crisis(_relevance_response(world))
			total += _score(world)
		# Half tomorrow's forecast, half the average of the sampled week ahead.
		if total / (2 * ROLLOUTS) > best:
			best = total / (2 * ROLLOUTS)
			best_orders = orders
	return best_orders

## One plausible version of the hidden world: brains get sampled beliefs and a fresh seed.
func _sample_world(model: SimulationRun, sample: int) -> SimulationRun:
	var world := model.fork()
	world.state.rng_seed = hash([model.state.rng_seed, model.state.current_day, sample])
	for id: String in world.state.brains:
		var brain: Dictionary = world.state.brains[id]
		brain.suspected = random.randf() * 60.0
		brain.budget = random.randf() * world.scenario.brain_params(id).budget_max
		brain.expected_budget = brain.budget
	return world

# --- Search-based policies (unchanged behaviour) -----------------------------------------------

func _greedy_plan(run: SimulationRun) -> Dictionary:
	var current := {"plan": run, "orders": [], "score": _advance_score(run)}
	while true:
		var best := current
		for order in current.plan.legal_orders():
			var candidate := _extend(current, order)
			if candidate.score > best.score + 0.001:
				best = candidate
		if best == current:
			return current
		current = best
	return current

func _lookahead_plan(run: SimulationRun) -> Array:
	var start := {"plan": run, "orders": [], "score": _advance_score(run)}
	var frontier: Array[Dictionary] = [start]
	var finalists: Array[Dictionary] = [start]
	# Keep several daily plans alive so complementary orders can be considered together.
	for _depth in run.scenario.institutions.size():
		var next: Array[Dictionary] = []
		for candidate in frontier:
			for order in candidate.plan.legal_orders():
				var branch := _extend(candidate, order)
				next.append(branch)
		if next.is_empty():
			break
		frontier = _best_unique(next)
		finalists.append_array(frontier)

	var best_orders: Array = []
	var best_score := -INF
	for candidate in _best_unique(finalists):
		var tomorrow: SimulationRun = _advance_and_respond(candidate.plan)
		var score: float = candidate.score
		if not tomorrow.state.is_lost:
			score = score * 0.35 + _greedy_plan(tomorrow).score * 0.65
		if score > best_score:
			best_orders = candidate.orders
			best_score = score
	return best_orders

func _best_unique(plans: Array[Dictionary]) -> Array[Dictionary]:
	plans.sort_custom(func(a: Dictionary, b: Dictionary): return a.score > b.score)
	var selected: Array[Dictionary] = []
	for candidate in plans:
		if selected.any(func(other: Dictionary): return other.orders == candidate.orders):
			continue
		selected.append(candidate)
		if selected.size() == SEARCH_WIDTH:
			break
	return selected

func _extend(candidate: Dictionary, order: Dictionary) -> Dictionary:
	var branch: SimulationRun = candidate.plan.fork()
	branch.queue_order(order.institution, order.operation)
	return {"plan": branch, "orders": candidate.orders + [order], "score": _advance_score(branch)}

func _advance_score(plan: SimulationRun) -> float:
	return _score(_advance_and_respond(plan))

func _advance_and_respond(plan: SimulationRun) -> SimulationRun:
	var next := plan.fork()
	next.advance_day()
	var best := next
	var best_score := -INF
	for index in next.legal_responses():
		var branch := next.fork()
		branch.resolve_crisis(index)
		var score := _score(branch)
		if score > best_score:
			best = branch
			best_score = score
	return best

func _score(run: SimulationRun) -> float:
	if run.state.is_lost:
		return -10000.0 + run.state.current_day
	var cash := run.state.get_currency("cash")
	var bandwidth := run.state.get_currency("bandwidth")
	var relevance := run.relevance(run.epicenter())
	var influence_floor := 100.0
	var stress := 0.0
	for inst: Dictionary in run.state.institutions.values():
		influence_floor = minf(influence_floor, inst.influence)
		stress += inst.stress / inst.strength
	stress /= run.state.institutions.size()
	return run.state.crises_survived * 80.0 + relevance + influence_floor * 0.18 \
		+ sqrt(cash) * 0.30 + bandwidth * 0.032 - stress * 10.0 \
		- run.state.global_tension / run.tuning.tension_limit * 7.0
