extends Node
## The Skyforge node in a bare scene: it makes its own environment, sun and
## moon; day is bright and night dark; night_changed comes at dusk and dawn;
## the clouds drift downwind; with the clock held the cached sky follows its
## settings, and a skipped night follows the moon; the clear noon the sun is
## measured by does not depend on the weather at start; the sun's light under
## cloud has no step as the sun sets or as the eye climbs past the cloud base,
## and at night none is lost up in the cloud layer; a thunderstorm brings
## rain, hides the sun and thickens the fog, and its hail falls and stays
## down; a fog drifts and breathes about its own mean, and at fog_patches 0
## stays even and still; indoors the rain stops and the sound is muffled; the
## rain global ends with the rain while the ground stays wet, and the plugin
## declares and Skyforge sets every global the ground include reads;
## lightning reports its strike; the weather sounds are synthesized and
## loop; the moon light
## turns back smoothly after a flash; nothing steps as the moon sets; the
## clouds' lives wrap without a step and loop exactly, cloud_evolution 0
## freezes them while they drift, and the sun's light follows them smoothly.

const _Skyforge := preload("res://addons/skyforge/skyforge.gd")
const _Audio := preload("res://addons/skyforge/audio/weather_audio.gd")
const _Presets := preload("res://addons/skyforge/weather/presets.gd")

var _failures: Array = []
## Set at the end of run_test(). One that a script error stopped returns an
## empty list, as a run with no failures does: the runner reads this instead.
var ended := false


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

	# The clouds drift downwind with the wind aloft, the wind the sky leans
	# them along, as the rain, the dust and the plants move with the wind near
	# the ground. The sky reads the cloud noise at p + cloud_offset, so a cloud
	# whose noise lies at q is drawn at q - cloud_offset: it moves by minus the
	# offset's change.
	var offset_before: Vector3 = sky.sky_material.get_shader_parameter(&"cloud_offset")
	sky._process(1.0)
	var drift: Vector3 = offset_before - sky.sky_material.get_shader_parameter(&"cloud_offset")
	var aloft: Vector2 = sky.sky_material.get_shader_parameter(&"wind_direction")
	var downwind := Vector3(aloft.x, 0.0, aloft.y)
	_expect(Vector3(drift.x, 0.0, drift.z).normalized().dot(downwind) > 0.99999, "the clouds drift along %s, the wind aloft blows along %s" % [drift, downwind])
	# The wind aloft veers with the hour but has no gusts: with the clock held
	# it stays put while the wind on the ground gusts (the gusts swung the
	# storm anvils by kilometres and wagged the cloud tops).
	var ground_wind := sky.wind_direction
	for i in 10:
		sky._process(0.5)
	var aloft_now: Vector2 = sky.sky_material.get_shader_parameter(&"wind_direction")
	_expect(not sky.wind_direction.is_equal_approx(ground_wind), "the wind on the ground did not gust in 5 s: %s" % ground_wind)
	_expect(aloft_now.is_equal_approx(aloft), "with the clock held the sky's wind went from %s to %s as the wind on the ground went from %s to %s" % [aloft, aloft_now, ground_wind, sky.wind_direction])
	# ... and it veers with the hour, as the wind on the ground does.
	sky.hours = 15.0
	sky._process(0.0)
	var veered: Vector2 = sky.sky_material.get_shader_parameter(&"wind_direction")
	_expect(absf(veered.angle_to(aloft_now)) > 0.3, "the wind aloft did not veer from 12:00 to 15:00: %s" % veered)
	sky.hours = 12.0
	sky._process(0.0)

	# With the clock held, a change of altitude reaches the cached sky model on
	# the next apply(): thinner air, a whiter sun.
	var low_sun := sky.sun_transmittance
	sky.altitude = 3000.0
	sky.apply()
	_expect(sky.sun_transmittance.z > low_sun.z + 0.02, "at 3000 m the sun is %s, at 800 m %s" % [sky.sun_transmittance, low_sun])
	sky.altitude = 800.0
	sky.apply()
	# Writing a setting's own value again runs nothing.
	var sky_key := sky._sky_key
	sky.sun_illuminance = sky.sun_illuminance
	sky.altitude = sky.altitude
	sky.base_haze = sky.base_haze
	sky.sun_energy = sky.sun_energy
	sky.moon_brightness = sky.moon_brightness
	_expect(sky._sky_key == sky_key and sky._noon_luminance != 1.0 and sky._noon_light >= 0.0, "writing the same values reset the sky model")

	# The sun is measured against a clear noon in the location's own clear air,
	# whatever the weather when that reference is first worked out, at start
	# (here forced by clearing it): a game that starts in a dust storm gets as
	# bright a clear noon as one that starts clear.
	var noon_energy: Array[float] = []
	for start: StringName in [&"clear", &"dust_storm"]:
		sky.set_weather_now(start)
		sky._noon_luminance = 1.0
		sky.apply()
		sky.set_weather_now(&"clear")
		noon_energy.append(sky.sun.light_energy)
	_expect(absf(noon_energy[0] - noon_energy[1]) < 0.001, "a clear noon's sun has energy %.3f after a clear start, %.3f after a dust storm" % [noon_energy[0], noon_energy[1]])

	# The sun's light under cloud changes smoothly as the sun sets: no step as
	# it gets low (the cloud map used to switch off at 1.15 degrees). With the
	# map 0.5 everywhere, only the change with the elevation is left.
	var real_map: Image = sky._map_image
	var flat := Image.create_empty(64, 64, false, Image.FORMAT_L8)
	flat.fill(Color(0.5, 0.5, 0.5))
	sky._map_image = flat
	# The clouds' lives held out too (_life_at() gives 0).
	var real_life: PackedByteArray = sky._life_data
	sky._life_data = PackedByteArray()
	for preset_name: StringName in [&"fair", &"cloudy"]:
		var state := _Presets.make(preset_name)
		var last := -1.0
		var worst := 0.0
		for i in 1101:
			var a := deg_to_rad(-1.0 + i * 0.01)
			var seen: float = sky._sun_through_clouds(Vector3(-cos(a), sin(a), 0.0), state)
			if last >= 0.0:
				worst = maxf(worst, absf(seen - last))
			last = seen
		_expect(worst < 0.05, "in %s weather the sun's light steps by %.2f between elevations 0.01 degrees apart" % [preset_name, worst])
	# At night an eye up in the cloud layer has no cloud before the sun, as
	# the sky draws none there (clouds_before_sun()): the light under cloud
	# is the same as on the ground, with no step as the eye climbs past the
	# cloud base.
	var eye := Camera3D.new()
	add_child(eye)
	sky.camera = eye
	var night_sun := Vector3(-1.0, -0.17, 0.0).normalized()
	var deck := _Presets.make(&"cloudy")
	var on_ground: float = sky._sun_through_clouds(night_sun, deck)
	eye.position = Vector3(0.0, 2000.0, 0.0)
	var up_high: float = sky._sun_through_clouds(night_sun, deck)
	_expect(absf(up_high - on_ground) < 0.001, "at night the sun's light under cloud is %.2f 2000 m up and %.2f on the ground" % [up_high, on_ground])
	# Nor does it step as the eye climbs past the cloud base with the sun just
	# below the horizon: from the base the ray to the sun drops out through it,
	# and the sky draws the sun clear (it used to step by 0.32 under fair cloud
	# and 0.66 under cloudy in the centimetre at the base).
	for dusk: Array in [[&"fair", -0.23], [&"cloudy", -0.92]]:
		var down := deg_to_rad(dusk[1])
		var dusk_sun := Vector3(-cos(down), sin(down), 0.0)
		var dusk_state := _Presets.make(dusk[0])
		var last_seen := -1.0
		var worst_climb := 0.0
		for i in 2001:
			eye.position = Vector3(0.0, 1490.0 + i * 0.01, 0.0)
			var seen: float = sky._sun_through_clouds(dusk_sun, dusk_state)
			if last_seen >= 0.0:
				worst_climb = maxf(worst_climb, absf(seen - last_seen))
			last_seen = seen
		_expect(worst_climb < 0.05, "with the sun at %.2f degrees in %s weather, the sun's light under cloud steps by %.2f as the eye climbs past the cloud base" % [dusk[1], dusk[0], worst_climb])
	sky.camera = null
	eye.free()
	sky._map_image = real_map
	sky._life_data = real_life

	var nights: Array = []
	sky.night_changed.connect(func(on: bool) -> void: nights.append(on))
	sky.hours = 22.0
	sky.apply()
	_expect(sky.is_night() and not sky.sun.visible, "22:00 is not night")
	_expect(sky.environment.tonemap_exposure > 1.4, "the night exposure is %.2f" % sky.environment.tonemap_exposure)
	# With the clock held, a brighter moon reaches the cached sky (the zenith,
	# the fog's horizon) on the next apply().
	var moonlit := sky.sky_zenith
	var moon_share := sky.moon_brightness
	sky.moon_brightness = moon_share * 4.0
	sky.apply()
	_expect(sky.sky_zenith.z > moonlit.z * 1.5, "a moon 4 times brighter left the night zenith at %s (was %s)" % [sky.sky_zenith, moonlit])
	sky.moon_brightness = moon_share
	# A day skipped at night near the June solstice, where the sun's place at
	# 22:00 hardly moves: the moon has moved on and waxed, and the sky follows.
	var start_day := sky.location.start_day_of_year
	sky.location.start_day_of_year = 172
	sky.apply()
	moonlit = sky.sky_zenith
	sky.hours = 46.0
	sky.apply()
	_expect(absf(sky.sky_zenith.z - moonlit.z) > moonlit.z * 0.01, "a day skipped at night left the moonlit zenith at %s" % sky.sky_zenith)
	sky.location.start_day_of_year = start_day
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
	# A hailstone is taken out where it hits the ground and a hop takes its
	# place: the stones fly with no gravity, so one bounced would rise for good.
	var stones := sky.precipitation.hail.process_material as ParticleProcessMaterial
	_expect(sky.precipitation.hail.emitting and stones.direction.y < -0.9, "the thunderstorm's hail falls along %s" % stones.direction)
	_expect(stones.collision_mode == ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT, "hailstones bounce off the ground and fly back up")
	var hops: GPUParticles3D = sky.precipitation.bounce
	_expect(hops != null and (hops.process_material as ParticleProcessMaterial).gravity.y < -5.0 and sky.precipitation.hail.get_node_or_null(sky.precipitation.hail.sub_emitter) == hops, "the hailstones have no hops under gravity")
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

	# The puddles' ripples follow the rain falling now, not the wetness: the
	# rain global ends with the rain, though the ground stays soaked.
	sky.weather.wetness = 1.0
	sky._process(0.0)
	var rain_now: Variant = _Skyforge._global_values.get(_Skyforge.GLOBAL_RAIN)
	_expect(rain_now is float and rain_now > 0.9, "in a thunderstorm the rain global is %s" % [rain_now])
	sky.set_weather_now(&"clear")
	sky._process(0.0)
	rain_now = _Skyforge._global_values.get(_Skyforge.GLOBAL_RAIN)
	_expect(rain_now is float and rain_now == 0.0 and sky.weather.wetness > 0.9,
			"after the rain the rain global is %s, the wetness %.2f" % [rain_now, sky.weather.wetness])
	# Every global the ground include reads is declared by the plugin (a
	# material reading one the editor lacks does not compile) and set by Skyforge.
	var include := FileAccess.get_file_as_string("res://addons/skyforge/shaders/skyforge_surface.gdshaderinc")
	var declared: Dictionary = (load("res://addons/skyforge/plugin.gd") as Script).get_script_constant_map()["GLOBALS"]
	var read := RegEx.create_from_string("global uniform \\w+ (\\w+);").search_all(include)
	_expect(read.size() >= 4, "the ground include reads %d globals" % read.size())
	for found in read:
		var global_name := found.get_string(1)
		_expect(declared.has(global_name) and _Skyforge._global_values.has(StringName(global_name)),
				"the ground include reads %s, which the plugin does not declare or Skyforge does not set" % global_name)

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
	# Each part returns true at its end. One that a script error stopped
	# returns false or nothing, and the error alone fails no check, so that
	# counts as a failure here.
	await get_tree().process_frame
	_finished(_test_flash_direction(), "_test_flash_direction()")
	await get_tree().process_frame
	_finished(_test_fog_motion(), "_test_fog_motion()")
	await get_tree().process_frame
	_finished(_test_moonset(), "_test_moonset()")
	await get_tree().process_frame
	_finished(_test_cloud_life(), "_test_cloud_life()")
	ended = true
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


func _finished(result: Variant, part: String) -> void:
	_expect(result is bool and result, "%s stopped before its end (a script error)" % part)


## The moonlit sky fades out as the moon goes down, before the sky stops
## drawing it with the moon 5.7 degrees down (y -0.1): the sky's and the
## fog's horizon have no step there. The sky shader fades it the same way.
## The moon light goes out without a step too.
func _test_moonset() -> bool:
	var sky := _Skyforge.new()
	sky.seed_value = 5
	sky.automatic_weather = false
	sky.audio_enabled = false
	sky.hours = 2.0
	add_child(sky)
	# The moon sets at about 03:00 on the first night and is 5.7 degrees down
	# (y -0.1) at about 03:30, with the sun far down: just above that and just
	# below.
	var above := 2.0
	var below := 5.0
	for i in 40:
		var mid := (above + below) * 0.5
		sky.hours = mid
		if sky.moon_direction().y > -0.1:
			above = mid
		else:
			below = mid
	sky.hours = above
	sky.apply()
	var fog_above := sky.fog_horizon
	var horizon_above := sky.sky_horizon
	sky.hours = below
	sky.apply()
	var fog_step := absf(sky.fog_horizon.x - fog_above.x) / fog_above.x
	var horizon_step := absf(sky.sky_horizon.x - horizon_above.x) / horizon_above.x
	_expect(fog_step < 0.005 and horizon_step < 0.005, "as the moon set 5.7 degrees down the fog's horizon stepped by %.1f%% and the sky's by %.1f%%" % [fog_step * 100.0, horizon_step * 100.0])
	# The moon light, too, goes out from nothing where it is switched off,
	# with the moon half a degree down: it and its shadows don't pop.
	above = 2.0
	below = 5.0
	for i in 40:
		var mid := (above + below) * 0.5
		sky.hours = mid
		sky.apply()
		if sky.moon.visible:
			above = mid
		else:
			below = mid
	sky.hours = above
	sky.apply()
	_expect(sky.moon.visible and sky.moon.light_energy < 0.0002, "the moon light went out from an energy of %.4f" % sky.moon.light_energy)
	sky.queue_free()
	return true


## A fog moves about its own mean. Its patches take the fog's share of the
## volumetric fog and leave the rest: together they keep its density. They
## ride the wind near the ground, and their drifts stay within their sizes
## however long the game runs. The fog breathes about its tuned density with
## no step from one frame to the next, and its veil over the sky with it. At
## fog_patches 0 the fog is even and still, as before; a dust storm's billows
## are as they were.
func _test_fog_motion() -> bool:
	var sky := _Skyforge.new()
	sky.seed_value = 5
	sky.automatic_weather = false
	sky.audio_enabled = false
	sky.hours = 2.0
	add_child(sky)
	# Skyforge makes its fog volume only where the renderer reports Forward+,
	# which a headless run may not: give it one if it has none.
	if sky.dust_fog == null:
		var volume := FogVolume.new()
		var volume_material := ShaderMaterial.new()
		volume_material.shader = _Skyforge.DUST_FOG_SHADER
		volume.material = volume_material
		sky.add_child(volume)
		sky.dust_fog = volume
	var m := sky.dust_fog.material as ShaderMaterial
	sky.set_weather_now(&"fog")
	sky.fog_patches = 0.0
	sky.apply()
	var even := sky.environment.volumetric_fog_density
	var still := sky.environment.fog_density
	var veil := sky.environment.fog_sky_affect
	_expect(not sky.dust_fog.visible, "at fog_patches 0 the fog volume is drawn")
	for i in 30:
		sky._process(1.0)
	_expect(absf(sky.environment.fog_density - still) < still * 0.000001 and absf(sky.environment.fog_sky_affect - veil) < 0.000001, "at fog_patches 0 the fog went from %.5f to %.5f and its veil from %.3f to %.3f" % [still, sky.environment.fog_density, veil, sky.environment.fog_sky_affect])
	sky.fog_patches = 1.0
	sky.apply()
	var moved: float = m.get_shader_parameter(&"fog_density")
	_expect(sky.dust_fog.visible and moved > 0.01, "the fog's patches took %.4f of its density" % moved)
	_expect(absf(sky.environment.volumetric_fog_density + moved - even) < 0.00001, "the patches took %.5f and left %.5f of the fog's %.5f" % [moved, sky.environment.volumetric_fog_density, even])
	# Ten minutes of frames: the patches ride the wind, the fog thickens and
	# thins by some 12% and keeps its density on the mean, and no frame steps.
	var lowest := INF
	var highest := 0.0
	var total := 0.0
	var largest_step := 0.0
	var last := -1.0
	var veil_low := 1.0
	var veil_high := 0.0
	var off_wind := 0.0
	for i in 600:
		var before := sky._fog_patch_drift
		sky._process(1.0)
		var step := sky._fog_patch_drift - before
		step -= _Skyforge._FOG_PATCH_SIZE * (step / _Skyforge._FOG_PATCH_SIZE).round()
		var expected := sky.wind_direction * (_Skyforge._FOG_DRIFT_STILL + _Skyforge._FOG_DRIFT_WIND * sky.wind_strength)
		off_wind = maxf(off_wind, step.distance_to(expected))
		var density := sky.environment.fog_density
		lowest = minf(lowest, density)
		highest = maxf(highest, density)
		total += density
		if last >= 0.0:
			largest_step = maxf(largest_step, absf(density - last))
		last = density
		veil_low = minf(veil_low, sky.environment.fog_sky_affect)
		veil_high = maxf(veil_high, sky.environment.fog_sky_affect)
	_expect(off_wind < 0.001, "the fog's patches strayed %.4f m in a second from the wind" % off_wind)
	_expect(lowest < still * 0.92 and highest > still * 1.08, "the fog breathed only from %.5f to %.5f about %.5f" % [lowest, highest, still])
	_expect(absf(total / 600.0 - still) < still * 0.01, "the breathing fog's mean is %.5f, its density %.5f" % [total / 600.0, still])
	_expect(largest_step < still * 0.03, "the breathing fog stepped by %.5f in a frame" % largest_step)
	_expect(veil_low < veil - 0.02 and veil_high > veil + 0.02 and veil_low >= 0.0 and veil_high <= 1.0, "the fog's veil over the sky went from %.3f to %.3f about %.3f" % [veil_low, veil_high, veil])
	# Ten hours in one go: every drift stays within its size (a drift of the
	# whole size reads the same noise as 0).
	sky._drift_fog(36000.0)
	var drifts := [[sky._fog_patch_drift, _Skyforge._FOG_PATCH_SIZE], [sky._fog_patch_drift_b, _Skyforge._FOG_PATCH_SIZE_B], [sky._fog_wisp_drift, _Skyforge._FOG_WISP_SIZE], [sky._fog_wisp_drift_b, _Skyforge._FOG_WISP_SIZE_B]]
	# The dust drift, carried past its wrap each way, comes back within it by
	# whole repeats of both of the billows' reads (at the shader's billow size
	# of 14 m the big lumps' read repeats every 84 m and the small ones' every
	# 35 m, the small ones riding 1.35 times as fast), so the wrap does not
	# show. Unset, the size is the shader's own, which Skyforge keeps as
	# _BILLOW_SIZE.
	var fog_code := _Skyforge.DUST_FOG_SHADER.code
	var size_at := fog_code.find("uniform float billow_size")
	var shader_size := fog_code.substr(size_at).get_slice(";", 0).get_slice("=", 1).to_float() if size_at >= 0 else -1.0
	_expect(shader_size == _Skyforge._BILLOW_SIZE and sky._billow_size() == _Skyforge._BILLOW_SIZE, "the dust fog shader's billow_size is %f, Skyforge's %f, and the drift wraps at %f" % [shader_size, _Skyforge._BILLOW_SIZE, sky._billow_size()])
	var dust_wrap := _Skyforge._DUST_DRIFT_BILLOWS * 14.0
	var carried := Vector3(dust_wrap * 2.0 + 100.0, dust_wrap + 1.0, -5.0)
	sky._dust_drift = carried
	sky._drift_fog(0.0)
	drifts.append([sky._dust_drift, Vector3.ONE * dust_wrap])
	var big := (carried - sky._dust_drift) / 84.0
	var small := (carried - sky._dust_drift) * 1.35 / 35.0
	_expect(big.is_equal_approx(big.round()) and small.is_equal_approx(small.round()), "the dust drift wrapped from %s to %s, not by whole repeats of the billows" % [carried, sky._dust_drift])
	# ... and at a size the material sets, as a float or an int, the wrap
	# follows it: at 20 m the reads repeat every 120 m and 50 m. A size of 0
	# falls back to the shader's own.
	for given: Variant in [20.0, 20]:
		m.set_shader_parameter(&"billow_size", given)
		var wrap_set := _Skyforge._DUST_DRIFT_BILLOWS * 20.0
		var carried_set := Vector3(wrap_set * 2.0 + 100.0, wrap_set + 1.0, -5.0)
		sky._dust_drift = carried_set
		sky._drift_fog(0.0)
		var big_set := (carried_set - sky._dust_drift) / 120.0
		var small_set := (carried_set - sky._dust_drift) * 1.35 / 50.0
		_expect(sky._dust_drift.x <= wrap_set and sky._dust_drift.z <= wrap_set and big_set.is_equal_approx(big_set.round()) and small_set.is_equal_approx(small_set.round()), "at a billow_size of %s the dust drift wrapped from %s to %s" % [given, carried_set, sky._dust_drift])
	m.set_shader_parameter(&"billow_size", 0.0)
	_expect(sky._billow_size() == _Skyforge._BILLOW_SIZE, "at a billow_size of 0 the drift wraps at %f billows" % sky._billow_size())
	m.set_shader_parameter(&"billow_size", null)
	for pair: Array in drifts:
		var drift: Vector3 = pair[0]
		var size: Vector3 = pair[1]
		_expect(drift.x >= 0.0 and drift.x <= size.x and drift.y >= 0.0 and drift.y <= size.y and drift.z >= 0.0 and drift.z <= size.z, "a drift of %s left its size %s" % [drift, size])
	# A dust storm: the billows take the dust, the fog's patches nothing.
	sky.set_weather_now(&"dust_storm")
	var dust_moved: float = m.get_shader_parameter(&"density")
	var fog_moved: float = m.get_shader_parameter(&"fog_density")
	_expect(dust_moved > 0.01 and fog_moved == 0.0, "in a dust storm the billows took %.4f and the fog's patches %.4f" % [dust_moved, fog_moved])
	sky.queue_free()
	return true


## A lightning flash lights the land from the strike's side by day. On a
## moonlit night the moon light leans towards the strike by the flash's share
## of the light and turns back to the moon as the flash dies away, with no
## snap at its end, also when the moon is dim (as under a storm) and the
## frames are slower.
func _test_flash_direction() -> bool:
	var sky := _Skyforge.new()
	sky.seed_value = 5
	sky.automatic_weather = false
	sky.audio_enabled = false
	sky.hours = 12.0
	add_child(sky)
	var strike := Vector3(0.6, 0.3, -0.74).normalized()
	sky.flash_sky(strike, 1.0)
	sky.apply()
	_expect(sky.moon.global_basis.z.angle_to(strike) < 0.01, "a flash by day lights the land from %s, not from the strike %s" % [sky.moon.global_basis.z, strike])
	for i in 10:
		sky._process(0.05)
	sky.hours = 22.0
	sky.apply()
	var moon_dir := sky.moon_direction()
	_expect(moon_dir.y > 0.5 and sky.moon.visible, "the moon is not high and lit at 22:00")
	sky.flash_sky(strike, 1.0)
	sky.apply()
	var lit := sky.moon.global_basis.z
	_expect(lit.angle_to(moon_dir) > 0.1 and lit.angle_to(strike) > 0.1, "a flash by moonlight lights the land from %s, not from between the moon %s and the strike" % [lit, moon_dir])
	# Frames at 600 a second: the flash dies away by 0.01 a frame.
	var largest := 0.0
	for i in 300:
		sky._process(1.0 / 600.0)
		var now := sky.moon.global_basis.z
		largest = maxf(largest, rad_to_deg(now.angle_to(lit)))
		lit = now
	_expect(largest < 2.0, "the moon light turned %.1f degrees in one frame as the flash died away" % largest)
	_expect(lit.angle_to(moon_dir) < 0.001, "after the flash the moon light shines from %s, not from the moon %s" % [lit, moon_dir])
	# At 60 frames a second, under a dim moon and then in a thunderstorm, the
	# one weather with lightning, which leaves the moon a light of some 0.03:
	# the flash outshines the moon to its last frames, where its share of the
	# light falls fastest. The light turned back 31 degrees and more in one.
	var full_moon := sky.moon_energy
	for dim: StringName in [&"dim moon", &"thunderstorm"]:
		if dim == &"dim moon":
			sky.moon_energy = 0.01
		else:
			sky.moon_energy = full_moon
			sky.set_weather_now(&"thunderstorm")
		sky.flash_sky(strike, 1.0)
		sky.apply()
		lit = sky.moon.global_basis.z
		largest = 0.0
		for i in 45:
			sky._process(1.0 / 60.0)
			var now := sky.moon.global_basis.z
			largest = maxf(largest, rad_to_deg(now.angle_to(lit)))
			lit = now
		_expect(largest < 8.0, "with a %s the moon light turned %.1f degrees in one frame as the flash died away" % [dim, largest])
		_expect(lit.angle_to(moon_dir) < 0.001, "after the flash with a %s the moon light shines from %s, not from the moon %s" % [dim, lit, moon_dir])
	sky.queue_free()
	return true


## The clouds live: the life noise is kept with a sound mean and spread; the
## life clock, the tower clock and the cloud noise's rise wrap where every
## reader repeats, so nothing steps there; a whole loop brings a place's life
## back; cloud_evolution 0 freezes the clouds' shapes while they drift on; and
## under fair cloud, with the map held flat and the sun high and still, the
## sun's light follows the clouds' lives over a loop: it changes, but never
## steps, also across the wrap.
func _test_cloud_life() -> bool:
	var sky := _Skyforge.new()
	sky.seed_value = 5
	sky.automatic_weather = false
	sky.audio_enabled = false
	sky.hours = 12.0
	add_child(sky)
	_expect(sky._life_data.size() == 64 * 64 * 64, "the life noise keeps %d texels, not 64 cubed" % sky._life_data.size())
	# The sky draws the lives the sun's light reads: its NoiseTexture3D, made
	# again here from its own settings, holds the texels Skyforge keeps.
	var life_texture := sky.sky_material.get_shader_parameter(&"cloud_life") as NoiseTexture3D
	_expect(life_texture != null and life_texture.noise != null and life_texture.width == 64 and life_texture.height == 64 and life_texture.depth == 64 and life_texture.seamless and life_texture.color_ramp == null, "the sky's cloud_life is %s" % [life_texture])
	if life_texture != null and life_texture.noise != null:
		var texels := PackedByteArray()
		for slice: Image in life_texture.noise.get_seamless_image_3d(life_texture.width, life_texture.height, life_texture.depth, life_texture.invert, life_texture.seamless_blend_skirt, life_texture.normalize):
			texels.append_array(slice.get_data())
		_expect(texels == sky._life_data, "the sky's life texture is not the noise the sun's light reads")
	_expect(sky._life_mid > 0.3 and sky._life_mid < 0.7 and sky._life_inv > 2.0 and sky._life_inv < 20.0, "the life noise has mean %.3f and one over its spread %.2f" % [sky._life_mid, sky._life_inv])
	# The constants the sky shader and Skyforge keep in step, read from the
	# shader's own source (relative: is_equal_approx would pass 0.00011 for
	# 0.00012).
	var code := _Skyforge.SKY_SHADER.code
	for pair: Array in [["TOWER_LOOP", _Skyforge._TOWER_LOOP], ["LIFE_SCALE", _Skyforge._LIFE_SCALE], ["LIFE_MOST", _Skyforge._LIFE_MOST]]:
		var key := "const float %s = " % pair[0]
		var at := code.find(key)
		var value := code.substr(at + key.length()).get_slice(";", 0).to_float() if at >= 0 else -1.0
		var want: float = pair[1]
		_expect(absf(value - want) <= absf(want) * 1e-6, "the sky shader's %s is %f, Skyforge's %f" % [pair[0], value, want])
	# Just short of the wraps, one frame takes each clock round.
	sky._cloud_life = 1.0 - 1e-7
	sky._tower_clock = _Skyforge._TOWER_LOOP - 1e-6
	sky._cloud_rise = 1e-4
	sky._process(0.1)
	_expect(sky._cloud_life >= 0.0 and sky._cloud_life < 1e-4, "the life clock went past 1 to %f" % sky._cloud_life)
	_expect(sky._tower_clock >= 0.0 and sky._tower_clock < 1e-4, "the tower clock went past its wrap to %f" % sky._tower_clock)
	_expect(sky._cloud_offset.y > _Skyforge._CLOUD_WRAP - 1.0 and sky._cloud_offset.y < _Skyforge._CLOUD_WRAP, "the rising cloud noise wrapped to %f" % sky._cloud_offset.y)
	# The sky gets both clocks: just past the wraps, which catches a clock
	# sent before it wraps, and mid-loop, since next to 0 is_equal_approx
	# passes anything within 1e-5.
	var life_time: Variant = sky.sky_material.get_shader_parameter(&"cloud_life_time")
	var clock_uniform: Variant = sky.sky_material.get_shader_parameter(&"tower_clock")
	_expect(life_time is Vector4 and is_equal_approx(life_time.x, sky._cloud_life) and clock_uniform is float and is_equal_approx(clock_uniform, sky._tower_clock), "just past the wraps the sky's clocks are %s and %s, Skyforge's %f and %f" % [life_time, clock_uniform, sky._cloud_life, sky._tower_clock])
	sky._cloud_life = 0.42
	sky._tower_clock = 7.3
	sky._process(0.0)
	life_time = sky.sky_material.get_shader_parameter(&"cloud_life_time")
	clock_uniform = sky.sky_material.get_shader_parameter(&"tower_clock")
	_expect(life_time is Vector4 and is_equal_approx(life_time.x, 0.42), "the sky's life clock is %s, Skyforge's 0.42" % [life_time])
	_expect(clock_uniform is float and is_equal_approx(clock_uniform, 7.3), "the sky's tower clock is %s, Skyforge's 7.3" % [clock_uniform])
	# The blend the sky draws the lives with: none in a nearly clear sky or
	# under a closed deck, in full under fair cumulus, always keeping the
	# shape's mean and spread.
	for check: Array in [[&"clear", false], [&"fair", true], [&"overcast", false]]:
		sky.set_weather_now(check[0])
		var mix: Vector4 = sky.sky_material.get_shader_parameter(&"cloud_life_mix")
		var share := mix.x / _Skyforge._SHAPE_SPREAD
		_expect((mix.x > 0.05) == check[1], "in %s weather the clouds' lives have a gain of %f" % [check[0], mix.x])
		_expect(is_equal_approx(mix.y, 1.0 / sqrt(1.0 + share * share)) and is_equal_approx(mix.z, _Skyforge._SHAPE_MEAN * (1.0 - mix.y) + _Skyforge._LIFE_LIFT * share * share), "in %s weather the lives' blend %s moves the shape's mean or spread" % [check[0], mix])
	sky.set_weather_now(&"clear")
	# A whole loop brings each place's life back.
	var q := Vector3(1234.0, 0.0, -5678.0)
	sky._cloud_life = 0.37
	var life_then := sky._life_at(q, 0.5)
	sky._cloud_life = 1.37
	var life_again := sky._life_at(q, 0.5)
	_expect(absf(life_again - life_then) < 1e-4, "after a whole loop the life is %f, not %f" % [life_again, life_then])
	sky._cloud_life = 0.37
	# cloud_evolution 0: the clouds keep their shapes and lives but drift on.
	sky.cloud_evolution = 0.0
	var life_before := sky._cloud_life
	var clock_before := sky._tower_clock
	var offset_before := sky._cloud_offset
	sky._process(1.0)
	_expect(sky._cloud_life == life_before and sky._tower_clock == clock_before and sky._cloud_offset.y == offset_before.y, "with cloud_evolution 0 the clouds still changed")
	_expect(Vector2(sky._cloud_offset.x - offset_before.x, sky._cloud_offset.z - offset_before.z).length() > 1.0, "with cloud_evolution 0 the clouds stopped drifting")
	# Far out, as after days of drift, the drift keeps its pace: it adds up in
	# Skyforge's own 64-bit floats, and the offset, single precision and in
	# steps of 2 m out there, follows it, where each frame's few centimetres
	# added to the offset itself would round away.
	sky._cloud_drift_x = 3.0e7
	sky._cloud_drift_z = -3.0e7
	sky._process(0.0)
	var far_before := sky._cloud_offset
	for i in 480:
		sky._process(1.0 / 240.0)
	var far_moved := Vector2(sky._cloud_offset.x - far_before.x, sky._cloud_offset.z - far_before.z).length()
	var far_expected := 2.0 * (4.0 + 22.0 * sky.weather.state.wind)
	_expect(absf(far_moved - far_expected) < 3.0, "far out the clouds drifted %.2f m in 2 s, not %.2f m" % [far_moved, far_expected])
	# Back near the origin for the checks that follow (a step of 0 rebuilds
	# the offset and moves no clock).
	sky._cloud_drift_x = 0.0
	sky._cloud_drift_z = 0.0
	sky._process(0.0)
	sky.cloud_evolution = 1.0
	var real_map: Image = sky._map_image
	var flat := Image.create_empty(64, 64, false, Image.FORMAT_L8)
	flat.fill(Color(0.5, 0.5, 0.5))
	sky._map_image = flat
	var fair := _Presets.make(&"fair")
	var sun_dir := Vector3(-0.3, 0.9, 0.2).normalized()
	var lowest := 2.0
	var highest := -1.0
	var worst := 0.0
	var last := -1.0
	for i in 2001:
		sky._cloud_life = fposmod(0.5 + i / 2000.0, 1.0)
		var seen: float = sky._sun_through_clouds(sun_dir, fair)
		if last >= 0.0:
			worst = maxf(worst, absf(seen - last))
		last = seen
		lowest = minf(lowest, seen)
		highest = maxf(highest, seen)
	_expect(highest - lowest > 0.05, "over a loop of the clouds' lives the sun's light under fair cloud only went from %.3f to %.3f" % [lowest, highest])
	_expect(worst < 0.03, "the sun's light under fair cloud stepped by %.3f in a 2000th of a loop of the clouds' lives" % worst)
	sky._cloud_life = 1.0 - 1e-6
	var before_wrap: float = sky._sun_through_clouds(sun_dir, fair)
	sky._cloud_life = 0.0
	var after_wrap: float = sky._sun_through_clouds(sun_dir, fair)
	_expect(absf(after_wrap - before_wrap) < 0.001, "the sun's light under fair cloud stepped from %.4f to %.4f as the life clock wrapped" % [before_wrap, after_wrap])
	sky._map_image = real_map
	sky.queue_free()
	return true
