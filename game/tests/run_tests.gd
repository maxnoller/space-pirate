extends SceneTree
## Headless sanity tests for the flight model (pure math + the real ShipController in physics).
## Run from the repo root:
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/run_tests.gd
## Exit code 0 = all passed.

const DT := 1.0 / 60.0

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameInput.register_defaults()
	print("== FlightModel math ==")
	_test_math_forward_convergence()
	_test_math_drift_cancel()
	_test_math_rotation_damping()
	_test_math_limits()
	print("== ShipController in physics ==")
	await _test_ship_markers(false)
	await _test_ship_markers(true)
	await _test_ship_fa_throttle()
	await _test_ship_fa_off_inertia()
	await _test_ship_rotation()
	await _test_ship_boost()
	await _test_ship_full_stop()
	await _test_ship_collision()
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


func _stats() -> ShipStats:
	return load("res://resources/ships/marlin_stats.tres") as ShipStats


## Integrates FA with the pure math until |v - target| < tol. Returns seconds or -1.
func _simulate_linear(stats: ShipStats, v0: Vector3, target: Vector3, tol: float, timeout: float) -> float:
	var v := v0
	var pos := FlightModel.accel_limits_positive(stats)
	var neg := FlightModel.accel_limits_negative(stats)
	var t := 0.0
	while t < timeout:
		var a := FlightModel.assist_linear_accel(v, target, stats.fa_linear_response, pos, neg, DT)
		v += a * DT
		t += DT
		if v.distance_to(target) < tol:
			return t
	return -1.0


func _spawn_ship(force_placeholder: bool = false) -> ShipController:
	var scene := load("res://scenes/ship/player_ship.tscn") as PackedScene
	var ship := scene.instantiate() as ShipController
	(ship.get_node("Model") as ShipModel).force_placeholder = force_placeholder
	root.add_child(ship)
	await physics_frame
	return ship


## Steps physics until cond() is true. Returns elapsed seconds or -1 on timeout.
func _run_until(cond: Callable, timeout: float) -> float:
	var t := 0.0
	while t < timeout:
		await physics_frame
		t += DT
		if cond.call():
			return t
	return -1.0


func _run_for(seconds: float) -> void:
	var frames := int(round(seconds / DT))
	for i in frames:
		await physics_frame


# --- pure math -------------------------------------------------------------------------

func _test_math_forward_convergence() -> void:
	var s := _stats()
	var t := _simulate_linear(s, Vector3.ZERO, Vector3(0, 0, -s.max_speed_forward), 0.5, 20.0)
	var ideal := s.max_speed_forward / (s.thrust_forward / s.mass_kg)
	print("    0 -> %.0f m/s in %.2f s (thrust-limited ideal %.2f s)" % [s.max_speed_forward, t, ideal])
	_check(t > 0.0 and t < ideal + 2.0, "FA converges 0 -> max forward speed within ideal + 2 s")


func _test_math_drift_cancel() -> void:
	var s := _stats()
	var t := _simulate_linear(s, Vector3(60, -30, -150), Vector3(0, 0, -150), 0.2, 10.0)
	print("    drift (60, -30) m/s cancelled in %.2f s" % t)
	_check(t > 0.0 and t < 5.0, "FA cancels lateral/vertical drift within 5 s")


func _test_math_rotation_damping() -> void:
	var s := _stats()
	var w := Vector3(2.0, -1.5, 4.0)
	var alpha_max := s.rotation_accel_rad()
	var t := 0.0
	while t < 5.0 and w.length() > 0.005:
		w += FlightModel.assist_angular_accel(w, Vector3.ZERO, s.fa_angular_response, alpha_max, DT) * DT
		t += DT
	print("    spin damped in %.2f s" % t)
	_check(w.length() <= 0.005 and t < 1.5, "FA damps rotation to zero within 1.5 s")


func _test_math_limits() -> void:
	var s := _stats()
	var pos := FlightModel.accel_limits_positive(s)
	var neg := FlightModel.accel_limits_negative(s)
	var a := FlightModel.assist_linear_accel(Vector3(500, -500, 500), Vector3.ZERO, s.fa_linear_response, pos, neg, DT)
	var ok := is_equal_approx(a.x, -neg.x) and is_equal_approx(a.y, pos.y) and is_equal_approx(a.z, -neg.z)
	_check(ok, "assist acceleration saturates at per-axis thruster limits")
	var no_overshoot := FlightModel.assist_linear_accel(Vector3(0, 0, -100.0), Vector3(0, 0, -100.2), s.fa_linear_response, pos, neg, DT)
	_check(absf(no_overshoot.z * DT) <= 0.2 + 1e-5, "assist never overshoots the target in one step")
	_check(is_equal_approx(FlightModel.speed_to_throttle(s, FlightModel.throttle_to_speed(s, -0.4)), -0.4),
		"throttle <-> speed round trip")


# --- physics ---------------------------------------------------------------------------

func _test_ship_markers(force_placeholder: bool) -> void:
	var ship := await _spawn_ship(force_placeholder)
	var m := ship.model
	var label := "placeholder" if force_placeholder else ("glb" if not m.is_placeholder else "placeholder (no glb)")
	_check(m != null and m.cockpit_eye != null and m.thruster_main != null and m.gun_muzzle != null,
		"[%s] model exposes Cockpit_Eye / Thruster_Main / Gun_Muzzle" % label)
	var eye := m.marker_local_position(m.cockpit_eye)
	var muzzle := m.marker_local_position(m.gun_muzzle)
	var thruster := m.marker_local_position(m.thruster_main)
	var aabb := m.compute_local_aabb()
	print("    [%s] size %.2f x %.2f x %.2f, eye %s, muzzle %s, thruster %s" % [label, aabb.size.x, aabb.size.y, aabb.size.z, eye, muzzle, thruster])
	_check(muzzle.z < thruster.z and muzzle.z < 0.0, "[%s] nose (Gun_Muzzle) points to -Z" % label)
	_check(aabb.size.z > 8.0 and aabb.size.z < 13.0, "[%s] length is ~10 m" % label)
	_check(eye.y > 0.0 and eye.z < 0.0 and aabb.grow(0.05).has_point(eye), "[%s] Cockpit_Eye is up front, inside the hull bounds" % label)
	_check(m.canopy != null, "[%s] has a Canopy node" % label)
	ship.queue_free()
	await physics_frame


func _test_ship_fa_throttle() -> void:
	var ship := await _spawn_ship()
	ship.set_throttle(0.5)
	var target := ship.stats.max_speed_forward * 0.5
	var t := await _run_until(func() -> bool: return absf(ship.get_forward_speed() - target) < 0.5, 10.0)
	print("    throttle 50%% -> %.1f m/s after %.2f s" % [ship.get_forward_speed(), t])
	_check(t > 0.0 and t < 6.0, "FA on: throttle 50% reaches 110 m/s within 6 s")
	await _run_for(1.0)
	_check(absf(ship.get_forward_speed() - target) < 0.5 and ship.get_local_velocity().length() - target < 0.5,
		"FA on: speed holds steady with no drift")
	ship.queue_free()
	await physics_frame


func _test_ship_fa_off_inertia() -> void:
	var ship := await _spawn_ship()
	ship.set_throttle(0.5)
	await _run_for(5.0)
	ship.set_flight_assist(false)
	ship.command.translation = Vector3(1, 0, 0)
	await _run_for(1.0)
	ship.command.translation = Vector3.ZERO
	var lateral := ship.get_local_velocity().x
	await _run_for(2.0)
	var v := ship.get_local_velocity()
	print("    FA off: lateral %.2f -> %.2f m/s after 2 s coasting, forward %.1f" % [lateral, v.x, -v.z])
	_check(lateral > 10.0 and absf(v.x - lateral) < 0.05, "FA off: lateral drift persists (pure inertia)")
	_check(absf(-v.z - 110.0) < 1.0, "FA off: forward speed persists without throttle hold")
	ship.set_flight_assist(true)
	var t := await _run_until(func() -> bool: return absf(ship.get_local_velocity().x) < 0.2, 6.0)
	print("    FA back on: drift cancelled in %.2f s, throttle picked up at %.0f%%" % [t, ship.throttle * 100.0])
	_check(t > 0.0 and t < 3.0, "FA on again: drift cancelled within 3 s")
	_check(absf(ship.get_forward_speed() - 110.0) < 2.0, "FA on again: keeps current forward speed (no braking)")
	ship.queue_free()
	await physics_frame


func _test_ship_rotation() -> void:
	var ship := await _spawn_ship()
	ship.command.rotation = Vector3(0, 1, 0)  # yaw right
	var t := await _run_until(func() -> bool:
		return absf(ship.angular_velocity.y + ship.stats.max_rotation_rate_rad().y) < 0.02, 2.0)
	print("    FA on: full yaw rate reached in %.2f s" % t)
	_check(t > 0.0 and t < 0.8, "FA on: reaches max yaw rate within 0.8 s (snappy)")
	_check(ship.angular_velocity.y < 0.0, "yaw right command turns toward +X (right)")
	ship.command.rotation = Vector3.ZERO
	t = await _run_until(func() -> bool: return ship.angular_velocity.length() < 0.01, 2.0)
	print("    FA on: rotation stopped in %.2f s" % t)
	_check(t > 0.0 and t < 0.8, "FA on: rotation damped when stick released")
	ship.set_flight_assist(false)
	ship.command.rotation = Vector3(1, 0, 0)
	await _run_for(0.3)
	ship.command.rotation = Vector3.ZERO
	var w0 := ship.angular_velocity.length()
	await _run_for(1.0)
	print("    FA off: spin %.3f -> %.3f rad/s after 1 s" % [w0, ship.angular_velocity.length()])
	_check(w0 > 0.5 and absf(ship.angular_velocity.length() - w0) < 0.01, "FA off: spin persists")
	ship.queue_free()
	await physics_frame


func _test_ship_boost() -> void:
	var ship := await _spawn_ship()
	ship.set_throttle(1.0)
	await _run_for(9.0)
	var before := ship.get_forward_speed()
	ship.command.boost = true
	await _run_for(3.0)
	var boosted := ship.get_forward_speed()
	var energy := ship.boost_energy
	print("    boost: %.0f -> %.0f m/s, energy %.0f" % [before, boosted, energy])
	_check(before > 215.0 and boosted > before + 80.0, "boost raises speed well above normal max")
	_check(energy < ship.stats.boost_energy_max - 60.0, "boost drains energy")
	ship.command.boost = false
	var t := await _run_until(func() -> bool: return ship.get_forward_speed() < ship.stats.max_speed_forward + 1.0, 15.0)
	print("    boost decay back to %.0f m/s in %.2f s" % [ship.stats.max_speed_forward, t])
	_check(t > 0.0, "after boost, FA settles back to the throttle speed")
	await _run_for(4.0)
	_check(ship.boost_energy > energy, "boost energy regenerates")
	ship.queue_free()
	await physics_frame


func _test_ship_full_stop() -> void:
	var ship := await _spawn_ship()
	ship.set_throttle(1.0)
	await _run_for(4.0)
	ship.set_flight_assist(false)
	ship.request_full_stop()
	var t := await _run_until(func() -> bool: return ship.get_speed() < 0.3, 15.0)
	print("    full stop from %.0f m/s (FA off) in %.2f s" % [ship.stats.max_speed_forward, t])
	_check(t > 0.0, "full stop kills velocity even with FA off")
	ship.queue_free()
	await physics_frame


func _test_ship_collision() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 60, 4)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -150)
	root.add_child(wall)
	var ship := await _spawn_ship()
	ship.set_throttle(1.0)
	ship.command.boost = true
	await _run_for(4.0)
	print("    collision: ship z = %.1f (wall front face at z = -148)" % ship.global_position.z)
	_check(ship.global_position.z > -148.0, "ship does not pass through a static obstacle at speed")
	ship.queue_free()
	wall.queue_free()
	await physics_frame
