extends Node
## The weather machine: presets blend over the transition, the weather changes
## by itself as time goes on, the climate keeps snow out of the heat and dust
## off wet ground, a cold climate brings light, moderate and heavy snow, rain wets the ground and the sun dries it, and the state
## saves and loads.

const _Weather := preload("res://addons/skyforge/weather/weather_machine.gd")
const _Presets := preload("res://addons/skyforge/weather/presets.gd")
const _Location := preload("res://addons/skyforge/core/location.gd")

var _failures: Array = []


func run_test() -> Array:
	var weather := _Weather.new(_Presets.desert(), _Location.new(), 42)
	weather.automatic = false
	weather.advance_to(100.0)
	_expect(weather.current == &"clear" and weather.state.rain == 0.0, "the weather does not start clear")
	var changes: Array = []
	weather.weather_changed.connect(func(n: StringName) -> void: changes.append(n))
	weather.set_weather(&"rain", 1.0)
	weather.advance_to(100.5)
	_expect(weather.state.rain > 0.2 and weather.state.rain < 0.5, "half way into rain the rain is %.2f" % weather.state.rain)
	weather.advance_to(101.2)
	_expect(is_equal_approx(weather.state.rain, _Presets.make(&"rain").rain), "the rain did not reach the preset: %.2f" % weather.state.rain)
	_expect(weather.wetness > 0.3, "an hour of rain left the ground at %.2f" % weather.wetness)
	_expect(changes == [&"rain"], "weather_changed gave %s" % [changes])
	weather.set_weather_now(&"clear")
	weather.advance_to(101.3)
	_expect(weather.state.rain == 0.0, "set_weather_now() did not stop the rain")
	for i in 60:
		weather.advance_to(101.3 + i * 0.5)
	_expect(weather.wetness < 0.05, "the ground did not dry in 30 hours: %.2f" % weather.wetness)
	_expect(not weather.set_weather(&"no_such_weather"), "an unknown preset was accepted")

	# Automatic weather: over a long time it changes, and never breaks the climate.
	var auto := _Weather.new(_Presets.desert(), _Location.new(), 7)
	var seen := {}
	var broken: Array = []
	var hours := 0.0
	auto.advance_to(hours)
	while hours < 24.0 * 120.0:
		hours += 0.25
		auto.advance_to(hours)
		seen[auto.current] = true
		if auto.state.snow > 0.05 and auto.temperature_c > 4.0 and auto.blend >= 1.0:
			broken.append("snow at %.0f C" % auto.temperature_c)
	_expect(seen.size() >= 5, "120 days of desert weather saw only %s" % [seen.keys()])
	_expect(seen.has(&"clear") and seen.has(&"dust_storm"), "the desert never had clear sky or a dust storm: %s" % [seen.keys()])
	_expect(broken.is_empty(), "the climate broke: %s" % [broken.slice(0, 3)])

	# A cold climate: a year brings all three snow strengths, and the
	# heavier the snow, the shorter the view (the preset values rise).
	var cold := _Weather.new(_Presets.cold(), _Location.new(), 3)
	var snows := {}
	hours = 0.0
	cold.advance_to(hours)
	while hours < 24.0 * 365.0:
		hours += 0.5
		cold.advance_to(hours)
		if String(cold.current).ends_with("snow"):
			snows[cold.current] = true
	_expect(snows.size() == 3, "a cold year had only %s" % [snows.keys()])
	_expect(_Presets.make(&"light_snow").snow < _Presets.make(&"snow").snow and _Presets.make(&"snow").snow < _Presets.make(&"heavy_snow").snow, "the snow strengths are out of order")

	var saved := weather.to_dict()
	var loaded := _Weather.new(_Presets.desert(), _Location.new(), 1)
	loaded.from_dict(saved)
	_expect(loaded.current == weather.current, "a loaded weather is %s, saved %s" % [loaded.current, weather.current])
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok and message != "":
		_failures.append(message)
