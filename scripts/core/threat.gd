extends Node
## The man with the bomb and the knife. A deterministic simulation: for identical player
## actions every loop replays identically. Only the core decides what happens here; the
## scene (killer figure, bag, knife) and the AI merely present or talk about it.
##
## His timetable: enters at ENTER_AT, walks to a bench on the platform and sets his bag down
## beside it, waits, and at PICKUP_AT picks the bag up and boards the train. The bomb goes
## off when the train leaves at 23:17:00 unless it was defused. If it was defused he finds
## out when he picks the bag up, draws a knife and goes for a passenger (STAB_DELAY seconds).
## The player can only stop him non-lethally: spray him with the extinguisher, then restrain
## him. Doing that while the bomb is still live makes him detonate it on the spot.

signal changed

const TrainScript := preload("res://scripts/world/train.gd")

const ENTER_AT := 25.0
const PICKUP_AT := 140.0
const SPEED := 1.5
const STAB_DELAY := 9.0
const BLIND_SECONDS := 7.0
const DISTRACT_SECONDS := 30.0
const WATCH_RADIUS := 4.0  # he will not let anyone touch the bag this close
const SPRAY_RANGE := 3.0
const RESTRAIN_RANGE := 2.4
const GUARD_SPEED := 1.6
const SURRENDER_AT := 30.0
const RESOLVE_DROP := {"F_KILLER_MOTIVE": 15.0, "F_KILLER_INNOCENTS": 15.0, "F_KILLER_ORDER": 20.0, "F_KILLER_GUARD_ADMITTED": 25.0}
const HELPERS := ["p3", "p4", "p5"]
const PASSENGER_SPEED := 1.8

const BENCH_STAND := Vector3(-7.0, 0, -2.4)
const BAG_POS := Vector3(-6.45, 0.5, -1.9)
const GATE_LOOK := Vector3(-6.3, 0, -7.4)
const VICTIM_STAND := Vector3(-8.6, 0, -5.6)
const ENTRY_PATH := [Vector3(0, 0, 5.7), Vector3(0, 0, 2.0), Vector3(0, 0, -2.5), Vector3(-3, 0, -5), Vector3(-6, 0, -7.4), Vector3(-8.5, 0, -7.4), BENCH_STAND]
const DOOR_BOARD := [Vector3(-9.5, 0, -3.75), Vector3(-10.8, 0, -3.75), Vector3(-11.6, 0, -3.75)]

const STATE_ZH := {
	"arriving": "走向月台", "waiting": "在月台長椅旁", "distracted": "被引開了", "returning": "走回長椅",
	"carrying": "揹著背包走向列車", "boarded": "在列車上", "knife": "持刀逼近乘客",
	"blinded": "被噴得睜不開眼", "stabbed": "行凶後僵在原地", "subdued": "已被制伏",
}

var state := "absent"
var pos := Vector3.ZERO
var bomb_defused := false
var bomb_blown_early := false
var knife_at := -1.0
var stab_at := -1.0
var rescue_at := -1.0
var blind_until := -1.0
var subdued := false
var injured := false
var surrendered := false
var resolve := 100.0  # his will to go through with it; talk wears it down
var helpers := {}  # passenger id -> true, recruited this loop
var call_at := -1.0  # when a recruited passenger started drawing him away
var rescue_by := ""  # who will tackle him: "guard" or a passenger id
var _persuaded := {}
var has_cutters := false
var has_extinguisher := false
var pa_time := -1.0
var _path: Array = []
var _pre_blind := ""


func _ready() -> void:
	TimeLoop.advanced.connect(step)
	TimeLoop.loop_reset.connect(func(_n): reset())


func reset() -> void:
	state = "absent"
	pos = Vector3.ZERO
	bomb_defused = false
	bomb_blown_early = false
	knife_at = -1.0
	stab_at = -1.0
	rescue_at = -1.0
	blind_until = -1.0
	subdued = false
	injured = false
	surrendered = false
	resolve = 100.0
	helpers = {}
	call_at = -1.0
	rescue_by = ""
	_persuaded = {}
	has_cutters = false
	has_extinguisher = false
	pa_time = -1.0
	_path = []
	_pre_blind = ""
	World.npc.erase("killer")
	changed.emit()


# --- queries ----------------------------------------------------------------------------

func present() -> bool:
	return state != "absent"


## The bag sits on the bench from the moment he arrives there until he picks it up.
func bag_on_bench() -> bool:
	return not (state in ["absent", "arriving", "carrying", "boarded"])


func bag_position() -> Vector3:
	return BAG_POS if bag_on_bench() else pos + Vector3(0, 1.1, -0.2)


func killer_near_bag() -> bool:
	return present() and pos.distance_to(BAG_POS) < WATCH_RADIUS


func distraction_left(t: float) -> float:
	var left := 0.0
	if World.alarm_active():
		left = maxf(left, World.alarm_time + DISTRACT_SECONDS - t)
	if pa_time >= 0.0:
		left = maxf(left, pa_time + DISTRACT_SECONDS - t)
	if call_at >= 0.0:
		left = maxf(left, call_at + DISTRACT_SECONDS - t)
	return maxf(left, 0.0)


func blinded(t: float) -> bool:
	return state == "blinded" and t < blind_until


## True when the bomb will go off at 0:00 (it is still live).
func blast_at_end() -> bool:
	return not bomb_defused


## He lays everything down once enough has been said that is true and that he can check:
## his will (resolve) has dropped to SURRENDER_AT. Bomb live or not, knife drawn or not.
func surrender_ready() -> bool:
	return present() and resolve <= SURRENDER_AT and state in ["arriving", "waiting", "distracted", "returning", "carrying", "knife", "blinded"]


func perfect() -> bool:
	return subdued and bomb_defused and not injured


func distance_to_player() -> float:
	return Vector2(pos.x - World.player_pos.x, pos.z - World.player_pos.z).length()


# --- simulation -------------------------------------------------------------------------

func step(dt: float) -> void:
	var t: float = TimeLoop.elapsed
	match state:
		"absent":
			if t >= ENTER_AT:
				state = "arriving"
				pos = ENTRY_PATH[0]
				_path = ENTRY_PATH.slice(1)
		"arriving", "returning":
			_follow(dt)
			if _path.is_empty():
				state = "waiting"
		"waiting":
			if t >= PICKUP_AT:
				_pickup(t)
			elif distraction_left(t) > 0.0:
				state = "distracted"
				_path = [GATE_LOOK]
		"distracted":
			_follow(dt)
			if t >= PICKUP_AT:
				_pickup(t)
			elif distraction_left(t) <= 0.0:
				state = "returning"
				_path = [BENCH_STAND]
		"carrying":
			_follow(dt)
			if _path.is_empty():
				state = "boarded"
		"boarded":
			pos = Vector3(-11.8, 0, TrainScript.Z0 + TrainScript.offset_for(t) + 1.75)
		"knife":
			_follow(dt)
			if rescue_at >= 0.0 and t >= rescue_at:
				_subdue()
			elif t >= stab_at:
				_stab()
		"blinded":
			if rescue_at >= 0.0 and t >= rescue_at:
				_subdue()
			elif t >= blind_until:
				state = _pre_blind
	_publish()


func _follow(dt: float) -> void:
	var budget := SPEED * dt
	while budget > 0.0 and not _path.is_empty():
		var to: Vector3 = _path[0] - pos
		var d := to.length()
		if d <= budget:
			pos = _path[0]
			_path.remove_at(0)
			budget -= d
		else:
			pos += to / d * budget
			budget = 0.0


func _pickup(t: float) -> void:
	if bomb_defused:
		_draw_knife(t)
	else:
		state = "carrying"
		_path = DOOR_BOARD.duplicate()


func _draw_knife(t: float) -> void:
	state = "knife"
	knife_at = t
	stab_at = t + STAB_DELAY
	_path = [VICTIM_STAND]
	if distance_to_player() < 14.0:
		Clues.add("knife_seen")
	# an admitted guard or a recruited passenger rushes him, whoever can get there first in time
	var best := STAB_DELAY - 1.0
	if World.guard_cleared:
		var g: Dictionary = World.npc.get("guard", {})
		if not g.is_empty() and g["state"] != "gone":
			var eta: float = (g["pos"] as Vector3).distance_to(pos) / GUARD_SPEED + 0.5
			if eta < best:
				best = eta
				rescue_at = t + eta
				rescue_by = "guard"
	if helpers.has("p4") and World.npc.has("p4"):
		var eta4: float = (World.npc["p4"]["pos"] as Vector3).distance_to(pos) / PASSENGER_SPEED + 0.5
		if eta4 < best:
			rescue_at = t + eta4
			rescue_by = "p4"
	Events.announce("月台", "那個男人從背包旁抽出一把刀，朝一名乘客走去！")
	changed.emit()


func _stab() -> void:
	injured = true
	state = "stabbed"
	Events.announce("月台", "他刺傷了一名乘客。")
	changed.emit()


func _subdue() -> void:
	subdued = true
	state = "subdued"
	_path = []
	changed.emit()
	if bomb_defused:
		finish_perfect()


## The good ending: nobody dies, the bomb is out and he is held. With the old cover-up also
## proven (the report's evidence is complete) it is the complete ending.
func finish_perfect() -> void:
	GameState.ending_kind = "complete" if Events.can_report() else "rescued"
	GameState.phase = GameState.Phase.ENDING


func _publish() -> void:
	if present():
		World.npc["killer"] = {"state": state, "pos": pos}


# --- player actions (rules only; Events adds time cost and text) -------------------------

## {"ok": bool, "text": String}
func try_defuse(t: float) -> Dictionary:
	if killer_near_bag():
		return {"ok": false, "text": "那個男人就在旁邊，你不敢碰他的背包。"}
	if not has_cutters:
		return {"ok": false, "text": "你看得出剪斷那條紅線就能拆，但手邊沒有工具。控制室的工具箱也許有。"}
	if distraction_left(t) < TimeLoop.cost_of("defuse") + 0.5:
		return {"ok": false, "text": "他隨時會回來，這點時間不夠拆。"}
	bomb_defused = true
	changed.emit()
	return {"ok": true, "text": "你剪斷了紅線，計時器停了。炸彈拆除了。"}


## A fact he has just been told (or admitted) that wears his resolve down; each counts once.
func persuade(fact: String) -> void:
	if not RESOLVE_DROP.has(fact) or _persuaded.has(fact):
		return
	_persuaded[fact] = true
	var before := resolve
	resolve -= RESOLVE_DROP[fact]
	for step in [[70.0, "他的眼神動搖了。"], [50.0, "他握著背包的手在發抖。"], [SURRENDER_AT, "他看起來快撐不住了。"]]:
		if before > step[0] and resolve <= step[0]:
			Events.announce("男乘客", step[1])
	changed.emit()


## A passenger the player has talked round. Each helps once per loop, in their own way.
func recruit(id: String) -> void:
	if helpers.has(id) or not (id in HELPERS):
		return
	helpers[id] = true
	match id:
		"p3":
			has_cutters = true
			Events.announce("老李", "他從工具袋裡拿出一把剪線鉗遞給你：「小心點。」")
		"p4":
			Events.announce("阿強", "他活動了一下肩膀：「需要的話，我會出手。」")
		"p5":
			call_at = TimeLoop.elapsed
			Events.announce("小雅", "她點點頭，朝長椅旁的人走去：「不好意思，請問……」")
	changed.emit()


## Where a recruited passenger should walk to instead of following the normal timetable
## (null = carry on as usual).
func helper_target(id: String) -> Variant:
	var t: float = TimeLoop.elapsed
	if id == "p5" and call_at >= 0.0 and t < call_at + DISTRACT_SECONDS:
		return GATE_LOOK + Vector3(-0.9, 0, 0.6)
	if id == "p4" and rescue_by == "p4" and state in ["knife", "blinded", "subdued"]:
		return pos + Vector3(0.7, 0, 0)
	return null


func surrender() -> void:
	if surrender_ready():
		bomb_defused = true  # he hands over the detonator himself
		surrendered = true
		_subdue()


## Spray with the extinguisher. A live bomb makes him detonate it right here.
func try_spray(t: float) -> Dictionary:
	if distance_to_player() > SPRAY_RANGE:
		return {"ok": false, "text": "離他太遠了，噴不到。"}
	if not bomb_defused:
		bomb_blown_early = true
		changed.emit()
		return {"ok": true, "blast": true, "text": "他察覺被圍堵，按下了引爆鈕。"}
	if state != "blinded":
		_pre_blind = state
	state = "blinded"
	blind_until = t + BLIND_SECONDS
	stab_at += BLIND_SECONDS
	_path = []
	changed.emit()
	return {"ok": true, "text": "滅火劑噴了他滿臉，他睜不開眼，揮著刀亂退。快壓制他！"}


func try_restrain(t: float) -> Dictionary:
	if not blinded(t):
		return {"ok": false, "text": "他還看得見，你近不了身。"}
	if distance_to_player() > RESTRAIN_RANGE:
		return {"ok": false, "text": "離他太遠了。"}
	_subdue()
	return {"ok": true, "text": "你撲上去扣住他的手腕，把刀踢開，壓制了他。"}
