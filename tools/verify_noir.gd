extends SceneTree
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	var definition := ScenarioDefinition.load_id("novara")
	var base := SimulationRun.new(definition, null, 17)
	var pid: String = base.state.people.keys()[0]
	var outcomes := {}
	for seed_value in 128:
		var run := base.fork()
		run.state.rng_seed = seed_value
		var person: Dictionary = run.state.people[pid]
		person.secrets.clear()
		check(CovertLayer.queue_verb(run, pid, "intimidate"), "Intimidation available without evidence")
		CovertLayer.morning(run)
		outcomes[person.status] = true
		if person.status == CovertLayer.ASSET:
			check(person.hold == 30 and person.leverage == "coercion", "Fragile intimidated asset")
		else:
			check(person.heat == 20, "Refusal raises heat")
		if outcomes.size() == 2:
			break
	check(outcomes.size() == 2, "Both intimidation outcomes")
	var person: Dictionary = base.state.people[pid]
	check(not CovertLayer.queue_verb(base, pid, "kill_asset"), "Only assets can be killed")
	person.status = CovertLayer.ASSET
	var inst: Dictionary = base.state.institutions[person.institution]
	inst.influence = 40
	inst.stress = 12
	base.state.currencies.exposure = 40
	base.state.global_tension = 10
	var cash: float = base.state.currencies.cash
	check(CovertLayer.queue_verb(base,pid,"kill_asset"), "Schedule asset loss")
	CovertLayer.cancel_verb(base,pid)
	check(person.status == CovertLayer.ASSET and base.state.currencies.cash == cash, "Order cancellation restores cash and source")
	CovertLayer.queue_verb(base,pid,"kill_asset")
	CovertLayer.morning(base)
	check(person.status == CovertLayer.GONE and base.state.covert.replacements.size() == 1, "Asset removed once")
	check(base.state.currencies.exposure == 26 and base.state.global_tension == 16, "Exposure and tension settle")
	check(inst.influence == 32 and inst.stress == 20, "Local costs settle")
	check(base.state.dispatches.any(func(item): return item.kind == "press" and person.name in item.title), "Death is public")
	var riot := SimulationRun.new(definition,null,19)
	for stage in definition.covert.plays.stir_unrest.stages:
		stage.risk = 0
	check(CovertLayer.start_play(riot,"stir_unrest"), "Fund riots as a network play")
	var before := riot.state.global_tension
	for day in 3:
		riot.state.current_day += 1
		CovertLayer.morning(riot)
	check(riot.state.covert.plays.is_empty() and riot.state.global_tension == before+35, "Riots resolve after three days")
	check(riot.state.dispatches.any(func(item): return item.kind == "press" and "riots" in item.title), "Riots reach the Chronicle")
	print("Noir checks: %d failures" % failures)
	quit(failures)
