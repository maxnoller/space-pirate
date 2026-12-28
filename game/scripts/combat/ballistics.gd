class_name Ballistics
extends RefCounted
## Pure aiming math (unit tested).


## Seconds until a round fired now at `speed` meets a target at rel_pos moving with rel_vel
## (both relative to the shooter). Returns -1 if the target cannot be caught.
static func intercept_time(rel_pos: Vector3, rel_vel: Vector3, speed: float) -> float:
	var a := rel_vel.length_squared() - speed * speed
	var b := 2.0 * rel_pos.dot(rel_vel)
	var c := rel_pos.length_squared()
	if absf(a) < 0.001:
		return -c / b if b < 0.0 else -1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return -1.0
	var root := sqrt(disc)
	var t0 := (-b - root) / (2.0 * a)
	var t1 := (-b + root) / (2.0 * a)
	var lo := minf(t0, t1)
	var hi := maxf(t0, t1)
	return lo if lo >= 0.0 else (hi if hi >= 0.0 else -1.0)


## Where to aim, relative to the muzzle, so a round meets the target within `lifetime`
## seconds. The direction is relative to the shooter (rounds inherit its velocity).
## Returns Vector3.INF if there is no such point.
static func lead_offset(rel_pos: Vector3, rel_vel: Vector3, speed: float, lifetime: float) -> Vector3:
	var t := intercept_time(rel_pos, rel_vel, speed)
	return rel_pos + rel_vel * t if t >= 0.0 and t <= lifetime else Vector3.INF
