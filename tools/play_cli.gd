extends SceneTree
## Play a run from the command line, one call per turn. The run is saved between calls to
## user://cli_play.tres (never the game's own save).
##
## godot --headless --path . --script tools/play_cli.gd -- --new=SEED [--scenario=novara]
## godot --headless --path . --script tools/play_cli.gd -- --cmd="verb lazar persuade; op govt cultivate; advance"
##
## Commands (separate with ;):
##   look                         the situation report
##   staff <inst>                 people at an institution (govt, military, intel, media)
##   op <inst|network> <op>       queue an institution operation (cultivate, intervene, fundraise, lay_low, ...)
##   verb <person> <verb>         queue a person order (person: character id, surname or pN)
##   cancel <person>              cancel a person order
##   play <play> <person|-> [inst] start a play
##   accept <n> / decline <n>     answer favour offer n (from look)
##   respond <n>                  choose crisis response n
##   advance [n]                  advance up to n days (stops at a crisis or the end)

const PATH := "user://cli_play.tres"
const SHORT := {"govt": "govt_novara", "military": "military_novara", "intel": "intel_novara", "media": "media_novara", "network": ""}

var run: SimulationRun
var out := PackedStringArray()

func _initialize() -> void:
	var options := {}
	for arg: String in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		options[pair[0]] = pair[1] if pair.size() == 2 else ""
	var scenario_id: String = options.get("scenario", "novara")
	if options.has("new"):
		run = SimulationRun.new(ScenarioDefinition.load_id(scenario_id), null, int(options.new))
	else:
		var saved := ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as RegionSaveState
		if not saved:
			print("No run in progress. Start one with --new=SEED.")
			quit(1)
			return
		run = SimulationRun.new(ScenarioDefinition.load_id(saved.region_id), saved)
	for command: String in str(options.get("cmd", "look")).split(";", false):
		_do(command.strip_edges().split(" ", false))
	ResourceSaver.save(run.state, PATH)
	print("\n".join(out))
	quit(0)

func _say(text: String) -> void:
	out.append(text)

func _inst(name: String) -> String:
	return SHORT.get(name, name)

func _person(name: String) -> Dictionary:
	var lowered := name.to_lower()
	if run.state.people.has(name):
		return run.state.people[name]
	var cast := Plot.character(run, lowered)
	if not cast.is_empty():
		return cast
	for person: Dictionary in run.state.people.values():
		if person.status != CovertLayer.GONE and str(person.name).to_lower().ends_with(lowered):
			return person
	return {}

func _do(words: PackedStringArray) -> void:
	if words.is_empty():
		return
	match words[0]:
		"look":
			_look()
		"staff":
			_staff(_inst(words[1]))
		"op":
			var id := _inst(words[1])
			var key: String = words[2]
			var problem := run.order_problem(id, key)
			_say("op %s %s: %s" % [words[1], key, "queued" if run.queue_order(id, key) else problem])
		"verb":
			var person := _person(words[1])
			if person.is_empty():
				_say("No such person: " + words[1])
				return
			var problem := CovertLayer.verb_problem(run, person.id, words[2])
			var odds := CovertLayer.estimated_chance(run, person.id, words[2])
			_say("%s %s (%d%%): %s" % [words[2], person.name, roundi(odds * 100), "queued" if CovertLayer.queue_verb(run, person.id, words[2]) else problem])
		"cancel":
			var person := _person(words[1])
			CovertLayer.cancel_verb(run, person.get("id", ""))
			_say("cancelled " + str(person.get("name", words[1])))
		"play":
			var person := {} if words[2] == "-" else _person(words[2])
			var pid: String = person.get("id", "")
			var target := _inst(words[3]) if words.size() > 3 else ""
			var problem := CovertLayer.play_problem(run, words[1], pid, target)
			_say("play %s: %s" % [words[1], "started" if CovertLayer.start_play(run, words[1], pid, target) else problem])
		"accept", "decline":
			var offers := CovertLayer.offers(run)
			var index := int(words[1])
			if index < 0 or index >= offers.size():
				_say("No such offer.")
				return
			var offer: Dictionary = offers[index]
			if words[0] == "accept":
				_say("accept: " + ("done" if CovertLayer.accept_offer(run, offer.id) else CovertLayer.offer_problem(run, offer.id)))
			else:
				CovertLayer.decline_offer(run, offer.id)
				_say("declined")
		"respond":
			var choice: Dictionary = run.crisis_choices()[int(words[1])]
			_say("respond %s: %s" % [choice.title, "done" if run.resolve_crisis(int(words[1])) else run.crisis_problem(choice)])
			if not run.state.active_crisis.is_empty():
				_crisis()
		"hold":
			# Advance, answering routine crises with the cheapest surviving response; stops at story decisions.
			var days := int(words[1]) if words.size() > 1 else 1
			var start := run.state.current_day
			while run.state.current_day < start + days and not run.is_finished():
				if not run.state.active_crisis.is_empty():
					var node := run.crisis_node()
					if node.get("dilemma", false) or node.id.begins_with("finale"):
						break
					var choices := run.crisis_choices()
					var pick := choices.size() - 1
					for index in choices.size():
						if run.crisis_problem(choices[index]).is_empty() and run.projected_relevance(choices[index]) >= run.required_relevance() + 3.0:
							pick = index
					_say("  (auto) %s: %s" % [node.title, choices[pick].title])
					run.resolve_crisis(pick)
					continue
				var before := run.state.dispatches.size()
				run.advance_day()
				_news(before)
			_look()
		"advance":
			var days := int(words[1]) if words.size() > 1 else 1
			for i in days:
				if not run.is_planning():
					break
				var before := run.state.dispatches.size()
				run.advance_day()
				_news(before)
			_look()
		_:
			_say("Unknown command: " + words[0])

func _news(from: int) -> void:
	for index in range(from, run.state.dispatches.size()):
		var item: Dictionary = run.state.dispatches[index]
		var tag: String = {"plot": "STORY", "covert": "FIELD", "press": "PRESS", "notice": "MAIL"}.get(item.kind, item.kind)
		if item.kind == "press" and item.body.is_empty():
			continue
		_say("  [%s d%d] %s%s" % [tag, item.day, item.title, (": " + item.body.left(220)) if item.kind in ["plot", "covert"] else ""])

func _look() -> void:
	var s := run.state
	_say("=== Day %d  cash %d  bw %d  exposure %d  tension %d/%d  required %.1f ===" % [s.current_day, s.get_currency("cash"),
		s.get_currency("bandwidth"), s.get_currency("exposure"), s.global_tension, run.tuning.tension_limit, run.required_relevance()])
	var line := PackedStringArray()
	for short: String in ["govt", "military", "intel", "media"]:
		var id: String = SHORT[short]
		var inst: Dictionary = s.institutions[id]
		line.append("%s inf %d str %d/%d rel %.1f" % [short, inst.influence, inst.stress, inst.strength, run.relevance(id)])
	_say("  " + " | ".join(line))
	if run.is_finished():
		_say("FINISHED: " + s.run_history[0])
		return
	if Plot.enabled(run):
		var current := Plot.chapter(run)
		_say("  Story: %s. %s" % [Covert_countdown(), ("Chapter " + current.title) if not current.is_empty() else "all chapters done"])
		for entry: Dictionary in Plot.objectives(run):
			_say("    %s %s (%s)" % ["[x]" if entry.met else "[ ]", entry.objective.label, entry.progress])
	var mine := PackedStringArray()
	for person: Dictionary in CovertLayer.assets(run):
		mine.append("%s r%d %s hold %d heat %d%s" % [person.name, int(person.rank), person.institution.split("_")[0], person.hold, person.heat,
			" (running)" if not str(person.running).is_empty() else ""])
	_say("  Assets: " + ("; ".join(mine) if not mine.is_empty() else "none"))
	for entry: Dictionary in CovertLayer.known_secrets(run):
		_say("  Secret on %s" % run.state.people[entry.person].name)
	for play: Dictionary in s.covert.plays:
		_say("  Play %s stage %d day %d risk %d%%" % [play.play, int(play.stage) + 1, int(play.day) + 1, roundi(CovertLayer.play_risk(run, play) * 100)])
	var offers := CovertLayer.offers(run)
	for index in offers.size():
		_say("  Offer %d: %s (exposure +%d)" % [index, offers[index].text, CovertLayer.accept_exposure(run, offers[index])])
	for favour: Dictionary in CovertLayer.favours(run):
		_say("  Owe %s: %s due day %d" % [run.state.people[favour.person].name, run.scenario.covert.favours[favour.kind].title, favour.deadline])
	if not s.active_crisis.is_empty():
		_crisis()

func Covert_countdown() -> String:
	var vote := Plot.vote_day(run)
	return "vote day %d (%d days)" % [vote, vote - run.state.current_day]

func _crisis() -> void:
	var node := run.crisis_node()
	_say("  CRISIS %s at %s: %s" % [node.title, run.institution_name(run.state.active_crisis.epicenter), node.description.left(200)])
	var choices := run.crisis_choices()
	for index in choices.size():
		var choice: Dictionary = choices[index]
		var problem := run.crisis_problem(choice)
		var detail := problem
		if problem.is_empty():
			detail = "rel %.1f" % run.projected_relevance(choice) if not node.get("dilemma", false) else Plot.describe_people(run, choice.get("people", {}))
		_say("    %d. %s [%s] %s" % [index, choice.title, JSON.stringify(choice.get("cost", {})), detail])

func _staff(id: String) -> void:
	for person: Dictionary in CovertLayer.people_at(run, id):
		var odds := PackedStringArray()
		for verb: String in ["bribe", "persuade", "flatter", "coerce", "dig"]:
			if CovertLayer.verb_problem(run, person.id, verb).is_empty() or verb == "dig":
				odds.append("%s %d%%" % [verb, roundi(CovertLayer.estimated_chance(run, person.id, verb) * 100)])
		_say("  %s %s r%d %s heat %d | %s" % [person.id, person.name, int(person.rank), person.status, person.heat, ", ".join(odds)])
