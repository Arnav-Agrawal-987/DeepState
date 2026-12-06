extends RefCounted
## Loads and checks the data required by a playable scenario.
class_name ScenarioDefinition

const DIRECTORY := "res://content/scenarios/"
const DEFAULT_ID := "novara"
const STATS := ["capacity", "strength", "stress", "influence"]
const CURRENCIES := ["cash", "bandwidth", "exposure"]
const TUNING_KEYS := [
	"tension_limit", "crisis_reset_tension", "daily_cash", "daily_bandwidth", "daily_exposure_decay",
	"stress_retention", "stress_baseline", "capacity_relief", "stress_spillover", "stress_ceiling_ratio",
	"scrutiny_threshold", "scrutiny_influence_loss", "daily_tension", "pressure_tension",
	"crisis_tension_step", "crisis_tension_cap", "network_weight", "local_weight", "exposure_penalty",
	"starting_relevance_required", "relevance_step", "relevance_cap", "turnover_base",
	"turnover_step", "turnover_cap", "stable_pressure", "dependency_adjustment", "tension_max",
]

var id: String
var title: String
var opening_article: Dictionary = {}
var intro: String
var institutions: Dictionary = {}
var dependencies: Dictionary
var currencies: Dictionary
var incidents: Array
var incident_interval: int
var crises: Dictionary = {}
var outcomes: Dictionary
var fallback_crisis: String
var fallback_response: Dictionary
var operations: Dictionary
var tuning: Dictionary
var fact_labels: Dictionary
var reactions: Array
var hearing: Dictionary
var public_signals: Dictionary
var institution_policies: Dictionary
## Local institution brains: rules.json defaults merged with the scenario's own block.
var adaptive: Dictionary
## The person-level layer (people, leverage, secrets, plays, calendar, favours): covert.json merged
## with the scenario's own "covert" block. See COVERT_LAYER.md.
var covert: Dictionary
## The story: characters, chapters with objectives, and a finale. Empty for endless scenarios. See plot.gd.
var plot: Dictionary = {}

static func available() -> Array[ScenarioDefinition]:
	var scenarios: Array[ScenarioDefinition] = []
	for filename in DirAccess.get_files_at(DIRECTORY):
		if filename.ends_with(".json"):
			var scenario := load_id(filename.get_basename())
			if scenario:
				scenarios.append(scenario)
	return scenarios

static func load_id(scenario_id: String) -> ScenarioDefinition:
	if not scenario_id.is_valid_identifier():
		push_error("Invalid scenario ID: " + scenario_id)
		return null
	var path := DIRECTORY + scenario_id + ".json"
	var data := _read_json(path)
	var rules := _read_json("res://content/rules.json")
	if data.is_empty() or rules.is_empty():
		return null
	if data.get("id") != scenario_id:
		push_error(path + ": id must match the filename")
		return null
	var result := ScenarioDefinition.new()
	var problem := result._configure(data, rules)
	if not problem.is_empty():
		push_error(path + ": " + problem)
		return null
	return result

static func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("Cannot read " + path)
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text().trim_prefix("\ufeff")) != OK:
		push_error("%s:%d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if not json.data is Dictionary:
		push_error(path + ": expected a JSON object")
		return {}
	return json.data

func _configure(data: Dictionary, rules: Dictionary) -> String:
	opening_article = data.get("opening_article", {})
	for key in ["currencies", "dependencies", "outcomes", "tuning", "operations", "facts", "hearing",
		"fallback_response", "public_signals", "institution_policies", "adaptive", "covert", "plot"]:
		if not data.get(key, {}) is Dictionary:
			return key + " must be an object"
	for key in ["institutions", "incidents", "crises", "reactions"]:
		if not data.get(key, []) is Array:
			return key + " must be an array"
	if not _has_text(data, "title") or not _has_text(data, "intro"):
		return "title and intro must be non-empty strings"
	id = data.id
	title = data.title
	intro = data.intro
	dependencies = data.get("dependencies", {})
	currencies = data.get("currencies", {})
	incidents = data.get("incidents", [])
	var interval: Variant = data.get("incident_interval", 3)
	if not _number(interval) or interval < 1 or floorf(interval) != interval:
		return "incident_interval must be a positive whole number"
	incident_interval = int(interval)
	outcomes = data.get("outcomes", {})
	fact_labels = data.get("facts", {})
	reactions = data.get("reactions", [])
	hearing = data.get("hearing", {})
	public_signals = data.get("public_signals", {})
	institution_policies = data.get("institution_policies", {})
	for fact in fact_labels:
		if not _has_text(fact_labels, fact):
			return "Each fact needs a non-empty label"
	var fallback: Variant = data.get("fallback_crisis")
	if not fallback is String:
		return "fallback_crisis must be a crisis ID"
	fallback_crisis = fallback
	for key in ["operations", "tuning", "fallback_response"]:
		if not rules.get(key) is Dictionary or rules[key].is_empty():
			return "rules.json needs a non-empty " + key + " object"
	if not data.get("include_shared_operations", true) is bool:
		return "include_shared_operations must be a boolean"
	operations = rules.operations.duplicate() if data.get("include_shared_operations", true) else {}
	operations.merge(data.get("operations", {}), true)
	fallback_response = data.get("fallback_response", rules.fallback_response)
	tuning = rules.tuning.duplicate()
	for key in data.get("tuning", {}):
		if not tuning.has(key):
			return "Unknown tuning parameter " + key
		tuning[key] = data.tuning[key]
	for key in TUNING_KEYS:
		if not _number(tuning.get(key)) or tuning[key] < 0:
			return "Expected a nonnegative number for tuning." + key
	if tuning.get("tension_limit", 0) <= 0 or tuning.get("stress_ceiling_ratio", 0) <= 0:
		return "tension_limit and stress_ceiling_ratio must be positive"

	for entry in data.get("institutions", []):
		if not entry is Dictionary or not _has_text(entry, "id") or not _has_text(entry, "title"):
			return "Each institution needs an id and title"
		if institutions.has(entry.id):
			return "Duplicate institution " + entry.id
		for stat in STATS:
			var value: Variant = entry.get(stat)
			var upper := 150.0 if stat == "strength" else INF if stat == "stress" else 100.0
			if not _number(value) or value > upper or value < (25 if stat == "strength" else 0):
				return "Invalid %s.%s" % [entry.id, stat]
		var type: Variant = entry.get("type", 2)
		if not _number(type) or type < 0 or type > 3 or floorf(type) != type:
			return "type must be a whole number from 0 to 3 for " + entry.id
		institutions[entry.id] = entry
	if institutions.is_empty():
		return "Define at least one institution"
	for currency in CURRENCIES:
		var values: Variant = currencies.get(currency)
		if not values is Dictionary or not _number(values.get("initial")) or not _number(values.get("max")):
			return "Define initial and max for " + currency
		if values.initial < 0 or values.max <= 0 or values.initial > values.max:
			return "Invalid range for " + currency
	for source in dependencies:
		if not institutions.has(source) or not dependencies[source] is Dictionary:
			return "Invalid dependency source " + source
		for target in dependencies[source]:
			var weight: Variant = dependencies[source][target]
			if not institutions.has(target) or not _number(weight) or weight < 0 or weight > 1:
				return "Invalid dependency %s → %s" % [source, target]
	for incident in incidents:
		if not incident is Dictionary or not institutions.has(incident.get("target")):
			return "Each incident must target an existing institution"
		if not _has_text(incident, "headline") or not _valid_effects(incident.get("effects", {})):
			return "Invalid incident at " + incident.target

	for operation_id in operations:
		var operation: Variant = operations[operation_id]
		if not _valid_choice(operation) or not _stat_map(operation.get("minimum_target_stats", {}), STATS, true):
			return "Invalid operation " + operation_id
		if not operation.get("once_per_day", false) is bool:
			return "once_per_day must be a boolean in " + operation_id
		var scope: Variant = operation.get("scope", "institution")
		if scope not in ["institution", "network"]:
			return "Unknown operation scope in " + operation_id
		if scope == "network" and (operation.has("target") or not operation.get("minimum_target_stats", {}).is_empty() \
			or operation.get("effects", {}).has("target")):
			return "Network operations need named institutions for local effects in " + operation_id
		if operation.has("target") and not institutions.has(operation.target):
			return "Unknown operation target in " + operation_id
		if operation.has("last_day") and not _whole_number(operation.last_day, 1):
			return "last_day must be a positive whole number in " + operation_id
	if not _valid_choice(fallback_response) or not fallback_response.get("cost", {}).is_empty() \
		or not fallback_response.get("minimum_stats", {}).is_empty() or not fallback_response.get("requires_facts", {}).is_empty():
		return "The fallback response must be valid, free and unconditional"
	var reaction_ids := {}
	for reaction in reactions:
		if not reaction is Dictionary or not _has_text(reaction, "id") or not _has_text(reaction, "headline"):
			return "Each reaction needs an id and headline"
		if reaction_ids.has(reaction.id) or not _valid_conditions(reaction) or not _valid_effects(reaction.get("effects", {})):
			return "Invalid or duplicate reaction " + reaction.id
		if not _whole_number(reaction.get("from_day", 2), 2):
			return "from_day must be a whole number of at least 2 in " + reaction.id
		var delays: Variant = reaction.get("days_since_facts", {})
		if not delays is Dictionary:
			return "days_since_facts must be an object in " + reaction.id
		for fact in delays:
			if not fact_labels.has(fact) or not _whole_number(delays[fact], 1):
				return "Invalid fact delay in " + reaction.id
		if reaction.has("target") and not institutions.has(reaction.target):
			return "Unknown reaction target in " + reaction.id
		if reaction.get("effects", {}).has("target") and not reaction.has("target"):
			return "Target effects need a reaction target in " + reaction.id
		reaction_ids[reaction.id] = true
	for outcome_id in outcomes:
		var outcome: Variant = outcomes[outcome_id]
		if not outcome is Dictionary or not _has_text(outcome, "title") or not _has_text(outcome, "description"):
			return "Invalid outcome " + outcome_id
		if not _valid_effects(outcome.get("effects", {})):
			return "Invalid outcome effects in " + outcome_id
	for node in data.get("crises", []):
		if not node is Dictionary or not _has_text(node, "id") or not _has_text(node, "title") or not _has_text(node, "description"):
			return "Each crisis needs an id, title and description"
		if crises.has(node.id) or not _number(node.get("minimum_tension", 0)) or not _valid_minimums(node.get("minimum_stats", {})):
			return "Invalid or duplicate crisis " + node.id
		if not node.get("choices", []) is Array:
			return "choices must be an array in " + node.id
		if not node.get("follow_up", false) is bool:
			return "follow_up must be a boolean in " + node.id
		var free_choice := false
		for choice in node.get("choices", []):
			if not _valid_choice(choice) or not _valid_minimums(choice.get("minimum_stats", {})):
				return "Invalid response in " + node.id
			if choice.has("outcome") and not outcomes.has(choice.outcome):
				return "Unknown response outcome in " + node.id
			if choice.has("next") and not choice.next is String:
				return "next must be a crisis ID in " + node.id
			if _is_free(choice):
				free_choice = true
		# A stage that leads on to another needs a free way through: the fallback appears only at the end.
		if is_intermediate(node) and not free_choice:
			return "A crisis stage with follow-ups needs a free, unconditional choice in " + node.id
		crises[node.id] = node
	for node: Dictionary in crises.values():
		for choice: Dictionary in node.get("choices", []):
			if choice.has("next") and (not crises.has(choice.next) or not crises[choice.next].get("follow_up", false)):
				return "next must name a follow_up crisis in " + node.id
	if not crises.has(fallback_crisis):
		return "fallback_crisis refers to an unknown crisis"
	if fallback_response.has("outcome") and not outcomes.has(fallback_response.outcome):
		return "fallback_response refers to an unknown outcome"
	if not hearing.is_empty():
		if not _whole_number(hearing.get("day"), 2) or not crises.has(hearing.get("crisis")) \
			or not institutions.has(hearing.get("institution")) or not _has_text(hearing, "briefing"):
			return "A hearing needs a day, crisis, institution and briefing"
	var policy_problem := _validate_policies()
	if not policy_problem.is_empty():
		return policy_problem
	var covert_problem := _configure_covert(data.get("covert", {}))
	if not covert_problem.is_empty():
		return covert_problem
	plot = data.get("plot", {})
	var plot_problem := _validate_plot()
	if not plot_problem.is_empty():
		return plot_problem
	return _configure_adaptive(rules.get("adaptive", {}), data.get("adaptive", {}))

const OBJECTIVES := ["assets", "asset_in", "character_asset", "secrets", "secret_on", "play", "influence",
	"relevance", "exposure_below", "cash", "crises", "favours", "any"]

func _validate_plot() -> String:
	if plot.is_empty():
		return ""
	if not _has_text(plot, "title") or not plot.get("chapters") is Array or plot.chapters.is_empty():
		return "A plot needs a title and chapters"
	if not plot.get("deadline", 0) is float and not plot.get("deadline", 0) is int:
		return "plot.deadline must be a day"
	var characters: Variant = plot.get("characters", {})
	if not characters is Dictionary:
		return "plot.characters must be an object"
	for cid: String in characters:
		var data: Variant = characters[cid]
		if not data is Dictionary or not institutions.has(data.get("institution", "")) or not _has_text(data, "name") \
				or not _whole_number(data.get("rank"), 1) or int(data.rank) > 3:
			return "Invalid plot character " + cid
		for secret in data.get("secrets", []):
			if not secret is Dictionary or not covert.secret_kinds.has(secret.get("kind", "")):
				return "Unknown secret kind for plot character " + cid
	var ids := {}
	for current in plot.chapters:
		if not current is Dictionary or not _has_text(current, "id") or not _has_text(current, "title") \
				or not _has_text(current, "briefing") or ids.has(current.id):
			return "Each plot chapter needs a unique id, title and briefing"
		ids[current.id] = true
		if not current.get("objectives") is Array or current.objectives.is_empty():
			return "Plot chapter %s needs objectives" % current.id
		for objective in current.objectives:
			var problem := _objective_problem(objective, characters)
			if not problem.is_empty():
				return "Plot chapter %s: %s" % [current.id, problem]
		if not _valid_effects(current.get("reward", {})) or not _valid_effects(current.get("late", {})):
			return "Invalid reward or late effects in plot chapter " + current.id
		if current.has("focus") and not institutions.has(current.focus):
			return "Unknown focus institution in plot chapter " + current.id
	var finale: Variant = plot.get("finale", {})
	if not finale is Dictionary or not crises.has(finale.get("crisis", "")) or not institutions.has(finale.get("institution", "")) \
			or not _whole_number(finale.get("day"), 2):
		return "plot.finale needs a crisis, an institution and a day"
	var event_ids := {}
	for event in plot.get("events", []):
		if not event is Dictionary or not _has_text(event, "id") or not _has_text(event, "title") or event_ids.has(event.id):
			return "Each plot event needs a unique id and a title"
		event_ids[event.id] = true
		var when: Variant = event.get("when", {})
		if not when is Dictionary:
			return "Plot event %s: when must be an object" % event.id
		for key: String in when:
			if key not in Plot.WHEN_KEYS:
				return "Plot event %s: unknown condition %s" % [event.id, key]
		for cid: String in when.get("status", {}).keys() + when.get("rank_min", {}).keys():
			if not characters.has(cid):
				return "Plot event %s: unknown character %s" % [event.id, cid]
		if not _valid_effects(event.get("effects", {})) or not _valid_people(event.get("people", {}), characters):
			return "Plot event %s: invalid effects or people" % event.id
		if event.has("focus") and not institutions.has(event.focus):
			return "Plot event %s: unknown focus" % event.id
		if event.has("dilemma"):
			var node: Dictionary = crises.get(event.dilemma, {})
			if node.is_empty() or not node.get("dilemma", false) or not node.get("follow_up", false) or not event.has("focus"):
				return "Plot event %s: a dilemma must name a crisis marked dilemma and follow_up, and the event needs a focus" % event.id
	for event in plot.get("events", []):
		for other: String in event.get("when", {}).get("after", {}):
			if not event_ids.has(other):
				return "Plot event %s waits for unknown event %s" % [event.id, other]
	for node: Dictionary in crises.values():
		if node.get("dilemma", false):
			var free := false
			for choice: Dictionary in node.get("choices", []):
				free = free or _is_free(choice)
				if not _valid_people(choice.get("people", {}), characters):
					return "Invalid people changes in dilemma " + node.id
			if not free:
				return "A dilemma needs a free, unconditional choice: " + node.id
	for node: Dictionary in crises.values():
		for choice: Dictionary in node.get("choices", []):
			for chapter_id in choice.get("requires_chapters", []):
				if not ids.has(chapter_id):
					return "Unknown chapter %s required in %s" % [chapter_id, node.id]
	# The finale is opened only by the plot, so it must not be drawn as an ordinary crisis.
	if not crises[finale.crisis].get("follow_up", false):
		return "The plot finale crisis must be marked follow_up"
	return ""

func _valid_people(people: Variant, characters: Dictionary) -> bool:
	if not people is Dictionary:
		return false
	for selector: String in people:
		if not characters.has(selector) and selector not in Plot.SELECTORS:
			return false
		if not people[selector] is Dictionary:
			return false
	return true

func _objective_problem(objective: Variant, characters: Dictionary) -> String:
	if not objective is Dictionary or not objective.get("type", "") in OBJECTIVES:
		return "unknown objective type"
	if objective.type != "any" and not _has_text(objective, "label"):
		return "objective needs a label"
	if objective.has("institution") and not institutions.has(objective.institution):
		return "unknown institution " + str(objective.institution)
	if objective.has("character") and not characters.has(objective.character):
		return "unknown character " + str(objective.character)
	if objective.type == "play" and not covert.plays.has(objective.get("play", "")):
		return "unknown play " + str(objective.get("play", ""))
	if objective.type == "any":
		if not _has_text(objective, "label") or not objective.get("of") is Array or objective.of.is_empty():
			return "an 'any' objective needs a label and options"
		for option in objective.of:
			var problem := _objective_problem(option, characters)
			if not problem.is_empty():
				return problem
	return ""

## Whether a crisis node leads on to another stage instead of resolving.
static func is_intermediate(node: Dictionary) -> bool:
	for choice: Dictionary in node.get("choices", []):
		if choice.has("next"):
			return true
	return false

func _is_free(choice: Dictionary) -> bool:
	for amount: Variant in choice.get("cost", {}).values():
		if amount > 0:
			return false
	return choice.get("minimum_stats", {}).is_empty() and choice.get("requires_facts", {}).is_empty() \
		and choice.get("requires_assets", {}).is_empty() and choice.get("requires_chapters", []).is_empty()

func _configure_covert(overrides: Dictionary) -> String:
	var defaults := _read_json("res://content/covert.json")
	if defaults.is_empty():
		return "content/covert.json is missing or invalid"
	covert = defaults.duplicate(true)
	for key: String in overrides:
		if not covert.has(key):
			return "Unknown covert setting " + key
		if covert[key] is Dictionary and overrides[key] is Dictionary:
			covert[key].merge(overrides[key], true)
		else:
			covert[key] = overrides[key]
	if not covert.enabled is bool:
		return "covert.enabled must be a boolean"
	var params: Dictionary = covert.params
	for key: String in params:
		if (params[key] is float or params[key] is int) and (not _number(params[key]) or params[key] < 0):
			return "covert.params.%s must be a nonnegative number" % key
	if params.chance_min > params.chance_max or params.chance_max > 1.0 or params.play_risk_max > 1.0:
		return "covert chances must be within [0, 1]"
	if params.ranks.size() != int(params.roster_size):
		return "covert.params.ranks must list one rank per roster place"
	for rank: Variant in params.ranks:
		if not _whole_number(rank, 1) or rank > 3 or not params.loyalty.has(str(int(rank))):
			return "covert ranks must be 1 to 3, each with a loyalty range"
	if covert.names.given.is_empty() or covert.names.family.is_empty() or covert.secret_kinds.is_empty():
		return "covert needs name pools and secret kinds"
	if not covert.common_secrets is Array or covert.common_secrets.is_empty():
		return "covert.common_secrets needs at least one secret kind"
	for kind in covert.common_secrets:
		if not covert.secret_kinds.has(kind) or covert.common_secrets.count(kind) != 1:
			return "Unknown or duplicate common secret: " + str(kind)
	for verb: String in covert.verbs:
		if not _has_text(covert.verbs[verb], "title") or not _stat_map(covert.verbs[verb].get("cost", {}), ["cash", "bandwidth"], true):
			return "Invalid covert verb " + verb
	for play_id: String in covert.plays:
		var play: Variant = covert.plays[play_id]
		if not play is Dictionary or not _has_text(play, "title") or not play.get("stages") is Array or play.stages.is_empty():
			return "Invalid play " + play_id
		for stage: Variant in play.stages:
			if not stage is Dictionary or not _whole_number(stage.get("days"), 1) or not _number(stage.get("cash")) \
				or not _number(stage.get("risk")) or stage.cash < 0 or stage.risk < 0 or stage.risk > 1:
				return "Invalid stage in play " + play_id
		if not _valid_effects(plain_effects(play.get("success", {}))):
			return "Invalid success effects in play " + play_id
	for event: Variant in covert.calendar:
		if not event is Dictionary or not _has_text(event, "id") or not _whole_number(event.get("start"), 1) \
			or not _whole_number(event.get("end"), 1) or event.end < event.start or event.end > params.calendar_cycle:
			return "Invalid calendar event"
	for favour_id: String in covert.favours:
		var favour: Variant = covert.favours[favour_id]
		if not favour is Dictionary or not _whole_number(favour.get("deadline"), 1) \
			or favour.get("ask") not in ["pay", "leak_other", "promote", "quiet", "cultivate"]:
			return "Invalid favour " + favour_id
		if not _valid_effects(plain_effects(favour.get("reward", {}))):
			return "Invalid reward in favour " + favour_id
	return ""

## Effects without the covert-only keys, for validation and for apply_effects.
static func plain_effects(effects: Dictionary) -> Dictionary:
	var result := effects.duplicate(true)
	for key in ["promote", "reveal_secrets", "recruit", "hold", "heat"]:
		result.erase(key)
	return result

func _configure_adaptive(defaults: Variant, overrides: Dictionary) -> String:
	if not defaults is Dictionary or not defaults.get("params") is Dictionary:
		return "rules.json needs an adaptive object with params"
	adaptive = defaults.duplicate(true)
	for key: String in overrides:
		if not adaptive.has(key):
			return "Unknown adaptive setting " + key
		if key == "params":
			var problem := merge_params(adaptive.params, overrides.params)
			if not problem.is_empty():
				return problem
		else:
			adaptive[key] = overrides[key]
	if adaptive.mode not in ["on", "static", "off"]:
		return "adaptive.mode must be on, static or off"
	for id: String in adaptive.personalities:
		if not institutions.has(id) or not adaptive.personalities[id] is Dictionary:
			return "Unknown adaptive personality " + id
		var probe: Dictionary = adaptive.params.duplicate(true)
		var problem := merge_params(probe, adaptive.personalities[id])
		if not problem.is_empty():
			return problem
	return ""

## Merges numeric parameter overrides, one level of nesting deep. Returns a problem or "".
static func merge_params(target: Dictionary, overrides: Dictionary) -> String:
	for key: String in overrides:
		if not target.has(key):
			return "Unknown adaptive parameter " + key
		if target[key] is Dictionary:
			if not overrides[key] is Dictionary:
				return "Expected an object for adaptive parameter " + key
			for inner: String in overrides[key]:
				if not target[key].has(inner) or not (overrides[key][inner] is int or overrides[key][inner] is float):
					return "Invalid adaptive parameter %s.%s" % [key, inner]
				target[key][inner] = float(overrides[key][inner])
		elif overrides[key] is int or overrides[key] is float:
			target[key] = float(overrides[key])
		else:
			return "Invalid adaptive parameter " + key
	return ""

var _param_cache := {}

## Parameters a given institution's brain runs with. Shared and read-only: do not modify the result.
## A personality's utility_scale multiplies the shared utility weights, so tuning the shared weights
## keeps each institution's character.
func brain_params(id: String) -> Dictionary:
	if not _param_cache.has(id):
		var params: Dictionary = adaptive.params.duplicate(true)
		merge_params(params, adaptive.personalities.get(id, {}))
		for key: String in params.utility:
			params.utility[key] *= params.utility_scale.get(key, 1.0)
		_param_cache[id] = params
	return _param_cache[id]

## Applies parameter overrides for experiments (benchmarks and tuning). Returns a problem or "".
func override_adaptive(mode: String, params: Dictionary) -> String:
	if not mode.is_empty():
		if mode not in ["on", "static", "off"]:
			return "Unknown adaptive mode " + mode
		adaptive.mode = mode
	var problem := merge_params(adaptive.params, params)
	_param_cache.clear()
	return problem

func brains_active() -> bool:
	return adaptive.get("enabled", false) and adaptive.get("mode", "off") != "off"

func _validate_policies() -> String:
	for signal_id: String in public_signals:
		var entry: Variant = public_signals[signal_id]
		if not entry is Dictionary or not fact_labels.has(entry.get("public_fact")):
			return "Public signal needs a known public_fact in " + signal_id
		if not _number(entry.get("confidence")) or entry.confidence < 0 or entry.confidence > 1:
			return "Public signal confidence must be between 0 and 1 in " + signal_id
		if entry.has("legacy_handled_fact") and not fact_labels.has(entry.legacy_handled_fact):
			return "Unknown legacy handled fact in " + signal_id
	for id: String in institution_policies:
		var policy: Variant = institution_policies[id]
		if not institutions.has(id) or not policy is Dictionary:
			return "Invalid institution policy for " + id
		if not _number(policy.get("budget")) or policy.budget <= 0:
			return "Institution policy needs a positive budget for " + id
		if not policy.get("responses") is Dictionary or policy.responses.is_empty():
			return "Institution policy needs responses for " + id
		for response_id: String in policy.responses:
			var response: Variant = policy.responses[response_id]
			if not response is Dictionary or not _has_text(response, "headline") \
				or not public_signals.has(response.get("signal")):
				return "Institution response needs a headline and public signal in " + response_id
			if not _whole_number(response.get("after_days", 0), 0) or not _number(response.get("cost")) or response.cost < 0:
				return "Invalid institution response cost or delay in " + response_id
			if not _stat_map(response.get("weights", {}), InstitutionPolicy.FEATURES) or not _valid_effects(response.get("effects", {})):
				return "Invalid institution response weights or effects in " + response_id
	return ""

func _valid_choice(choice: Variant) -> bool:
	return choice is Dictionary and _has_text(choice, "title") and _has_text(choice, "description") \
		and _stat_map(choice.get("cost", {}), ["cash", "bandwidth"], true) and _valid_effects(choice.get("effects", {})) \
		and _valid_conditions(choice)

func _valid_conditions(entry: Dictionary) -> bool:
	var facts: Variant = entry.get("requires_facts", {})
	if not facts is Dictionary or not _valid_minimums(entry.get("minimum_stats", {})):
		return false
	var assets: Variant = entry.get("requires_assets", {})
	if not assets is Dictionary or not entry.get("requires_chapters", []) is Array:
		return false
	for target in assets:
		if not institutions.has(target) or not _whole_number(assets[target], 1) or assets[target] > 3:
			return false
	for fact in facts:
		if not fact_labels.has(fact) or not facts[fact] is bool:
			return false
	return true

func _valid_minimums(minimums: Variant) -> bool:
	if not minimums is Dictionary:
		return false
	for target in minimums:
		if not institutions.has(target) or not _stat_map(minimums[target], STATS, true):
			return false
	return true

func _valid_effects(effects: Variant) -> bool:
	if not effects is Dictionary:
		return false
	for scope in effects:
		match scope:
			"global":
				if not _stat_map(effects[scope], CURRENCIES + ["tension"]):
					return false
			"target", "all":
				if not _stat_map(effects[scope], STATS):
					return false
			"institutions":
				if not effects[scope] is Dictionary:
					return false
				for target in effects[scope]:
					if not institutions.has(target) or not _stat_map(effects[scope][target], STATS):
						return false
			"facts":
				if not effects.facts is Array:
					return false
				for fact in effects.facts:
					if not fact is String or not fact_labels.has(fact):
						return false
			"dependencies":
				if not effects.dependencies is Dictionary:
					return false
				for source in effects.dependencies:
					if not institutions.has(source) or not effects.dependencies[source] is Dictionary:
						return false
					for target in effects.dependencies[source]:
						if not institutions.has(target) or not _number(effects.dependencies[source][target]):
							return false
			_:
				return false
	return true

func _stat_map(values: Variant, keys: Array, nonnegative := false) -> bool:
	if not values is Dictionary:
		return false
	for key in values:
		if key not in keys or not _number(values[key]) or (nonnegative and values[key] < 0):
			return false
	return true

func _has_text(data: Dictionary, key: String) -> bool:
	return data.get(key) is String and not data[key].strip_edges().is_empty()

func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)

func _whole_number(value: Variant, minimum: int) -> bool:
	return _number(value) and value >= minimum and floorf(value) == value
