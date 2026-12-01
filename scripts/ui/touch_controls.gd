extends Control
## Two-thumb touch overlay: floating move stick on the left, look-drag on the
## right, USE / LOG / pause buttons. Each finger is tracked by its own touch
## index, so moving and looking work at the same time.

const STICK_RADIUS := 90.0
const LEFT_ZONE := 0.45

var _stick_idx := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_idx := -1
var _button_for := {}  # touch index -> button name


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	GameState.phase_changed.connect(func(_p): release_all())


func _vp() -> Vector2:
	return get_viewport_rect().size


func _buttons() -> Dictionary:
	var s := _vp()
	return {
		"interact": [Vector2(s.x - 150, s.y - 170), 72.0, "互動"],
		"ask": [Vector2(s.x - 310, s.y - 110), 54.0, "詢問"],
		"journal": [Vector2(s.x - 160, 60), 40.0, "線索"],
		"pause": [Vector2(s.x - 60, 60), 40.0, "暫停"],
	}


func release_all() -> void:
	_stick_idx = -1
	_look_idx = -1
	_button_for.clear()
	Controls.touch_move = Vector2.ZERO
	queue_redraw()


func _process(_delta: float) -> void:
	visible = Controls.touch_mode and GameState.phase == GameState.Phase.PLAYING
	if visible:
		queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, event.relative)


func _press(idx: int, pos: Vector2) -> void:
	var buttons := _buttons()
	for name in buttons:
		var b: Array = buttons[name]
		if pos.distance_to(b[0]) <= b[1]:
			_button_for[idx] = name
			match name:
				"interact":
					Controls.interact_pressed.emit()
				"ask":
					Controls.chat_pressed.emit()
				"journal":
					Controls.journal_pressed.emit()
				"pause":
					Controls.pause_pressed.emit()
			return
	if pos.x < _vp().x * LEFT_ZONE:
		if _stick_idx == -1:
			_stick_idx = idx
			_stick_origin = pos
			_stick_pos = pos
	elif _look_idx == -1:
		_look_idx = idx


func _release(idx: int) -> void:
	_button_for.erase(idx)
	if idx == _stick_idx:
		_stick_idx = -1
		Controls.touch_move = Vector2.ZERO
	if idx == _look_idx:
		_look_idx = -1


func _drag(idx: int, pos: Vector2, relative: Vector2) -> void:
	if idx == _stick_idx:
		_stick_pos = pos
		Controls.touch_move = ((pos - _stick_origin) / STICK_RADIUS).limit_length(1.0)
	elif idx == _look_idx:
		Controls.add_look(relative * Controls.TOUCH_SENS * Controls.sens_scale)


func _draw() -> void:
	var base := _stick_origin if _stick_idx != -1 else Vector2(170, _vp().y - 170)
	var knob := base + (Controls.touch_move * STICK_RADIUS)
	draw_circle(base, STICK_RADIUS, Color(1, 1, 1, 0.12))
	draw_arc(base, STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.4), 3.0)
	draw_circle(knob, 38.0, Color(1, 1, 1, 0.35))
	var font := ThemeDB.fallback_font
	var buttons := _buttons()
	for name in buttons:
		var b: Array = buttons[name]
		draw_circle(b[0], b[1], Color(1, 1, 1, 0.18))
		draw_arc(b[0], b[1], 0, TAU, 40, Color(1, 1, 1, 0.5), 3.0)
		var label: String = b[2]
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		draw_string(font, b[0] + Vector2(-ts.x / 2.0, 8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1, 0.9))
