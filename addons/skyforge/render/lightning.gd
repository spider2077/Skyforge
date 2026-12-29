class_name SkyforgeLightning
extends Node3D
## Lightning: flashes inside the clouds and bolts to the ground, each bolt a new
## branching shape built in code. It lights the sky and the scene for a moment,
## and Skyforge's lightning_struck signal tells the audio (and the game) where,
## so the thunder comes after the light.

## Strikes per minute at rate 1, about (a thunderstorm overhead).
const STRIKES_PER_MINUTE := 4.5
## Share of strikes that reach the ground.
const GROUND_SHARE := 0.4

## 0 no lightning, 1 a full thunderstorm. Skyforge sets it from the weather.
var rate := 0.0
var skyforge: Node
var seed_value := 0
var bolt: MeshInstance3D
var _rng := RandomNumberGenerator.new()
var _wait := 4.0
var _flicker: Array[float] = []
var _flicker_at := 0.0
var _strength := 0.0
var _direction := Vector3.UP
var _material: StandardMaterial3D


func _ready() -> void:
	if seed_value != 0:
		_rng.seed = seed_value + 99
	else:
		_rng.randomize()
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# A storm's rain and mist hide a lamp within a few hundred metres, but a
	# bolt is so bright that it shows through kilometres of them. Drawn in the
	# fog it would take the fog's colour, so the fog leaves it alone, and it
	# dims with its distance instead (strike()).
	_material.disable_fog = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	bolt = MeshInstance3D.new()
	bolt.name = "Bolt"
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.visible = false
	bolt.top_level = true
	add_child(bolt)


func _process(delta: float) -> void:
	if not _flicker.is_empty():
		_flicker_at += delta
		var on := int(_flicker_at / 0.045) % 2 == 0 and _flicker_at < _flicker[0]
		if _flicker_at >= _flicker[0]:
			_flicker.pop_front()
			_flicker_at = 0.0
		var level := _strength if on else _strength * 0.15
		bolt.visible = on and bolt.mesh != null
		if skyforge != null:
			skyforge.flash_sky(_direction, level)
		if _flicker.is_empty():
			bolt.visible = false
	if rate <= 0.01:
		_wait = maxf(_wait, 3.0)
		return
	_wait -= delta
	if _wait <= 0.0:
		strike()
		var mean := 60.0 / (STRIKES_PER_MINUTE * rate)
		_wait = -log(maxf(_rng.randf(), 0.001)) * mean + 1.5


## Makes one strike now, at a random place around the camera (or at a given
## position). Returns the strike's position.
func strike(at: Variant = null, ground: Variant = null) -> Vector3:
	var origin := _origin()
	var reaches_ground: bool = ground if ground != null else _rng.randf() < GROUND_SHARE
	var position_value: Vector3
	if at != null:
		position_value = at
	else:
		var angle := _rng.randf() * TAU
		var distance := _rng.randf_range(350.0, 6000.0) if reaches_ground else _rng.randf_range(800.0, 9000.0)
		position_value = origin + Vector3(cos(angle), 0.0, sin(angle)) * distance
		position_value.y = origin.y
	var distance := Vector2(position_value.x - origin.x, position_value.z - origin.z).length()
	var cloud_base := 1400.0
	_direction = (position_value + Vector3(0, cloud_base * 0.6, 0) - origin).normalized()
	_strength = clampf(1.4 - distance / 9000.0, 0.25, 1.2) * (1.0 if reaches_ground else 0.55)
	# A bolt is far brighter than anything round it. An unshaded material draws
	# only its albedo (Godot skips its emission), so the light goes in the
	# albedo: the sky's flash colour in linear light, well above white so that
	# it glows, encoded for Godot, which reads the albedo as sRGB.
	_material.albedo_color = Color((Color(0.75, 0.8, 1.0) * 8.0 * _strength).linear_to_srgb(), 1.0)
	if reaches_ground:
		bolt.mesh = _build_bolt(position_value + Vector3(0, cloud_base, 0), position_value, distance)
	else:
		bolt.mesh = null
	_flicker.clear()
	for i in _rng.randi_range(1, 4):
		_flicker.append(_rng.randf_range(0.05, 0.16))
	_flicker_at = 0.0
	if skyforge != null:
		skyforge.lightning_struck.emit(position_value, distance, reaches_ground)
	return position_value


func _origin() -> Vector3:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera.global_position if camera != null else Vector3.ZERO


## A jagged, branching bolt from top to bottom as a camera-facing ribbon.
func _build_bolt(top: Vector3, bottom: Vector3, distance: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var width := clampf(distance * 0.004, 3.0, 30.0)
	var view := (_origin() - bottom)
	view.y = 0.0
	view = view.normalized() if view.length() > 0.01 else Vector3.FORWARD
	var side := Vector3.UP.cross(view).normalized()
	var main := _path(top, bottom, 7, (top - bottom).length() * 0.06)
	_ribbon(mesh, main, side, width)
	for i in _rng.randi_range(2, 5):
		var from_index := _rng.randi_range(2, main.size() / 2)
		var start: Vector3 = main[from_index]
		var length := (top - bottom).length() * _rng.randf_range(0.15, 0.35)
		var end := start + (Vector3(_rng.randf_range(-0.7, 0.7), -1.0, _rng.randf_range(-0.7, 0.7))).normalized() * length
		_ribbon(mesh, _path(start, end, 5, length * 0.08), side, width * 0.5)
	return mesh


## Midpoint displacement between two points: 2^levels + 1 points.
func _path(a: Vector3, b: Vector3, levels: int, roughness: float) -> PackedVector3Array:
	var points := PackedVector3Array([a, b])
	var amount := roughness
	for level in levels:
		var next := PackedVector3Array()
		for i in points.size() - 1:
			next.append(points[i])
			var mid := (points[i] + points[i + 1]) * 0.5
			mid += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.3, 0.3), _rng.randf_range(-1, 1)) * amount
			next.append(mid)
		next.append(points[-1])
		points = next
		amount *= 0.55
	return points


func _ribbon(mesh: ArrayMesh, points: PackedVector3Array, side: Vector3, width: float) -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for i in points.size():
		var w := width * lerpf(1.0, 0.5, float(i) / points.size())
		vertices.append(points[i] - side * w * 0.5)
		vertices.append(points[i] + side * w * 0.5)
		colors.append(Color.WHITE)
		colors.append(Color.WHITE)
	var indices := PackedInt32Array()
	for i in points.size() - 1:
		var k := i * 2
		indices.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _material)
