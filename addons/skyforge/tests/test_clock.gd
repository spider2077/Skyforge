extends Node
## The sky clock: at the location's latitude the sun rises in the east about
## 6:00, is high in the south at noon (north of the equator) and sets in the
## west; a full moon is opposite the sun; the seasons follow the year.

const _Clock := preload("res://addons/skyforge/core/sky_clock.gd")
const _Location := preload("res://addons/skyforge/core/location.gd")

var _failures: Array = []


func run_test() -> Array:
	var here := _Location.new()
	here.latitude_deg = 33.0
	here.start_day_of_year = 266
	var noon := _Clock.sun_direction(12.0, here)
	_expect(noon.y > 0.8 and noon.z > 0.3, "the equinox noon sun is at %s, expected high in the south (+Z)" % noon)
	var morning := _Clock.sun_direction(7.0, here)
	_expect(morning.x > 0.5, "the 7:00 sun is at %s, expected in the east (+X)" % morning)
	var evening := _Clock.sun_direction(17.0, here)
	_expect(evening.x < -0.5, "the 17:00 sun is at %s, expected in the west (-X)" % evening)
	_expect(absf(_Clock.sun_elevation_deg(6.0, here)) < 3.0, "the sun is %.1f deg up at 6:00 on the equinox" % _Clock.sun_elevation_deg(6.0, here))
	_expect(_Clock.sun_elevation_deg(0.0, here) < -40.0, "the midnight sun is not far down")
	here.start_moon_age = here.lunar_month / 2.0
	var full := _Clock.moon_direction(0.0, here)
	_expect(full.y > 0.5, "a full moon at midnight is at %s, expected high" % full)
	_expect(_Clock.moon_illumination(0.0, here) > 0.99, "a full moon is not lit")
	here.start_moon_age = 0.0
	_expect(_Clock.moon_illumination(0.0, here) < 0.01, "a new moon is lit")
	here.start_day_of_year = 172
	var june := _Clock.sun_elevation_deg(12.0, here)
	here.start_day_of_year = 355
	var december := _Clock.sun_elevation_deg(12.0, here)
	_expect(june > 75.0 and december < 37.0, "noon sun %.1f in June and %.1f in December" % [june, december])
	_expect(_Clock.summer(12.0, here) < 0.05, "December is not winter in the north")
	here.latitude_deg = -33.0
	_expect(_Clock.summer(12.0, here) > 0.95, "December is not summer in the south")
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
