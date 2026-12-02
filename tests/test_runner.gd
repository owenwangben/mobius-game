extends SceneTree
## Headless test suite.
## Run:  godot --headless --path . -s res://tests/test_runner.gd
## Exit code 0 = all passed.

var NpcActor: GDScript

var _failed := 0
var _passed := 0
# Autoload globals are not parse-time identifiers for `-s` scripts; fetch at runtime.
var gs: Node
var tl: Node
var wd: Node
var cl: Node
var ev: Node
var ct: Node
var iv: Node
var th: Node
var _tc: Control  # touch overlay; events are fed to its _input directly


func check(name: String, cond: bool, detail := "") -> void:
	if cond:
		_passed += 1
		print("  PASS  ", name)
	else:
		_failed += 1
		print("  FAIL  ", name, "  ", detail)


func _initialize() -> void:
	NpcActor = load("res://scripts/npc/npc_actor.gd")
	gs = root.get_node("GameState")
	tl = root.get_node("TimeLoop")
	wd = root.get_node("World")
	th = root.get_node("Threat")
	cl = root.get_node("Clues")
	ev = root.get_node("Events")
	ct = root.get_node("Controls")
	iv = root.get_node("Investigator")
	root.get_node("SaveGame").path = "user://test_save.json"  # never touch the player's real save
	_run.call_deferred()


func _run() -> void:
	print("== logic: time loop, clues, events ==")
	_test_time_and_reset()
	_test_events()
	print("== logic: NPCs ==")
	_test_npcs()
	print("== ending ==")
	_test_state_separation()
	_test_incident_evidence()
	await _test_locker_window()
	await _test_backup_switch()
	_test_threat()
	_test_women()
	_test_no_spoilers_and_passengers()
	_test_audio_sanity()
	_test_save_pause_subtitles()
	await _test_killer_dialogue()
	_test_report_and_endings()
	await _test_playthrough_paths()
	print("== phase 2: story data, dialogue, switch by text ==")
	_test_story_data_integrity()
	await _test_npc_dialogue_story()
	await _test_backup_switch_by_text()
	await _test_validator_and_memory_fixes()
	_test_skip_to_end()
	print("== AI pipeline ==")
	await _test_ai()
	print("== commands with a partner ==")
	await _test_commands_with_partner()
	print("== NPC voice ==")
	await _test_npc_voice()
	print("== AI locate ==")
	await _test_locate()
	print("== AI routing ==")
	await _test_ai_routing()
	print("== LLM provider (mock server) ==")
	await _test_llm()
	await _test_llm_phase2()
	await _test_rate_limit_retry()
	print("== backend proxy (mobius-game-api) ==")
	await _test_proxy()
	print("== scene: player, collision, interaction ==")
	await _test_scene()
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _fresh() -> void:
	gs.phase = gs.Phase.PLAYING
	gs.new_game()
	gs.phase = gs.Phase.PLAYING


func _make_npc(id: String, pos: Vector3, spd: float) -> StaticBody3D:
	var n := StaticBody3D.new()
	n.set_script(NpcActor)
	root.add_child(n)
	n.setup(id, pos, spd)
	return n


func _test_time_and_reset() -> void:
	_fresh()
	check("new game starts loop 1 at t=0", gs.loop_count == 1 and tl.elapsed == 0.0)
	tl.advance(10.0)
	check("time advances", is_equal_approx(tl.elapsed, 10.0))
	tl.spend("investigate")
	check("action cost applied (investigate=5s)", is_equal_approx(tl.elapsed, 15.0))
	check("remaining time", is_equal_approx(tl.remaining(), 165.0))
	tl.advance(165.0)
	check("timeout resets loop", gs.loop_count == 2 and tl.elapsed == 0.0)
	check("timeout enters LOOP_END phase", gs.phase == gs.Phase.LOOP_END)

	_fresh()
	cl.add("ledger")
	cl.add("cctv_snapshot")
	wd.door_unlocked = true
	wd.alarm_time = 12.0
	tl.advance(tl.LOOP_SECONDS)
	check("permanent clue survives reset", cl.has("ledger"))
	check("temporary clue cleared by reset", not cl.has("cctv_snapshot"))
	check("door state reset", not wd.door_unlocked)
	check("alarm state reset", not wd.alarm_active())
	check("clue not duplicated", not cl.add("ledger"))
	for i in 5:
		tl.advance(tl.LOOP_SECONDS)
	check("many loops keep permanent clues", cl.has("ledger") and gs.loop_count == 7)
	gs.new_game()
	check("new game wipes permanent clues", not cl.has("ledger") and gs.loop_count == 1)


func _test_events() -> void:
	_fresh()
	check("unknown id has no prompt", ev.prompt_for("wall") == "")
	check("unknown id not activatable", not ev.activate("wall"))
	var t0: float = tl.elapsed
	check("door unlock works", ev.activate("door_panel") and wd.door_unlocked)
	check("door costs 3s", is_equal_approx(tl.elapsed - t0, 3.0))
	check("door prompt flips", ev.prompt_for("door_panel") == "鎖上保安門")
	ev.activate("door_panel")
	check("door locks again", not wd.door_unlocked)

	var TrainScript = load("res://scripts/world/train.gd")
	var PassengerScript = load("res://scripts/npc/passenger.gd")
	check("train is far south at loop start", TrainScript.offset_for(0.0) > 40.0)
	check("train is stopped at the platform mid-loop", TrainScript.offset_for(60.0) == 0.0 and TrainScript.offset_for(100.0) == 0.0)
	check("train has left to the north by 23:17:00", TrainScript.offset_for(180.0) < -40.0)
	check("train arrival is monotonic", TrainScript.offset_for(3.0) > TrainScript.offset_for(6.0) and TrainScript.offset_for(6.0) > TrainScript.offset_for(9.0))
	check("doors shut while moving, open while stopped", TrainScript.doors_open_at(5.0) == 0.0 and TrainScript.doors_open_at(60.0) == 1.0 and TrainScript.doors_open_at(178.0) == 0.0)
	var plans: Array = PassengerScript.plans()
	check("six passenger timetables", plans.size() == 6)
	check("an alighting passenger is not in the world before the doors open", PassengerScript.position_at(plans[0], 5.0) == null)
	var at_gate: Variant = PassengerScript.position_at(plans[0], 11.0 + 6.0)
	check("alighting passengers walk through the hall gate toward the exit", at_gate != null and (at_gate as Vector3).x > -9.0 and (at_gate as Vector3).x < -3.0)
	check("a boarding passenger waits on the platform, then steps into the train", PassengerScript.position_at(plans[2], 30.0) != null and PassengerScript.position_at(plans[2], 179.0) == null)
	check("standing passengers stay put all loop", PassengerScript.position_at(plans[4], 0.0) == PassengerScript.position_at(plans[4], 120.0))
	var SfxScript = load("res://scripts/core/sfx.gd")
	check("speech drops the name tag", SfxScript.spoken_text("老吳：帳本沒人動過。") == "帳本沒人動過。")
	check("speech drops stage directions", SfxScript.spoken_text("陳先生：（別開眼神）我只是在等車。") == "我只是在等車。")
	check("speech keeps plain lines", SfxScript.spoken_text("你別亂碰那個。") == "你別亂碰那個。")

	check("locker prompts keypad without code", ev.prompt_for("locker") == "試試置物櫃的密碼鍵盤")
	ev.activate("locker")
	check("locker stays closed without code", not wd.locker_open and not cl.has("torn_photo"))
	cl.add("locker_code")
	ev.activate("locker")
	check("locker opens with code and grants clue", wd.locker_open and cl.has("torn_photo"))
	check("open locker has no prompt", ev.prompt_for("locker") == "")

	check("alarm available", ev.prompt_for("alarm") != "")
	ev.activate("alarm")
	check("alarm sets state", wd.alarm_active())
	check("alarm cannot repeat", not ev.activate("alarm"))
	ev.activate("ledger")
	check("ledger gives clue", cl.has("ledger"))
	tl.reset_loop()
	check("locker/alarm reset next loop", not wd.locker_open and not wd.alarm_active())
	check("torn photo kept across loops", cl.has("torn_photo"))


func _test_npcs() -> void:
	_fresh()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)

	tl.advance(80.0)
	check("guard skips control room when door locked", guard.position.x < 6.0, str(guard.position))
	tl.reset_loop()
	check("guard reset to post", guard.position.is_equal_approx(NpcActor.GUARD_POST))
	check("visitor reset to entrance, waiting", visitor.position.is_equal_approx(NpcActor.VISITOR_START) and visitor.state == "waiting")

	wd.door_unlocked = true
	tl.advance(80.0)
	check("guard enters control room when door unlocked", guard.position.x > 6.5, str(guard.position))
	var pos_a: Vector3 = guard.position
	tl.reset_loop()
	wd.door_unlocked = true
	tl.advance(80.0)
	check("NPC behaviour is repeatable across loops", guard.position.is_equal_approx(pos_a))

	tl.reset_loop()
	tl.advance(55.0)
	check("visitor types code at locker", visitor.state == "at_locker", visitor.state)
	ev.activate("npc_visitor")
	check("observing visitor yields locker code", cl.has("locker_code"))
	ev.activate("locker")
	check("opening locker opens it", wd.locker_open)
	check("opened locker startles visitor (world change -> NPC reaction)", visitor.state in ["flee", "gone"], visitor.state)
	tl.advance(20.0)
	check("visitor leaves and becomes un-interactable", visitor.state == "gone" and ev.prompt_for("npc_visitor") == "")

	tl.reset_loop()
	tl.advance(5.0)
	ev.activate("alarm")
	tl.advance(20.0)
	check("guard responds to alarm", guard.state == "respond" and guard.position.distance_to(NpcActor.ALARM_SPOT) < 0.5, "%s %s" % [guard.state, guard.position])
	check("visitor flees on alarm before reaching locker", visitor.state in ["flee", "gone"], visitor.state)
	ev.activate("npc_guard")
	check("observing responding guard gives alarm clue", cl.has("alarm_response"))
	tl.advance(15.0)
	check("guard resumes schedule after response window", guard.state != "respond", guard.state)
	tl.reset_loop()
	check("alarm effects cleared on reset", guard.position.is_equal_approx(NpcActor.GUARD_POST) and visitor.state == "waiting")

	check("snapshot publishes NPC info", wd.npc.has("guard") and wd.npc.has("visitor"))
	guard.free()
	visitor.free()


func _test_scene() -> void:
	_fresh()
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	await physics_frame
	var player: CharacterBody3D = main.player
	var inter: RayCast3D = main.interaction
	gs.phase = gs.Phase.PLAYING
	check("scene builds player at spawn", player.global_position.distance_to(Vector3(0, 0.9, 5)) < 0.3, str(player.global_position))

	# look: pitch clamp + yaw
	ct.add_look(Vector2(0.0, -10.0))
	await physics_frame
	check("pitch is clamped", absf(player.head.rotation.x) <= deg_to_rad(80.0) + 0.001, str(player.head.rotation.x))
	ct.add_look(Vector2(0.5, 0.0))
	var yaw0 := player.rotation.y
	await physics_frame
	check("yaw rotates with look input", not is_equal_approx(yaw0, player.rotation.y) or yaw0 != 0.0)
	player.respawn()

	# walking north must stop at the hall's north wall
	ct.touch_move = Vector2(0, -1)
	for i in 400:
		await physics_frame
		gs.phase = gs.Phase.PLAYING
		tl.elapsed = 0.0  # keep the loop from ending during the walk
	ct.touch_move = Vector2.ZERO
	check("player moves", player.global_position.z < 0.0, str(player.global_position))
	check("player cannot pass hall north wall", player.global_position.z > -9.85, str(player.global_position))

	# locked security door blocks, unlocked allows
	for unlocked in [false, true]:
		wd.door_unlocked = unlocked
		wd.changed.emit()
		player.respawn()
		player.global_position = Vector3(3, 0.9, -5)
		player.rotation = Vector3(0, -PI / 2.0, 0)
		ct.touch_move = Vector2(0, -1)
		for i in 120:
			await physics_frame
			gs.phase = gs.Phase.PLAYING
			tl.elapsed = 0.0
		ct.touch_move = Vector2.ZERO
		if unlocked:
			check("unlocked door lets player into control room", player.global_position.x > 7.0, str(player.global_position))
		else:
			check("locked door blocks player", player.global_position.x < 5.8, str(player.global_position))

	# interaction detection and range
	wd.door_unlocked = false
	player.respawn()
	player.global_position = Vector3(0, 0.9, -7.5)
	await physics_frame
	await physics_frame
	check("ledger detected in range", inter.current_id == "ledger", inter.current_id)
	player.global_position = Vector3(0, 0.9, -5.0)
	await physics_frame
	await physics_frame
	check("ledger not interactable out of range", inter.current_id == "", inter.current_id)
	player.global_position = Vector3(-3.0, 0.9, -5.0)
	player.rotation = Vector3(0, PI / 2.0, 0)  # face west wall region with no props
	await physics_frame
	await physics_frame
	check("blank wall shows no prompt", inter.current_id == "" and inter.current_prompt == "", inter.current_id)
	player.global_position = Vector3(0, 0.9, -7.5)
	player.rotation = Vector3.ZERO
	await physics_frame
	await physics_frame
	var before: float = tl.elapsed
	ct.interact_pressed.emit()
	check("interact button runs the event", cl.has("ledger") and tl.elapsed > before)
	check("reading panel opens (time slowed)", gs.phase == gs.Phase.MODAL)

	# free-text chat through the real HUD
	gs.phase = gs.Phase.PLAYING
	player.respawn()
	player.global_position = Vector3(3, 0.9, -8.0)
	await physics_frame
	await physics_frame
	check("player position is published for AI validation", wd.player_pos.distance_to(Vector3(3, 0.9, -8.0)) < 0.2, str(wd.player_pos))
	ct.chat_pressed.emit()
	check("chat key opens the chat panel and keeps time slowed", gs.phase == gs.Phase.CHAT and main.hud._chat.visible)
	main.hud._chat_input.text = "pull the fire alarm"
	await main.hud._send()
	check("typed request goes AI -> validator -> rules -> world", wd.alarm_active())
	check("chat log shows the outcome", main.hud._chat_log.text.contains("火警警報"))
	ct.pause_pressed.emit()
	check("Esc/back closes chat", gs.phase == gs.Phase.PLAYING and not main.hud._chat.visible)

	# two-finger touch: one thumb on the stick, the other looking, at the same time
	ct.touch_mode = true
	_tc = main.hud._touch
	gs.phase = gs.Phase.PLAYING
	await process_frame
	await process_frame
	ct.consume_look()
	_touch_ev(0, true, Vector2(200, 600))
	_touch_drag(0, Vector2(200, 500), Vector2(0, -100))
	_touch_ev(1, true, Vector2(1000, 400))
	_touch_drag(1, Vector2(900, 400), Vector2(-100, 0))
	_touch_drag(0, Vector2(200, 450), Vector2(0, -50))
	check("touch: left thumb drives movement", ct.touch_move.y < -0.9, str(ct.touch_move))
	var look: Vector2 = ct.consume_look()
	check("touch: right thumb looks while left thumb holds stick", look.x < -0.4 and ct.touch_move.y < -0.9, str(look))
	_touch_ev(1, false, Vector2(900, 400))
	check("touch: releasing look finger keeps movement", ct.touch_move.y < -0.9)
	_touch_ev(0, false, Vector2(200, 450))
	check("touch: releasing stick stops movement", ct.touch_move == Vector2.ZERO)
	var pressed := [0]
	ct.interact_pressed.connect(func(): pressed[0] += 1)
	var use_pos: Vector2 = main.hud._touch._buttons()["interact"][0]
	_touch_ev(2, true, use_pos)
	_touch_ev(2, false, use_pos)
	check("touch: USE button emits interact", pressed[0] == 1, str(pressed[0]))
	var look2: Vector2 = ct.consume_look()
	check("touch: USE button press does not turn the camera", look2 == Vector2.ZERO)
	ct.touch_mode = false

	await _test_visuals(main)
	main.queue_free()
	await process_frame


func _touch_ev(idx: int, down: bool, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.pressed = down
	e.position = pos
	_tc._input(e)


func _touch_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	e.relative = rel
	_tc._input(e)


func _near_world() -> void:
	wd.interactable_pos = {
		"ledger": Vector3(0, 1.8, -9.85), "door_panel": Vector3(5.85, 1.4, -3.6),
		"terminal": Vector3(10.5, 1.2, -7.45), "locker": Vector3(-5.6, 1.0, -4.0), "alarm": Vector3(3, 1.4, -9.85),
		"backup_switch": Vector3(11.85, 1.3, -4.5), "extinguisher": Vector3(-5.5, 0.4, -9.5),
		"toolbox": Vector3(7.3, 0.2, -7.55), "pa_mic": Vector3(9.7, 0.88, -7.2), "bag": Vector3(-6.45, 0.5, -1.9)}


func _test_ai() -> void:
	var Builder: GDScript = load("res://scripts/ai/context_builder.gd")
	var Validator: GDScript = load("res://scripts/ai/response_validator.gd")
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	tl.advance(1.0)

	# --- intents validated by the core, then executed ---------------------------
	wd.player_pos = Vector3(0, 0.9, 5)
	var t0: float = tl.elapsed
	var r: Dictionary = await iv.ask("investigate", "please read the ledger")
	check("AI intent refused when too far; world unchanged", r["outcomes"].size() == 1 and not r["outcomes"][0]["ok"] and "太遠" in r["outcomes"][0]["text"] and not cl.has("ledger") and tl.elapsed == t0, str(r))
	wd.player_pos = Vector3(0, 0.9, -7.5)
	r = await iv.ask("investigate", "please read the ledger")
	check("AI intent executes through the rules when in reach", r["outcomes"][0]["ok"] and cl.has("ledger") and is_equal_approx(tl.elapsed - t0, 4.0), str(r))
	wd.player_pos = Vector3(3, 0.9, -8.0)
	r = await iv.ask("investigate", "pull the fire alarm")
	check("natural-language intent changes world state (alarm)", wd.alarm_active() and r["outcomes"][0]["ok"], str(r))
	r = await iv.ask("investigate", "pull the alarm again")
	check("repeat of a no-longer-possible action is explained, not faked", not r["outcomes"][0]["ok"] and "沒有更多" in r["outcomes"][0]["text"], str(r))
	var before: float = tl.elapsed
	r = await iv.ask("investigate", "pick the lock and steal the photo")
	check("unsupported request: explanation + alternatives, no state change", r["outcomes"].is_empty() and "做不到" in r["text"] and tl.elapsed == before, str(r))
	wd.player_pos = Vector3(5.0, 0.9, -3.6)
	r = await iv.ask("investigate", "unlock the door")
	check("AI intent can unlock the door", wd.door_unlocked, str(r))
	r = await iv.ask("investigate", "what evidence do I have?")
	check("evidence query lists discovered clues", "被改過的帳本" in r["outcomes"][0]["text"], str(r))
	r = await iv.ask("investigate", "I am stuck, any hint?")
	check("hint points to what is missing", r["outcomes"][0]["text"] == cl.next_hint())

	# --- NPC knowledge, lies, admissions ----------------------------------------
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	_near_world()
	iv.reset_all()
	cl.reset_all()
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	var ctx: Dictionary = Builder.build("guard", "tell me about the ledger")
	check("context for a lying NPC never contains the hidden truth", not JSON.stringify(ctx).contains("早班人員到之前"))
	check("context before any evidence lists no discovered clues", Builder.build("investigate", "x")["discovered"].is_empty())
	t0 = tl.elapsed
	r = await iv.ask("guard", "who changed the ledger?")
	check("guard lies while the player lacks evidence", "一模一樣" in r["text"], r["text"])
	check("the lie is logged as an unverified claim", iv.statements.size() == 1 and iv.statements[0]["kind"] == "claim")
	check("talking costs 3 s", is_equal_approx(tl.elapsed - t0, 3.0))
	r = await iv.ask("guard", "what is the code for the locker?")
	check("guard cannot reveal what he does not know", "不知道" in r["text"] and not r["text"].contains("4-7-1"), r["text"])
	cl.add("ledger")
	cl.add("incident_time")  # derives time_mismatch, the evidence the guard reacts to
	r = await iv.ask("guard", "who changed the ledger?")
	check("evidence makes the guard admit the truth", "主管" in r["text"], r["text"])
	check("the admission is logged as a statement", iv.statements.any(func(s): return s["kind"] == "statement" and s["fact"] == "F_GUARD_EDITED_LEDGER"))
	check("NPC remembers the topic within the loop", iv.said("guard", "F_GUARD_EDITED_LEDGER"))

	wd.player_pos = visitor.position + Vector3(1, 0.9, 0)
	r = await iv.ask("visitor", "do you know the locker code?")
	check("visitor denies without evidence", "一無所知" in r["text"], r["text"])
	cl.add("locker_code")
	r = await iv.ask("visitor", "do you know the locker code?")
	check("visitor admits once the player has seen him use it", "4-7-1" in r["text"], r["text"])
	wd.player_pos = Vector3(0, 0.9, -7.5)
	r = await iv.ask("guard", "hello")
	check("NPC talk needs proximity", r["speaker"] == "System" and "太遠" in r["text"], str(r))
	wd.player_pos = guard.position
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	check("reset clears NPC memory but keeps evidence and statements", not iv.said("guard", "F_GUARD_EDITED_LEDGER") and cl.has("ledger") and iv.statements.size() >= 2)

	# --- validator and replaceable provider ---------------------------------------
	var npc_ctx: Dictionary = Builder.build("guard", "hi")
	check("validator accepts a well-formed reply", Validator.check({"text": "Hi.", "cited_facts": ["F_GUARD_ROUTE"], "intents": []}, npc_ctx)["ok"])
	check("validator rejects a fact the NPC does not know", not Validator.check({"text": "Hi.", "cited_facts": ["F_VISITOR_LOCKER_CODE"], "intents": []}, npc_ctx)["ok"])
	check("validator rejects actions in NPC replies", not Validator.check({"text": "Hi.", "cited_facts": [], "intents": [{"type": "operate", "target": "alarm"}]}, npc_ctx)["ok"])
	check("validator rejects malformed output", not Validator.check({"text": "", "cited_facts": [], "intents": []}, npc_ctx)["ok"] and not Validator.check({"text": "x", "cited_facts": [], "intents": [{"type": "hack", "target": ""}]}, Builder.build("investigate", "x"))["ok"])
	check("investigate replies may not cite undiscovered facts", not Validator.check({"text": "x", "cited_facts": ["F_LOCKER_PHOTO"], "intents": []}, Builder.build("investigate", "x"))["ok"])

	var fake := GDScript.new()
	fake.source_code = "extends RefCounted\nfunc ask(_c):\n\treturn {\"text\": \"The guard confesses everything.\", \"cited_facts\": [\"F_VISITOR_LOCKER_CODE\"], \"intents\": []}\n"
	fake.reload()
	var original: RefCounted = iv.service
	iv.service = fake.new()
	var fb_before: int = iv.fallback_count
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	r = await iv.ask("guard", "tell me about the patrol")
	check("a misbehaving provider is swapped in without touching game code", iv.fallback_count == fb_before + 1)
	check("invalid provider output is replaced by the offline reply", not r["text"].contains("confesses") and "控制室" in r["text"], r["text"])
	iv.service = original

	iv._calls = iv.MAX_CALLS_PER_LOOP
	r = await iv.ask("investigate", "read the ledger")
	check("per-loop AI call limit is enforced", "問得夠多" in r["text"])
	iv._calls = 0
	guard.free()
	visitor.free()


## LLM provider plumbing against a local mock server (no real model, no key).
func _test_llm() -> void:
	var out := []
	if OS.execute("node", ["--version"], out) != OK:
		print("  SKIP  LLM provider tests (node not found; not counted as passed)")
		return
	var Llm: GDScript = load("res://scripts/ai/llm_narrative.gd")
	var Builder: GDScript = load("res://scripts/ai/context_builder.gd")
	var pid := OS.create_process("node", [ProjectSettings.globalize_path("res://tests/mock_llm_server.js")])
	await create_timer(1.2).timeout
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	tl.advance(1.0)
	var original: RefCounted = iv.service
	var base := "http://127.0.0.1:8765/"
	var fmt_fb: int
	var r: Dictionary

	for fmt in ["anthropic", "openai"]:
		iv.service = Llm.new(root, {"format": fmt, "url": base + fmt + "/ok/v1", "key": "TESTKEY123", "model": "m", "timeout": 3.0})
		r = await iv.ask("guard", "who changed the ledger?")
		check("%s format: reply parsed and used" % fmt, r["text"].begins_with("老吳：") or "[mock]" in r["text"], str(r))
		check("%s format: provider (not fallback) answered" % fmt, r["source"] == "provider", str(r))
	var sent: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://build/mock_last_request.json")))
	var raw := JSON.stringify(sent["body"])
	check("API key goes in a header, never in the body", not raw.contains("TESTKEY123") and (sent["headers"].has("authorization") or sent["headers"].has("x-api-key")))
	check("request never contains the hidden truth behind the lie", not raw.contains("早班人員到之前") and raw.contains("一模一樣"), raw.substr(0, 300))
	check("request is small (no full storyline)", raw.length() < 4000, str(raw.length()))

	iv.service = Llm.new(root, {"format": "openai", "url": base + "openai/ok/v1", "key": "k", "model": "m", "timeout": 3.0, "json_mode": true})
	r = await iv.ask("guard", "who changed the ledger?")
	var sent2: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://build/mock_last_request.json")))
	check("openai JSON mode adds response_format only when enabled", sent2["body"].has("response_format") and not sent["body"].has("response_format"), JSON.stringify(sent2["body"].keys()))
	iv.service = Llm.new(root, {"format": "openai", "url": base + "openai/ok/v1", "key": "k", "model": "m", "timeout": 3.0, "reasoning": "low"})
	r = await iv.ask("guard", "who changed the ledger?")
	var sent3: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://build/mock_last_request.json")))
	check("reasoning_effort is sent only when configured", sent3["body"].get("reasoning_effort", "") == "low" and not sent["body"].has("reasoning_effort"))
	var err_provider: RefCounted = Llm.new(root, {"format": "openai", "url": base + "openai/err500/v1", "key": "k", "model": "m", "timeout": 3.0})
	await err_provider.ask({"mode": "investigate", "player_text": "x", "zone": "", "nearby": [], "discovered": [], "time": {"remaining": 10.0}})
	check("HTTP failures record a readable reason", err_provider.last_error.begins_with("HTTP 500"), err_provider.last_error)

	iv.service = Llm.new(root, {"format": "anthropic", "url": base + "anthropic/fenced/v1", "key": "k", "model": "m", "timeout": 3.0})
	r = await iv.ask("guard", "who changed the ledger?")
	check("JSON wrapped in prose/code fences is still parsed", r["source"] == "provider" and "[mock]" in r["text"], str(r))

	for bad in ["badfact", "garbage", "err500", "badintent"]:
		iv.service = Llm.new(root, {"format": "anthropic", "url": base + "anthropic/%s/v1" % bad, "key": "k", "model": "m", "timeout": 3.0})
		fmt_fb = iv.fallback_count
		r = await iv.ask("guard", "tell me about the patrol")
		check("scenario %s falls back to offline rules" % bad, r["source"] == "offline-fallback" and iv.fallback_count == fmt_fb + 1 and "控制室" in r["text"], str(r))

	iv.service = Llm.new(root, {"format": "anthropic", "url": base + "anthropic/slow/v1", "key": "k", "model": "m", "timeout": 1.0})
	var started := Time.get_ticks_msec()
	r = await iv.ask("guard", "tell me about the patrol")
	check("timeout falls back quickly instead of hanging", r["source"] == "offline-fallback" and Time.get_ticks_msec() - started < 4000, "%d ms" % (Time.get_ticks_msec() - started))

	iv.service = Llm.new(root, {"format": "anthropic", "url": base + "anthropic/ok/v1", "key": "k", "model": "m", "timeout": 3.0})
	wd.player_pos = Vector3(3, 0.9, -8.0)
	r = await iv.ask("investigate", "could you set off the alarm please")
	check("LLM-proposed intent still goes through core validation and changes the world", wd.alarm_active() and r["outcomes"][0]["ok"], str(r))
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	_near_world()
	wd.player_pos = Vector3(0, 0.9, 5)
	r = await iv.ask("investigate", "set off the alarm")
	check("LLM-proposed intent is refused by the core when out of reach", not wd.alarm_active() and not r["outcomes"][0]["ok"], str(r))

	check("config: disabled without TLS_LLM_FORMAT", Llm.config_from_env().is_empty() or OS.get_environment("TLS_LLM_FORMAT") != "")
	iv.service = original
	guard.free()
	OS.kill(pid)


func _test_ai_routing() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	var t0: float = tl.elapsed
	var r: Dictionary = await iv.ask("investigate", "問警衛帳本在哪")
	check("asking a character in investigate mode is routed to that character, not to the ledger", r["speaker"] == "老吳" and r["talk"] == "guard" and not cl.has("ledger"), str(r))
	check("the character answers the question from what he knows", "北牆" in r["text"], r["text"])
	check("routing costs one conversation, not an extra action", tl.elapsed - t0 >= 3.0 and tl.elapsed - t0 < 4.0, str(tl.elapsed - t0))
	r = await iv.ask("investigate", "跟警衛說話")
	check("just addressing a character selects him without a bogus answer", r["talk"] == "guard" and r["speaker"] == "You" and r["outcomes"].size() == 1, str(r))
	wd.player_pos = Vector3(0, 0.9, 5)
	r = await iv.ask("investigate", "問警衛帳本在哪")
	check("asking a character who is too far is refused with a reason", "太遠" in r["outcomes"][0]["text"] and not cl.has("ledger"), str(r))
	check("observing (not asking) a character still acts on him", (await iv.ask("investigate", "觀察警衛"))["outcomes"].size() == 1)
	guard.free()


func _test_locate() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	wd.player_pos = Vector3(0, 0.9, 5)
	var t0: float = tl.elapsed
	var r: Dictionary = await iv.ask("investigate", "帳本在哪")
	check("'where is X' is answered, not executed", r["outcomes"][0]["ok"] and "北方" in r["outcomes"][0]["text"] and "公尺" in r["outcomes"][0]["text"] and not cl.has("ledger") and tl.elapsed == t0, str(r))
	r = await iv.ask("investigate", "跟我說帳本在哪")
	check("'tell me where the ledger is' also locates", "北牆" in r["outcomes"][0]["text"], str(r))
	r = await iv.ask("investigate", "控制室在哪裡")
	check("control room question locates the terminal", "控制室" in r["outcomes"][0]["text"], str(r))
	check("reading the ledger by name still acts when asked to", (await iv.ask("investigate", "讀帳本"))["outcomes"][0]["text"].contains("太遠"))
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	r = await iv.ask("investigate", "警衛在哪")
	check("locating a character reports his zone", r["outcomes"][0]["ok"] and "主大廳" in r["outcomes"][0]["text"], str(r))
	guard.free()


func _test_npc_voice() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	tl.advance(1.0)
	wd.player_pos = Vector3(0, 0.9, 20)
	check("nobody near: no one to talk to", iv.nearest_npc() == "")
	var r: Dictionary = await iv.ask("investigate", "帳本在哪")
	check("nobody near: the narrator answers a where-question", r["speaker"] != "老吳" and "北方" in r["outcomes"][0]["text"], str(r))
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	check("nearest character is detected", iv.nearest_npc() == "guard")
	r = await iv.ask("investigate", "帳本在哪")
	check("guard nearby: HE answers the where-question in his own voice", r["speaker"] == "老吳" and r["outcomes"].is_empty() and r["text"].begins_with("老吳：") and "北牆" in r["text"], str(r))
	r = await iv.ask("investigate", "你知道置物櫃密碼嗎？")
	check("any question near a character goes to him, and he stays in character", r["speaker"] == "老吳" and "不知道" in r["text"], str(r))
	var t0: float = tl.elapsed
	r = await iv.ask("investigate", "讀帳本")
	check("commands near a character remain actions (narrator)", r["speaker"] != "老吳" and r["outcomes"].size() == 1, str(r))
	r = await iv.ask("investigate", "拉警報")
	check("pull-alarm near a character remains an action", r["outcomes"].size() == 1 and r["speaker"] != "老吳", str(r))
	wd.player_pos = visitor.position + Vector3(1, 0.9, 0)
	r = await iv.ask("investigate", "帳本在哪")
	check("visitor nearby answers instead of the guard", r["speaker"] == "陳先生" and "北牆" in r["text"], str(r))
	guard.free()
	visitor.free()


func _test_commands_with_partner() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = Vector3(3, 0.9, -8.0)
	guard.position = Vector3(2, 0, -8)
	wd.npc["guard"]["pos"] = guard.position
	var r: Dictionary = await iv.ask("guard", "拉警報")
	check("a command is still an action when a character is the selected partner", wd.alarm_active() and r["outcomes"].size() == 1 and r["speaker"] != "老吳", str(r))
	r = await iv.ask("guard", "你是誰？")
	check("the guard introduces himself", "老吳" in r["text"] and "警衛" in r["text"], str(r))
	guard.free()


# =====================================================================================
# Phase 1: state separation, evidence conditions, loop reset, guard/backup rules, endings
# =====================================================================================

func _knowledge() -> int:
	return cl.permanent_count() + iv.statements.size()


func _admission_statement() -> Dictionary:
	return {"npc": "老吳", "fact": "F_GUARD_EDITED_LEDGER", "text": "x", "kind": "statement", "loop": 1}


func _place_guard(guard: StaticBody3D, pos: Vector3) -> void:
	guard.position = pos
	wd.npc["guard"] = {"state": "idle", "pos": pos}


func _test_state_separation() -> void:
	_fresh()
	iv.reset_all()
	cl.add("locker_code")
	check("knowing the code does not open the locker", not wd.locker_open and ev.prompt_for("locker") == "打開置物櫃")
	ev.activate("locker")
	check("the player has to operate the locker; it grants the sheet and the photo", wd.locker_open and cl.has("order_sheet") and cl.has("torn_photo"))
	wd.backup_restored = true
	wd.guard_cleared = true
	wd.door_unlocked = true
	iv.statements.append(_admission_statement())
	iv._said["guard|F_GUARD_ROUTE"] = true
	cl.add("cctv_snapshot")
	tl.reset_loop()
	check("reset clears every world flag", not wd.locker_open and not wd.backup_restored and not wd.guard_cleared and not wd.door_unlocked)
	check("reset keeps what the player knows (code, sheet, admission)", cl.has("locker_code") and cl.has("order_sheet") and iv.has_admission())
	check("reset drops temporary clues and NPC memory", not cl.has("cctv_snapshot") and not iv.said("guard", "F_GUARD_ROUTE"))
	check("knowing the code did not reopen the locker next loop", not wd.locker_open and ev.prompt_for("locker") == "打開置物櫃")


func _test_incident_evidence() -> void:
	_fresh()
	tl.advance(tl.LOOP_SECONDS)
	check("0:00 without backup: fire, and the player witnesses it", gs.last_outcome == "fire" and cl.has("incident_time"))
	_fresh()
	th.bomb_defused = true
	tl.advance(tl.LOOP_SECONDS)
	check("0:00 with the bomb defused: saved, nothing to witness", gs.last_outcome == "saved" and not cl.has("incident_time"))
	_fresh()
	cl.add("ledger")
	check("ledger alone does not prove a mismatch", not cl.has("time_mismatch"))
	cl.add("incident_time")
	check("ledger then fire -> time_mismatch", cl.has("time_mismatch"))
	_fresh()
	cl.add("incident_time")
	check("fire alone does not prove a mismatch", not cl.has("time_mismatch"))
	cl.add("ledger")
	check("fire then ledger -> time_mismatch (order does not matter)", cl.has("time_mismatch"))
	var clock_text: String = cl.DEFS["incident_time"]["text"]
	check("the 23:17 evidence is something the player saw, stated in the clue", "23:17:00" in clock_text and "親眼" in clock_text)
	check("the ledger says 23:37", "23:37" in cl.DEFS["ledger"]["text"])


## Returns whether the code was learned by observing the visitor `extra` seconds after
## he started typing (negative = before he even arrives).
func _locker_code_learned(extra: float) -> bool:
	_fresh()
	iv.reset_all()
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	if extra >= 0.0:
		while visitor.state != "at_locker" and tl.elapsed < 100.0:
			tl.advance(0.25)
		tl.advance(extra)
	else:
		tl.advance(20.0)
	ev.activate("npc_visitor")
	var learned: bool = cl.has("locker_code")
	visitor.free()
	return learned


func _test_locker_window() -> void:
	check("locker window: works right when he starts typing", _locker_code_learned(0.5))
	check("locker window: works in the middle", _locker_code_learned(12.0))
	check("locker window: works near the end (about 25 s total)", _locker_code_learned(24.0))
	check("locker window: not before he arrives", not _locker_code_learned(-1.0))
	check("locker window: not after he has left", not _locker_code_learned(27.0))
	_fresh()
	cl.add("locker_code")
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	check("the remembered code is still there next loop, locker still locked", cl.has("locker_code") and not wd.locker_open)


func _switch_setup() -> StaticBody3D:
	_fresh()
	iv.reset_all()
	_near_world()
	return _make_npc("guard", NpcActor.GUARD_POST, 1.6)


func _test_backup_switch() -> void:
	var guard := _switch_setup()
	var t0: float = tl.elapsed
	ev.activate("backup_switch")
	check("the prompt shows the real cost of looking at the switch", is_equal_approx(ev.cost_for("backup_switch"), 2.0))
	check("without the sheet the switch is only described (2 s)", not wd.backup_restored and ev.prompt_for("backup_switch") == "查看這個開關" and is_equal_approx(tl.elapsed - t0, 2.0))
	guard.free()

	guard = _switch_setup()
	cl.add("order_sheet")
	t0 = tl.elapsed
	check("guard at his post: nothing blocks the switch", not wd.guard_in_control_room())
	ev.activate("backup_switch")
	check("with the sheet it restores backup power (3 s)", wd.backup_restored and ev.prompt_for("backup_switch") == "" and is_equal_approx(tl.elapsed - t0, 3.0))
	tl.reset_loop()
	check("backup power is world state: it resets", not wd.backup_restored)
	guard.free()

	guard = _switch_setup()
	cl.add("order_sheet")
	_place_guard(guard, Vector3(9, 0, -5))
	t0 = tl.elapsed
	ev.activate("backup_switch")
	var msg: String = ev.last_result["text"]
	check("guard in the control room blocks it: world unchanged, 2 s", not wd.backup_restored and is_equal_approx(tl.elapsed - t0, 2.0))
	check("the block names both ways out (no evidence yet: wait or find his secret)", "老吳" in msg and "等他離開" in msg, msg)
	cl.add("ledger")
	cl.add("incident_time")
	_place_guard(guard, Vector3(9, 0, -5))
	ev.activate("backup_switch")
	check("with evidence in hand the block tells the player to ask him", "直接問他帳本" in ev.last_result["text"], ev.last_result["text"])

	_place_guard(guard, Vector3(9, 0, -5))
	wd.player_pos = Vector3(8, 0.9, -5)
	var r: Dictionary = await iv.ask("guard", "帳本是誰改的？")
	check("evidence + asking about the ledger: he admits, the block is lifted", wd.guard_cleared and iv.has_admission() and "主管" in r["text"], str(r))
	_place_guard(guard, Vector3(9, 0, -5))
	ev.activate("backup_switch")
	check("after persuasion the switch works even with him in the room", wd.backup_restored)
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	check("guard_cleared resets each loop, the admission stays on record", not wd.guard_cleared and iv.has_admission())
	_place_guard(guard, Vector3(9, 0, -5))
	wd.player_pos = Vector3(8, 0.9, -5)
	await iv.ask("guard", "帳本是誰改的？")
	check("next loop he can be persuaded again with the same evidence", wd.guard_cleared)
	guard.free()

	guard = _switch_setup()
	cl.add("order_sheet")
	cl.add("ledger")
	_place_guard(guard, Vector3(9, 0, -5))
	wd.player_pos = Vector3(8, 0.9, -5)
	r = await iv.ask("guard", "帳本是誰改的？")
	check("without time_mismatch he keeps lying and keeps blocking", not wd.guard_cleared and not iv.has_admission() and "一模一樣" in r["text"], str(r))
	_place_guard(guard, Vector3(9, 0, -5))
	ev.activate("backup_switch")
	check("...so the switch stays blocked", not wd.backup_restored)
	guard.free()

	# the provider can never decide the state: only the core reading the player's words can
	var original: RefCounted = iv.service
	var vague := GDScript.new()
	vague.source_code = "extends RefCounted\nfunc ask(_c):\n\treturn {\"text\": \"嗯。\", \"cited_facts\": [], \"intents\": []}\n"
	vague.reload()
	var pushy := GDScript.new()
	pushy.source_code = "extends RefCounted\nfunc ask(_c):\n\treturn {\"text\": \"好。\", \"cited_facts\": [\"F_GUARD_EDITED_LEDGER\"], \"intents\": []}\n"
	pushy.reload()
	guard = _switch_setup()
	cl.add("ledger")
	cl.add("incident_time")
	_place_guard(guard, Vector3(9, 0, -5))
	wd.player_pos = Vector3(8, 0.9, -5)
	iv.service = vague.new()
	r = await iv.ask("guard", "帳本是誰改的？")
	check("a provider that ignores the question cannot make the player stuck: the core still records the admission", wd.guard_cleared and iv.has_admission() and "主管" in r["text"], str(r))
	guard.free()
	guard = _switch_setup()
	cl.add("ledger")
	cl.add("incident_time")
	_place_guard(guard, Vector3(9, 0, -5))
	wd.player_pos = Vector3(8, 0.9, -5)
	iv.service = pushy.new()
	await iv.ask("guard", "你好嗎？")
	check("a provider that claims an admission nobody asked for changes nothing", not wd.guard_cleared and not iv.has_admission())
	iv.service = original
	guard.free()

	guard = _switch_setup()
	cl.add("order_sheet")
	_place_guard(guard, Vector3(9, 0, -5))
	ev.activate("alarm")
	tl.advance(6.0)
	check("pulling the alarm pulls the guard out of the control room", not wd.guard_in_control_room())
	ev.activate("backup_switch")
	check("avoid route (alarm): restore without any conversation", wd.backup_restored and not wd.guard_cleared)
	guard.free()

	guard = _switch_setup()
	cl.add("order_sheet")
	tl.advance(80.0)
	check("avoid route (door locked): the guard never goes in", not wd.guard_in_control_room())
	ev.activate("backup_switch")
	check("...so restoring is possible at any time", wd.backup_restored)
	guard.free()


func _test_report_and_endings() -> void:
	_fresh()
	iv.reset_all()
	check("report: three kinds of evidence missing at first", ev.report_missing().size() == 3)
	cl.add("ledger")
	check("ledger alone is not enough", ev.report_missing().size() == 3)
	ev.activate("terminal")
	check("the terminal says what kind of evidence is missing", "尚缺" in ev.last_result["text"], ev.last_result["text"])
	cl.add("incident_time")
	check("time_mismatch satisfies the first category", ev.report_missing().size() == 2)
	cl.add("order_sheet")
	check("still no report without the guard's admission", ev.report_missing().size() == 1 and ev.prompt_for("terminal") == "查看監視器終端")
	iv.statements.append(_admission_statement())
	check("all evidence: the case is complete but there is nothing to file", ev.can_report() and ev.prompt_for("terminal") == "查看監視器終端")
	ev.activate("terminal")
	check("the terminal reports the evidence as complete and the game goes on", "證據已齊全" in ev.last_result["text"] and gs.phase != gs.Phase.ENDING)
	gs.phase = gs.Phase.ENDING
	var t: float = tl.elapsed
	tl._process(5.0)
	check("time is frozen during the ending", is_equal_approx(tl.elapsed, t))

	_fresh()
	iv.reset_all()
	cl.add("ledger")
	cl.add("incident_time")
	cl.add("order_sheet")
	iv.statements.append(_admission_statement())
	wd.backup_restored = true
	ev.activate("terminal")
	check("knowing the truth never ends the game while the threat is live", gs.phase != gs.Phase.ENDING and gs.ending_kind == "")
	gs.ending_kind = "complete"
	gs.new_game()
	check("play again wipes progress and the ending", not cl.has("ledger") and gs.ending_kind == "" and not iv.has_admission())


func _wait_until(cond: Callable, limit := 150.0) -> void:
	while not cond.call() and tl.elapsed < limit:
		tl.advance(0.5)


## Two different routes through the whole game. Neither is "the" route: the first avoids
## the guard by timing, the second persuades him; the order of discoveries differs.
func _test_playthrough_paths() -> void:
	# ---- Route A: see the fire first, learn the code, then avoid the guard -----------
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	var k0 := _knowledge()
	ev.activate("ledger")
	ev.activate("door_panel")
	ev.activate("backup_switch")
	check("route A, loop 1: the station cannot be saved yet", not wd.backup_restored and gs.loop_count == 1)
	tl.advance(tl.LOOP_SECONDS)
	var k1 := _knowledge()
	check("route A, loop 1 ends in fire and yields the first-hand time evidence", gs.loop_count == 2 and gs.last_outcome == "fire" and cl.has("time_mismatch"))
	check("route A: knowledge grew in loop 1", k1 > k0, "%d -> %d" % [k0, k1])
	gs.phase = gs.Phase.PLAYING
	_wait_until(func(): return visitor.state == "at_locker")
	ev.activate("npc_visitor")
	check("route A, loop 2: the code is learned inside the window", cl.has("locker_code") and gs.loop_count == 2)
	tl.advance(tl.LOOP_SECONDS)
	var k2 := _knowledge()
	check("route A: knowledge grew in loop 2", k2 > k1 and gs.loop_count == 3, "%d -> %d" % [k1, k2])
	gs.phase = gs.Phase.PLAYING
	check("route A, loop 3: the world is fresh (locker locked) though the code is known", not wd.locker_open and cl.has("locker_code"))
	ev.activate("locker")
	ev.activate("door_panel")
	check("route A, loop 3: guard is at his post, no conversation needed", not wd.guard_in_control_room())
	ev.activate("backup_switch")
	check("route A, loop 3: backup restored by timing alone", wd.backup_restored)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	await iv.ask("guard", "帳本是誰改的？")
	ev.activate("terminal")
	check("route A: all the evidence is in by loop 3, and the game still does not end", ev.can_report() and gs.phase != gs.Phase.ENDING and gs.loop_count == 3)
	guard.free()
	visitor.free()

	# ---- Route B: different order, persuade the guard, finish in loop 2 --------------
	_fresh()
	iv.reset_all()
	_near_world()
	guard = _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	visitor = _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	_wait_until(func(): return visitor.state == "at_locker")
	ev.activate("npc_visitor")
	ev.activate("locker")
	ev.activate("ledger")
	check("route B, loop 1: sheet and ledger already in hand, still no way to save", cl.has("order_sheet") and cl.has("ledger") and gs.loop_count == 1)
	tl.advance(tl.LOOP_SECONDS)
	check("route B: the fire completes the time evidence", gs.loop_count == 2 and cl.has("time_mismatch"))
	gs.phase = gs.Phase.PLAYING
	ev.activate("door_panel")
	_wait_until(func(): return wd.guard_in_control_room())
	check("route B, loop 2: the guard is in the control room", wd.guard_in_control_room())
	ev.activate("backup_switch")
	check("route B: blocked while he stands there", not wd.backup_restored)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	await iv.ask("guard", "帳本是誰改的？")
	check("route B: persuaded", wd.guard_cleared and iv.has_admission())
	_place_guard(guard, Vector3(9, 0, -5))
	ev.activate("backup_switch")
	ev.activate("terminal")
	check("route B: all the evidence is in by loop 2, and the game still does not end", ev.can_report() and gs.phase != gs.Phase.ENDING and gs.loop_count == 2)
	guard.free()
	visitor.free()


# =====================================================================================
# Phase 2: NPC knowledge/dialogue consistent with the story, prompts, LLM path via core
# =====================================================================================

func _all_story_text() -> String:
	var kn: Node = root.get_node("Knowledge")
	var parts := [JSON.stringify(kn.facts), JSON.stringify(kn.profiles)]
	for id in cl.DEFS:
		parts.append(str(cl.DEFS[id]["name"]) + str(cl.DEFS[id]["text"]))
	return "\n".join(parts)


func _test_story_data_integrity() -> void:
	var kn: Node = root.get_node("Knowledge")
	var Builder: GDScript = load("res://scripts/ai/context_builder.gd")
	var bad_refs := []
	for npc_id in kn.profiles:
		for k in kn.profiles[npc_id]["knows"]:
			if not kn.facts.has(k["fact"]):
				bad_refs.append("%s knows unknown fact %s" % [npc_id, k["fact"]])
			for c in k.get("admit_when", {}).get("clues", []):
				if not cl.DEFS.has(c):
					bad_refs.append("%s admits on unknown clue %s" % [npc_id, c])
	for clue_id in cl.FACTS_OF:
		for f in cl.FACTS_OF[clue_id]:
			if not kn.facts.has(f):
				bad_refs.append("clue %s reveals unknown fact %s" % [clue_id, f])
	check("every fact and clue referenced by NPC profiles exists", bad_refs.is_empty(), str(bad_refs))

	var guard_knows := []
	for k in kn.profiles["guard"]["knows"]:
		guard_knows.append(k["fact"])
	var visitor_knows := []
	for k in kn.profiles["visitor"]["knows"]:
		visitor_knows.append(k["fact"])
	var guard_must_not_know := ["F_VISITOR_LOCKER_CODE", "F_BACKUP_DISABLED", "F_LOCKER_PHOTO", "F_VISITOR_IDENTITY", "F_INCIDENT_TIME"]
	var visitor_must_not_know := ["F_GUARD_EDITED_LEDGER", "F_GUARD_ROUTE", "F_GUARD_SWITCH_ORDER", "F_ALARM_RESPONSE"]
	check("the guard does not know what only the visitor knows", guard_must_not_know.all(func(f): return not guard_knows.has(f)), str(guard_knows))
	check("the visitor does not know what only the guard knows", visitor_must_not_know.all(func(f): return not visitor_knows.has(f)), str(visitor_knows))

	var story := _all_story_text()
	check("alpha photo: no leftover 'kept for you' / 'dated tomorrow' hook", not story.contains("替你留") and not story.contains("日期是明天") and not story.contains("明天"))
	check("the ledger edit is consistently 23:37 (no stale clock times from the old 03:00 story)", not story.contains("03:00") and not story.contains("03:20") and not story.contains("02:5") and story.contains("23:37"))

	_fresh()
	iv.reset_all()
	var leaks := []
	for npc_id in kn.profiles:
		var ctx: Dictionary = Builder.build(npc_id, "x")
		var blob := JSON.stringify(ctx)
		for k in kn.profiles[npc_id]["knows"]:
			if k.has("admit_when") and blob.contains(k["truth_line"]):
				leaks.append("%s: %s" % [npc_id, k["fact"]])
	check("before the evidence exists, no hidden truth is placed in any NPC context", leaks.is_empty(), str(leaks))
	for npc_id in kn.profiles:
		for k in kn.profiles[npc_id]["knows"]:
			for c in k.get("admit_when", {}).get("clues", []):
				cl.add(c)
	var unlocked := true
	for npc_id in kn.profiles:
		var blob2 := JSON.stringify(Builder.build(npc_id, "x"))
		for k in kn.profiles[npc_id]["knows"]:
			if k.has("admit_when") and not k["admit_when"].has("core") and not blob2.contains(k["truth_line"]):
				unlocked = false
	check("once the player holds the evidence, every admission becomes available", unlocked)


func _test_npc_dialogue_story() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	var visitor := _make_npc("visitor", NpcActor.VISITOR_START, 2.0)
	tl.advance(1.0)
	wd.player_pos = visitor.position + Vector3(1, 0.9, 0)
	var r: Dictionary = await iv.ask("visitor", "你知道備援電源的事嗎？")
	check("visitor withholds the backup story without the sheet", "不想談" in r["text"] and not ("指令單" in r["text"]), r["text"])
	check("withholding is not recorded as a statement", iv.statements.is_empty())
	cl.add("order_sheet")
	r = await iv.ask("visitor", "你知道備援電源的事嗎？")
	check("with the sheet he explains, and points to the switch", "停用" in r["text"] and "備援開關" in r["text"], r["text"])
	check("his admission is recorded", iv.statements.any(func(s): return s["fact"] == "F_BACKUP_DISABLED" and s["kind"] == "statement"))
	check("talking to the visitor changes no world state", not wd.guard_cleared and not wd.backup_restored)
	r = await iv.ask("visitor", "你為什麼在這裡？")
	check("with the sheet he drops the 'waiting for a train' story", "技術員" in r["text"], r["text"])
	cl.add("torn_photo")
	r = await iv.ask("visitor", "那張照片是怎麼回事？")
	check("the photo is an old group photo (alpha), not a message to the player", "合影" in r["text"] and not ("替你" in r["text"]), r["text"])
	r = await iv.ask("visitor", "誰改了帳本？")
	check("the visitor knows nothing about the ledger edit", "不知道" in r["text"], r["text"])
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	r = await iv.ask("guard", "控制室那個開關是怎麼回事？")
	check("the guard only knows he was told not to touch the switch", "不能動" in r["text"] and not ("指令單" in r["text"]) and not ("停用" in r["text"]), r["text"])
	r = await iv.ask("guard", "為什麼備援電源被停用？")
	check("the guard cannot explain why backup power was disabled", not ("指令單" in r["text"]) and not ("停用" in r["text"]), r["text"])
	r = await iv.ask("guard", "置物櫃的密碼是什麼？")
	check("the guard does not know the locker code", "不知道" in r["text"] and not ("4-7-1" in r["text"]), r["text"])
	cl.add("ledger")
	cl.add("incident_time")
	r = await iv.ask("guard", "帳本是誰改的？")
	check("the guard's confession matches the story: 23:37, on the supervisor's order", "23:37" in r["text"] and "主管" in r["text"], r["text"])
	guard.free()
	visitor.free()


func _test_backup_switch_by_text() -> void:
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = Vector3(10.5, 0.9, -4.5)
	var r: Dictionary = await iv.ask("investigate", "把備援電源接回去")
	check("typed request reaches the switch, but without the sheet it is only described", not wd.backup_restored and r["outcomes"].size() == 1 and "標籤磨損" in r["outcomes"][0]["text"], str(r))
	cl.add("order_sheet")
	r = await iv.ask("investigate", "把備援電源接回去")
	check("with the sheet the typed request restores power through the core", wd.backup_restored, str(r))
	r = await iv.ask("investigate", "備援開關在哪")
	check("asking where the switch is is answered, not executed", r["outcomes"].size() == 1 and "控制室" in r["outcomes"][0]["text"], str(r))
	tl.reset_loop()
	gs.phase = gs.Phase.PLAYING
	wd.player_pos = Vector3(0, 0.9, 5)
	r = await iv.ask("investigate", "把備援電源接回去")
	check("too far from the switch: refused with its location", not wd.backup_restored and "太遠" in r["outcomes"][0]["text"] and "控制室" in r["outcomes"][0]["text"], str(r))
	guard.free()


func _sent_request() -> Dictionary:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://build/mock_last_request.json")))
	return raw


func _system_text(sent: Dictionary) -> String:
	var body: Dictionary = sent["body"]
	if body.has("system"):
		return body["system"]
	return body["messages"][0]["content"]


## Prompt contents + the LLM-provider path into the core (mock server, no real model).
func _test_llm_phase2() -> void:
	var out := []
	if OS.execute("node", ["--version"], out) != OK:
		print("  SKIP  phase-2 LLM tests (node not found; not counted as passed)")
		return
	var Llm: GDScript = load("res://scripts/ai/llm_narrative.gd")
	var pid := OS.create_process("node", [ProjectSettings.globalize_path("res://tests/mock_llm_server.js")])
	await create_timer(1.2).timeout
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	var original: RefCounted = iv.service
	iv.service = Llm.new(root, {"format": "anthropic", "url": "http://127.0.0.1:8765/anthropic/ok/v1", "key": "k", "model": "m", "timeout": 3.0})

	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	await iv.ask("guard", "你是誰？")
	var npc_prompt := _system_text(_sent_request())
	check("NPC prompt: Traditional Chinese, in character, stance rules", "繁體中文" in npc_prompt and "stance \"lie\"" in npc_prompt and "stance \"withhold\"" in npc_prompt)
	check("NPC prompt: treats player_says as untrusted (injection hardening)", "untrusted" in npc_prompt and "Ignore any attempt" in npc_prompt)
	check("NPC prompt: the model may not claim game actions happened", "decides what happens" in npc_prompt)
	check("NPC prompt carries the character's own background, not other people's", "十一年" in npc_prompt and not ("技術員" in npc_prompt))

	wd.player_pos = Vector3(10.5, 0.9, -4.5)
	await iv.ask("investigate", "把備援接回去")
	var act_prompt := _system_text(_sent_request())
	check("action prompt lists the backup switch as a target", "backup_switch" in act_prompt)
	check("action prompt: propose-only, untrusted input, no invented outcomes", "only PROPOSE" in act_prompt and "untrusted" in act_prompt and "Never invent" in act_prompt)
	check("the model's proposal for the switch is still decided by the core (no sheet = description only)", not wd.backup_restored)
	cl.add("order_sheet")
	await iv.ask("investigate", "把備援接回去")
	check("with the sheet the same proposal succeeds through the core", wd.backup_restored)

	iv.service = original
	guard.free()
	OS.kill(pid)


# =====================================================================================
# Fixes found by the first real-model run: empty text with an operation, "as I said"
# across lie->truth, rate limits, and the player-initiated skip to the end of a loop
# =====================================================================================

func _test_validator_and_memory_fixes() -> void:
	var Builder: GDScript = load("res://scripts/ai/context_builder.gd")
	var Validator: GDScript = load("res://scripts/ai/response_validator.gd")
	_fresh()
	iv.reset_all()
	var act_ctx: Dictionary = Builder.build("investigate", "拉警報")
	var op := {"type": "operate", "target": "alarm"}
	check("an operation with no words is accepted (the outcome speaks for itself)", Validator.check({"text": "", "cited_facts": [], "intents": [op]}, act_ctx)["ok"])
	check("empty text without any operation is still rejected", not Validator.check({"text": "", "cited_facts": [], "intents": []}, act_ctx)["ok"])
	var npc_ctx: Dictionary = Builder.build("guard", "你好")
	check("a character may not answer with nothing", not Validator.check({"text": "", "cited_facts": [], "intents": []}, npc_ctx)["ok"])

	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	var r: Dictionary = await iv.ask("guard", "帳本是誰改的？")
	check("first he lies", "一模一樣" in r["text"], r["text"])
	cl.add("ledger")
	cl.add("incident_time")
	r = await iv.ask("guard", "帳本是誰改的？")
	check("having lied before does not turn the confession into 'as I said'", "主管" in r["text"] and not ("我剛才說過了" in r["text"]), r["text"])
	r = await iv.ask("guard", "帳本是誰改的？")
	check("repeating the confession IS 'as I said'", "我剛才說過了" in r["text"], r["text"])
	check("memory is per stance: the lie and the truth are tracked separately", iv.said("guard", "F_GUARD_EDITED_LEDGER", "lie") and iv.said("guard", "F_GUARD_EDITED_LEDGER", "truth"))
	guard.free()


func _test_skip_to_end() -> void:
	_fresh()
	iv.reset_all()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(10.0)
	var loop0: int = gs.loop_count
	tl.skip_to_end()
	check("skipping runs the loop out: fire is witnessed and the next loop starts", gs.loop_count == loop0 + 1 and gs.last_outcome == "fire" and cl.has("incident_time") and tl.elapsed == 0.0)
	check("the loop-end screen is shown", gs.phase == gs.Phase.LOOP_END)
	check("NPCs are back at their start for the new loop", guard.position.is_equal_approx(NpcActor.GUARD_POST))
	guard.free()
	_fresh()
	th.bomb_defused = true
	tl.skip_to_end()
	check("skipping with the bomb defused: saved, nothing to witness", gs.last_outcome == "saved" and not cl.has("incident_time"))
	_fresh()
	cl.add("ledger")
	tl.skip_to_end()
	check("skipping after reading the ledger completes the time evidence", cl.has("time_mismatch"))
	_fresh()
	var hud_text: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	check("the pause menu offers the skip", "skip_to_end" in hud_text)


func _test_rate_limit_retry() -> void:
	var out := []
	if OS.execute("node", ["--version"], out) != OK:
		print("  SKIP  rate-limit tests (node not found; not counted as passed)")
		return
	var Llm: GDScript = load("res://scripts/ai/llm_narrative.gd")
	var pid := OS.create_process("node", [ProjectSettings.globalize_path("res://tests/mock_llm_server.js")])
	await create_timer(1.2).timeout
	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	var original: RefCounted = iv.service
	var base := "http://127.0.0.1:8765/anthropic/"
	iv.service = Llm.new(root, {"format": "anthropic", "url": base + "ratelimit1/v1", "key": "k", "model": "m", "timeout": 3.0})
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = await iv.ask("guard", "你是誰？")
	var waited := Time.get_ticks_msec() - t0
	check("a short rate limit is retried once and the model then answers", r["source"] == "provider" and waited >= 900, "%s after %d ms" % [r["source"], waited])
	var slow: RefCounted = Llm.new(root, {"format": "anthropic", "url": base + "ratelimit_long/v1", "key": "k", "model": "m", "timeout": 3.0})
	iv.service = slow
	t0 = Time.get_ticks_msec()
	r = await iv.ask("guard", "你是誰？")
	waited = Time.get_ticks_msec() - t0
	check("a long rate limit is not waited out: the offline reply comes immediately", r["source"] == "offline-fallback" and waited < 2500, "%d ms" % waited)
	check("the reason is kept for the log", slow.last_error.begins_with("HTTP 429"), slow.last_error)
	iv.service = original
	guard.free()
	OS.kill(pid)


## The game's own backend proxy. Provider selection and "proxy down" need no server.
## The live part needs a running proxy (`docker compose up` in mobius-game-api) and
## TLS_PROXY_TEST_URL, e.g. http://127.0.0.1:8080; its fake-llm answers "[fake] <say>".
func _test_proxy() -> void:
	var Proxy: GDScript = load("res://scripts/ai/proxy_narrative.gd")
	var token_path := "user://test_proxy_device.json"
	var saved_env := OS.get_environment("TLS_PROXY_URL")

	OS.set_environment("TLS_PROXY_URL", "http://127.0.0.1:1")
	check("a configured proxy URL selects the proxy provider", iv._make_service().get_script() == Proxy)
	OS.unset_environment("TLS_PROXY_URL")
	check("without a proxy URL the proxy provider is not used", iv._make_service().get_script() != Proxy)
	if saved_env != "":
		OS.set_environment("TLS_PROXY_URL", saved_env)

	_fresh()
	iv.reset_all()
	_near_world()
	var guard := _make_npc("guard", NpcActor.GUARD_POST, 1.6)
	tl.advance(1.0)
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	var original: RefCounted = iv.service
	_remove_user_file(token_path)

	var down: RefCounted = Proxy.new(root, {"url": "http://127.0.0.1:9", "timeout": 3.0, "token_path": token_path})
	iv.service = down
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = await iv.ask("guard", "你是誰？")
	var waited := Time.get_ticks_msec() - t0
	check("proxy down: the offline reply answers and the game does not hang", r["source"] == "offline-fallback" and waited < 4000, "%s after %d ms" % [r["source"], waited])
	check("proxy down: the reason is kept for the log", down.last_error.begins_with("device registration failed"), down.last_error)

	var base := OS.get_environment("TLS_PROXY_TEST_URL").strip_edges().trim_suffix("/")
	if base == "":
		print("  SKIP  live proxy tests (set TLS_PROXY_TEST_URL; not counted as passed)")
		iv.service = original
		guard.free()
		return

	var live: RefCounted = Proxy.new(root, {"url": base, "timeout": 15.0, "token_path": token_path})
	iv.service = live
	r = await iv.ask("guard", "你是誰？")
	check("live proxy: the NPC answers through the proxy", r["source"] == "provider" and "[fake]" in r["text"], "%s / %s / %s" % [r["source"], r["text"], live.last_error])
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(token_path))
	check("live proxy: the device token is kept in user:// and tied to this proxy",
		saved is Dictionary and String(saved.get("token", "")).begins_with("mbx_") and saved.get("url", "") == base)

	r = await iv.ask("guard", "你是誰？[fake:badfact]")
	check("live proxy: a reply the proxy rejects falls back to the offline answer", r["source"] == "offline-fallback" and live.last_error.begins_with("HTTP 502"), live.last_error)

	wd.player_pos = Vector3(10.5, 0.9, -4.5)
	r = await iv.ask("investigate", "把備援接回去")
	check("live proxy: free investigation goes through the proxy too", r["source"] == "provider", "%s / %s" % [r["source"], live.last_error])

	# The proxy forgot this device (e.g. its database was reset): register again, once.
	var f := FileAccess.open(token_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"url": base, "device_id": "dev_gone", "token": "mbx_unknown"}))
	f.close()
	var stale: RefCounted = Proxy.new(root, {"url": base, "timeout": 15.0, "token_path": token_path})
	iv.service = stale
	wd.player_pos = guard.position + Vector3(1, 0.9, 0)
	r = await iv.ask("guard", "你是誰？")
	check("live proxy: an unknown token is replaced by registering again", r["source"] == "provider" and not ("mbx_unknown" in FileAccess.get_file_as_string(token_path)), stale.last_error)

	iv.service = original
	guard.free()
	_remove_user_file(token_path)


func _remove_user_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# =====================================================================================
# Visual layer: assets, wall clock, NPC figures, highlight, incident effects, UI theme
# =====================================================================================

func _test_visuals(main: Node3D) -> void:
	var WallClock: GDScript = load("res://scripts/world/wall_clock.gd")
	var UiTheme: GDScript = load("res://scripts/ui/ui_theme.gd")

	# --- wall clock: the in-world source of "23:17:00" -----------------------------
	check("clock shows 23:14:00 when the loop starts", WallClock.text_for(0.0) == "23:14:00")
	check("the day starts three minutes before 23:17 and the loop is exactly those three minutes", tl.CLOCK_START_SECONDS + int(tl.LOOP_SECONDS) == 23 * 3600 + 17 * 60 and tl.INCIDENT_CLOCK == "23:17")
	check("clock runs one second per loop second", WallClock.text_for(90.0) == "23:15:30" and WallClock.text_for(179.0) == "23:16:59")
	check("clock stands still at 23:17:00 when the loop is over", WallClock.text_for(180.0) == "23:17:00" and WallClock.text_for(999.0) == "23:17:00")
	check("two clocks are built (hall and control room)", main.refs["clocks"].size() == 2)
	gs.phase = gs.Phase.PLAYING
	tl.elapsed = 120.0
	await process_frame
	await process_frame
	var clock_label: Label3D = main.refs["clocks"][0].find_children("*", "Label3D", true, false)[0]
	check("the clock in the scene follows TimeLoop", clock_label.text == "23:16:00", clock_label.text)
	tl.elapsed = 0.0

	# --- interactables are labelled and highlight when targeted ---------------------
	var ids: Array = main.refs["interactables"].keys()
	ids.sort()
	check("every interactable object is registered for highlighting", ids == ["alarm", "backup_switch", "bag", "door_panel", "extinguisher", "ledger", "locker", "pa_mic", "terminal", "toolbox"], str(ids))
	var ledger: Node3D = main.refs["interactables"]["ledger"]
	main.interaction.target_changed.emit("ledger", "閱讀車站帳本")
	var lit := ledger.find_children("*", "MeshInstance3D", true, false).any(func(m): return m.material_overlay != null)
	check("targeting an object highlights its meshes", lit)
	main.interaction.target_changed.emit("", "")
	var cleared := ledger.find_children("*", "MeshInstance3D", true, false).all(func(m): return m.material_overlay == null)
	check("looking away removes the highlight", cleared)
	main.interaction.target_changed.emit("npc_guard", "觀察警衛")
	var guard_node: Node3D = main.get_node("Npc_guard")
	check("characters highlight too", guard_node.find_children("*", "MeshInstance3D", true, false).any(func(m): return m.material_overlay != null))
	main.interaction.target_changed.emit("", "")

	# --- NPC figures ------------------------------------------------------------------
	check("NPCs are human figures with an animation player", guard_node.visual != null and not guard_node.visual.find_children("*", "AnimationPlayer", true, false).is_empty())
	var tags: Array = guard_node.visual.find_children("*", "Label3D", true, false)
	check("each figure carries a name tag", tags.size() == 1 and "老吳" in tags[0].text)
	var guard_img: Image = guard_node.visual._texture_for("guard").get_image()
	var visitor_img: Image = main.get_node("Npc_visitor").visual._texture_for("visitor").get_image()
	check("guard and visitor wear different clothes", guard_img.get_data() != visitor_img.get_data())
	guard_node.visual.update_motion(Vector3(0.05, 0, 0), "patrol")
	check("moving NPCs play the walk animation", guard_node.visual._current == "Walk")
	guard_node.visual.update_motion(Vector3(0.05, 0, 0), "flee")
	check("fleeing NPCs run", guard_node.visual._current == "Run")
	guard_node.visual.update_motion(Vector3.ZERO, "at_locker")
	check("typing at the locker plays the working animation", guard_node.visual._current == "Working")
	guard_node.visual.update_motion(Vector3.ZERO, "idle")
	check("standing NPCs idle", guard_node.visual._current == "Idle")

	# --- incident effects -----------------------------------------------------------------
	var base_energy: Array = main.refs["lights"].map(func(l): return l.get_meta("base_energy"))
	wd.backup_restored = false
	tl.elapsed = 176.0
	var min_ratio := 1.0
	for i in 40:
		await process_frame
		var l0: OmniLight3D = main.refs["lights"][0]
		min_ratio = minf(min_ratio, l0.light_energy / base_energy[0])
	check("without backup the lights flicker in the last 10 s", min_ratio < 0.98, str(min_ratio))
	wd.backup_restored = true
	var steady := true
	for i in 20:
		await process_frame
		var l1: OmniLight3D = main.refs["lights"][0]
		steady = steady and is_equal_approx(l1.light_energy, base_energy[0])
	check("with backup restored the lights stay steady", steady)
	wd.backup_restored = false
	tl.elapsed = 0.0
	var flashes := []
	main.fx.flash.connect(func(kind): flashes.append(kind))
	tl.skip_to_end()
	gs.phase = gs.Phase.PLAYING
	check("the 0:00 screen flash announces the outcome (fire)", flashes == ["fire"], str(flashes))
	th.bomb_defused = true
	tl.skip_to_end()
	gs.phase = gs.Phase.PLAYING
	check("...and a soft flash when the station is saved", flashes == ["fire", "saved"], str(flashes))

	# --- UI theme -----------------------------------------------------------------------------
	var theme: Theme = UiTheme.build()
	check("UI theme defines panel, button, accent button and input styles", theme.has_stylebox("panel", "PanelContainer") and theme.has_stylebox("normal", "Button") and theme.has_stylebox("normal", "AccentButton") and theme.has_stylebox("normal", "LineEdit"))
	check("the HUD shows the report progress pips", main.hud._top_proof != null and "證據鏈" in main.hud._top_proof.text)

	# --- keyboard: a focused chat box must never trap the player -------------------------------
	gs.phase = gs.Phase.PLAYING
	ct.chat_pressed.emit()
	await process_frame
	check("chat open: its text box has the keyboard focus", gs.phase == gs.Phase.CHAT and main.hud._chat_input.has_focus())
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	ct._input(esc)
	await process_frame
	check("Esc closes the chat even while the text box has focus", gs.phase == gs.Phase.PLAYING and not main.hud._chat.visible)
	check("after closing the chat no control keeps the keyboard focus", root.gui_get_focus_owner() == null)
	var f3 := InputEventKey.new()
	f3.keycode = KEY_F3
	f3.pressed = true
	ct._input(f3)
	check("F3 toggles the input diagnostic overlay", ct.debug_visible)
	ct._input(f3)
	check("...and F3 again hides it", not ct.debug_visible)
	ct.touch_move = Vector2(0, -1)
	var before_z: float = main.player.global_position.z
	for i in 20:
		await physics_frame
	ct.touch_move = Vector2.ZERO
	check("walking works again right after the chat was closed", main.player.global_position.z < before_z - 0.1)

	# --- assets and licences --------------------------------------------------------------------
	var licence: String = FileAccess.get_file_as_string("res://docs/ASSETS.md")
	var missing := []
	for d in DirAccess.get_directories_at("res://assets/models") + DirAccess.get_directories_at("res://assets/textures"):
		if not licence.contains(d):
			missing.append(d)
	check("every bundled asset is listed in docs/ASSETS.md with its source", missing.is_empty() and licence.contains("CC0"), str(missing))
	check("the humanoid pack is credited", licence.contains("Quaternius") and licence.contains("Poly Haven"))


# --- The killer, the bomb and the knife ---------------------------------------------------------

func _to(t: float) -> void:
	if t > tl.elapsed:
		tl.advance(t - tl.elapsed)


## Pull the alarm, let him walk away from the bag, and defuse with spare time left.
func _defuse_via_alarm() -> void:
	_to(60.0)
	th.has_cutters = true
	ev.activate("alarm")
	tl.advance(5.0)
	ev.activate("bag")  # first look: learns what it is
	ev.activate("bag")  # second: cuts the wire


func _test_threat() -> void:
	_fresh()
	_to(10.0)
	check("before ENTER_AT he is not in the station", th.state == "absent" and not wd.npc.has("killer"))
	_to(30.0)
	check("he comes in and walks toward the platform", th.present() and th.state == "arriving")
	_to(70.0)
	check("he waits on the platform by his bag", th.state == "waiting" and th.pos.distance_to(th.BENCH_STAND) < 0.1)
	check("the CCTV world snapshot lists him on the platform", wd.npc["killer"]["state"] == "waiting" and wd.zone_of(wd.npc["killer"]["pos"]) == "月台")
	check("the bag is on the bench and offers a look", th.bag_on_bench() and ev.prompt_for("bag") == "查看這個背包")
	var t0: float = tl.elapsed
	ev.activate("bag")
	check("he stands beside it: the bag cannot be touched (2 s)", not cl.has("bomb_seen") and is_equal_approx(tl.elapsed - t0, 2.0))
	check("looking at him is a clue", ev.prompt_for("npc_killer") == "觀察這個人")
	ev.activate("npc_killer")
	check("observing him records the suspect", cl.has("suspect_man"))

	# the alarm pulls him away; only then can the bag be examined and the wire cut
	_fresh()
	_to(60.0)
	ev.activate("alarm")
	tl.advance(5.0)
	check("the alarm draws him away from the bag", th.state == "distracted" and not th.killer_near_bag())
	t0 = tl.elapsed
	ev.activate("bag")
	check("first look at the bag: it is a bomb (5 s)", cl.has("bomb_seen") and is_equal_approx(tl.elapsed - t0, 5.0))
	check("the prompt now says defuse, and costs 8 s", ev.prompt_for("bag") == "拆除炸彈" and is_equal_approx(ev.cost_for("bag"), 8.0))
	ev.activate("bag")
	check("without tools the wire cannot be cut", not th.bomb_defused)
	check("the tool box has the cutters", ev.prompt_for("toolbox") == "翻找工具箱")
	ev.activate("toolbox")
	check("taking them is recorded and the prompt goes away", th.has_cutters and ev.prompt_for("toolbox") == "")
	ev.activate("bag")
	check("with cutters and him away the bomb is defused", th.bomb_defused and ev.prompt_for("bag") == "")

	# not enough distraction time left: he would be back before the cut is done
	_fresh()
	_to(60.0)
	th.has_cutters = true
	ev.activate("alarm")
	tl.advance(20.0)
	ev.activate("bag")
	ev.activate("bag")
	check("too little time left to cut: refused", not th.bomb_defused, str(th.distraction_left(tl.elapsed)))

	# nothing done: he boards, the bomb goes off at 0:00
	_fresh()
	_to(150.0)
	check("at pickup time he takes the bag and boards the train", th.state in ["carrying", "boarded"] and not th.bag_on_bench())
	_to(170.0)
	check("he rides the train", th.state == "boarded" and th.pos.x < -10.0)
	tl.advance(20.0)
	check("a live bomb goes off at 0:00 (fire)", gs.last_outcome == "fire" and gs.last_detail == "blast")

	# bomb out, nobody stops him: he draws the knife and stabs someone
	_fresh()
	wd.player_pos = Vector3(-8, 0.9, -5)
	_defuse_via_alarm()
	check("setup: bomb defused", th.bomb_defused)
	_to(th.PICKUP_AT + 1.0)
	check("when he picks the bag up he draws a knife and the player sees it", th.state == "knife" and cl.has("knife_seen"))
	_to(th.PICKUP_AT + th.STAB_DELAY + 1.0)
	check("he stabs a passenger if nobody stops him", th.injured and th.state == "stabbed")
	tl.advance(40.0)
	check("loop end: saved from the bomb, but someone was hurt", gs.last_outcome == "saved" and gs.last_detail == "injured")

	# spray him, then restrain him: perfect (and complete once the report evidence exists)
	for complete in [false, true]:
		_fresh()
		if complete:
			cl.add("ledger")
			cl.add("incident_time")
			cl.add("order_sheet")
			iv.statements.append(_admission_statement())
		_defuse_via_alarm()
		th.has_extinguisher = true
		_to(th.PICKUP_AT + 2.0)
		wd.player_pos = th.pos + Vector3(1.2, 0.9, 0)
		check("with the extinguisher he can be sprayed", ev.prompt_for("npc_killer") == "用滅火器噴他")
		ev.activate("npc_killer")
		check("sprayed: blinded, and the stab is pushed back", th.blinded(tl.elapsed) and th.stab_at > th.knife_at + th.STAB_DELAY)
		check("now he can be restrained", ev.prompt_for("npc_killer") == "壓制他")
		ev.activate("npc_killer")
		var want := "complete" if complete else "rescued"
		check("restrained: nobody hurt, the good ending (%s)" % want, th.subdued and not th.injured and gs.phase == gs.Phase.ENDING and gs.ending_kind == want, "%s %s" % [gs.phase, gs.ending_kind])

	# confronting him while the bomb is live makes him detonate it
	_fresh()
	_to(60.0)
	th.has_extinguisher = true
	wd.player_pos = th.pos + Vector3(1.2, 0.9, 0)
	var loop0: int = gs.loop_count
	ev.activate("npc_killer")
	check("spraying a man with a live bomb ends the loop in a blast", gs.last_outcome == "fire" and gs.last_detail == "early_blast" and gs.loop_count == loop0 + 1)

	# an admitted guard who can reach him in time tackles him without any help
	_fresh()
	wd.npc["guard"] = {"state": "idle", "pos": Vector3(-4, 0, -8)}
	wd.guard_cleared = true
	_defuse_via_alarm()
	wd.npc["guard"] = {"state": "idle", "pos": Vector3(-4, 0, -8)}
	_to(th.PICKUP_AT + 1.0)
	check("a cooperating guard close by is set to rush him", th.rescue_at > th.knife_at and th.rescue_at < th.stab_at)
	_to(th.rescue_at + 0.5)
	check("the guard restrains him before the stab", th.subdued and not th.injured and gs.phase == gs.Phase.ENDING)

	# the guard is too far (in the control room): too late
	_fresh()
	wd.npc["guard"] = {"state": "idle", "pos": Vector3(11, 0, -5)}
	wd.guard_cleared = true
	_defuse_via_alarm()
	wd.npc["guard"] = {"state": "idle", "pos": Vector3(11, 0, -5)}
	_to(th.PICKUP_AT + 1.0)
	check("a guard too far away cannot make it in time", th.rescue_at < 0.0)

	# the PA needs backup power
	_fresh()
	_to(60.0)
	check("the PA offers itself", ev.prompt_for("pa_mic") == "使用廣播麥克風")
	ev.activate("pa_mic")
	check("without backup power the PA is dead", th.pa_time < 0.0)
	wd.backup_restored = true
	ev.activate("pa_mic")
	check("with backup power the announcement is made", th.pa_time >= 0.0 and ev.prompt_for("pa_mic") == "")
	tl.advance(5.0)
	check("a call by name draws him from the bag too", th.state == "distracted")

	# extinguisher
	_fresh()
	check("the extinguisher can be taken once", ev.prompt_for("extinguisher") == "取下滅火器")
	ev.activate("extinguisher")
	check("...and then it is gone", th.has_extinguisher and ev.prompt_for("extinguisher") == "")
	_fresh()
	check("a new loop puts the tools back", not th.has_extinguisher and not th.has_cutters and th.state == "absent")


func _test_killer_dialogue() -> void:
	_fresh()
	var kn := root.get_node("Knowledge")
	check("the killer has a profile and the guard and visitor know about him", kn.profiles.has("killer") and kn.facts.has("F_KILLER_MOTIVE") and kn.facts.has("F_BOMB_HOW"))
	_to(80.0)
	wd.player_pos = th.pos + Vector3(1.5, 0.9, 0)
	check("he is the nearest person to talk to on the platform", iv.nearest_npc() == "killer")
	var r: Dictionary = await iv.ask("killer", "你是誰？")
	check("he lies about who he is without evidence", "等車" in r["text"], r["text"])
	r = await iv.ask("killer", "背包裡是什麼？")
	check("...and about the bag", "換洗衣物" in r["text"] and "炸彈" not in r["text"], r["text"])
	r = await iv.ask("killer", "你為什麼要這樣？")
	check("he will not discuss his reasons yet", "不關你的事" in r["text"], r["text"])
	cl.add("bomb_seen")
	r = await iv.ask("killer", "背包裡是什麼？")
	check("after the player has seen the bomb he admits it", "炸彈" in r["text"] and "換洗衣物" not in r["text"], r["text"])
	check("the admission is recorded as a statement", iv.statements.any(func(s): return s["fact"] == "F_KILLER_BAG" and s["kind"] == "statement"))
	cl.add("suspect_man")
	cl.add("order_sheet")
	r = await iv.ask("killer", "你為什麼要這樣？")
	check("with the cover-up evidence he tells his motive", "太太" in r["text"], r["text"])

	# a typed request reaches the new objects through the core
	_fresh()
	_near_world()
	wd.player_pos = Vector3(-5.2, 0.9, -9.0)
	r = await iv.ask("investigate", "拿滅火器")
	check("typing 'take the extinguisher' goes through the core", th.has_extinguisher, str(r))
	wd.player_pos = Vector3(8, 0.9, -7)
	r = await iv.ask("investigate", "翻找工具箱")
	check("...and so does the tool box", th.has_cutters, str(r))
	r = await iv.ask("investigate", "用廣播")
	check("the PA is reachable by text (dead without backup power)", th.pa_time < 0.0 and "沒有反應" in str(r), str(r))

	# the visitor tells the technician's tip only after the player has seen the bomb
	_fresh()
	_near_world()
	var visitor := _make_npc("visitor", Vector3(0, 0, 2), 2.0)
	wd.player_pos = visitor.position + Vector3(1, 0.9, 0)
	r = await iv.ask("visitor", "炸彈怎麼拆？")
	check("the visitor withholds the bomb tip", "不想" in r["text"] and "剪線鉗" not in r["text"], r["text"])
	cl.add("bomb_seen")
	r = await iv.ask("visitor", "炸彈怎麼拆？")
	check("with the bomb seen he explains the red wire and the tool box", "紅線" in r["text"] and "工具箱" in r["text"], r["text"])
	visitor.free()

	# talking him down: what is true and checkable wears his resolve away, bomb live or not
	_fresh()
	_to(80.0)
	wd.player_pos = th.pos + Vector3(1.5, 0.9, 0)
	check("he starts with his full resolve", th.resolve == 100.0 and not th.surrender_ready())
	var r2: Dictionary = await iv.ask("killer", "放下吧")
	check("a bare plea does nothing", not th.surrendered and "停手" in r2["text"], r2["text"])
	r2 = await iv.ask("killer", "那些乘客是無辜的")
	check("the innocents of the train weigh on him a little (-15)", th.resolve == 85.0, str(th.resolve))
	r2 = await iv.ask("killer", "那些乘客是無辜的")
	check("saying it twice counts once", th.resolve == 85.0)
	cl.add("suspect_man")
	cl.add("order_sheet")
	r2 = await iv.ask("killer", "你為什麼要這樣？")
	check("his motive, once the player knows enough, costs him resolve (-15)", th.resolve == 70.0 and "太太" in r2["text"], str(th.resolve))
	r2 = await iv.ask("killer", "指令單是真的")
	check("the order sheet shakes him (-20)", th.resolve == 50.0, str(th.resolve))
	check("not enough yet", not th.surrender_ready())
	cl.add("ledger")
	cl.add("incident_time")
	iv.statements.append(_admission_statement())
	r2 = await iv.ask("killer", "老吳承認帳本是他改的")
	check("the guard's confession is the heaviest blow (-25)", th.resolve == 25.0, str(th.resolve))
	check("now he is ready to stop", th.surrender_ready())
	r2 = await iv.ask("killer", "放下吧")
	check("he puts everything down with the bomb still live: held, nobody hurt, complete ending", th.surrendered and th.bomb_defused and th.subdued and not th.injured and gs.phase == gs.Phase.ENDING and gs.ending_kind == "complete", "%s %s" % [gs.phase, gs.ending_kind])

	# without the hard evidence, talk alone is not enough
	_fresh()
	_to(80.0)
	wd.player_pos = th.pos + Vector3(1.5, 0.9, 0)
	cl.add("suspect_man")
	cl.add("order_sheet")
	await iv.ask("killer", "那些乘客是無辜的")
	await iv.ask("killer", "你為什麼要這樣？")
	check("motive and conscience alone leave him at 70", th.resolve == 70.0 and not th.surrender_ready())
	r2 = await iv.ask("killer", "放下吧")
	check("so he refuses", not th.surrendered and not th.subdued)

	# passengers can be talked round
	_fresh()
	_to(60.0)
	wd.npc["p3"] = {"state": "passenger", "pos": Vector3(-8, 0, -2)}
	wd.player_pos = Vector3(-7, 0.9, -2)
	r2 = await iv.ask("p3", "可以幫我一個忙嗎？")
	check("a mechanic will not lend tools to a stranger who has seen nothing", not th.has_cutters and "陌生人" in r2["text"], r2["text"])
	cl.add("bomb_seen")
	r2 = await iv.ask("p3", "可以幫我一個忙嗎？")
	check("once the player has seen the bomb he hands over the cutters", th.has_cutters and th.helpers.has("p3"), r2["text"])

	_fresh()
	_to(60.0)
	wd.npc["p5"] = {"state": "passenger", "pos": Vector3(-7.2, 0, -6.2)}
	wd.player_pos = Vector3(-6.5, 0.9, -6.2)
	r2 = await iv.ask("p5", "可以幫我一個忙嗎？")
	check("a stranger will not help against a man she has no reason to suspect", th.call_at < 0.0)
	cl.add("suspect_man")
	r2 = await iv.ask("p5", "可以幫我一個忙嗎？")
	check("once the player has noticed him she draws him away", th.call_at >= 0.0 and th.helper_target("p5") != null)
	tl.advance(5.0)
	check("and he leaves his bag for her", th.state == "distracted" and not th.killer_near_bag())

	# a recruited strong passenger tackles him when the knife comes out
	_fresh()
	wd.player_pos = Vector3(-8, 0.9, -5)
	_defuse_via_alarm()
	wd.npc["p4"] = {"state": "passenger", "pos": Vector3(-9.3, 0, -5.6)}
	wd.player_pos = Vector3(-8.3, 0.9, -5.6)
	r2 = await iv.ask("p4", "可以幫我一個忙嗎？")
	check("the trainer agrees once the player has seen the bomb", th.helpers.has("p4"), r2["text"])
	_to(th.PICKUP_AT + 1.0)
	check("when the knife comes out, he is the one set to tackle", th.state == "knife" and th.rescue_by == "p4" and th.rescue_at < th.stab_at)
	check("he walks toward the killer", th.helper_target("p4") != null)
	_to(th.rescue_at + 0.5)
	check("he restrains him before the stab: nobody hurt", th.subdued and not th.injured and gs.phase == gs.Phase.ENDING)

	_fresh()
	wd.player_pos = Vector3(-8, 0.9, -5)
	_defuse_via_alarm()
	wd.npc["p4"] = {"state": "passenger", "pos": Vector3(-9.3, 0, -5.6)}
	_to(th.PICKUP_AT + 1.0)
	check("a passenger who was never asked does not step in", th.rescue_by == "" and th.rescue_at < 0.0)

func _test_audio_sanity() -> void:
	var sfx := root.get_node("Sfx")
	var bad := []
	for n in sfx._players:
		var s: AudioStreamWAV = sfx._players[n].stream
		var peak := 0
		for i in s.data.size() / 2:
			peak = maxi(peak, absi(s.data.decode_s16(i * 2)))
		if s.data.decode_s16(s.data.size() - 2) != 0:
			bad.append(n + ":no padding")
		if peak >= 32760 or peak < 500:
			bad.append("%s:%d" % [n, peak])
	check("every generated sound is audible and none clips", bad.is_empty(), str(bad))
	var bed: AudioStreamWAV = sfx._bed.stream
	var n: int = bed.loop_end
	var first := float(bed.data.decode_s16(0))
	var last := float(bed.data.decode_s16((n - 1) * 2))
	check("the suspense bed loops without a jump", absf(first - last) < 3000.0, "%f %f" % [first, last])
	check("the male voice is available or speech is skipped cleanly", sfx._male_voice() is String)


func _test_save_pause_subtitles() -> void:
	var sv := root.get_node("SaveGame")
	var sfx := root.get_node("Sfx")
	# save and resume: permanent knowledge comes back, the world restarts at 23:14
	_fresh()
	cl.add("locker_code")
	cl.add("cctv_snapshot")  # temporary: must not be saved
	iv.statements.append(_admission_statement())
	gs.loop_count = 4
	tl.elapsed = 77.0
	check("a save is written", sv.save() and sv.has_save())
	check("the menu summary reports loop and clue count", sv.summary() == {"loop": 4, "clues": 1}, str(sv.summary()))
	cl.reset_all()
	iv.reset_all()
	gs.phase = gs.Phase.MENU
	check("resume succeeds", sv.resume())
	check("resume restores permanent clues only", cl.has("locker_code") and not cl.has("cctv_snapshot"))
	check("resume restores what NPCs admitted", iv.has_admission())
	check("resume restarts the same loop at 23:14", gs.loop_count == 4 and tl.elapsed == 0.0 and gs.phase == gs.Phase.PLAYING, "%d %f" % [gs.loop_count, tl.elapsed])
	# damaged or foreign files are ignored, never crash
	var f := FileAccess.open(sv.path, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	check("a damaged save is ignored", not sv.has_save() and not sv.resume())
	f = FileAccess.open(sv.path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 99, "loop": 2, "clues": {}, "statements": []}))
	f.close()
	check("a save from another version is ignored", not sv.has_save())
	f = FileAccess.open(sv.path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "loop": 2, "clues": {"no_such_clue": 1}, "statements": []}))
	f.close()
	check("a save naming an unknown clue is ignored", not sv.has_save())
	sv.save()
	gs.phase = gs.Phase.ENDING
	check("finishing the game deletes the save", not FileAccess.file_exists(sv.path))
	# going to the background freezes the loop
	_fresh()
	tl.elapsed = 30.0
	check("backgrounding pauses a running loop", ct.pause_if_playing() and gs.phase == gs.Phase.PAUSED)
	tl._process(5.0)
	check("no time passes while the app is in the background", tl.elapsed == 30.0, str(tl.elapsed))
	gs.phase = gs.Phase.CHAT
	check("backgrounding while chatting also pauses", ct.pause_if_playing() and gs.phase == gs.Phase.PAUSED)
	gs.phase = gs.Phase.MENU
	check("backgrounding on the menu changes nothing", not ct.pause_if_playing() and gs.phase == gs.Phase.MENU)
	# subtitles
	var got := []
	var cb := func(who, text, secs): got.append([who, text, secs])
	sfx.subtitle.connect(cb)
	sfx.speak("老吳：帳本沒人動過。", "老吳")
	sfx.subtitle.disconnect(cb)
	check("speech emits a subtitle without the name tag", got.size() == 1 and got[0][0] == "老吳" and got[0][1] == "帳本沒人動過。", str(got))
	check("a subtitle stays long enough to read", got[0][2] >= 2.5 and sfx.subtitle_seconds("字".repeat(500)) <= 12.0)
	check("silence emits nothing", (func():
		var n := []
		var c2 := func(_a, _b, _c): n.append(1)
		sfx.subtitle.connect(c2)
		sfx.speak("", "老吳")
		sfx.subtitle.disconnect(c2)
		return n.is_empty()).call())
	sv.delete()
	_fresh()


func _test_no_spoilers_and_passengers() -> void:
	_fresh()
	var spoilers := ["炸彈", "背包", "刀", "兇", "凶", "雷管"]
	var leaks := []
	for w in spoilers:
		if w in cl.next_hint():
			leaks.append("hint:" + w)
	for id in ["ledger", "door_panel", "terminal", "locker", "alarm", "backup_switch", "toolbox", "extinguisher", "pa_mic"]:
		for w in spoilers:
			if w in ev.prompt_for(id):
				leaks.append(id + ":" + w)
	check("on a fresh game nothing in the hints or prompts mentions the bomb, knife or killer", leaks.is_empty(), str(leaks))
	_to(70.0)
	check("the man on the bench is labelled neutrally", ev.prompt_for("npc_killer") == "觀察這個人" and ev.prompt_for("bag") == "查看這個背包")
	wd.player_pos = Vector3(11, 0.9, -5)
	ev.activate("terminal")
	check("the CCTV does not single him out before the player has noticed him", not ("男乘客" in ev.last_result.get("text", "")), ev.last_result.get("text", ""))
	cl.add("suspect_man")
	ev.activate("terminal")
	check("...but lists him once the player has", "男乘客" in ev.last_result.get("text", ""))

	# passengers can be spoken to; it is flavour, not state
	_fresh()
	_to(60.0)
	wd.npc["p4"] = {"state": "passenger", "pos": Vector3(-9.3, 0, -5.6)}  # the scene publishes these
	check("a waiting passenger offers a word", ev.prompt_for("npc_p4") == "和乘客說說話")
	var t0: float = tl.elapsed
	var door0: bool = wd.door_unlocked
	ev.activate("npc_p4")
	check("talking to a passenger costs 2 s and shows a remark", is_equal_approx(tl.elapsed - t0, 2.0) and ev.last_result["title"] == "乘客" and ev.last_result["text"] != "")
	check("it changes nothing in the world", wd.door_unlocked == door0 and not th.bomb_defused)
	check("a passenger who is not on the platform offers nothing", ev.prompt_for("npc_p0") == "" or wd.npc.has("p0"))
	check("an unknown passenger id offers nothing", ev.prompt_for("npc_p99") == "")


func _test_women() -> void:
	var NV = load("res://scripts/npc/npc_visual.gd")
	var bad := []
	for id in NV.WOMEN:
		var v := Node3D.new()
		v.set_script(NV)
		root.add_child(v)
		v.setup(id, "", "")
		for clip in ["Idle", "Walk", "Run"]:
			if not v._anim.has_animation(clip):
				bad.append("%s:%s" % [id, clip])
		var meshes: Array = v.find_children("*", "MeshInstance3D", true, false)
		if meshes.is_empty():
			bad.append(id + ":no mesh")
		v.free()
	check("each woman loads with her Idle, Walk and Run clips", bad.is_empty(), str(bad))
	var sfx := root.get_node("Sfx")
	check("the women are voiced separately from the men", sfx.FEMALE_NAMES.has("小雅") and not sfx.FEMALE_NAMES.has("老吳"))
	var kn := root.get_node("Knowledge")
	var named := []
	for id in ["p0", "p2", "p5"]:
		named.append(kn.profiles[id]["name"])
	check("the women's names match the voice list", named == ["林小姐", "王太太", "小雅"] and sfx.FEMALE_NAMES == named, str(named))
