@tool
class_name SkyforgeLocation
extends Resource
## Where and when the sky is: the latitude, the day of the year at day 0 and
## the moon's age at day 0. Skyforge's axes: -Z is north, +X is east, +Y is up
## (rotate the Skyforge node to turn north elsewhere).

## Latitude in degrees, north positive. 33 is the American Southwest.
@export_range(-89.0, 89.0, 0.1) var latitude_deg := 33.0
## Day of the year (1 to 365) at day 0. 80 is the March equinox, 172 the June
## solstice, 266 the September equinox, 355 the December solstice.
@export_range(1, 365) var start_day_of_year := 260
## Days a year lasts in game days. 365 is real; a smaller number runs the
## seasons faster.
@export_range(1.0, 3650.0) var days_per_year := 365.0
## Moon age (days since new moon) at day 0. 14.8 is a full moon.
@export_range(0.0, 29.53) var start_moon_age := 11.0
## Days a lunar month lasts.
@export_range(1.0, 100.0) var lunar_month := 29.53
