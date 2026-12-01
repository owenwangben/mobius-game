extends SceneTree
## Shows the converted women side by side in Idle / Walk / Run.
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.1, 5.2)
	root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 20, 0)
	root.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.25, 0.27, 0.3)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment = e
	root.add_child(env)
	var names := ["Casual", "Formal", "Punk", "Suit", "Worker"]
	var anims := ["Idle", "Walk", "Run", "Walk", "Idle"]
	var i := 0
	var players := []
	for n in names:
		var inst: Node3D = (load("res://assets/characters/women/%s.gltf" % n) as PackedScene).instantiate()
		inst.position = Vector3(-4.0 + i * 2.0, 0, 0)
		root.add_child(inst)
		var ap: AnimationPlayer = inst.find_children("*", "AnimationPlayer", true, false)[0]
		print("ANIMS ", n, " ", ap.get_animation_list())
		ap.get_animation(anims[i]).loop_mode = Animation.LOOP_LINEAR
		ap.play(anims[i])
		players.append(ap)
		var aabb := AABB()
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			aabb = aabb.merge((mi as MeshInstance3D).get_aabb())
		print("SIZE ", n, " ", aabb.size)
		i += 1
	for k in 20:
		await process_frame
	players[1].seek(0.25, true)
	players[2].seek(0.15, true)
	players[3].seek(0.75, true)
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://docs/screens/w1_women.png")
	quit()
