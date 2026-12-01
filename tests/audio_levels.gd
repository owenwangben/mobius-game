extends SceneTree
## Prints peak / RMS (dBFS) of every generated sound plus the player volume it plays at.
func _initialize() -> void:
	_run.call_deferred()

func _db(x: float) -> float:
	return 20.0 * log(maxf(x, 0.000001)) / log(10.0)

func _stat(name: String, s: AudioStreamWAV, vol_db: float) -> void:
	var d := s.data
	var n := d.size() / 2
	var peak := 0.0
	var sum := 0.0
	for i in n:
		var v := float(d.decode_s16(i * 2)) / 32768.0
		peak = maxf(peak, absf(v))
		sum += v * v
	var rms := sqrt(sum / maxf(n, 1))
	print("LEVEL %-14s dur %5.1fs peak %6.1f rms %6.1f  played at %6.1f dB -> rms %6.1f" % [name, float(n) / s.mix_rate, _db(peak), _db(rms), vol_db, _db(rms) + vol_db])

func _run() -> void:
	await process_frame
	var sfx = root.get_node("Sfx")
	for n in sfx._players:
		_stat(n, sfx._players[n].stream, sfx._players[n].volume_db)
	_stat("bed", sfx._bed.stream, sfx.BED_DB_START)
	_stat("bed(end)", sfx._bed.stream, sfx.BED_DB_END)
	_stat("hum", sfx._hum.stream, sfx._hum.volume_db)
	_stat("heart", sfx._heart.stream, -9.0)
	_stat("alarm", sfx._alarm.stream, sfx._alarm.volume_db)
	for k in sfx._amb:
		_stat("amb_" + k, sfx._amb[k], -14.0)
	var i := 0
	for s in sfx._stingers:
		_stat("stinger%d" % i, s, -16.0)
		i += 1
	quit()
