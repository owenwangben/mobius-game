extends SceneTree
## Platform + train shots at several loop times. godot --path . -s res://tests/screenshot_platform.gd
func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/%s.png" % name)

func _run() -> void:
	var gs := root.get_node("GameState")
	var tl := root.get_node("TimeLoop")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	gs.new_game()
	await process_frame
	# standing in the gate looking west onto the platform
	m.player.global_position = Vector3(-5.2, 0.9, -7.4)
	m.player.rotation = Vector3(0, PI / 2.0, 0)
	tl.elapsed = 6.0
	await _shot("p1_arriving")
	tl.elapsed = 60.0
	await _shot("p2_stopped")
	m.player.global_position = Vector3(-8.0, 0.9, -7.4)
	m.player.rotation = Vector3(0, PI / 2.0, 0)
	await _shot("p3_platform_edge")
	m.player.global_position = Vector3(-7.0, 0.9, -1.5)
	m.player.rotation = Vector3(0, PI, 0)
	await _shot("p4_platform_north")
	tl.elapsed = 178.0
	await _shot("p5_departing")
	quit()
