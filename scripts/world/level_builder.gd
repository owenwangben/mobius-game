extends RefCounted
## Builds the station: PBR-textured shell, props from CC0 assets (see docs/ASSETS.md),
## signage, wall clocks and lights. Collision stays on simple boxes.
## Layout (top view, +z is south):  corridor (x -1.5..1.5, z 0..6) leads north
## into the main hall (x -6..6, z -10..0); the control room (x 6..12, z -8..-2)
## hangs off the hall's east wall behind a lockable security door at z=-5.

const WALL_H := 3.2
const T := 0.2
const TEX := "res://assets/textures/%s/%s_%s_1k.jpg"
const MODEL := "res://assets/models/%s/%s_1k.gltf"
const WallClock := preload("res://scripts/world/wall_clock.gd")

var _mats := {}
var _lights: Array = []
var _interactables := {}


## Returns {door, locker_pivot, alarm_light, spawn, interactables, lights, clocks}.
func build(root: Node3D) -> Dictionary:
	_environment(root)
	_shell(root)
	_trim(root)
	_decor(root)
	var refs := {}
	refs["door"] = _security_door(root)
	refs["locker_pivot"] = _locker_bank(root)
	_ledger_board(root)
	refs["alarm_light"] = _alarm(root)
	_door_panel(root)
	_terminal_desk(root)
	_breaker_panel(root)
	refs["clocks"] = _clocks(root)
	_platform(root)
	_threat_props(root, refs)
	_ceiling_lights(root)
	refs["spawn"] = Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 5))
	refs["interactables"] = _interactables
	refs["lights"] = _lights
	return refs


# --- materials -------------------------------------------------------------------

func _mat(color: Color, emissive := false, rough := 0.9) -> StandardMaterial3D:
	var key := "%s%s%s" % [color.to_html(), emissive, rough]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		if emissive:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 0.8
		_mats[key] = m
	return _mats[key]


## PBR material from a Poly Haven texture set, world-triplanar so one texture runs
## seamlessly across every box regardless of its size. `per_meter` = repeats per metre.
func _pbr(tex: String, per_meter: float, tint := Color.WHITE, normal_scale := 1.0) -> StandardMaterial3D:
	var key := "pbr_%s_%s_%s_%s" % [tex, per_meter, tint.to_html(), normal_scale]
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load(TEX % [tex, tex, "diff"])
		m.normal_enabled = true
		m.normal_texture = load(TEX % [tex, tex, "nor_gl"])
		m.roughness_texture = load(TEX % [tex, tex, "rough"])
		m.roughness = 1.0
		m.normal_scale = normal_scale
		m.albedo_color = tint
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * per_meter
		_mats[key] = m
	return _mats[key]


func _plaster() -> StandardMaterial3D:
	return _pbr("beige_wall_001", 0.45, Color(0.82, 0.88, 0.92))


func _floor_mat() -> StandardMaterial3D:
	return _pbr("concrete_floor_worn_001", 0.4, Color(0.78, 0.8, 0.85))


func _ceiling_mat() -> StandardMaterial3D:
	return _pbr("ceiling_interior", 0.22, Color(0.62, 0.64, 0.68), 0.25)


func _metal(tint := Color(0.62, 0.68, 0.7)) -> StandardMaterial3D:
	return _pbr("blue_metal_plate", 0.8, tint)


# --- primitives --------------------------------------------------------------------

func _box_m(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, material: Material,
		collide := true) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = material
	mesh.mesh = bm
	body.add_child(mesh)
	if collide:
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		body.add_child(shape)
	else:
		body.collision_layer = 0
	parent.add_child(body)
	return body


func _box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, color: Color,
		emissive := false, collide := true) -> StaticBody3D:
	return _box_m(parent, node_name, pos, size, _mat(color, emissive), collide)


## A visual-only box (no collision) attached to `parent`.
func _deco(parent: Node3D, pos: Vector3, size: Vector3, material: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = material
	mesh.mesh = bm
	mesh.position = pos
	mesh.rotation_degrees = rot_deg
	parent.add_child(mesh)
	return mesh


func _interactable_body(parent: Node3D, id: String, pos: Vector3, hit_size: Vector3, visible_mesh: Material = null) -> StaticBody3D:
	var body := _box_m(parent, id, pos, hit_size, visible_mesh if visible_mesh != null else _mat(Color.WHITE), true)
	if visible_mesh == null:
		(body.get_child(0) as MeshInstance3D).visible = false
	body.set_meta("interact_id", id)
	World.interactable_pos[id] = pos
	_interactables[id] = body
	return body


func _model(parent: Node3D, model: String, pos: Vector3, rot_deg := Vector3.ZERO, scl := 1.0) -> Node3D:
	var ps: PackedScene = load(MODEL % [model, model])
	var inst: Node3D = ps.instantiate()
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = Vector3.ONE * scl
	parent.add_child(inst)
	return inst


## Keeps only one named mesh of a multi-part glTF (e.g. one fixture of seven).
func _model_part(parent: Node3D, model: String, part: String, pos: Vector3, rot_deg := Vector3.ZERO, scl := 1.0) -> Node3D:
	var inst := _model(parent, model, pos, rot_deg, scl)
	for c in inst.get_children():
		if c.name != part:
			c.queue_free()
	return inst


func _sign(parent: Node3D, text: String, pos: Vector3, yaw_deg: float, size := 0.0035, color := Color(0.92, 0.94, 0.98)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = size
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.modulate = color
	l.shaded = false
	l.position = pos
	l.rotation_degrees = Vector3(0, yaw_deg, 0)
	parent.add_child(l)
	return l


# --- environment, shell and trim -----------------------------------------------------

func _environment(root: Node3D) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.40, 0.46)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# grade: less saturated, a bit more contrast, thin haze for depth
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.72
	env.adjustment_contrast = 1.12
	env.adjustment_brightness = 0.95
	env.fog_enabled = true
	env.fog_light_color = Color(0.16, 0.18, 0.21)
	env.fog_density = 0.035
	if not OS.has_feature("mobile"):
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_bloom = 0.05
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)


func _shell(root: Node3D) -> void:
	var wall := _plaster()
	var floor_m := _floor_mat()
	var ceil_m := _ceiling_mat()
	_box_m(root, "FloorHall", Vector3(0, -0.05, -5), Vector3(12, 0.1, 10), floor_m)
	_box_m(root, "FloorCorridor", Vector3(0, -0.05, 3), Vector3(3, 0.1, 6), floor_m)
	_box_m(root, "FloorControl", Vector3(9, -0.05, -5), Vector3(6, 0.1, 6), _pbr("concrete_floor_worn_001", 0.4, Color(0.5, 0.58, 0.62)))
	_box_m(root, "CeilHall", Vector3(0, WALL_H + 0.05, -5), Vector3(12.4, 0.1, 10.4), ceil_m, false)
	_box_m(root, "CeilCorridor", Vector3(0, WALL_H + 0.05, 3), Vector3(3.2, 0.1, 6), ceil_m, false)
	_box_m(root, "CeilControl", Vector3(9, WALL_H + 0.05, -5), Vector3(6.2, 0.1, 6.2), ceil_m, false)
	var ctrl_wall := _pbr("beige_wall_001", 0.45, Color(0.72, 0.86, 0.9))
	# main hall walls
	_wall(root, "HallNorth", Vector2(0, -10), Vector2(12.4, T), wall)
	# west wall with a 2.6 m gate (z -8.7..-6.1) onto the platform
	_wall(root, "HallWestN", Vector2(-6, -9.35), Vector2(T, 1.3), wall)
	_wall(root, "HallWestS", Vector2(-6, -3.05), Vector2(T, 6.1), wall)
	_wall(root, "HallSouthW", Vector2(-3.75, 0), Vector2(4.5, T), wall)
	_wall(root, "HallSouthE", Vector2(3.75, 0), Vector2(4.5, T), wall)
	_wall(root, "HallEastN", Vector2(6, -7.9), Vector2(T, 4.2), wall)
	_wall(root, "HallEastS", Vector2(6, -2.1), Vector2(T, 4.2), wall)
	# corridor
	_wall(root, "CorridorW", Vector2(-1.5, 3), Vector2(T, 6), wall)
	_wall(root, "CorridorE", Vector2(1.5, 3), Vector2(T, 6), wall)
	_wall(root, "CorridorEnd", Vector2(0, 6), Vector2(3.2, T), wall)
	# control room
	_wall(root, "ControlNorth", Vector2(9, -8), Vector2(6.2, T), ctrl_wall)
	_wall(root, "ControlSouth", Vector2(9, -2), Vector2(6.2, T), ctrl_wall)
	_wall(root, "ControlEast", Vector2(12, -5), Vector2(T, 6.2), ctrl_wall)


func _wall(root: Node3D, node_name: String, xz: Vector2, size_xz: Vector2, material: Material) -> void:
	_box_m(root, node_name, Vector3(xz.x, WALL_H / 2.0, xz.y), Vector3(size_xz.x, WALL_H, size_xz.y), material)


## Baseboards and a darker lower wall band so the rooms read as built spaces.
func _trim(root: Node3D) -> void:
	var base := _mat(Color(0.16, 0.17, 0.19), false, 0.6)
	var band := _pbr("beige_wall_001", 0.45, Color(0.3, 0.4, 0.44))
	var trim := Node3D.new()
	trim.name = "Trim"
	root.add_child(trim)
	# [center x, center z, length x, length z]
	var faces := [
		[0.0, -9.89, 12.0, 0.0], [-5.89, -9.35, 0.0, 1.3], [-5.89, -3.05, 0.0, 6.1], [5.89, -7.9, 0.0, 4.2], [5.89, -2.1, 0.0, 4.2],
		[-3.75, -0.11, 4.5, 0.0], [3.75, -0.11, 4.5, 0.0],
		[-1.39, 3.0, 0.0, 6.0], [1.39, 3.0, 0.0, 6.0],
		[9.0, -7.89, 6.0, 0.0], [9.0, -2.11, 6.0, 0.0], [11.89, -5.0, 0.0, 6.0],
	]
	for f in faces:
		var sx: float = f[2] if f[2] > 0.0 else 0.04
		var sz: float = f[3] if f[3] > 0.0 else 0.04
		_deco(trim, Vector3(f[0], 0.07, f[1]), Vector3(sx + (0.02 if f[2] == 0.0 else 0.0), 0.14, sz + (0.02 if f[3] == 0.0 else 0.0)), base)
		_deco(trim, Vector3(f[0], 0.66, f[1]), Vector3(sx, 1.04, sz), band)


func _decor(root: Node3D) -> void:
	var concrete := _pbr("concrete_floor_worn_001", 0.5, Color(0.7, 0.72, 0.76))
	for p in [Vector3(-2.5, 1.6, -3), Vector3(2.5, 1.6, -7)]:
		var pillar := _box_m(root, "Pillar", p, Vector3(0.5, 3.2, 0.5), concrete)
		_deco(pillar, Vector3(0, -1.5, 0), Vector3(0.66, 0.2, 0.66), _mat(Color(0.2, 0.21, 0.23)))
		_deco(pillar, Vector3(0, 1.45, 0), Vector3(0.6, 0.3, 0.6), _mat(Color(0.3, 0.31, 0.34)))
	# waiting benches (two end to end), real model on a simple collision box
	for p in [Vector3(-3.1, 0.25, -9.45), Vector3(-1.9, 0.25, -9.45), Vector3(2.6, 0.25, -2.5), Vector3(3.8, 0.25, -2.5)]:
		var b := _box(root, "Bench", p, Vector3(1.16, 0.5, 0.5), Color.WHITE)
		(b.get_child(0) as MeshInstance3D).visible = false
		_model(b, "painted_wooden_bench", Vector3(0, -0.25, 0), Vector3(0, 0, 0))
	for p in [[Vector3(5.62, 0.0, -1.0), 90.0], [Vector3(-5.6, 0.0, -9.5), -90.0]]:
		var e := _model(root, "korean_fire_extinguisher_01", p[0], Vector3(0, p[1], 0), 1.0)
		e.name = "Extinguisher"
	var bin := _box(root, "Bin", Vector3(-5.3, 0.45, -1.0), Vector3(0.6, 0.9, 0.55), Color.WHITE)
	(bin.get_child(0) as MeshInstance3D).visible = false
	_model(bin, "metal_trash_can", Vector3(0, -0.45, 0))
	var bin2 := _box(root, "Bin", Vector3(8.0, 0.45, -2.6), Vector3(0.6, 0.9, 0.55), Color.WHITE)
	(bin2.get_child(0) as MeshInstance3D).visible = false
	_model(bin2, "metal_trash_can", Vector3(0, -0.45, 0))
	# exit sign at the far end of the corridor
	_sign(root, "出口", Vector3(0, 2.55, 5.87), 180.0, 0.005, Color(0.5, 1, 0.6))
	_sign(root, "候車大廳", Vector3(0, 2.75, -0.09), 0.0, 0.005, Color(0.95, 0.95, 0.9))


# --- platform ----------------------------------------------------------------------------

const PLAT_X0 := -16.2
const PLAT_Z0 := -14.5
const PLAT_Z1 := 3.0
const EDGE_X := -10.4

## West of the hall: a platform (x -10.4..-6), a track bed with rails, a tunnel mouth at each
## end (the train comes in from the south and leaves to the north) and platform lighting.
func _platform(root: Node3D) -> void:
	var plat := Node3D.new()
	plat.name = "Platform"
	root.add_child(plat)
	var wall := _plaster()
	var conc := _floor_mat()
	var len_z := PLAT_Z1 - PLAT_Z0
	var cz := (PLAT_Z0 + PLAT_Z1) / 2.0
	_box_m(plat, "PlatformFloor", Vector3((EDGE_X - 6.0) / 2.0, -0.05, cz), Vector3(-6.0 - EDGE_X, 0.1, len_z), conc)
	_box_m(plat, "TrackBed", Vector3((PLAT_X0 + EDGE_X) / 2.0, -0.95, cz), Vector3(EDGE_X - PLAT_X0, 0.1, len_z), _mat(Color(0.06, 0.06, 0.07), false, 1.0))
	_box_m(plat, "PlatformCeil", Vector3((PLAT_X0 - 6.0) / 2.0, WALL_H + 0.05, cz), Vector3(-6.0 - PLAT_X0, 0.1, len_z), _ceiling_mat(), false)
	# walls; each end wall has a tunnel opening over the track (x -14..-10.6)
	_wall(plat, "PlatWest", Vector2(PLAT_X0, cz), Vector2(T, len_z), wall)
	for zz in [PLAT_Z0, PLAT_Z1]:
		_wall(plat, "PlatEndW", Vector2((PLAT_X0 + -14.0) / 2.0, zz), Vector2(-14.0 - PLAT_X0, T), wall)
		_wall(plat, "PlatEndE", Vector2((-10.6 - 6.0) / 2.0, zz), Vector2(-6.0 + 10.6, T), wall)
		_box_m(plat, "TunnelLintel", Vector3(-12.3, 3.0, zz), Vector3(3.4, 0.4, T), wall)
	# platform lining on the hall side (north and south of the gate) is the hall's own wall;
	# a low invisible barrier keeps the player off the track
	var barrier := _box(plat, "EdgeBarrier", Vector3(EDGE_X - 0.05, 0.8, cz), Vector3(0.1, 1.6, len_z), Color.WHITE)
	(barrier.get_child(0) as MeshInstance3D).visible = false
	# rails and sleepers
	var steel := _mat(Color(0.34, 0.35, 0.38), false, 0.4)
	for rx in [-11.5, -12.9]:
		_deco(plat, Vector3(rx, -0.82, cz), Vector3(0.08, 0.12, len_z), steel)
	var wood := _mat(Color(0.12, 0.09, 0.07), false, 0.9)
	var sz := PLAT_Z0 + 0.5
	while sz < PLAT_Z1:
		_deco(plat, Vector3(-12.2, -0.88, sz), Vector3(2.4, 0.1, 0.22), wood)
		sz += 0.7
	# yellow safety line and tactile strip
	_deco(plat, Vector3(EDGE_X + 0.45, 0.006, cz), Vector3(0.1, 0.012, len_z), _mat(Color(0.85, 0.7, 0.1), false, 0.7))
	_deco(plat, Vector3(EDGE_X + 0.15, 0.006, cz), Vector3(0.3, 0.012, len_z), _mat(Color(0.35, 0.34, 0.3), false, 0.9))
	# the gate frame and signs
	var frame := _mat(Color(0.12, 0.13, 0.15), false, 0.5)
	_deco(plat, Vector3(-5.9, 1.2, -8.75), Vector3(0.3, 2.4, 0.12), frame)
	_deco(plat, Vector3(-5.9, 1.2, -6.05), Vector3(0.3, 2.4, 0.12), frame)
	_deco(plat, Vector3(-5.9, 2.34, -7.4), Vector3(0.3, 0.12, 2.8), frame)
	_sign(plat, "月台", Vector3(-5.78, 2.7, -7.4), 90.0, 0.005, Color(0.95, 0.95, 0.9))
	var board := _deco(plat, Vector3(-5.8, 2.1, -7.4), Vector3(0.06, 0.42, 1.7), _mat(Color(0.03, 0.03, 0.035), false, 0.4))
	board.name = "DepartureBoard"
	_sign(plat, "23:17 發車", Vector3(-5.76, 2.1, -7.4), 90.0, 0.0042, Color(1.0, 0.45, 0.2))
	_sign(plat, "第 1 月台", Vector3(-9.0, 2.7, PLAT_Z0 + 0.15), 0.0, 0.006, Color(0.95, 0.95, 0.9))
	_sign(plat, "第 1 月台", Vector3(-9.0, 2.7, PLAT_Z1 - 0.15), 180.0, 0.006, Color(0.95, 0.95, 0.9))
	# benches against the platform's back, facing the track
	for p in [Vector3(-6.45, 0.25, -12.4), Vector3(-6.45, 0.25, -1.9)]:
		var b := _box(plat, "PlatformBench", p, Vector3(0.5, 0.5, 1.16), Color.WHITE)
		(b.get_child(0) as MeshInstance3D).visible = false
		_model(b, "painted_wooden_bench", Vector3(0, -0.25, 0), Vector3(0, 90, 0))
	# lighting: cool white over the platform, a dimmer wash over the track
	# phones keep to two platform lights and one track light (fewer lights per surface)
	var plat_z := [-9.0, -1.5] if OS.has_feature("mobile") else [-12.0, -7.5, -3.0, 1.0]
	for z in plat_z:
		var l := OmniLight3D.new()
		l.position = Vector3(-8.2, 2.95, z)
		l.omni_range = 7.0
		l.light_energy = 0.8
		l.light_color = Color(0.88, 0.95, 1.0)
		l.set_meta("base_energy", 0.8)
		plat.add_child(l)
		_lights.append(l)
		_deco(plat, Vector3(-8.2, 3.12, z), Vector3(0.2, 0.05, 1.2), _mat(Color(0.9, 0.95, 1.0), true))
	for z in ([-5.0] if OS.has_feature("mobile") else [-9.0, -1.0]):
		var l2 := OmniLight3D.new()
		l2.position = Vector3(-12.2, 2.8, z)
		l2.omni_range = 7.0
		l2.light_energy = 0.4
		l2.light_color = Color(0.7, 0.8, 1.0)
		l2.set_meta("base_energy", 0.4)
		plat.add_child(l2)
		_lights.append(l2)


# --- threat props: bag, tools, PA, extinguisher ----------------------------------------------

## The killer's backpack (moved by main.gd as he carries it), the tool box and the PA
## microphone in the control room, and the hall extinguisher as something to pick up.
func _threat_props(root: Node3D, refs: Dictionary) -> void:
	var black := _mat(Color(0.15, 0.18, 0.25), false, 0.9)  # an ordinary navy backpack
	var bag := _interactable_body(root, "bag", Threat.BAG_POS, Vector3(0.45, 0.55, 0.3), black)
	_deco(bag, Vector3(0, 0.0, 0.16), Vector3(0.3, 0.3, 0.04), _mat(Color(0.2, 0.24, 0.32), false, 0.8))
	_deco(bag, Vector3(0.12, 0.05, 0.0), Vector3(0.04, 0.5, 0.32), _mat(Color(0.12, 0.12, 0.14), false, 0.8))
	_deco(bag, Vector3(0, 0.3, 0.0), Vector3(0.2, 0.04, 0.04), _mat(Color(0.12, 0.12, 0.14), false, 0.8))
	refs["bag"] = bag
	# tool box on the control-room floor
	var tb := _interactable_body(root, "toolbox", Vector3(7.3, 0.2, -7.55), Vector3(0.55, 0.4, 0.3), _mat(Color(0.7, 0.12, 0.1), false, 0.5))
	_deco(tb, Vector3(0, 0.24, 0), Vector3(0.3, 0.05, 0.05), _mat(Color(0.2, 0.2, 0.22), false, 0.4))
	_sign(root, "工具箱", Vector3(7.3, 0.7, -7.55), 0.0, 0.0028, Color(1, 0.7, 0.55))
	# PA microphone on the desk
	var mic := _interactable_body(root, "pa_mic", Vector3(9.7, 0.88, -7.2), Vector3(0.14, 0.14, 0.14), _mat(Color(0.12, 0.12, 0.14), false, 0.4))
	_deco(mic, Vector3(0, 0.12, 0), Vector3(0.03, 0.14, 0.03), _mat(Color(0.7, 0.7, 0.72), false, 0.3))
	_deco(mic, Vector3(0, 0.22, 0), Vector3(0.07, 0.07, 0.07), _mat(Color(0.2, 0.2, 0.22), false, 0.5))
	_sign(root, "廣播", Vector3(9.7, 1.5, -7.2), 0.0, 0.003, Color(0.7, 0.95, 1.0))
	# the hall's extinguisher by the platform gate becomes interactable
	var ext := _interactable_body(root, "extinguisher", Vector3(-5.5, 0.4, -9.5), Vector3(0.3, 0.8, 0.3))
	refs["extinguisher"] = ext
	for e in root.get_children():
		if e.name == "Extinguisher" and (e as Node3D).position.is_equal_approx(Vector3(-5.6, 0.0, -9.5)):
			refs["extinguisher_model"] = e
	_sign(root, "滅火器", Vector3(-5.5, 1.25, -9.5), 90.0, 0.0028, Color(1, 0.55, 0.5))


# --- interactables ----------------------------------------------------------------------

func _security_door(root: Node3D) -> StaticBody3D:
	var door := _box_m(root, "SecurityDoor", Vector3(6, 1.1, -5), Vector3(0.15, 2.2, 1.6), _metal(Color(0.55, 0.62, 0.6)))
	_deco(door, Vector3(-0.09, 0.0, 0.55), Vector3(0.04, 0.05, 0.3), _mat(Color(0.75, 0.75, 0.78), false, 0.3))
	_deco(door, Vector3(-0.085, 0.5, 0.0), Vector3(0.02, 0.45, 0.3), _mat(Color(0.1, 0.18, 0.25), true, 0.2))
	_deco(door, Vector3(-0.085, -0.95, 0.0), Vector3(0.02, 0.25, 1.5), _mat(Color(0.85, 0.7, 0.1), false, 0.6))
	# frame (stays when the door slides away)
	var frame := _mat(Color(0.12, 0.13, 0.15), false, 0.5)
	var fr := Node3D.new()
	root.add_child(fr)
	_deco(fr, Vector3(5.9, 1.2, -5.85), Vector3(0.3, 2.4, 0.12), frame)
	_deco(fr, Vector3(5.9, 1.2, -4.15), Vector3(0.3, 2.4, 0.12), frame)
	_deco(fr, Vector3(5.9, 2.34, -5.0), Vector3(0.3, 0.12, 1.8), frame)
	_sign(root, "控制室", Vector3(5.78, 2.65, -5.0), -90.0, 0.0045, Color(0.95, 0.85, 0.5))
	return door


func _locker_bank(root: Node3D) -> Node3D:
	var metal := _metal(Color(0.45, 0.55, 0.5))
	var dark := _mat(Color(0.05, 0.05, 0.06), false, 0.8)
	# two neighbouring lockers (decoration with collision) next to the interactive one
	for z in [-4.63, -3.37]:
		var l := _box_m(root, "LockerDecor", Vector3(-5.6, 1.0, z), Vector3(0.8, 2.0, 0.62), metal)
		_deco(l, Vector3(0.41, 0.0, 0.0), Vector3(0.02, 1.9, 0.02), dark)
		_deco(l, Vector3(0.41, 0.5, 0.0), Vector3(0.02, 0.5, 0.3), dark)
		_deco(l, Vector3(0.42, 0.0, 0.2), Vector3(0.03, 0.2, 0.04), _mat(Color(0.75, 0.75, 0.78), false, 0.3))
	var body := _interactable_body(root, "locker", Vector3(-5.6, 1.0, -4.0), Vector3(0.8, 2.0, 0.6), metal)
	World.interactable_pos["locker"] = body.position
	# the door swings on a hinge at the locker's southern edge
	var pivot := Node3D.new()
	pivot.name = "LockerHinge"
	pivot.position = Vector3(0.4, 0.0, 0.29)
	body.add_child(pivot)
	var door := _deco(pivot, Vector3(0.01, 0.0, -0.29), Vector3(0.025, 1.96, 0.58), metal)
	door.name = "LockerDoor"
	_deco(door, Vector3(0.02, 0.5, 0.0), Vector3(0.01, 0.5, 0.3), dark)
	_deco(door, Vector3(0.02, 0.05, 0.2), Vector3(0.02, 0.22, 0.04), _mat(Color(0.8, 0.8, 0.82), false, 0.25))
	_deco(door, Vector3(0.02, 0.2, 0.0), Vector3(0.012, 0.12, 0.2), _mat(Color(0.1, 0.3, 0.12), true, 0.4))
	_sign(body, "置物櫃", Vector3(0.43, 1.25, 0.0), 90.0, 0.0028)
	return pivot


func _ledger_board(root: Node3D) -> void:
	var wood := _mat(Color(0.22, 0.15, 0.09), false, 0.7)
	var board := _interactable_body(root, "ledger", Vector3(0, 1.8, -9.85), Vector3(3, 1.4, 0.1), wood)
	var paper := _mat(Color(0.88, 0.86, 0.78), false, 0.9)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2317
	for i in 7:
		var x := -1.15 + i * 0.39
		_deco(board, Vector3(x, 0.15 + rng.randf_range(-0.2, 0.2), 0.058), Vector3(0.3, 0.42, 0.006), paper, Vector3(0, 0, rng.randf_range(-4.0, 4.0)))
	_deco(board, Vector3(0, 0.62, 0.058), Vector3(2.6, 0.12, 0.01), _mat(Color(0.1, 0.1, 0.12), false, 0.6))
	_sign(board, "站務紀錄", Vector3(0, 0.62, 0.07), 0.0, 0.0034, Color(0.95, 0.88, 0.6))
	_model(board, "clipboard", Vector3(1.2, -0.25, 0.07), Vector3(90, 0, 0), 1.0)
	_model(root, "binder_notebook", Vector3(-1.2, 1.045, -9.72), Vector3(0, 12, 0), 1.2)
	_deco(root, Vector3(-1.2, 1.02, -9.75), Vector3(0.7, 0.04, 0.3), wood)


func _alarm(root: Node3D) -> OmniLight3D:
	var plate := _mat(Color(0.55, 0.05, 0.05), false, 0.5)
	var body := _interactable_body(root, "alarm", Vector3(3, 1.4, -9.85), Vector3(0.3, 0.4, 0.15), plate)
	var mesh := body.get_child(0) as MeshInstance3D
	(mesh.mesh as BoxMesh).size = Vector3(0.26, 0.36, 0.04)
	mesh.position = Vector3(0, 0, -0.045)
	_model(body, "fire_alarm", Vector3(0, -0.02, 0.0), Vector3(0, 0, 0), 2.2)
	_sign(root, "火警", Vector3(3, 1.75, -9.87), 0.0, 0.003, Color(1, 0.4, 0.35))
	var l := OmniLight3D.new()
	l.position = Vector3(3, 2.6, -8)
	l.light_color = Color(1, 0.1, 0.1)
	l.omni_range = 9.0
	l.light_energy = 0.0
	root.add_child(l)
	return l


func _door_panel(root: Node3D) -> void:
	var body := _interactable_body(root, "door_panel", Vector3(5.85, 1.4, -3.6), Vector3(0.1, 0.4, 0.3), _metal(Color(0.5, 0.6, 0.7)))
	_deco(body, Vector3(-0.06, 0.08, 0.0), Vector3(0.02, 0.14, 0.2), _mat(Color(0.05, 0.12, 0.2), true, 0.2))
	_deco(body, Vector3(-0.06, -0.1, 0.0), Vector3(0.02, 0.1, 0.18), _mat(Color(0.1, 0.1, 0.12), false, 0.5))
	_deco(body, Vector3(-0.06, 0.17, 0.11), Vector3(0.02, 0.03, 0.03), _mat(Color(0.9, 0.2, 0.15), true))
	_sign(root, "保安門", Vector3(5.78, 1.75, -3.6), -90.0, 0.0028)


func _terminal_desk(root: Node3D) -> void:
	var desk := _box(root, "Desk", Vector3(10.5, 0.4, -7.1), Vector3(2.0, 0.8, 0.9), Color.WHITE)
	(desk.get_child(0) as MeshInstance3D).visible = false
	_model(desk, "metal_office_desk", Vector3(0, -0.4, 0.0), Vector3(0, 180, 0))
	var term := _interactable_body(root, "terminal", Vector3(10.5, 1.15, -7.45), Vector3(0.9, 0.55, 0.12))
	_model(term, "classic_laptop", Vector3(0, -0.34, 0.12), Vector3(0, 0, 0), 1.0)
	_sign(root, "監控終端", Vector3(10.5, 2.0, -7.88), 0.0, 0.0035, Color(0.6, 0.95, 0.85))


func _breaker_panel(root: Node3D) -> void:
	var metal := _metal(Color(0.5, 0.56, 0.6))
	var cabinet := _box_m(root, "BreakerCabinet", Vector3(11.82, 1.4, -4.5), Vector3(0.14, 1.1, 0.75), metal)
	_deco(cabinet, Vector3(-0.08, 0.0, 0.0), Vector3(0.02, 0.98, 0.65), _mat(Color(0.14, 0.15, 0.17), false, 0.5))
	var lever := _interactable_body(root, "backup_switch", Vector3(11.7, 1.3, -4.5), Vector3(0.12, 0.5, 0.14), _mat(Color(0.9, 0.6, 0.1), false, 0.4))
	var lamp := _box(root, "BackupLamp", Vector3(11.72, 1.78, -4.5), Vector3(0.05, 0.1, 0.1), Color(0.9, 0.5, 0.1), true, false)
	lamp.name = "BackupLamp"
	_sign(root, "備援電源", Vector3(11.72, 2.1, -4.5), -90.0, 0.0032, Color(1, 0.8, 0.45))
	lever.name = "backup_switch"


# --- clocks, signage and lights ---------------------------------------------------------

func _clocks(root: Node3D) -> Array:
	var out := []
	for spec in [[Vector3(-3.7, 2.55, -9.85), 0.0], [Vector3(11.84, 2.4, -6.3), -90.0]]:
		var clock := Node3D.new()
		clock.set_script(WallClock)
		clock.position = spec[0]
		clock.rotation_degrees = Vector3(0, spec[1], 0)
		root.add_child(clock)
		_deco(clock, Vector3(0, 0, -0.03), Vector3(1.5, 0.46, 0.06), _mat(Color(0.03, 0.03, 0.035), false, 0.4))
		out.append(clock)
	return out


func _ceiling_lights(root: Node3D) -> void:
	# [position, range, energy, shadow]
	var specs := [
		[Vector3(-3, 2.95, -3), 7.5, 0.9, false], [Vector3(3, 2.95, -3), 7.5, 0.9, false],
		[Vector3(-3, 2.95, -7.3), 7.5, 0.9, false], [Vector3(3, 2.95, -7.3), 7.5, 0.9, false],
		[Vector3(0, 2.95, -5), 11.0, 0.5, true],
		[Vector3(0, 2.9, 1.5), 6.0, 0.8, false], [Vector3(0, 2.9, 4.5), 6.0, 0.8, false],
		[Vector3(9, 2.9, -5), 9.0, 1.3, true], [Vector3(9, 2.9, -3.2), 6.0, 0.6, false], [Vector3(9, 2.9, -6.8), 6.0, 0.6, false],
	]
	for s in specs:
		var l := OmniLight3D.new()
		l.position = s[0]
		l.omni_range = s[1]
		l.light_energy = s[2]
		l.light_color = Color(0.95, 0.97, 1.0) if s[0].x < 6.0 else Color(0.8, 0.92, 1.0)
		l.shadow_enabled = s[3] and not OS.has_feature("mobile")
		l.set_meta("base_energy", s[2])
		root.add_child(l)
		_lights.append(l)
		if s[2] != 0.5:
			var fx := _model_part(root, "mounted_fluorescent_lights", "mounted_fluorescent_lights_a", Vector3(s[0].x, 3.12, s[0].z), Vector3(0, 90 if s[0].z > 0.0 else 0, 0), 1.5)
			fx.name = "Fixture"
