extends Node
## Procedurally generated audio (no audio assets, so no licensing): a room-tone bed with
## fluorescent hum, footsteps, door/locker/switch foley, a ticking clock for the last 30 s,
## the alarm and the incident rumble. Mostly filtered noise rather than pure tones.

const RATE := 22050
const SPEECH_RATE := 1.6
const TICK_FROM := 30.0  # seconds left when the clock starts ticking

## A line is being spoken (or announced): the HUD shows it as a subtitle.
signal subtitle(speaker: String, text: String, seconds: float)

var enabled := true
var tts_enabled := true
## Subtitles are on by default: speech depends on which voices the device has.
var subtitles_enabled := true

var _players := {}
var _variants := {}  # name -> Array[AudioStreamWAV]
var _alarm: AudioStreamPlayer
const BED_DB_START := -15.0
const BED_DB_END := -6.0

var _heart: AudioStreamPlayer
var _stingers: Array = []
var _stinger_players: Array[AudioStreamPlayer] = []
var _self_steps: Array[AudioStreamPlayer] = []
var _next_self := 0
var _t_prev := -1.0
var _stinger_wait := 6.0
var _amb := {}
var _amb_players := {}
var _amb_wait := 3.0
var _bed: AudioStreamPlayer
var _hum: AudioStreamPlayer
var _pool3d: Array[AudioStreamPlayer3D] = []
var _next3d := 0
var _last_tick := -1
var _prev := {"door": false, "locker": false, "backup": false}
var _rng := RandomNumberGenerator.new()
var _voices := {}


func _ready() -> void:
	_rng.seed = 2317
	_add("blip", _click(0.05, 1800.0, 0.18), 3.0)
	_add("clue", _chime(), 2.0)
	_add("reset", _reset_sweep())
	_add("end", _end_chord())
	_add("door", _door())
	_add("locker", _locker())
	_add("switch", _switch(), 4.0)
	_add("boom", _boom())
	_add("tick", _click(0.03, 3200.0, 0.3), 3.0)
	_add("tock", _click(0.03, 2300.0, 0.3), 3.0)
	_add("key", _click(0.04, 2600.0, 0.22), 3.0)
	_add("train_arrive", _train_arrive(), -4.0)
	_add("train_leave", _train(), -4.0)
	_add("door_beep", _door_beep(), -10.0)
	_add("pa", _pa_chime(), -8.0)
	_variants["step"] = [_step(0), _step(1), _step(2), _step(3)]
	for i in 4:
		var sp := AudioStreamPlayer.new()
		sp.stream = _variants["step"][i]
		sp.volume_db = -1.0
		add_child(sp)
		_self_steps.append(sp)
	for i in 8:
		var p := AudioStreamPlayer3D.new()
		p.stream = _variants["step"][i % 4]
		p.max_distance = 18.0
		p.unit_size = 3.0
		add_child(p)
		_pool3d.append(p)
	_alarm = AudioStreamPlayer.new()
	_alarm.stream = _alarm_loop()
	_alarm.volume_db = -6.0
	add_child(_alarm)
	_bed = _loop_player(_tense_bed(), BED_DB_START)
	_hum = _loop_player(_hum_loop(), -32.0)
	_heart = _loop_player(_heartbeat(), -80.0)
	_stingers = [_thud(), _creak(), _swell()]
	for st in _stingers:
		var stp := AudioStreamPlayer.new()
		stp.stream = st
		add_child(stp)
		_stinger_players.append(stp)
	_amb = {"train": _train(), "pa": _pa_chime(), "drip": _drip()}
	for an in _amb:
		var ap := AudioStreamPlayer.new()
		ap.stream = _amb[an]
		add_child(ap)
		_amb_players[an] = ap
	Events.result.connect(func(_t, _x, _m): play("blip"))
	Clues.clue_found.connect(func(_id): play("clue"))
	TimeLoop.loop_reset.connect(_on_reset)
	TimeLoop.advanced.connect(_on_advanced)
	TimeLoop.loop_ended.connect(_on_loop_ended)
	World.changed.connect(_on_world_changed)
	Threat.changed.connect(_on_threat_changed)
	_add("spray", _spray(), -6.0)
	_add("knife", _swell(), -4.0)
	_add("stab", _thud(), -2.0)
	GameState.phase_changed.connect(_on_phase)
	_on_phase(GameState.phase)
	_prev_sync()


func play(name: String) -> void:
	if enabled and _players.has(name):
		_players[name].play()


## One footstep for the player (2D, centred).
func step() -> void:
	if enabled:
		var p := _self_steps[_next_self]
		_next_self = (_next_self + 1) % _self_steps.size()
		p.pitch_scale = _rng.randf_range(0.9, 1.1)
		p.play()


## One footstep at a place in the world (NPCs), positioned in 3D.
func step_at(pos: Vector3) -> void:
	if not enabled:
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % _pool3d.size()
	p.pitch_scale = _rng.randf_range(0.8, 1.0)
	p.global_position = pos + Vector3(0, 0.1, 0)
	p.play()


## Reads an NPC line aloud with the system text-to-speech, if it has a Chinese voice.
func speak(text: String, speaker: String) -> void:
	if text == "":
		return
	subtitle.emit(speaker, spoken_text(text), subtitle_seconds(text))
	if not (enabled and tts_enabled):
		return
	var voice := _voice_for(speaker)
	if voice == "":
		return
	# men share one male voice (pitch tells them apart); the women use the system's female voices
	var pitch := 0.8 if speaker == "老吳" else (0.65 if speaker == "男乘客" else 1.0)
	DisplayServer.tts_stop()
	DisplayServer.tts_speak(spoken_text(text), voice, 60, pitch, SPEECH_RATE)


const FEMALE_NAMES := ["林小姐", "王太太", "小雅"]


## The voice for a speaker: a female Chinese voice for the women (alternating between the ones
## installed), the male voice for everyone else, and the male voice again if none is installed.
func _voice_for(speaker: String) -> String:
	if speaker in FEMALE_NAMES:
		var women := []
		for v in DisplayServer.tts_get_voices():
			var n := str(v["name"]).to_lower()
			if str(v["language"]).begins_with("zh") and (n.contains("hanhan") or n.contains("yating") or n.contains("huihui") or n.contains("hsiaochen") or n.contains("xiaoxiao")):
				women.append(v["id"])
		if not women.is_empty():
			return women[hash(speaker) % women.size()]
	return _male_voice()


## The system's male Chinese voice (Windows ships "Microsoft Zhiwei"); never a female one.
func _male_voice() -> String:
	var fallback := ""
	for v in DisplayServer.tts_get_voices():
		if not str(v["language"]).begins_with("zh"):
			continue
		var n := str(v["name"]).to_lower()
		for male in ["zhiwei", "kangkang", "yunyang", "yunjian", "danny", "bruce"]:
			if n.contains(male):
				return v["id"]
		if fallback == "" and not (n.contains("hanhan") or n.contains("yating") or n.contains("huihui") or n.contains("xiaoxiao") or n.contains("hsiaochen")):
			fallback = v["id"]
	return fallback


## What to read aloud: no "老吳：" name tag and no （stage directions）.
static func spoken_text(text: String) -> String:
	var re := RegEx.new()
	re.compile("^\\s*[^：:\\s（(]{1,6}[：:]\\s*")
	var t := re.sub(text, "")
	re.compile("[（(][^）)]*[）)]")
	return re.sub(t, "", true).strip_edges()


# --- reactions ------------------------------------------------------------------------

func _prev_sync() -> void:
	_prev = {"door": World.door_unlocked, "locker": World.locker_open, "backup": World.backup_restored}


func _on_world_changed() -> void:
	if World.door_unlocked and not _prev["door"]:
		play("door")
	if World.locker_open and not _prev["locker"]:
		play("locker")
	if World.backup_restored and not _prev["backup"]:
		play("switch")
	_prev_sync()
	if World.alarm_active() and not _alarm.playing:
		_alarm.play()
	elif not World.alarm_active():
		_alarm.stop()


var _threat_state := ""


func _on_threat_changed() -> void:
	if Threat.state == _threat_state:
		return
	_threat_state = Threat.state
	match Threat.state:
		"knife":
			play("knife")
		"blinded":
			play("spray")
		"stabbed":
			play("stab")
		"subdued":
			play("clue")


func _on_reset(_n) -> void:
	_threat_state = ""
	_t_prev = -1.0
	_last_tick = -1
	_prev_sync()
	play("reset")


func _on_advanced(dt = 0.0) -> void:
	_train_cues(TimeLoop.elapsed)
	var left := TimeLoop.LOOP_SECONDS - TimeLoop.elapsed
	# the dread builds as the loop runs down: bed swells, heartbeat fades in over the last minute
	var urgency := clampf(TimeLoop.elapsed / TimeLoop.LOOP_SECONDS, 0.0, 1.0)
	_bed.volume_db = lerpf(BED_DB_START, BED_DB_END, urgency)
	var heart := clampf(1.0 - left / 60.0, 0.0, 1.0)
	_heart.volume_db = lerpf(-80.0, -5.0, heart) if heart > 0.0 else -80.0
	_amb_wait -= dt
	if _amb_wait <= 0.0:
		_amb_wait = _rng.randf_range(6.0, 14.0)
		var pick := _rng.randi() % 4
		var kind: Array = [["pa", -14.0], ["drip", -20.0], ["drip", -20.0], ["train", -24.0]][pick]
		var ap: AudioStreamPlayer = _amb_players[kind[0]]
		ap.volume_db = kind[1]
		ap.pitch_scale = _rng.randf_range(0.92, 1.08)
		ap.play()
	_stinger_wait -= dt
	if _stinger_wait <= 0.0:
		_stinger_wait = _rng.randf_range(7.0, 16.0)
		var stp: AudioStreamPlayer = _stinger_players[_rng.randi() % _stinger_players.size()]
		stp.volume_db = _rng.randf_range(-20.0, -13.0)
		stp.pitch_scale = _rng.randf_range(0.85, 1.15)
		stp.play()
	if left > TICK_FROM or left < 0.0:
		return
	var sec := int(ceil(left))
	if sec != _last_tick:
		_last_tick = sec
		if sec > 0:
			play("tick" if sec % 2 == 0 else "tock")


## Cues tied to the train's timetable (see train.gd): arrival, door beeps, departure.
## Station announcements: a chime, then a male voice reads the notice (when the system has one).
const PA_CUES := [
	[2.0, "各位旅客請注意，第一月台，列車即將進站，請站在黃線後方候車，注意安全。"],
	[13.0, "各位旅客請注意，列車已進站，請依序上下車，並注意月台與列車之間的空隙。"],
	[70.0, "各位旅客請注意，請隨時留意您的隨身行李，不要將行李放在無人看管的地方。"],
	[120.0, "各位旅客請注意，二十三點十七分的列車，即將準時開車，尚未上車的旅客，請儘速上車。"],
	[165.0, "列車即將關門，請勿強行上車，謝謝您的合作。"],
]


func announce(text: String) -> void:
	if not enabled:
		return
	play("pa")
	await get_tree().create_timer(1.8).timeout
	if GameState.phase == GameState.Phase.MENU:
		return
	subtitle.emit("廣播", text, subtitle_seconds(text) + 1.0)
	var voice := _male_voice()
	if tts_enabled and voice != "":
		DisplayServer.tts_speak(text, voice, 70, 1.0, 1.1, 0, false)


## How long a subtitle stays up: reading time, not speaking time.
static func subtitle_seconds(text: String) -> float:
	return clampf(1.5 + text.length() * 0.22, 2.5, 12.0)


## Silences speech right away (the game was paused or sent to the background).
func hush() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		DisplayServer.tts_stop()


func _train_cues(t: float) -> void:
	for cue in PA_CUES:
		if _t_prev < cue[0] and t >= cue[0] and _t_prev >= 0.0 or (cue[0] == 2.0 and _t_prev < 0.0 and t >= 2.0):
			announce(cue[1])
	for cue in [[0.0, "train_arrive"], [10.5, "door_beep"], [172.0, "door_beep"], [174.5, "train_leave"]]:
		if _t_prev < cue[0] and t >= cue[0] and (_t_prev >= 0.0 or cue[0] == 0.0):
			play(cue[1])
	if _t_prev < 0.0 and t > 0.0:
		play("train_arrive")
	_t_prev = t


func _on_loop_ended() -> void:
	if Threat.blast_at_end():
		play("boom")


func _on_phase(phase: int) -> void:
	var live := phase == GameState.Phase.PLAYING or phase == GameState.Phase.MODAL or phase == GameState.Phase.CHAT
	_alarm.stream_paused = not live
	_bed.stream_paused = phase == GameState.Phase.MENU
	_hum.stream_paused = phase == GameState.Phase.MENU
	_heart.stream_paused = not live
	if phase == GameState.Phase.PAUSED:
		hush()
	if phase == GameState.Phase.ENDING:
		_alarm.stop()
		play("end")


# --- plumbing -------------------------------------------------------------------------

func _add(name: String, stream: AudioStreamWAV, db := 0.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	_players[name] = p


func _loop_player(stream: AudioStreamWAV, db: float) -> AudioStreamPlayer:
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = stream.data.size() / 2 - PAD
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	p.autoplay = true
	add_child(p)
	return p


# --- synthesis ------------------------------------------------------------------------

func _noise(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = _rng.randf_range(-1.0, 1.0)
	return out


## One-pole low-pass; `cut` in Hz.
func _lp(x: PackedFloat32Array, cut: float) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * cut / RATE)
	var y := 0.0
	var out := PackedFloat32Array()
	out.resize(x.size())
	for i in x.size():
		y += a * (x[i] - y)
		out[i] = y
	return out


## High-pass = signal minus its low-pass.
func _hp(x: PackedFloat32Array, cut: float) -> PackedFloat32Array:
	var l := _lp(x, cut)
	var out := PackedFloat32Array()
	out.resize(x.size())
	for i in x.size():
		out[i] = x[i] - l[i]
	return out


func _norm(x: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0001
	for v in x:
		m = maxf(m, absf(v))
	for i in x.size():
		x[i] = x[i] / m * peak
	return x


## Make an equal-power crossfade of the tail into the head so the loop has no click.
func _seamless(x: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := x.size() - fade
	var out := x.slice(0, n)
	for i in fade:
		var t := float(i) / fade
		out[i] = x[i] * sin(t * PI * 0.5) + x[n + i] * cos(t * PI * 0.5)
	return out


func _decay(i: int, n: int, power := 2.0) -> float:
	return pow(1.0 - float(i) / n, power)


## Dissonant low drone: detuned tones around a tritone that beat against each other, a slow
## swell, and a thin layer of dark air. Every frequency is a whole number of cycles in the
## 8 s loop, so it repeats without a click.
func _tense_bed() -> AudioStreamWAV:
	var n := RATE * 8
	var air := _seamless(_lp(_noise(n + RATE), 260.0), RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var swell := 0.7 + 0.3 * sin(TAU * 0.25 * t)
		var v := sin(TAU * 55.0 * t) * 0.9 + sin(TAU * 58.25 * t) * 0.8  # slow ~3 Hz beat
		v += sin(TAU * 77.75 * t) * 0.35 * (0.5 + 0.5 * sin(TAU * 0.125 * t))  # tritone creeping in
		v += sin(TAU * 110.0 * t) * 0.3 + sin(TAU * 220.0 * t) * 0.22 * swell + sin(TAU * 233.0 * t) * 0.2 * (1.0 - swell + 0.3)
		v += sin(TAU * 349.5 * t) * 0.07 * (0.5 + 0.5 * sin(TAU * 0.375 * t))
		s[i] = v * swell + air[i] * 1.6
	return _make(_norm(s, 0.7))


## "Lub-dub" once per second, felt more than heard.
func _heartbeat() -> AudioStreamWAV:
	var n := RATE
	var s := PackedFloat32Array()
	s.resize(n)
	for beat in [[0.0, 1.0], [0.28, 0.65]]:
		var off := int(RATE * beat[0])
		for i in int(RATE * 0.22):
			if off + i < n:
				var t := float(i) / RATE
				s[off + i] += sin(TAU * (62.0 - 90.0 * t) * t) * exp(-t * 18.0) * beat[1]
	return _make(_norm(s, 0.9))


## A train passing outside: rumble swelling and fading, rail joints clacking, a far horn.
func _train() -> AudioStreamWAV:
	var n := int(RATE * 9.0)
	var rumble := _lp(_noise(n), 260.0)
	var hiss := _lp(_noise(n), 2200.0)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / n
		var tt := float(i) / RATE
		var env := pow(sin(t * PI), 2.0)
		var clack := pow(maxf(0.0, sin(TAU * 7.0 * tt)), 12.0)
		var horn := (sin(TAU * 311.0 * tt) + sin(TAU * 392.0 * tt)) * 0.12 * pow(sin(clampf(t * 2.0, 0.0, 1.0) * PI), 2.0) * (1.0 if t < 0.5 else 0.0)
		s[i] = (rumble[i] * 2.4 + hiss[i] * (0.25 + 0.6 * clack)) * env + horn
	return _make(_norm(s, 0.7))


## Station announcement chime: soft two-note ding-dong with a long ring.
func _pa_chime() -> AudioStreamWAV:
	var n := int(RATE * 2.8)
	var s := PackedFloat32Array()
	s.resize(n)
	for note in [[0.0, 784.0], [0.9, 587.0]]:
		var off := int(RATE * note[0])
		for i in range(0, n - off):
			var t := float(i) / RATE
			s[off + i] += (sin(TAU * note[1] * t) + 0.35 * sin(TAU * note[1] * 2.76 * t)) * exp(-t * 2.6)
	return _make(_norm(_lp(s, 4000.0), 0.4))


func _drip() -> AudioStreamWAV:
	var n := int(RATE * 0.5)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		phase += TAU * (1500.0 - 900.0 * minf(t * 12.0, 1.0)) / RATE
		s[i] = sin(phase) * exp(-t * 22.0)
	for i in range(int(RATE * 0.17), n):
		s[i] += s[i - int(RATE * 0.17)] * 0.3
	return _make(_norm(s, 0.35))


## Arrival: the rumble builds, brakes squeal and fall in pitch, then air hisses out.
func _train_arrive() -> AudioStreamWAV:
	var n := int(RATE * 10.5)
	var rumble := _lp(_noise(n), 240.0)
	var hiss := _lp(_noise(n), 3000.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var rise := clampf(t / 6.0, 0.0, 1.0)
		var fall := clampf((10.5 - t) / 3.0, 0.0, 1.0)
		var squeal := 0.0
		if t > 5.5 and t < 9.5:
			phase += TAU * lerpf(2200.0, 900.0, (t - 5.5) / 4.0) / RATE
			squeal = sin(phase) * 0.07 * sin((t - 5.5) / 4.0 * PI)
		var air := hiss[i] * 0.5 * clampf((t - 9.0) / 0.3, 0.0, 1.0) * exp(-(t - 9.0) * 1.5) if t > 9.0 else 0.0
		s[i] = rumble[i] * 2.6 * rise * rise * fall + hiss[i] * 0.2 * rise * fall + squeal + air
	return _make(_norm(s, 0.75))


func _door_beep() -> AudioStreamWAV:
	var n := int(RATE * 1.0)
	var s := PackedFloat32Array()
	s.resize(n)
	for k in 3:
		var off := int(RATE * 0.28 * k)
		for i in int(RATE * 0.14):
			s[off + i] = sin(TAU * 1100.0 * i / RATE) * 0.6 * minf(float(i) / 120.0, 1.0)
	return _make(s)


func _spray() -> AudioStreamWAV:
	var n := int(RATE * 0.9)
	var nz := _hp(_noise(n), 1500.0)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = nz[i] * minf(t * 30.0, 1.0) * exp(-t * 2.2)
	return _make(_norm(s, 0.7))


func _thud() -> AudioStreamWAV:
	var n := int(RATE * 1.6)
	var nz := _lp(_noise(n), 220.0)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 48.0 * t) * 0.8 + nz[i] * 1.5) * exp(-t * 3.2)
	return _make(_norm(s, 0.8))


func _creak() -> AudioStreamWAV:
	var n := int(RATE * 1.8)
	var nz := _noise(n)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * (260.0 + 140.0 * sin(t * 5.0) - 80.0 * t) / RATE
		s[i] = (sin(phase) * 0.5 + sin(phase * 2.01) * 0.25 + nz[i] * 0.05) * sin(t * PI)
	return _make(_norm(_lp(s, 1800.0), 0.5))


## Slow dissonant swell (minor second) like a held string note, fading in and out.
func _swell() -> AudioStreamWAV:
	var n := int(RATE * 4.0)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / n
		var tt := float(i) / RATE
		s[i] = (sin(TAU * 311.0 * tt) + sin(TAU * 329.6 * tt) * 0.9 + sin(TAU * 622.0 * tt) * 0.2) * pow(sin(t * PI), 2.0)
	return _make(_norm(_lp(s, 1500.0), 0.35))


func _room_tone() -> AudioStreamWAV:
	var n := RATE * 6
	var base := _lp(_noise(n + RATE), 380.0)
	var air := _lp(_noise(n + RATE), 1500.0)
	var mix := PackedFloat32Array()
	mix.resize(n + RATE)
	for i in mix.size():
		mix[i] = base[i] * 1.0 + air[i] * 0.25
	return _make(_seamless(_norm(mix, 0.7), RATE))


func _hum_loop() -> AudioStreamWAV:
	# Mains hum at 100 Hz (2 s = exactly 200 cycles) with harmonics and a little buzz.
	var n := RATE * 2
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = sin(TAU * 100.0 * t) * 0.5 + sin(TAU * 200.0 * t) * 0.22 + sin(TAU * 300.0 * t) * 0.14 + sin(TAU * 50.0 * t) * 0.25
	return _make(_norm(s, 0.6))


## A shoe on concrete: a sharp heel tick, a short low body, then a faint echo off the walls.
func _step(seed_i: int) -> AudioStreamWAV:
	var n := int(RATE * 0.45)
	var tick := _hp(_lp(_noise(n), 1500.0), 200.0)
	var scuff := _lp(_noise(n), 500.0)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 78.0 + seed_i * 6.0
	for i in n:
		var t := float(i) / RATE
		# a dull heel strike, a heavy low body that drops in pitch, and a soft scuff
		out[i] = tick[i] * exp(-t * 70.0) * 0.9 + sin(TAU * (f - 25.0 * minf(t * 10.0, 1.0)) * t) * exp(-t * 26.0) * 1.3 + scuff[i] * exp(-t * 18.0) * 0.5
	var echo := int(RATE * (0.13 + 0.01 * seed_i))
	for i in range(n - 1, echo - 1, -1):
		out[i] += out[i - echo] * 0.22
	return _make(_lp(_norm(out, 0.6), 2200.0))


func _click(dur: float, tone: float, vol: float) -> AudioStreamWAV:
	var n := int(RATE * dur)
	var nz := _hp(_noise(n), 800.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = (nz[i] * 0.6 + sin(TAU * tone * i / RATE) * 0.4) * _decay(i, n, 5.0)
	return _make(_norm(out, vol))


func _clack(n: int, f: float, ring: float) -> PackedFloat32Array:
	var nz := _hp(_noise(n), 600.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (nz[i] * 0.7 + sin(TAU * f * t) * 0.5 + sin(TAU * f * 2.7 * t) * 0.25) * exp(-t * ring)
	return out


func _door() -> AudioStreamWAV:
	# Relay click, then the bolt's heavy clack.
	var n := int(RATE * 0.7)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := _clack(int(RATE * 0.12), 1700.0, 60.0)
	var b := _clack(int(RATE * 0.4), 320.0, 18.0)
	var off := int(RATE * 0.18)
	for i in a.size():
		out[i] += a[i] * 0.5
	for i in b.size():
		if off + i < n:
			out[off + i] += b[i]
	return _make(_norm(out, 0.6))


func _locker() -> AudioStreamWAV:
	# Latch click, then a metal creak (band-passed noise with a slow sweep) and a soft bump.
	var n := int(RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	var latch := _clack(int(RATE * 0.1), 2100.0, 70.0)
	for i in latch.size():
		out[i] += latch[i] * 0.6
	var nz := _noise(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		if t > 0.1 and t < 0.85:
			phase += TAU * lerpf(520.0, 300.0, t) / RATE
			var env := sin((t - 0.1) / 0.75 * PI)
			out[i] += (sin(phase) * 0.35 + sin(phase * 2.03) * 0.2 + nz[i] * 0.06) * env * 0.5
	var bump := _clack(int(RATE * 0.2), 150.0, 20.0)
	var off := int(RATE * 0.7)
	for i in bump.size():
		if off + i < n:
			out[off + i] += bump[i] * 0.6
	return _make(_norm(out, 0.55))


func _switch() -> AudioStreamWAV:
	var a := _clack(int(RATE * 0.35), 240.0, 22.0)
	var out := PackedFloat32Array()
	out.resize(int(RATE * 0.9))
	for i in a.size():
		out[i] = a[i]
	# a brief rising electrical whine as the backup comes up
	for i in out.size():
		var t := float(i) / RATE
		if t > 0.15:
			out[i] += sin(TAU * lerpf(120.0, 260.0, minf((t - 0.15) / 0.7, 1.0)) * t) * 0.18 * exp(-(t - 0.15) * 3.0)
	return _make(_norm(out, 0.55))


func _boom() -> AudioStreamWAV:
	var n := int(RATE * 2.6)
	var rumble := _lp(_noise(n), 140.0)
	var crackle := _hp(_noise(n), 2500.0)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var crack := crackle[i] * (1.0 if _rng.randf() < 0.12 else 0.0) * exp(-t * 1.2)
		out[i] = rumble[i] * 3.0 * exp(-t * 1.1) + sin(TAU * 42.0 * t) * 0.8 * exp(-t * 1.6) + crack * 0.6
	return _make(_norm(out, 0.85))


func _alarm_loop() -> AudioStreamWAV:
	# Electronic bell: 2-tone with harmonics, 0.5 s each, loops cleanly.
	var seg := RATE / 2
	var s := PackedFloat32Array()
	for f in [960.0, 720.0]:
		for i in seg:
			var t := float(i) / RATE
			var env := minf(i / 200.0, 1.0) * (0.75 + 0.25 * _decay(i, seg, 1.0))
			s.append((sin(TAU * f * t) + 0.4 * sin(TAU * f * 2.0 * t) + 0.2 * sin(TAU * f * 3.0 * t)) * env)
	var w := _make(_norm(s, 0.5))
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = s.size()
	return w


func _chime() -> AudioStreamWAV:
	var n := int(RATE * 0.9)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 740.0 * t) + 0.5 * sin(TAU * 1480.0 * t * 1.003) + 0.2 * sin(TAU * 2220.0 * t)) * exp(-t * 4.5)
	return _make(_norm(s, 0.28))


func _reset_sweep() -> AudioStreamWAV:
	var n := int(RATE * 1.3)
	var nz := _lp(_noise(n), 900.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * lerpf(520.0, 55.0, t) / RATE
		s[i] = (sin(phase) * 0.6 + nz[i] * 0.8 * (1.0 - t)) * sin(t * PI) * (1.0 - t * 0.4)
	return _make(_norm(s, 0.45))


func _end_chord() -> AudioStreamWAV:
	var n := int(RATE * 2.2)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for f in [196.0, 247.0, 294.0, 392.0]:
			v += sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)
		s[i] = v * minf(t * 6.0, 1.0) * exp(-t * 1.4)
	return _make(_norm(s, 0.3))


## Every stream gets PAD samples of silence after its end: the mixer interpolates a few samples
## ahead, and on Android (pitch-shifted playback) that read ran off the buffer and crashed.
const PAD := 4096


func _make(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize((samples.size() + PAD) * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
