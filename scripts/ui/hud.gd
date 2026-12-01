extends CanvasLayer
## Timer, prompt, toast and all menus (start, pause, journal, reading, loop end).
## Menus only read/modify GameState; they hold no game rules.

const TouchControls := preload("res://scripts/ui/touch_controls.gd")
const UiTheme := preload("res://scripts/ui/ui_theme.gd")

var _theme: Theme
var _top: PanelContainer
var _top_loop: Label
var _top_time: Label
var _top_proof: Label
var _prompt_panel: PanelContainer
var _prompt_key: Label
var _prompt_cost: Label
var _has_target := false
var _prompt: Label
var _debug: Label
var _toast: Label
var _toast_left := 0.0
var _subtitle: Label
var _subtitle_left := 0.0
var _resume_btn: Button
var _crosshair: Label
var _touch: Control
var _menu: Control
var _pause: Control
var _journal: Control
var _journal_list: VBoxContainer
var _modal: Control
var _modal_title: Label
var _modal_text: Label
var _loop_end: Control
var _text_scrolls: Array = []  # [ScrollContainer, Label]
var _loop_end_text: Label
var _loop_end_title: Label
var _ending_title: Label
var _ending: Control
var _ending_text: Label
var _modal_frame := -1
var _flash: ColorRect
var _chat: Control
var _chat_target: OptionButton
var _chat_log: RichTextLabel
var _chat_scroll: ScrollContainer
var _chat_input: LineEdit
var _chat_busy := false
var _chat_status: Label


func _ready() -> void:
	_theme = UiTheme.build()
	_build_hud()
	_build_menu()
	_build_pause()
	_build_journal()
	_build_modal()
	_build_loop_end()
	_build_ending()
	_build_chat()
	_touch = TouchControls.new()
	add_child(_touch)
	GameState.phase_changed.connect(_on_phase)
	Sfx.subtitle.connect(_on_subtitle)
	TimeLoop.loop_reset.connect(_on_loop_reset)
	Events.result.connect(_on_result)
	Controls.journal_pressed.connect(_on_journal_key)
	Controls.pause_pressed.connect(_on_pause_key)
	Controls.interact_pressed.connect(_on_interact_key)
	Controls.chat_pressed.connect(_on_chat_key)
	_on_phase(GameState.phase)


func bind(interaction: RayCast3D) -> void:
	interaction.target_changed.connect(_on_target_changed)


## Screen flash at 0:00 (red-orange for the fire, soft green when the station is saved).
func bind_fx(fx: Node) -> void:
	fx.flash.connect(_on_flash)


func _on_subtitle(speaker: String, text: String, seconds: float) -> void:
	_subtitle.text = "【%s】%s" % [speaker, text] if speaker == "廣播" else "%s：%s" % [speaker, text]
	_subtitle_left = seconds


func _on_flash(kind: String) -> void:
	if _flash == null:
		_flash = ColorRect.new()
		_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
		_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_flash)
		move_child(_flash, 0)
	_flash.color = Color(1.0, 0.3, 0.1, 0.85) if kind == "fire" else Color(0.4, 1.0, 0.6, 0.45)
	create_tween().tween_property(_flash, "color:a", 0.0, 1.4)


func _process(delta: float) -> void:
	_debug.visible = Controls.debug_visible
	if _debug.visible:
		_debug.text = "[F3 診斷]  最後收到的按鍵：%s\n視窗有鍵盤焦點：%s    移動輸入：%s    階段：%d" % [
				Controls.debug_last_key, "是" if get_window().has_focus() else "否（按鍵不會送到遊戲）", Controls.get_move(), GameState.phase]
	var t := ceili(TimeLoop.remaining())
	_top_loop.text = "第 %d 輪" % GameState.loop_count
	_top_time.text = "%d:%02d" % [t / 60, t % 60]
	var pips := ""
	for ok in Events.report_progress():
		pips += "●" if ok else "○"
	_top_proof.text = "證據鏈 " + pips
	# the last 30 s turn red and pulse, faster in the last 10
	var rem := TimeLoop.remaining()
	var urgent := rem <= 30.0 and GameState.phase == GameState.Phase.PLAYING
	if urgent:
		var rate := 0.012 if rem > 10.0 else 0.024
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * rate)
		_top_time.add_theme_color_override("font_color", Color(1.0, 0.3 + 0.25 * pulse, 0.25))
	else:
		_top_time.add_theme_color_override("font_color", UiTheme.AMBER)
	if _subtitle_left > 0.0 and GameState.phase != GameState.Phase.PAUSED:
		_subtitle_left -= delta
	var in_chat := GameState.phase == GameState.Phase.CHAT
	_subtitle.visible = _subtitle_left > 0.0 and Sfx.subtitles_enabled and not in_chat \
			and GameState.phase in [GameState.Phase.PLAYING, GameState.Phase.MODAL]
	if _toast_left > 0.0:
		_toast_left -= delta
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)
		if _toast_left <= 0.0:
			_toast.text = ""


# --- construction helpers -------------------------------------------------

func _label(text: String, size_px := 26, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, handler: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	if accent:
		b.theme_type_variation = "AccentButton"
	b.custom_minimum_size = Vector2(0, 72)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(handler)
	return b


## Dimmed full-screen overlay with a centered panel; returns [root, vbox].
func _overlay(width := 760) -> Array:
	var root := Control.new()
	root.theme = _theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	add_child(root)
	return [root, box]


func _build_hud() -> void:
	_top = PanelContainer.new()
	_top.theme = _theme
	_top.position = Vector2(20, 16)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	_top.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	margin.add_child(row)
	_top_loop = _label("", 22, UiTheme.MUTED)
	_top_time = _label("3:00", 40, UiTheme.AMBER)
	_top_proof = _label("", 22, UiTheme.TEXT)
	for l in [_top_loop, _top_time, _top_proof]:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	add_child(_top)
	_crosshair = _label("+", 36)
	_crosshair.autowrap_mode = TextServer.AUTOWRAP_OFF
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.position -= Vector2(10, 24)
	add_child(_crosshair)
	# interaction prompt: key cap + action + time cost, bottom centre
	_prompt_panel = PanelContainer.new()
	_prompt_panel.theme = _theme
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_panel.position = Vector2(0, -190)
	var pm := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pm.add_theme_constant_override("margin_" + side, 12)
	_prompt_panel.add_child(pm)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 16)
	pm.add_child(prow)
	_prompt_key = _label("E", 26, Color(0.1, 0.07, 0.02))
	var cap := PanelContainer.new()
	cap.custom_minimum_size = Vector2(46, 46)
	cap.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.AMBER, Color.WHITE, 8, 1, 6))
	_prompt_key.autowrap_mode = TextServer.AUTOWRAP_OFF
	_prompt_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.add_child(_prompt_key)
	prow.add_child(cap)
	_prompt = _label("", 28, Color.WHITE)
	_prompt.autowrap_mode = TextServer.AUTOWRAP_OFF
	prow.add_child(_prompt)
	_prompt_cost = _label("", 22, UiTheme.MUTED)
	_prompt_cost.autowrap_mode = TextServer.AUTOWRAP_OFF
	prow.add_child(_prompt_cost)
	_prompt_panel.visible = false
	add_child(_prompt_panel)
	_debug = _label("", 20, Color(0.6, 1, 0.7))
	_debug.autowrap_mode = TextServer.AUTOWRAP_OFF
	_debug.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_debug.position = Vector2(20, -120)
	_debug.visible = false
	add_child(_debug)
	_subtitle = _label("", 26, Color.WHITE)
	_subtitle.anchor_left = 0.12
	_subtitle.anchor_right = 0.88
	_subtitle.anchor_top = 1.0
	_subtitle.anchor_bottom = 1.0
	_subtitle.offset_top = -108
	_subtitle.offset_bottom = -34
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var sub_bg := StyleBoxFlat.new()
	sub_bg.bg_color = Color(0, 0, 0, 0.62)
	sub_bg.set_corner_radius_all(8)
	sub_bg.content_margin_left = 14
	sub_bg.content_margin_right = 14
	_subtitle.add_theme_stylebox_override("normal", sub_bg)
	_subtitle.visible = false
	add_child(_subtitle)
	_toast = _label("", 28, Color(0.7, 1, 0.8))
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(-340, 70)
	_toast.custom_minimum_size = Vector2(680, 0)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_toast)


func _build_menu() -> void:
	var o := _overlay()
	_menu = o[0]
	var box: VBoxContainer = o[1]
	var title := _label("Mobius", 72, UiTheme.AMBER)
	box.add_child(title)
	var rule := ColorRect.new()
	rule.color = Color(UiTheme.AMBER, 0.6)
	rule.custom_minimum_size = Vector2(0, 3)
	box.add_child(rule)
	box.add_child(_label("23:14 列車進站，23:17 發車。你只有這 3 分鐘；每次重置，世界會歸零，你的筆記不會。觀察車站、做實驗，弄清楚這段時間裡到底會發生什麼。", 24))
	var help := "WASD 移動  |  滑鼠轉視角  |  E 互動  |  T 詢問  |  J 線索  |  Esc 暫停"
	if Controls.touch_mode:
		help = "左手拇指：移動  |  右手拇指：轉視角  |  互動：操作  |  詢問：輸入問題  |  線索：日誌"
	box.add_child(_label(help, 22, Color(0.7, 0.8, 1)))
	_resume_btn = _button("繼續", func(): SaveGame.resume(), true)
	box.add_child(_resume_btn)
	box.add_child(_button("新遊戲", GameState.new_game, not SaveGame.has_save()))


func _build_pause() -> void:
	var o := _overlay(560)
	_pause = o[0]
	var box: VBoxContainer = o[1]
	box.add_child(_label("暫停", 44))
	box.add_child(_label("視角靈敏度", 22))
	var slider := HSlider.new()
	slider.min_value = 0.4
	slider.max_value = 2.5
	slider.step = 0.05
	slider.value = Controls.sens_scale
	slider.custom_minimum_size = Vector2(0, 40)
	slider.value_changed.connect(func(v): Controls.sens_scale = v)
	box.add_child(slider)
	var subs := CheckButton.new()
	subs.text = "字幕（台詞與車站廣播）"
	subs.button_pressed = Sfx.subtitles_enabled
	subs.add_theme_font_size_override("font_size", 24)
	subs.toggled.connect(func(on): Sfx.subtitles_enabled = on)
	box.add_child(subs)
	box.add_child(_button("繼續", func(): GameState.phase = GameState.Phase.PLAYING, true))
	box.add_child(_button("跳到本輪結束（等到 0:00）", func():
		GameState.phase = GameState.Phase.PLAYING
		TimeLoop.skip_to_end()))
	box.add_child(_button("重新開始", GameState.new_game))
	box.add_child(_button("離開", func(): get_tree().quit()))


func _build_journal() -> void:
	var o := _overlay(900)
	_journal = o[0]
	var box: VBoxContainer = o[1]
	box.add_child(_label("線索紀錄", 38, UiTheme.AMBER))
	box.add_child(_label("時間凍結中", 20, UiTheme.MUTED))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 400)
	_journal_list = VBoxContainer.new()
	_journal_list.add_theme_constant_override("separation", 12)
	_journal_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_journal_list)
	box.add_child(scroll)
	box.add_child(_button("關閉", func(): GameState.phase = GameState.Phase.PLAYING))


func _build_modal() -> void:
	var o := _overlay(820)
	_modal = o[0]
	# The reading panel must not hide the world completely: lighter dim.
	(_modal.get_child(0) as ColorRect).color = Color(0, 0, 0, 0.45)
	var box: VBoxContainer = o[1]
	_modal_title = _label("", 36)
	_modal_text = _label("", 28)
	box.add_child(_modal_title)
	box.add_child(_scroll_label(_modal_text))
	box.add_child(_label("閱讀時，時間以 25% 的速度流動。", 20, Color(0.7, 0.7, 0.7)))
	box.add_child(_button("關閉", func(): GameState.phase = GameState.Phase.PLAYING))


## Long text goes in a scroll box no taller than 45% of the screen, so the buttons below it
## can never be pushed off the bottom (touch and small windows).
func _scroll_label(l: Label) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_PASS  # so a touch drag scrolls
	sc.add_child(l)
	_text_scrolls.append([sc, l])
	return sc


func _fit_scrolls() -> void:
	await get_tree().process_frame
	var max_h := get_viewport().get_visible_rect().size.y * 0.45
	for p in _text_scrolls:
		(p[0] as ScrollContainer).custom_minimum_size.y = minf((p[1] as Label).get_combined_minimum_size().y + 6.0, max_h)


func _build_loop_end() -> void:
	var o := _overlay()
	_loop_end = o[0]
	var box: VBoxContainer = o[1]
	_loop_end_title = _label("事件發生了", 42, Color(1, 0.5, 0.4))
	box.add_child(_loop_end_title)
	_loop_end_text = _label("", 26)
	box.add_child(_scroll_label(_loop_end_text))
	box.add_child(_button("開始下一輪", func(): GameState.phase = GameState.Phase.PLAYING, true))


# --- reactions ------------------------------------------------------------

func _on_phase(phase: int) -> void:
	var P := GameState.Phase
	_menu.visible = phase == P.MENU
	if phase == P.MENU:
		var s: Dictionary = SaveGame.summary()
		_resume_btn.visible = not s.is_empty()
		if not s.is_empty():
			_resume_btn.text = "繼續（第 %d 輪，已有 %d 條線索）" % [s["loop"], s["clues"]]
	_pause.visible = phase == P.PAUSED
	_journal.visible = phase == P.JOURNAL
	_modal.visible = phase == P.MODAL
	_loop_end.visible = phase == P.LOOP_END
	_ending.visible = phase == P.ENDING
	_chat.visible = phase == P.CHAT
	if phase == P.CHAT:
		_chat_status.text = "詢問或行動  [%s]  時間 25%%，對話耗 3 秒" % Investigator.service_status()
		_select_chat_target(Investigator.nearest_npc())
		_chat_input.grab_focus()
	if phase == P.ENDING:
		match GameState.ending_kind:
			"complete":
				_ending_title.text = "完整結局：沒有人受傷，真相也浮上檯面"
				_ending_text.text = ("他聽完你手上的證據，慢慢放下了刀。" if Threat.surrendered else "炸彈拆除了，持刀的男人被壓制在月台上。") + "沒有任何乘客受傷。你手上的證據也已齊全：主管停用備援、警衛改了帳本，一年前那場事故的真相終於有人負責。

一共用了 %d 輪。" % GameState.loop_count
			_:
				_ending_title.text = "所有人都平安"
				_ending_text.text = "炸彈拆除了，持刀的男人被壓制在月台上，沒有任何乘客受傷。

但一年前事故的掩蓋還沒有被揭穿。想看到完整結局，下次在救下列車的同時，把證據也備齊。

一共用了 %d 輪。" % GameState.loop_count
	if phase == P.LOOP_END or phase == P.ENDING or phase == P.MODAL:
		_fit_scrolls()
	var in_world := phase == P.PLAYING or phase == P.MODAL or phase == P.CHAT
	_top.visible = in_world
	_crosshair.visible = phase == P.PLAYING
	_prompt_panel.visible = phase == P.PLAYING and _has_target
	if phase == P.JOURNAL:
		_refresh_journal()
	if phase != P.PLAYING:
		_prompt.text = ""
		_has_target = false


func _on_target_changed(id: String, prompt: String) -> void:
	_has_target = id != ""
	_crosshair.add_theme_color_override("font_color", UiTheme.AMBER if _has_target else Color(1, 1, 1, 0.85))
	if id == "":
		_prompt.text = ""
		_prompt_panel.visible = false
		return
	_prompt_key.text = "點" if Controls.touch_mode else "E"
	_prompt.text = prompt
	_prompt_cost.text = "−%d 秒" % int(Events.cost_for(id))
	_prompt_panel.visible = GameState.phase == GameState.Phase.PLAYING


func _on_result(title: String, text: String, modal: bool) -> void:
	if GameState.phase == GameState.Phase.CHAT:
		return  # the chat reply already reports the outcome
	if modal:
		_modal_title.text = title
		_modal_text.text = text
		_modal_frame = Engine.get_process_frames()
		GameState.phase = GameState.Phase.MODAL
	else:
		_toast.text = "%s: %s" % [title, text]
		_toast.modulate.a = 1.0
		_toast_left = 3.5


func _on_loop_reset(loop_number: int) -> void:
	var lines := PackedStringArray()
	for id in Clues.found_in_loop(loop_number - 1):
		lines.append("- " + Clues.DEFS[id]["name"])
	var summary := "上一輪新取得的線索：\n" + "\n".join(lines) if not lines.is_empty() \
			else "這輪沒有新發現。換個行動順序試試。"
	var saved: bool = GameState.last_outcome == "saved"
	var title := "列車發車時爆炸了"
	var what := "列車駛離月台的瞬間，車廂內發生爆炸，大廳的電子鐘定格在 23:17:00。"
	if GameState.last_detail == "early_blast":
		title = "他按下了引爆鈕"
		what = "你還沒拆掉炸彈就逼近他，他當場引爆了背包。大廳的電子鐘定格在 23:17:00。"
	elif GameState.last_detail == "injured":
		title = "炸彈拆了，但有人受傷"
		what = "炸彈被拆除，列車平安離站。但持刀的男人刺傷了一名乘客，他逃出了月台。"
	elif saved:
		title = "平安度過 23:17"
		what = "列車平安離站。"
	_loop_end_title.text = title
	_loop_end_title.add_theme_color_override("font_color", Color(0.5, 1, 0.7) if saved else Color(1, 0.5, 0.4))
	_loop_end_text.text = "%s\n\n世界已重置，時間回到 23:14，同一天又重新開始。你的筆記保留。\n\n%s\n\n第 %d 輪開始。" % [what, summary, loop_number]


func _on_journal_key() -> void:
	match GameState.phase:
		GameState.Phase.PLAYING:
			GameState.phase = GameState.Phase.JOURNAL
		GameState.Phase.JOURNAL:
			GameState.phase = GameState.Phase.PLAYING


func _on_pause_key() -> void:
	match GameState.phase:
		GameState.Phase.PLAYING:
			GameState.phase = GameState.Phase.PAUSED
		GameState.Phase.PAUSED, GameState.Phase.JOURNAL, GameState.Phase.MODAL, GameState.Phase.CHAT:
			GameState.phase = GameState.Phase.PLAYING


func _on_interact_key() -> void:
	# Ignore the very press that opened the panel (interaction handles it first).
	if GameState.phase == GameState.Phase.MODAL and Engine.get_process_frames() != _modal_frame:
		GameState.phase = GameState.Phase.PLAYING


const SOURCE_LABEL := {"first_hand": "親眼看到", "document": "文件", "device": "設備紀錄", "derived": "推論", "statement": "證詞", "claim": "主張・未驗證"}


func _card(accent: Color, bg := Color(0.07, 0.09, 0.115, 0.92)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.card(accent, bg))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


## Journal: report progress, then one card per clue (colour = where the knowledge came
## from), then what people have told the player.
func _refresh_journal() -> void:
	for c in _journal_list.get_children():
		c.queue_free()
	var progress := Events.report_progress()
	var goals := ["能證明帳本被動過手腳的證據", "備援電源被停用的書面證據", "當事人（警衛）的說法"]
	var head := _card(UiTheme.AMBER)
	var hv := VBoxContainer.new()
	hv.add_child(_label("事件報告進度", 26, UiTheme.AMBER))
	for i in goals.size():
		hv.add_child(_label(("●  " if progress[i] else "○  ") + goals[i], 22, UiTheme.TEXT if progress[i] else UiTheme.MUTED))
	head.add_child(hv)
	_journal_list.add_child(head)
	for id in Clues.DEFS:
		var d: Dictionary = Clues.DEFS[id]
		if Clues.has(id):
			var src: String = d.get("source", "document")
			var color: Color = UiTheme.SOURCE_COLORS[src]
			var card := _card(color)
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 4)
			var top := HBoxContainer.new()
			var name_l := _label(d["name"] + ("" if d["permanent"] else "（本輪）"), 26, UiTheme.AMBER)
			name_l.autowrap_mode = TextServer.AUTOWRAP_OFF
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			top.add_child(name_l)
			var tag_l := _label(SOURCE_LABEL[src], 20, color)
			tag_l.autowrap_mode = TextServer.AUTOWRAP_OFF
			top.add_child(tag_l)
			v.add_child(top)
			v.add_child(_label(d["text"], 22))
			var foot := "第 %d 輪取得" % Clues.found[id]
			if Clues.DERIVED_FROM.has(id):
				var parts := []
				for from_id in Clues.DERIVED_FROM[id]:
					parts.append("「%s」" % Clues.DEFS[from_id]["name"])
				foot = "由 %s 推出" % " ＋ ".join(parts)
			v.add_child(_label(foot, 18, UiTheme.MUTED))
			card.add_child(v)
			_journal_list.add_child(card)
		elif d["permanent"]:
			var ghost := _card(Color(0.35, 0.38, 0.42), Color(0.05, 0.06, 0.075, 0.7))
			ghost.add_child(_label("？？？　尚未發現", 22, Color(0.5, 0.54, 0.6)))
			_journal_list.add_child(ghost)
	if not Investigator.statements.is_empty():
		_journal_list.add_child(_label("人們說過的話", 28, UiTheme.SOURCE_COLORS["statement"]))
		for st in Investigator.statements:
			var kind: String = "claim" if st["kind"] == "claim" else "statement"
			var sc := _card(UiTheme.SOURCE_COLORS[kind])
			var sv := VBoxContainer.new()
			sv.add_theme_constant_override("separation", 4)
			var row := HBoxContainer.new()
			var who := _label(st["npc"], 24, UiTheme.AMBER)
			who.autowrap_mode = TextServer.AUTOWRAP_OFF
			who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(who)
			var kind_l := _label(SOURCE_LABEL[kind], 20, UiTheme.SOURCE_COLORS[kind])
			kind_l.autowrap_mode = TextServer.AUTOWRAP_OFF
			row.add_child(kind_l)
			sv.add_child(row)
			sv.add_child(_label("「%s」" % st["text"], 22))
			sv.add_child(_label("第 %d 輪" % st["loop"], 18, UiTheme.MUTED))
			sc.add_child(sv)
			_journal_list.add_child(sc)


func _build_ending() -> void:
	var o := _overlay()
	_ending = o[0]
	var box: VBoxContainer = o[1]
	_ending_title = _label("", 44, Color(0.5, 1, 0.7))
	box.add_child(_ending_title)
	_ending_text = _label("", 26)
	box.add_child(_scroll_label(_ending_text))
	box.add_child(_button("再玩一次", GameState.new_game, true))
	box.add_child(_button("離開", func(): get_tree().quit()))


# --- free-text investigation chat -------------------------------------------

func _build_chat() -> void:
	var o := _overlay(980)
	_chat = o[0]
	(_chat.get_child(0) as ColorRect).color = Color(0, 0, 0, 0.55)
	var box: VBoxContainer = o[1]
	_chat_status = _label("", 28)
	box.add_child(_chat_status)
	_chat_target = OptionButton.new()
	_chat_target.add_theme_font_size_override("font_size", 24)
	_chat_target.add_item("調查／行動")
	_chat_target.set_item_metadata(0, "investigate")
	_chat_target.add_item("與老吳（警衛）對話")
	_chat_target.set_item_metadata(1, "guard")
	_chat_target.add_item("與陳先生（訪客）對話")
	_chat_target.set_item_metadata(2, "visitor")
	_chat_target.add_item("與附近的人交談")
	_chat_target.set_item_metadata(3, "nearby")
	box.add_child(_chat_target)
	_chat_scroll = ScrollContainer.new()
	_chat_scroll.custom_minimum_size = Vector2(0, 250)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.fit_content = true
	_chat_log.scroll_active = false
	_chat_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_font_size_override("normal_font_size", 24)
	_chat_log.add_theme_font_size_override("bold_font_size", 24)
	_chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_log.text = "[color=#9fb4c8]【旁白】靠近警衛或訪客時，直接問問題他們就會回答。想做動作就說「讀帳本」「拉警報」。也可以用上方選單指定對話對象。[/color]"
	_chat_scroll.add_child(_chat_log)
	box.add_child(_chat_scroll)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "在這裡輸入，按 Enter 送出"
	_chat_input.add_theme_font_size_override("font_size", 26)
	_chat_input.custom_minimum_size = Vector2(0, 60)
	_chat_input.text_submitted.connect(func(_t): _send())
	box.add_child(_chat_input)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var send := _button("送出", _send)
	send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := _button("關閉", func(): GameState.phase = GameState.Phase.PLAYING)
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(send)
	row.add_child(close)
	box.add_child(row)


func _on_chat_key() -> void:
	if GameState.phase == GameState.Phase.PLAYING:
		GameState.phase = GameState.Phase.CHAT


## kind: "you" (player), "npc" (a character speaking), "narrator" (what the game reports).
func _chat_add(kind: String, text: String) -> void:
	if text == "":
		return
	var safe := text.replace("[", "[lb]")
	match kind:
		"you":
			_chat_log.text += "\n[color=#ffffff]你：%s[/color]" % safe
		"npc":
			_chat_log.text += "\n[color=#ffd479]%s[/color]" % safe
		_:
			_chat_log.text += "\n[color=#9fb4c8]【旁白】%s[/color]" % safe
	await get_tree().process_frame
	_chat_scroll.scroll_vertical = int(_chat_scroll.get_v_scroll_bar().max_value)


func _send() -> void:
	if _chat_busy:
		return
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	_chat_input.clear()
	var target: String = _chat_target.get_item_metadata(_chat_target.selected)
	if target == "nearby":
		target = Investigator.nearest_npc()
		if target == "":
			_chat_add("narrator", "附近沒有人可以交談。")
			return
	_chat_add("you", text)
	_chat_busy = true
	var r: Dictionary = await Investigator.ask(target, text)
	_chat_busy = false
	var tag: String = "（AI 無法使用，改用離線回覆）" if r.get("source", "") == "offline-fallback" else ""
	var speaks_as_npc: bool = Knowledge.profiles.values().any(func(p): return p["name"] == r["speaker"])
	_chat_add("npc" if speaks_as_npc else "narrator", tag + r["text"] if r["text"] != "" else "")
	if speaks_as_npc:
		Sfx.speak(r["text"], r["speaker"])
	for out in r["outcomes"]:
		_chat_add("narrator", out["text"])
	if r["talk"] != "":
		for i in _chat_target.item_count:
			if _chat_target.get_item_metadata(i) == r["talk"]:
				_chat_target.select(i)
	if GameState.phase == GameState.Phase.CHAT:
		_chat_status.text = "詢問或行動  [%s]  時間 25%%，對話耗 3 秒" % Investigator.service_status()
		_chat_input.grab_focus()


## Pick the character standing closest (within talking range), else plain investigation.
func _select_chat_target(npc_id: String) -> void:
	var wanted := npc_id if npc_id != "" else "investigate"
	if wanted not in ["investigate", "guard", "visitor"]:
		wanted = "nearby"
	for i in _chat_target.item_count:
		if _chat_target.get_item_metadata(i) == wanted:
			_chat_target.select(i)
