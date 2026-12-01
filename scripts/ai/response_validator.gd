extends RefCounted
## Rejects provider output that breaks the contract. A rejected response is
## replaced by the offline fallback; it is never shown to the player.

const INTENT_TYPES := ["operate", "investigate", "evidence", "hint", "talk", "locate"]
const MAX_TEXT := 600


## Returns {"ok": bool, "reason": String}.
static func check(resp: Dictionary, ctx: Dictionary) -> Dictionary:
	if not (resp.get("text") is String) or resp["text"].length() > MAX_TEXT:
		return _bad("text missing or too long")
	if not (resp.get("cited_facts") is Array) or not (resp.get("intents") is Array):
		return _bad("cited_facts/intents must be arrays")
	# An operation request may legitimately come with no words: the outcome speaks for itself.
	if resp["text"] == "" and not (ctx["mode"] == "investigate" and not resp["intents"].is_empty()):
		return _bad("text missing or too long")
	var allowed := _allowed_fact_ids(ctx)
	for f in resp["cited_facts"]:
		if not (f is String) or not allowed.has(f):
			return _bad("cited fact not allowed: %s" % str(f))
	for intent in resp["intents"]:
		if not (intent is Dictionary) or not INTENT_TYPES.has(intent.get("type", "")) or not (intent.get("target", "") is String):
			return _bad("malformed intent")
	if ctx["mode"] == "npc" and not resp["intents"].is_empty():
		return _bad("NPC replies cannot carry actions")
	return {"ok": true, "reason": ""}


static func _allowed_fact_ids(ctx: Dictionary) -> Array:
	var ids := []
	if ctx["mode"] == "npc":
		for e in ctx["allowed"]:
			ids.append(e["fact_id"])
	else:
		for c in ctx["discovered"]:
			ids.append_array(Clues.facts_of(c["id"]))
	return ids


static func _bad(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
