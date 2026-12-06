extends SceneTree
## godot --headless --path . --script tools/verify_inquiry.gd

var failures := 0

func _initialize() -> void:
	call_deferred("_verify")

func _verify() -> void:
	var scenario := ScenarioDefinition.load_id("oversight_inquiry")
	if not scenario:
		quit(1)
		return

	var public := SimulationRun.new(scenario)
	_move(public, "bureau", "share_with_ledger")
	_check(not public.state.facts.has("source_questioned"), "The bureau must give the lead time to develop.")
	_move(public, "ledger", "corroborate")
	_check(not public.state.facts.has("source_questioned"), "The reaction must still be delayed on day 3.")
	var hidden := public.fork()
	hidden.state.set_currency("cash", 1)
	hidden.state.set_currency("exposure", 2)
	hidden.state.facts["private_test_fact"] = 3
	_check(hidden.queue_order(SimulationRun.NETWORK, "stand_down"), "Queue a private network operation.")
	_check(hidden.institution_observation("bureau") == public.institution_observation("bureau"),
		"Private player resources, orders and facts must be absent from the bureau's observation.")
	hidden.advance_day()
	public.advance_day()
	_check(public.state.institution_policies.bureau == hidden.state.institution_policies.bureau,
		"The bureau must make the same response when only hidden player information changes.")
	_check(public.state.facts.get("source_questioned") == 4, "The bureau's response must follow the leak.")
	_check(hidden.state.get_currency("exposure") < public.state.get_currency("exposure") and hidden.state.facts.has("published"),
		"A network exposure operation must leave the public evidence in circulation.")
	_check(is_equal_approx(public.state.dependency_graph.committee.ledger, 0.82), "The investigation must change the dependency graph.")
	public = _round_trip(public)
	_check(public.state.facts.get("published") == 2 and public.state.institution_policies.bureau.budget == 13.0
		and public.state.institution_policies.bureau.handled.surveillance_report_published == 4,
		"A save must preserve evidence, handled signals and the remaining budget.")
	_check(is_equal_approx(public.state.dependency_graph.committee.ledger, 0.82), "A save must preserve the changed graph.")
	var exposed := public.fork()
	var pivot := public.fork()
	_move(public, "bureau", "find_counsel")
	_to_hearing(public)
	_check(public.state.institution_policies.bureau.budget == 13.0, "Loading must not repeat or recharge a response.")
	_check(public.legal_responses() == [0, 3], "The public path must unlock just its authored response and the fallback.")
	_close(public, 0, true, "A Public Inquiry")
	_to_hearing(exposed)
	_close(exposed, 0, false, "A Public Inquiry")
	_move(pivot, "bureau", "pivot_to_audit")
	_move(pivot, "committee", "sponsor_audit")
	_to_hearing(pivot)
	_check(pivot.legal_responses() == [1, 3], "Changing course must close the public response and open the audit.")
	_close(pivot, 1, true, "A Closed Audit")

	_verify_institution_alternatives(scenario)
	_verify_network_orders(scenario)

	var private := SimulationRun.new(scenario)
	_move(private, "bureau", "share_with_clerk")
	private.advance_day()
	_check(not private.state.facts.has("source_questioned"), "Private disclosure must avoid the public investigation.")
	_move(private, "committee", "sponsor_audit")
	_to_hearing(private)
	_check(private.legal_responses() == [1, 3], "Audit sponsorship must unlock the closed audit.")
	_close(private, 1, true, "A Closed Audit")

	var sealed := SimulationRun.new(scenario)
	_move(sealed, "bureau", "keep_report_private")
	sealed.advance_day()
	sealed.advance_day()
	_move(sealed, "committee", "register_testimony")
	_to_hearing(sealed)
	_check(sealed.legal_responses() == [2, 3], "Sealed testimony must unlock witness protection.")
	_close(sealed, 2, true, "Protection for Witnesses")

	var idle := SimulationRun.new(scenario)
	_to_hearing(idle)
	_check(idle.state.facts.get("window_closed") == 4 and idle.legal_responses() == [3],
		"Waiting must close intake and leave only the fallback response.")
	_close(idle, 3, false, "The Bureau's Account Stands")

	var novara := SimulationRun.new(ScenarioDefinition.load_id("novara"), null, 7)
	while novara.is_planning() and novara.state.current_day < 40:
		_check(novara.advance_day(), "The original Novara run must still advance.")
	_check(not novara.state.active_crisis.is_empty(), "Endless Novara must still trigger its tension crisis.")
	# Crises may unfold over several stages; keep taking the free way through until it ends.
	while not novara.state.active_crisis.is_empty() and not novara.is_finished():
		novara.resolve_crisis(novara.legal_responses().back())
	_check(novara.state.is_lost and not novara.state.case_closed, "Endless Novara retains its original loss state.")

	change_scene_to_file("res://scenes/menu/main_menu.tscn")
	await scene_changed
	var menu := current_scene as MainMenu
	_check(menu.scenario_buttons.has(scenario.id), "The main menu must list the inquiry.")
	if menu.scenario_buttons.has(scenario.id):
		menu.scenario_buttons[scenario.id].pressed.emit()
		await scene_changed
		var screen := current_scene as SimulationRoot
		_check(screen.case_briefing.text.contains("Hearing on day 8"), "Opening the case must show its deadline.")
		_check(not screen.institution_dossier.visible, "The map should open with its briefing.")
		screen.network_button.pressed.emit()
		_check(screen.modal.visible and screen.network_buttons.has("reserve_support"),
			"Network operations must be accessible without selecting an institution.")
		screen.network_buttons.reserve_support.pressed.emit()
		_check(screen.run.state.orders.get(SimulationRun.NETWORK) == "reserve_support", "Queue a network purchase from the UI.")
		screen.modal_footer.get_child(0).pressed.emit()
		screen.field_map.markers.committee.pressed.emit()
		_check(screen.institution_title.text == "Oversight Committee" and not screen.action_buttons.share_with_clerk.is_visible_in_tree(),
			"Selecting the committee pin must open its dossier and hide the bureau operation.")
		screen.field_map.markers.bureau.pressed.emit()
		_check(screen.institution_title.text == "Security Bureau" and screen.influence_meter.value == 27.0,
			"Selecting the bureau pin must show the bureau's influence.")
		screen.action_buttons.share_with_clerk.pressed.emit()
		_check(screen.run.state.orders.get("bureau") == "share_with_clerk", "The operation button must queue its JSON move.")
		_check(screen.scheduled.text.contains("Scheduled for tomorrow"), "The board must show that the operation is queued.")
		_check(screen.run.state.orders.size() == 2, "Network and institutional moves can be scheduled together in the UI.")
		screen.cancel_button.pressed.emit()
		_check(screen.run.state.orders.size() == 1 and screen.run.state.orders.has(SimulationRun.NETWORK),
			"Cancelling an institutional operation must preserve the network order.")
		screen.action_buttons.share_with_clerk.pressed.emit()
		for day in range(1, 8):
			screen.advance_button.pressed.emit()
		_check(screen.modal.visible and screen.crisis_choices.get_child_count() == 4,
			"The scheduled hearing must show all four responses.")
		screen.response_buttons[3].pressed.emit()
		_check(screen.run.is_finished() and screen.modal.visible and screen.advance_button.disabled,
			"The hearing result must close the case in the UI.")
		screen.modal_footer.get_child(0).pressed.emit()
		_check(screen.run.is_planning() and screen.run.state.current_day == 1 and screen.run.state.facts.is_empty(),
			"Retry must reset the case and its facts.")

	print("Inquiry verification failures: ", failures)
	quit(1 if failures else 0)

func _verify_institution_alternatives(scenario: ScenarioDefinition) -> void:
	var late := SimulationRun.new(scenario)
	late.advance_day()
	late.advance_day()
	_move(late, "bureau", "share_with_ledger")
	_move(late, "ledger", "corroborate")
	late.advance_day()
	_check(not late.state.facts.has("source_questioned") and late.state.institution_policies.bureau.budget == 25.0,
		"The same publication closer to the hearing must produce a records offer and its cost.")
	_check(is_equal_approx(late.state.dependency_graph.committee.bureau, 0.62),
		"Records must increase the committee's reliance on the bureau.")

	var stretched := SimulationRun.new(scenario)
	_move(stretched, "bureau", "share_with_ledger")
	stretched.advance_day()
	var full := stretched.fork()
	stretched.state.institution_policies.bureau.budget = 10.0
	_check(stretched.player_planning_fork().state.institution_policies.bureau
		== full.player_planning_fork().state.institution_policies.bureau,
		"A player planner's model must not reveal the actual bureau budget.")
	stretched.advance_day()
	_check(stretched.state.institution_policies.bureau.budget == 2.0
		and not stretched.state.facts.has("source_questioned"), "A bureau short on capacity must issue the affordable statement.")

func _verify_network_orders(scenario: ScenarioDefinition) -> void:
	var run := SimulationRun.new(scenario)
	var network := SimulationRun.NETWORK
	_check(not run.queue_order("bureau", "stand_down") and not run.queue_order(network, "share_with_ledger"),
		"Network and institution scopes cannot be interchanged.")
	_check(run.queue_order(network, "reserve_support") and run.queue_order("bureau", "share_with_clerk"),
		"Network and institutional actions may coexist.")
	_check(run.state.get_currency("cash") == 45.0 and not run.queue_order(network, "stand_down"),
		"A network purchase uses cash and occupies the one network slot.")
	run = _round_trip(run)
	run.cancel_order(network)
	_check(run.state.get_currency("cash") == 100.0 and run.state.orders.get("bureau") == "share_with_clerk",
		"After reload the network order can be cancelled and refunded independently.")
	var legacy := SimulationRun.new(ScenarioDefinition.load_id("novara"))
	legacy.state.orders["govt_novara"] = "lay_low"
	legacy = _round_trip(legacy)
	_check(legacy.state.orders.get(network) == "lay_low" and not legacy.state.orders.has("govt_novara"),
		"An old queued Go Quiet order transfers to the network slot.")

func _move(run: SimulationRun, institution: String, operation: String) -> void:
	_check(run.queue_order(institution, operation), "Expected legal operation: " + operation)
	_check(run.advance_day(), "Expected the next planning day after " + operation)

func _to_hearing(run: SimulationRun) -> void:
	while run.state.current_day < 8 and run.is_planning():
		run.advance_day()
	_check(run.state.current_day == 8 and not run.is_planning(), "The vote must open on day 8.")

func _close(run: SimulationRun, response: int, survived: bool, outcome: String) -> void:
	_check(run.resolve_crisis(response), "The hearing response must resolve.")
	_check(run.state.case_closed and run.state.is_lost != survived and run.state.run_history[0].contains(outcome),
		"Expected outcome: %s (survival: %s). Actual: %s" % [outcome, survived, run.state.run_history[0]])
	_check(not run.advance_day() and run.legal_responses().is_empty(), "A completed case must reject more turns.")
	print(run.state.run_history[0])

func _round_trip(run: SimulationRun) -> SimulationRun:
	var path := "user://inquiry-verification-%d.tres" % Time.get_ticks_usec()
	if ResourceSaver.save(run.state, path) != OK:
		_check(false, "Expected to save a test run.")
		return run
	var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as RegionSaveState
	DirAccess.remove_absolute(path)
	_check(saved != null, "Expected to reload a test run.")
	return SimulationRun.new(run.scenario, saved) if saved else run

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
