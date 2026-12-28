class_name ShipCommand
extends RefCounted
## Pilot intent for one physics step. Written by the player input (or an AI/autopilot),
## read by ShipController. All values are normalized to -1..1.

## x = strafe right, y = up, z = forward (W/S axis; drives the throttle when FA is on).
var translation := Vector3.ZERO
## x = pitch up, y = yaw right, z = roll right.
var rotation := Vector3.ZERO
var boost := false
var fire := false
## Heavy weapon: hold to charge, release to fire.
var fire_secondary := false


func reset() -> void:
	translation = Vector3.ZERO
	rotation = Vector3.ZERO
	boost = false
	fire = false
	fire_secondary = false
