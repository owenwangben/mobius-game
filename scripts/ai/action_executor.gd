extends RefCounted
## Validates an AI-proposed intent against the rules and executes it through the
## normal Events path. The AI never changes state itself: if the target is
## unknown, out of reach or not currently usable, the world stays unchanged and
## the player gets a reason plus a place to try instead.

const REACH := 3.2
const NPC_REACH := 4.0
const INFO := {
	"ledger": ["車站帳本", "在主大廳的北牆"],
	"door_panel": ["保安門面板", "在主大廳東牆、保安門旁邊"],
	"terminal": ["監視器終端", "在控制室裡（要先解鎖保安門）"],
	"locker": ["置物櫃", "在主大廳的西牆"],
	"alarm": ["火警警報", "在主大廳北牆、帳本的東側"],
	"backup_switch": ["備援開關", "在控制室的東牆（要先解鎖保安門）"],
	"npc_guard": ["警衛", "在車站裡巡邏"],
	"npc_visitor": ["訪客", "在車站的某處"],
	"npc_killer": ["那位乘客", "在月台上"],
	"bag": ["背包", "在月台的長椅旁"],
	"toolbox": ["工具箱", "在控制室的地上"],
	"extinguisher": ["滅火器", "在大廳西牆北側、月台門旁"],
	"pa_mic": ["廣播麥克風", "在控制室的辦公桌上"],
}


static func label_of(id: String) -> String:
	return INFO.get(id, [id, ""])[0]


## World position of an interactable or NPC, or null when it is not available.
static func position_of(id: String) -> Variant:
	if id.begins_with("npc_"):
		var info: Dictionary = World.npc.get(id.substr(4), {})
		if info.is_empty() or info["state"] == "gone":
			return null
		return info["pos"]
	return World.interactable_pos.get(id)


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Returns {"ok": bool, "text": String, "talk": String (optional npc id)}.
static func run(intent: Dictionary) -> Dictionary:
	var target: String = intent.get("target", "")
	match intent.get("type", ""):
		"evidence":
			return {"ok": true, "text": _evidence_text()}
		"hint":
			return {"ok": true, "text": Clues.next_hint()}
		"talk":
			return _talk(target)
		"locate":
			return _locate(target)
		"operate", "investigate":
			return _use(target)
	return {"ok": false, "text": "我不知道要怎麼做。"}


static func _use(id: String) -> Dictionary:
	if not INFO.has(id):
		return {"ok": false, "text": "我不知道要怎麼處理「%s」。可以試試：帳本、門面板、終端、置物櫃、警報、警衛、訪客、背包、工具箱、滅火器、廣播。" % id}
	var label := label_of(id)
	var pos: Variant = position_of(id)
	if pos == null:
		return {"ok": false, "text": "%s現在不在附近。" % label}
	var d := _flat_distance(World.player_pos, pos)
	if d > (NPC_REACH if id.begins_with("npc_") else REACH):
		return {"ok": false, "text": "你離%s太遠了（約 %d 公尺）。它%s。" % [label, ceili(d), INFO[id][1]]}
	if Events.prompt_for(id) == "":
		return {"ok": false, "text": "現在沒有更多能對%s做的事。" % label}
	Events.activate(id)
	var r: Dictionary = Events.last_result
	return {"ok": true, "text": "%s：%s" % [r.get("title", label), r.get("text", "完成。")]}


## "Where is X?" is a question, not an action: answer from the layout, change nothing.
static func _locate(id: String) -> Dictionary:
	if not INFO.has(id):
		return {"ok": false, "text": "我不知道「%s」在哪。可以問：帳本、門面板、終端、置物櫃、警報、警衛、訪客。" % id}
	var label := label_of(id)
	var pos: Variant = position_of(id)
	if pos == null:
		return {"ok": false, "text": "%s現在不在附近，我不確定他在哪。" % label}
	var d := _flat_distance(World.player_pos, pos)
	var dir := _compass(World.player_pos, pos)
	var where: String = INFO[id][1] if not id.begins_with("npc_") else "現在在%s" % World.zone_of(pos)
	if dir == "附近":
		return {"ok": true, "text": "%s%s，就在你附近（約 %d 公尺）。" % [label, where, ceili(d)]}
	return {"ok": true, "text": "%s%s，在你的%s方約 %d 公尺。" % [label, where, dir, ceili(d)]}


static func _compass(from: Vector3, to: Vector3) -> String:
	var dx := to.x - from.x
	var dz := to.z - from.z
	var parts := ""
	if absf(dz) > 1.5:
		parts += "北" if dz < 0.0 else "南"
	if absf(dx) > 1.5:
		parts += "東" if dx > 0.0 else "西"
	return parts if parts != "" else "附近"


static func _talk(npc: String) -> Dictionary:
	var pos: Variant = position_of("npc_" + npc)
	var npc_name: String = Knowledge.profiles.get(npc, {}).get("name", npc)
	if pos == null:
		return {"ok": false, "text": "%s現在不在附近。" % npc_name}
	if _flat_distance(World.player_pos, pos) > NPC_REACH:
		return {"ok": false, "text": "%s離得太遠，沒辦法交談。請走近一點。" % npc_name}
	return {"ok": true, "text": "你轉向 %s。" % npc_name, "talk": npc}


static func _evidence_text() -> String:
	if Clues.found.is_empty():
		return "你還沒有找到任何證據。"
	var lines := PackedStringArray()
	for id in Clues.found:
		lines.append("- %s" % Clues.DEFS[id]["name"])
	return "目前的證據：\n" + "\n".join(lines)
