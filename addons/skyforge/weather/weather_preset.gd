@tool
class_name SkyforgeWeatherPreset
extends Resource
## One kind of weather: how the sky, the air and the ground look and sound in
## it. Every value is 0 to 1 unless it says otherwise. Skyforge blends from one
## preset to the next, so any value may be in between. The built-in presets are
## in SkyforgePresets; make your own as .tres files.

## Name used by set_weather() and the climate's weights.
@export var name: StringName = &"clear"
## How much of the sky is cloud.
@export_range(0.0, 1.0) var cloud_coverage := 0.05
## How thick and dark the clouds are.
@export_range(0.0, 1.0) var cloud_density := 0.3
## 1 is heaped cumulus, 0 is a flat grey layer.
@export_range(0.0, 1.0) var cloud_puff := 1.0
## Wind strength: 0 still, 0.3 a breeze, 0.7 strong, 1 a gale.
@export_range(0.0, 1.0) var wind := 0.15
## How much the wind comes in gusts.
@export_range(0.0, 1.0) var gustiness := 0.3
## Thin haze in the distance.
@export_range(0.0, 1.0) var haze := 0.2
## Ground fog: 1 is about 80 m of sight. Under a clear sky the morning sun
## burns it off as it climbs (Skyforge.fog_burn_off).
@export_range(0.0, 1.0) var fog := 0.0
## Blowing dust and sand: 1 is about 60 m of sight.
@export_range(0.0, 1.0) var dust := 0.0
## Rain, from drizzle to a downpour.
@export_range(0.0, 1.0) var rain := 0.0
## Snowfall.
@export_range(0.0, 1.0) var snow := 0.0
## Hail mixed into the rain.
@export_range(0.0, 1.0) var hail := 0.0
## Lightning: 1 is a strike every 10 to 20 seconds.
@export_range(0.0, 1.0) var lightning := 0.0
## High ice cloud (cirrus) far above the rest: thin streaks and veils.
@export_range(0.0, 1.0) var cirrus := 0.2
## Towering storm clouds (cumulonimbus) with anvils, near or on the horizon:
## 0 none, 1 a sky full of them. Above 0.5 they grow towards supercells, the
## biggest most.
@export_range(0.0, 1.0) var towers := 0.0
## Game hours the weather lasts, at least and at most.
@export var min_hours := 1.0
@export var max_hours := 4.0
## Step on the ladder from clear (0) to severe (5). The climate moves at most
## two steps at a time, so a storm builds through cloud and clears through it.
@export_range(0, 5) var level := 0
## Precipitation of this preset turns to snow below this temperature (Celsius)
## and to rain above it; a preset without precipitation ignores it.
@export var needs_cold := false
## A preset that needs dry ground (dust): not after rain or snow.
@export var needs_dry := false

const FIELDS: Array[StringName] = [&"cloud_coverage", &"cloud_density", &"cloud_puff", &"wind",
		&"gustiness", &"haze", &"fog", &"dust", &"rain", &"snow", &"hail", &"lightning", &"cirrus", &"towers"]


## Copies every weather value of another preset into this one.
func copy_from(other: SkyforgeWeatherPreset) -> void:
	for field in FIELDS:
		set(field, other.get(field))


## Sets this preset's values to a blend of a and b (t 0 is a, 1 is b). Writes
## into this object, so it allocates nothing.
func mix(a: SkyforgeWeatherPreset, b: SkyforgeWeatherPreset, t: float) -> void:
	for field in FIELDS:
		set(field, lerpf(a.get(field), b.get(field), t))


## A dictionary of the weather values, for saving or debugging.
func to_dict() -> Dictionary:
	var values := {"name": String(name)}
	for field in FIELDS:
		values[String(field)] = get(field)
	return values
