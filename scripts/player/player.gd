extends CharacterBody3D
## First-person movement and camera. Input comes from Controls only.

const MOVE_SPEED := 3.5
const MAX_PITCH := deg_to_rad(80.0)

const STRIDE := 1.7  # metres per footstep sound

@onready var head: Node3D = $Head
var _stride := 0.0
var spawn_transform := Transform3D.IDENTITY


func _physics_process(_delta: float) -> void:
	World.player_pos = global_position
	var look := Controls.consume_look()
	if GameState.phase != GameState.Phase.PLAYING:
		velocity = Vector3.ZERO
		return
	rotate_y(-look.x)
	head.rotation.x = clampf(head.rotation.x - look.y, -MAX_PITCH, MAX_PITCH)
	var m := Controls.get_move()
	var dir := (global_transform.basis * Vector3(m.x, 0.0, m.y))
	velocity = Vector3(dir.x * MOVE_SPEED, -2.0, dir.z * MOVE_SPEED)
	var before := global_position
	move_and_slide()
	_stride += before.distance_to(global_position)
	if _stride >= STRIDE:
		_stride = 0.0
		Sfx.step()


func respawn() -> void:
	global_transform = spawn_transform
	head.rotation = Vector3.ZERO
	velocity = Vector3.ZERO
