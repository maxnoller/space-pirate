extends SceneTree
## Headless tests for aim assist and target selection.
## Run from the repo root:
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_aim_assist.gd
## Exit code 0 = all passed.

const DT := 1.0 / 60.0
const LEVELS: Array[AimAssist.Level] = [AimAssist.Level.OFF, AimAssist.Level.LOW, AimAssist.Level.HIGH]
const FAST := 1200.0
const SLOW := 600.0
const LIFETIME := 1.5
## One shot every 10 ticks covers a full lap of the drone in the hit rate test.
const SHOTS := 112

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(12345)
	print("== AimAssist math ==")
	_test_levels()
	_test_bend_curve()
	await _test_directions()
	await _test_invalid_targets()
	await _test_moving_offset_shots()
	print("== TargetTracker ==")
	await _test_tracker()
	print("== Hit rates ==")
	await _test_hit_rates("fast rounds, 1200 m/s", FAST)
	await _test_hit_rates("slow projectile, 600 m/s", SLOW)
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- helpers ---------------------------------------------------------------------------

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
		push_error("FAIL " + label)


func _run_for(seconds: float) -> void:
	for i in int(round(seconds / DT)):
		await physics_frame


func _assist(l: AimAssist.Level) -> AimAssist:
	var assist := AimAssist.new()
	assist.level = l
	return assist


## A body that keeps its velocity (unlike a TargetDrone).
func _spawn_target(pos: Vector3, velocity := Vector3.ZERO) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.gravity_scale = 0.0
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.can_sleep = false
	body.position = pos
	body.linear_velocity = velocity
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	body.add_child(shape)
	var health := Health.new()
	health.name = "Health"
	body.add_child(health)
	body.add_to_group(TargetTracker.GROUP)
	root.add_child(body)
	return body


## `dir` turned by `angle` radians towards a random side.
func _off_by(dir: Vector3, angle: float) -> Vector3:
	var side := dir.cross(Vector3.UP).normalized().rotated(dir, randf() * TAU)
	return dir.rotated(side, angle)


# --- pure math -------------------------------------------------------------------------

func _test_levels() -> void:
	var assist := AimAssist.new()
	_check(assist.level == AimAssist.Level.HIGH, "aim assist starts on HIGH")
	var names := PackedStringArray()
	for i in 4:
		names.append(AimAssist.level_name(assist.level))
		assist.cycle()
	_check(names == PackedStringArray(["HIGH", "OFF", "LOW", "HIGH"]), "cycle() visits every level and wraps")


func _test_bend_curve() -> void:
	for l in LEVELS:
		var full := AimAssist.FULL_ANGLE[l]
		var step := deg_to_rad(0.01)
		var max_bend := 0.0
		var max_jump := 0.0
		var residual_grows := true
		var fades := true
		var prev := 0.0
		for i in range(1, 1000):
			var error := i * step
			var bend := AimAssist.bend_angle(error, l)
			max_bend = maxf(max_bend, bend)
			max_jump = maxf(max_jump, absf(bend - prev))
			residual_grows = residual_grows and (error - bend) >= (error - step - prev) - 1e-9
			fades = fades and (error <= full + step or bend <= prev + 1e-9)
			prev = bend
		var tag := AimAssist.level_name(l)
		_check(max_bend <= full + 1e-9, "%s: never bends more than %.1f deg" % [tag, rad_to_deg(full)])
		_check(max_jump <= step * 1.6, "%s: no jump anywhere across the cone" % tag)
		_check(residual_grows and fades, "%s: worse aim never gives a better shot" % tag)


func _test_directions() -> void:
	var target := _spawn_target(Vector3(0, 0, -600))
	await physics_frame
	var origin := Vector3.ZERO
	var perfect := (target.global_position - origin).normalized()
	for l in LEVELS:
		var assist := _assist(l)
		var tag := AimAssist.level_name(l)
		var inside := _off_by(perfect, deg_to_rad(1.0))
		var out := assist.resolve_direction(origin, inside, Vector3.ZERO, target, FAST, LIFETIME)
		var engaged := assist.is_engaged(origin, inside, Vector3.ZERO, target, FAST, LIFETIME)
		if l == AimAssist.Level.OFF:
			_check(out == inside and not engaged, "OFF: the direction is returned unchanged")
			continue
		_check(out.angle_to(perfect) < 0.0001 and engaged, "%s: 1 deg off is corrected onto the target" % tag)
		var full := AimAssist.FULL_ANGLE[l]
		var cone := AimAssist.CONE_ANGLE[l]
		var fading := _off_by(perfect, (full + cone) * 0.5)
		out = assist.resolve_direction(origin, fading, Vector3.ZERO, target, FAST, LIFETIME)
		var bend := fading.angle_to(out)
		_check(absf(bend - full * 0.5) < 0.0005 and out.is_normalized()
			and absf(out.angle_to(perfect) + bend - fading.angle_to(perfect)) < 0.0005
			and not assist.is_engaged(origin, fading, Vector3.ZERO, target, FAST, LIFETIME),
			"%s: halfway through the fading zone the shot is half bent, straight towards the target" % tag)
		var edge := _off_by(perfect, cone * 0.9999)
		out = assist.resolve_direction(origin, edge, Vector3.ZERO, target, FAST, LIFETIME)
		_check(edge.angle_to(out) < 0.0005, "%s: no snap at the cone edge" % tag)
		var untouched := true
		for degrees: float in [rad_to_deg(cone) + 0.1, 20.0, 90.0, 180.0]:
			var outside := _off_by(perfect, deg_to_rad(degrees))
			untouched = untouched and outside == assist.resolve_direction(
				origin, outside, Vector3.ZERO, target, FAST, LIFETIME)
		_check(untouched, "%s: shots outside the cone are left alone" % tag)
	target.queue_free()
	await physics_frame


func _test_invalid_targets() -> void:
	var assist := _assist(AimAssist.Level.HIGH)
	var dir := _off_by(Vector3.FORWARD, deg_to_rad(1.0))
	var untouched := func(target: RigidBody3D, speed: float) -> bool:
		return assist.resolve_direction(Vector3.ZERO, dir, Vector3.ZERO, target, speed, LIFETIME) == dir \
			and not assist.is_engaged(Vector3.ZERO, dir, Vector3.ZERO, target, speed, LIFETIME)
	_check(untouched.call(null, FAST), "null target: no assist")
	var target := _spawn_target(Vector3(0, 0, -1000))
	await physics_frame
	_check(not untouched.call(target, FAST), "1000 m is within a fast round's reach")
	_check(untouched.call(target, SLOW), "1000 m is out of a slow projectile's reach: no assist")
	target.linear_velocity = Vector3(0, 0, -1300)
	_check(untouched.call(target, FAST), "a target that outruns the round: no assist")
	target.linear_velocity = Vector3.ZERO
	Health.of(target).apply_damage(1000.0)
	_check(untouched.call(target, FAST), "dead target: no assist")
	target.free()
	# A direct call, as ShipWeapon would do with a stale reference.
	_check(assist.resolve_direction(Vector3.ZERO, dir, Vector3.ZERO, target, FAST, LIFETIME) == dir,
		"freed target: no assist")


## Flies the round by hand and measures how close it gets to the target.
func _test_moving_offset_shots() -> void:
	var assist := _assist(AimAssist.Level.HIGH)
	var velocity := Vector3(120, -40, -150)
	var target := _spawn_target(Vector3(60, 30, -500), Vector3(-50, 15, 25))
	await physics_frame
	for speed: float in [SLOW, FAST, 1600.0]:
		var worst := 0.0
		for muzzle: Vector3 in [Vector3(4, -1, -5), Vector3(-4, -1, -5), Vector3(0, -0.6, -6)]:
			var rel_pos := target.global_position - muzzle
			var rel_vel := target.linear_velocity - velocity
			var perfect := Ballistics.lead_offset(rel_pos, rel_vel, speed, LIFETIME).normalized()
			var dir := assist.resolve_direction(muzzle, _off_by(perfect, deg_to_rad(2.5)), velocity, target, speed, LIFETIME)
			var closing := dir * speed - rel_vel
			var t := rel_pos.dot(closing) / closing.length_squared()
			worst = maxf(worst, (rel_pos - closing * t).length())
		_check(worst < 0.1, "moving ship, offset muzzles, %.0f m/s: assisted shot passes %.3f m from the center" % [speed, worst])
	target.free()


# --- target selection ------------------------------------------------------------------

func _test_tracker() -> void:
	var ship := (load("res://scenes/ship/player_ship.tscn") as PackedScene).instantiate() as ShipController
	root.add_child(ship)
	var tracker := TargetTracker.new()
	tracker.ship = ship
	root.add_child(tracker)
	_check(tracker.get_lead_point() == Vector3.INF, "no target: no lead point")
	# `crossing` is further off the nose than `still`, but its lead point is dead ahead.
	var still := _spawn_target(Vector3(20, 0, -600))
	var crossing := _spawn_target(Vector3(-50, 0, -600), Vector3(100, 0, 0))
	await _run_for(2.0 * DT)
	_check(tracker.target == crossing, "locks the target whose lead point is closest to the nose")
	var speed := ship.weapon.stats.muzzle_speed
	_check(tracker.get_lead_point().is_equal_approx(tracker.get_lead_point_for(speed, ship.weapon.stats.lifetime)),
		"get_lead_point() uses the current weapon")
	var fast_lead := tracker.get_lead_point_for(1200.0, 1.5).x
	var slow_lead := tracker.get_lead_point_for(600.0, 1.5).x
	_check(slow_lead > fast_lead + 30.0, "a slower weapon needs more lead")
	_check(tracker.get_lead_point_for(600.0, 0.5) == Vector3.INF, "no lead point beyond the weapon's reach")

	crossing.linear_velocity = Vector3.ZERO
	crossing.global_position = Vector3(-10, 0, -600)  # ~1 deg off the nose
	still.global_position = Vector3(3, 0, -600)
	await _run_for(0.3)
	_check(tracker.target == crossing, "a slightly better target does not steal the lock")
	crossing.global_position = Vector3(-30, 0, -600)  # ~2.9 deg
	await _run_for(0.3)
	_check(tracker.target == still, "a clearly better target takes the lock")

	tracker.cycle_target()
	_check(tracker.target == crossing and tracker.manual_lock, "cycle_target() selects the other target")
	await _run_for(0.5)
	_check(tracker.target == crossing, "a manual lock is kept although another target is closer to the nose")
	tracker.cycle_target()
	_check(tracker.target == still, "cycle_target() wraps around")
	tracker.cycle_target()
	crossing.global_position = Vector3(0, 0, 600)
	await _run_for(0.3)
	_check(tracker.target == still and not tracker.manual_lock, "a manual lock ends when the target is behind the ship")
	still.free()
	_check(tracker.get_lead_point() == Vector3.INF, "freed target: no lead point")
	await _run_for(0.3)
	_check(tracker.target == null, "freed target: lock dropped")
	for node: Node in [crossing, tracker, ship]:
		node.queue_free()
	await physics_frame


# --- physics ---------------------------------------------------------------------------

## Shoots at a patrolling TargetDrone from a drifting muzzle with a fixed aim error in random
## directions, and prints the hit rate per level. Every run covers the same lap.
func _test_hit_rates(label: String, speed: float) -> void:
	var system := ProjectileSystem.new()
	root.add_child(system)
	var stats := WeaponStats.new()
	stats.muzzle_speed = speed
	stats.lifetime = LIFETIME
	var drone := TargetDrone.new()
	drone.orbit_center = Vector3(0, 0, -500)
	drone.orbit_radius = 95.0
	drone.orbit_speed = 32.0
	drone.orbit_tilt = -0.4
	root.add_child(drone)
	drone.health.max_health = 1.0e9
	drone.health.reset()
	var hits := [0]
	drone.health.damaged.connect(func(_amount: float) -> void: hits[0] += 1)

	var errors: Array[float] = [0.0, 0.5, 1.0, 2.0, 3.0, 5.0, 10.0]
	var header := "    %-26s" % label
	for e in errors:
		header += "%8s" % ("%.1f deg" % e)
	print(header)
	var rates: Dictionary[int, PackedFloat32Array] = {}
	for l in LEVELS:
		var assist := _assist(l)
		var row := PackedFloat32Array()
		for e in errors:
			drone._place_on_orbit()
			await physics_frame
			hits[0] = 0
			seed(12345)
			for i in SHOTS:
				_shoot(system, stats, assist, drone, deg_to_rad(e))
				await _run_for(10.0 * DT)
			await _run_for(LIFETIME + 0.1)
			row.append(float(hits[0]) / SHOTS)
		rates[l] = row
		var line := "    %-26s" % AimAssist.level_name(l)
		for r in row:
			line += "%8s" % ("%d%%" % roundi(r * 100.0))
		print(line)
	var off := rates[AimAssist.Level.OFF]
	var low := rates[AimAssist.Level.LOW]
	var high := rates[AimAssist.Level.HIGH]
	_check(off[2] < 0.1, "OFF: 1 deg of aim error misses")
	# Even a perfect aim misses some shots: the lead is linear, but the drone turns.
	var perfect := off[0] - 0.05
	_check(low[2] >= perfect and low[4] < 0.1, "LOW: 1 deg off hits like a perfect aim, 3 deg off misses")
	_check(high[3] >= perfect and high[5] < 0.1, "HIGH: 2 deg off hits like a perfect aim, 5 deg off misses")
	_check(low[6] == 0.0 and high[6] == 0.0, "a clearly bad aim (10 deg) always misses")
	drone.queue_free()
	system.queue_free()
	await physics_frame


func _shoot(system: ProjectileSystem, stats: WeaponStats, assist: AimAssist, drone: TargetDrone, error: float) -> void:
	var muzzle := Vector3(2.0, -1.0, -5.0)
	var velocity := Vector3(30, 10, -60)
	var perfect := Ballistics.lead_offset(drone.global_position - muzzle,
		drone.linear_velocity - velocity, stats.muzzle_speed, stats.lifetime).normalized()
	var dir := assist.resolve_direction(muzzle, _off_by(perfect, error), velocity, drone,
		stats.muzzle_speed, stats.lifetime)
	var spread := deg_to_rad(stats.spread_deg)
	system.spawn(muzzle, _off_by(dir, sqrt(randf()) * spread), velocity, stats, null)
