class_name SkyforgeWeather
extends RefCounted
## The weather over time: which preset holds, the blend into the next one,
## and what the weather leaves behind (wet ground, snow cover). Plain state
## advanced with advance_to(hours), so it runs the same at any clock speed and
## in tests. Skyforge owns one; reach it as skyforge.weather.

const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")
const _Presets := preload("res://addons/skyforge/weather/presets.gd")
const _Climate := preload("res://addons/skyforge/weather/climate.gd")
const _Clock := preload("res://addons/skyforge/core/sky_clock.gd")
const _Location := preload("res://addons/skyforge/core/location.gd")

## Emitted when a new weather starts blending in (name of the new preset).
signal weather_changed(preset_name: StringName)

## The blended weather now. Read it; it changes every advance_to().
var state: _Preset = _Preset.new()
## Name of the weather blending in or holding.
var current: StringName = &"clear"
## Name of the weather blending out (the same as current once the blend is done).
var previous: StringName = &"clear"
## 0 to 1: how far the blend from previous to current has come.
var blend := 1.0
## Ground wetness, 0 dry to 1 soaked: rises in rain, dries in sun and wind.
var wetness := 0.0
## Snow lying on the ground, 0 none to 1 covered: grows in snowfall, melts above 0 C.
var snow_cover := 0.0
## Temperature now, in Celsius.
var temperature_c := 20.0
## Pick the next weather by chance when the current one runs out.
var automatic := true
## Game hours a change of weather takes to blend.
var transition_hours := 0.35

var climate: _Climate
var location: _Location
var _presets: Dictionary[StringName, _Preset] = {}
var _from: _Preset = _Preset.new()
var _to: _Preset
var _blend_start := 0.0
var _blend_hours := 0.35
var _ends_at := INF
var _last := NAN
var _rng := RandomNumberGenerator.new()


func _init(climate_value: _Climate = null, location_value: _Location = null, seed_value := 0) -> void:
	climate = climate_value if climate_value != null else _Presets.desert()
	location = location_value if location_value != null else _Location.new()
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	for preset in _Presets.make_all():
		_presets[preset.name] = preset
	for preset in climate.presets:
		if preset != null:
			_presets[preset.name] = preset
	_to = _presets[&"clear"]
	state.copy_from(_to)
	_from.copy_from(_to)


## The preset with this name (built-in or the climate's own), or null.
func preset(preset_name: StringName) -> _Preset:
	return _presets.get(preset_name)


## Every preset name this weather knows.
func preset_names() -> Array[StringName]:
	var list: Array[StringName] = []
	list.assign(_presets.keys())
	return list


## Moves the weather on to a game time. A jump back in time or of more than a
## day settles at once (a loaded save, a debug skip).
func advance_to(hours: float) -> void:
	var summer := _Clock.summer(hours, location)
	temperature_c = climate.temperature_c(hours, summer)
	if is_nan(_last) or hours < _last or hours - _last > 24.0:
		var held := _ends_at - (_blend_start if is_nan(_last) else _last)
		_last = hours
		_blend_start = hours
		_ends_at = hours + (held if held > 0.0 and held < INF else _duration(_to))
		blend = 1.0
		previous = current
		state.copy_from(_to)
		return
	var step := hours - _last
	_last = hours
	if automatic and hours >= _ends_at:
		_pick_next(hours, summer)
	blend = 1.0 if _blend_hours <= 0.0 else clampf((hours - _blend_start) / _blend_hours, 0.0, 1.0)
	state.mix(_from, _to, smoothstep(0.0, 1.0, blend))
	if blend >= 1.0:
		previous = current
	_weather_left_behind(step)


## Starts a weather now. transition_hours < 0 uses the default blend time;
## hold_hours < 0 holds it for a random time from the preset's range. Returns
## false for an unknown name.
func set_weather(preset_name: StringName, blend_hours := -1.0, hold_hours := -1.0) -> bool:
	var next: _Preset = _presets.get(preset_name)
	if next == null:
		push_warning("Skyforge: no weather preset \"%s\"" % preset_name)
		return false
	var now := 0.0 if is_nan(_last) else _last
	_from.copy_from(state)
	_to = next
	previous = current
	current = preset_name
	_blend_start = now
	_blend_hours = transition_hours if blend_hours < 0.0 else blend_hours
	blend = 0.0 if _blend_hours > 0.0 else 1.0
	if blend >= 1.0:
		state.copy_from(_to)
	_ends_at = now + _blend_hours + (_duration(next) if hold_hours < 0.0 else hold_hours)
	weather_changed.emit(preset_name)
	return true


## Sets the weather at once, with no blend (tests, screenshots, a loaded save).
func set_weather_now(preset_name: StringName, hold_hours := -1.0) -> bool:
	return set_weather(preset_name, 0.0, hold_hours)


## Game hours until the current weather runs out.
func hours_left() -> float:
	return maxf(0.0, _ends_at - (0.0 if is_nan(_last) else _last))


## The weather as plain data, for a save file.
func to_dict() -> Dictionary:
	return {"current": String(current), "wetness": wetness, "snow_cover": snow_cover,
			"hours_left": hours_left()}


## Restores to_dict() data.
func from_dict(data: Dictionary) -> void:
	var name_value := StringName(str(data.get("current", "clear")))
	if _presets.has(name_value):
		set_weather_now(name_value, float(data.get("hours_left", -1.0)))
	wetness = clampf(float(data.get("wetness", 0.0)), 0.0, 1.0)
	snow_cover = clampf(float(data.get("snow_cover", 0.0)), 0.0, 1.0)


func _pick_next(hours: float, summer: float) -> void:
	var here := _to.level
	var total := 0.0
	var choices: Array[_Preset] = []
	var weights: Array[float] = []
	for candidate: _Preset in _presets.values():
		if absi(candidate.level - here) > 2:
			continue
		var weight := climate.weight_of(candidate, hours, summer, temperature_c, maxf(wetness, snow_cover))
		# Rain turns to snow in the cold: the climate keeps the one that fits.
		if candidate.name == current:
			weight *= 0.6
		if weight > 0.0:
			choices.append(candidate)
			weights.append(weight)
			total += weight
	if choices.is_empty():
		set_weather(&"clear" if _presets.has(&"clear") else current)
		return
	var roll := _rng.randf() * total
	for i in choices.size():
		roll -= weights[i]
		if roll <= 0.0:
			set_weather(choices[i].name)
			return
	set_weather(choices[-1].name)


func _duration(preset_value: _Preset) -> float:
	return _rng.randf_range(preset_value.min_hours, maxf(preset_value.min_hours, preset_value.max_hours))


func _weather_left_behind(step_hours: float) -> void:
	var rain := state.rain + state.hail * 0.5
	if rain > 0.02:
		wetness = minf(1.0, wetness + step_hours * rain * 3.0)
	else:
		var drying := 0.12 + 0.25 * state.wind + 0.3 * clampf((temperature_c - 10.0) / 25.0, 0.0, 1.0)
		wetness = maxf(0.0, wetness - step_hours * drying)
	if state.snow > 0.02 and temperature_c < 2.0:
		snow_cover = minf(1.0, snow_cover + step_hours * state.snow * 0.6)
	elif temperature_c > 0.0:
		snow_cover = maxf(0.0, snow_cover - step_hours * 0.05 * (temperature_c + 1.0) * (1.0 + rain))
