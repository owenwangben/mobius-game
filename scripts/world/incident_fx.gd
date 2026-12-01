extends Node
## Presentation of the 0:00 incident and the lead-up: lights flicker in the last seconds,
## then fail (fire) or stay steady (backup restored), the alarm light pulses while the
## alarm sounds. Pure presentation: outcomes are decided by TimeLoop/World.

signal flash(kind: String)  # "fire" | "saved", for the HUD's screen flash

const WARN_SECONDS := 10.0

var _lights: Array = []
var _alarm_light: OmniLight3D
var _blackout := 0.0


func setup(lights: Array, alarm_light: OmniLight3D) -> void:
	_lights = lights
	_alarm_light = alarm_light
	TimeLoop.loop_ended.connect(_on_loop_ended)


func _process(delta: float) -> void:
	_blackout = maxf(_blackout - delta, 0.0)
	var level := 1.0
	var warn := TimeLoop.remaining() < WARN_SECONDS and GameState.phase == GameState.Phase.PLAYING
	if warn and not World.backup_restored:
		# irregular flicker that gets worse towards 0:00
		var severity := 1.0 - TimeLoop.remaining() / WARN_SECONDS
		var t := Time.get_ticks_msec() * 0.001
		var noise := sin(t * 37.0) * sin(t * 11.0 + 1.3)
		level = 1.0 - maxf(0.0, noise - (0.6 - 0.45 * severity)) * (0.6 + 0.4 * severity)
	if _blackout > 0.0:
		level = 0.05 + 0.4 * absf(sin(Time.get_ticks_msec() * 0.03))
	for l in _lights:
		var base: float = l.get_meta("base_energy", 1.0)
		l.light_energy = base * level
	if _alarm_light != null:
		_alarm_light.light_energy = (1.5 + sin(Time.get_ticks_msec() * 0.012) * 1.5) if World.alarm_active() else 0.0


func _on_loop_ended() -> void:
	# called just before the reset: GameState.last_outcome is already decided
	var fire: bool = GameState.last_outcome == "fire"
	if fire:
		_blackout = 2.5
	flash.emit("fire" if fire else "saved")
