extends RefCounted
## A scenario's story: named characters placed in the rosters, chapters with objectives checked each
## evening, rewards and news when a chapter closes, and a finale crisis that can win the run.
## Content lives in the scenario's "plot" block; see content/README.md ("Write a plot").
class_name Plot

static func enabled(run: SimulationRun) -> bool:
	return not run.scenario.plot.is_empty()

## Fills in plot state and places the story characters once, in a new run.
static func ensure(run: SimulationRun) -> void:
	if not enabled(run):
		return
	var plot: Dictionary = run.state.plot
	if plot.has("chapter"):
		return
	plot.merge({"chapter": 0, "started": run.state.current_day, "met": [], "done": [], "won": false,
		"finale_day": -1, "retry_day": -1, "late": [], "fired": {}, "flags": []}, true)
	if CovertLayer.enabled(run):
		for cid: String in run.scenario.plot.get("characters", {}):
			_place(run, cid, run.scenario.plot.characters[cid])
	_announce(run, chapter(run))

static func _place(run: SimulationRun, cid: String, data: Dictionary) -> void:
	for person: Dictionary in CovertLayer.people_at(run, data.institution):
		if int(person.rank) != int(data.rank) or person.has("character"):
			continue
		person.character = cid
		person.name = data.name
		person.bio = data.get("bio", "")
		for key: String in data.get("traits", {}):
			person[key] = clampf(float(data.traits[key]), 0.0, 1.0)
		if data.has("secrets"):
			person.secrets = []
			var index := 1
			for secret: Dictionary in data.secrets:
				person.secrets.append({"id": "%s_s%d" % [person.id, index], "kind": secret.kind,
					"severity": clampi(int(secret.get("severity", 2)), 1, 3), "known": false, "found_day": -1, "used": false})
				index += 1
		return

# --- Queries for the UI and bots -------------------------------------------------------------------

static func chapters(run: SimulationRun) -> Array:
	return run.scenario.plot.get("chapters", [])

## The current chapter, or {} once every chapter is done.
static func chapter(run: SimulationRun) -> Dictionary:
	var index := int(run.state.plot.get("chapter", 0))
	return chapters(run)[index] if index < chapters(run).size() else {}

static func chapter_title(run: SimulationRun, chapter_id: String) -> String:
	for entry: Dictionary in chapters(run):
		if entry.id == chapter_id:
			return entry.title
	return chapter_id

static func is_won(run: SimulationRun) -> bool:
	return run.state.plot.get("won", false)

static func deadline(run: SimulationRun) -> int:
	return int(run.scenario.plot.get("deadline", 0))

static func finale_pending(run: SimulationRun) -> bool:
	return enabled(run) and not is_won(run)

## The person who plays a story character, if they are still in post.
## What the story calls its finale ("Vote", "Edition night"), from plot.finale.label.
static func finale_label(run: SimulationRun) -> String:
	return str(run.scenario.plot.get("finale", {}).get("label", "Vote"))

static func character(run: SimulationRun, cid: String) -> Dictionary:
	for person: Dictionary in run.state.people.values():
		if person.get("character", "") == cid and person.status != CovertLayer.GONE:
			return person
	return {}

## Every objective of the current chapter with whether it is met: [{objective, met, progress}].
static func objectives(run: SimulationRun) -> Array:
	var result := []
	var current := chapter(run)
	for index in current.get("objectives", []).size():
		var objective: Dictionary = current.objectives[index]
		var key := "%s:%d" % [current.id, index]
		var check := evaluate(run, objective)
		var met: bool = check.met or (key in run.state.plot.met and not objective.get("hold", false))
		result.append({"objective": objective, "met": met, "progress": check.progress, "key": key})
	return result

## Whether one objective holds now, and a short progress text.
static func evaluate(run: SimulationRun, objective: Dictionary) -> Dictionary:
	var stats: Dictionary = run.state.covert.get("stats", {})
	match objective.type:
		"assets":
			var count := 0
			for person: Dictionary in CovertLayer.assets(run):
				if int(person.rank) >= int(objective.get("min_rank", 1)):
					count += 1
			return _count(count, int(objective.count))
		"asset_in":
			var best := 0
			for person: Dictionary in CovertLayer.assets(run, objective.institution):
				best = maxi(best, int(person.rank))
			var need := int(objective.get("min_rank", 1))
			return {"met": best >= need, "progress": "best rank %d of %d" % [best, need] if best > 0 else "none yet"}
		"character_asset":
			var person := character(run, objective.character)
			return {"met": not person.is_empty() and person.status == CovertLayer.ASSET,
				"progress": "out of post" if person.is_empty() else ("yours" if person.status == CovertLayer.ASSET else "not yet")}
		"secrets":
			var count := 0
			for person: Dictionary in run.state.people.values():
				for secret: Dictionary in person.secrets:
					if secret.known:
						count += 1
			return _count(count, int(objective.count))
		"secret_on":
			var person := character(run, objective.character)
			var known := false
			for secret: Dictionary in person.get("secrets", []):
				known = known or secret.known
			return {"met": known, "progress": "found" if known else ("out of post" if person.is_empty() else "not yet")}
		"play":
			return _count(int(stats.get("won_" + str(objective.play), 0)), int(objective.get("count", 1)))
		"influence":
			var value: float = run.state.institutions[objective.institution].influence
			return {"met": value >= float(objective.min), "progress": "%.0f / %.0f" % [value, float(objective.min)]}
		"relevance":
			var value := run.relevance(objective.institution)
			var need: float = float(objective.min) if objective.has("min") else run.required_relevance() + float(objective.get("margin", 0.0))
			return {"met": value >= need, "progress": "%.1f / %.1f" % [value, need]}
		"exposure_below":
			var value := run.state.get_currency("exposure")
			return {"met": value < float(objective.max), "progress": "%.0f%% (below %.0f%%)" % [value, float(objective.max)]}
		"cash":
			var value := run.state.get_currency("cash")
			return {"met": value >= float(objective.min), "progress": "$%.0f / $%.0f" % [value, float(objective.min)]}
		"crises":
			return _count(run.state.crises_survived, int(objective.count))
		"favours":
			return _count(int(stats.get("favours_done", 0)), int(objective.count))
		"any":
			var parts := PackedStringArray()
			for option: Dictionary in objective.of:
				var check := evaluate(run, option)
				if check.met:
					return {"met": true, "progress": option.get("label", "done")}
				parts.append(check.progress)
			return {"met": false, "progress": " or ".join(parts)}
	return {"met": false, "progress": "?"}

static func _count(value: int, need: int) -> Dictionary:
	return {"met": value >= need, "progress": "%d / %d" % [mini(value, need), need]}

# --- Daily step (end of SimulationRun.advance_day, before crises open) -------------------------------

static func evening(run: SimulationRun) -> void:
	if not enabled(run) or run.is_finished() or is_won(run):
		return
	var plot: Dictionary = run.state.plot
	var day := run.state.current_day
	if deadline(run) > 0 and day > deadline(run):
		run.state.mark_lost(day - 1)
		run.report(run.scenario.plot.get("defeat", "The moment passed. The story ends without you."))
		_record(run, "Too late", run.scenario.plot.get("defeat", "The moment passed."))
		return
	_advance_chapters(run)
	# The vote does not wait for the player: it opens on its day, and again after a failed attempt.
	var vote := vote_day(run)
	if day == vote - int(run.scenario.plot.finale.get("notice", 3)):
		var where: String = run.scenario.plot.finale.institution
		var stake := " %s relevance is %.1f; the night needs at least %.1f. Below that, it ends the network, so spend these days building influence there." % [
			run.institution_name(where), run.relevance(where), run.required_relevance()]
		_record(run, "%s is coming" % finale_label(run), run.scenario.plot.finale.get("warning", "The finale begins in a few days.") + stake)
	if (plot.finale_day < 0 and day >= vote) or (plot.retry_day > 0 and day >= plot.retry_day):
		_open_finale(run)
	_run_events(run)

static func _advance_chapters(run: SimulationRun) -> void:
	var plot: Dictionary = run.state.plot
	var day := run.state.current_day
	var current := chapter(run)
	while not current.is_empty():
		var all_met := true
		for entry: Dictionary in objectives(run):
			if entry.met and entry.key not in plot.met:
				plot.met.append(entry.key)
			all_met = all_met and entry.met
		if not all_met:
			if current.has("deadline") and day > int(current.deadline) and current.id not in plot.late:
				plot.late.append(current.id)
				run.apply_effects(current.get("late", {}), current.get("focus", ""))
				run.report("%s: behind schedule. %s" % [current.title, current.get("late_text", "")])
				_record(run, "Behind schedule  /  " + current.title, current.get("late_text", "Your patrons grow impatient."))
			return
		_complete(run, current)
		current = chapter(run)

## The day the finale opens (the first attempt).
static func vote_day(run: SimulationRun) -> int:
	return int(run.scenario.plot.finale.get("day", 0))

static func _complete(run: SimulationRun, current: Dictionary) -> void:
	var plot: Dictionary = run.state.plot
	plot.done.append(current.id)
	plot.chapter = int(plot.chapter) + 1
	plot.started = run.state.current_day
	var reward: Dictionary = current.get("reward", {})
	run.apply_effects(reward, current.get("focus", ""))
	run.report("Chapter complete: %s. %s" % [current.title, current.get("complete_text", "")])
	_record(run, "Chapter complete  /  " + current.title, current.get("complete_text", ""))
	var next := chapter(run)
	if not next.is_empty():
		_announce(run, next)

static func _announce(run: SimulationRun, current: Dictionary) -> void:
	if current.is_empty():
		return
	_record(run, current.title, current.briefing)
	if current.has("article"):
		run._publish(current, current.get("focus", ""))

static func _open_finale(run: SimulationRun) -> void:
	var finale: Dictionary = run.scenario.plot.finale
	if not run.state.active_crisis.is_empty():
		return
	run.state.plot.finale_day = run.state.current_day
	run.state.plot.retry_day = -1
	run._open_response(finale.crisis, finale.institution)

## Called when a crisis ends without being lost. Wins the run, or schedules another attempt.
static func on_crisis_end(run: SimulationRun, node_id: String, choice: Dictionary) -> void:
	if not enabled(run) or not finale_pending(run):
		return
	if choice.get("wins", false):
		run.state.plot.won = true
		run.state.case_closed = true
		var victory: Dictionary = run.scenario.plot.get("victory", {})
		run.report("%s. %s" % [victory.get("title", "Victory"), victory.get("description", "")])
		_record(run, victory.get("title", "Victory"), victory.get("description", ""))
	elif _finale_ids(run).has(node_id):
		var wait := int(run.scenario.plot.finale.get("retry_days", 8))
		run.state.plot.retry_day = run.state.current_day + wait
		run.report("The moment slipped away. Another chance may come in %d days." % wait)
		_record(run, "The moment slipped away", "Without the people in place, nothing changed hands tonight. Prepare and try again in %d days, before day %d." % [wait, deadline(run)])

static func _finale_ids(run: SimulationRun) -> Array:
	var ids := [run.scenario.plot.finale.crisis]
	var index := 0
	while index < ids.size():
		for choice: Dictionary in run.scenario.crises[ids[index]].get("choices", []):
			if choice.has("next") and choice.next not in ids:
				ids.append(choice.next)
		index += 1
	return ids

static func _record(run: SimulationRun, title: String, body: String) -> void:
	run._record_dispatch("plot", "", title, body)

# --- Story events and character reactions ----------------------------------------------------------
# An event fires on the first evening its `when` conditions hold (once, or again after `cooldown`
# days). It posts news, applies effects, changes people and flags, and may open a dilemma: a crisis
# node marked "dilemma" whose choices carry consequences but no relevance check.

const WHEN_KEYS := ["day_min", "day_max", "chapter", "chapters_done", "status", "rank_min", "secret_known", "exposure_min",
	"exposure_max", "tension_min", "assets_min", "flags", "not_flags", "after", "plays_won", "has_asset", "lacks_asset",
	"chance", "running_play", "calendar"]
const SELECTORS := ["@hottest_asset", "@lowest_asset", "@random_asset", "@newest_asset"]

static func events(run: SimulationRun) -> Array:
	return run.scenario.plot.get("events", [])

static func _run_events(run: SimulationRun) -> void:
	var plot: Dictionary = run.state.plot
	if not plot.has("fired"):
		plot.fired = {}
	if not plot.has("flags"):
		plot.flags = []
	for event: Dictionary in events(run):
		if run.is_finished() or not _event_ready(run, event):
			continue
		if event.has("dilemma") and not run.state.active_crisis.is_empty():
			continue
		plot.fired[event.id] = run.state.current_day
		_fire(run, event)

static func _event_ready(run: SimulationRun, event: Dictionary) -> bool:
	var plot: Dictionary = run.state.plot
	var day := run.state.current_day
	if plot.fired.has(event.id):
		if not event.has("cooldown") or day - int(plot.fired[event.id]) < int(event.cooldown):
			return false
	var when: Dictionary = event.get("when", {})
	if day < int(when.get("day_min", 0)) or day > int(when.get("day_max", 100000)):
		return false
	if when.has("chapter") and chapter(run).get("id", "finale") != when.chapter:
		return false
	for chapter_id: String in when.get("chapters_done", []):
		if chapter_id not in plot.done:
			return false
	for cid: String in when.get("status", {}):
		if not _status_is(run, cid, when.status[cid]):
			return false
	for cid: String in when.get("rank_min", {}):
		var person := character(run, cid)
		if person.is_empty() or int(person.rank) < int(when.rank_min[cid]):
			return false
	for cid: String in when.get("secret_known", []):
		if not evaluate(run, {"type": "secret_on", "character": cid}).met:
			return false
	var exposure := run.state.get_currency("exposure")
	if exposure < float(when.get("exposure_min", -1.0)) or exposure > float(when.get("exposure_max", 1000.0)):
		return false
	if run.state.global_tension < float(when.get("tension_min", -1.0)):
		return false
	if CovertLayer.assets(run).size() < int(when.get("assets_min", 0)):
		return false
	for flag: String in when.get("flags", []):
		if flag not in plot.flags:
			return false
	for flag: String in when.get("not_flags", []):
		if flag in plot.flags:
			return false
	for other: String in when.get("after", {}):
		if not plot.fired.has(other) or day - int(plot.fired[other]) < int(when.after[other]):
			return false
	var stats: Dictionary = run.state.covert.get("stats", {})
	for play: String in when.get("plays_won", {}):
		if int(stats.get("won_" + play, 0)) < int(when.plays_won[play]):
			return false
	if when.has("running_play"):
		if not run.state.covert.get("plays", []).any(func(p: Dictionary): return p.play == when.running_play):
			return false
	for id: String in when.get("has_asset", {}):
		if not CovertLayer.has_asset(run, id, int(when.has_asset[id])):
			return false
	for id: String in when.get("lacks_asset", {}):
		if CovertLayer.has_asset(run, id, int(when.lacks_asset[id])):
			return false
	if when.has("calendar"):
		var active := false
		for id: String in run.scenario.institutions:
			for entry: Dictionary in CovertLayer.events_at(run, id):
				active = active or entry.id == when.calendar
		if not active:
			return false
	if when.has("chance") and run.roll("event:%s" % event.id) >= float(when.chance):
		return false
	return true

static func _status_is(run: SimulationRun, cid: String, wanted: String) -> bool:
	var person := character(run, cid)
	var status: String = CovertLayer.GONE if person.is_empty() else person.status
	match wanted:
		"not_asset":
			return status != CovertLayer.ASSET
		"present":
			return status != CovertLayer.GONE
	return status == wanted

static func _fire(run: SimulationRun, event: Dictionary) -> void:
	var focus: String = event.get("focus", "")
	_record(run, event.title, event.get("body", ""))
	run.report("%s. %s" % [event.title, event.get("body", "")])
	if event.has("article"):
		run._publish(event, focus)
	run.apply_effects(event.get("effects", {}), focus)
	apply_people(run, event.get("people", {}))
	_set_flags(run, event.get("set_flags", []))
	if event.has("dilemma"):
		run._open_response(event.dilemma, focus)

static func _set_flags(run: SimulationRun, flags: Array) -> void:
	for flag: String in flags:
		if flag not in run.state.plot.flags:
			run.state.plot.flags.append(flag)

## The consequences of a dilemma choice beyond its ordinary effects: people and flags.
static func apply_choice(run: SimulationRun, choice: Dictionary) -> void:
	if not enabled(run):
		return
	if not run.state.plot.has("flags"):
		run.state.plot.flags = []
	apply_people(run, choice.get("people", {}))
	_set_flags(run, choice.get("set_flags", []))
	if choice.has("aftermath"):
		_record(run, choice.title, choice.aftermath)

## Resolves a selector: a character ID, or @hottest_asset, @lowest_asset, @random_asset, @newest_asset.
static func select_person(run: SimulationRun, selector: String) -> Dictionary:
	if not selector.begins_with("@"):
		return character(run, selector)
	var mine := CovertLayer.assets(run)
	if mine.is_empty():
		return {}
	match selector:
		"@hottest_asset":
			mine.sort_custom(func(a: Dictionary, b: Dictionary): return float(a.heat) > float(b.heat))
		"@lowest_asset":
			mine.sort_custom(func(a: Dictionary, b: Dictionary):
				return int(a.rank) < int(b.rank) or (int(a.rank) == int(b.rank) and float(a.hold) < float(b.hold)))
		"@newest_asset":
			mine.sort_custom(func(a: Dictionary, b: Dictionary): return int(a.get("since", 0)) > int(b.get("since", 0)))
		"@random_asset":
			return mine[int(run.roll("select:%d" % run.state.current_day) * mine.size()) % mine.size()]
	return mine[0]

static func apply_people(run: SimulationRun, people: Dictionary) -> void:
	for selector: String in people:
		var person := select_person(run, selector)
		if person.is_empty() or person.status == CovertLayer.GONE:
			continue
		var change: Dictionary = people[selector]
		if change.has("heat"):
			person.heat = clampf(float(person.heat) + float(change.heat), 0.0, 100.0)
		if change.has("hold") and person.status == CovertLayer.ASSET:
			person.hold = clampf(float(person.hold) + float(change.hold), 0.0, 100.0)
		if change.has("loyalty"):
			person.loyalty = clampf(float(person.loyalty) + float(change.loyalty), 0.0, 1.0)
		if change.has("recruit") and person.status == CovertLayer.NEUTRAL:
			person.status = CovertLayer.ASSET
			person.leverage = str(change.get("leverage", "money"))
			person.hold = clampf(float(change.recruit), 0.0, 100.0)
			person.since = run.state.current_day
		var lifetime := int(CovertLayer.params(run).secret_lifetime)
		for secret: Dictionary in person.secrets:
			if change.get("reveal_secrets", false) and not secret.known:
				secret.known = true
				secret.found_day = run.state.current_day
			if change.has("secret_days_left") and secret.known and not secret.used:
				var left := lifetime - (run.state.current_day - int(secret.found_day))
				if left > int(change.secret_days_left):
					secret.found_day = run.state.current_day - (lifetime - int(change.secret_days_left))
		if change.has("remove"):
			CovertLayer._remove(run, person, str(change.remove))

const SELECTOR_NAMES := {"@hottest_asset": "your most exposed asset", "@lowest_asset": "your most junior asset",
	"@random_asset": "one of your assets", "@newest_asset": "your newest asset"}

## Plain-language summary of people changes, for choice cards.
static func describe_people(run: SimulationRun, people: Dictionary) -> String:
	var parts := PackedStringArray()
	for selector: String in people:
		var person := select_person(run, selector)
		var who: String = person.get("name", SELECTOR_NAMES.get(selector, selector))
		var change: Dictionary = people[selector]
		for key: String in ["hold", "heat", "loyalty"]:
			if change.has(key):
				var amount: float = float(change[key]) * (100.0 if key == "loyalty" else 1.0)
				parts.append("%s: %s %+d" % [who, key, roundi(amount)])
		if change.has("recruit"):
			parts.append("%s works for you" % who)
		if change.get("reveal_secrets", false):
			parts.append("%s: secrets revealed" % who)
		if change.has("secret_days_left"):
			parts.append("%s: secret usable %d more days" % [who, int(change.secret_days_left)])
		if change.has("remove"):
			parts.append("%s is gone" % who)
	return ", ".join(parts)
