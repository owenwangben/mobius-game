extends Node3D
## The train at the platform. Its position is a pure function of loop time, so every loop
## plays the same arrival (it rolls in from the south and brakes), the open-door stop, and
## the departure to the north at 23:17:00. Nothing here is game state.

const NpcVisual := preload("res://scripts/npc/npc_visual.gd")

const Z0 := -5.5  # centre z while stopped
const X := -12.2
const LENGTH := 14.0
const FAR := 45.0
const ARRIVE_END := 10.0
const DOORS_OPEN_AT := 10.5
const DOORS_CLOSE_AT := 172.0
const DEPART_START := 176.0
const DEPART_END := 180.0
const DOOR_Z := [-5.25, -1.75, 1.75, 5.25]  # door centres along the car
const DOOR_W := 1.4

var _doors: Array = []  # [panel, base_z, direction]
var _last_open := -1.0


## z offset from the stopped position at loop time t (+ = south, - = north).
static func offset_for(t: float) -> float:
	if t < ARRIVE_END:
		var u := 1.0 - maxf(t, 0.0) / ARRIVE_END
		return FAR * u * u
	if t >= DEPART_START:
		var u := minf((t - DEPART_START) / (DEPART_END - DEPART_START), 1.0)
		return -FAR * u * u
	return 0.0


## 0 closed .. 1 open.
static func doors_open_at(t: float) -> float:
	if t < DOORS_OPEN_AT or t >= DOORS_CLOSE_AT + 1.2:
		return 0.0
	if t < DOORS_OPEN_AT + 1.2:
		return (t - DOORS_OPEN_AT) / 1.2
	if t < DOORS_CLOSE_AT:
		return 1.0
	return 1.0 - (t - DOORS_CLOSE_AT) / 1.2


func _ready() -> void:
	position = Vector3(X, 0, Z0 + offset_for(0.0))
	_build()
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	var t: float = TimeLoop.elapsed
	position.z = Z0 + offset_for(t)
	var f := doors_open_at(t)
	if not is_equal_approx(f, _last_open):
		_last_open = f
		for d in _doors:
			(d[0] as Node3D).position.z = d[1] + d[2] * (0.36 + 0.75 * f)


func _mat(color: Color, emissive := false, rough := 0.6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.2
	return m


func _b(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
	return mi


func _build() -> void:
	var hull := _mat(Color(0.74, 0.76, 0.79), false, 0.45, 0.35)
	var stripe := _mat(Color(0.1, 0.3, 0.55), false, 0.5, 0.2)
	var dark := _mat(Color(0.05, 0.05, 0.06), false, 0.8)
	var glass := _mat(Color(0.55, 0.75, 0.9, 0.16), false, 0.1)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var half := LENGTH / 2.0
	_b(Vector3(0, -0.45, 0), Vector3(2.5, 0.9, LENGTH - 0.6), dark)  # undercarriage
	_b(Vector3(0, -0.02, 0), Vector3(2.8, 0.06, LENGTH), _mat(Color(0.18, 0.19, 0.2), false, 0.7))  # floor
	_b(Vector3(0, 2.78, 0), Vector3(2.8, 0.12, LENGTH), hull)  # roof
	_b(Vector3(-1.4, 1.4, 0), Vector3(0.08, 2.8, LENGTH), _mat(Color(0.5, 0.52, 0.55), false, 0.6))  # far wall
	for zz in [-half, half]:
		_b(Vector3(0, 1.4, zz), Vector3(2.8, 2.8, 0.08), hull)
	# platform-side wall: panels between the doors, windows above them
	var edges := [-half, DOOR_Z[0] - DOOR_W / 2.0, DOOR_Z[0] + DOOR_W / 2.0, DOOR_Z[1] - DOOR_W / 2.0,
			DOOR_Z[1] + DOOR_W / 2.0, DOOR_Z[2] - DOOR_W / 2.0, DOOR_Z[2] + DOOR_W / 2.0,
			DOOR_Z[3] - DOOR_W / 2.0, DOOR_Z[3] + DOOR_W / 2.0, half]
	for i in range(0, edges.size(), 2):
		var a: float = edges[i]
		var b: float = edges[i + 1]
		var mid := (a + b) / 2.0
		var w := b - a
		_b(Vector3(1.4, 0.45, mid), Vector3(0.08, 0.9, w), hull)
		_b(Vector3(1.4, 0.8, mid), Vector3(0.09, 0.12, w), stripe)
		_b(Vector3(1.4, 2.5, mid), Vector3(0.08, 0.6, w), hull)
		_b(Vector3(1.4, 1.6, mid), Vector3(0.03, 1.3, w), glass)
	for c in DOOR_Z:
		_b(Vector3(1.4, 2.5, c), Vector3(0.08, 0.6, DOOR_W), hull)  # above the door opening
		for dir in [-1.0, 1.0]:
			var panel := _b(Vector3(1.37, 1.1, c + dir * 0.36), Vector3(0.05, 2.1, 0.7), glass)
			_b(Vector3.ZERO, Vector3(0.07, 2.1, 0.06), stripe).reparent(panel, false)
			_doors.append([panel, c, dir])
	# headlights at the front (north) end, tail lights at the back
	for hx in [-0.8, 0.8]:
		_b(Vector3(hx, 0.7, -half - 0.03), Vector3(0.3, 0.16, 0.04), _mat(Color(1, 0.97, 0.85), true))
		_b(Vector3(hx, 0.7, half + 0.03), Vector3(0.2, 0.1, 0.04), _mat(Color(0.9, 0.1, 0.08), true))
	# interior: seats along the far wall, grab poles, a lit ceiling strip
	var seat := _mat(Color(0.14, 0.22, 0.38), false, 0.8)
	for z in [-5.2, -2.6, 2.6, 5.2]:
		_b(Vector3(-1.05, 0.28, z), Vector3(0.6, 0.12, 2.0), seat)
		_b(Vector3(-1.3, 0.62, z), Vector3(0.1, 0.55, 2.0), seat)
	for pz in [-3.5, 0.0, 3.5]:
		_b(Vector3(0.1, 1.4, pz), Vector3(0.05, 2.7, 0.05), _mat(Color(0.8, 0.82, 0.85), false, 0.2, 0.8))
	_b(Vector3(0, 2.7, 0), Vector3(0.35, 0.04, LENGTH - 1.5), _mat(Color(1, 0.96, 0.85), true))
	for lz in ([0.0] if OS.has_feature("mobile") else [-4.5, 0.0, 4.5]):
		var l := OmniLight3D.new()
		l.position = Vector3(0, 2.4, lz)
		l.omni_range = 9.0 if OS.has_feature("mobile") else 5.0
		l.light_energy = 0.7
		l.light_color = Color(1, 0.95, 0.85)
		add_child(l)
	# two passengers who stay on board
	for spec in [["p6", Vector3(0.2, 0, -3.2), 1.5], ["p7", Vector3(-0.2, 0, 3.9), -1.2]]:
		var v := Node3D.new()
		v.set_script(NpcVisual)
		add_child(v)
		v.setup(spec[0], "", "")
		v.position = spec[1]
		v.face(spec[2])
