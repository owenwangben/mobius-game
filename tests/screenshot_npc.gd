extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _shot(name: String) -> void:
	for i in 5:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/%s.png" % name)
func _run() -> void:
	var gs := root.get_node("GameState")
	var tl := root.get_node("TimeLoop")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	gs.new_game()
	await process_frame
	tl.advance(70.0)
	m.player.global_position = Vector3(-5.4, 0.9, -6.2)
	m.player.rotation = Vector3(0, PI * 0.5, 0)
	await _shot("n3_women_platform")
	m.player.global_position = Vector3(-6.0, 0.9, -10.0)
	m.player.rotation = Vector3(0, PI * 0.5 + 0.5, 0)
	await _shot("n4_women_platform2")
	quit()
