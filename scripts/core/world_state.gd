extends Node
## Per-loop world state (doors, devices, alarm, NPC snapshots).
## Everything here is restored by reset_loop(); nothing here survives a loop.

signal changed

var door_unlocked := false
var locker_open := false
## Loop-elapsed seconds at which the alarm was pulled, or -1 when quiet.
var alarm_time := -1.0
## Backup power re-connected this loop (the only thing that stops the fire).
var backup_restored := false
## The guard has admitted the ledger edit THIS loop, so he no longer blocks the switch.
var guard_cleared := false
## npc id -> {"state": String, "pos": Vector3}; written by NPC actors.
var npc := {}
## Set by Player each physics frame / LevelBuilder at build time (not reset per loop).
var player_pos := Vector3.ZERO
var interactable_pos := {}


func reset_loop() -> void:
	door_unlocked = false
	locker_open = false
	alarm_time = -1.0
	backup_restored = false
	guard_cleared = false
	npc.clear()
	changed.emit()


func guard_in_control_room() -> bool:
	var info: Dictionary = npc.get("guard", {})
	return not info.is_empty() and info["state"] != "gone" and zone_of(info["pos"]) == "控制室"


func alarm_active() -> bool:
	return alarm_time >= 0.0


func zone_of(pos: Vector3) -> String:
	if pos.x < -6.1:
		return "月台"
	if pos.x > 6.1:
		return "控制室"
	if pos.z > 0.3:
		return "入口走廊"
	return "主大廳"
