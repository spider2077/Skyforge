class_name SkyforgeAtmosphere
extends RefCounted
## The atmosphere on the CPU: the same physically based model as the sky shader
## (render/sky.gdshader), evaluated for a few directions each frame. It gives
## the sun's color through the air, the zenith and horizon sky radiance, and
## so the fog color and the ambient light of the clouds. With both sides using
## one model, the light, the fog and the sky agree at every hour.
##
## Model: a spherical planet with Rayleigh, Mie and ozone layers, single
## scattering plus a small isotropic share for multiple scattering, the
## planet's shadow (twilight), as in Hillaire 2020 without the LUTs.

const PLANET_RADIUS := 6360e3
const ATMOSPHERE_RADIUS := 6460e3
const RAYLEIGH_BETA := Vector3(5.802e-6, 13.558e-6, 33.1e-6)
const RAYLEIGH_HEIGHT := 8000.0
const MIE_SCATTER := 3.996e-6
const MIE_ABSORB := 4.4e-6
const MIE_HEIGHT := 1200.0
const OZONE_BETA := Vector3(0.650e-6, 1.881e-6, 0.085e-6)
const OZONE_CENTRE := 25000.0
const OZONE_WIDTH := 15000.0
## Share of single scattering added back as isotropic multiple scattering.
const MULTI_SCATTER := 0.25
const VIEW_STEPS := 16

## Mie (haze, dust) amount: 1 is a clear day; a desert is often 2 to 4.
var mie_scale := 1.0
var ozone_scale := 1.0
## Camera height above sea level, metres.
var altitude := 800.0


static func _densities(h: float) -> Vector3:
	return Vector3(exp(-h / RAYLEIGH_HEIGHT), exp(-h / MIE_HEIGHT), maxf(0.0, 1.0 - absf(h - OZONE_CENTRE) / OZONE_WIDTH))


func _extinction(d: Vector3) -> Vector3:
	var mie := (MIE_SCATTER + MIE_ABSORB) * mie_scale * d.y
	return RAYLEIGH_BETA * d.x + Vector3(mie, mie, mie) + OZONE_BETA * ozone_scale * d.z


static func _exit_distance(origin: Vector3, dir: Vector3, radius: float) -> float:
	var b := origin.dot(dir)
	var c := origin.dot(origin) - radius * radius
	var disc := b * b - c
	return -1.0 if disc < 0.0 else -b + sqrt(disc)


static func _hit_distance(origin: Vector3, dir: Vector3, radius: float) -> float:
	var b := origin.dot(dir)
	var c := origin.dot(origin) - radius * radius
	var disc := b * b - c
	if disc < 0.0:
		return -1.0
	var t := -b - sqrt(disc)
	return t if t > 0.0 else -1.0


## Soft shadow of the planet: 0 when the sun is behind the earth from point p.
static func _earth_shadow(p: Vector3, sun: Vector3) -> float:
	var b := p.dot(sun)
	if b >= 0.0:
		return 1.0
	var closest := sqrt(maxf(p.length_squared() - b * b, 0.0))
	return smoothstep(PLANET_RADIUS - 3000.0, PLANET_RADIUS + 3000.0, closest)


## Transmittance from point p (planet-centred) towards the sun.
func sun_transmittance_at(p: Vector3, sun: Vector3) -> Vector3:
	var shadow := _earth_shadow(p, sun)
	if shadow <= 0.0:
		return Vector3.ZERO
	var r := p.length()
	var h := r - PLANET_RADIUS
	var mu := p.dot(sun) / r
	var depth_r := 8000.0 * chapman(PLANET_RADIUS / 8000.0, h / 8000.0, mu)
	var depth_m := 1200.0 * chapman(PLANET_RADIUS / 1200.0, h / 1200.0, mu)
	var depth_o := ozone_path(p, sun)
	var depth := RAYLEIGH_BETA * depth_r + Vector3.ONE * ((MIE_SCATTER + MIE_ABSORB) * mie_scale * depth_m) \
			+ OZONE_BETA * ozone_scale * depth_o
	return Vector3(exp(-depth.x), exp(-depth.y), exp(-depth.z)) * shadow


## Length of the ray from p along s inside the sphere of radius r.
static func _inside_sphere(p: Vector3, s: Vector3, r: float) -> float:
	var b := p.dot(s)
	var disc := b * b - (p.length_squared() - r * r)
	if disc <= 0.0:
		return 0.0
	var q := sqrt(disc)
	return maxf(-b + q - maxf(-b - q, 0.0), 0.0)


## The ozone along a ray, in metres of the layer at its peak density: the
## layer from 10 to 40 km as a shell of half that density. Twilight light
## grazes the earth through hundreds of kilometres of it, and loses its orange
## and green: the blue hour. The shader uses the same one.
static func ozone_path(p: Vector3, s: Vector3) -> float:
	return 0.5 * (_inside_sphere(p, s, PLANET_RADIUS + OZONE_CENTRE + OZONE_WIDTH) \
			- _inside_sphere(p, s, PLANET_RADIUS + OZONE_CENTRE - OZONE_WIDTH))


## The Chapman function times exp(-h): the air column along a ray from height
## h (in scale heights; x the planet radius in them) at cos zenith mu,
## relative to the vertical column at sea level (Schueler's approximation).
## The shader uses the same one.
static func chapman(x: float, h: float, mu: float) -> float:
	var c := sqrt(PI * 0.5 * (x + h))
	if mu >= 0.0:
		return c / ((c - 1.0) * mu + 1.0) * exp(-h)
	var x0 := sqrt(1.0 - mu * mu) * (x + h)
	return 2.0 * sqrt(PI * 0.5 * x0) * exp(x - x0) - c / ((c - 1.0) * -mu + 1.0) * exp(-h)


## The sun's light at the camera after the air (1 = no loss): its color.
func sun_transmittance(sun: Vector3) -> Vector3:
	return sun_transmittance_at(Vector3(0.0, PLANET_RADIUS + altitude, 0.0), sun)


## Sky radiance in a direction for a sun of the given illuminance.
func radiance(eye: Vector3, sun: Vector3, illuminance: float) -> Vector3:
	var origin := Vector3(0.0, PLANET_RADIUS + altitude, 0.0)
	var t_max := _exit_distance(origin, eye, ATMOSPHERE_RADIUS)
	var ground := _hit_distance(origin, eye, PLANET_RADIUS)
	if ground > 0.0:
		t_max = ground
	var cos_theta := eye.dot(sun)
	var phase_r := 3.0 / (16.0 * PI) * (1.0 + cos_theta * cos_theta)
	var phase_m := _cornette_shanks(cos_theta, 0.8)
	var depth := Vector3.ZERO
	var light := Vector3.ZERO
	var previous := 0.0
	for i in VIEW_STEPS:
		var f := (i + 1.0) / VIEW_STEPS
		var t := t_max * f * f
		var dt := t - previous
		var mid := previous + dt * 0.5
		previous = t
		var p := origin + eye * mid
		var d := _densities(p.length() - PLANET_RADIUS)
		var ext := _extinction(d)
		depth += ext * (dt * 0.5)
		var view_t := Vector3(exp(-depth.x), exp(-depth.y), exp(-depth.z))
		var sun_t := sun_transmittance_at(p, sun)
		var rayleigh := RAYLEIGH_BETA * d.x
		var mie := MIE_SCATTER * mie_scale * d.y
		var scatter := rayleigh * phase_r + Vector3(mie, mie, mie) * phase_m
		var multiple := (rayleigh + Vector3(mie, mie, mie)) * (MULTI_SCATTER / (4.0 * PI))
		light += view_t * sun_t * (scatter + multiple) * dt
		depth += ext * (dt * 0.5)
	return light * illuminance


static func _cornette_shanks(cos_theta: float, g: float) -> float:
	var g2 := g * g
	return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + cos_theta * cos_theta) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * g * cos_theta, 1.5))


## The mean sky radiance a little above the horizon, all round.
func horizon_radiance(sun: Vector3, illuminance: float) -> Vector3:
	var total := Vector3.ZERO
	for i in 4:
		var angle := TAU * i / 4.0
		total += radiance(Vector3(cos(angle), 0.06, sin(angle)).normalized(), sun, illuminance)
	return total / 4.0
