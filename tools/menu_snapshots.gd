extends SceneTree
## Saves screenshots of the main menu and its How to play sheet. Needs a window (not --headless).
## godot --path . --script tools/menu_snapshots.gd -- --out=<folder>

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := "user://snapshots"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1280, 720)
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	root.add_child(menu)
	await _shot(out, "menu")
	menu._show_how_to_play()
	await _shot(out, "how_to_play")
	quit(0)

func _shot(out: String, name: String) -> void:
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
