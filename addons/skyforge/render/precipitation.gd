class_name SkyforgePrecipitation
extends Node3D
## Rain, snow and hail around the camera, the splashes of the rain and the
## hops of the hail. The drops and flakes are drawn by small shaders, with no
## textures. A height map
## of the scene above the camera (GPUParticlesCollisionHeightField3D) stops them
## at roofs, awnings and trees, so it stays dry under cover.

const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")

const RAIN_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.75, 0.8, 0.88, 1.0);
uniform float light = 1.0;
void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.6, UV.y);
	ALBEDO = tint.rgb * light;
	ALPHA = pow(across, 2.0) * along * tint.a * COLOR.a;
}
"""

const FLAKE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
uniform vec4 tint : source_color = vec4(0.95, 0.96, 1.0, 1.0);
uniform float light = 1.0;
// How fast the flakes fly, m/s: their fall and the push of the wind.
uniform float speed = 1.0;
// Seconds of flight a flake is seen smeared over, as by a video camera
// (1/50 s): slow flakes stay round, flakes driven by the wind draw streaks.
uniform float shutter = 0.02;
// The light of a long streak against that of the flake it smears: 1 keeps
// it, as a camera records it; above 1 is a look, streaks that still show in
// a whiteout.
uniform float streak_light = 1.5;
// Closer than this (m) a flake grows no larger on screen. Flakes are drawn
// several times larger than life so that far ones show; near the eye a real
// one is small, and one drawn that large would be a soft blob.
uniform float near_size = 6.0;
// How far a flake flutters round its path: 1 for snow, 0 for a hailstone.
uniform float flutter = 1.0;
varying float stretch;
varying float strength;
varying float crisp;
void vertex() {
	// Each flake flutters round its path as it falls, at its own pace. (Done
	// here: the particles' turbulence would turn the fall itself aside.)
	float seed = fract(float(INSTANCE_ID) * 0.6180339);
	vec3 rate = vec3(0.9 + seed * 0.8, 1.3 + seed, 0.7 + seed * 0.9);
	vec3 phase = TIME * rate + seed * vec3(40.0, 11.0, 23.0);
	vec3 swing = vec3(0.16, 0.05, 0.16) * flutter;
	vec3 at = MODEL_MATRIX[3].xyz + vec3(sin(phase.x), sin(phase.y), cos(phase.z)) * swing;
	// Its velocity: along its flight (the particle's y axis is turned to it),
	// plus the flutter's.
	vec3 heading = MODEL_MATRIX[1].xyz / max(length(MODEL_MATRIX[1].xyz), 1e-6);
	vec3 velocity = heading * speed + vec3(cos(phase.x), cos(phase.y), -sin(phase.z)) * swing * rate;
	// Sizes as in nature: many small flakes, a few big ones.
	float big = fract(float(INSTANCE_ID) * 0.7548777);
	float size = abs(VERTEX.x) * 2.0 * length(MODEL_MATRIX[0].xyz) * mix(0.6, 1.5, big * big * big);
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	float depth = max(-centre.z, 0.05);
	// 1 through an orthographic camera, 0 through a perspective one: only
	// perspective makes near flakes look bigger and slides receding ones
	// towards the middle of the view.
	float ortho = PROJECTION_MATRIX[3][3];
	size *= mix(min(depth / near_size, 1.0), 1.0, ortho);
	// The streak: how far the flake moves across the view while the shutter
	// is open. Flying away from the eye it also slides towards the middle of
	// the view, coming closer out from it.
	vec3 path = (VIEW_MATRIX * vec4(velocity * shutter, 0.0)).xyz;
	vec2 across = path.xy + centre.xy * (path.z / depth) * (1.0 - ortho);
	float travel = length(across);
	vec2 along = travel > 1e-6 ? across / travel : vec2(0.0, 1.0);
	float streak = smoothstep(1.0, 4.0, 1.0 + travel / max(size, 1e-6));
	// A long streak looks thinner than its flake: its light gathers in the
	// middle.
	float thin = mix(1.0, 0.5, streak);
	float width = size * thin;
	float span = size + travel;
	// The flake's light, spread over its streak.
	float shown = min(mix(1.0, streak_light, streak) * size / (thin * max(span, 1e-6)), 1.0);
	// Never narrower than two pixels, or a flake would twinkle as it moves: a
	// smaller one is drawn that wide, softer and fainter.
	float pixel = 2.0 * mix(depth, 1.0, ortho) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	shown *= min(width / (2.0 * pixel), 1.0) * min(span / (2.0 * pixel), 1.0);
	crisp = 0.45 * smoothstep(2.0, 6.0, width / pixel);
	width = max(width, 2.0 * pixel);
	span = max(span, 2.0 * pixel);
	stretch = span / width;
	// Right at the eye a flake is a blur too near to focus on: it fades out.
	shown *= smoothstep(0.3, 1.2, depth);
	strength = shown;
	// One too faint to see, or a dead particle (scale 0), draws nothing.
	vec2 corner = sign(VERTEX.xy) * step(0.003, shown);
	VERTEX = centre + vec3(vec2(-along.y, along.x) * corner.x * width * 0.5 + along * corner.y * span * 0.5, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	// A round flake, or a streak with round ends: the distance from its
	// path, 1 at the edge.
	vec2 p = UV * 2.0 - 1.0;
	float d = length(vec2(p.x, max(1.0 - (1.0 - abs(p.y)) * stretch, 0.0)));
	// A flake is a tiny bright scatterer: it catches light from the whole sky,
	// so it shows white against cloud and dark ground alike.
	ALBEDO = tint.rgb * light * 1.8;
	ALPHA = (1.0 - smoothstep(crisp, 1.0, d)) * strength * tint.a * COLOR.a;
}
"""

const SPLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.8, 0.84, 0.9, 0.5);
uniform float light = 1.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0, 0, 0), vec4(0, length(MODEL_MATRIX[1].xyz), 0, 0), vec4(0, 0, length(MODEL_MATRIX[2].xyz), 0), vec4(0, 0, 0, 1));
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float ring = smoothstep(0.25, 0.0, abs(length(p) - 0.6)) * step(0.0, -p.y + 0.4);
	ALBEDO = tint.rgb * light;
	ALPHA = ring * tint.a * COLOR.a;
}
"""

## Area around the camera where it rains (metres, a box this wide and deep).
const AREA := Vector3(36.0, 22.0, 36.0)

var quality := 2
var rain: GPUParticles3D
var snow: GPUParticles3D
var hail: GPUParticles3D
var splash: GPUParticles3D
## Hailstones hopping where they hit the ground (null on the lowest quality).
var bounce: GPUParticles3D
var cover: GPUParticlesCollisionHeightField3D
var _materials: Array[ShaderMaterial] = []


func _ready() -> void:
	var scale: float = [0.3, 0.6, 1.0][clampi(quality, 0, 2)]
	rain = _make_rain(int(9000 * scale))
	snow = _make_snow(int(40000 * scale))
	hail = _make_hail(int(1200 * scale))
	if quality > 0:
		splash = _make_splash(int(2500 * scale))
		rain.sub_emitter = rain.get_path_to(splash)
		(rain.process_material as ParticleProcessMaterial).sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
		(rain.process_material as ParticleProcessMaterial).sub_emitter_amount_at_collision = 1
		bounce = _make_bounce(int(1200 * scale))
		hail.sub_emitter = hail.get_path_to(bounce)
		(hail.process_material as ParticleProcessMaterial).sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_COLLISION
		(hail.process_material as ParticleProcessMaterial).sub_emitter_amount_at_collision = 1
	cover = GPUParticlesCollisionHeightField3D.new()
	cover.name = "Cover"
	cover.size = Vector3(AREA.x + 8.0, 60.0, AREA.z + 8.0)
	cover.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
	cover.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	cover.follow_camera_enabled = true
	add_child(cover)


## Sets the amount of each kind for the weather now. light is how bright the
## scene is (0 night to 1 noon).
func update(state: _Preset, wind_direction: Vector3, wind_strength: float, indoors: bool, light: float) -> void:
	var push := wind_direction * wind_strength
	_set_amount(rain, 0.0 if indoors else state.rain, push * 9.0, Vector3(0, -24.0, 0))
	# Snow: the flake count follows the strength, as the light falls off
	# (light snow 0.3 a ninth of the flakes, heavy all of them). Light snow
	# falls in big, slow aggregate flakes; heavy snow in small ones, faster,
	# driven by the wind.
	var snowfall := 0.0 if indoors else state.snow
	var flake_push := push * lerpf(4.0, 7.0, snowfall)
	var flake_fall := Vector3(0, -lerpf(0.9, 1.5, snowfall), 0)
	_set_amount(snow, pow(snowfall, 1.8), flake_push, flake_fall)
	# The flakes' shader smears each one along its flight at this speed: the
	# wind drives heavy snow past in streaks.
	((snow.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter(&"speed", (flake_push + flake_fall).length())
	var flakes := snow.process_material as ParticleProcessMaterial
	flakes.scale_min = lerpf(1.1, 0.6, snowfall)
	flakes.scale_max = lerpf(2.4, 1.4, snowfall)
	_set_amount(hail, 0.0 if indoors else state.hail, push * 6.0, Vector3(0, -22.0, 0))
	for material in _materials:
		material.set_shader_parameter(&"light", lerpf(0.05, 1.0, light))


## Takes every falling drop, flake and hailstone out of the air at once (an
## instant change of weather); the next update starts them again as needed.
func clear() -> void:
	for particles: GPUParticles3D in [rain, snow, hail]:
		var on := particles.amount_ratio > 0.01
		# restart() also refills the air (preprocess): only with the new weather.
		particles.restart()
		particles.emitting = on


## Moves the rain with the camera.
func follow(at: Vector3) -> void:
	global_position = at


func _set_amount(particles: GPUParticles3D, amount: float, push: Vector3, fall: Vector3) -> void:
	particles.amount_ratio = clampf(amount, 0.0, 1.0)
	var on := amount > 0.01
	if particles.emitting != on:
		particles.emitting = on
	var process := particles.process_material as ParticleProcessMaterial
	var velocity := fall + push
	process.gravity = Vector3.ZERO
	process.direction = velocity.normalized()
	var speed := velocity.length()
	process.initial_velocity_min = speed * 0.9
	process.initial_velocity_max = speed * 1.1
	# Drops start upwind, so the slanted rain still covers the camera.
	process.emission_shape_offset = Vector3(-push.x, 0.0, -push.z) * (AREA.y / maxf(-fall.y, 1.0)) * 0.5 + Vector3(0, AREA.y * 0.5, 0)


func _process_material(spread: float) -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(AREA.x * 0.5, 1.0, AREA.z * 0.5)
	process.spread = spread
	process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	process.collision_use_scale = true
	return process


func _particles(particles_name: String, amount: int, lifetime: float, mesh: Mesh, process: ParticleProcessMaterial) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = particles_name
	particles.amount = maxi(amount, 16)
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.emitting = false
	particles.amount_ratio = 0.0
	particles.visibility_aabb = AABB(-AREA * Vector3(1.0, 0.2, 1.0), AREA * Vector3(2.0, 1.6, 2.0))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.local_coords = false
	particles.collision_base_size = 0.02
	add_child(particles)
	return particles


func _material(code: String, tint: Color) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"tint", tint)
	_materials.append(material)
	return material


func _make_rain(amount: int) -> GPUParticles3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.012, 0.55)
	mesh.material = _material(RAIN_SHADER, Color(0.72, 0.77, 0.85, 0.42))
	var process := _process_material(2.0)
	process.scale_min = 0.7
	process.scale_max = 1.3
	var particles := _particles("Rain", amount, 1.0, mesh, process)
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	return particles


func _make_snow(amount: int) -> GPUParticles3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.07, 0.07)
	mesh.material = _material(FLAKE_SHADER, Color(0.95, 0.96, 1.0, 0.85))
	var process := _process_material(12.0)
	process.scale_min = 0.6
	process.scale_max = 1.6
	var particles := _particles("Snow", amount, 16.0, mesh, process)
	# Each flake's y axis follows its flight: the shader smears it that way.
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	return particles


func _make_hail(amount: int) -> GPUParticles3D:
	# Hailstones fall at some 20 m/s: the eye and a camera see short white
	# streaks, brighter and thicker than rain.
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.03, 0.3)
	mesh.material = _material(RAIN_SHADER, Color(0.95, 0.96, 1.0, 0.9))
	# A stone that hits the ground is taken out there, like a raindrop, and a
	# hop (_make_bounce()) takes its place. The falling stones fly with no
	# gravity, at a steady speed: bounced, they flew back up for good.
	var process := _process_material(3.0)
	process.scale_min = 0.6
	process.scale_max = 1.6
	var particles := _particles("Hail", amount, 1.6, mesh, process)
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	return particles


func _make_splash(amount: int) -> GPUParticles3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.09, 0.09)
	mesh.material = _material(SPLASH_SHADER, Color(0.8, 0.84, 0.9, 0.55))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 30.0
	process.initial_velocity_min = 0.2
	process.initial_velocity_max = 0.6
	process.gravity = Vector3(0, -3.0, 0)
	process.scale_min = 0.6
	process.scale_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(1, 1.4))
	var scale_curve := CurveTexture.new()
	scale_curve.curve = curve
	process.scale_curve = scale_curve
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	var particles := _particles("Splash", amount, 0.18, mesh, process)
	particles.preprocess = 0.0
	particles.emitting = false
	particles.amount_ratio = 1.0
	return particles


## The hops of hailstones that hit the ground: small round stones thrown up at
## 1 to 3 m/s, a hand's width or two, that fall back under gravity, hop once
## more, lower, and are gone within 0.8 s.
func _make_bounce(amount: int) -> GPUParticles3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.03, 0.03)
	var material := _material(FLAKE_SHADER, Color(0.95, 0.96, 1.0, 0.9))
	# Round: no flutter, too slow for the shutter to smear, and life-size
	# near the eye.
	material.set_shader_parameter(&"flutter", 0.0)
	material.set_shader_parameter(&"speed", 0.0)
	material.set_shader_parameter(&"near_size", 0.5)
	mesh.material = material
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 35.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 3.0
	process.gravity = Vector3(0, -9.8, 0)
	process.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	process.collision_bounce = 0.3
	process.collision_friction = 0.6
	process.collision_use_scale = true
	process.scale_min = 0.6
	process.scale_max = 1.3
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.75, Color(1, 1, 1, 1))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	var particles := _particles("HailBounce", amount, 0.8, mesh, process)
	particles.preprocess = 0.0
	particles.emitting = false
	particles.amount_ratio = 1.0
	return particles
