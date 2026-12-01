extends RefCounted
## Builds the minimal context packet for one AI request. Anything not placed in
## the packet cannot leak: NPC packets contain only what that NPC may assert,
## and never the truth behind a lie.

const ActionExecutor := preload("res://scripts/ai/action_executor.gd")

const NEARBY_RANGE := 6.0
const WORLD_IDS := ["ledger", "door_panel", "terminal", "locker", "alarm", "backup_switch", "npc_guard", "npc_visitor", "npc_killer", "bag", "toolbox", "extinguisher", "pa_mic"]


static func build(target: String, text: String) -> Dictionary:
	var ctx := {
		"player_text": text,
		"loop": GameState.loop_count,
		"time": {"elapsed": TimeLoop.elapsed, "remaining": TimeLoop.remaining()},
		"zone": World.zone_of(World.player_pos),
	}
	if target == "investigate":
		ctx["mode"] = "investigate"
		ctx["nearby"] = _nearby()
		ctx["discovered"] = _discovered()
		ctx["hint"] = Clues.next_hint()
	else:
		var p: Dictionary = Knowledge.profiles.get(target, {})
		ctx["mode"] = "npc"
		ctx["npc"] = {"id": target, "name": p.get("name", target), "role": p.get("role", ""),
				"background": p.get("background", ""), "personality": p.get("personality", [])}
		ctx["allowed"] = _allowed(target, p)
	return ctx


static func _nearby() -> Array:
	var out := []
	for id in WORLD_IDS:
		var pos: Variant = ActionExecutor.position_of(id)
		if pos == null:
			continue
		var d: float = (pos - World.player_pos).length()
		if d <= NEARBY_RANGE:
			out.append({"id": id, "label": ActionExecutor.label_of(id), "available": Events.prompt_for(id) != ""})
	return out


static func _discovered() -> Array:
	var out := []
	for id in Clues.found:
		out.append({"id": id, "name": Clues.DEFS[id]["name"]})
	return out


## What this NPC may assert right now. Lies are given as the claim only.
static func _allowed(npc_id: String, profile: Dictionary) -> Array:
	var out := []
	for k in profile.get("knows", []):
		var admit: Dictionary = k.get("admit_when", {})
		var satisfied := not admit.is_empty() and _has_all(admit.get("clues", [])) and _core_ok(admit.get("core", ""))
		var stance: String = k["stance"]
		var say := ""
		if stance == "truth" or satisfied:
			stance = "truth"
			say = k["truth_line"]
		elif stance == "lie":
			say = k["lie_line"]
		else:
			say = k["withhold_line"]
		out.append({
			"fact_id": k["fact"],
			"topics": Knowledge.facts.get(k["fact"], {}).get("topics", []),
			"stance": stance,
			"admission": satisfied,
			"say": say,
			"already_said": Investigator.said(npc_id, k["fact"], stance),
		})
	return out


## Extra conditions only the core can judge (never the model).
static func _core_ok(rule: String) -> bool:
	match rule:
		"surrender_ready":
			return Threat.surrender_ready()
		"guard_admitted":
			return Investigator.has_admission()
	return true


static func _has_all(ids: Array) -> bool:
	for id in ids:
		if not Clues.has(id):
			return false
	return true
