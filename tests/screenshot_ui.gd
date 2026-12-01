extends SceneTree
## UI/visual audit: renders the main screens in a window (needs a GPU, not --headless).
var m: Node3D

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/ui_audit/%s.png" % name)

## Stand at pos, look along yaw (degrees, 0 = north/-z, 90 = west, -90 = east), pitch in degrees.
func _look(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	m.player.global_position = pos
	m.player.rotation = Vector3(0, deg_to_rad(yaw), 0)
	m.player.head.rotation = Vector3(deg_to_rad(pitch), 0, 0)

func _run() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var gs := root.get_node("GameState")
	var wd := root.get_node("World")
	var cl := root.get_node("Clues")
	var ev := root.get_node("Events")
	m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await _shot("1_menu")
	gs.new_game()
	_look(Vector3(0, 0.9, 5.2), 0)
	await _shot("2_start_corridor")
	_look(Vector3(0, 0.9, 0.8), 0)
	await _shot("3_hall_from_entrance")
	_look(Vector3(-2.0, 0.9, -6.0), 0)
	await _shot("4_ledger_alarm")
	ev.activate("ledger")
	await _shot("5_reading_modal")
	gs.phase = gs.Phase.PLAYING
	_look(Vector3(0, 0.9, -7.8), 0)
	await _shot("6_ledger_prompt")
	_look(Vector3(-2.5, 0.9, -4.0), 90)
	await _shot("7_lockers")
	wd.door_unlocked = true
	wd.changed.emit()
	_look(Vector3(3.5, 0.9, -5.0), -90)
	await _shot("8_door_from_hall")
	_look(Vector3(8.0, 0.9, -4.5), -20)
	await _shot("9_control_room")
	_look(Vector3(9.5, 0.9, -4.5), -90)
	await _shot("10_breaker_panel")
	for c in ["ledger", "incident_time", "locker_code", "order_sheet", "torn_photo"]:
		cl.add(c)
	gs.phase = gs.Phase.JOURNAL
	await _shot("11_journal")
	gs.phase = gs.Phase.PAUSED
	await _shot("12_pause")
	quit()
