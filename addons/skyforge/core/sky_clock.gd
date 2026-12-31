class_name SkyforgeClock
extends RefCounted
## Where the sun and the moon are at a time. Plain astronomy, no state, so a
## game, its audio and its tests agree. hours counts from midnight of day 0:
## 36.5 is 12:30 on day 1. Directions are unit vectors in Skyforge's local
## space (-Z north, +X east, +Y up).

const _Location := preload("res://addons/skyforge/core/location.gd")


## Days since day 0.
static func day_of(hours: float) -> float:
	return hours / 24.0


## Local solar time, 0 to 24.
static func clock_hours(hours: float) -> float:
	return fposmod(hours, 24.0)


## Day of the year at a time, 1 to 366, counting on through each day (1.5 is
## noon of the first), so the sun's and the moon's declinations and the
## stars' turn with the seasons change smoothly, with no step at midnight.
static func day_of_year(hours: float, location: _Location) -> float:
	var year_days := 365.0 * day_of(hours) / maxf(location.days_per_year, 1.0)
	return fposmod(location.start_day_of_year - 1.0 + year_days, 365.0) + 1.0


## 0 in mid-winter, 1 in mid-summer (for the location's hemisphere).
static func summer(hours: float, location: _Location) -> float:
	var s := (declination(hours, location) / deg_to_rad(23.44) + 1.0) / 2.0
	return s if location.latitude_deg >= 0.0 else 1.0 - s


## The sun's declination in radians.
static func declination(hours: float, location: _Location) -> float:
	return deg_to_rad(23.44) * sin(TAU * (284.0 + day_of_year(hours, location)) / 365.0)


## Unit vector towards a body with this declination and hour angle (radians,
## 0 at local noon, positive in the afternoon).
static func direction(hour_angle: float, decl: float, location: _Location) -> Vector3:
	var lat := deg_to_rad(location.latitude_deg)
	var east := -cos(decl) * sin(hour_angle)
	var north := cos(lat) * sin(decl) - sin(lat) * cos(decl) * cos(hour_angle)
	var up := sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(hour_angle)
	return Vector3(east, up, -north).normalized()


static func sun_direction(hours: float, location: _Location) -> Vector3:
	return direction(deg_to_rad(15.0 * (clock_hours(hours) - 12.0)), declination(hours, location), location)


static func sun_elevation_deg(hours: float, location: _Location) -> float:
	return rad_to_deg(asin(clampf(sun_direction(hours, location).y, -1.0, 1.0)))


static func moon_age(hours: float, location: _Location) -> float:
	return fposmod(location.start_moon_age + day_of(hours), location.lunar_month)


## Lit fraction of the moon's disk, 0 (new) to 1 (full).
static func moon_illumination(hours: float, location: _Location) -> float:
	return (1.0 - cos(TAU * moon_age(hours, location) / location.lunar_month)) / 2.0


## Unit vector towards the moon: it trails the sun by its phase angle, so a full
## moon is opposite the sun. Its declination is the sun's, mirrored and halved,
## a fair stand-in for the real orbit.
static func moon_direction(hours: float, location: _Location) -> Vector3:
	var phase := TAU * moon_age(hours, location) / location.lunar_month
	var sun_angle := deg_to_rad(15.0 * (clock_hours(hours) - 12.0))
	return direction(sun_angle - phase, -declination(hours, location) * 0.5, location)


## 0 at night (sun 12 degrees or more down), 1 in full day (10 degrees up).
static func daylight(hours: float, location: _Location) -> float:
	return smoothstep(-12.0, 10.0, sun_elevation_deg(hours, location))
