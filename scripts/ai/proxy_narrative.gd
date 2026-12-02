extends "res://scripts/ai/narrative_service.gd"
## Narrative provider that calls our own backend proxy (mobius-game-api) instead of
## an AI vendor. The vendor key lives only on the server, so this provider is allowed
## on phones too. The game holds a device token from POST api/Auth/RegisterDevice,
## kept in user:// (never in the project files or the APK).
##
## Configuration (not secret):
##   TLS_PROXY_URL      proxy base URL, e.g. http://127.0.0.1:8080
##                      (or project setting mobius/ai/proxy_url, used by exported builds)
##   TLS_PROXY_TIMEOUT  seconds (default 15; the proxy itself gives up on the vendor after 10)
## Any failure returns {} so the validator rejects it and the offline provider answers.

const TOKEN_PATH := "user://proxy_device.json"
const SETTING_URL := "mobius/ai/proxy_url"
## The proxy rejects longer input with 400; cut it here instead of losing the turn.
const MAX_PLAYER_SAYS := 200

var last_error := ""
var _host: Node
var _base := ""
var _timeout := 15.0
var _token_path := TOKEN_PATH
var _token := ""


func _init(host: Node = null, cfg: Dictionary = {}) -> void:
	_host = host
	_base = String(cfg.get("url", "")).strip_edges().trim_suffix("/")
	_timeout = float(cfg.get("timeout", 15.0))
	_token_path = String(cfg.get("token_path", TOKEN_PATH))


## Returns {} when no proxy is configured.
static func config() -> Dictionary:
	var url := OS.get_environment("TLS_PROXY_URL").strip_edges()
	if url == "" and ProjectSettings.has_setting(SETTING_URL):
		url = String(ProjectSettings.get_setting(SETTING_URL)).strip_edges()
	if url == "":
		return {}
	var timeout := OS.get_environment("TLS_PROXY_TIMEOUT")
	return {"url": url, "timeout": float(timeout) if timeout != "" else 15.0}


func describe() -> String:
	return "AI：代理"


func ask(ctx: Dictionary) -> Dictionary:
	last_error = ""
	var path := "/api/Narrative/NpcTalk" if ctx["mode"] == "npc" else "/api/Narrative/Investigate"
	var payload := JSON.stringify(_payload(ctx))
	# One key per question. A retry of the same question reuses it, so the proxy
	# answers from its record instead of calling the model (and charging) twice.
	var key := Crypto.new().generate_random_bytes(16).hex_encode()

	var res: Array = await _send(path, payload, key)
	if not res.is_empty() and res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 401:
		# The proxy no longer knows this device (e.g. its database was reset): register again once.
		_forget_token()
		res = await _send(path, payload, key)
	if res.is_empty():
		return {}
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		last_error = "network error %d (proxy timeout or unreachable)" % res[0]
		return {}
	if res[1] != 200:
		last_error = "HTTP %d %s" % [res[1], _problem_detail(res[3])]
		return {}
	return _reply(res[3])


## Request body in the proxy's NpcTalkRq / InvestigateRq shape.
func _payload(ctx: Dictionary) -> Dictionary:
	var says := String(ctx["player_text"]).left(MAX_PLAYER_SAYS)
	var seconds := int(ctx["time"]["remaining"])
	if ctx["mode"] == "npc":
		var n: Dictionary = ctx["npc"]
		var claims := []
		for e in ctx["allowed"]:
			claims.append({"factId": e["fact_id"], "stance": e["stance"], "say": e["say"], "alreadySaid": e["already_said"]})
		return {"playerSays": says,
				"npc": {"id": n["id"], "name": n["name"], "role": n["role"], "background": n["background"], "personality": n["personality"]},
				"allowedClaims": claims, "secondsRemaining": seconds}
	var nearby := []
	for x in ctx["nearby"]:
		nearby.append({"id": x["id"], "label": x["label"], "available": x["available"]})
	var discovered := []
	for c in ctx["discovered"]:
		# factIds let the proxy check what the model cites; they are not put into the prompt.
		discovered.append({"id": c["id"], "name": c["name"], "factIds": Clues.facts_of(c["id"])})
	return {"playerSays": says, "zone": String(ctx["zone"]), "nearby": nearby,
			"discovered": discovered, "secondsRemaining": seconds}


## Converts NpcTalkRs / InvestigateRs back into the provider contract.
func _reply(raw: PackedByteArray) -> Dictionary:
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not (parsed is Dictionary) or not (parsed.get("text") is String) or not (parsed.get("citedFacts") is Array):
		last_error = "proxy returned an unexpected body"
		return {}
	var intents: Variant = parsed.get("intents", [])
	return {"text": parsed["text"], "cited_facts": parsed["citedFacts"], "intents": intents if intents is Array else []}


## Makes sure we have a device token, then POSTs. [] when it could not even start.
func _send(path: String, payload: String, key: String) -> Array:
	if _token == "" and not _load_token() and not await _register():
		return []
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer " + _token,
		"Idempotency-Key: " + key,
	])
	return await _post(_base + path, headers, payload)


func _register() -> bool:
	var res: Array = await _post(_base + "/api/Auth/RegisterDevice", PackedStringArray(["Content-Type: application/json"]), "{}")
	if res.is_empty():
		return false
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		last_error = "device registration failed (%s)" % ("network error %d" % res[0] if res[0] != HTTPRequest.RESULT_SUCCESS else "HTTP %d" % res[1])
		return false
	var parsed: Variant = JSON.parse_string(res[3].get_string_from_utf8())
	if not (parsed is Dictionary) or not (parsed.get("token") is String):
		last_error = "device registration returned an unexpected body"
		return false
	_token = parsed["token"]
	var f := FileAccess.open(_token_path, FileAccess.WRITE)
	if f:
		# The proxy URL is stored with the token: a token belongs to one server.
		f.store_string(JSON.stringify({"url": _base, "device_id": parsed.get("deviceId", ""), "token": _token}))
	return true


func _load_token() -> bool:
	if not FileAccess.file_exists(_token_path):
		return false
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(_token_path))
	if saved is Dictionary and saved.get("url", "") == _base and saved.get("token") is String and saved["token"] != "":
		_token = saved["token"]
		return true
	return false


func _forget_token() -> void:
	_token = ""
	if FileAccess.file_exists(_token_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_token_path))


## One HTTP round trip: [result, code, headers, body], or [] when it could not start.
func _post(url: String, headers: PackedStringArray, payload: String) -> Array:
	var req := HTTPRequest.new()
	req.timeout = _timeout
	_host.add_child(req)
	var err := req.request(url, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		last_error = "request could not start (%d)" % err
		req.queue_free()
		return []
	var res: Array = await req.request_completed
	req.queue_free()
	return res


## The proxy answers errors as RFC 9110 problem details; keep the short reason for the log.
func _problem_detail(raw: PackedByteArray) -> String:
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if parsed is Dictionary:
		return String(parsed.get("detail", parsed.get("title", ""))).left(160)
	return raw.get_string_from_utf8().left(160)
