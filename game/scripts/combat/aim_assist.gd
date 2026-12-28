class_name AimAssist
extends RefCounted
## Bends shots of forward guns towards the point where they meet the target.
## It never steers the ship. Up to the level's full-assist angle a shot is corrected
## completely; from there to the edge of the cone the correction fades smoothly to nothing.

enum Level { OFF, LOW, HIGH }

## Aim error (radians, by Level) that is corrected completely. Also the maximum bend.
const FULL_ANGLE: Array[float] = [0.0, deg_to_rad(1.2), deg_to_rad(3.0)]
## Aim error (radians, by Level) beyond which shots are left alone. At least twice the full
## angle, so the shots do not race across the target when the nose crosses the fading zone.
const CONE_ANGLE: Array[float] = [0.0, deg_to_rad(3.0), deg_to_rad(7.0)]

## HIGH by default: the mouse turns the whole ship, so there is no cursor for fine aiming.
var level: Level = Level.HIGH


static func level_name(l: Level) -> String:
	match l:
		Level.LOW:
			return "LOW"
		Level.HIGH:
			return "HIGH"
	return "OFF"


func cycle() -> void:
	level = ((level + 1) % Level.size()) as Level


## Bend (radians) applied to a shot that is `error` radians off the intercept point.
static func bend_angle(error: float, l: Level) -> float:
	var full := FULL_ANGLE[l]
	if error <= full:
		return error
	var cone := CONE_ANGLE[l]
	return full * (1.0 - smoothstep(full, cone, error)) if error < cone else 0.0


## Normalized direction to fire in, relative to the shooter. `default_dir` is where the gun
## points without assist. Add random spread to the result, not to `default_dir`.
## `target` is a RigidBody3D or null; it is a Variant so that a freed target is safe too.
func resolve_direction(origin: Vector3, default_dir: Vector3, shooter_velocity: Vector3,
		target: Variant, muzzle_speed: float, lifetime: float) -> Vector3:
	var aim := _intercept_direction(origin, shooter_velocity, target, muzzle_speed, lifetime)
	if aim == Vector3.ZERO:
		return default_dir
	var error := default_dir.angle_to(aim)
	var bend := bend_angle(error, level)
	if bend <= 0.0:
		return default_dir
	if bend >= error:
		return aim
	return default_dir.slerp(aim, bend / error).normalized()


## True while the aim error is fully corrected, so the shot goes to the intercept point.
func is_engaged(origin: Vector3, default_dir: Vector3, shooter_velocity: Vector3,
		target: Variant, muzzle_speed: float, lifetime: float) -> bool:
	var aim := _intercept_direction(origin, shooter_velocity, target, muzzle_speed, lifetime)
	return aim != Vector3.ZERO and default_dir.angle_to(aim) <= FULL_ANGLE[level]


## Vector3.ZERO if there is nothing to assist with.
func _intercept_direction(origin: Vector3, shooter_velocity: Vector3, target: Variant,
		muzzle_speed: float, lifetime: float) -> Vector3:
	if level == Level.OFF or not TargetTracker.is_targetable(target):
		return Vector3.ZERO
	var body := target as RigidBody3D
	var offset := Ballistics.lead_offset(body.global_position - origin,
		body.linear_velocity - shooter_velocity, muzzle_speed, lifetime)
	return offset.normalized() if offset.is_finite() else Vector3.ZERO
