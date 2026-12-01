extends StaticBody3D
## Deterministic schedule-driven NPC. Steps only when TimeLoop advances, so a
## loop replays identically for identical player actions.
##
## guard:   fixed patrol by loop time; skips the control room while the door is
##          locked; walks to the alarm panel for ALARM_RESPONSE_SECONDS after the alarm.
## visitor: waits at the entrance, walks to the locker at VISITOR_ARRIVE_TIME,
##          types the code for LOCKER_DWELL seconds, then leaves. Flees if the
##          alarm sounds or the locker is opened by the player.

const ALARM_RESPONSE_SECONDS := 30.0
const VISITOR_ARRIVE_TIME := 40.0
const LOCKER_DWELL := 25.0
const ARRIVE_DIST := 0.3
const GATE_RADIUS := 0.35

const GUARD_POST := Vector3(-4, 0, -8)
const GUARD_MID := Vector3(0, 0, -5)
const GUARD_MID_ALT := Vector3(3, 0, -6)
const GUARD_CONTROL := Vector3(9, 0, -5)
const GUARD_ENTRANCE := Vector3(0, 0, 2)
const ALARM_SPOT := Vector3(3, 0, -8.6)
const VISITOR_START := Vector3(0, 0, 3.2)
const LOCKER_SPOT := Vector3(-4.8, 0, -4)
const EXIT_SPOT := Vector3(0, 0, 5.5)
const DOOR_GATE := Vector3(6, 0, -5)
const CORRIDOR_GATE := Vector3(0, 0, 0)
const PLATFORM_GATE := Vector3(-6.0, 0, -7.4)

var _stride := 0.0
var npc_id := "guard"
var state := "idle"
var speed := 1.6
var start_pos := Vector3.ZERO
var _target := Vector3.ZERO
## Optional presentation node (npc_visual.gd); behaviour never depends on it.
var visual: Node3D = null
var _dwell := 0.0


func setup(id: String, pos: Vector3, move_speed: float) -> void:
	npc_id = id
	start_pos = pos
	speed = move_speed
	set_meta("interact_id", "npc_" + id)
	reset()


func _ready() -> void:
	TimeLoop.advanced.connect(step)
	TimeLoop.loop_reset.connect(func(_n): reset())


func reset() -> void:
	position = start_pos
	_target = start_pos
	_dwell = 0.0
	state = "waiting" if npc_id == "visitor" else "idle"
	visible = true
	collision_layer = 2
	_publish()


func step(dt: float) -> void:
	var t := TimeLoop.elapsed
	if npc_id == "guard":
		_think_guard(t)
	else:
		_think_visitor(t, dt)
	var before := position
	_move(dt)
	_stride += position.distance_to(before)
	if _stride >= (1.2 if state == "flee" else 0.9):
		_stride = 0.0
		Sfx.step_at(global_position)
	if visual != null:
		visual.update_motion(position - before, state)
	_publish()


func _think_guard(t: float) -> void:
	if Threat.rescue_at >= 0.0 and Threat.rescue_by == "guard" and Threat.state in ["knife", "blinded"]:
		_target = Threat.pos
		state = "rescue"
		return
	if World.alarm_active() and t < World.alarm_time + ALARM_RESPONSE_SECONDS:
		_target = ALARM_SPOT
		state = "respond"
		return
	_target = _scheduled_guard_target(t)
	state = "idle" if position.distance_to(_target) < ARRIVE_DIST else "patrol"


func _scheduled_guard_target(t: float) -> Vector3:
	if t < 30.0:
		return GUARD_POST
	if t < 60.0:
		return GUARD_MID
	if t < 100.0:
		return GUARD_CONTROL if World.door_unlocked else GUARD_MID_ALT
	if t < 140.0:
		return GUARD_POST
	if t < 170.0:
		return GUARD_ENTRANCE
	return GUARD_POST


func _think_visitor(t: float, dt: float) -> void:
	var startled: bool = World.alarm_active() or World.locker_open
	var arrived := position.distance_to(_target) < ARRIVE_DIST
	match state:
		"waiting":
			if startled:
				_flee()
			elif t >= VISITOR_ARRIVE_TIME:
				state = "to_locker"
				_target = LOCKER_SPOT
		"to_locker":
			if startled:
				_flee()
			elif arrived:
				state = "at_locker"
				_dwell = 0.0
		"at_locker":
			if startled:
				_flee()
			else:
				_dwell += dt
				if _dwell >= LOCKER_DWELL:
					state = "leaving"
					_target = EXIT_SPOT
		"leaving", "flee":
			if arrived:
				state = "gone"
				visible = false
				collision_layer = 0


func _flee() -> void:
	state = "flee"
	_target = EXIT_SPOT


## Walks toward target, detouring through doorway/corridor gates so NPCs
## never cut through walls.
func _move(dt: float) -> void:
	var goal := _waypoint(_target)
	var to_goal := goal - position
	to_goal.y = 0.0
	var dist := to_goal.length()
	var travel := speed * dt
	position = goal if dist <= travel else position + to_goal / dist * travel


func _waypoint(target: Vector3) -> Vector3:
	if (position.x > 6.1) != (target.x > 6.1) and position.distance_to(DOOR_GATE) > GATE_RADIUS:
		return DOOR_GATE
	if (position.z > 0.3) != (target.z > 0.3) and position.distance_to(CORRIDOR_GATE) > GATE_RADIUS:
		return CORRIDOR_GATE
	if (position.x < -6.1) != (target.x < -6.1) and position.distance_to(PLATFORM_GATE) > GATE_RADIUS:
		return PLATFORM_GATE
	return target


func _publish() -> void:
	World.npc[npc_id] = {"state": state, "pos": position}
