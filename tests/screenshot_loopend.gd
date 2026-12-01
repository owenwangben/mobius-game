extends SceneTree
## Loop-end popup with a long clue list; prints whether the button is on screen.
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var gs := root.get_node("GameState")
	var tl := root.get_node("TimeLoop")
	var cl := root.get_node("Clues")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	gs.new_game()
	await process_frame
	for id in cl.DEFS:
		cl.add(id)
	tl.skip_to_end()
	for i in 6:
		await process_frame
	var hud: Node = m.hud
	var btn: Button = hud._loop_end.find_children("*", "Button", true, false)[0]
	var vp := root.get_visible_rect().size
	print("BUTTON rect ", btn.get_global_rect(), " viewport ", vp, " on_screen ", btn.get_global_rect().end.y <= vp.y)
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/q1_loopend_long.png")
	quit()
