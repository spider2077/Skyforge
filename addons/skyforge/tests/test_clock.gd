extends Node
## The sky clock: at the location's latitude the sun rises in the east about
## 6:00, is high in the south at noon (north of the equator) and sets in the
## west; a full moon is opposite the sun; the seasons follow the year; the sun,
## the moon and the stars turn smoothly across midnight and the year's end.

const _Clock := preload("res://addons/skyforge/core/sky_clock.gd")
const _Location := preload("res://addons/skyforge/core/location.gd")
const _Skyforge := preload("res://addons/skyforge/skyforge.gd")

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

	# Across midnight the sky turns at the clock's rate: a minute apart, the sun,
	# the moon and a star on the celestial equator move some 0.25 degrees. The
	# day of the year used to step at midnight, by a day's turn of the stars
	# (1 degree) and, near an equinox, 0.4 degrees of the sun's declination. A
	# 28-day year makes those steps 13 times larger; begun on day 1, it also
	# wraps the year at its last midnight.
	var sky := _Skyforge.new()
	for setup: Array in [[266, 365.0, 24.0], [266, 28.0, 24.0], [1, 28.0, 24.0 * 28.0]]:
		var at := _Location.new()
		at.start_day_of_year = setup[0]
		at.days_per_year = setup[1]
		sky.location = at
		var before: float = setup[2] - 0.5 / 60.0
		var after: float = setup[2] + 0.5 / 60.0
		var sun := rad_to_deg(_Clock.sun_direction(before, at).angle_to(_Clock.sun_direction(after, at)))
		var moon := rad_to_deg(_Clock.moon_direction(before, at).angle_to(_Clock.moon_direction(after, at)))
		sky.hours = before
		var star := sky._star_frame().transposed() * Vector3.RIGHT
		sky.hours = after
		var stars := rad_to_deg(star.angle_to(sky._star_frame().transposed() * Vector3.RIGHT))
		_expect(sun < 0.3 and moon < 0.3 and stars < 0.3,
				"across midnight (day %d, a %d-day year) the sun turns %.2f, the moon %.2f and the stars %.2f degrees in a minute" % [setup[0], setup[1], sun, moon, stars])
	sky.free()
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
