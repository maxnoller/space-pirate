class_name AsteroidBody
extends RigidBody3D
## One rock that can be dug into, cracked and split.
##
## Big rocks are anchored (frozen) and collide with their exact triangles, so a ship can fly into a
## hole. Small rocks and broken pieces are free bodies built from many small convex blocks, because
## Jolt cannot collide two moving triangle meshes.
##
## Hits are queued; a worker job digs them into a copy of the volume and meshes the touched chunks.
## The result is then swapped in by the AsteroidField in small steps under its frame budget.

enum State { WHOLE, CRACKING, GONE }

const GROUP := &"asteroids"
const MAX_WOUNDS := 8
## Effective density (kg/m³). Far below real rock, so that hits and ships can still shove things.
const DENSITY := 300.0
## Pieces with a smaller radius (m) are simple AsteroidFragments.
const MIN_RADIUS := 2.2
const MAX_PENDING := 24

var field: AsteroidField
var variant: AsteroidLibrary.Variant3D
var volume: AsteroidVolume
## Metres per rock space unit.
var rock_scale := 1.0
## Radius (m) of a ball with the same volume.
var radius := 1.0
var health := 1.0
var max_health := 1.0
var ore_ware := &""
## Units of ore per cubic metre.
var ore_density := 0.0
var state := State.WHOLE
## True for pieces of a bigger rock; they count towards the live debris limit.
var is_piece := false
var damaged := false
## Index of the far belt rock this one stands in for, or -1.
var far_index := -1
var age := 0.0

## Rock space position of the body origin.
var center := Vector3.ZERO

var _holder: Node3D
var _lod_nodes: Array[MeshInstance3D] = []
var _chunk_nodes: Dictionary[int, MeshInstance3D] = {}
var _owners: Dictionary[int, int] = {}
var _block := 0
## Convex blocks still to be cooked for a new piece. Until then one hull around everything has to do.
var _waiting_blocks: Dictionary[int, PackedVector3Array] = {}
var _hull_owner := -1
var _own_shapes: Dictionary[int, Shape3D] = {}
var _noise: FastNoiseLite
var _material: ShaderMaterial

var _pending: Array[Vector4] = []   # rock space centre, radius
var _job: DigJob
var _job_task := -1
var _steps: Array[Callable] = []
var _split_jobs: Array[SplitJob] = []
var _split_tasks: PackedInt64Array = []
var _split_ready: Array[AsteroidBody] = []
var _split_small: Array[SplitJob] = []
## Pieces of the same rock this one does not collide with yet.
var _ignored: Array[AsteroidBody] = []
var _yield_units := 0.0
var _last_shooter_id := 0
var _last_hit_dir := Vector3.ZERO
var _last_hit_point := Vector3.ZERO

var _wounds := PackedVector4Array()
var _wound_normals := PackedVector3Array()
var _wound_heat := PackedFloat32Array()
var _sites := PackedVector3Array()
var _warp_phase := 0.0
var _crack_shown := 0.0
var _vent_wait := 0.0
var _chip_count := 0
var _shrink := -1.0


## Digs a batch of craters and meshes what changed (worker thread).
class DigJob extends RefCounted:
	var volume: AsteroidVolume
	var craters: Array[Vector4] = []
	var noise: FastNoiseLite
	var block := 0
	var meshes: Dictionary[int, Dictionary] = {}
	var lo := Vector3i.ZERO
	var hi := Vector3i.ZERO
	var removed := 0.0
	var usec := 0

	func run() -> void:
		var start := Time.get_ticks_usec()
		var work := volume.duplicate_volume()
		var dirty: Array[Vector3i] = []
		for c in craters:
			removed += work.carve(Vector3(c.x, c.y, c.z), c.w, noise, 0.32, dirty)
		if not dirty.is_empty():
			lo = dirty[0] - Vector3i.ONE * 2
			hi = dirty[1] + Vector3i.ONE * 2
			removed += work.drop_floaters(lo, hi)
			var count := work.get_chunk_count()
			for chunk in work.chunks_touching(lo, hi):
				meshes[chunk.x + (chunk.y + chunk.z * count.y) * count.x] = work.mesh_chunk(chunk, block)
		volume = work
		usec = Time.get_ticks_usec() - start


## Cuts out and meshes one piece (worker thread).
class SplitJob extends RefCounted:
	var source: AsteroidVolume
	var sites: PackedVector3Array
	var index := 0
	var warp_amount := 0.0
	var phase := 0.0
	var refine := 1
	var min_volume := 0.0
	var piece: AsteroidVolume
	var chunks: Dictionary[int, Dictionary] = {}
	var hull := PackedVector3Array()

	func run() -> void:
		piece = source.extract_piece(sites, index, warp_amount, phase, refine)
		if piece == null or piece.get_volume() < min_volume:
			return
		var count := piece.get_chunk_count()
		for z in count.z:
			for y in count.y:
				for x in count.x:
					var out := piece.mesh_chunk(Vector3i(x, y, z), AsteroidVolume.HULL_BLOCK)
					if not out.is_empty():
						chunks[x + (y + z * count.y) * count.x] = out
		hull = piece.whole_hull(0.96)


# --- Setup ---------------------------------------------------------------------------------------

func _init() -> void:
	gravity_scale = 0.0
	linear_damp = 0.04
	angular_damp = 0.05
	can_sleep = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	_noise = FastNoiseLite.new()
	_noise.frequency = 1.0
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_noise.seed = randi()
	_warp_phase = randf() * 6.0
	_holder = Node3D.new()
	_holder.name = "Shape"
	add_child(_holder)
	add_to_group(GROUP)


## A whole rock from the field. Call before adding it to the tree; `source` must be ready.
func setup_whole(owner_field: AsteroidField, source: AsteroidLibrary.Variant3D, metres: float, anchored: bool,
		mid: Mesh, low: Mesh) -> void:
	field = owner_field
	variant = source
	volume = source.volume
	rock_scale = metres
	_block = source.block
	_apply_size()
	freeze = anchored
	sleeping = not anchored
	_holder.scale = Vector3.ONE * rock_scale
	for mesh: Mesh in [source.mesh, mid, low]:
		_lod_nodes.append(_add_mesh(mesh))
	_lod_nodes[2].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for key in source.shapes:
		_set_block(key, source.shapes[key])


## A piece broken off `parent`. Meshes and shapes are added step by step afterwards.
func setup_piece(parent: AsteroidBody, piece: AsteroidVolume) -> void:
	field = parent.field
	volume = piece
	rock_scale = parent.rock_scale
	ore_ware = parent.ore_ware
	ore_density = parent.ore_density
	center = piece.centroid
	is_piece = true
	damaged = true
	_block = AsteroidVolume.HULL_BLOCK
	_apply_size()
	_holder.scale = Vector3.ONE * rock_scale
	_holder.position = -center * rock_scale
	_material = parent._own_material().duplicate() as ShaderMaterial
	_wounds = parent._wounds.duplicate()
	_wound_normals = parent._wound_normals.duplicate()
	_wound_heat = parent._wound_heat.duplicate()
	_material.set_shader_parameter(&"site_count", 0)
	_material.set_shader_parameter(&"crack_progress", 0.0)


func _apply_size() -> void:
	radius = rock_scale * pow(volume.get_volume() * 0.2387, 1.0 / 3.0)
	mass = maxf(radius * radius * radius * 4.19 * DENSITY, 100.0)
	inertia = Vector3.ONE * 0.4 * mass * radius * radius * 1.15
	max_health = 5.0 * pow(radius, 1.55)
	health = max_health


func set_ranges(near_end: float, mid_end: float) -> void:
	if _lod_nodes.is_empty():
		return
	var close := minf(radius * 20.0 + 80.0, near_end)
	_lod_nodes[0].visibility_range_end = close
	_lod_nodes[1].visibility_range_begin = close
	_lod_nodes[1].visibility_range_end = mid_end
	_lod_nodes[2].visibility_range_begin = mid_end


func _add_mesh(mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material if _material != null else field.library.rock_material
	AsteroidField.set_rock_uniforms(node, rock_scale, Vector3.ZERO, ore_ware, ore_density)
	_holder.add_child(node)
	return node


func _set_block(key: int, shape: Shape3D) -> void:
	_waiting_blocks.erase(key)
	if not _owners.has(key):
		if shape == null:
			return
		var id := create_shape_owner(self)
		_owners[key] = id
		shape_owner_set_transform(id, Transform3D(Basis.from_scale(Vector3.ONE * rock_scale), -center * rock_scale))
	else:
		shape_owner_clear_shapes(_owners[key])
	if shape != null:
		shape_owner_add_shape(_owners[key], shape)


## Gives a block new geometry. A shape this rock already owns is refilled in place: swapping shapes
## would make Jolt rebuild the body's whole compound twice.
func _update_block(key: int, points: PackedVector3Array) -> void:
	_waiting_blocks.erase(key)
	if not _own_shapes.has(key):
		_own_shapes[key] = field.library.make_shape(points, _block)
		_set_block(key, _own_shapes[key])
		return
	var shape := _own_shapes[key]
	if shape is ConcavePolygonShape3D:
		(shape as ConcavePolygonShape3D).set_faces(points)
	else:
		(shape as ConvexPolygonShape3D).points = points
	if shape_owner_get_shape_count(_owners[key]) == 0:
		shape_owner_add_shape(_owners[key], shape)


func _set_whole_hull(shape: Shape3D) -> void:
	_hull_owner = create_shape_owner(self)
	shape_owner_set_transform(_hull_owner, Transform3D(Basis.from_scale(Vector3.ONE * rock_scale), -center * rock_scale))
	shape_owner_add_shape(_hull_owner, shape)


func _own_material() -> ShaderMaterial:
	if _material == null:
		_material = field.library.rock_material.duplicate() as ShaderMaterial
		for node: MeshInstance3D in _holder.get_children():
			node.material_override = _material
	return _material


# --- Hits ----------------------------------------------------------------------------------------

func to_rock(world_point: Vector3) -> Vector3:
	return (global_transform.affine_inverse() * world_point) / rock_scale + center


func from_rock(rock_point: Vector3) -> Vector3:
	return global_transform * ((rock_point - center) * rock_scale)


## Called by ProjectileSystem for every round that strikes this body.
func on_projectile_hit(point: Vector3, _normal: Vector3, dir: Vector3, stats: WeaponStats, power: float,
		shooter: Node, effects: CombatEffects) -> void:
	if state == State.GONE or volume == null:
		return
	var started := Time.get_ticks_usec()
	var heavy := stats.splash_radius > 0.0
	var to_local := global_basis.transposed()
	# Moving rocks collide with convex blocks: walk on to the stone that is really there.
	var dir_r := to_local * dir
	var start := to_rock(point) - dir_r * volume.cell * 1.5
	var walked := volume.raycast(start, dir_r, 6.0 * volume.cell)
	var at := start + dir_r * walked if walked >= 0.0 else to_rock(point)
	if walked < 0.0:
		for i in 3:
			at -= volume.gradient(at) * volume.sample(at) * volume.cell
	var normal_r := volume.gradient(at)
	var normal := (global_basis * normal_r).normalized()
	var surface := from_rock(at)
	_last_shooter_id = shooter.get_instance_id() if shooter != null else 0
	_last_hit_dir = dir
	_last_hit_point = surface + normal * 2.0
	if not freeze:
		apply_impulse(dir * (90000.0 * power if heavy else 2600.0), surface - global_position)
	health -= stats.damage * power
	if heavy:
		_heavy_hit(at, normal_r, surface, normal, power, effects)
	else:
		_light_hit(at, normal_r, dir_r, surface, normal, effects)
	damaged = true
	field.wake(self)
	field.hit_usec += Time.get_ticks_usec() - started


func _light_hit(at: Vector3, normal_r: Vector3, dir_r: Vector3, surface: Vector3, normal: Vector3, effects: CombatEffects) -> void:
	var r := maxf(clampf(radius * 0.06, 0.75, 1.7) / rock_scale, volume.cell * 1.45) * randf_range(0.85, 1.2)
	# The deeper the hole, the shallower each round bites and the more its walls crumble.
	var buried := clampf(-volume.sample_skin(at) * volume.cell / (r * 5.0), 0.0, 1.0)
	_queue_crater(at + normal_r * r * lerpf(0.35, 0.72, buried), r)
	_chip_count += 1
	if _chip_count % 4 == 0:
		# Crumbling edge: now and then a bite is taken out next to the hole.
		var side := normal_r.cross(CombatEffects._random_unit()).normalized() * r * randf_range(0.9, 1.7)
		_queue_crater(at + side - dir_r * r * buried * 3.0 * randf() + normal_r * r * 0.5, r * randf_range(0.7, 1.0))
	var size := r * rock_scale
	var ore := 0.35 if ore_density > 0.0 else 0.0
	field.debris.chips(surface, normal, linear_velocity, 7, size * 0.34, 26.0, 0.75, size * 0.4, ore)
	field.debris.dust(surface + normal * size * 0.5, linear_velocity + normal * randf_range(4.0, 9.0),
		size * randf_range(4.0, 6.5), randf_range(0.9, 1.7), 0.5)
	if effects != null:
		for i in 3:
			effects.add_spark(surface, linear_velocity + (normal + CombatEffects._random_unit() * 0.6) * randf_range(30.0, 80.0),
				Color(1.0, 0.7, 0.4) * 3.0, randf_range(0.1, 0.3))
	if _chip_count % 9 == 0:
		field.spawn_fragment(surface + normal * size * 0.7, linear_velocity + (normal + CombatEffects._random_unit() * 0.5) * randf_range(4.0, 10.0),
			randf_range(0.35, 0.65) * size, self)


func _heavy_hit(at: Vector3, normal_r: Vector3, surface: Vector3, normal: Vector3, power: float, effects: CombatEffects) -> void:
	var metres := clampf(lerpf(2.6, 6.2, power) * clampf(radius / 18.0, 0.55, 1.25), 0.0, radius * 0.55)
	var r := maxf(metres / rock_scale, volume.cell * 2.2)
	metres = r * rock_scale
	_queue_crater(at + normal_r * r * 0.25, r)
	for i in 3:
		var side := normal_r.cross(CombatEffects._random_unit()).normalized() * r * randf_range(0.55, 0.85)
		_queue_crater(at + side + normal_r * r * 0.3, r * randf_range(0.5, 0.7))
	_add_wound(at - normal_r * r * 0.2, normal_r, r * 1.15, clampf(0.55 + 0.45 * power, 0.0, 1.0))
	var ore := 0.35 if ore_density > 0.0 else 0.0
	var debris := field.debris
	for i in int(2 + 3 * power):
		field.queue_effect(debris.chips.bind(surface, normal, linear_velocity, 14, metres * 0.16, 42.0, 0.9, metres * 0.6, ore))
	for i in int(5 + 5 * power):
		var side := (normal + CombatEffects._random_unit() * 0.9).normalized()
		debris.dust(surface + side * metres * 0.5, linear_velocity + side * randf_range(5.0, 16.0),
			metres * randf_range(2.2, 4.0), randf_range(2.0, 4.2), 0.55)
	for i in int(2 + 4 * power):
		var out := (normal + CombatEffects._random_unit() * 0.7).normalized()
		field.spawn_fragment(surface + out * metres * 0.8, linear_velocity + out * randf_range(5.0, 17.0),
			metres * randf_range(0.10, 0.27), self)
	if effects != null:
		for i in int(14 * power):
			effects.add_spark(surface, linear_velocity + (normal + CombatEffects._random_unit() * 0.8) * randf_range(20.0, 70.0),
				Color(1.0, 0.45, 0.15) * 4.0, randf_range(0.5, 1.4))
	debris.play(&"crack", surface, 3.0 * power, lerpf(1.25, 0.95, power))
	field.push_loose(surface, metres * 4.0, 14.0 * power, self)


func _queue_crater(p: Vector3, r: float) -> void:
	if health > 0.0 and _pending.size() < MAX_PENDING:  # a dying rock is about to be cut up
		_pending.append(Vector4(p.x, p.y, p.z, r))


func _add_wound(at: Vector3, normal_r: Vector3, r: float, heat: float) -> void:
	var slot := _wounds.size()
	if slot >= MAX_WOUNDS:
		# Reuse the coldest.
		slot = 0
		for i in MAX_WOUNDS:
			if _wound_heat[i] < _wound_heat[slot]:
				slot = i
	else:
		_wounds.append(Vector4.ZERO)
		_wound_normals.append(Vector3.UP)
		_wound_heat.append(0.0)
	_wounds[slot] = Vector4(at.x, at.y, at.z, r)
	_wound_normals[slot] = normal_r
	_wound_heat[slot] = heat
	var material := _own_material()
	material.set_shader_parameter(&"wounds", _wounds)
	material.set_shader_parameter(&"wound_normals", _wound_normals)
	material.set_shader_parameter(&"wound_heat", _wound_heat)
	material.set_shader_parameter(&"wound_count", _wounds.size())


# --- Per frame (only while something is going on) --------------------------------------------------

## Returns false once nothing is left to do.
func update(delta: float) -> bool:
	if _shrink >= 0.0:
		return _update_shrink(delta)
	if health <= 0.0 and state == State.WHOLE and radius < MIN_RADIUS * 2.0 \
			and (_job_task < 0 or WorkerThreadPool.is_task_completed(_job_task)):
		_begin_split()  # bursts: nobody needs to see its last crater first
		return false
	var busy := _cool(delta)
	busy = _update_cracks(delta) or busy
	if _job != null:
		busy = true
		if _job_task >= 0 and WorkerThreadPool.is_task_completed(_job_task):
			WorkerThreadPool.wait_for_task_completion(_job_task)
			_job_task = -1
			_queue_commit()
	elif not _pending.is_empty() and state == State.WHOLE:
		busy = true
		_start_job()
	elif health <= 0.0 and state == State.WHOLE:
		busy = true
		_begin_split()
	if state == State.CRACKING:
		busy = true
		_update_split(delta)
	return busy or has_steps(true)


func has_steps(urgent := false) -> bool:
	return not _steps.is_empty() or (not urgent and state == State.WHOLE and _hull_owner >= 0)


## Runs one small piece of main thread work.
func run_step() -> void:
	if not _steps.is_empty():
		(_steps.pop_front() as Callable).call()
	elif not _waiting_blocks.is_empty():
		# New pieces get their exact shape while they drift apart.
		var key: int = _waiting_blocks.keys()[0]
		_update_block(key, _waiting_blocks[key])
	elif _hull_owner >= 0:
		remove_shape_owner(_hull_owner)
		_hull_owner = -1


func _cool(delta: float) -> bool:
	var hot := false
	for i in _wound_heat.size():
		if _wound_heat[i] > 0.0:
			# Bright for a moment, then a long dull afterglow.
			_wound_heat[i] = maxf(_wound_heat[i] - delta * (0.05 + 0.26 * _wound_heat[i]), 0.0)
			hot = true
	if hot:
		_material.set_shader_parameter(&"wound_heat", _wound_heat)
	return hot


func _start_job() -> void:
	_job = DigJob.new()
	_job.volume = volume
	_job.craters = _pending
	_job.noise = _noise
	_job.block = _block
	_pending = []
	# Low priority jobs never fill the pool, so the physics step does not wait behind them.
	_job_task = WorkerThreadPool.add_task(_job.run, false, "Asteroid dig")


func _queue_commit() -> void:
	var job := _job
	if job.meshes.is_empty():
		_steps.append(func() -> void: _job = null)
		return
	if _chunk_nodes.is_empty():
		# First damage: switch from the shared whole-rock mesh to one node per chunk, still hidden.
		var keys := variant.chunk_meshes.keys()
		for i in range(0, keys.size(), 3):
			_steps.append(func() -> void:
				for key: int in keys.slice(i, i + 3):
					_add_chunk(key, variant.chunk_meshes[key], false))
	var ready: Dictionary[int, ArrayMesh] = {}
	for key in job.meshes:
		var out := job.meshes[key]
		_steps.append(func() -> void: ready[key] = AsteroidLibrary.make_mesh(out.arrays) if not out.is_empty() else null)
	# All chunks change in the same frame, so no seam ever shows.
	_steps.append(func() -> void:
		volume = job.volume
		for key in ready:
			if _chunk_nodes.has(key):
				_chunk_nodes[key].mesh = ready[key]
			elif ready[key] != null:
				_add_chunk(key, ready[key], true)
		if not _lod_nodes.is_empty():
			for node in _lod_nodes:
				node.queue_free()
			_lod_nodes.clear()
			for node: MeshInstance3D in _chunk_nodes.values():
				node.visible = true
		_break_off(job.removed))
	# Then collision, block by block.
	var chunks := volume.get_chunk_count()
	var count := volume.get_block_count(_block)
	var a := (job.lo.max(Vector3i.ZERO)) / _block
	var b := (job.hi / _block).min(count - Vector3i.ONE)
	var per_chunk := AsteroidVolume.CHUNK / _block
	for z in range(a.z, b.z + 1):
		for y in range(a.y, b.y + 1):
			for x in range(a.x, b.x + 1):
				var chunk := Vector3i(x, y, z) / per_chunk
				var out: Dictionary = job.meshes.get(chunk.x + (chunk.y + chunk.z * chunks.y) * chunks.x, {})
				var key := x + (y + z * count.y) * count.x
				if not out.is_empty() and out.blocks.has(key):
					var points: PackedVector3Array = out.blocks[key]
					_steps.append(func() -> void: _update_block(key, points))
				elif _owners.has(key):
					_steps.append(func() -> void: _set_block(key, null))
	_steps.append(func() -> void:
		_job = null
		field.note_dig(job.usec))


func _add_chunk(key: int, mesh: ArrayMesh, shown: bool) -> void:
	var node := _add_mesh(mesh)
	node.visible = shown
	_chunk_nodes[key] = node


## Reports ore for `cells` of rock turned to rubble.
func _break_off(cells: float) -> void:
	var volume_m3 := cells * pow(volume.cell * rock_scale, 3.0)
	if ore_density <= 0.0:
		return
	_yield_units += volume_m3 * ore_density
	if _yield_units >= 0.5 or state == State.GONE:
		field.emit_yield(ore_ware, _yield_units, _last_hit_point, get_last_shooter(), linear_velocity - _last_hit_dir * 6.0)
		_yield_units = 0.0


func get_last_shooter() -> Node:
	return instance_from_id(_last_shooter_id) as Node if _last_shooter_id != 0 and is_instance_id_valid(_last_shooter_id) else null


# --- Cracking and splitting ------------------------------------------------------------------------

func get_damage_fraction() -> float:
	return clampf(1.0 - health / max_health, 0.0, 1.0)


## Break lines become visible at a third of the damage and open up from there.
func _update_cracks(delta: float) -> bool:
	var target := clampf((get_damage_fraction() - 0.3) / 0.7, 0.0, 1.0)
	if target <= 0.0 or radius < MIN_RADIUS * 2.0:
		return false
	if _sites.is_empty():
		_choose_sites()
	if is_equal_approx(_crack_shown, target):
		return false
	_crack_shown = move_toward(_crack_shown, target, delta * (3.0 if state == State.CRACKING else 0.8))
	_own_material().set_shader_parameter(&"crack_progress", _crack_shown)
	return true


func _choose_sites() -> void:
	var count := clampi(3 + int(radius / 11.0) + randi() % 2, 3, 6)
	var lo := volume.origin
	var size := Vector3(volume.dims) * volume.cell
	for k in count:
		var best := volume.centroid
		var best_score := -1.0
		for attempt in 14:
			var p := lo + Vector3(randf(), randf(), randf()) * size
			if volume.sample(p) > -1.5:
				continue
			var score := 1e9
			for s in _sites:
				score = minf(score, s.distance_to(p))
			# Not perfectly even: real rocks break into big and small parts.
			score = randf_range(0.6, 1.0) * minf(score, 10.0)
			if score > best_score:
				best_score = score
				best = p
		_sites.append(best)
	var material := _own_material()
	material.set_shader_parameter(&"sites", _sites)
	material.set_shader_parameter(&"site_count", _sites.size())
	material.set_shader_parameter(&"warp_amount", _warp_amount())
	material.set_shader_parameter(&"warp_phase", _warp_phase)


func _warp_amount() -> float:
	return 0.045


func _begin_split() -> void:
	state = State.CRACKING
	if radius < MIN_RADIUS * 2.0:
		_burst()
		return
	if _sites.is_empty():
		_choose_sites()
	field.debris.play(&"split", global_position, 5.0, clampf(1.5 - radius * 0.015, 0.75, 1.4))
	var cells := pow(volume.solid_cells / _sites.size() * 1.9, 1.0 / 3.0)
	for i in _sites.size():
		var job := SplitJob.new()
		job.source = volume
		job.sites = _sites
		job.index = i
		job.warp_amount = _warp_amount()
		job.phase = _warp_phase
		job.refine = 2 if cells < 21.0 else 1
		job.min_volume = pow(MIN_RADIUS / rock_scale, 3.0) * 4.19
		_split_jobs.append(job)
		_split_tasks.append(WorkerThreadPool.add_task(job.run, false, "Asteroid split"))


func _update_split(delta: float) -> void:
	# Dust pressed out of the opening cracks while the pieces are being cut.
	_vent_wait -= delta
	if _vent_wait <= 0.0 and field.take_vent():
		_vent_wait = 0.05
		var dir := CombatEffects._random_unit()
		var t := volume.raycast(volume.centroid + dir * 2.4, -dir, 3.5)
		if t >= 0.0:
			var p := from_rock(volume.centroid + dir * (2.4 - t))
			var out := global_basis * dir
			field.debris.dust(p, linear_velocity + out * randf_range(3.0, 9.0), radius * randf_range(0.35, 0.7), 1.6, 0.4)
			field.debris.chips(p, out, linear_velocity, 3, radius * 0.02 + 0.1, 14.0, 0.8, radius * 0.05)
	if _split_tasks.is_empty() or not _steps.is_empty():
		return
	for task in _split_tasks:
		if not WorkerThreadPool.is_task_completed(task):
			return
	for task in _split_tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_split_tasks.clear()
	for job in _split_jobs:
		if job.piece == null:
			continue
		if job.chunks.is_empty():
			_split_small.append(job)
			continue
		var piece := AsteroidBody.new()
		_split_ready.append(piece)
		_steps.append(func() -> void: piece.setup_piece(self, job.piece))
		for key in job.chunks:
			var out := job.chunks[key]
			_steps.append(func() -> void: piece._add_chunk(key, AsteroidLibrary.make_mesh(out.arrays), true))
			piece._waiting_blocks.merge(out.blocks)
		_steps.append(func() -> void: piece._set_whole_hull(field.library.make_shape(job.hull, AsteroidVolume.HULL_BLOCK)))
		# Enter the world hidden and untouchable, one per step, so the swap itself is cheap.
		_steps.append(func() -> void:
			piece.visible = false
			piece.freeze = true
			piece.collision_layer = 0
			piece.collision_mask = 0
			piece.position = field.to_local(from_rock(piece.center))
			field.add_child(piece))
	_split_jobs.clear()
	_steps.append(_release_pieces)


## The moment of breaking: the rock disappears and its pieces take over motion and spin.
func _release_pieces() -> void:
	var pieces := _split_ready
	var com := global_position
	# Outward speeds, corrected so that the pieces together keep the momentum of the rock.
	var push: PackedVector3Array = []
	var total := 0.0
	var mean := Vector3.ZERO
	for piece in pieces:
		var out := (from_rock(piece.center) - com).normalized()
		var v := out * randf_range(0.7, 1.3) * (1.4 + 7.0 / sqrt(piece.radius)) + CombatEffects._random_unit() * 0.4
		push.append(v)
		total += piece.mass
		mean += v * piece.mass
	mean /= maxf(total, 1.0)
	for i in pieces.size():
		var piece := pieces[i]
		piece.global_transform = Transform3D(global_basis, from_rock(piece.center))
		piece.reset_physics_interpolation()
		piece.visible = true
		piece.collision_layer = collision_layer
		piece.collision_mask = collision_mask
		piece.freeze = false
		piece.linear_velocity = linear_velocity + angular_velocity.cross(piece.global_position - com) + push[i] - mean
		piece.angular_velocity = angular_velocity + CombatEffects._random_unit() * randf_range(0.05, 1.2 / sqrt(piece.radius))
		for other in pieces:
			if other != piece:
				piece.add_collision_exception_with(other)
				piece._ignored.append(other)
		piece.set_deferred(&"sleeping", false)
		field.adopt_piece(piece)
	for job in _split_small:
		var p := from_rock(job.piece.centroid)
		var r := rock_scale * pow(job.piece.get_volume() * 0.2387, 1.0 / 3.0)
		field.spawn_fragment(p, linear_velocity + (p - com).normalized() * randf_range(3.0, 7.0), r, self)
	_break_effects(1.0)
	field.on_rock_split(self, pieces)
	state = State.GONE
	field.remove_rock(self)


func _break_effects(strength: float) -> void:
	var debris := field.debris
	var ore := 0.35 if ore_density > 0.0 else 0.0
	for i in int(5 * strength):
		field.queue_effect(debris.chips.bind(global_position, Vector3.UP, linear_velocity, 14,
			clampf(radius * 0.05, 0.3, 1.6), 16.0 + radius * 0.7, 3.0, radius * 0.8, ore))
	for i in int(16 * strength):
		var dir := CombatEffects._random_unit()
		debris.dust(global_position + dir * radius * randf_range(0.2, 0.9), linear_velocity + dir * randf_range(2.0, 6.0 + radius * 0.25),
			radius * randf_range(0.7, 1.35), randf_range(2.5, 5.5), 0.5)


## Small rocks fly apart completely.
func _burst() -> void:
	state = State.GONE
	_break_effects(0.75)
	field.debris.play(&"burst", global_position, 4.0, clampf(1.25 - radius * 0.04, 0.8, 1.3))
	var count := clampi(int(radius * 2.0), 4, 8)
	for i in count:
		var out := CombatEffects._random_unit()
		field.spawn_fragment(global_position + out * radius * 0.55, linear_velocity + out * randf_range(3.0, 9.0) + _last_hit_dir * 3.0,
			radius * randf_range(0.2, 0.42), self)
	_last_hit_point = global_position
	_break_off(volume.solid_cells)
	field.on_rock_destroyed(self)
	field.remove_rock(self)


# --- Leaving ---------------------------------------------------------------------------------------

## Shrinks away smoothly (debris limit).
func retire() -> void:
	if _shrink < 0.0:
		_shrink = 1.0
		state = State.GONE
		collision_layer = 0
		collision_mask = 0
		field.wake(self)


func is_retiring() -> bool:
	return _shrink >= 0.0


func _update_shrink(delta: float) -> bool:
	_shrink -= delta / 1.4
	if _shrink <= 0.0:
		field.remove_rock(self)
		return false
	var s := smoothstep(0.0, 1.0, _shrink)
	_holder.scale = Vector3.ONE * rock_scale * maxf(s, 0.01)
	_holder.position = -center * rock_scale * s
	return true


## Collides with the other pieces of its rock from now on. Also needed before a piece is freed: the
## physics server complains about exceptions with bodies that are gone.
func end_exceptions() -> void:
	for other in _ignored:
		remove_collision_exception_with(other)
		other.remove_collision_exception_with(self)
		other._ignored.erase(self)
	_ignored.clear()


## Blocks until no worker touches this rock any more.
func finish_jobs() -> void:
	if _job_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_job_task)
		_job_task = -1
	for task in _split_tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_split_tasks.clear()
	for piece in _split_ready:
		if not piece.is_inside_tree():
			piece.free()
	_split_ready.clear()
	_steps.clear()
