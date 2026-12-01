extends Node
## Save / resume. Only permanent knowledge is stored (clues, what NPCs said, loop number,
## settings); the world itself restarts at 23:14 on resume, which is exactly what a loop
## reset does anyway. Saved at every loop start, when the app goes to the background and
## when it quits. A finished game deletes its save.

const PATH := "user://save.json"
const VERSION := 1

var path := PATH


func _ready() -> void:
	TimeLoop.loop_reset.connect(func(_n): save())
	GameState.phase_changed.connect(_on_phase)


func _on_phase(phase: int) -> void:
	if phase == GameState.Phase.ENDING:
		delete()
	elif phase == GameState.Phase.PAUSED:
		save()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		if GameState.phase != GameState.Phase.MENU and GameState.phase != GameState.Phase.ENDING:
			save()


func has_save() -> bool:
	return FileAccess.file_exists(path) and not summary().is_empty()


## {"loop": int, "clues": int} for the menu button, or {} when there is no usable save.
func summary() -> Dictionary:
	var d := _read()
	if d.is_empty():
		return {}
	return {"loop": int(d["loop"]), "clues": (d["clues"] as Dictionary).size()}


func save() -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var found := {}
	for id in Clues.found:
		if Clues.DEFS[id]["permanent"]:
			found[id] = Clues.found[id]
	f.store_string(JSON.stringify({
		"version": VERSION,
		"loop": GameState.loop_count,
		"clues": found,
		"statements": Investigator.statements,
		"sens": Controls.sens_scale,
		"subtitles": Sfx.subtitles_enabled,
	}))
	return true


## Restores the saved knowledge and starts that loop again from 23:14.
func resume() -> bool:
	var d := _read()
	if d.is_empty():
		return false
	Clues.reset_all()
	Investigator.reset_all()
	for id in d["clues"]:
		Clues.found[id] = int(d["clues"][id])
	for s in d["statements"]:
		if s is Dictionary:
			s["loop"] = int(s.get("loop", 0))
			Investigator.statements.append(s)
	Controls.sens_scale = float(d.get("sens", 1.0))
	Sfx.subtitles_enabled = bool(d.get("subtitles", true))
	GameState.last_outcome = ""
	GameState.last_detail = ""
	GameState.ending_kind = ""
	GameState.loop_count = maxi(int(d["loop"]) - 1, 0)
	TimeLoop.reset_loop()
	GameState.phase = GameState.Phase.PLAYING
	return true


func delete() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Parsed save, or {} if missing, unreadable, from another version or damaged.
func _read() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or int(d.get("version", 0)) != VERSION:
		return {}
	if not (d.get("clues") is Dictionary) or not (d.get("statements") is Array) or not d.has("loop"):
		return {}
	for id in d["clues"]:
		if not Clues.DEFS.has(id):
			return {}
	return d
