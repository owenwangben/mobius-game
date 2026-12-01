extends Node3D
## A station passenger on a fixed timetable. Position is a pure function of loop time
## (waypoints [time, Vector3]); outside the timetable the passenger is not in the world.
## Presentation only: passengers are not in World and have no collision.

const NpcVisual := preload("res://scripts/npc/npc_visual.gd")
const SPEED := 1.35

## Backpacks on several passengers, so the killer's bag is not the only one around.
const BAGS := {0: Color(0.08, 0.08, 0.09), 2: Color(0.25, 0.3, 0.2), 3: Color(0.35, 0.35, 0.37), 5: Color(0.4, 0.28, 0.2)}

var idx := -1
var body: StaticBody3D
var points: Array = []
var _visual: Node3D
var _yaw := 0.0
var _shown := false
var _last_t := 0.0
const CATCH_UP := 7.0  # m/s: how fast a figure closes the gap after an action skipped time


## Passenger timetables, one list of waypoints per passenger id "p0".."p5".
## Platform z of the train doors while stopped: -10.75, -7.25, -3.75, -0.25 (x -10.8).
static func plans() -> Array:
	var gate := [Vector3(-8.6, 0, -7.4), Vector3(-6.0, 0, -7.4), Vector3(-3.0, 0, -5.0), Vector3(0, 0, -2.0), Vector3(0, 0, 3.0), Vector3(0, 0, 5.7)]
	var p0 := [[11.0, Vector3(-11.6, 0, -7.25)]]
	_go(p0, [Vector3(-10.8, 0, -7.25)] + gate)
	var p1 := [[12.2, Vector3(-11.6, 0, -3.75)]]
	_go(p1, [Vector3(-10.8, 0, -3.75), Vector3(-8.6, 0, -5.5), Vector3(-8.6, 0, -7.4)] + gate.slice(1))
	# boarders: wait on the platform, then walk to a door and step inside
	var p2 := [[0.0, Vector3(-8.0, 0, -11.5)]]
	_wait_until(p2, 140.0)
	_go(p2, [Vector3(-9.5, 0, -10.75), Vector3(-10.8, 0, -10.75), Vector3(-11.6, 0, -10.75)])
	var p3 := [[0.0, Vector3(-7.4, 0, -1.0)]]
	_wait_until(p3, 150.0)
	_go(p3, [Vector3(-9.5, 0, -0.25), Vector3(-10.8, 0, -0.25), Vector3(-11.6, 0, -0.25)])
	# two who just stand and wait, facing the track
	var p4 := [[0.0, Vector3(-9.3, 0, -5.6)], [180.0, Vector3(-9.3, 0, -5.6)]]
	var p5 := [[0.0, Vector3(-7.2, 0, -6.2)], [180.0, Vector3(-7.2, 0, -6.2)]]
	return [p0, p1, p2, p3, p4, p5]


## A passenger's one-line remark, depending on what is going on. Presentation only: it
## changes nothing in the world.
static func remark(index: int, t: float) -> String:
	var alarm: bool = World.alarm_active()
	if Threat.state in ["knife", "blinded", "stabbed"]:
		return ["有人拿刀！快躲開！", "別過去，他手上有刀！"][index % 2]
	if alarm:
		return ["警報響了？是演習嗎？", "怎麼突然響警報，嚇我一跳。"][index % 2]
	match index:
		0:
			return "這個時間搭車的人真少，我趕著回家。"
		1:
			return "你也要搭這班車？聽說這班最後一班了。"
		2:
			return "那邊椅子上有個背包，放了好久，主人在附近嗎？" if Threat.bag_on_bench() else "車怎麼還不開？我等好久了。"
		3:
			return "23 點 17 分發車，沒錯吧？我怕趕不上。"
		4:
			return "廣播說要站在黃線後面，你也小心一點。"
		5:
			return "長椅那邊那個人，一直盯著時間看，也不上車，怪怪的。" if Threat.present() else "我在等人，應該快到了。"
	return "……"


static func _go(plan: Array, pts: Array) -> void:
	var t: float = plan[-1][0]
	var p: Vector3 = plan[-1][1]
	for q in pts:
		t += p.distance_to(q) / SPEED
		p = q
		plan.append([t, q])


static func _wait_until(plan: Array, t: float) -> void:
	plan.append([t, plan[-1][1]])


## Where a timetable puts a passenger at time t; null when not in the world.
static func position_at(plan: Array, t: float) -> Variant:
	if plan.is_empty() or t < plan[0][0] or t > plan[-1][0]:
		return null
	for i in range(1, plan.size()):
		if t <= plan[i][0]:
			var a: Array = plan[i - 1]
			var b: Array = plan[i]
			var span: float = b[0] - a[0]
			var u: float = 0.0 if span <= 0.0 else (t - float(a[0])) / span
			return (a[1] as Vector3).lerp(b[1], u)
	return plan[-1][1]


func setup(index: int, plan: Array, yaw: float) -> void:
	idx = index
	points = plan
	_yaw = yaw
	_visual = Node3D.new()
	_visual.set_script(NpcVisual)
	add_child(_visual)
	_visual.setup("p%d" % idx, "", "")
	_visual.face(yaw)
	if BAGS.has(idx):
		var bag := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.42, 0.16)
		var m := StandardMaterial3D.new()
		m.albedo_color = BAGS[idx]
		m.roughness = 0.9
		bm.material = m
		bag.mesh = bm
		bag.position = Vector3(0, 1.2, -0.2)
		_visual.add_child(bag)
	body = StaticBody3D.new()
	body.set_meta("interact_id", "npc_p%d" % idx)
	body.collision_layer = 2
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	body.add_child(shape)
	add_child(body)
	_apply(true)


func _process(_delta: float) -> void:
	_apply(false)


func _apply(snap: bool) -> void:
	var p: Variant = position_at(points, TimeLoop.elapsed)
	visible = p != null
	body.collision_layer = 2 if p != null else 0
	if p == null:
		_shown = false
		World.npc.erase("p%d" % idx)
		return
	var t_now: float = TimeLoop.elapsed
	var rewound := t_now < _last_t - 0.5  # a new loop: jump
	_last_t = t_now
	var ovr: Variant = Threat.helper_target("p%d" % idx)
	if ovr != null and _shown:
		var to: Vector3 = (ovr as Vector3) - position
		to.y = 0.0
		var step := minf(Threat.PASSENGER_SPEED * get_process_delta_time(), to.length())
		var move := to.normalized() * step if to.length() > 0.01 else Vector3.ZERO
		_visual.update_motion(move, "rescue" if idx == 4 else "walk")
		position += move
		World.npc["p%d" % idx] = {"state": "passenger", "pos": position}
		return
	if not _shown or snap or rewound:
		position = p
		_visual.face(_yaw)
		_shown = true
		return
	var gap: Vector3 = p - position
	var step := minf(CATCH_UP * get_process_delta_time(), gap.length())
	var move: Vector3 = gap.normalized() * step if gap.length() > 0.001 else Vector3.ZERO
	_visual.update_motion(move, "walk")
	position += move
	World.npc["p%d" % idx] = {"state": "passenger", "pos": position}
