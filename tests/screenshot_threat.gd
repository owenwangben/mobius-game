extends SceneTree
## Killer, bag and knife shots. godot --path . -s res://tests/screenshot_threat.gd
func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/%s.png" % name)

func _run() -> void:
	var gs := root.get_node("GameState")
	var tl := root.get_node("TimeLoop")
	var th := root.get_node("Threat")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	gs.new_game()
	await process_frame
	tl.advance(70.0)
	m.player.global_position = Vector3(-8.6, 0.9, -5.2)
	m.player.rotation = Vector3(0, PI - 0.5, 0)
	await _shot("k1_killer_bench")
	m.player.global_position = Vector3(-5.2, 0.9, -8.6)
	m.player.rotation = Vector3(0, -2.3, 0)
	await _shot("k2_extinguisher_gate")
	m.player.global_position = Vector3(9.0, 0.9, -5.0)
	m.player.rotation = Vector3(0, 0.6, 0)
	root.get_node("World").door_unlocked = true
	await _shot("k3_toolbox_pa")
	th.bomb_defused = true
	tl.advance(75.0)
	m.player.global_position = Vector3(-8.0, 0.9, -3.0)
	m.player.rotation = Vector3(0, -0.6, 0)
	await _shot("k4_knife")
	quit()
