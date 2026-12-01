extends Node3D
## Human figure for an NPC: CC0 "Animated Human" (Quaternius), recoloured per role,
## with idle / walk / run / typing animations and a name tag. Pure presentation;
## all behaviour stays in npc_actor.gd.

const HUMAN := preload("res://assets/characters/human.fbx")
const BASE_TEXTURE := "res://assets/characters/textures/%s.png"
const MODEL_SCALE := 0.33  # the FBX is about 5 m tall; this gives roughly 1.75 m
const PREFIX := "Human Armature|"
## Women (Quaternius "Ultimate Modular Women", converted by tools/g3d; see docs/ASSETS.md):
## passenger id -> outfit. Their clips are plain "Idle" / "Walk" / "Run".
const WOMEN := {"p0": "Casual", "p2": "Formal", "p5": "Suit", "p7": "Worker"}
const SKIN_TONES := {"p0": Color(0.78, 0.55, 0.4), "p2": Color(0.7, 0.48, 0.34), "p5": Color(0.62, 0.42, 0.3), "p7": Color(0.5, 0.33, 0.24)}

var _anim: AnimationPlayer
var _prefix := PREFIX
var _current := ""
var _heading := 0.0


## role colours: shirt / trousers on top of the pack's own palette texture.
func setup(npc_id: String, display_name: String, role: String) -> void:
	var inst: Node3D
	if WOMEN.has(npc_id):
		inst = (load("res://assets/characters/women/%s.gltf" % WOMEN[npc_id]) as PackedScene).instantiate()
		add_child(inst)
		_prefix = ""
		_tint_skin(inst, SKIN_TONES.get(npc_id, Color(0.75, 0.52, 0.38)))
	else:
		inst = HUMAN.instantiate()
		inst.scale = Vector3.ONE * MODEL_SCALE
		add_child(inst)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _texture_for(npc_id)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.roughness = 0.85
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = mat
	_anim = inst.find_children("*", "AnimationPlayer", true, false)[0]
	for n in ["Idle", "Walk", "Run", "Working"]:
		if _anim.has_animation(_prefix + n):
			_anim.get_animation(_prefix + n).loop_mode = Animation.LOOP_LINEAR
	play("Idle")
	if display_name == "":
		return  # background passengers carry no name tag
	var tag := Label3D.new()
	tag.text = "%s\n%s" % [display_name, role]
	tag.font_size = 40
	tag.pixel_size = 0.0036
	tag.outline_size = 8
	tag.outline_modulate = Color(0, 0, 0, 0.9)
	tag.modulate = Color(1, 0.93, 0.7)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.shaded = false
	tag.position = Vector3(0, 2.05, 0)
	add_child(tag)


## Shirt / trouser colours for the background passengers ("p0".."p7").
const PASSENGER_CLOTHES := [
	[Color(0.55, 0.18, 0.16), Color(0.14, 0.14, 0.17)], [Color(0.25, 0.4, 0.3), Color(0.3, 0.27, 0.22)],
	[Color(0.62, 0.58, 0.5), Color(0.12, 0.17, 0.3)], [Color(0.2, 0.22, 0.28), Color(0.22, 0.2, 0.2)],
	[Color(0.5, 0.36, 0.2), Color(0.17, 0.19, 0.22)], [Color(0.7, 0.7, 0.72), Color(0.25, 0.25, 0.3)],
	[Color(0.35, 0.2, 0.4), Color(0.15, 0.15, 0.15)], [Color(0.18, 0.35, 0.5), Color(0.35, 0.3, 0.25)],
]


## The pack has one skin colour; give each woman her own by copying the "Skin" material.
func _tint_skin(inst: Node3D, tone: Color) -> void:
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(s) as StandardMaterial3D
			if src != null and src.resource_name == "Skin":
				var copy := src.duplicate() as StandardMaterial3D
				copy.albedo_color = tone
				m.set_surface_override_material(s, copy)


func _texture_for(npc_id: String) -> Texture2D:
	var idx := int(npc_id.substr(1)) if npc_id.length() > 1 and npc_id.begins_with("p") and npc_id.substr(1).is_valid_int() else -1
	var base := "ClothedLightSkin1" if (npc_id == "guard" or npc_id == "killer" or (idx >= 0 and idx % 2 == 0)) else "ClothedDarkSkin"
	var img: Image = (load(BASE_TEXTURE % base) as Texture2D).get_image()
	img.convert(Image.FORMAT_RGBA8)
	var remap := {}
	if idx >= 0:
		var c: Array = PASSENGER_CLOTHES[idx % PASSENGER_CLOTHES.size()]
		remap = {"64d769": c[0], "73a7c4": c[0], "1560bd": c[1]}
	elif npc_id == "killer":
		remap = {"64d769": Color(0.42, 0.45, 0.5), "1560bd": Color(0.17, 0.2, 0.27)}
	elif npc_id == "guard":
		remap = {"64d769": Color(0.12, 0.17, 0.30), "1560bd": Color(0.09, 0.10, 0.13)}
	else:
		remap = {"73a7c4": Color(0.42, 0.31, 0.21), "1560bd": Color(0.60, 0.53, 0.40)}
	for y in img.get_height():
		for x in img.get_width():
			var key := img.get_pixel(x, y).to_html(false)
			if remap.has(key):
				img.set_pixel(x, y, remap[key])
	return ImageTexture.create_from_image(img)


## Turn to face `yaw` (radians) without walking.
func face(yaw: float) -> void:
	_heading = yaw
	rotation.y = yaw


func play(anim: String) -> void:
	if anim == _current or _anim == null:
		return
	_current = anim
	var clip := _prefix + anim
	if not _anim.has_animation(clip):
		clip = _prefix + "Idle"
	_anim.play(clip, 0.2)


## Called every step by the actor: `move` is the displacement this step.
func update_motion(move: Vector3, state: String) -> void:
	if move.length() > 0.001:
		_heading = lerp_angle(_heading, atan2(move.x, move.z), 0.25)
		rotation.y = _heading
		play("Run" if state in ["flee", "rescue"] else "Walk")
	elif state == "at_locker":
		play("Working")
	else:
		play("Idle")
