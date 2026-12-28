class_name CaptureDirector
extends Node
## Verification mode: `godot --path game -- --capture=<dir>`.
## Flies a short scripted sequence (thrust, turn, boost, FA off, full stop) through the
## normal input path, saves PNG screenshots in both camera modes plus environment shots,
## prints frame-time stats (avg, p99, 1% low, worst, draw calls) and quits.
## PNG encoding runs on background threads and readback frames are excluded from frame-time
## stats so numbers reflect real render/simulation pacing rather than libpng compression.

var output_dir := ""
var ship: ShipController
var flight_input: PlayerFlightInput
var camera_rig: CameraRig
var hud: Hud
var graphics_settings: GraphicsSettings
var warmup: ShaderWarmup

var _frame_times: PackedFloat32Array = PackedFloat32Array()
var _draw_calls: PackedInt32Array = PackedInt32Array()
var _record := false
var _skip_next_frames := 0
var _shots: Array[String] = []
var _save_threads: Array[Thread] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DisplayServer.window_set_size(Vector2i(1600, 900))
	# Measure real render cost: with vsync the compositor may throttle an unfocused or
	# occluded window to a few FPS. Pass `--vsync=on` (etc.) to measure real play pacing.
	var vsync_arg := false
	for arg in OS.get_cmdline_user_args():
		vsync_arg = vsync_arg or arg.begins_with("--vsync=")
	if not vsync_arg:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var err := DirAccess.make_dir_recursive_absolute(output_dir)
	if err != OK:
		push_error("[capture] cannot create %s (error %d)" % [output_dir, err])
	flight_input.scripted = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# Ignore stray real input (mouse wheel over the window etc.) during the scripted run.
	camera_rig.set_process_unhandled_input(false)
	hud.set_process_unhandled_input(false)
	ship.collided.connect(func(body: Node, impact_speed: float) -> void:
		print("[capture] collision with %s at %.1f m/s" % [body.name, impact_speed]))
	_run()


var _segment_time := 0.0
var _segment_frames := 0


func _process(delta: float) -> void:
	if _skip_next_frames > 0:
		_skip_next_frames -= 1
		return
	_segment_time += delta
	_segment_frames += 1
	if _record:
		_frame_times.append(delta)
		_draw_calls.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))


func _run() -> void:
	print("[capture] writing screenshots to ", output_dir)
	if warmup != null and not warmup.is_done:
		await warmup.finished
	await _wait(0.4)  # settle after warmup curtain closes

	# --- Environment / establishing shots (HUD hidden) ------------------------------
	hud.visible = false
	camera_rig.override_enabled = true
	camera_rig.override_transform = _look(Vector3(45, 14, 40), Vector3(-160, 10, -600))
	await _wait(0.4)
	await _shot("01_environment")
	camera_rig.override_transform = _look(Vector3(-20, 120, -330), Vector3(-280, 60, -760))
	await _wait(0.4)
	await _shot("02_station")
	camera_rig.override_transform = _look(Vector3(160, 0, -500), Vector3(500, -60, -1300))
	await _wait(0.4)
	await _shot("03_asteroids")
	# Ship close-ups (orientation check: nose must point to -Z, toward the station).
	camera_rig.override_transform = _look(Vector3(-11, 3.5, -9), Vector3(0, 0, -0.5))
	await _wait(0.3)
	await _shot("04_ship_front_quarter")
	camera_rig.override_transform = _look(Vector3(16, 1.5, 0.0), Vector3(0, 0, 0))
	await _wait(0.3)
	await _shot("05_ship_side")
	camera_rig.override_enabled = false
	hud.visible = true

	# --- Third person flight -----------------------------------------------------------
	_record = true
	camera_rig.set_mode(CameraRig.Mode.THIRD_PERSON, true)
	ship.set_throttle(0.6)
	await _wait(3.0)
	await _shot("06_third_cruise")
	flight_input.scripted_stick = Vector2(0.55, -0.35)
	flight_input.scripted_roll = 0.2
	await _wait(1.0)
	await _shot("07_third_turn")
	await _wait(0.6)
	flight_input.scripted_stick = Vector2.ZERO
	flight_input.scripted_roll = 0.0
	flight_input.scripted_boost = true
	await _wait(1.6)
	await _shot("08_third_boost")
	flight_input.scripted_boost = false

	# --- First person flight -----------------------------------------------------------
	camera_rig.set_mode(CameraRig.Mode.FIRST_PERSON)
	await _wait(0.25)
	await _shot("09_blend_midway")
	await _wait(1.2)
	await _shot("10_first_cruise")
	flight_input.scripted_stick = Vector2(-0.5, 0.3)
	flight_input.scripted_roll = -0.4
	await _wait(0.8)
	await _shot("11_first_turn")
	flight_input.scripted_stick = Vector2.ZERO
	flight_input.scripted_roll = 0.0
	flight_input.scripted_boost = true
	await _wait(1.2)
	await _shot("12_first_boost")
	flight_input.scripted_boost = false

	# --- FA off drift, then full stop ----------------------------------------------------
	ship.set_flight_assist(false)
	flight_input.scripted_translation = Vector3(1, 0, 0)
	flight_input.scripted_stick = Vector2(0.3, 0.0)
	await _wait(1.0)
	flight_input.scripted_translation = Vector3.ZERO
	flight_input.scripted_stick = Vector2.ZERO
	await _wait(0.8)
	await _shot("13_first_fa_off_drift")
	ship.set_flight_assist(true)
	ship.request_full_stop()
	await _wait(13.0)
	await _shot("14_first_full_stop")
	await _combat_shots()
	hud.set_help_visible(true)
	await _wait(0.2)
	await _shot("15_help_overlay")
	hud.set_help_visible(false)
	_record = false

	_join_save_threads()
	_report()
	get_tree().quit()


## Shoots at the drone range with the nose held on the lead marker. Three seconds of combat
## count towards the frame-time stats; the screenshots are then taken in slow motion so
## tracers and flashes are caught whatever the machine's frame rate.
func _combat_shots() -> void:
	var tracker := hud.overlay.tracker
	var spot := SectorView.TRAINING_SPOT
	_place_ship(_look(spot + Vector3(0, 0, 290), spot + Vector3(0, 0, 60)))
	camera_rig.set_mode(CameraRig.Mode.THIRD_PERSON, true)
	await _wait(0.6)
	flight_input.scripted_fire = true
	await _aim_for(tracker, 3.0)
	flight_input.scripted_fire = false
	_record = false
	await _wait(3.0)  # cool down

	Engine.time_scale = 0.1
	flight_input.scripted_fire = true
	await _aim_for(tracker, 0.25)
	await _shot("16_combat_chase")
	camera_rig.override_enabled = true
	camera_rig.override_transform = ship.global_transform * _look(Vector3(-9, 2.5, -12), Vector3(0, -0.4, -7))
	var shots := ship.weapon.shots_fired
	while ship.weapon.shots_fired == shots:
		await get_tree().physics_frame
	await _shot("17_muzzle")
	if tracker.target != null:
		var at := tracker.target.global_position
		camera_rig.override_transform = _look(at + Vector3(7, 3, 9), at)
		await get_tree().process_frame
		await _shot("18_drone_hit")
	camera_rig.override_enabled = false
	camera_rig.set_mode(CameraRig.Mode.FIRST_PERSON, true)
	await _aim_for(tracker, 0.1)
	await _shot("19_combat_cockpit")
	var killed := [false]
	ship.weapon.projectiles.hit.connect(func(_b: Node3D, _s: Node, _h: Health, k: bool) -> void:
		killed[0] = killed[0] or k)
	for i in 200:
		if killed[0]:
			break
		await _aim_for(tracker, 0.02)
	await _aim_for(tracker, 0.06)
	await _shot("20_drone_kill")
	flight_input.scripted_fire = false
	Engine.time_scale = 1.0

	# Impact marks on the sunlit side of a nearby rock.
	var sun := get_tree().root.find_children("*", "DirectionalLight3D", true, false)[0] as Node3D
	var offset := (sun.global_basis.z.normalized() + Vector3(0.3, 0.2, 0.0)).normalized() * 85.0
	var query := PhysicsRayQueryParameters3D.create(ship.global_position, Vector3.ZERO)
	query.exclude = [ship.get_rid()]
	for body in get_tree().root.find_children("*", "StaticBody3D", true, false):
		if body is AnimatableBody3D or (body as Node3D).global_position.distance_to(Vector3.ZERO) > 600.0:
			continue
		var rock := body as Node3D
		var from := rock.global_position + offset
		query.from = from
		query.to = rock.global_position
		var result := ship.get_world_3d().direct_space_state.intersect_ray(query)
		if result.is_empty() or result.collider != rock or result.normal.dot(offset.normalized()) < 0.5:
			continue
		_place_ship(_look(from, rock.global_position))
		flight_input.scripted_fire = true
		await _wait(1.0)
		camera_rig.override_enabled = true
		var point: Vector3 = result.position
		camera_rig.override_transform = _look(point + result.normal * 11.0 + Vector3(0, 4, 0), point)
		await _wait(0.4)
		flight_input.scripted_fire = false
		await _wait(0.6)
		await _shot("21_impact_marks")
		camera_rig.override_enabled = false
		break


func _place_ship(xf: Transform3D) -> void:
	ship.global_transform = xf
	ship.linear_velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO
	ship.reset_physics_interpolation()


func _aim_for(tracker: TargetTracker, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var lead := tracker.get_lead_point()
		if lead.is_finite():
			ship.look_at(lead)


func _report() -> void:
	if _frame_times.is_empty():
		return
	var n := _frame_times.size()
	var total := 0.0
	var worst := 0.0
	for t in _frame_times:
		total += t
		worst = maxf(worst, t)
	var avg := total / n
	var sorted := _frame_times.duplicate()
	sorted.sort()
	var p99: float = sorted[mini(int(n * 0.99), n - 1)]
	var low_count := maxi(1, int(ceil(n * 0.01)))
	var low_sum := 0.0
	for i in range(n - low_count, n):
		low_sum += sorted[i]
	var low_1pct := low_sum / float(low_count)

	var draws_p50 := 0
	if not _draw_calls.is_empty():
		var dsorted := _draw_calls.duplicate()
		dsorted.sort()
		draws_p50 = dsorted[dsorted.size() / 2]

	var qname := graphics_settings.get_quality_name() if graphics_settings != null else "HIGH"
	print("[capture] quality=%s frames=%d avg=%.2f ms (%.1f fps) p99=%.2f ms 1%%low=%.2f ms (%.1f fps) worst=%.2f ms draws_p50=%d" % [
		qname, n, avg * 1000.0, 1.0 / avg, p99 * 1000.0, low_1pct * 1000.0, 1.0 / low_1pct, worst * 1000.0, draws_p50])
	var csv := FileAccess.open(output_dir.path_join("frametimes.csv"), FileAccess.WRITE)
	if csv != null:
		csv.store_line("frame,ms,draws")
		for i in n:
			csv.store_line("%d,%.3f,%d" % [i, _frame_times[i] * 1000.0, _draw_calls[i] if i < _draw_calls.size() else 0])
		csv.close()
	# Stutter: frames that took clearly longer than the typical (median) frame.
	var median: float = sorted[n / 2]
	var over_15 := 0
	var over_2 := 0
	var over_33ms := 0
	for t in _frame_times:
		if t > median * 1.5: over_15 += 1
		if t > median * 2.0: over_2 += 1
		if t > 0.0333: over_33ms += 1
	print("[capture] pacing: median=%.2f ms  >1.5x median=%d (%.2f%%)  >2x median=%d  >33ms=%d  vsync=%s display=%s" % [
		median * 1000.0, over_15, 100.0 * over_15 / n, over_2, over_33ms,
		GraphicsSettings.vsync_mode_name(), DisplayServer.get_name()])
	print("[capture] ship model: %s" % ("placeholder" if ship.model.is_placeholder else ship.model.model_path))
	print("[capture] done: %d screenshots" % _shots.size())


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	# Exclude the GPU->CPU readback frame from pacing stats.
	_skip_next_frames = 2
	var path := output_dir.path_join(shot_name + ".png")
	_shots.append(path)
	var thread := Thread.new()
	thread.start(_save_png_worker.bind(img, path))
	_save_threads.append(thread)
	var fps := _segment_frames / maxf(_segment_time, 0.001)
	print("[capture] saved %s  fps=%.0f speed=%.1f m/s fa=%s boost=%.0f%% ship=%s cam=%s" % [
		shot_name, fps, ship.get_speed(), ship.flight_assist, ship.get_boost_fraction() * 100.0,
		ship.global_position.snapped(Vector3.ONE * 0.1), camera_rig.global_position.snapped(Vector3.ONE * 0.1)])
	_segment_time = 0.0
	_segment_frames = 0


static func _save_png_worker(img: Image, path: String) -> void:
	var err := img.save_png(path)
	if err != OK:
		push_error("[capture] failed to save %s (error %d)" % [path, err])


func _join_save_threads() -> void:
	for t in _save_threads:
		if t.is_started():
			t.wait_to_finish()
	_save_threads.clear()


static func _look(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(at - from, Vector3.UP), from)
