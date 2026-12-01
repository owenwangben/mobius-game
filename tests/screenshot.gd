extends SceneTree
## Renders the real game in a window and saves PNGs (needs a GPU, not --headless).
## godot --path . -s res://tests/screenshot.gd
func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/%s.png" % name)

func _run() -> void:
	var gs := root.get_node("GameState")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await _shot("1_menu")
	gs.new_game()
	await _shot("2_corridor")
	m.player.global_position = Vector3(0, 0.9, -6.5)
	await _shot("3_hall_ledger")
	m.player.global_position = Vector3(2, 0.9, -5)
	m.player.rotation = Vector3(0, -PI / 2.0, 0)
	await _shot("4_security_door")
	root.get_node("World").door_unlocked = true
	root.get_node("World").changed.emit()
	m.player.global_position = Vector3(8, 0.9, -5)
	await _shot("5_control_room")
	var cl := root.get_node("Clues")
	for id in root.get_node("Events").REPORT_CLUES:
		cl.add(id)
	gs.phase = gs.Phase.ENDING
	await _shot("6_ending")
	quit()
