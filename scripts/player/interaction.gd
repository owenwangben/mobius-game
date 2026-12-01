extends RayCast3D
## Looks at what the crosshair points at and routes the interact button to Events.
## A target only counts when Events says it is interactable right now.

signal target_changed(id: String, prompt: String)

const REACH := 2.8

var current_id := ""
var current_prompt := ""


func _ready() -> void:
	target_position = Vector3(0, 0, -REACH)
	collision_mask = 3
	Controls.interact_pressed.connect(_on_interact)


func _physics_process(_delta: float) -> void:
	var id := ""
	var prompt := ""
	if GameState.phase == GameState.Phase.PLAYING and is_colliding():
		var body := get_collider()
		if body != null and body.has_meta("interact_id"):
			id = body.get_meta("interact_id")
			prompt = Events.prompt_for(id)
			if prompt == "":
				id = ""
	if id != current_id or prompt != current_prompt:
		current_id = id
		current_prompt = prompt
		target_changed.emit(id, prompt)


func _on_interact() -> void:
	if GameState.phase == GameState.Phase.PLAYING and current_id != "":
		Events.activate(current_id)
