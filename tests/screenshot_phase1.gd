extends SceneTree
## Renders the control-room switch and the loop-end screen (needs a GPU, not --headless).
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
	gs.new_game()
	root.get_node("World").door_unlocked = true
	root.get_node("World").changed.emit()
	m.player.global_position = Vector3(9.5, 0.9, -4.5)
	m.player.rotation = Vector3(0, -PI / 2.0, 0)
	await _shot("8_backup_switch")
	root.get_node("TimeLoop").advance(180.0)
	await _shot("9_loop_end_fire")
	quit()
