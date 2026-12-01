extends SceneTree
## Writes each generated sound to docs/audio/*.wav so they can be auditioned outside the game.
func _init() -> void:
	await process_frame
	var sfx = root.get_node("Sfx")
	DirAccess.make_dir_recursive_absolute("res://docs/audio")
	for n in sfx._players:
		var s: AudioStreamWAV = sfx._players[n].stream
		s.save_to_wav("res://docs/audio/%s.wav" % n)
	var i := 0
	for s in sfx._variants["step"]:
		s.save_to_wav("res://docs/audio/step%d.wav" % i)
		i += 1
	sfx._alarm.stream.save_to_wav("res://docs/audio/alarm.wav")
	sfx._bed.stream.save_to_wav("res://docs/audio/bed_loop.wav")
	sfx._heart.stream.save_to_wav("res://docs/audio/heartbeat.wav")
	for an in sfx._amb:
		sfx._amb[an].save_to_wav("res://docs/audio/amb_%s.wav" % an)
	var k := 0
	for st in sfx._stingers:
		st.save_to_wav("res://docs/audio/stinger%d.wav" % k)
		k += 1
	print("exported")
	quit()
