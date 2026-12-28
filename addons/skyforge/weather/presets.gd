class_name SkyforgePresets
extends RefCounted
## The built-in weather presets and climates. Each call makes new objects, so
## change them freely.

const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")
const _Climate := preload("res://addons/skyforge/weather/climate.gd")

## name: [coverage, density, puff, wind, gustiness, haze, fog, dust, rain, snow,
## hail, lightning, cirrus, towers, min_hours, max_hours, level, needs_cold, needs_dry]
const TABLE := {
	&"clear":        [0.04, 0.30, 1.0, 0.15, 0.30, 0.20, 0.00, 0.0, 0.0, 0.0, 0.00, 0.0, 0.30, 0.00, 3.0, 10.0, 0, false, false],
	&"fair":         [0.32, 0.45, 1.0, 0.25, 0.35, 0.20, 0.00, 0.0, 0.0, 0.0, 0.00, 0.0, 0.45, 0.25, 2.0, 6.0, 1, false, false],
	&"windy":        [0.22, 0.40, 0.9, 0.72, 0.85, 0.35, 0.00, 0.12, 0.0, 0.0, 0.00, 0.0, 0.65, 0.00, 1.0, 4.0, 1, false, false],
	# Ground fog forms on clear, still nights: the sky above it is clear, and
	# the morning sun shines into it.
	&"fog":          [0.10, 0.60, 0.1, 0.04, 0.10, 0.50, 1.00, 0.0, 0.0, 0.0, 0.00, 0.0, 0.10, 0.00, 1.0, 3.0, 1, false, false],
	&"cloudy":       [0.62, 0.62, 0.8, 0.35, 0.45, 0.30, 0.00, 0.0, 0.0, 0.0, 0.00, 0.0, 0.40, 0.45, 1.0, 4.0, 2, false, false],
	&"dust_storm":   [0.30, 0.50, 0.6, 0.95, 0.95, 0.60, 0.00, 1.0, 0.0, 0.0, 0.00, 0.0, 0.15, 0.25, 0.6, 2.0, 2, false, true],
	&"overcast":     [0.96, 0.82, 0.2, 0.30, 0.40, 0.45, 0.15, 0.0, 0.0, 0.0, 0.00, 0.0, 0.50, 0.20, 2.0, 6.0, 3, false, false],
	&"rain":         [1.00, 0.90, 0.3, 0.45, 0.55, 0.50, 0.25, 0.0, 0.7, 0.0, 0.00, 0.0, 0.30, 0.40, 0.5, 3.0, 4, false, false],
	# Snow in three strengths, by visibility as weather reports class it:
	# light (over 1 km), moderate (0.5 to 1 km) and heavy (under 0.5 km, with
	# wind a blizzard).
	&"light_snow":   [0.98, 0.62, 0.2, 0.18, 0.30, 0.40, 0.10, 0.0, 0.0, 0.3, 0.00, 0.0, 0.25, 0.00, 1.0, 6.0, 3, true, false],
	&"snow":         [1.00, 0.78, 0.2, 0.30, 0.45, 0.50, 0.30, 0.0, 0.0, 0.6, 0.00, 0.0, 0.30, 0.00, 1.0, 5.0, 4, true, false],
	&"heavy_snow":   [1.00, 0.86, 0.2, 0.62, 0.75, 0.60, 0.45, 0.0, 0.0, 1.0, 0.00, 0.0, 0.00, 0.00, 0.5, 3.0, 5, true, false],
	&"thunderstorm": [1.00, 1.00, 0.9, 0.78, 0.95, 0.55, 0.20, 0.0, 1.0, 0.0, 0.15, 1.0, 0.50, 1.00, 0.5, 1.5, 5, false, false],
}


## Every built-in preset name.
static func names() -> Array[StringName]:
	var list: Array[StringName] = []
	list.assign(TABLE.keys())
	return list


## A new copy of a built-in preset, or null for an unknown name.
static func make(preset_name: StringName) -> _Preset:
	if not TABLE.has(preset_name):
		return null
	var row: Array = TABLE[preset_name]
	var preset := _Preset.new()
	preset.name = preset_name
	for i in _Preset.FIELDS.size():
		preset.set(_Preset.FIELDS[i], row[i])
	preset.min_hours = row[14]
	preset.max_hours = row[15]
	preset.level = row[16]
	preset.needs_cold = row[17]
	preset.needs_dry = row[18]
	return preset


## Every built-in preset, new copies.
static func make_all() -> Array[_Preset]:
	var list: Array[_Preset] = []
	for preset_name: StringName in TABLE:
		list.append(make(preset_name))
	return list


## A hot desert with rare winter snow and summer afternoon thunderstorms (the
## North American monsoon), dust storms and windy days.
static func desert() -> _Climate:
	var climate := _Climate.new()
	climate.name = &"desert"
	climate.winter_mean_c = 11.0
	climate.summer_mean_c = 32.0
	climate.daily_swing_c = 17.0
	climate.weights = {&"clear": 10.0, &"fair": 5.0, &"windy": 2.5, &"fog": 0.25, &"cloudy": 2.0,
			&"dust_storm": 0.8, &"overcast": 0.7, &"rain": 0.6, &"light_snow": 0.3, &"snow": 0.25,
			&"heavy_snow": 0.08, &"thunderstorm": 0.5}
	climate.summer_afternoon_storms = 4.0
	climate.morning_fog = 2.0
	return climate


## A mild, wetter climate with all four seasons.
static func temperate() -> _Climate:
	var climate := _Climate.new()
	climate.name = &"temperate"
	climate.winter_mean_c = 2.0
	climate.summer_mean_c = 21.0
	climate.daily_swing_c = 9.0
	climate.weights = {&"clear": 4.0, &"fair": 5.0, &"windy": 2.0, &"fog": 1.5, &"cloudy": 5.0,
			&"dust_storm": 0.0, &"overcast": 4.0, &"rain": 3.5, &"light_snow": 1.6, &"snow": 1.5,
			&"heavy_snow": 0.6, &"thunderstorm": 0.8}
	climate.summer_afternoon_storms = 2.0
	climate.morning_fog = 3.0
	return climate


## A cold climate (mountains, the far north, a long winter): snow much of the
## year in all three strengths, cool fair summers with some rain and storms.
static func cold() -> _Climate:
	var climate := _Climate.new()
	climate.name = &"cold"
	climate.winter_mean_c = -9.0
	climate.summer_mean_c = 13.0
	climate.daily_swing_c = 8.0
	climate.weights = {&"clear": 3.0, &"fair": 3.5, &"windy": 2.0, &"fog": 1.5, &"cloudy": 4.0,
			&"dust_storm": 0.0, &"overcast": 4.0, &"rain": 2.0, &"light_snow": 3.5, &"snow": 3.0,
			&"heavy_snow": 1.5, &"thunderstorm": 0.3}
	climate.summer_afternoon_storms = 1.5
	climate.morning_fog = 2.0
	return climate
