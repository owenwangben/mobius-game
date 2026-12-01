extends CanvasLayer
## Camera look: vignette and animated film grain drawn over the 3D view (under the HUD),
## plus a few drifting dust motes in the hall.

const SHADER := """
shader_type canvas_item;
uniform float grain = 0.05;
uniform float vignette = 0.5;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = UV - 0.5;
	float v = smoothstep(0.35, 0.85, length(uv * vec2(1.0, 0.9))) * vignette;
	float n = h(FRAGCOORD.xy + floor(TIME * 24.0) * 17.0) - 0.5;
	float a = clamp(v + abs(n) * grain * 2.0, 0.0, 1.0);
	vec3 c = v > abs(n) * grain * 2.0 ? vec3(0.0) : vec3(n > 0.0 ? 1.0 : 0.0);
	COLOR = vec4(c, a);
}
"""


func _ready() -> void:
	layer = 0
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	if OS.has_feature("mobile"):
		mat.set_shader_parameter("grain", 0.0)  # keep phones cheap
	rect.material = mat
	add_child(rect)


## Dust motes under the hall lights; returns the node so the caller can add it to the scene.
static func make_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 60
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.position = Vector3(0, 1.6, -5)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(5.5, 1.4, 4.5)
	p.direction = Vector3(0, 0.2, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.01
	p.initial_velocity_max = 0.05
	p.gravity = Vector3.ZERO
	var m := QuadMesh.new()
	m.size = Vector2(0.005, 0.005)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.9, 0.92, 1.0, 0.2)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material = mat
	p.mesh = m
	return p
