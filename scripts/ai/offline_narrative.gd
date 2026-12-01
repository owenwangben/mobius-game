extends "res://scripts/ai/narrative_service.gd"
## Rule-based provider: keyword topics for NPCs, keyword intents for actions.
## Deterministic and offline. It is NOT language understanding; it exists so the
## whole pipeline (context, validation, execution) works without any API.
## Keywords are Traditional Chinese plus a few English ones.

const SUGGESTIONS := "你可以：讀帳本、查看監視器終端、操作門面板、拉警報、試試置物櫃、觀察車站裡的人、與他們交談、查看目前的證據，或要一個提示。"


func ask(ctx: Dictionary) -> Dictionary:
	if ctx["mode"] == "npc":
		return _npc(ctx)
	return _investigate(ctx)


func _npc(ctx: Dictionary) -> Dictionary:
	var t: String = ctx["player_text"].to_lower()
	var npc_name: String = ctx["npc"]["name"]
	for e in ctx["allowed"]:
		for kw in e["topics"]:
			if t.contains(kw):
				var line: String = e["say"]
				if e["already_said"]:
					line = "我剛才說過了：" + line
				return {"text": "%s：「%s」" % [npc_name, line], "cited_facts": [e["fact_id"]], "intents": []}
	return {"text": "%s聳聳肩。「這件事我什麼都不知道。」" % npc_name, "cited_facts": [], "intents": []}


func _investigate(ctx: Dictionary) -> Dictionary:
	var intent := _intent_for(ctx["player_text"].to_lower())
	if intent.is_empty():
		return {"text": "這裡我做不到。" + SUGGESTIONS, "cited_facts": [], "intents": []}
	return {"text": "好的。", "cited_facts": [], "intents": [intent]}


func _object_in(t: String) -> String:
	var table := {
		"ledger": ["帳本", "登記簿", "ledger"], "alarm": ["警報", "警鈴", "alarm"], "backup_switch": ["備援", "開關", "電源"],
		"door_panel": ["門面板", "保安門", "門", "door"], "terminal": ["終端", "監視", "控制室", "terminal", "cctv"],
		"locker": ["置物櫃", "locker"], "npc_guard": ["警衛", "guard", "wu", "老吳"], "npc_visitor": ["訪客", "visitor", "chen", "陳先生"],
		"npc_killer": ["背包男", "男子", "那個男人", "凶手", "兇手"], "bag": ["背包", "包包"], "toolbox": ["工具箱", "剪線鉗"],
		"extinguisher": ["滅火器"], "pa_mic": ["廣播", "麥克風"],
	}
	for id in table:
		if _has(t, table[id]):
			return id
	return ""


func _has(t: String, words: Array) -> bool:
	for w in words:
		if t.contains(w):
			return true
	return false


func _intent_for(t: String) -> Dictionary:
	# Addressing a character ("問警衛帳本在哪") means talking to them, not operating the object.
	if _has(t, ["問", "跟", "對", "和", "告訴", "說話", "詢問", "ask", "tell", "talk"]) and not _has(t, ["觀察", "看著", "注視", "研究", "observe", "watch"]):
		if _has(t, ["警衛", "guard", "wu", "老吳"]):
			return {"type": "talk", "target": "guard"}
		if _has(t, ["訪客", "陌生人", "visitor", "chen", "陳先生"]):
			return {"type": "talk", "target": "visitor"}
		if _has(t, ["背包男", "男子", "那個男人", "凶手", "兇手"]):
			return {"type": "talk", "target": "killer"}
	# "帳本在哪" is a question about a place: answer it instead of walking the player there.
	if _has(t, ["在哪", "哪裡", "哪邊", "位置", "怎麼走", "在什麼地方", "where"]):
		var place := _object_in(t)
		if place != "":
			return {"type": "locate", "target": place}
	if _has(t, ["證據", "線索", "日誌", "筆記", "我知道什麼", "目前掌握", "evidence", "clues", "journal"]):
		return {"type": "evidence", "target": ""}
	if _has(t, ["提示", "卡關", "缺什麼", "接下來", "幫助", "hint", "stuck", "help"]):
		return {"type": "hint", "target": ""}
	if _has(t, ["噴", "壓制", "制伏"]):
		return {"type": "operate", "target": "npc_killer"}
	if _has(t, ["拆", "剪線", "炸彈"]):
		return {"type": "operate", "target": "bag"}
	if _has(t, ["滅火器"]):
		return {"type": "operate", "target": "extinguisher"}
	if _has(t, ["工具箱", "剪線鉗", "工具"]):
		return {"type": "operate", "target": "toolbox"}
	if _has(t, ["廣播", "麥克風"]):
		return {"type": "operate", "target": "pa_mic"}
	if _has(t, ["警報", "警鈴", "alarm"]):
		return {"type": "operate", "target": "alarm"}
	if _has(t, ["備援", "開關", "電源", "backup", "switch", "power"]):
		return {"type": "operate", "target": "backup_switch"}
	if _has(t, ["監視", "攝影機", "監控", "終端", "門禁", "查紀錄", "cctv", "camera", "terminal"]):
		return {"type": "investigate", "target": "terminal"}
	if _has(t, ["門", "解鎖", "上鎖", "door", "unlock"]):
		return {"type": "operate", "target": "door_panel"}
	if _has(t, ["帳本", "登記簿", "ledger"]):
		return {"type": "investigate", "target": "ledger"}
	if _has(t, ["置物櫃", "鍵盤", "locker", "keypad"]):
		return {"type": "operate", "target": "locker"}
	var watching := _has(t, ["觀察", "看著", "注視", "研究", "observe", "watch"])
	if _has(t, ["背包男", "男子", "那個男人", "凶手", "兇手"]):
		return {"type": "investigate" if watching else "talk", "target": "npc_killer" if watching else "killer"}
	if _has(t, ["背包", "包包"]):
		return {"type": "operate", "target": "bag"}
	if _has(t, ["警衛", "guard", "wu", "老吳"]):
		return {"type": "investigate" if watching else "talk", "target": "npc_guard" if watching else "guard"}
	if _has(t, ["訪客", "陌生人", "visitor", "chen", "陳先生"]):
		return {"type": "investigate" if watching else "talk", "target": "npc_visitor" if watching else "visitor"}
	return {}
