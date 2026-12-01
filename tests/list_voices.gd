extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	await process_frame
	var id: String = root.get_node("Sfx")._male_voice()
	print("MALE_VOICE ", id)
	quit()
