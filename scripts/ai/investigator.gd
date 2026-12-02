extends Node
## Orchestrates one free-text turn: build context -> ask provider -> validate ->
## execute intents through the rules -> record statements. The provider is
## replaceable (`service`); on any invalid reply the offline fallback answers.

const OfflineNarrative := preload("res://scripts/ai/offline_narrative.gd")
const ContextBuilder := preload("res://scripts/ai/context_builder.gd")
const ResponseValidator := preload("res://scripts/ai/response_validator.gd")
const ActionExecutor := preload("res://scripts/ai/action_executor.gd")
const LlmNarrative := preload("res://scripts/ai/llm_narrative.gd")
const ProxyNarrative := preload("res://scripts/ai/proxy_narrative.gd")

const MAX_CALLS_PER_LOOP := 30

var service: RefCounted
var fallback_count := 0
## Permanent log of what NPCs said: {npc, fact, text, kind ("statement"|"claim"), loop}
var statements: Array = []
var _fallback: RefCounted
var _said := {}  # "npc|fact" -> true, this loop only (NPC memory)
var _calls := 0


func _ready() -> void:
	service = _make_service()
	_fallback = OfflineNarrative.new()
	TimeLoop.loop_reset.connect(func(_n): _said.clear(); _calls = 0)


## "Already told them" is per stance: having LIED about a fact does not mean the
## truth has been said (so a confession is never prefixed with "as I said").
func said(npc: String, fact: String, stance := "") -> bool:
	var prefix := npc + "|" + fact
	for key in _said:
		if key == prefix:
			return true
		if key.begins_with(prefix + "|") and (stance == "" or key.ends_with("|" + stance)):
			return true
	return false


## True once the guard has admitted the ledger edit (permanent evidence, kept across loops).
func has_admission() -> bool:
	for s in statements:
		if s["fact"] == "F_GUARD_EDITED_LEDGER" and s["kind"] == "statement":
			return true
	return false


func reset_all() -> void:
	statements.clear()
	_said.clear()
	_calls = 0


## target: "investigate" or an NPC id ("guard", "visitor").
## Returns {"speaker": String, "text": String, "outcomes": Array, "talk": String}.
func ask(target: String, text: String, forwarded := false) -> Dictionary:
	text = text.strip_edges()
	if text == "":
		return _plain("請輸入問題或行動。")
	if _calls >= MAX_CALLS_PER_LOOP:
		return _plain("這一輪你問得夠多了，根據已知的資訊行動吧。")
	# A question asked while a character is within talking range is answered BY that
	# character, in their voice, not by the game narrator.
	# Commands stay actions even when a character is selected as the conversation partner.
	if target != "investigate" and not forwarded and _is_command(text):
		target = "investigate"
	if target == "investigate" and not forwarded and _is_question(text):
		var near_npc := nearest_npc()
		if near_npc != "":
			var routed: Dictionary = await ask(near_npc, text, true)
			routed["talk"] = near_npc
			return routed
	if target != "investigate":
		var near := ActionExecutor.run({"type": "talk", "target": target})
		if not near["ok"]:
			return _plain(near["text"])
	_calls += 1
	var ctx := ContextBuilder.build(target, text)
	var used_fallback := false
	var resp: Dictionary = await service.ask(ctx)
	var check := ResponseValidator.check(resp, ctx)
	if not check["ok"]:
		var why: String = service.get("last_error") if service.get("last_error") else check["reason"]
		push_warning("Narrative reply rejected: " + why)
		used_fallback = true
		fallback_count += 1
		resp = await _fallback.ask(ctx)
	var result := {"speaker": "You", "text": resp["text"], "outcomes": [], "talk": "", "source": "offline-fallback" if used_fallback else "provider"}
	if ctx["mode"] == "npc":
		result["speaker"] = ctx["npc"]["name"]
		# State changes come from the CORE reading the player's words, never from what the
		# provider claims: an admission needs the evidence AND the player asking about it.
		var hit := _admission_hit(ctx, text)
		if not hit.is_empty() and not resp["cited_facts"].has(hit["fact_id"]):
			resp["cited_facts"].append(hit["fact_id"])
			result["text"] += "
%s：「%s」" % [ctx["npc"]["name"], hit["say"]]
		_record(ctx, resp, hit)
		var who: String = ctx["npc"]["id"]
		if who == "killer":
			for fact in resp["cited_facts"]:
				for e in ctx["allowed"]:
					if e["fact_id"] == fact and e["stance"] == "truth" and (not e.get("admission", false) or (not hit.is_empty() and hit["fact_id"] == fact)):
						Threat.persuade(fact)
		if not hit.is_empty() and who in Threat.HELPERS and hit["fact_id"].begins_with("F_HELP_"):
			Threat.recruit(who)
		if not hit.is_empty() and ctx["npc"]["id"] == "killer" and hit["fact_id"] == "F_KILLER_SURRENDER":
			Threat.surrender()
		if not hit.is_empty() and ctx["npc"]["id"] == "guard" and hit["fact_id"] == "F_GUARD_EDITED_LEDGER":
			World.guard_cleared = true
			World.changed.emit()
		TimeLoop.spend("talk")
		return result
	for intent in resp["intents"]:
		var out := ActionExecutor.run(intent)
		result["outcomes"].append(out)
		if out.has("talk"):
			result["talk"] = out["talk"]
	# "問警衛帳本在哪": the intent was to talk, so pass the actual question to that NPC.
	if result["talk"] != "" and not forwarded and _has_question_content(text):
		var nested: Dictionary = await ask(result["talk"], text, true)
		nested["talk"] = result["talk"]
		return nested
	if resp["intents"].size() > 0 and resp["intents"][0]["type"] != "evidence" and resp["intents"][0]["type"] != "hint":
		result["text"] = ""  # the outcome line says it all
	return result


func _plain(text: String) -> Dictionary:
	return {"speaker": "System", "text": text, "outcomes": [], "talk": ""}


## The admission entry (an ex-lie whose evidence condition is met) the player's words touch.
func _admission_hit(ctx: Dictionary, text: String) -> Dictionary:
	var t := text.to_lower()
	for e in ctx["allowed"]:
		if e.get("admission", false) and e["stance"] == "truth":
			for kw in e["topics"]:
				if t.contains(kw):
					return e
	return {}


func _record(ctx: Dictionary, resp: Dictionary, hit: Dictionary) -> void:
	for fact in resp["cited_facts"]:
		for e in ctx["allowed"]:
			if e["fact_id"] != fact:
				continue
			# An admission only counts when the core matched it to the player's words.
			if e.get("admission", false) and (hit.is_empty() or hit["fact_id"] != fact):
				continue
			_said[ctx["npc"]["id"] + "|" + fact + "|" + e["stance"]] = true
			if e["stance"] == "withhold":
				continue
			var kind := "statement" if e["stance"] == "truth" else "claim"
			var dup := false
			for s in statements:
				if s["npc"] == ctx["npc"]["name"] and s["fact"] == fact and s["kind"] == kind:
					dup = true
			if not dup:
				statements.append({"npc": ctx["npc"]["name"], "fact": fact, "text": e["say"], "kind": kind, "loop": GameState.loop_count})


## Picks the narrative provider:
## 1. Our own proxy, when a proxy URL is configured. Allowed on every platform,
##    phones included: the vendor key stays on the server.
## 2. A vendor called directly with a key from environment variables: desktop
##    development only. Never on phones: no keys may live in (or be reachable from) the APK.
## 3. Otherwise the offline rules.
func _make_service() -> RefCounted:
	var proxy := ProxyNarrative.config()
	if not proxy.is_empty():
		return ProxyNarrative.new(self, proxy)
	if OS.has_feature("mobile"):
		return OfflineNarrative.new()
	var cfg := LlmNarrative.config_from_env()
	if cfg.is_empty():
		return OfflineNarrative.new()
	return LlmNarrative.new(self, cfg)


func service_status() -> String:
	return service.describe()


## True when the text asks something beyond merely addressing a character.
func _has_question_content(text: String) -> bool:
	var rest := text.to_lower()
	for w in ["告訴", "說話", "詢問", "警衛", "訪客", "陌生人", "talk to", "talk", "tell", "ask", "the", "guard", "visitor", "wu", "chen", "問", "跟", "對", "和", "說", "吧", "一下", "請", " ", "，", ",", "。", "！", "!", "？", "?"]:
		rest = rest.replace(w, "")
	return rest.length() >= 2


## The character standing closest within talking range ("guard"/"visitor"), or "".
func nearest_npc() -> String:
	var best := ""
	var best_d := ActionExecutor.NPC_REACH
	for id in ["guard", "visitor", "killer", "p0", "p1", "p2", "p3", "p4", "p5"]:
		var pos: Variant = ActionExecutor.position_of("npc_" + id)
		if pos == null:
			continue
		var d := Vector2(pos.x - World.player_pos.x, pos.z - World.player_pos.z).length()
		if d <= best_d:
			best = id
			best_d = d
	return best


## Informational questions go to people; commands ("讀帳本", "拉警報") stay actions.
func _is_command(text: String) -> bool:
	var t := text.to_lower()
	for verb in ["拉", "讀", "打開", "解鎖", "上鎖", "查看", "觀察", "操作", "按下", "pull", "read", "open", "unlock", "check", "observe"]:
		if t.begins_with(verb) or t.contains("請" + verb) or t.contains("幫我" + verb):
			return true
	return false


func _is_question(text: String) -> bool:
	if _is_command(text):
		return false
	var t := text.to_lower()
	for w in ["在哪", "哪裡", "哪邊", "位置", "怎麼走", "為什麼", "為何", "誰", "什麼", "怎麼", "嗎", "？", "?", "知道", "where", "who", "why", "what", "how"]:
		if t.contains(w):
			return true
	return false
