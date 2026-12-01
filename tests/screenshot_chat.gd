extends SceneTree
## Renders the chat panel with a short conversation (needs a GPU, not --headless).
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var gs := root.get_node("GameState")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	gs.new_game()
	await process_frame
	m.player.global_position = Vector3(-3.0, 0.9, -7.5)
	await physics_frame
	await physics_frame
	root.get_node("Controls").chat_pressed.emit()
	for line in ["帳本在哪？", "拉警報", "你是誰？"]:
		m.hud._chat_input.text = line
		await m.hud._send()
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/7_chat.png")
	quit()
