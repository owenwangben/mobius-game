extends Node3D
## Wall-mounted digital clock. The loop is the last 3 minutes before the incident, so it
## runs 23:14:00 -> 23:17:00 in step with TimeLoop and stands still at 23:17:00 when the
## loop ends. This is the in-world source of "the fire happened at 23:17:00".


var _label: Label3D
var _last := -1


func _ready() -> void:
	_label = Label3D.new()
	_label.font_size = 64
	_label.pixel_size = 0.0075
	_label.modulate = Color(1.0, 0.35, 0.18)
	_label.outline_size = 0
	_label.shaded = false
	_label.position = Vector3(0, 0, 0.005)
	add_child(_label)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


## "HH:MM:SS" for a loop-elapsed time in seconds (public so tests can check it).
static func text_for(elapsed: float) -> String:
	var t: int = TimeLoop.CLOCK_START_SECONDS + mini(int(elapsed), int(TimeLoop.LOOP_SECONDS))
	return "%02d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60]


func _refresh() -> void:
	var shown := mini(int(TimeLoop.elapsed), int(TimeLoop.LOOP_SECONDS))
	if shown == _last:
		return
	_last = shown
	_label.text = text_for(TimeLoop.elapsed)
