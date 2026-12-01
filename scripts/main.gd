extends Node3D
## Scene assembly: level, player, NPCs, HUD. Game rules live in the autoloads.

const LevelBuilder := preload("res://scripts/world/level_builder.gd")
const PlayerScript := preload("res://scripts/player/player.gd")
const InteractionScript := preload("res://scripts/player/interaction.gd")
const NpcActor := preload("res://scripts/npc/npc_actor.gd")
const NpcVisual := preload("res://scripts/npc/npc_visual.gd")
const IncidentFx := preload("res://scripts/world/incident_fx.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Train := preload("res://scripts/world/train.gd")
const Passenger := preload("res://scripts/npc/passenger.gd")
const KillerActor := preload("res://scripts/npc/killer_actor.gd")
const FilmLook := preload("res://scripts/world/film_look.gd")

var player: CharacterBody3D
var interaction: RayCast3D
var hud: CanvasLayer
var refs := {}
var fx: Node
var _highlighted: Node3D
var _highlight_mat: StandardMaterial3D
var _first_update := true


func _ready() -> void:
	DisplayServer.window_move_to_foreground()  # make sure the keyboard goes to the game
	refs = LevelBuilder.new().build(self)
	_spawn_npc("guard", NpcActor.GUARD_POST, 1.6, "老吳", "警衛")
	_spawn_npc("visitor", NpcActor.VISITOR_START, 2.0, "陳先生", "訪客")
	_spawn_station_life()
	var killer := StaticBody3D.new()
	killer.set_script(KillerActor)
	killer.name = "Npc_killer"
	add_child(killer)
	_spawn_player()
	add_child(FilmLook.new())
	if not OS.has_feature("mobile"):
		add_child(FilmLook.make_dust())
	hud = Hud.new()
	add_child(hud)
	hud.bind(interaction)
	interaction.target_changed.connect(_on_target_changed)
	fx = IncidentFx.new()
	add_child(fx)
	fx.setup(refs["lights"], refs["alarm_light"])
	hud.bind_fx(fx)
	World.changed.connect(_on_world_changed)
	Threat.changed.connect(_on_threat_changed)
	TimeLoop.loop_reset.connect(func(_n): player.respawn())
	_on_world_changed()
	_debug_spawn()


func _process(delta: float) -> void:
	_sync_bag()
	_diag(delta)
	if _highlight_mat != null:
		_highlight_mat.albedo_color.a = 0.16 + 0.1 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006))


## The train and the passengers on the platform (presentation only, driven by loop time).
## Debug builds only: user://spawn.txt = "x,z,yaw_degrees,loop_seconds" puts the player somewhere and
## sets the loop clock, so device tests can reach the platform without steering blind.
func _debug_spawn() -> void:
	if not OS.has_feature("debug") or not FileAccess.file_exists("user://spawn.txt"):
		return
	var parts := FileAccess.get_file_as_string("user://spawn.txt").strip_edges().split(",")
	if parts.size() < 4:
		return
	# applied right after the new game starts (it respawns the player and zeroes the clock)
	TimeLoop.loop_reset.connect(func(_n):
		player.global_position = Vector3(float(parts[0]), 0.9, float(parts[1]))
		player.rotation = Vector3(0, deg_to_rad(float(parts[2])), 0)
		TimeLoop.elapsed = float(parts[3]), CONNECT_ONE_SHOT)


func _spawn_station_life() -> void:
	var train := Node3D.new()
	train.set_script(Train)
	train.name = "Train"
	add_child(train)
	var plans: Array = Passenger.plans()
	var yaws := [0.0, 0.0, 1.57, 1.57, -1.57, -1.57]
	for i in plans.size():
		if OS.has_feature("mobile") and i in [0, 1]:
			continue  # fewer skinned figures on phones
		var p := Node3D.new()
		p.set_script(Passenger)
		p.name = "Passenger%d" % i
		add_child(p)
		p.setup(i, plans[i], yaws[i])


## The bag is on the bench until he picks it up, then rides on his back.
func _sync_bag() -> void:
	var bag := refs["bag"] as StaticBody3D
	var on_bench := Threat.bag_on_bench()
	bag.visible = Threat.present()
	bag.collision_layer = 1 if on_bench else 0
	bag.position = Threat.bag_position()
	World.interactable_pos["bag"] = bag.position


func _on_threat_changed() -> void:
	var model: Node3D = refs.get("extinguisher_model")
	if model != null:
		model.visible = not Threat.has_extinguisher
	var ext := refs["extinguisher"] as StaticBody3D
	ext.collision_layer = 0 if Threat.has_extinguisher else 1


func _spawn_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.set_script(PlayerScript)
	player.collision_layer = 0
	player.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.7
	shape.shape = cap
	player.add_child(shape)
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 0.7, 0)
	player.add_child(head)
	var cam := Camera3D.new()
	cam.current = true
	cam.fov = 75.0
	cam.near = 0.05
	head.add_child(cam)
	interaction = RayCast3D.new()
	interaction.set_script(InteractionScript)
	head.add_child(interaction)
	player.spawn_transform = refs["spawn"]
	add_child(player)
	player.global_transform = refs["spawn"]


func _spawn_npc(id: String, pos: Vector3, move_speed: float, display_name: String, role: String) -> void:
	var npc := StaticBody3D.new()
	npc.set_script(NpcActor)
	npc.name = "Npc_" + id
	var visual := Node3D.new()
	visual.set_script(NpcVisual)
	visual.name = "Visual"
	npc.add_child(visual)
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	npc.add_child(shape)
	add_child(npc)
	visual.setup(id, display_name, role)
	npc.visual = visual
	npc.setup(id, pos, move_speed)


func _on_world_changed() -> void:
	var door: StaticBody3D = refs["door"]
	door.visible = not World.door_unlocked
	door.collision_layer = 0 if World.door_unlocked else 1
	# backup breaker: lever and lamp go from amber to green
	var restored := World.backup_restored
	var lever := refs["interactables"]["backup_switch"] as StaticBody3D
	var lever_mat := StandardMaterial3D.new()
	lever_mat.albedo_color = Color(0.2, 0.85, 0.35) if restored else Color(0.9, 0.6, 0.1)
	lever_mat.roughness = 0.4
	((lever.get_child(0) as MeshInstance3D).mesh as BoxMesh).material = lever_mat
	var lamp := get_node_or_null("BackupLamp") as StaticBody3D
	if lamp != null:
		var lamp_mat := StandardMaterial3D.new()
		lamp_mat.albedo_color = Color(0.2, 0.9, 0.35) if restored else Color(0.9, 0.5, 0.1)
		lamp_mat.emission_enabled = true
		lamp_mat.emission = lamp_mat.albedo_color
		lamp_mat.emission_energy_multiplier = 1.6
		((lamp.get_child(0) as MeshInstance3D).mesh as BoxMesh).material = lamp_mat
	# locker door swings open on its hinge
	var hinge: Node3D = refs["locker_pivot"]
	var angle := -100.0 if World.locker_open else 0.0
	if _first_update:
		hinge.rotation_degrees.y = angle
	else:
		create_tween().tween_property(hinge, "rotation_degrees:y", angle, 0.35)
	_first_update = false


## Highlights whatever the crosshair can use right now (gold pulse over its meshes).
func _on_target_changed(id: String, _prompt: String) -> void:
	_set_highlight(null)
	if id == "":
		return
	var node: Node3D = refs["interactables"].get(id)
	if node == null and id.begins_with("npc_"):
		node = get_node_or_null("Npc_" + id.substr(4)) as Node3D
		if node == null:
			node = get_node_or_null("Passenger" + id.substr(5)) as Node3D
	_set_highlight(node)


func _set_highlight(node: Node3D) -> void:
	if _highlighted != null and is_instance_valid(_highlighted):
		for mi in _highlighted.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_overlay = null
	_highlighted = node
	_highlight_mat = null
	if node == null:
		return
	_highlight_mat = StandardMaterial3D.new()
	_highlight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight_mat.albedo_color = Color(1.0, 0.85, 0.35, 0.2)
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).visible:
			(mi as MeshInstance3D).material_overlay = _highlight_mat


# Frame-time diagnostics (visible in `adb logcat -s godot`): worst frame per 2 s.
var _diag_max := 0.0
var _diag_acc := 0.0


func _diag(delta: float) -> void:
	_diag_max = maxf(_diag_max, delta)
	_diag_acc += delta
	if _diag_acc >= 2.0:
		print("DIAG worst_frame_ms=%d phase=%d t=%.1f" % [int(_diag_max * 1000.0), GameState.phase, TimeLoop.elapsed])
		_diag_max = 0.0
		_diag_acc = 0.0
