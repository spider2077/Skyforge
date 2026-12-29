class_name SkyforgeDust
extends Node3D
## Blowing dust around the camera: soft drifting haze and fast grit close to the
## ground. Both are drawn by small shaders, with no textures, and follow the
## wind. The thick wall of a dust storm is the environment's fog, rolled into
## billows by render/dust_fog.gdshader; this is what moves in it.

const HAZE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.64, 0.46, 0.29, 0.12);
varying vec2 seed;
void vertex() {
	seed = INSTANCE_CUSTOM.xy;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0, 0, 0), vec4(0, length(MODEL_MATRIX[1].xyz), 0, 0), vec4(0, 0, length(MODEL_MATRIX[2].xyz), 0), vec4(0, 0, 0, 1));
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float soft = smoothstep(1.0, 0.0, length(p));
	float wisps = noise(UV * 4.0 + seed.x * 10.0) * 0.6 + noise(UV * 9.0 - seed.y * 7.0) * 0.4;
	// Fade near the camera so no quad edge shows.
	float near = smoothstep(1.0, 5.0, length(VERTEX));
	ALBEDO = tint.rgb;
	ALPHA = soft * soft * wisps * tint.a * COLOR.a * near;
}
"""

const GRIT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.55, 0.4, 0.26, 0.8);
void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = tint.rgb;
	ALPHA = across * smoothstep(0.0, 0.5, UV.y) * smoothstep(1.0, 0.5, UV.y) * tint.a * COLOR.a;
}
"""

var quality := 2
var haze: GPUParticles3D
var grit: GPUParticles3D
var _haze_material: ShaderMaterial
var _grit_material: ShaderMaterial


func _ready() -> void:
	var scale: float = [0.35, 0.7, 1.0][clampi(quality, 0, 2)]
	_haze_material = _material(HAZE_SHADER)
	var haze_mesh := QuadMesh.new()
	haze_mesh.size = Vector2(9.0, 6.0)
	haze_mesh.material = _haze_material
	haze = _particles("Haze", int(240 * scale), 7.0, haze_mesh, Vector3(26.0, 3.0, 26.0))
	_grit_material = _material(GRIT_SHADER)
	var grit_mesh := QuadMesh.new()
	grit_mesh.size = Vector2(0.006, 0.12)
	grit_mesh.material = _grit_material
	grit = _particles("Grit", int(1400 * scale), 1.4, grit_mesh, Vector3(14.0, 1.2, 14.0))
	grit.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY


## dust and wind 0 to 1; light 0 night to 1 noon.
func update(dust: float, wind: float, wind_direction: Vector3, light: float, color: Color, indoors: bool) -> void:
	var haze_amount := 0.0 if indoors else clampf(dust * 1.1, 0.0, 1.0)
	var grit_amount := 0.0 if indoors else clampf(dust * 1.2 + maxf(wind - 0.6, 0.0) * 0.6, 0.0, 1.0)
	_set_amount(haze, haze_amount, wind_direction * (2.0 + 9.0 * wind))
	_set_amount(grit, grit_amount, wind_direction * (6.0 + 18.0 * wind) + Vector3(0, 0.4, 0))
	# The dust's light falls off with the daylight (as its square), to the
	# faint floor the land keeps in a dust storm at night. Worked out in linear
	# light; the tint goes over as a Color, which Godot decodes from sRGB.
	var lit := color.srgb_to_linear() * lerpf(0.009, 1.0, light * light)
	_haze_material.set_shader_parameter(&"tint", Color(lit.linear_to_srgb(), 0.12))
	_grit_material.set_shader_parameter(&"tint", Color((lit * 0.7).linear_to_srgb(), 0.75))


func _set_amount(particles: GPUParticles3D, amount: float, velocity: Vector3) -> void:
	particles.amount_ratio = amount
	var on := amount > 0.01
	if particles.emitting != on:
		particles.emitting = on
	var process := particles.process_material as ParticleProcessMaterial
	process.direction = velocity.normalized()
	process.initial_velocity_min = velocity.length() * 0.7
	process.initial_velocity_max = velocity.length() * 1.2
	# Start upwind of the camera so the dust blows past it.
	process.emission_shape_offset = -velocity.normalized() * process.emission_box_extents.x * 0.5 + Vector3(0, process.emission_box_extents.y, 0)


func _material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


func _particles(particles_name: String, amount: int, lifetime: float, mesh: Mesh, box: Vector3) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = box
	process.gravity = Vector3.ZERO
	process.spread = 12.0
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 2.0
	process.turbulence_noise_scale = 9.0
	process.turbulence_influence_min = 0.05
	process.turbulence_influence_max = 0.2
	process.angle_min = -180.0
	process.angle_max = 180.0
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	var particles := GPUParticles3D.new()
	particles.name = particles_name
	particles.amount = maxi(amount, 16)
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.emitting = false
	particles.amount_ratio = 0.0
	particles.local_coords = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(-box * 3.0, box * 6.0)
	add_child(particles)
	return particles
