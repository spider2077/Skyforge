@tool
@icon("res://addons/skyforge/icon.svg")
class_name Skyforge
extends Node3D
## Skyforge: a procedural sky and weather system. Add one node to a 3D scene
## and it makes the sky, the sun and the moon, clouds, fog, rain, snow, hail,
## dust, lightning and the sound of the weather, all from code: no textures,
## models or sound files.
##
## Time: set hours (game hours since midnight of day 0), or let drive_time run
## the clock at time_scale. Weather: automatic from the climate, or
## set_weather(). Indoors: call set_indoors() so the rain and the dust stop at
## the walls and the outdoor sound is muffled.
##
## It uses the WorldEnvironment, Sun and Moon you point it at, or makes its own.
## Read the README for materials that get wet or snowy (global shader
## parameters skyforge_wind, skyforge_wetness, skyforge_snow and skyforge_rain).

## Emitted at dusk (true) and at dawn (false), for street lamps and windows.
signal night_changed(is_night: bool)
## Emitted when a new weather starts blending in.
signal weather_changed(preset_name: StringName)
## Emitted when lightning strikes: where, how far from the camera, and whether
## it reached the ground (false for a flash inside the clouds).
signal lightning_struck(position: Vector3, distance: float, ground: bool)

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const _Clock := preload("res://addons/skyforge/core/sky_clock.gd")
const _Atmosphere := preload("res://addons/skyforge/core/atmosphere_model.gd")
const _Location := preload("res://addons/skyforge/core/location.gd")
const _Climate := preload("res://addons/skyforge/weather/climate.gd")
const _Presets := preload("res://addons/skyforge/weather/presets.gd")
const _Weather := preload("res://addons/skyforge/weather/weather_machine.gd")
const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")
const _Precipitation := preload("res://addons/skyforge/render/precipitation.gd")
const _Dust := preload("res://addons/skyforge/render/dust.gd")
const _Lightning := preload("res://addons/skyforge/render/lightning.gd")
const _Audio := preload("res://addons/skyforge/audio/weather_audio.gd")
const SKY_SHADER := preload("res://addons/skyforge/render/sky.gdshader")
const DUST_FOG_SHADER := preload("res://addons/skyforge/render/dust_fog.gdshader")
## A fog's patches and wisps (render/dust_fog.gdshader). Each is the
## difference of two reads of the cloud noise; these are their sizes, one
## repeat of the noise, in metres. The second read of each is 1.37 times the
## first across and as tall, and neither drifts up or down, so on every level
## the two read the same slice of the noise: the fog there is as often
## thicker than its mean as thinner, and the mean stays put. The wisps are
## low and flat.
const _FOG_PATCH_SIZE := Vector3(96.0, 36.0, 96.0)
const _FOG_PATCH_SIZE_B := Vector3(131.5, 36.0, 131.5)
const _FOG_WISP_SIZE := Vector3(44.0, 6.0, 44.0)
const _FOG_WISP_SIZE_B := Vector3(60.3, 6.0, 60.3)
## How fast a fog's patches ride the wind near the ground, metres a second:
## this much in still air, plus this much per unit of wind strength. Fog
## comes in light air, about 1 m/s.
const _FOG_DRIFT_STILL := 0.6
const _FOG_DRIFT_WIND := 12.0
## How fast the second read of the patches slides across the wind, metres a
## second, so they change shape as they drift instead of sliding by as one
## block.
const _FOG_CHURN := 0.5
## The wisps ride the wind this many times as fast as the patches, and their
## second read slides the other way across it, this fast.
const _FOG_WISP_SPEED := 1.3
const _FOG_WISP_CHURN := 0.7
## As a fog breathes it thickens and thins as a whole by up to this share of
## its density, and its veil over the sky by up to this much: the sun's disk,
## 7% through on average, shows from 2% to 12%.
const _FOG_BREATH := 0.15
const _FOG_VEIL_BREATH := 0.05
## The breath's four slow waves: their shares, their periods in seconds (out
## of step with each other, so it never repeats) and their phases.
const _FOG_BREATH_SHARES := Vector4(0.4, 0.3, 0.2, 0.1)
const _FOG_BREATH_PERIODS := Vector4(89.7, 47.3, 26.9, 15.1)
const _FOG_BREATH_PHASES := Vector4(0.0, 2.1, 4.4, 3.9)
## The dust drift is kept within this many billow sizes (the dust fog's
## billow_size, 14 m unless its material sets another): a whole number of
## repeats of both of the billows' reads at any size (25 of the big lumps'
## read, which repeats every 6 sizes, and 81 of the small ones', every 2.5
## sizes, riding the wind 1.35 times as fast), so the wrap does not show and
## the drift keeps its precision however long the game runs.
const _DUST_DRIFT_BILLOWS := 150.0
## The dust fog shader's own billow_size, metres, which the wrap follows while
## the material sets none (keep in step with render/dust_fog.gdshader; the
## tests check it).
const _BILLOW_SIZE := 14.0

const GLOBAL_WIND := &"skyforge_wind"
const GLOBAL_WETNESS := &"skyforge_wetness"
const GLOBAL_SNOW := &"skyforge_snow"
const GLOBAL_RAIN := &"skyforge_rain"
## The night sky's own glow (airglow and starlight), linear radiance in the sky
## model's units: the floor of a moonless sky, near neutral, a touch blue.
const NIGHT_GLOW := Vector3(0.005, 0.0055, 0.0068)
## The moonlit sky's blue at the same luminance: the sky shader tints the
## moonlit sky and clouds with it (night photographs show it a deep blue), and
## so do the zenith and horizon radiance here. The moon light on the land is a
## deeper blue, picked by eye.
const MOON_TINT := Vector3(0.92, 1.0, 1.22)
## The cloud layer as the sky shader draws it (cloud_bottom, cloud_top and
## cloud_far there, and the 900 m its tops lean downwind), in metres: the
## clouds' shadows on the land are looked up in it.
const _CLOUD_BOTTOM := 1500.0
const _CLOUD_TOP := 4500.0
const _CLOUD_MID := (_CLOUD_BOTTOM + _CLOUD_TOP) * 0.5
const _CLOUD_FAR := 45000.0
const _CLOUD_LEAN := 900.0
## The clouds' lives (the sky shader's cloud_life). Times are seconds of
## evolution: real seconds times cloud_evolution, and times time_scale / 60
## while a drive_time clock runs above time_scale 60 (speed in _process()).
## One loop of the life noise; a place's life changes over some 400 s of it,
## so a cumulus lives a few minutes.
const _LIFE_PERIOD := 5400.0
## How strongly the life moves the cloud shape, at its strongest (fair to
## broken cumulus; it fades out towards clear sky and a closed deck).
const _LIFE_SHARE := 0.7
## Extra lift of the shape with the life on, times the share squared: 0 keeps
## the sky's look from the ground; some 0.02 keeps the cover seen from above,
## and the clouds' shadows, as the lives make the clouds a little taller.
const _LIFE_LIFT := 0.0
## How far the tops lag the base, in loops a layer height (0.008: 43 s).
const _LIFE_LAG := 0.008
## How much wispier a dying cloud's erosion gets for each unit of life down.
const _LIFE_WISPS := 0.3
## The life texture's texels a side, its scale in periods a metre and the cap
## on the life (keep in step with the shader's LIFE_SCALE and LIFE_MOST).
const _LIFE_SIZE := 64
const _LIFE_SCALE := 0.00012
const _LIFE_MOST := 2.0
## How far the life at the sun's cloud moves the sun's blocking (a fit to the
## sky's clouds; see _sun_through_clouds()).
const _LIFE_SUN := 0.1
## The cloud shape noise's mean and spread (the shader's cloud_shape .r):
## FastNoiseLite's Perlin FBM as _set_noise_textures() makes it, stretched to
## its own lowest and highest values: measured in Godot 4.8 at every quality,
## a mean of 0.525 to 0.527 and a spread of 0.142 to 0.143. The blend keeps
## the shape's mean, and with it the cover, only with this right; the spread
## matters far less.
const _SHAPE_MEAN := 0.526
const _SHAPE_SPREAD := 0.143
## How fast the cloud noise rises through the clouds, metres a second, and
## where its offset wraps: a whole number of periods of every noise that
## reads it (see cloud_offset in the shader).
const _CLOUD_RISE := 1.5
const _CLOUD_WRAP := 100000.0
## A storm tower's life at pace 1, seconds, and the tower clock's wrap in
## those lives (the shader's TOWER_LOOP, a multiple of 4).
const _TOWER_LIFE := 2700.0
const _TOWER_LOOP := 16.0

@export_group("Time")
## Game hours since midnight of day 0 (36.5 is 12:30 on day 1).
@export var hours := 12.0:
	set(value):
		hours = value
		if is_inside_tree() and Engine.is_editor_hint():
			apply()
## Run the clock here at time_scale. Off when the game sets hours itself.
@export var drive_time := false
## Game seconds per real second while drive_time is on.
@export var time_scale := 60.0
@export var location: _Location

@export_group("Weather")
## The climate the automatic weather comes from; empty is a desert.
@export var climate: _Climate
## Weather at start (a preset name).
@export var start_weather: StringName = &"clear"
## Change the weather by chance as time goes on.
@export var automatic_weather := true
## Seed of the weather's dice; 0 picks one at random.
@export var seed_value := 0
## Fog burn-off, 0 to 1: fog in sunshine thins as the sun climbs. Ground fog
## forms on clear, still nights; once the sun shines into it, it warms the
## ground and the fog burns off: some 80 m of sight at sunrise, a few hundred
## metres with the sun 12 degrees up. Fog under a cloud deck stays; 0 keeps
## fog thick all day.
@export_range(0.0, 1.0) var fog_burn_off := 1.0

@export_group("Look")
## LOW to ULTRA: cloud ray-march steps, noise detail, sun shafts, particle counts.
@export var quality: Quality = Quality.HIGH:
	set(value):
		quality = value
		# Changeable at run time (a settings menu): the sky and the fog follow
		# at once; rain, snow and dust particle counts on the next start.
		if _built:
			_set_noise_textures()
			_set_quality()
## Brightness of the daylight sky (sun illuminance in the sky model).
@export var sun_illuminance := 30.0:
	set(value):
		# Only a real change runs the sky model again: a script or an animation
		# track that writes the same value every frame would otherwise run it
		# every frame.
		if value != sun_illuminance:
			sun_illuminance = value
			_reset_sky_model()
## Height of the ground above sea level, metres: thinner air higher up.
@export var altitude := 800.0:
	set(value):
		if value != altitude:
			altitude = value
			_reset_sky_model()
## Haze in clear air (Mie): 1 a clean sky, a desert 2 or more.
@export var base_haze := 1.0:
	set(value):
		if value != base_haze:
			base_haze = value
			_reset_sky_model()
## Energy of the sun high in a clear sky, and of a full moon.
@export var sun_energy := 2.4:
	set(value):
		if value != sun_energy:
			sun_energy = value
			# The exposure's clear-noon reference is worked out from it.
			_noon_light = -1.0
@export var moon_energy := 0.24
## Exposure in full day, at twilight and in deep night. At twilight (the blue
## hour) the sky still glows while the land goes dark, and a camera or an eye
## opens up far: the sky stays blue and violet instead of going black.
@export var exposure_day := 0.62
@export var exposure_twilight := 18.0
@export var exposure_night := 2.4
## The camera's response: contrast of the AgX tone mapper and color
## saturation (1 is neutral). The defaults give a photographic look: a deep
## blue sky, white clouds with grey undersides.
@export var contrast := 1.5
@export var saturation := 1.15
## A polarizing filter on the camera, 0 to 1: deepens the clear sky's blue
## away from the sun, as in landscape photographs. Only the sky's look: the
## light on the scene stays the same.
@export_range(0.0, 1.0) var polarizer := 0.6
## Moonlight in the sky and on the clouds as a share of the sun's, for a full
## moon. Far above the real 1/400000, as night photographs and films show it:
## a blue night sky, silver cloud edges.
@export var moon_brightness := 0.05:
	set(value):
		# As for sun_illuminance: only a real change.
		if value != moon_brightness:
			moon_brightness = value
			# The cached sky's moonlit zenith, horizon and fog follow on the
			# next apply(), even with the clock held.
			_sky_key = Vector4.INF
## By moonlight, the light diffused through broken cloud. The default 0.2
## gives moonlit cumulus as night photographs show it, slate blue-grey bodies,
## brighter towards the moon, with bright rims; 0 leaves the bodies dark
## against the sky, and 1 makes them nearly as bright as by day. Overcast and
## rain decks keep their own diffused light.
@export var moon_cloud_glow := 0.2
## Brightness of the Milky Way: 1 as long exposures show it under a dark sky,
## star clouds cut by dark dust, with pink nebulae; lower for a sky lit by
## towns, or for the fainter band the eye sees.
@export var milky_way_brightness := 1.0
## How rough the underside of rain and storm cloud is, 0 to 1: lobes and
## rolls on its base, lit from the sun's side, as storm photographs show it
## (artistic in strength). 0 gives a smooth deck; overcast and snow decks
## stay smooth whatever it is.
@export_range(0.0, 1.0) var storm_relief := 1.0
## How fast the clouds live, 0 to 2: cumulus form, grow, boil and evaporate,
## each in its own time over a few minutes, and storm towers go through their
## lives (young, mature under an anvil, decaying) in 30 to 60 minutes. 1 is
## real time, as the clouds drift, also while the game's clock runs fast:
## only a drive_time clock above time_scale 60 speeds both up, by
## time_scale / 60 (a game with a fast clock of its own can set this higher
## from code). Cumulus live from a few clouds to broken cloud; a nearly clear
## sky and a closed deck only drift and slowly change shape. 0 freezes their
## shapes (they still drift with the wind).
@export_range(0.0, 2.0) var cloud_evolution := 1.0
## Aurora, 0 to 1: green curtains with red tops that fold and drift across the
## dark sky, and tint the land. A sky event for the game to turn on.
@export_range(0.0, 1.0) var aurora := 0.0
## Color of dust in the air.
@export var dust_color := Color(0.64, 0.46, 0.29)
## How strongly a dust storm rolls in billows, lit on their tops and dark
## below and inside; 0 is an even wall of dust. They are drawn in the
## volumetric fog: Forward+, MEDIUM quality and up.
@export_range(0.0, 2.0) var dust_billows := 1.0
## How strongly a fog moves: patches of thicker and thinner fog that drift
## with the wind and change shape as they go, breaking up as the fog burns
## off, flat wisps rolling low down (up to the camera's height, fading out
## 4 m above it: Skyforge does not know the ground, so they suit a camera
## near it), and a slow breath
## that thickens and thins the whole fog and lets the sun's disk come and go.
## The mean sight distance and colour stay those of the even fog; 0 is an
## even, still fog, and above 1 only the patches grow stronger (the wisps and
## the breath stay as at 1). Mist in rain and snow moves the same way. The
## patches and wisps are drawn in the volumetric fog (Forward+, MEDIUM
## quality and up), the breath everywhere.
@export_range(0.0, 2.0) var fog_patches := 1.0
## Colour of the land: the ground below the horizon, and the light it throws up
## onto cloud bases. Desert brown by default; set green for grassland. Snow
## cover turns it white, which brightens a snowy sky as in life.
@export var ground_color := Color(0.42, 0.33, 0.24)
## Lamps go on below this sun elevation (degrees) and off above the second.
@export var night_on_deg := 1.0
@export var night_off_deg := 3.0

@export_group("Scene")
## The WorldEnvironment to drive; empty makes one.
@export var world_environment: WorldEnvironment
## The sun and moon lights to drive; empty makes them.
@export var sun: DirectionalLight3D
@export var moon: DirectionalLight3D
## A camera jump: moving further than this in one frame (metres) or turning
## more than this (degrees) counts as a cut; see camera_cut().
@export var cut_distance := 25.0
@export var cut_angle_deg := 35.0
## The camera the rain, snow and dust follow; empty is the viewport's camera.
@export var camera: Camera3D

@export_group("Sound")
@export var audio_enabled := true
## The bus the weather sound goes to.
@export var audio_bus: StringName = &"Master"
@export_range(-40.0, 12.0) var audio_volume_db := 0.0

## The weather over time; see SkyforgeWeather.
var weather: _Weather
## The environment being driven.
var environment: Environment
var sky_material: ShaderMaterial
var precipitation: _Precipitation
var dust_particles: _Dust
## The billows of a dust storm and the patches and wisps of a fog: a fog
## volume over the whole world, drawn in the volumetric fog. Null where the
## renderer has no volumetric fog.
var dust_fog: FogVolume
var lightning: _Lightning
var audio: _Audio
## Wind on the ground now, in real time: direction (unit, on the ground plane)
## and strength 0 to 1 with gusts.
var wind_direction := Vector3(1, 0, 0.3).normalized()
var wind_strength := 0.15
## Gust level 0 to 1 (how far above the mean wind it blows right now).
var gust := 0.0
## Sunlight let through by the clouds now, 0 to 1.
var sun_visibility := 1.0

var _night := false
var _night_known := false
var _indoors := false
var _cloud_offset := Vector3.ZERO
## The cloud noise's rise (cloud_offset.y), kept in a float of its own: the
## offset's single precision would round off fast frames' small steps.
var _cloud_rise := 0.0
## The clouds' drift across the ground (cloud_offset.x and .z), metres, kept
## in floats of their own for the same reason. It does not wrap: the storm
## towers' cells never repeat.
var _cloud_drift_x := 0.0
var _cloud_drift_z := 0.0
## The clouds' life clock, in loops of the life noise (0 to 1), and the storm
## towers' clock, in tower lives (0 to _TOWER_LOOP). Both wrap.
var _cloud_life := 0.0
var _tower_clock := 0.0
## The life texture, its texels (slice by slice, row by row) for the sun's
## light, and their mean and one over their spread.
var _life_texture: NoiseTexture3D
var _life_data := PackedByteArray()
var _life_mid := 0.5
var _life_inv := 6.0
## How far the wind has carried a dust storm's billows, metres, kept within
## _DUST_DRIFT_BILLOWS billow sizes.
var _dust_drift := Vector3.ZERO
## How far the wind has carried each read of a fog's patches and wisps,
## metres, each kept within its read's size (see _drift_fog()). The second
## reads start half a size along, so the two differ from the start, also at
## the world's origin.
var _fog_patch_drift := Vector3.ZERO
var _fog_patch_drift_b := _FOG_PATCH_SIZE_B * Vector3(0.5, 0.0, 0.5)
var _fog_wisp_drift := Vector3.ZERO
var _fog_wisp_drift_b := _FOG_WISP_SIZE_B * Vector3(0.5, 0.0, 0.5)
## The clock of a fog's breath: seconds of real time, a little faster in a
## wind.
var _fog_time := 0.0
var _wind_time := 0.0
## The wind at the clouds' height: it veers with the hour as the wind on the
## ground does, but has no gusts (see _update_wind()).
var _wind_aloft := Vector3(1, 0, 0.3).normalized()
var _gust_noise := FastNoiseLite.new()
var _map_image: Image
var _flash := 0.0
var _thick_air := 0.0
## Frames left with the volumetric fog's history turned off, after a cut.
var _cut_frames := 0
var _last_camera_position := Vector3.INF
var _last_camera_forward := Vector3.ZERO
var _flash_direction := Vector3(0, 0.5, -1)
## How far the moon light is turned towards the last strike: the flash's share
## of the light, let go of no faster than 3 a second (see _update_lights).
var _flash_aim := 0.0
var _built := false
## The sky model on the CPU (sun color, sky radiance); see SkyforgeAtmosphere.
var atmosphere := _Atmosphere.new()
## Sun light after the air at the camera, and sky radiance at the zenith and
## the horizon, updated with the sun and the haze.
var sun_transmittance := Vector3.ONE
var sky_zenith := Vector3(0.1, 0.2, 0.4)
var sky_horizon := Vector3(0.3, 0.35, 0.4)
## The horizon sky away from the sun's glow (four directions at 45 and 135
## degrees either side of the sun): the fog's own colour.
var fog_horizon := Vector3(0.3, 0.35, 0.4)
var _sky_key := Vector4(INF, INF, INF, INF)
## Where the moon was and how bright when the sky model last ran; zero while
## the moon lights no sky.
var _moon_key := Vector4.ZERO
## The sun's light through the air and the scene's light at a clear noon in the
## location's own clear air (base_haze): the references the sun's energy and
## the exposure scale from. 1.0 and -1.0 until worked out.
var _noon_luminance := 1.0
var _noon_light := -1.0
## The cloud map's levels for its mean blocking (_mean_blocking()), the map
## they were taken from, and the last mean and the cover it was for.
var _map_levels := PackedFloat32Array()
var _levels_image: Image
var _mean_cover := -1.0
var _mean_local := 0.0


func _ready() -> void:
	if location == null:
		location = _Location.new()
	if climate == null:
		climate = _Presets.desert()
	_gust_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_gust_noise.frequency = 0.08
	_gust_noise.seed = seed_value
	weather = _Weather.new(climate, location, seed_value)
	weather.automatic = automatic_weather and not Engine.is_editor_hint()
	weather.weather_changed.connect(func(n: StringName) -> void: weather_changed.emit(n))
	weather.set_weather_now(start_weather)
	_build()
	apply()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if drive_time:
		hours += delta * time_scale / 3600.0
	_update_wind(delta)
	var speed := maxf(1.0, time_scale / 60.0 if drive_time else 1.0)
	# The sky reads the cloud noise at p + cloud_offset, so a cloud whose noise
	# lies at q is drawn at q - cloud_offset. The offset runs against the wind
	# aloft, and the clouds, their shadows and the rain shafts under them
	# drift with it, the way the rain, the dust and the plants go with the
	# wind near the ground.
	var carried := (4.0 + 22.0 * weather.state.wind) * delta * speed
	_cloud_drift_x -= _wind_aloft.x * carried
	_cloud_drift_z -= _wind_aloft.z * carried
	# The clouds live as they drift: their noise rises through them, each
	# place's life rises and falls, and the storm towers age. Each wraps.
	var evolve := delta * speed * cloud_evolution
	_cloud_rise = fposmod(_cloud_rise - _CLOUD_RISE * evolve, _CLOUD_WRAP)
	_cloud_offset = Vector3(_cloud_drift_x, _cloud_rise, _cloud_drift_z)
	_cloud_life = fposmod(_cloud_life + evolve / _LIFE_PERIOD, 1.0)
	_tower_clock = fposmod(_tower_clock + evolve / _TOWER_LIFE, _TOWER_LOOP)
	# A dust storm's billows ride the wind near the ground at the speed of its
	# dust, in real time like the particles, and rise slowly as they roll.
	_dust_drift += wind_direction * (2.0 + 12.0 * wind_strength) * delta
	_dust_drift.y += 0.8 * delta
	# A fog's patches and wisps ride the wind near the ground too, and every
	# drift is kept within a repeat of its noise (_drift_fog()).
	_drift_fog(delta)
	apply()
	_flash = move_toward(_flash, 0.0, delta * 6.0)
	_flash_aim = move_toward(_flash_aim, 0.0, delta * 3.0)
	_follow_camera()
	_watch_for_cut()
	_set_fog_history()
	_cut_frames = maxi(_cut_frames - 1, 0)


## Sets light, sky, fog, particles and lamps for the current hours and weather.
func apply() -> void:
	if not _built:
		return
	weather.advance_to(hours)
	var state := weather.state
	var sun_dir := sun_direction()
	var moon_dir := moon_direction()
	var elevation := rad_to_deg(asin(clampf(sun_dir.y, -1.0, 1.0)))
	var moon_elevation := rad_to_deg(asin(clampf(moon_dir.y, -1.0, 1.0)))
	var illumination := _Clock.moon_illumination(hours, location)
	var daylight := smoothstep(-12.0, 10.0, elevation)
	var dusk := exp(-pow((elevation - 1.0) / 6.0, 2.0))
	sun_visibility = _sun_through_clouds(sun_dir, state)
	_update_atmosphere(sun_dir, moon_dir, illumination, state)
	_update_lights(sun_dir, moon_dir, elevation, moon_elevation, illumination, daylight, state)
	_update_environment(elevation, daylight, dusk, state)
	_update_sky(sun_dir, moon_dir, illumination, elevation, state)
	_update_globals(state)
	if precipitation != null:
		precipitation.update(state, wind_direction, wind_strength, _indoors, daylight * lerpf(0.6, 1.0, sun_visibility))
	if dust_particles != null:
		dust_particles.update(state.dust, wind_strength, wind_direction, daylight, dust_color, _indoors)
	if lightning != null:
		lightning.rate = state.lightning
	if audio != null:
		audio.update(state, wind_strength, gust, _indoors)
	_update_night(elevation)


## Starts a weather (a preset name), blending over blend_hours (default if < 0).
func set_weather(preset_name: StringName, blend_hours := -1.0) -> bool:
	return weather.set_weather(preset_name, blend_hours)


## Sets a weather at once, with no blend.
func set_weather_now(preset_name: StringName) -> bool:
	var ok := weather.set_weather_now(preset_name)
	apply()
	# No flakes or drops of the old weather left in the air.
	if precipitation != null:
		precipitation.clear()
	return ok


## Tells Skyforge the camera has jumped (a teleport, a cut to another view, a
## respawn, a fast-travel). For some frames the volumetric fog draws without
## its history from the old view, which in thick fog or snow would otherwise
## smear blocky shapes for a second or two, and the rain and snow are refilled
## around the camera. Skyforge also does this by itself when the camera moves
## more than cut_distance or turns more than cut_angle_deg in one frame.
func camera_cut(frames: int = 12) -> void:
	_cut_frames = maxi(_cut_frames, frames)
	if precipitation != null:
		precipitation.clear()
	if _built:
		_set_fog_history()


## Tells Skyforge whether the camera is inside a building: rain, snow and dust
## stop, the sky lights the room less, and the outdoor sound is muffled.
func set_indoors(indoors: bool) -> void:
	_indoors = indoors
	apply()


func is_indoors() -> bool:
	return _indoors


## True between dusk and dawn (see night_on_deg and night_off_deg).
func is_night() -> bool:
	return _night


## Unit vector towards the sun now, in world space.
func sun_direction() -> Vector3:
	return (_basis() * _Clock.sun_direction(hours, location)).normalized()


## Unit vector towards the moon now, in world space.
func moon_direction() -> Vector3:
	return (_basis() * _Clock.moon_direction(hours, location)).normalized()


## From world space to the turning sky's own frame (x towards right ascension
## 0h, y 6h, z the celestial north pole): the stars wheel about the pole once a
## sidereal day, and the night sky shifts with the seasons.
func _star_frame() -> Basis:
	var sidereal := deg_to_rad(15.0 * (_Clock.clock_hours(hours) - 12.0)) \
			+ TAU * (_Clock.day_of_year(hours, location) - 80.0) / 365.0
	var frame := Basis(_Clock.direction(sidereal, 0.0, location), _Clock.direction(sidereal - PI * 0.5, 0.0, location),
			_Clock.direction(0.0, PI * 0.5, location))
	return (_basis() * frame).transposed()


func _basis() -> Basis:
	return global_basis.orthonormalized() if is_inside_tree() else basis.orthonormalized()


## The sun's elevation above the horizon in degrees now.
func sun_elevation_deg() -> float:
	return _Clock.sun_elevation_deg(hours, location)


## Wind as a vector on the ground plane, its length 0 to 1.
func wind_vector() -> Vector3:
	return wind_direction * wind_strength


## Lights the sky for a lightning strike (called by the lightning node).
func flash_sky(direction: Vector3, strength: float) -> void:
	_flash = maxf(_flash, strength)
	_flash_direction = direction


func _build() -> void:
	if world_environment == null:
		world_environment = WorldEnvironment.new()
		world_environment.name = "WorldEnvironment"
		add_child(world_environment)
	if world_environment.environment == null:
		world_environment.environment = Environment.new()
	environment = world_environment.environment
	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY
	# The billows of a dust storm and a fog's patches live in the volumetric
	# fog, which only the Forward+ renderer draws.
	if dust_fog == null and RenderingServer.get_current_rendering_method() == "forward_plus":
		dust_fog = FogVolume.new()
		dust_fog.name = "DustBillows"
		dust_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_WORLD
		var billow_material := ShaderMaterial.new()
		billow_material.shader = DUST_FOG_SHADER
		dust_fog.material = billow_material
		dust_fog.visible = false
		add_child(dust_fog)
	_set_noise_textures()
	_set_life_texture()
	if sun == null:
		sun = _make_light("Sun", true)
	if moon == null:
		moon = _make_light("Moon", false)
	for light in [sun, moon]:
		light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_set_quality()
	if not Engine.is_editor_hint():
		precipitation = _Precipitation.new()
		precipitation.name = "Precipitation"
		precipitation.quality = quality
		add_child(precipitation)
		dust_particles = _Dust.new()
		dust_particles.name = "Dust"
		dust_particles.quality = quality
		add_child(dust_particles)
		lightning = _Lightning.new()
		lightning.name = "Lightning"
		lightning.skyforge = self
		lightning.seed_value = seed_value
		add_child(lightning)
		if audio_enabled:
			audio = _Audio.new()
			audio.name = "Audio"
			audio.parent_bus = audio_bus
			audio.volume_db = audio_volume_db
			add_child(audio)
			lightning_struck.connect(audio.thunder)
	_built = true


func _make_light(light_name: String, shadows: bool) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = light_name
	light.shadow_enabled = shadows
	light.light_angular_distance = 0.5
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	light.directional_shadow_max_distance = 220.0
	light.directional_shadow_blend_splits = true
	add_child(light)
	return light


func _set_noise_textures() -> void:
	var shape := FastNoiseLite.new()
	shape.noise_type = FastNoiseLite.TYPE_PERLIN
	shape.fractal_type = FastNoiseLite.FRACTAL_FBM
	shape.fractal_octaves = 5
	shape.frequency = 0.045 * 64.0 / [64, 96, 128, 128][quality]
	shape.seed = 11
	var shape_texture := NoiseTexture3D.new()
	var shape_size: int = [64, 96, 128, 128][quality]
	shape_texture.width = shape_size
	shape_texture.height = shape_size
	shape_texture.depth = shape_size
	shape_texture.seamless = true
	shape_texture.noise = shape
	var detail := FastNoiseLite.new()
	detail.noise_type = FastNoiseLite.TYPE_CELLULAR
	detail.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	detail.fractal_type = FastNoiseLite.FRACTAL_FBM
	detail.fractal_octaves = 3
	detail.frequency = 0.09 * 32.0 / [32, 48, 64, 64][quality]
	detail.seed = 23
	var detail_texture := NoiseTexture3D.new()
	var detail_size: int = [32, 48, 64, 64][quality]
	detail_texture.width = detail_size
	detail_texture.height = detail_size
	detail_texture.depth = detail_size
	detail_texture.seamless = true
	detail_texture.noise = detail
	var map := FastNoiseLite.new()
	map.noise_type = FastNoiseLite.TYPE_PERLIN
	map.fractal_type = FastNoiseLite.FRACTAL_FBM
	map.fractal_octaves = 5
	map.frequency = 0.012
	map.seed = 37
	var map_texture := NoiseTexture2D.new()
	map_texture.width = 256
	map_texture.height = 256
	map_texture.seamless = true
	map_texture.noise = map
	map_texture.changed.connect(func() -> void: _map_image = map_texture.get_image())
	sky_material.set_shader_parameter(&"cloud_shape", shape_texture)
	sky_material.set_shader_parameter(&"cloud_detail", detail_texture)
	sky_material.set_shader_parameter(&"cloud_map", map_texture)
	sky_material.set_shader_parameter(&"cirrus_map", map_texture)
	# A dust storm's billows and a fog's patches are drawn from the same noise
	# as the clouds.
	if dust_fog != null:
		var billow_material := dust_fog.material as ShaderMaterial
		billow_material.set_shader_parameter(&"billow_shape", shape_texture)
		billow_material.set_shader_parameter(&"billow_detail", detail_texture)


## The clouds' life noise (the sky shader's cloud_life): smooth simplex noise
## in two octaves, some 4 waves across, seamless so it wraps. Its texels are
## made here at once (some tens of milliseconds) and kept, so the sun's light
## can read them too (_life_at()), with their mean and spread. The sky gets a
## NoiseTexture3D of the same noise, which makes the same texels again at the
## end of this frame, before it is drawn (a new NoiseTexture3D makes its first
## texture on the main thread), so the start costs twice that: a scene that
## holds the sky (a WorldEnvironment of the game's own) then saves only its
## settings, where an ImageTexture3D would save all 64 slices.
func _set_life_texture() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 2
	noise.frequency = 4.0 / _LIFE_SIZE
	noise.seed = 53
	var slices := noise.get_seamless_image_3d(_LIFE_SIZE, _LIFE_SIZE, _LIFE_SIZE, false, 0.1, true)
	_life_texture = NoiseTexture3D.new()
	_life_texture.width = _LIFE_SIZE
	_life_texture.height = _LIFE_SIZE
	_life_texture.depth = _LIFE_SIZE
	_life_texture.seamless = true
	_life_texture.invert = false
	_life_texture.seamless_blend_skirt = 0.1
	_life_texture.normalize = true
	_life_texture.noise = noise
	_life_data = PackedByteArray()
	for slice: Image in slices:
		_life_data.append_array(slice.get_data())
	var sum := 0.0
	var squares := 0.0
	var count := 0
	for i in range(0, _life_data.size(), 17):
		var v := _life_data[i] / 255.0
		sum += v
		squares += v * v
		count += 1
	_life_mid = sum / maxi(count, 1)
	_life_inv = 1.0 / sqrt(maxf(squares / maxi(count, 1) - _life_mid * _life_mid, 1e-6))
	sky_material.set_shader_parameter(&"cloud_life", _life_texture)


func _set_quality() -> void:
	var sky := environment.sky
	# cloud steps, light steps, atmosphere steps
	var settings: Array = [[24, 3, 8], [40, 4, 12], [64, 6, 16], [96, 6, 24]][quality]
	# The radiance cubemap only lights the scene and its reflections: it is
	# updated over several frames (the sky changes slowly; lightning lifts the
	# ambient energy directly), and only ULTRA keeps it at 256.
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if quality == Quality.ULTRA else Sky.RADIANCE_SIZE_128
	sky_material.set_shader_parameter(&"cloud_steps", settings[0])
	sky_material.set_shader_parameter(&"cloud_light_steps", settings[1])
	sky_material.set_shader_parameter(&"atmosphere_steps", settings[2])
	sky_material.set_shader_parameter(&"crepuscular", quality >= Quality.MEDIUM)


## Runs the CPU sky model when the sun, the haze or the moon has changed enough
## to show, or a setting it uses has changed (_reset_sky_model()).
func _update_atmosphere(sun_dir: Vector3, moon_dir: Vector3, illumination: float, state: _Preset) -> void:
	var mie := base_haze + state.haze * 2.0 + state.fog * 4.0 + state.dust * 3.0 + state.dust * state.dust * 7.0 + state.rain * 2.0
	var key := Vector4(sun_dir.x, sun_dir.y, sun_dir.z, mie)
	# The moon lights the sky only with the sun far down. Its own key catches
	# what the sun's misses: a night skipped near a solstice moves the moon and
	# its phase while the sun's place at that hour hardly changes. It is zero
	# otherwise, so by day the moon's motion runs nothing, and coming into
	# that range runs the model once.
	var moon_lights := sun_dir.y < -0.15 and moon_dir.y > -0.1
	var moon_key := Vector4(moon_dir.x, moon_dir.y, moon_dir.z, illumination * moon_brightness) if moon_lights else Vector4.ZERO
	if key.distance_to(_sky_key) < 0.0015 and moon_key.distance_to(_moon_key) < 0.0015 and _noon_luminance != 1.0:
		return
	_sky_key = key
	_moon_key = moon_key
	atmosphere.altitude = altitude
	if _noon_luminance == 1.0:
		# A clear noon in the location's own clear air, as _noon_scene_light()
		# takes it, whatever the weather now: a game that starts in a dust
		# storm would otherwise get a sun too bright on every clear day.
		atmosphere.mie_scale = base_haze
		_noon_luminance = maxf(_luminance(atmosphere.sun_transmittance(Vector3.UP)), 0.01)
	atmosphere.mie_scale = mie
	sun_transmittance = atmosphere.sun_transmittance(sun_dir)
	# The night glow and the residual twilight, as the shader adds them.
	var t := smoothstep(-0.31, -0.05, sun_dir.y)
	var twilight_glow := Vector3(0.0006, 0.0016, 0.0068) * t * t
	sky_zenith = atmosphere.radiance(Vector3.UP, sun_dir, sun_illuminance) + NIGHT_GLOW + twilight_glow
	sky_horizon = atmosphere.horizon_radiance(sun_dir, sun_illuminance) + NIGHT_GLOW * 2.0 + twilight_glow * 0.75
	# The fog's horizon. With four fixed directions, a sun on one of them (east
	# or west near an equinox) puts its glow in a quarter of the samples, and
	# the fog turns bright and orange. Turned with the sun (and the moon), the
	# samples miss the glow, which reaches the fog through the aerial
	# perspective and the sun scatter.
	fog_horizon = _fog_ring(sun_dir, sun_illuminance) + NIGHT_GLOW * 2.0 + twilight_glow * 0.75
	if moon_lights:
		# Faded out as the moon goes down, before the gate, as the shader's
		# clear_sky() fades it.
		var moon_e := sun_illuminance * moon_brightness * illumination * smoothstep(-0.15, -0.3, sun_dir.y) \
				* smoothstep(-0.1, -0.06, moon_dir.y)
		# Tinted with the moonlight's blue, as the shader draws the moonlit sky.
		sky_zenith += atmosphere.radiance(Vector3.UP, moon_dir, moon_e) * MOON_TINT
		sky_horizon += atmosphere.horizon_radiance(moon_dir, moon_e) * MOON_TINT
		fog_horizon += _fog_ring(moon_dir, moon_e) * MOON_TINT


## The mean sky radiance a little above the horizon, in four directions turned
## with the light so that none of them meets its glow.
func _fog_ring(light_dir: Vector3, illuminance: float) -> Vector3:
	var az := atan2(light_dir.z, light_dir.x)
	var total := Vector3.ZERO
	for i in 4:
		var angle := az + PI * (0.25 + 0.5 * i)
		total += atmosphere.radiance(Vector3(cos(angle), 0.06, sin(angle)).normalized(), light_dir, illuminance)
	return total * 0.25


## The scene light at a clear noon, the reference the exposure adapts from.
func _noon_scene_light() -> float:
	if _noon_light < 0.0:
		var mie := atmosphere.mie_scale
		atmosphere.mie_scale = base_haze
		var noon := atmosphere.radiance(Vector3.UP, Vector3(0.0, 1.0, 0.0), sun_illuminance)
		atmosphere.mie_scale = mie
		_noon_light = sun_energy * 0.25 + _luminance(noon) * 2.0
	return _noon_light


## A setting the sky model and the clear noon references use has changed
## (sun_illuminance, altitude, base_haze): both run again on the next apply(),
## also with the clock held. Setters call it, also while the scene loads, so it
## touches nothing but these values.
func _reset_sky_model() -> void:
	_sky_key = Vector4.INF
	_noon_luminance = 1.0
	_noon_light = -1.0


static func _luminance(v: Vector3) -> float:
	return v.x * 0.2126 + v.y * 0.7152 + v.z * 0.0722


func _update_wind(delta: float) -> void:
	_wind_time += delta
	var state := weather.state
	var n := _gust_noise.get_noise_1d(_wind_time * 10.0) * 0.5 + 0.5
	var n2 := _gust_noise.get_noise_1d(_wind_time * 37.0 + 100.0) * 0.5 + 0.5
	gust = clampf(pow(n, 1.6) * 1.4 + n2 * 0.25 - 0.2, 0.0, 1.0) * state.gustiness
	wind_strength = clampf(state.wind * (0.75 + 0.5 * gust), 0.0, 1.0)
	var veer := 0.25 * sin(hours * 0.7)
	var turn := veer + 0.12 * (_gust_noise.get_noise_1d(_wind_time * 2.0 + 50.0))
	wind_direction = Vector3(1, 0, 0.3).normalized().rotated(Vector3.UP, turn)
	# The gusts swing only the wind near the ground. The clouds lean, and the
	# storm towers' anvils reach, along the wind aloft: turned with the gusts,
	# a 20 km anvil swung back and forth at up to 2 km a second.
	_wind_aloft = Vector3(1, 0, 0.3).normalized().rotated(Vector3.UP, veer)


## How stormy the cloud deck is, 0 to 1: a deep, dark cloud. Snow falls from
## deep cloud too, but nimbostratus is paler and its light even, and the snow
## on the ground lights it from below, so snow counts for less.
static func _storm(state: _Preset) -> float:
	return smoothstep(0.75, 1.0, state.cloud_density) * smoothstep(0.85, 1.0, state.cloud_coverage) * (1.0 - 0.75 * state.snow)


## How much sunlight gets through the clouds towards the sun right now, from
## the same coverage map the sky draws, so shadows come and go with the clouds.
func _sun_through_clouds(sun_dir: Vector3, state: _Preset) -> float:
	var cover := state.cloud_coverage
	# A full deck of thick cloud lets no direct sunlight through: only the
	# diffuse light, and no sharp shadows.
	var thick := smoothstep(0.55, 1.0, cover) * smoothstep(0.2, 0.7, state.cloud_density)
	var local := 0.0
	if _map_image != null:
		var origin := _camera_position()
		# The sky draws the layer only so far (layer_reach() in the shader):
		# fair-weather cumulus end some 45 km out, so a low sun sets in the clear
		# band between them and the horizon; broken cloud runs on to its
		# horizon. Where the ray to the sun enters the layer beyond that, no
		# cloud hides the sun.
		var reach := _layer_reach(origin.y, cover)
		var drawn := 1.0 - smoothstep(reach * 0.7, reach, _climb_distance(_CLOUD_BOTTOM - origin.y, sun_dir.y))
		# From the cloud base or a little above it, the ray to a sun just below
		# the horizon drops out through the base and comes back into the layer
		# as far off as from below, and the sky's march (clouds_before_sun())
		# finds the near part only where its first sample, reach / 48 out,
		# still lies in it. Counted as cloud all the way, the sun would hide
		# here while the sky shows it, and its light would step as the eye
		# rises past the base.
		var depth := origin.y - _CLOUD_BOTTOM
		var dip := sun_dir.y * sun_dir.y - 2.0 * depth / _Atmosphere.PLANET_RADIUS
		if depth >= 0.0 and sun_dir.y < 0.0 and dip > 0.0:
			var leave := 2.0 * depth / (sqrt(dip) - sun_dir.y)
			var back := _Atmosphere.PLANET_RADIUS * (sqrt(dip) - sun_dir.y)
			drawn = maxf(smoothstep(0.0, reach / 24.0, leave), 1.0 - smoothstep(reach * 0.7, reach, back))
		# Nor with the sun over 1.15 degrees down, where the sky stops looking
		# for cloud before it (clouds_before_sun()). From below the layer, the
		# ray to such a sun meets it out of reach anyway; from up in it, the
		# night fog would darken. Faded in, so nothing steps.
		drawn *= smoothstep(-0.02, -0.016, sun_dir.y)
		if drawn > 0.0:
			# Where the ray meets the middle of the layer over the curving earth,
			# read as the sky shader's cloud_density_at() reads it there: drifted,
			# and leant downwind, along the wind aloft, by half the lean. So the
			# light dims under the clouds the sky draws.
			var t := _climb_distance(_CLOUD_MID - origin.y, sun_dir.y)
			var q := origin + sun_dir * t + _cloud_offset - _wind_aloft * (_CLOUD_LEAN * 0.5)
			# The clouds' lives there move it too, as they move the clouds the
			# sky draws, read at mid-layer.
			var life := _LIFE_SUN * _LIFE_SHARE * _life_fade(cover) * _life_at(q, 0.5)
			var here := _blocking(cover, _map_at(Vector2(q.x, q.z) * 0.00003), life)
			# A low sun's ray meets the layer tens of kilometres off and runs on
			# through it past many clouds, and that point races across the map
			# as the sun moves. From 5.7 degrees down the map's mean blocking
			# takes over, wholly by 1.15: it keeps the average, where fading the
			# map out would brighten every low sun under broken cloud.
			local = lerpf(_mean_blocking(cover), here, smoothstep(0.02, 0.1, sun_dir.y)) * drawn
	var blocked := clampf(maxf(thick, local * (0.5 + 0.5 * state.cloud_density)), 0.0, 1.0)
	return lerpf(1.0, lerpf(0.12, 0.0, smoothstep(0.9, 1.0, cover)), blocked)


## How far a ray of elevation sine e goes before it has climbed rise metres
## over the curving earth: the sky shader's climb_distance().
static func _climb_distance(rise: float, e: float) -> float:
	if rise <= 0.0:
		return 0.0
	return 2.0 * rise / (e + sqrt(e * e + 2.0 * rise / _Atmosphere.PLANET_RADIUS))


## How far the sky marches the cloud layer at this cover: the sky shader's
## layer_reach().
static func _layer_reach(eye_y: float, cover: float) -> float:
	var horizon := maxf(sqrt(2.0 * _Atmosphere.PLANET_RADIUS * maxf(_CLOUD_TOP - eye_y, 0.0)), _CLOUD_FAR)
	return lerpf(_CLOUD_FAR, horizon, smoothstep(0.4, 0.6, cover))


## How much the clouds hide the sun where the coverage map has this value, 0
## to 1: their local cover as cloud_density_at() works it out, past half,
## moved by life as the clouds' lives move their shapes.
static func _blocking(cover: float, map: float, life := 0.0) -> float:
	return smoothstep(0.3, 0.7, clampf(cover * 1.25 * (0.7 + map * 1.1) + life, 0.0, 1.0))


## How strongly the clouds' lives change them at this cover, 0 to 1: fully
## from fair to broken cumulus, fading out towards clear sky (a few clouds,
## whose count it would change) and towards a closed deck.
static func _life_fade(cover: float) -> float:
	return smoothstep(0.06, 0.15, cover) * (1.0 - smoothstep(0.75, 0.95, cover))


## The clouds' life at the drifted noise position q, at height fraction h, as
## the sky shader's cloud_life_at() reads it: trilinear and wrapping. 0 when
## the texels are not kept (the tests hold them out to see the rest alone).
func _life_at(q: Vector3, h: float) -> float:
	if _life_data.is_empty():
		return 0.0
	var time := _cloud_life - _LIFE_LAG * h
	var u := (q.x * _LIFE_SCALE + time) * _LIFE_SIZE - 0.5
	var v := (q.z * _LIFE_SCALE + time) * _LIFE_SIZE - 0.5
	var w := (-(q.x + q.z) / 3.0 * _LIFE_SCALE + 3.0 * time) * _LIFE_SIZE - 0.5
	var x0 := posmod(int(floorf(u)), _LIFE_SIZE)
	var y0 := posmod(int(floorf(v)), _LIFE_SIZE)
	var z0 := posmod(int(floorf(w)), _LIFE_SIZE)
	var fx := u - floorf(u)
	var fy := v - floorf(v)
	var fz := w - floorf(w)
	var value := 0.0
	for corner in 8:
		var x := (x0 + (corner & 1)) % _LIFE_SIZE
		var y := (y0 + ((corner >> 1) & 1)) % _LIFE_SIZE
		var z := (z0 + ((corner >> 2) & 1)) % _LIFE_SIZE
		var wx := fx if (corner & 1) != 0 else 1.0 - fx
		var wy := fy if (corner & 2) != 0 else 1.0 - fy
		var wz := fz if (corner & 4) != 0 else 1.0 - fz
		value += _life_data[(z * _LIFE_SIZE + y) * _LIFE_SIZE + x] * wx * wy * wz
	return minf((value / 255.0 - _life_mid) * _life_inv, _LIFE_MOST)


## The coverage map at a uv, filtered as the sky shader's texture() reads it:
## bilinear and wrapping, so the light changes smoothly as the clouds drift.
func _map_at(uv: Vector2) -> float:
	var size := _map_image.get_size()
	var x := uv.x * size.x - 0.5
	var y := uv.y * size.y - 0.5
	var x0 := posmod(int(floorf(x)), size.x)
	var y0 := posmod(int(floorf(y)), size.y)
	var x1 := (x0 + 1) % size.x
	var y1 := (y0 + 1) % size.y
	var fx := x - floorf(x)
	var top := lerpf(_map_image.get_pixel(x0, y0).r, _map_image.get_pixel(x1, y0).r, fx)
	var bottom := lerpf(_map_image.get_pixel(x0, y1).r, _map_image.get_pixel(x1, y1).r, fx)
	return lerpf(top, bottom, y - floorf(y))


## The mean of _blocking() over the whole coverage map at this cover. It is
## taken from 32 levels of the map, each standing for a 32nd of it, worked out
## once for each map.
func _mean_blocking(cover: float) -> float:
	if _levels_image != _map_image:
		_levels_image = _map_image
		_mean_cover = -1.0
		var values := PackedFloat32Array()
		var size := _map_image.get_size()
		# Every fourth pixel each way is plenty for a smooth map.
		for y in range(0, size.y, 4):
			for x in range(0, size.x, 4):
				values.append(_map_image.get_pixel(x, y).r)
		values.sort()
		_map_levels.resize(32)
		for i in 32:
			_map_levels[i] = values[int((i + 0.5) * values.size() / 32.0)]
	if cover != _mean_cover:
		_mean_cover = cover
		_mean_local = 0.0
		for level: float in _map_levels:
			_mean_local += _blocking(cover, level) / 32.0
	return _mean_local


func _update_lights(sun_dir: Vector3, moon_dir: Vector3, elevation: float, moon_elevation: float,
		illumination: float, daylight: float, state: _Preset) -> void:
	# The sun's color and strength come from the air it crosses (the sky model):
	# white at noon, gold and then red at the horizon, gone in the earth's shadow.
	# The colour is worked out in linear light, the colour the sky shader gives
	# the sunlight on its clouds, and encoded for Godot, which reads a light's
	# colour as sRGB. Colours picked by eye, here and in the inspector, are
	# sRGB and are decoded first.
	var t := sun_transmittance
	var top := maxf(maxf(t.x, t.y), maxf(t.z, 1e-5))
	var sun_color := Color(t.x / top, t.y / top, t.z / top)
	sun_color = sun_color.lerp(Color(0.8, 0.85, 0.95).srgb_to_linear(), (1.0 - sun_visibility) * 0.6)
	# A dust storm is a wall of dust low down: it dims and tints the sun far
	# more than the thin haze of the sky model.
	sun_color = sun_color.lerp(dust_color.srgb_to_linear().lerp(Color(1, 0.9, 0.75).srgb_to_linear(), 0.4), state.dust * 0.8)
	sun.light_color = sun_color.linear_to_srgb()
	var through_air := clampf(_luminance(t) / _noon_luminance, 0.0, 1.2)
	sun.light_energy = sun_energy * through_air * sun_visibility * lerpf(1.0, 0.5, state.fog) * lerpf(1.0, 0.25, state.dust) * smoothstep(-1.0, 1.5, elevation)
	# A dust storm puts out the sun's beam within some tens of metres, but
	# Godot's volumetric fog lets the sun reach every part of it: in a storm
	# the dust is lit by the dust-red sky, and the sun is a glow. It follows
	# the dust's density (its square), so a windy day keeps its sun shafts.
	sun.light_volumetric_fog_energy = lerpf(1.0, 0.3, state.dust * state.dust)
	sun.visible = sun.light_energy > 0.001
	_aim(sun, sun_dir)
	var moon_up := smoothstep(-1.0, 8.0, moon_elevation)
	# Moonlight is blue, as night photographs and films show it: a colour
	# picked by eye, in sRGB.
	moon.light_color = Color(0.62, 0.72, 1.0)
	# Moonlight is made bright for the night's exposure; in twilight the sky
	# outshines it many times over, so it comes in only as the sky goes dark.
	moon.light_energy = moon_energy * maxf(illumination, 0.12) * moon_up * (1.0 - daylight) \
			* (1.0 - smoothstep(-13.0, -6.0, elevation)) \
			* lerpf(1.0, 0.3, state.dust) * lerpf(1.0, 0.15, smoothstep(0.5, 1.0, state.cloud_coverage) * state.cloud_density)
	# A lightning flash lights the land through the moon light, in the sky
	# shader's flash colour, mixed with the moonlight in linear light by its
	# share of the energy.
	var flash_light := _flash * 0.18
	moon.light_energy += flash_light
	var share := flash_light / maxf(moon.light_energy, 1e-4)
	if flash_light > 0.0:
		moon.light_color = Color(0.62, 0.72, 1.0).srgb_to_linear().lerp(Color(0.75, 0.8, 1.0), share).linear_to_srgb()
	# The light is switched on at 0.002, and comes in from nothing there, so
	# it and its shadows don't pop in as the moon rises.
	moon.light_energy *= smoothstep(0.002, 0.004, moon.light_energy)
	moon.visible = moon.light_energy > 0.0
	# Aimed by the same share: the flash lights the land from the strike's
	# side as far as it outshines the moon, and the moon's shadows swing back
	# as it fades. Aimed at the strike to its very end, they snapped back to
	# the moon in one frame. Under a storm the moon is dim (some 0.03), so the
	# share fell in the flash's last frame or two, and the shadows swung back
	# 30 degrees and more at once. So the aim lets go of the strike by no
	# more than 3 a second, and turns along a great circle at an even pace:
	# a swing all the way back from the strike takes a third of a second or
	# more, some 2 degrees a frame at 60 frames a second for each 40 degrees
	# between the moon and the strike. After the flash, the moon light alone
	# turns back.
	_flash_aim = maxf(_flash_aim, share)
	var towards := moon_dir.slerp(_flash_direction.normalized(), _flash_aim)
	_aim(moon, towards if towards.length_squared() > 1e-6 else moon_dir)
	sun.shadow_enabled = sun.visible
	moon.shadow_enabled = moon.visible and not sun.visible


func _update_environment(elevation: float, daylight: float, dusk: float, state: _Preset) -> void:
	var env := environment
	# The ambient and fog colours are worked out in linear light, in the sky
	# model's units, and encoded at the end: Godot reads them as sRGB. Colours
	# picked by eye are sRGB, and are decoded first; the fog's grey tints are
	# linear ratios (see cloud_grey).
	var night_floor := Color(0.055, 0.075, 0.14).srgb_to_linear()
	# Godot lights surfaces with the sky's cubemap by this share, and with the
	# constant colour and energy below by the rest: by day the sky alone.
	var sky_share := lerpf(0.5, 1.0, daylight)
	# Dusk lifts the ambient a little, until the sun is down and the exposure
	# opens instead.
	var ambient_energy := (1.0 + 0.5 * dusk * smoothstep(-3.0, 1.0, elevation)) * lerpf(1.0, 0.55, _storm(state))
	# Exposure follows the light in the scene (sun plus sky), as an eye or a
	# camera adapts, but only part of the way, so dusk and storms stay moody.
	var cloud_grey_light := lerpf(1.0, 0.5, smoothstep(0.5, 1.0, state.cloud_coverage) * state.cloud_density)
	var scene_light := sun.light_energy * 0.25 + _luminance(sky_zenith) * 2.0 * cloud_grey_light
	var target := exposure_day * sqrt(_noon_scene_light() / maxf(scene_light, 0.0005))
	# By day the eye opens only a little under cloud, as a photograph keeps a
	# grey day grey: an overcast or snowy sky stays a light grey, not white.
	# Fog is the exception: the eye adapts to the bright veil around it.
	var storm := _storm(state)
	var day_open := lerpf(0.85, 0.75, storm) + 0.45 * state.fog
	var exposure := clampf(target, exposure_day * 0.85, lerpf(exposure_night, day_open, daylight))
	# Twilight: once the sun is down, until the sky is dark, the eye opens up
	# far: the blue hour's sky glows while the land goes dark.
	var twilight := smoothstep(0.0, -4.0, elevation) * smoothstep(-14.0, -7.0, elevation)
	exposure = lerpf(exposure, exposure_twilight, twilight)
	if _indoors:
		sky_share = 0.25
		night_floor = Color(0.035, 0.032, 0.03).srgb_to_linear()
		ambient_energy = lerpf(0.4, 0.55, daylight)
		exposure *= 1.3
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# The constant part of the ambient is meant for the night's exposure: when
	# the eye opens further in twilight, it must not light the land up.
	night_floor *= minf(exposure_night / exposure, 1.0)
	# At the blue hour the exposure opens for the glowing sky; the land, lit
	# only by the deep blue overhead, stays dark and cool, as in photographs.
	if not _indoors:
		var overhead := Color(sky_zenith.x * 0.85, sky_zenith.y, sky_zenith.z * 1.6)
		night_floor = night_floor.lerp(overhead * 1.5, twilight)
		sky_share = lerpf(sky_share, 0.3, twilight)
	# An aurora lights the dark land green.
	night_floor = night_floor.lerp(Color(0.42, 0.62, 0.46).srgb_to_linear(), aurora * (1.0 - smoothstep(-14.0, -8.0, elevation)) * 0.8)
	# A dust storm's constant light is dim and dust-red. It shows indoors and
	# at dusk, where the eye opens: brighter, it would light the land up.
	env.ambient_light_color = night_floor.lerp(dust_color.srgb_to_linear() * 0.06, state.dust * daylight).linear_to_srgb()
	env.ambient_light_sky_contribution = sky_share
	env.ambient_light_energy = ambient_energy + _flash * 0.3
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = exposure
	env.tonemap_agx_contrast = contrast
	env.adjustment_enabled = not is_equal_approx(saturation, 1.0)
	env.adjustment_saturation = saturation
	# Fog: haze by day, morning mist, ground fog, rain and snow, the dust wall.
	var clock := _Clock.clock_hours(hours)
	var morning := exp(-pow((clock - 7.0) / 1.6, 2.0))
	# Clear air, by day and by night: some 15 km of visibility, a soft haze on
	# the far land. The air is no hazier at night; its haze takes the colour of
	# the dim night horizon.
	var density := 0.00028 + 0.0008 * morning * (0.4 + state.haze)
	# Fog under a clear sky is radiation fog. The morning sun shines into it
	# and warms the ground, and the fog burns off as the sun climbs: with the
	# sun 12 degrees up some 15% is left, clear near by, a white bank far off.
	# Under a cloud deck, in rain or in snow, the fog stays.
	var clear_above := 1.0 - smoothstep(0.3, 0.8, state.cloud_coverage)
	var burn := smoothstep(0.0, 12.0, elevation) * clear_above * fog_burn_off
	var fog_left := lerpf(1.0, 0.15, burn)
	# A fog breathes: it thickens and thins slowly as a whole about its own
	# density, which stays its mean (_fog_breath()).
	var breath := _fog_breath(_fog_time) * minf(fog_patches, 1.0)
	# Dust thickens fast only towards a storm: a windy day is clear near by.
	density += state.haze * 0.0006 + state.fog * fog_left * 0.032 * (1.0 + _FOG_BREATH * breath) + state.dust * state.dust * 0.028
	# Snow cuts the view far more than rain, and the more so the heavier:
	# about 1.5 km in light snow, 500 m moderate, 150 m heavy.
	density += state.rain * 0.0045 + state.snow * 0.002 + state.snow * state.snow * 0.016
	# Fog in the sky's own units: the horizon radiance of the sky model, so the
	# haze matches the sky at every hour; grey under cloud, ochre in dust.
	# A storm darkens the deck to 0.3 of its grey, as the sky shader does.
	var storm_dark := lerpf(1.0, 0.3, _storm(state))
	# Under snow cover the deck is lit from below by the white ground: less dark.
	# A snow deck is paler than a rain deck; snow on the ground lights it more.
	var snow_lit := state.snow * (0.5 + 0.5 * weather.snow_cover)
	# A closed, dense deck with the sun hidden comes to 0.75 * 0.32 = 0.24 of the
	# clear horizon before any storm, about the grey the sky shader draws there.
	var cloud_shade := lerpf(1.0, 0.32, smoothstep(0.5, 1.0, state.cloud_coverage) * state.cloud_density * (1.0 - 0.6 * snow_lit))
	var level := _luminance(sky_horizon) * lerpf(1.0, 0.75, 1.0 - sun_visibility) * storm_dark * cloud_shade
	# The fog's own colour leaves the sun's glow out (see fog_horizon). The
	# veils below keep the level of the sky's horizon.
	var fog_color := Color(fog_horizon.x, fog_horizon.y, fog_horizon.z)
	# A deck hides the clear horizon as it closes and thickens, as it hides the
	# direct sun (_sun_through_clouds). Under a closed, thick deck the air is
	# lit by the deck alone: no clear-sky colour is left in the fog. A thin
	# deck lets the sun through, and the clear colour with it. cloud_shade
	# sets how dark the grey is. The grey tints (deck, veil, rain) are linear
	# ratios, the faint blue of daylight from a grey sky, so they are not
	# decoded.
	var cloud_grey := smoothstep(0.5, 1.0, state.cloud_coverage) * smoothstep(0.2, 0.7, state.cloud_density)
	fog_color = fog_color.lerp(Color(0.9, 0.93, 1.0) * level, cloud_grey)
	# Fog and falling snow: a veil lit by the light around it (the snow ground
	# is in level already). Heavy snow holds back more of the daylight above
	# it: a dimmer, grey veil.
	var veil := lerpf(0.42, 0.34, state.snow)
	# Fog lit by a low sun turns warm, beige to gold; falling snow stays white.
	# The droplets take some four fifths of their light from the sun, the rest
	# from the sky: the sun's colour mixed with a fifth of white. As the sun
	# sets, its colour leaves the tint as its light leaves the land, and the
	# sky alone lights the fog.
	var veil_tint := Color(0.95, 0.97, 1.0).lerp(sun.light_color.srgb_to_linear().lerp(Color.WHITE, 0.2), state.fog * sun_visibility * daylight * smoothstep(-1.0, 1.5, elevation))
	fog_color = fog_color.lerp(veil_tint * level * veil, maxf(state.fog, state.snow) * 0.9)
	fog_color = fog_color.lerp(Color(0.82, 0.87, 0.95) * level * 0.8, state.rain * 0.6)
	# In a dust storm this fog and the volumetric fog draw the same dust. Any
	# brighter than the volumetric dust, and the land below the dust wall
	# shows as a pale band, brighter than the sky above it.
	fog_color = fog_color.lerp(dust_color.srgb_to_linear() * level * 0.9, state.dust)
	if _indoors:
		density *= 0.12
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = density
	env.fog_light_color = fog_color.linear_to_srgb()
	env.fog_light_energy = 1.0 + _flash * 0.3
	# Sunlit fog glows round the sun. The volumetric fog draws that glow, on
	# the sky and the ground alike. This one lights the fog over the ground
	# only: the sun is hidden from the sky shader (LIGHT_ONLY), so Godot's
	# fog over the sky has none. In fog it takes the place of the clear air's
	# glow and stays faint, or the horizon would show a seam.
	env.fog_sun_scatter = lerpf(lerpf(0.15, 0.6, state.dust) * sun_visibility, 0.15 * maxf(sun_visibility, 0.3), state.fog) * daylight
	var thick_air := maxf(maxf(state.dust * state.dust, state.fog), maxf(state.rain * 0.6, state.snow))
	_thick_air = thick_air
	env.fog_aerial_perspective = lerpf(0.55, 0.0, thick_air)
	# The fog veils the sky only in fog, dust and snow: in rain the cloud
	# bases and the rain shafts of the sky shader show through. In clear air
	# the sky draws its own haze; a fog veil there would wash the blue out.
	# Moderate snow still shows the cloud deck; heavy snow and fog hide it.
	# Never all of it: the sun's disk shows through as a pale coin.
	# Light dust (a windy day) is clear air for the sky as well: the sky shader
	# draws it itself, as haze and a low band along the horizon. A veil in the
	# fog's color, the bright low horizon, would spread that glow over the
	# zenith and turn the blue grey, so only a real dust storm veils the sky.
	var sky_dust := state.dust * state.dust * smoothstep(0.15, 0.45, state.dust)
	var thick_sky := maxf(maxf(sky_dust, state.fog), maxf(state.rain * 0.25, state.snow * state.snow * state.snow))
	# As a fog breathes, the sun's disk comes and goes through it.
	env.fog_sky_affect = thick_sky * 0.93 + state.fog * fog_left * _FOG_VEIL_BREATH * breath
	# Volumetric fog: the weather's thick air, and on HIGH and ULTRA a thin haze
	# all day, so the sun throws shafts past buildings and through dust.
	var shafts := quality >= Quality.HIGH
	var thin := (0.0004 * (0.5 + state.haze) + 0.0007 * morning) * daylight if shafts else 0.0
	var volumetric := (thick_air > 0.05 or thin > 0.0) and not _indoors and quality != Quality.LOW
	env.volumetric_fog_enabled = volumetric
	if dust_fog != null and not volumetric:
		dust_fog.visible = false
	if volumetric:
		# Albedos picked by eye (sRGB), mixed in linear light, and encoded again:
		# Godot reads the albedo as sRGB.
		# Dust scatters nearly all the light it meets, the blue a little less.
		# The storm's deep colour is already in the light that reaches it, the
		# dust-red sun and sky. Used as the albedo, the dust's own colour would
		# count twice: a dark storm with no blue left in it.
		var dust_albedo := dust_color.srgb_to_linear().lerp(Color.WHITE, 0.85)
		var albedo := Color(0.85, 0.87, 0.9).srgb_to_linear().lerp(dust_albedo, clampf(state.dust / maxf(thick_air, 0.001), 0.0, 1.0))
		# Falling snow scatters nearly all the light it meets: a bright veil.
		albedo = albedo.lerp(Color(0.96, 0.97, 0.99).srgb_to_linear(), state.snow).linear_to_srgb()
		# Burning off thins the fog near by as much as far off.
		var dense_air := maxf(maxf(state.dust * state.dust, state.fog * fog_left), maxf(state.rain * 0.6, state.snow))
		# In a dust storm the dust's share of this fog moves into the billows,
		# which lump it and shade it, and a fog's own share, as much as the
		# dust leaves, into its patches and wisps; the mean density stays the
		# same. As a fog burns off, what is left breaks into stronger patches.
		var fog_share := 0.014 * clampf(dense_air - state.dust * state.dust, 0.0, state.fog * fog_left)
		var billows := _update_billows(0.014 * state.dust * state.dust, state.dust, fog_share, minf(fog_patches * (1.0 + burn), 2.0), albedo)
		env.volumetric_fog_density = maxf(0.014 * dense_air + thin - billows, 0.0)
		env.volumetric_fog_albedo = albedo
		# Fog droplets throw sunlight forward: where the sun shines into fog,
		# a bright aureole round it, on the sky and the fog bank alike. Not
		# higher, or the coarse fog grid would show in the glow.
		env.volumetric_fog_anisotropy = lerpf(lerpf(0.6, 0.5, thick_air), 0.8, state.fog * clear_above)
		env.volumetric_fog_length = 160.0 if quality == Quality.ULTRA else 110.0
		# Thick fog and snow scatter the light around them, and no more: above 1
		# the veil would be brighter than the light it is lit by.
		env.volumetric_fog_ambient_inject = maxf(lerpf(0.15, 0.5, clampf(thick_air * 4.0, 0.0, 1.0)), maxf(state.snow, state.fog))
		# The volumetric fog veils distant ground fully; in thick weather it
		# veils the sky as much, or far hills would stand out darker than the
		# sky behind them. In clear air the sky draws its own haze.
		env.volumetric_fog_sky_affect = smoothstep(0.3, 1.0, thick_air) * 0.93
	env.ssao_enabled = quality != Quality.LOW
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.4


## The billows of a dust storm. Godot lights each bit of volumetric fog alone,
## with no shadow of the fog on itself, so an even wall of dust looks the same
## flat orange whichever way one looks. The dust's share of the volumetric fog
## moves into a fog volume that lumps it and shades it: lit on the tops and on
## the side of the sun, dark below and inside (render/dust_fog.gdshader). Its
## mean density and colour are the fog's own, so the sight distance, the mean
## light, and the match of far hills to the sky behind them all stay the same.
## A fog's patches and wisps take the fog's share the same way, in the same
## volume, lumped and shaded by fog_contrast.
## Returns the density taken from the environment's volumetric fog.
func _update_billows(dust_density: float, dust: float, fog_density: float, fog_contrast: float, albedo: Color) -> float:
	if dust_fog == null:
		return 0.0
	# A dusty wind stays an even haze; the billows grow in as a storm takes hold.
	var moved := dust_density * smoothstep(0.3, 0.8, dust) if dust_billows > 0.0 else 0.0
	# A fog's patches take all of its share; at fog_patches 0 it stays even.
	var fog_moved := fog_density if fog_patches > 0.0 else 0.0
	dust_fog.visible = moved + fog_moved > 0.0001
	if not dust_fog.visible:
		return 0.0
	var m := dust_fog.material as ShaderMaterial
	m.set_shader_parameter(&"density", moved)
	m.set_shader_parameter(&"albedo", albedo)
	m.set_shader_parameter(&"contrast", dust_billows)
	m.set_shader_parameter(&"drift", _dust_drift)
	m.set_shader_parameter(&"eye_height", _camera_position().y)
	m.set_shader_parameter(&"fog_density", fog_moved)
	m.set_shader_parameter(&"fog_contrast", fog_contrast)
	m.set_shader_parameter(&"fog_patch_drift", _fog_patch_drift)
	m.set_shader_parameter(&"fog_patch_drift_b", _fog_patch_drift_b)
	m.set_shader_parameter(&"fog_wisp_drift", _fog_wisp_drift)
	m.set_shader_parameter(&"fog_wisp_drift_b", _fog_wisp_drift_b)
	m.set_shader_parameter(&"fog_patch_size", _FOG_PATCH_SIZE)
	m.set_shader_parameter(&"fog_patch_size_b", _FOG_PATCH_SIZE_B)
	m.set_shader_parameter(&"fog_wisp_size", _FOG_WISP_SIZE)
	m.set_shader_parameter(&"fog_wisp_size_b", _FOG_WISP_SIZE_B)
	# The light comes down through the dust from the bright sky above, and from
	# the sun's side while the sun is up: the tops and the sunward faces are lit.
	var to_sun := sun_direction()
	var light := Vector3(to_sun.x, 0.0, to_sun.z) * smoothstep(-0.05, 0.15, to_sun.y) + Vector3(0.0, 1.2 + maxf(to_sun.y, 0.0), 0.0)
	m.set_shader_parameter(&"light_direction", light.normalized())
	return moved + fog_moved


## Carries a fog's patches and wisps with the wind near the ground, in real
## time like the dust, and runs the clock of its breath. Each drift is kept
## within its read's size: the noise repeats there, so the wrap does not show,
## and the numbers stay small however long the game runs. The dust drift is
## kept within _DUST_DRIFT_BILLOWS billow sizes for the same reason.
func _drift_fog(delta: float) -> void:
	var along := wind_direction * (_FOG_DRIFT_STILL + _FOG_DRIFT_WIND * wind_strength)
	var across := Vector3(-wind_direction.z, 0.0, wind_direction.x)
	_fog_patch_drift = (_fog_patch_drift + along * delta).posmodv(_FOG_PATCH_SIZE)
	_fog_patch_drift_b = (_fog_patch_drift_b + (along + across * _FOG_CHURN) * delta).posmodv(_FOG_PATCH_SIZE_B)
	_fog_wisp_drift = (_fog_wisp_drift + along * _FOG_WISP_SPEED * delta).posmodv(_FOG_WISP_SIZE)
	_fog_wisp_drift_b = (_fog_wisp_drift_b + (along * _FOG_WISP_SPEED - across * _FOG_WISP_CHURN) * delta).posmodv(_FOG_WISP_SIZE_B)
	_fog_time += delta * (1.0 + wind_strength)
	_dust_drift = _dust_drift.posmod(_DUST_DRIFT_BILLOWS * _billow_size())


## The size of the dust fog's billows, metres, as it draws them: the shader's
## own (_BILLOW_SIZE) unless its material sets another.
func _billow_size() -> float:
	if dust_fog != null and dust_fog.material is ShaderMaterial:
		var given: Variant = (dust_fog.material as ShaderMaterial).get_shader_parameter(&"billow_size")
		if (given is float or given is int) and float(given) > 0.0:
			return float(given)
	return _BILLOW_SIZE


## A fog's breath at a time on its clock, -1 to 1: four slow waves out of
## step, so it never repeats, with a mean of 0, so the fog's mean density
## stays its own.
static func _fog_breath(time: float) -> float:
	var breath := 0.0
	for i in 4:
		breath += _FOG_BREATH_SHARES[i] * sin(TAU * time / _FOG_BREATH_PERIODS[i] + _FOG_BREATH_PHASES[i])
	return breath


func _update_sky(sun_dir: Vector3, moon_dir: Vector3, illumination: float, elevation: float, state: _Preset) -> void:
	var m := sky_material
	m.set_shader_parameter(&"sun_direction", sun_dir)
	m.set_shader_parameter(&"moon_direction", moon_dir)
	m.set_shader_parameter(&"moon_illumination", illumination)
	m.set_shader_parameter(&"sun_transmittance", sun_transmittance)
	m.set_shader_parameter(&"sky_zenith", sky_zenith)
	m.set_shader_parameter(&"sky_horizon", sky_horizon)
	m.set_shader_parameter(&"mie_scale", atmosphere.mie_scale)
	m.set_shader_parameter(&"sun_illuminance", sun_illuminance)
	m.set_shader_parameter(&"moon_share", moon_brightness)
	m.set_shader_parameter(&"polarizer", polarizer)
	m.set_shader_parameter(&"night_color", Vector4(NIGHT_GLOW.x, NIGHT_GLOW.y, NIGHT_GLOW.z, 1.0))
	m.set_shader_parameter(&"aurora", aurora)
	m.set_shader_parameter(&"star_frame", _star_frame())
	m.set_shader_parameter(&"milky_way_brightness", milky_way_brightness)
	m.set_shader_parameter(&"moon_cloud_glow", moon_cloud_glow)
	m.set_shader_parameter(&"altitude", altitude)
	# The clouds lean, and the storm towers' anvils reach, along the wind
	# aloft, with no gusts (see _update_wind()).
	m.set_shader_parameter(&"wind_direction", Vector2(_wind_aloft.x, _wind_aloft.z))
	m.set_shader_parameter(&"cloud_coverage", state.cloud_coverage)
	m.set_shader_parameter(&"cloud_density", state.cloud_density)
	m.set_shader_parameter(&"cloud_puff", state.cloud_puff)
	m.set_shader_parameter(&"cloud_offset", _cloud_offset)
	# The clouds' lives: how much they move the shape, faded out towards clear
	# sky and a closed deck, blended so the shape keeps its mean and spread.
	var fade := _life_fade(state.cloud_coverage)
	var share := _LIFE_SHARE * fade
	var keep := 1.0 / sqrt(1.0 + share * share)
	m.set_shader_parameter(&"cloud_life_time", Vector4(_cloud_life, _life_mid, _life_inv, _LIFE_LAG))
	m.set_shader_parameter(&"cloud_life_mix", Vector4(share * _SHAPE_SPREAD, keep,
			_SHAPE_MEAN * (1.0 - keep) + _LIFE_LIFT * share * share, _LIFE_WISPS * fade))
	m.set_shader_parameter(&"tower_clock", _tower_clock)
	m.set_shader_parameter(&"dust", state.dust)
	m.set_shader_parameter(&"dust_color", dust_color)
	m.set_shader_parameter(&"haze", maxf(state.haze, state.fog))
	m.set_shader_parameter(&"cirrus", state.cirrus)
	m.set_shader_parameter(&"towers", state.towers)
	m.set_shader_parameter(&"storm", _storm(state))
	m.set_shader_parameter(&"storm_relief", storm_relief)
	# A rainbow while rain is passing and the sun breaks through behind it.
	m.set_shader_parameter(&"rainbow", smoothstep(0.02, 0.2, state.rain) * smoothstep(0.85, 0.5, state.cloud_coverage)
			* sun_visibility * smoothstep(0.0, 4.0, elevation) * (1.0 - state.dust))
	m.set_shader_parameter(&"rain", maxf(state.rain, state.snow * 0.6))
	m.set_shader_parameter(&"snowfall", state.snow)
	# Mixed in linear light; Godot decodes a Color handed to a shader.
	m.set_shader_parameter(&"ground_albedo", ground_color.srgb_to_linear().lerp(Color(0.82, 0.84, 0.88).srgb_to_linear(), weather.snow_cover).linear_to_srgb())
	m.set_shader_parameter(&"flash", _flash)
	m.set_shader_parameter(&"flash_direction", _flash_direction)


func _update_globals(state: _Preset) -> void:
	_set_global(GLOBAL_WIND, RenderingServer.GLOBAL_VAR_TYPE_VEC4,
			Vector4(wind_direction.x, wind_direction.z, wind_strength, gust))
	_set_global(GLOBAL_WETNESS, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, weather.wetness)
	_set_global(GLOBAL_SNOW, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, weather.snow_cover)
	# The rain falling now, hail counted half as the wetness counts it: the
	# puddles' ripples follow it, where the wetness lags for hours.
	_set_global(GLOBAL_RAIN, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, clampf(state.rain + state.hail * 0.5, 0.0, 1.0))


## The value each global shader parameter was last set to; a global not in it
## has not been set yet.
static var _global_values: Dictionary = {}


## Sets a global shader parameter, adding it the first time unless the project
## already declares it (Project Settings > Shader Globals).
static func _set_global(param: StringName, type: int, value: Variant) -> void:
	var first := not _global_values.has(param)
	_global_values[param] = value
	if first and not ProjectSettings.has_setting("shader_globals/" + String(param)):
		RenderingServer.global_shader_parameter_add(param, type, value)
		return
	RenderingServer.global_shader_parameter_set(param, value)


func _update_night(elevation: float) -> void:
	var night := _night
	if not _night_known:
		night = elevation < (night_on_deg + night_off_deg) / 2.0
	elif elevation < night_on_deg:
		night = true
	elif elevation > night_off_deg:
		night = false
	if _night_known and night == _night:
		return
	_night = night
	_night_known = true
	night_changed.emit(_night)


func _follow_camera() -> void:
	var at := _camera_position()
	if precipitation != null:
		precipitation.follow(at)
	if dust_particles != null:
		dust_particles.global_position = at


func _watch_for_cut() -> void:
	var cam := camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	if cam == null:
		return
	var at := cam.global_position
	var forward := -cam.global_basis.z
	if _last_camera_position.is_finite():
		var moved := at.distance_to(_last_camera_position) > cut_distance
		var turned := forward.dot(_last_camera_forward) < cos(deg_to_rad(cut_angle_deg))
		if moved or turned:
			camera_cut()
	_last_camera_position = at
	_last_camera_forward = forward


## The volumetric fog's temporal history: off for a few frames after a cut,
## and lighter in thick weather, where a stale history shows most.
func _set_fog_history() -> void:
	var env := environment
	if env == null:
		return
	env.volumetric_fog_temporal_reprojection_enabled = _cut_frames == 0
	env.volumetric_fog_temporal_reprojection_amount = lerpf(0.9, 0.75, _thick_air)


func _camera_position() -> Vector3:
	var cam := camera if camera != null else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	return cam.global_position if cam != null else Vector3.ZERO


func _aim(light: DirectionalLight3D, towards: Vector3) -> void:
	var forward := -towards.normalized()
	var up := Vector3.UP if absf(forward.y) < 0.999 else Vector3.FORWARD
	light.global_basis = Basis.looking_at(forward, up)
