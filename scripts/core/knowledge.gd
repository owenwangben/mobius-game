extends Node
## Read-only game knowledge loaded from data/: objective facts and NPC profiles.
## This is the ground truth the AI layer is built from; it is never edited at runtime.

const FACTS_PATH := "res://data/world_facts.json"
const PROFILES_PATH := "res://data/npc_profiles.json"

var facts := {}     # fact id -> {id, statement, topics}
var profiles := {}  # npc id -> profile


func _ready() -> void:
	for f in _load(FACTS_PATH).get("facts", []):
		facts[f["id"]] = f
	for p in _load(PROFILES_PATH).get("npcs", []):
		profiles[p["id"]] = p


func _load(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open " + path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}
