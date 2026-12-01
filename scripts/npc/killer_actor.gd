extends StaticBody3D
## The killer's figure. All behaviour lives in Threat; this only mirrors it into the scene.

const NpcVisual := preload("res://scripts/npc/npc_visual.gd")

var visual: Node3D
var _knife: MeshInstance3D
var _stride := 0.0


func _ready() -> void:
	set_meta("interact_id", "npc_killer")
	collision_layer = 2
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)
	visual = Node3D.new()
	visual.set_script(NpcVisual)
	add_child(visual)
	visual.setup("killer", "", "")
	_knife = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.03, 0.3)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.87, 0.9)
	m.metallic = 0.9
	m.roughness = 0.25
	bm.material = m
	_knife.mesh = bm
	_knife.position = Vector3(0.3, 1.0, 0.35)
	visual.add_child(_knife)
	visible = false


func _process(_delta: float) -> void:
	visible = Threat.present()
	collision_layer = 2 if visible else 0
	if not visible:
		return
	var gap := Threat.pos - position
	var moved := gap
	if gap.length() > 12.0:
		position = Threat.pos  # a new loop
		moved = Vector3.ZERO
	else:
		moved = gap.normalized() * minf(7.0 * _delta, gap.length()) if gap.length() > 0.001 else Vector3.ZERO
		position += moved
	_knife.visible = Threat.state in ["knife", "blinded", "stabbed"]
	if moved.length() > 0.001:
		_stride += moved.length()
		if _stride >= 0.9:
			_stride = 0.0
			Sfx.step_at(global_position)
	visual.update_motion(moved, "idle" if Threat.state in ["blinded", "boarded"] else "walk")
