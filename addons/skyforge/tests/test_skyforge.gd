extends Node
## The Skyforge node in a bare scene: it makes its own environment, sun and
## moon; day is bright and night dark; night_changed comes at dusk and dawn;
## a thunderstorm brings rain, hides the sun and thickens the fog; indoors the
## rain stops and the sound is muffled; lightning reports its strike; the
## weather sounds are synthesized and loop.

const _Skyforge := preload("res://addons/skyforge/skyforge.gd")
const _Audio := preload("res://addons/skyforge/audio/weather_audio.gd")

var _failures: Array = []


func run_test() -> Array:
	var sky := _Skyforge.new()
	sky.seed_value = 5
	sky.automatic_weather = false
	sky.hours = 12.0
	add_child(sky)
	_expect(sky.world_environment != null and sky.sun != null and sky.moon != null, "Skyforge did not make its environment and lights")
	_expect(sky.environment.sky.sky_material is ShaderMaterial, "the sky is not the Skyforge shader")
	_expect(sky.sun.visible and sky.sun.light_energy > 1.5, "the noon sun has energy %.2f" % sky.sun.light_energy)
	_expect(sky.sun.global_basis.z.dot(sky.sun_direction()) > 0.99, "the sun light does not shine from the sun")
	var nights: Array = []
	sky.night_changed.connect(func(on: bool) -> void: nights.append(on))
	sky.hours = 22.0
	sky.apply()
	_expect(sky.is_night() and not sky.sun.visible, "22:00 is not night")
	_expect(sky.environment.tonemap_exposure > 1.4, "the night exposure is %.2f" % sky.environment.tonemap_exposure)
	sky.hours = 30.5
	sky.apply()
	_expect(nights == [true, false], "night_changed gave %s, expected [true, false]" % [nights])

	sky.hours = 36.0
	var clear_fog := 0.0
	sky.apply()
	clear_fog = sky.environment.fog_density
	sky.set_weather_now(&"thunderstorm")
	await get_tree().process_frame
	_expect(sky.precipitation.rain.emitting and sky.precipitation.rain.amount_ratio > 0.9, "a thunderstorm brings no rain")
	_expect(sky.sun_visibility < 0.3, "the sun shows %.2f through a thunderstorm" % sky.sun_visibility)
	_expect(sky.environment.fog_density > clear_fog * 3.0, "the storm fog %.4f is not thicker than clear %.4f" % [sky.environment.fog_density, clear_fog])
	_expect(sky.lightning.rate > 0.9, "a thunderstorm has no lightning")
	var strikes: Array = []
	sky.lightning_struck.connect(func(at: Vector3, distance: float, ground: bool) -> void: strikes.append([distance, ground]))
	sky.lightning.strike(Vector3(1000, 0, 0), true)
	_expect(strikes.size() == 1 and absf(strikes[0][0] - 1000.0) < 1.0 and strikes[0][1], "the strike reported %s" % [strikes])
	_expect(sky.lightning.bolt.mesh != null, "a ground strike made no bolt")

	sky.set_indoors(true)
	_expect(sky.precipitation.rain.amount_ratio == 0.0, "it rains indoors")
	_expect(not sky.environment.volumetric_fog_enabled, "volumetric fog indoors")
	var bus := AudioServer.get_bus_index(_Audio.BUS)
	_expect(bus >= 0 and AudioServer.is_bus_effect_enabled(bus, 0), "the weather sound is not muffled indoors")
	sky.set_indoors(false)
	_expect(not AudioServer.is_bus_effect_enabled(bus, 0), "the weather sound stays muffled outdoors")

	sky.set_weather_now(&"dust_storm")
	await get_tree().process_frame
	_expect(sky.dust_particles.haze.emitting and sky.environment.fog_density > 0.02, "a dust storm has no dust")
	# Fog in the noon sun has burnt off to a mist; with no burn-off it stays.
	sky.set_weather_now(&"fog")
	await get_tree().process_frame
	var burnt := sky.environment.fog_density
	sky.fog_burn_off = 0.0
	sky.apply()
	_expect(burnt < sky.environment.fog_density * 0.3, "fog in the noon sun is %.4f, %.4f without burn-off" % [burnt, sky.environment.fog_density])
	sky.fog_burn_off = 1.0
	sky.set_weather_now(&"snow")
	await get_tree().process_frame
	_expect(sky.precipitation.snow.emitting, "the snow preset has no snow")

	# A camera jump: the fog draws without its old history for some frames,
	# then takes it up again; a teleport of the camera is caught by itself.
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	sky.camera = cam
	for i in 15:
		await get_tree().process_frame
	_expect(sky.environment.volumetric_fog_temporal_reprojection_enabled, "the fog history is off with no cut")
	cam.global_position += Vector3(500, 0, 0)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not sky.environment.volumetric_fog_temporal_reprojection_enabled, "a camera jump kept the old fog history")
	for i in 15:
		await get_tree().process_frame
	_expect(sky.environment.volumetric_fog_temporal_reprojection_enabled, "the fog history did not come back after a cut")
	sky.camera_cut()
	_expect(not sky.environment.volumetric_fog_temporal_reprojection_enabled, "camera_cut() kept the old fog history")
	sky.camera = null
	cam.queue_free()

	for i in 600:
		if sky.audio.ready_to_play:
			break
		await get_tree().process_frame
	_expect(sky.audio.ready_to_play, "the weather sounds were not synthesized in 600 frames")
	if sky.audio.ready_to_play:
		for id in [&"wind", &"howl", &"rain", &"drops", &"hail"]:
			var wav: AudioStreamWAV = sky.audio.stream(id)
			_expect(wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.get_length() > 3.0, "%s is not a loop of a few seconds" % id)
		_expect(sky.audio.stream(&"thunder_near").get_length() > 5.0, "the thunder is too short")
	sky.queue_free()
	await get_tree().process_frame
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
