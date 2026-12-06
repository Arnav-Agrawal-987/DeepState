extends SceneTree
## Checks the Sound autoload: every cue loads, music loops, moods crossfade, buttons get a click,
## the night's news picks the right cue, and the settings round-trip.
## godot --headless --path . --script tools/verify_sound.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var sound := root.get_node_or_null("Sound")
	if not sound:
		print("Sound autoload missing")
		quit(1)
		return
	for cue: String in sound.SFX:
		if not sound.SFX[cue] is AudioStreamWAV or sound.SFX[cue].get_length() <= 0.0:
			failures += 1
			print("bad cue ", cue)
	for name: String in sound.MUSIC:
		var stream: AudioStreamWAV = sound.MUSIC[name]
		if stream.loop_mode != AudioStreamWAV.LOOP_FORWARD or stream.loop_end <= 0:
			failures += 1
			print("music does not loop: ", name)
	sound.mood("calm")
	await create_timer(0.2).timeout
	sound.mood("tense")
	await create_timer(3.0).timeout
	var playing := []
	for deck: AudioStreamPlayer in sound._decks:
		if deck.playing:
			playing.append(deck.stream)
	if playing != [sound.MUSIC.tense]:
		failures += 1
		print("after crossfade expected only the tense loop, got ", playing)
	var button := Button.new()
	root.add_child(button)
	if not button.pressed.is_connected(sound.play.bind("click")) and button.pressed.get_connections().is_empty():
		failures += 1
		print("button got no click")
	var cases := [
		[[{"kind": "covert", "title": "", "body": "Kasimir Lazar, Section Head, now works for the network."}], "success"],
		[[{"kind": "covert", "title": "", "body": "Mira Babic turned down the approach."}, {"kind": "covert", "body": "X now works for the network."}], "failure"],
		[[{"kind": "press", "title": "Docks idle", "body": ""}], ""],
	]
	for case: Array in cases:
		if sound.news_cue(case[0]) != case[1]:
			failures += 1
			print("news cue for %s: %s" % [case[0], sound.news_cue(case[0])])
	var before: bool = sound.effects_on
	sound.set_effects(not before)
	var config := ConfigFile.new()
	config.load(sound.SETTINGS)
	if config.get_value("sound", "effects") != (not before):
		failures += 1
		print("settings not saved")
	sound.set_effects(before)
	# Drive the real board: advance days, answer crises and decisions through its own handlers.
	set_meta("scenario_id", "tutorial")
	var board: Control = load("res://scenes/simulation/simulation.tscn").instantiate()
	root.add_child(board)
	await process_frame
	var moods := {}
	for day in 25:
		if board.run.is_finished():
			break
		board._advance_day()
		var guard := 0
		while not board.run.state.active_crisis.is_empty() and not board.run.is_finished() and guard < 6:
			moods[sound._mood] = true
			board._resolve_crisis(board.run.legal_responses()[0])
			guard += 1
		moods[sound._mood] = true
		await process_frame
	if not board.run.is_finished():
		failures += 1
		print("board run did not finish in 25 days")
	if not moods.has("calm") or not moods.has("tense"):
		failures += 1
		print("music never changed mood: ", moods.keys())
	print("Board ended: %s; moods heard %s" % [board.run.state.run_history[0].left(60), moods.keys()])
	print("Sound verification failures: %d" % failures)
	quit(1 if failures else 0)
