@tool
class_name SkyforgeClimate
extends Resource
## How often each weather comes, and how warm it is. The weather machine picks
## the next weather from weights, shaped by the season, the hour and the
## temperature. Built-in climates: SkyforgePresets.desert(), .temperate()
## and .cold().

const _Preset := preload("res://addons/skyforge/weather/weather_preset.gd")

@export var name: StringName = &"custom"
## Mean temperature (Celsius) of a winter day and of a summer day.
@export var winter_mean_c := 10.0
@export var summer_mean_c := 25.0
## Difference between the warmest hour (15:00) and the coldest (sunrise).
@export var daily_swing_c := 12.0
## Weight of each preset name: how often it comes, relative to the others. A
## name missing or at 0 never comes on its own.
@export var weights: Dictionary = {}
## Thunderstorms and rain are this many times likelier on summer afternoons.
@export var summer_afternoon_storms := 1.0
## Fog is this many times likelier from 3:00 to 9:00.
@export var morning_fog := 1.0
## Custom presets; any name not here comes from SkyforgePresets.
@export var presets: Array[_Preset] = []


## The temperature in Celsius at a game time.
func temperature_c(hours: float, summer: float) -> float:
	var mean := lerpf(winter_mean_c, summer_mean_c, summer)
	var clock := fposmod(hours, 24.0)
	# Warmest at 15:00, coldest about 5:00.
	var daily := cos(TAU * (clock - 15.0) / 24.0)
	return mean + daily * daily_swing_c / 2.0


## The weight of a preset at a time, with the season, hour and temperature.
func weight_of(preset: _Preset, hours: float, summer: float, temperature: float, wet: float) -> float:
	var weight := float(weights.get(preset.name, 0.0))
	if weight <= 0.0:
		return 0.0
	var clock := fposmod(hours, 24.0)
	var afternoon := smoothstep(11.0, 14.0, clock) * (1.0 - smoothstep(19.0, 22.0, clock))
	if preset.rain > 0.0 or preset.lightning > 0.0:
		weight *= lerpf(1.0, summer_afternoon_storms, afternoon * summer)
	if preset.fog > 0.5:
		weight *= morning_fog if clock >= 3.0 and clock < 9.0 else 0.3
	if preset.needs_cold and temperature > 2.0:
		return 0.0
	if (preset.rain > 0.0 or preset.hail > 0.0) and temperature < 1.0:
		return 0.0
	if preset.needs_dry and wet > 0.15:
		return 0.0
	return weight
