extends Node
## The sky model: the noon sun is near white and strong, the setting sun red
## and weak, gone below the horizon; the noon zenith is blue, the horizon
## brighter and paler; more haze makes the sky whiter.

const _Atmosphere := preload("res://addons/skyforge/core/atmosphere_model.gd")

var _failures: Array = []


func run_test() -> Array:
	var air := _Atmosphere.new()
	var noon := air.sun_transmittance(Vector3.UP)
	_expect(noon.x > 0.8 and noon.z > 0.6, "the noon sun is %s, expected near white" % noon)
	var low := air.sun_transmittance(Vector3(0.0, sin(deg_to_rad(2.0)), -cos(deg_to_rad(2.0))))
	_expect(low.x > low.y and low.y > low.z and low.z < 0.2, "the setting sun is %s, expected red" % low)
	_expect(air.sun_transmittance(Vector3(0.0, -0.2, -0.98).normalized()).length() < 0.001, "the sun shines below the horizon")
	var zenith := air.radiance(Vector3.UP, Vector3(0.3, 0.9, 0.1).normalized(), 30.0)
	_expect(zenith.z > zenith.x * 1.8, "the noon zenith %s is not blue" % zenith)
	var horizon := air.horizon_radiance(Vector3(0.3, 0.9, 0.1).normalized(), 30.0)
	_expect(horizon.length() > zenith.length() and horizon.x / horizon.z > zenith.x / zenith.z,
			"the horizon %s is not brighter and paler than the zenith %s" % [horizon, zenith])
	air.mie_scale = 8.0
	var hazy := air.horizon_radiance(Vector3(0.3, 0.9, 0.1).normalized(), 30.0)
	_expect(hazy.x / hazy.z > horizon.x / horizon.z, "haze does not whiten the horizon")
	var night := air.radiance(Vector3.UP, Vector3(0.0, -0.5, -0.86).normalized(), 30.0)
	_expect(night.length() < zenith.length() * 0.01, "the sky is bright with the sun 30 degrees down: %s" % night)
	return _failures


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
