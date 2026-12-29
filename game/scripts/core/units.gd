class_name Units
extends RefCounted
## Turns metres and metres per second into the units the player chose (gameplay/units).

const SYSTEMS := {
	&"metric": {speed = 1.0, speed_unit = "m/s", near = 1.0, near_unit = "m", far = 0.001, far_unit = "km"},
	&"road": {speed = 3.6, speed_unit = "km/h", near = 1.0, near_unit = "m", far = 0.001, far_unit = "km"},
	&"imperial": {speed = 2.236936, speed_unit = "mph", near = 3.28084, near_unit = "ft", far = 0.000621371, far_unit = "mi"},
}

## Set by Settings.
static var system: StringName = &"metric"


static func speed_value(metres_per_second: float) -> float:
	return metres_per_second * SYSTEMS[system].speed


static func speed_unit() -> String:
	return SYSTEMS[system].speed_unit


static func speed(metres_per_second: float) -> String:
	return "%d %s" % [roundi(speed_value(metres_per_second)), speed_unit()]


## "850 m", "12.4 km"
static func distance(metres: float) -> String:
	var s: Dictionary = SYSTEMS[system]
	if absf(metres) < 5000.0:
		return "%d %s" % [roundi(metres * s.near), s.near_unit]
	return "%.1f %s" % [metres * s.far, s.far_unit]
