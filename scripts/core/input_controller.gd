extends Node
## Unifies keyboard/mouse and touch input into move / look / button signals.

signal interact_pressed
signal journal_pressed
signal pause_pressed
signal chat_pressed

const MOUSE_SENS := 0.0025
const TOUCH_SENS := 0.005

## True on phones (or with the --touch user arg): shows the touch overlay.
var touch_mode := false
## User-adjustable multiplier (pause menu slider).
var sens_scale := 1.0
var touch_move := Vector2.ZERO
## F3 shows what the game actually receives (for diagnosing keyboard / IME problems).
var debug_visible := false
var debug_last_key := "（還沒有收到任何按鍵）"
var _look := Vector2.ZERO


func _ready() -> void:
	touch_mode = OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()
	get_tree().set_auto_accept_quit(true)
	get_tree().quit_on_go_back = false
	_bind("move_left", [KEY_A, KEY_LEFT])
	_bind("move_right", [KEY_D, KEY_RIGHT])
	_bind("move_forward", [KEY_W, KEY_UP])
	_bind("move_back", [KEY_S, KEY_DOWN])
	GameState.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(GameState.phase)


func _bind(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func get_move() -> Vector2:
	if GameState.phase != GameState.Phase.PLAYING:
		return Vector2.ZERO
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return (kb + touch_move).limit_length(1.0)


func add_look(radians: Vector2) -> void:
	_look += radians


func consume_look() -> Vector2:
	var l := _look
	_look = Vector2.ZERO
	return l


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		debug_last_key = "%s %s（keycode %d）" % [OS.get_keycode_string(event.keycode) if event.keycode != 0 else "無法辨識的按鍵", "按下" if event.pressed else "放開", event.keycode]
		if event.pressed and not event.echo and event.keycode == KEY_F3:
			debug_visible = not debug_visible
		# Esc must always close the chat box: a focused text field would otherwise swallow it
		# (and the player would be stuck typing instead of walking).
		if event.pressed and not event.echo and event.keycode == KEY_ESCAPE and GameState.phase == GameState.Phase.CHAT:
			pause_pressed.emit()
			get_viewport().set_input_as_handled()
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and GameState.phase == GameState.Phase.PLAYING:
		add_look(event.relative * MOUSE_SENS * sens_scale)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E, KEY_ENTER:
				interact_pressed.emit()
			KEY_T:
				chat_pressed.emit()
			KEY_J, KEY_TAB:
				journal_pressed.emit()
			KEY_ESCAPE:
				pause_pressed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		pause_pressed.emit()
	elif what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		pause_if_playing()


## The app went to the background (phone call, home button, alt-tab): freeze the loop so no
## time is lost while the player is away. Chat and reading panels count as playing.
func pause_if_playing() -> bool:
	if GameState.phase in [GameState.Phase.PLAYING, GameState.Phase.MODAL, GameState.Phase.CHAT]:
		GameState.phase = GameState.Phase.PAUSED
		return true
	return false


func _on_phase_changed(phase: int) -> void:
	if phase != GameState.Phase.PLAYING:
		touch_move = Vector2.ZERO
	if phase == GameState.Phase.PLAYING:
		get_viewport().gui_release_focus()  # no leftover button/text focus may eat keys
	var capture := phase == GameState.Phase.PLAYING and not touch_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE
