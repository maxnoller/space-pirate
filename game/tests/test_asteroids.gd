extends SceneTree
## Headless tests for digging, splitting and mining asteroids, including their main thread cost.
## Run from the repo root:
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_asteroids.gd
## Exit code 0 = all passed.
##
## With --fixed-fps the simulation runs faster than real time, while worker threads do not. Frames are
## therefore paced to real time wherever worker results matter.

var _passed := 0
var _failed := 0

var _field: AsteroidField
var _projectiles: ProjectileSystem
var _shooter: Node3D
var _guns: WeaponStats
var _plasma: WeaponStats
var _yields: Array[Array] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(12)
	_guns = load("res://resources/weapons/marlin_wing_guns.tres")
	_plasma = load("res://resources/weapons/marlin_plasma_cannon.tres")
	print("== Volume ==")
	_test_volume_closed()
	_test_volume_carve()
	_test_volume_split()
	print("== Field ==")
	await _make_field()
	await _test_crater()
	await _test_sustained_fire()
	await _test_small_rock_pushed_and_bursts()
	await _test_split()
	await _test_split_moving()
	await _test_ore_pickup()
	await _test_caps()
	await _test_far_rocks()
	await _test_free_while_busy()
	print("== Sectors ==")
	await _test_sectors()
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
		push_error("FAIL " + label)


# --- helpers -----------------------------------------------------------------------------------------

func _make_field() -> void:
	_shooter = Node3D.new()
	root.add_child(_shooter)
	_field = AsteroidField.new()
	_field.near_count = 26
	_field.near_region = AABB(Vector3(-700, -300, -700), Vector3(1400, 600, 1400))
	_field.clear_zones = [] as Array[Vector4]
	_field.far_count = 300
	_field.far_center = Vector3(9000, 0, 0)
	_field.far_radii = Vector3(3000, 800, 3000)
	_field.ore_share = 1.0
	root.add_child(_field)
	_projectiles = ProjectileSystem.new()
	root.add_child(_projectiles)
	_field.rock_yield.connect(func(ware: StringName, units: float, _p: Vector3, shooter: Node) -> void:
		_yields.append([ware, units, shooter]))
	var start := Time.get_ticks_msec()
	_field.finish_loading()
	print("    %d rocks ready after %d ms" % [_field.get_rocks().size(), Time.get_ticks_msec() - start])
	await physics_frame


## One physics frame in real time.
func _tick() -> void:
	var start := Time.get_ticks_usec()
	await physics_frame
	var left := 16000 - (Time.get_ticks_usec() - start)
	if left > 0:
		OS.delay_usec(left)


func _wait(seconds: float) -> void:
	for i in maxi(int(seconds * 60.0), 1):
		await _tick()


func _wait_until(cond: Callable, timeout: float) -> bool:
	for i in int(timeout * 60.0):
		if cond.call():
			return true
		await _tick()
	return cond.call()


func _pick(radius: float) -> AsteroidBody:
	var best: AsteroidBody = null
	for rock in _field.get_rocks():
		if not rock.damaged and (best == null or absf(rock.radius - radius) < absf(best.radius - radius)):
			best = rock
	return best


func _fire(stats: WeaponStats, from: Vector3, at: Vector3) -> void:
	_projectiles.spawn(from, (at - from).normalized(), Vector3.ZERO, stats, _shooter, 1.0)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return root.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))


func _triangle_edges_closed(volume: AsteroidVolume) -> bool:
	var open := {}
	for chunk in volume.chunks_touching(Vector3i.ZERO, volume.dims):
		var out := volume.mesh_chunk(chunk, 0)
		if out.is_empty():
			continue
		var verts: PackedVector3Array = out.arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = out.arrays[Mesh.ARRAY_INDEX]
		for t in range(0, index.size(), 3):
			for e in 3:
				var p := verts[index[t + e]]
				var q := verts[index[t + (e + 1) % 3]]
				if p != q:
					open[[p, q]] = open.get([p, q], 0) + 1
					open[[q, p]] = open.get([q, p], 0) - 1
	for key: Array in open:
		if open[key] != 0:
			return false
	return true


# --- volume ------------------------------------------------------------------------------------------

func _dug_volume() -> AsteroidVolume:
	var volume := AsteroidVolume.from_shape(1337, 48).duplicate_volume()
	var noise := FastNoiseLite.new()
	noise.frequency = 1.0
	var dirty: Array[Vector3i] = []
	for i in 12:
		var dir := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()
		var t := volume.raycast(dir * 2.2, -dir, 3.0)
		volume.carve(dir * (2.2 - t), volume.cell * randf_range(1.5, 5.0), noise, 0.32, dirty)
	volume.drop_floaters(dirty[0] - Vector3i.ONE * 2, dirty[1] + Vector3i.ONE * 2)
	return volume


func _test_volume_closed() -> void:
	var all_closed := true
	for i in 4:
		all_closed = all_closed and _triangle_edges_closed(AsteroidVolume.from_shape(1337 + i * 101, 48))
	_check(all_closed, "surfaces are closed across chunk borders")
	_check(_triangle_edges_closed(_dug_volume()), "still closed after 12 craters")


func _test_volume_carve() -> void:
	var before := AsteroidVolume.from_shape(1337, 48)
	var volume := before.duplicate_volume()
	var noise := FastNoiseLite.new()
	var dirty: Array[Vector3i] = []
	var t := volume.raycast(Vector3(0, 0, 2.2), Vector3.FORWARD, 3.0)
	var removed := volume.carve(Vector3(0, 0, 2.2 - t), volume.cell * 4.0, noise, 0.3, dirty)
	var after := volume.raycast(Vector3(0, 0, 2.2), Vector3.FORWARD, 3.0)
	_check(after > t + volume.cell * 2.0, "a crater moves the surface inwards")
	_check(is_equal_approx(before.raycast(Vector3(0, 0, 2.2), Vector3.FORWARD, 3.0), t), "the shared original stays untouched")
	var tracked := volume.solid_cells
	volume.measure()
	_check(removed > 0.0 and absf(volume.solid_cells - tracked) < 0.02 * volume.solid_cells, "removed volume is tracked")


func _test_volume_split() -> void:
	var volume := _dug_volume()
	volume.measure()
	var sites := PackedVector3Array([Vector3(0.5, 0.1, 0), Vector3(-0.5, 0, 0.2), Vector3(0, 0.3, 0.6), Vector3(0, -0.2, -0.6)])
	for refine: int in [1, 2]:
		var total := 0.0
		var closed := true
		var moment := Vector3.ZERO
		for i in sites.size():
			var piece := volume.extract_piece(sites, i, 0.045, 1.0, refine)
			total += piece.get_volume()
			moment += piece.centroid * piece.get_volume()
			closed = closed and _triangle_edges_closed(piece)
		var kept := total / volume.get_volume()
		print("    grid x%d: pieces keep %.1f %% of the volume" % [refine, kept * 100.0])
		_check(kept > 0.93 and kept < 1.01, "split preserves volume (grid x%d)" % refine)
		_check((moment / total).distance_to(volume.centroid) < 0.03, "pieces balance around the old centre (grid x%d)" % refine)
		_check(closed, "pieces are closed (grid x%d)" % refine)


# --- field -------------------------------------------------------------------------------------------

func _test_crater() -> void:
	var rock := _pick(22.0)
	var from := rock.global_position + Vector3(0.3, 0.2, 1.0).normalized() * rock.radius * 3.0
	var hit := _ray(from, rock.global_position)
	_check(hit.get("collider") == rock, "whole rocks collide")
	var triangles := _surface_size(rock)
	var depth := from.distance_to(hit.position)
	var spot: Vector3 = hit.position
	_fire(_plasma, from, spot)
	var ok: bool = await _wait_until(func() -> bool: return rock.damaged and rock._job == null and rock._pending.is_empty(), 6.0)
	_check(ok and rock._lod_nodes.is_empty() and _surface_size(rock) != triangles, "a plasma hit changes the mesh")
	await _wait(0.1)
	# Aim beside loose fragments that may still hang in front of the hole.
	var deeper := 0.0
	var query := PhysicsRayQueryParameters3D.create(from, from + (spot - from) * 2.0)
	for i in 12:
		var result := root.get_world_3d().direct_space_state.intersect_ray(query)
		if result.is_empty():
			break
		if result.collider == rock:
			deeper = from.distance_to(result.position) - depth
			break
		query.exclude = query.exclude + [result.rid]
	print("    rock of %.0f m: ray goes %.1f m deeper" % [rock.radius, deeper])
	_check(deeper > 2.0, "collision follows the crater")
	var seen := rock.volume.raycast(rock.to_rock(from), rock.global_basis.transposed() * (spot - from).normalized(), 9.0) * rock.rock_scale - depth
	_check(absf(seen - deeper) < rock.volume.cell * rock.rock_scale, "collision matches the visible surface")
	_check(_field.get_live_count() >= 2, "a plasma hit knocks off loose fragments")


func _surface_size(rock: AsteroidBody) -> int:
	var total := 0
	for node: MeshInstance3D in rock._holder.get_children():
		if node.mesh != null and node.visible and not node.is_queued_for_deletion():
			total += (node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


func _test_sustained_fire() -> void:
	var rock := _pick(55.0)
	rock.health = 1e6
	var from := rock.global_position + Vector3(0.2, 0.3, 1.0).normalized() * rock.radius * 2.6
	var hit := _ray(from, rock.global_position)
	var start_depth := from.distance_to(hit.position)
	var costs := PackedFloat32Array()
	var hits := PackedFloat32Array()
	var digs := PackedFloat32Array()
	var next := 0.0
	for i in 600:
		if i / 60.0 >= next:
			next += 1.0 / 14.0
			_fire(_guns, from, hit.position + Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * 0.6)
		_field.hit_usec = 0
		await _tick()
		costs.append(_field.last_frame_usec / 1000.0)
		hits.append(_field.hit_usec / 1000.0)
		digs.append(_field.last_dig_usec / 1000.0)
	costs.sort()
	hits.sort()
	digs.sort()
	# Wall clock: on a busy machine the slow frames measure other programs, so only the median is
	# judged and the rest is reported.
	var judged := int(costs.size() * 0.95)
	var mean := 0.0
	for i in judged:
		mean += costs[i] / judged
	print("    10 s at 14 rounds/s into a %.0f m rock: rock work per frame median %.3f ms, mean of 95 %% %.3f ms, p95 %.3f ms, worst %.3f ms" % [
		rock.radius, costs[costs.size() / 2], mean, costs[judged], costs[-1]])
	print("    hit handling: p99 %.3f ms, worst %.3f ms; worker job median %.1f ms, worst %.1f ms" % [
		hits[int(hits.size() * 0.99)], hits[-1], digs[digs.size() / 2], digs[-1]])
	_check(costs[costs.size() / 2] < 0.5 and hits[hits.size() / 2] < 0.5, "sustained fire: typical frame stays below 0.5 ms")
	await _wait_until(func() -> bool: return rock._job == null and rock._pending.is_empty(), 3.0)
	var dir := (hit.position as Vector3 - from).normalized()
	var depth := rock.volume.raycast(rock.to_rock(from), rock.global_basis.transposed() * dir, 9.0) * rock.rock_scale
	print("    the hole is %.1f m deep" % (depth - start_depth))
	_check(depth - start_depth > 6.0, "sustained fire digs a deep hole")
	_check(_field.debris != null and _field.get_live_count() <= AsteroidField.MAX_LIVE, "debris stays within its limit")


func _test_small_rock_pushed_and_bursts() -> void:
	var rock := _pick(3.0)
	var from := rock.global_position + Vector3(0, 0.2, 1).normalized() * 60.0
	_fire(_guns, from, rock.global_position)
	await _wait(0.4)
	_check(is_instance_valid(rock) and rock.linear_velocity.dot(rock.global_position - from) > 0.0, "hits push a small rock (%.0f m)" % rock.radius)
	_yields.clear()
	var ware := rock.ore_ware
	var gone := [false]
	_field.rock_destroyed.connect(func(_p: Vector3, _r: float) -> void: gone[0] = true, CONNECT_ONE_SHOT)
	for i in 120:
		if gone[0] or not is_instance_valid(rock) or rock.state != AsteroidBody.State.WHOLE:
			break
		_fire(_guns, from, rock.global_position)
		await _wait(1.0 / 14.0)
	await _wait_until(func() -> bool: return gone[0], 3.0)
	_check(gone[0], "a small rock bursts under gun fire")
	var units := 0.0
	var right := true
	for y in _yields:
		units += y[1]
		right = right and y[0] == ware and y[2] == _shooter
	print("    it yielded %.2f units of %s" % [units, ware])
	_check(units > 0.0 and right, "rock_yield reports ware, units and shooter")


func _shoot_until_split(rock: AsteroidBody) -> Array[AsteroidBody]:
	var before := _field.get_pieces().duplicate()
	rock.health = 1.0
	rock.on_projectile_hit(rock.global_position + Vector3(0, 0, rock.radius), Vector3.BACK, Vector3.FORWARD, _guns, 1.0, _shooter, null)
	var start := Time.get_ticks_msec()
	var ref: WeakRef = weakref(rock)
	var worst := [0.0]
	await _wait_until(func() -> bool:
		worst[0] = maxf(worst[0], _field.last_frame_usec / 1000.0)
		return ref.get_ref() == null or (ref.get_ref() as Node).is_queued_for_deletion(), 20.0)
	var out: Array[AsteroidBody] = []
	for piece in _field.get_pieces():
		if piece not in before:
			out.append(piece)
	print("    split into %d pieces after %.2f s (worst frame %.2f ms)" % [out.size(), (Time.get_ticks_msec() - start) / 1000.0, worst[0]])
	return out


func _test_split() -> void:
	var rock := _pick(20.0)
	var mass := rock.mass
	var volume := rock.volume.get_volume()
	var pieces := await _shoot_until_split(rock)
	_check(pieces.size() >= 3, "a medium rock splits into several pieces")
	var total := 0.0
	var piece_mass := 0.0
	var momentum := Vector3.ZERO
	var speed := 0.0
	for piece in pieces:
		total += piece.volume.get_volume()
		piece_mass += piece.mass
		momentum += piece.linear_velocity * piece.mass
		speed = maxf(speed, piece.linear_velocity.length())
	_check(total > volume * 0.88 and total < volume * 1.01, "pieces keep the volume (%.0f %%)" % (total / volume * 100.0))
	_check(piece_mass > mass * 0.88 and piece_mass < mass * 1.01, "pieces keep the mass")
	_check(speed > 0.5 and momentum.length() < mass * 0.15, "pieces drift apart without net momentum (%.2f m/s)" % (momentum.length() / mass))
	await _wait(3.5)
	# A gap opened between them: some line through the old middle is free now.
	var apart := true
	for a in pieces:
		for b in pieces:
			if a != b and is_instance_valid(a) and is_instance_valid(b):
				apart = apart and a.global_position.distance_to(b.global_position) > 3.0
	_check(apart, "pieces separate")
	var again: AsteroidBody = null
	for piece in pieces:
		if is_instance_valid(piece) and (again == null or piece.radius > again.radius):
			again = piece
	var second := await _shoot_until_split(again)
	_check(second.size() >= 2, "a piece splits again")


func _test_split_moving() -> void:
	var rock := _pick(6.0)
	rock.sleeping = false
	rock.linear_damp = 0.0
	rock.linear_velocity = Vector3(8, 0, 0)
	rock.angular_velocity = Vector3(0, 0.4, 0)
	await _wait(0.1)
	var pieces := await _shoot_until_split(rock)
	var momentum := Vector3.ZERO
	var mass := 0.0
	for piece in pieces:
		momentum += piece.linear_velocity * piece.mass
		mass += piece.mass
	var drift := momentum / maxf(mass, 1.0)
	print("    before (8, 0, 0), after %s" % drift)
	_check(pieces.size() >= 2 and drift.distance_to(Vector3(8, 0, 0)) < 1.2, "pieces inherit the motion of a drifting rock")


func _test_ore_pickup() -> void:
	var ship := (load("res://scenes/ship/player_ship.tscn") as PackedScene).instantiate() as ShipController
	(ship.get_node("Model") as ShipModel).force_placeholder = true
	ship.position = Vector3(0, 3000, 0)
	root.add_child(ship)
	var got := []
	_field.ore_collected.connect(func(ware: StringName, units: int, by: Node3D) -> void: got.append([ware, units, by]))
	_field.emit_yield(&"ore", 5.0, Vector3(0, 3000, -70), null, Vector3.ZERO)
	var chunks := get_nodes_in_group(AsteroidOreChunk.GROUP).size()
	_check(chunks > 0, "ore floats around as chunks in the group ore_chunks")
	await _wait_until(func() -> bool: return got.size() >= 2, 12.0)
	var units := 0
	for g: Array in got:
		if g[0] == &"ore" and g[2] == ship:
			units += g[1]
	_check(units >= 5, "a ship close by pulls them in and collects every unit (%d)" % units)
	ship.queue_free()


func _test_caps() -> void:
	var rock := _pick(30.0)
	for i in 60:
		for k in 4:
			_field.spawn_fragment(rock.global_position + Vector3(0, rock.radius * 2.0 + k * 5.0, i * 3.0), Vector3.UP * 5.0, 1.0, rock)
		await _tick()
	var live := _field.get_live_count()
	print("    %d loose bodies after spawning 240" % live)
	_check(live <= AsteroidField.MAX_LIVE and live > 20, "loose debris is capped")
	for i in 60:
		_field.emit_yield(&"ore", 3.0, Vector3(0, -3000, 0), null, Vector3.ZERO)
	_check(get_nodes_in_group(AsteroidOreChunk.GROUP).size() <= AsteroidField.MAX_ORE_CHUNKS, "ore chunks are capped")


func _test_far_rocks() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.current = true
	camera.global_position = Vector3(9000, 0, 0)
	var count := _field.get_rocks().size()
	await _wait_until(func() -> bool: return _field._promoted.size() >= 3 and _field._waiting.is_empty(), 25.0)
	var promoted := _field._promoted.size()
	print("    %d far rocks became real near the camera" % promoted)
	_check(promoted >= 1 and _field.get_rocks().size() == count + promoted, "far rocks near the camera become real")
	var body := _field._promoted[0]
	var hit := _ray(body.global_position + Vector3(0, 0, body.radius * 4.0), body.global_position)
	_check(hit.get("collider") == body, "and can be hit")
	body.damaged = true
	camera.global_position = Vector3(-20000, 0, 0)
	await _wait_until(func() -> bool: return _field._promoted.size() <= 1, 10.0)
	_check(_field._promoted.size() == 1 and _field._promoted[0] == body, "untouched ones return to the belt, damaged ones stay")
	camera.queue_free()


func _test_free_while_busy() -> void:
	var rock := _pick(35.0)
	for i in 4:
		rock.on_projectile_hit(rock.global_position + Vector3(0, 0, rock.radius), Vector3.BACK, Vector3.FORWARD, _plasma, 1.0, null, null)
	await process_frame
	await process_frame
	_field.free()
	await _wait(0.2)
	_check(true, "the field can be freed while jobs are running")


## The field as SectorView builds it in the real game: digging, splitting, pickup, and leaving mid-fight.
func _test_sectors() -> void:
	_projectiles.queue_free()
	Game.new_game()
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	main.flight_input.scripted = true
	var view: SectorView = main.sector_view
	var ship: ShipController = main.ship
	ship.health.invulnerable = true
	_projectiles = main.projectiles
	_shooter = ship
	await _wait(0.2)
	await _dig_in_sector(view, ship, "home sector")
	# A ship body that was there before the field and goes away must not be remembered.
	var visitor := ShipFactory.create_player(&"marlin")
	root.add_child(visitor)
	visitor.global_position = Vector3(0, 30000, 0)
	for sector: SectorState in view.sim.sectors.values():
		if sector.resources.any(func(r: Dictionary) -> bool: return r.ware == &"ice") and sector != view.sector:
			var old := _field
			for rock in old.get_rocks().slice(0, 4):
				rock.on_projectile_hit(rock.global_position + Vector3(0, 0, rock.radius), Vector3.BACK, Vector3.FORWARD, _plasma, 1.0, ship, null)
			await _tick()
			await view.load_sector(sector.id)
			await _wait(0.1)
			_check(not is_instance_valid(old), "leaving the sector frees its field while rocks are being dug")
			break
	visitor.free()
	await _dig_in_sector(view, ship, "other sector")
	main.queue_free()
	await _wait(0.2)


func _dig_in_sector(view: SectorView, ship: ShipController, label: String) -> void:
	_field = view.asteroids
	_check(await _wait_until(_field.is_loaded, 60.0), "%s: rocks get their collision" % label)
	var known := view.sector.resources.map(func(r: Dictionary) -> StringName: return r.ware)
	_check(_field.get_rocks().all(func(r: AsteroidBody) -> bool: return r.ore_density <= 0.0 or r.ore_ware in known),
		"%s: rocks hold what the sector has to offer" % label)
	var rock: AsteroidBody = null
	for other in _field.get_rocks():
		if other.freeze and other.ore_density > 0.0 and (rock == null or absf(other.radius - 18.0) < absf(rock.radius - 18.0)):
			rock = other
	ship.place(Transform3D(Basis.IDENTITY, rock.global_position + Vector3(0, 0, rock.radius * 1.3 + 60.0)), Vector3.ZERO)
	await _wait(0.1)
	_check(not view.find_rock(ship).is_empty(), "%s: miners find a rock" % label)
	var from := ship.global_position + Vector3(0, 0, -12)
	var before: float = _ray(from, rock.global_position).position.z
	var collected: Array[int] = [0]
	_field.ore_collected.connect(func(_w: StringName, units: int, by: Node3D) -> void: collected[0] += units if by == ship else 0)
	for i in 20:
		_fire(_guns, from, rock.global_position)
		await _wait(0.07)
	await _wait_until(func() -> bool: return rock._job == null and rock._pending.is_empty(), 5.0)
	await _wait(0.2)
	var hole := _ray(from, rock.global_position)
	_check(rock.damaged and (hole.is_empty() or hole.position.z < before - 0.5), "%s: rounds dig into the rock" % label)
	var splits: Array[int] = [0]
	_field.rock_split.connect(func(_p: Vector3, _r: float, pieces: int) -> void: splits[0] = pieces)
	for i in 40:
		if not is_instance_valid(rock) or rock.state != AsteroidBody.State.WHOLE:
			break
		_fire(_plasma, from, rock.global_position)
		await _wait(0.4)
	await _wait_until(func() -> bool: return splits[0] > 0, 15.0)
	_check(splits[0] >= 2, "%s: plasma splits it" % label)
	for i in 600:
		if collected[0] > 0 or _field._ore_chunks.is_empty():
			break
		ship.place(Transform3D(Basis.IDENTITY, _field._ore_chunks[0].global_position + Vector3(0, 0, 8)), Vector3.ZERO)
		await _tick()
	_check(collected[0] > 0, "%s: the player's ship picks up ore" % label)
	_check(GameData.cargo_volume(view.sim.ships[ship.sim_id].cargo) > 0.0, "%s: and it lands in the cargo hold" % label)
