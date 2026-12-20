class_name FlightModel
extends RefCounted
## Pure flight math (no scene access) so it can be unit tested headless.
## Local ship frame: +X right, +Y up, -Z forward. Accelerations in m/s², rates in rad/s.


## Max acceleration available along +X (right), +Y (up) and +Z (backward, retro thrusters).
static func accel_limits_positive(stats: ShipStats) -> Vector3:
	return Vector3(stats.thrust_lateral, stats.thrust_up, stats.thrust_reverse) / stats.mass_kg


## Max acceleration magnitude along -X (left), -Y (down) and -Z (forward, main engine).
static func accel_limits_negative(stats: ShipStats, boost_multiplier: float = 1.0) -> Vector3:
	return Vector3(stats.thrust_lateral, stats.thrust_down, stats.thrust_forward * boost_multiplier) / stats.mass_kg


static func clamp_per_axis(v: Vector3, positive: Vector3, negative: Vector3) -> Vector3:
	return Vector3(
		clampf(v.x, -negative.x, positive.x),
		clampf(v.y, -negative.y, positive.y),
		clampf(v.z, -negative.z, positive.z))


## Flight assist: thruster acceleration that drives `current` velocity toward `target`.
## Proportional controller with time constant `response`, saturated per axis by the
## available thrust, so large errors are removed at full thrust and the final approach
## is a smooth exponential without overshoot.
static func assist_linear_accel(current: Vector3, target: Vector3, response: float,
		positive: Vector3, negative: Vector3, dt: float) -> Vector3:
	var desired := (target - current) / maxf(response, dt)
	return clamp_per_axis(desired, positive, negative)


## Same controller for angular velocity (symmetric limits).
static func assist_angular_accel(current: Vector3, target: Vector3, response: float,
		max_accel: Vector3, dt: float) -> Vector3:
	var desired := (target - current) / maxf(response, dt)
	return clamp_per_axis(desired, max_accel, max_accel)


## FA off: raw thruster output. `input_local` is per local axis in -1..1.
static func raw_thrust_accel(input_local: Vector3, positive: Vector3, negative: Vector3) -> Vector3:
	return Vector3(
		input_local.x * (positive.x if input_local.x > 0.0 else negative.x),
		input_local.y * (positive.y if input_local.y > 0.0 else negative.y),
		input_local.z * (positive.z if input_local.z > 0.0 else negative.z))


## Velocity (local) that FA tries to hold: strafe/vertical inputs are direct, forward comes
## from the throttle (or boost).
static func target_local_velocity(stats: ShipStats, translation_cmd: Vector3, forward_speed: float) -> Vector3:
	return Vector3(
		translation_cmd.x * stats.max_speed_lateral,
		translation_cmd.y * stats.max_speed_vertical,
		-forward_speed)


static func throttle_to_speed(stats: ShipStats, throttle: float) -> float:
	return throttle * (stats.max_speed_forward if throttle >= 0.0 else stats.max_speed_reverse)


static func speed_to_throttle(stats: ShipStats, forward_speed: float) -> float:
	if forward_speed >= 0.0:
		return clampf(forward_speed / stats.max_speed_forward, 0.0, 1.0)
	return clampf(forward_speed / stats.max_speed_reverse, -1.0, 0.0)


## ShipCommand.rotation (pitch up, yaw right, roll right) -> local angular axes.
## Positive rotation about +X pitches the nose up, about +Y yaws left, about +Z rolls left.
static func command_to_local_rotation(rotation_cmd: Vector3) -> Vector3:
	return Vector3(rotation_cmd.x, -rotation_cmd.y, -rotation_cmd.z)
