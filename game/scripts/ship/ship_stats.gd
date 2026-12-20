class_name ShipStats
extends Resource
## Tunable flight characteristics of one ship class (saved as a .tres per ship).
## Thrust in newtons, speeds in m/s, rotation in degrees. Local frame: -Z forward.

@export var display_name: String = "Unnamed"

@export_group("Mass")
@export var mass_kg: float = 14000.0

@export_group("Thrust (N)")
## Main engine, pushes the ship forward (-Z).
@export var thrust_forward: float = 420000.0
## Retro thrusters (+Z).
@export var thrust_reverse: float = 280000.0
## Left/right strafe thrusters.
@export var thrust_lateral: float = 238000.0
@export var thrust_up: float = 266000.0
@export var thrust_down: float = 210000.0

@export_group("Speed limits (m/s)")
## Flight-assist speed limits per axis (FA off ignores them).
@export var max_speed_forward: float = 220.0
@export var max_speed_reverse: float = 70.0
@export var max_speed_lateral: float = 80.0
@export var max_speed_vertical: float = 80.0
## Hard cap in every mode so the simulation stays sane with FA off.
@export var max_speed_absolute: float = 700.0

@export_group("Rotation")
## Max turn rate (pitch, yaw, roll) in deg/s.
@export var max_rotation_rate_deg: Vector3 = Vector3(90.0, 65.0, 190.0)
## Angular acceleration (pitch, yaw, roll) in deg/s².
@export var rotation_accel_deg: Vector3 = Vector3(300.0, 220.0, 650.0)

@export_group("Flight assist")
## Time constant (s) with which FA removes velocity error once thrust is no longer saturated.
@export var fa_linear_response: float = 0.3
## Time constant (s) of the rotation damper.
@export var fa_angular_response: float = 0.08

@export_group("Boost")
@export var boost_thrust_multiplier: float = 2.2
@export var boost_max_speed: float = 400.0
@export var boost_energy_max: float = 100.0
@export var boost_drain_per_second: float = 25.0
@export var boost_regen_per_second: float = 12.0
## Seconds after boosting before energy starts to regenerate.
@export var boost_regen_delay: float = 1.5
## After the tank ran dry, boost re-arms only once this much energy is back.
@export var boost_min_to_start: float = 15.0

@export_group("Throttle")
## Throttle change per second (full range = 1.0) while W/S is held.
@export var throttle_rate: float = 0.75


func max_rotation_rate_rad() -> Vector3:
	return max_rotation_rate_deg * (PI / 180.0)


func rotation_accel_rad() -> Vector3:
	return rotation_accel_deg * (PI / 180.0)
