class_name AsteroidField
extends Node3D
## An asteroid field: procedurally shaped rocks reused for
##  - "near" rocks: AsteroidBody nodes that collide, can be dug into, cracked, split and mined,
##  - "far" rocks: decorative MultiMesh instances in spatial chunks with 2-tier distance LOD. A far
##    rock the camera comes close to (or looks at within gun range) is swapped for an AsteroidBody.
##
## Also runs everything the rocks share: a small main thread budget for swapping in the results of
## worker jobs, the limit on loose debris, and the ore chunks.

## Rock was turned to rubble. `units` is a fraction of cargo units; the same ore also floats around
## as collectable chunks if `spawn_ore_chunks` is on, so credit either this or `ore_collected`.
signal rock_yield(ware: StringName, units: float, position: Vector3, shooter: Node)
## A ship picked up a floating ore chunk.
signal ore_collected(ware: StringName, units: int, ship: Node3D)
signal rock_split(position: Vector3, radius: float, pieces: int)
signal rock_destroyed(position: Vector3, radius: float)

const GROUP := &"asteroid_field"
## Main thread time per frame (µs) for swapping in meshes and collision; a step started just before
## the limit may overrun it a little.
const FRAME_BUDGET_USEC := 220
## Least time for steps when the updates alone use up the budget.
const MIN_STEP_USEC := 100
const LOADING_BUDGET_USEC := 5000
## Limit on loose bodies: pieces of split rocks plus fragments.
const MAX_LIVE := 60
const MAX_FRAGMENTS := 44
const FRAGMENT_LIFETIME := 75.0
const MAX_ORE_CHUNKS := 24
const MAX_PROMOTED := 48

const ORE_LOOKS: Dictionary[StringName, Color] = {
	&"ore": Color(0.68, 0.61, 0.49),
	&"ice": Color(0.66, 0.76, 0.82),
	&"silicates": Color(0.74, 0.72, 0.66),
}

@export var seed := 1337
@export var variant_count := 8
@export var far_variant_count := 4
@export_group("Near (collidable)")
@export var near_count := 70
@export var near_region := AABB(Vector3(-900, -300, -1900), Vector3(2200, 600, 1800))
@export var near_size_range := Vector2(4.0, 60.0)
@export var near_min_spacing := 25.0
@export var near_lod_distance := 1200.0
@export_group("Far (decorative)")
@export var far_count := 460
@export var far_center := Vector3(600, -150, -2800)
@export var far_radii := Vector3(7000, 650, 4000)
@export var far_size_range := Vector2(10.0, 95.0)
@export var far_inner_clear := 2000.0
## Rocks gather in drifts of about this size with empty space between them.
@export var far_drift_size := 1500.0
## Picked so that the sky behind the drone range and the planet stays fairly open.
@export var far_drift_seed := 185
@export var chunk_size := 3600.0
@export var far_lod_distance := 4800.0
@export var far_visibility := 12000.0
## Far rocks become real within this distance of the camera, and ahead of it up to gun range.
@export var promote_distance := 650.0
@export var promote_ahead := 1700.0
@export_group("Ore")
## Share of rocks that carry something worth mining.
@export_range(0.0, 1.0) var ore_share := 0.45
@export var ore_wares: Array[StringName] = [&"ore", &"ore", &"ore", &"ice"]
@export var spawn_ore_chunks := true
@export_group("Keep clear")
## xyz = center, w = radius. No rocks are placed inside these spheres.
@export var clear_zones: Array[Vector4] = [Vector4(0, 0, 0, 180)]

var library: AsteroidLibrary
var debris: AsteroidDebris
## Measured main thread cost of the last frame (µs): swapping in results and running rocks.
var last_frame_usec := 0
var last_dig_usec := 0
## Time spent reacting to hits (µs), summed up until someone resets it.
var hit_usec := 0

var _far_material: StandardMaterial3D
var _far_med_nodes: Array[MultiMeshInstance3D] = []
var _far_lo_nodes: Array[MultiMeshInstance3D] = []
var _mid_meshes: Array[ArrayMesh] = []
var _low_meshes: Array[ArrayMesh] = []

## Near rocks still waiting for their volume, drawn by a plain mesh meanwhile.
var _waiting: Array[Dictionary] = []
var _load_steps: Array[Callable] = []
var _loaded := false
var _last_process := Time.get_ticks_usec()
var _rocks: Array[AsteroidBody] = []
var _pieces: Array[AsteroidBody] = []
var _active: Array[AsteroidBody] = []
var _next_active := 0
## Pieces that only wait for their exact collision shape; done one after the other when idle.
var _refining: Array[AsteroidBody] = []
var _vent_taken := false
var _fragments: Array[AsteroidFragment] = []
var _free_fragments: Array[AsteroidFragment] = []
var _effect_queue: Array[Callable] = []

var _far_transforms: Array[Transform3D] = []
var _far_positions := PackedVector3Array()
var _far_variants := PackedInt32Array()
var _far_slots: Array[Array] = []        # [MultiMesh med, MultiMesh low, instance, centroid]
var _far_state := PackedByteArray()      # 0 = drawn, 1 = real or gone for good
var _far_cursor := 0
var _promoted: Array[AsteroidBody] = []

var _ore_chunks: Array[AsteroidOreChunk] = []
var _ore_bank: Dictionary[StringName, float] = {}
var _ships: Array[ShipController] = []


func _ready() -> void:
	add_to_group(GROUP)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	library = AsteroidLibrary.new(seed)
	library.attach_forge(self)
	debris = AsteroidDebris.new()
	debris.name = "Debris"
	debris.setup(library.noise_textures[0])
	add_child(debris)
	_far_material = _make_far_material()
	var lo_meshes: Array[ArrayMesh] = []
	var far_med: Array[ArrayMesh] = []
	var far_vars := clampi(far_variant_count, 1, variant_count)
	for i in variant_count:
		var vseed := seed + i * 101
		_mid_meshes.append(RockMeshGenerator.generate(vseed, 3))
		_low_meshes.append(RockMeshGenerator.generate(vseed, 2))
		if i < far_vars:
			var med := RockMeshGenerator.generate(vseed, 2)
			med.surface_set_material(0, _far_material)
			far_med.append(med)
			var lo := RockMeshGenerator.generate(vseed, 1)
			lo.surface_set_material(0, _far_material)
			lo_meshes.append(lo)
	_place_near(rng)
	_spawn_far(rng, far_med, lo_meshes)
	for i in MAX_FRAGMENTS:
		var fragment := AsteroidFragment.new()
		fragment.name = "Fragment_%02d" % i
		fragment.setup(self, i % library.fragment_meshes.size())
		add_child(fragment)
		_free_fragments.append(fragment)
		_fragments.append(fragment)
	for node in get_tree().root.find_children("*", "ShipController", true, false):
		_on_node_added(node)
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for body in _active:
		body.finish_jobs()
	library.shutdown()


func get_material() -> Material:
	return _far_material


## Every other material the field draws with (for ShaderWarmup).
func get_rock_material() -> Material:
	return library.rock_material


func get_batch_materials() -> Array[Material]:
	return debris.get_batch_materials()


func get_noise_textures() -> Array[NoiseTexture2D]:
	return library.noise_textures


## False while the volumes of the near rocks are still being prepared (rocks are drawn, but have
## no collision yet). Takes a second or two after entering a sector.
func is_loaded() -> bool:
	return _loaded


## Waits for the preparation right here, for loading screens and tests.
func finish_loading() -> void:
	while not _loaded:
		_update_loading(1_000_000)
		OS.delay_msec(1)


func apply_quality(vis_end: float, lod_dist: float, near_lod_dist: float) -> void:
	far_visibility = vis_end
	far_lod_distance = minf(lod_dist, vis_end)
	near_lod_distance = near_lod_dist
	for mmi in _far_med_nodes:
		mmi.visibility_range_end = far_lod_distance
	for mmi in _far_lo_nodes:
		mmi.visibility_range_begin = far_lod_distance
		mmi.visibility_range_end = far_visibility
	for body in _rocks:
		body.set_ranges(near_lod_distance, near_lod_distance)


static func set_rock_uniforms(node: GeometryInstance3D, metres: float, offset: Vector3, ware: StringName, density: float) -> void:
	node.set_instance_shader_parameter(&"rock_size", metres)
	node.set_instance_shader_parameter(&"rock_origin", offset)
	if density > 0.0:
		var look: Color = ORE_LOOKS.get(ware, Color(0.7, 0.7, 0.5))
		look.a = clampf(density * 90.0, 0.2, 0.7)
		node.set_instance_shader_parameter(&"ore", look.srgb_to_linear())
		node.set_instance_shader_parameter(&"ore_metal", 1.0 if ware == &"ore" else 0.0)


func _is_clear(p: Vector3, radius: float) -> bool:
	for zone in clear_zones:
		if p.distance_to(Vector3(zone.x, zone.y, zone.z)) < zone.w + radius:
			return false
	return true


## Power-law size distribution: many small rocks, few big ones.
func _random_size(rng: RandomNumberGenerator, size_range: Vector2) -> float:
	return lerpf(size_range.x, size_range.y, pow(rng.randf(), 2.6))


func _place_near(rng: RandomNumberGenerator) -> void:
	var placed: Array[Vector4] = []
	var attempts := 0
	while placed.size() < near_count and attempts < near_count * 40:
		attempts += 1
		var p := near_region.position + Vector3(rng.randf(), rng.randf(), rng.randf()) * near_region.size
		var size := _random_size(rng, near_size_range)
		if not _is_clear(p, size * 1.3):
			continue
		var ok := true
		for other in placed:
			if p.distance_to(Vector3(other.x, other.y, other.z)) < (size + other.w) * 1.2 + near_min_spacing:
				ok = false
				break
		if not ok:
			continue
		placed.append(Vector4(p.x, p.y, p.z, size))
		var variant := rng.randi() % variant_count
		_queue_rock(Transform3D(Basis(_random_quat(rng)), p), variant, size, "Asteroid_%03d" % placed.size(), -1)


## Which grid a rock of this size uses. Small ones are free bodies made of convex blocks.
func _request_variant(variant: int, size: float) -> AsteroidLibrary.Variant3D:
	var resolution := 48 if size < 8.0 else 72 if size < 30.0 else 96
	return library.get_variant(seed + variant * 101, resolution,
		AsteroidVolume.HULL_BLOCK if resolution == 48 else AsteroidVolume.MESH_BLOCK)


func _queue_rock(xf: Transform3D, variant: int, size: float, rock_name: String, far_index: int) -> void:
	var stand_in: MeshInstance3D = null
	if far_index < 0:
		stand_in = MeshInstance3D.new()
		stand_in.mesh = _mid_meshes[variant]
		stand_in.material_override = library.rock_material
		stand_in.transform = xf.scaled_local(Vector3.ONE * size)
		set_rock_uniforms(stand_in, size, Vector3.ZERO, &"", 0.0)
		add_child(stand_in)
	_waiting.append({xf = xf, variant = variant, size = size, name = rock_name, far = far_index,
		stand_in = stand_in, source = _request_variant(variant, size)})


## Turns finished bakes into meshes and shapes, then waiting rocks into bodies.
func _update_loading(budget_usec: int) -> void:
	var start := Time.get_ticks_usec()
	var finished := library.collect_steps()
	finished.reverse()  # taken from the back
	_load_steps = finished + _load_steps
	while not _load_steps.is_empty():
		if Time.get_ticks_usec() - start > budget_usec:
			return
		(_load_steps.pop_back() as Callable).call()
	var i := _waiting.size() - 1
	while i >= 0:
		if Time.get_ticks_usec() - start > budget_usec:
			return
		if (_waiting[i].source as AsteroidLibrary.Variant3D).ready:
			_spawn_rock(_waiting[i])
			_waiting.remove_at(i)
		i -= 1
	if _waiting.is_empty() and not _loaded:
		_loaded = true


func _spawn_rock(entry: Dictionary) -> void:
	var body := AsteroidBody.new()
	body.name = entry.name
	# The same rock carries the same ore every time the sector is visited.
	var roll := hash(Vector3i(entry.xf.origin * 10.0)) % 10007 / 10007.0
	if roll < ore_share and not ore_wares.is_empty():
		body.ore_ware = ore_wares[hash(entry.name) % ore_wares.size()]
		var volume_per_unit := float(GameData.WARES[body.ore_ware].volume) if GameData.WARES.has(body.ore_ware) else 8.0
		body.ore_density = lerpf(0.02, 0.07, roll / ore_share) / volume_per_unit
	body.transform = entry.xf
	body.far_index = entry.far
	body.setup_whole(self, entry.source, entry.size, entry.size >= 8.0, _mid_meshes[entry.variant], _low_meshes[entry.variant])
	body.set_ranges(near_lod_distance, near_lod_distance)
	add_child(body)
	_rocks.append(body)
	if entry.stand_in != null:
		(entry.stand_in as Node).queue_free()
	if entry.far >= 0:
		_promoted.append(body)
		_show_far(entry.far, false)


func _spawn_far(rng: RandomNumberGenerator, med_meshes: Array[ArrayMesh], lo_meshes: Array[ArrayMesh]) -> void:
	# chunk key -> per-variant transform lists
	var chunks := {}
	var placed := 0
	var attempts := 0
	var var_count := med_meshes.size()
	var drifts := FastNoiseLite.new()
	drifts.seed = far_drift_seed
	drifts.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	drifts.fractal_type = FastNoiseLite.FRACTAL_NONE
	drifts.frequency = 0.5 / far_drift_size
	while placed < far_count and attempts < far_count * 40:
		attempts += 1
		var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if u.length_squared() > 1.0:
			continue
		var p := far_center + u * far_radii
		if p.length() < far_inner_clear:
			continue
		if rng.randf() > smoothstep(0.0, 0.5, drifts.get_noise_3dv(p)):
			continue
		var size := _random_size(rng, far_size_range)
		if not _is_clear(p, size):
			continue
		placed += 1
		var key := Vector3i((p / chunk_size).floor())
		if not chunks.has(key):
			var lists: Array = []
			for i in var_count:
				lists.append([])
			chunks[key] = lists
		var variant := rng.randi() % var_count
		var xf := Transform3D(Basis(_random_quat(rng)).scaled(Vector3.ONE * size), p)
		(chunks[key][variant] as Array).append(xf)

	for key in chunks:
		var lists: Array = chunks[key]
		for v in lists.size():
			var xfs: Array = lists[v]
			if xfs.is_empty():
				continue
			# Place node origin at the chunk's centroid so visibility_range distance is accurate
			# for the chunk rather than measured from world origin (0,0,0).
			var centroid := Vector3.ZERO
			for xf in xfs:
				centroid += (xf as Transform3D).origin
			centroid /= float(xfs.size())

			var mm_med := MultiMesh.new()
			mm_med.transform_format = MultiMesh.TRANSFORM_3D
			mm_med.mesh = med_meshes[v]
			mm_med.instance_count = xfs.size()

			var mm_lo := MultiMesh.new()
			mm_lo.transform_format = MultiMesh.TRANSFORM_3D
			mm_lo.mesh = lo_meshes[v]
			mm_lo.instance_count = xfs.size()

			for i in xfs.size():
				var local_xf: Transform3D = xfs[i]
				_far_transforms.append(local_xf)
				_far_positions.append(local_xf.origin)
				_far_variants.append(v)
				_far_slots.append([mm_med, mm_lo, i, centroid])
				_far_state.append(0)
				local_xf.origin -= centroid
				mm_med.set_instance_transform(i, local_xf)
				mm_lo.set_instance_transform(i, local_xf)

			var mmi_med := MultiMeshInstance3D.new()
			mmi_med.name = "FarMed_%d_%d_%d_v%d" % [key.x, key.y, key.z, v]
			mmi_med.position = centroid
			mmi_med.multimesh = mm_med
			mmi_med.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi_med.visibility_range_begin = 0.0
			mmi_med.visibility_range_end = far_lod_distance
			mmi_med.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			add_child(mmi_med)
			_far_med_nodes.append(mmi_med)

			var mmi_lo := MultiMeshInstance3D.new()
			mmi_lo.name = "FarLo_%d_%d_%d_v%d" % [key.x, key.y, key.z, v]
			mmi_lo.position = centroid
			mmi_lo.multimesh = mm_lo
			mmi_lo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi_lo.visibility_range_begin = far_lod_distance
			mmi_lo.visibility_range_end = far_visibility
			mmi_lo.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			add_child(mmi_lo)
			_far_lo_nodes.append(mmi_lo)


func _random_quat(rng: RandomNumberGenerator) -> Quaternion:
	var axis := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	if axis.length_squared() < 1e-4:
		axis = Vector3.UP
	return Quaternion(axis.normalized(), rng.randf() * TAU)


func _make_far_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "Asteroid"
	m.albedo_color = Color(0.42, 0.39, 0.36)
	m.vertex_color_use_as_albedo = true
	# The same textures as asteroid.gdshader, so a far rock can turn into a real one unnoticed.
	m.albedo_texture = library.noise_textures[0]
	m.roughness = 0.95
	m.metallic = 0.0
	m.normal_enabled = true
	m.normal_texture = library.noise_textures[1]
	m.normal_scale = 1.0
	m.uv1_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * 0.9
	return m


# --- Running -----------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_vent_taken = false
	if not _loaded:
		# Up to half of the frame time, so slow machines do not need more frames than fast ones.
		_update_loading(clampi((start - _last_process) / 2, LOADING_BUDGET_USEC, 150_000))
		_last_process = Time.get_ticks_usec()
		return
	var i := _active.size() - 1
	while i >= 0:
		var body := _active[i]
		if not body.update(delta) and i < _active.size() and _active[i] == body:
			_active.remove_at(i)
			if body.has_steps() and body not in _refining:
				_refining.append(body)
		i = mini(i, _active.size()) - 1
	_update_far()
	# Worker results, one small step at a time and taking turns between rocks. What can be seen goes
	# first; the exact collision of new pieces waits until nothing else is left to do.
	# Steps always get a share of the frame, however long the updates took; otherwise many rocks
	# breaking up at once would hold each other up forever.
	var idle := 0
	var deadline := maxi(start + FRAME_BUDGET_USEC, Time.get_ticks_usec() + MIN_STEP_USEC)
	var effect_turn := false
	while Time.get_ticks_usec() < deadline:
		effect_turn = not effect_turn
		if not _effect_queue.is_empty() and (effect_turn or idle >= _active.size()):
			(_effect_queue.pop_front() as Callable).call()
			continue
		if idle >= _active.size():
			if _refining.is_empty():
				break
			if _refining[0].has_steps():
				_refining[0].run_step()
			else:
				_refining.remove_at(0)
			continue
		_next_active = (_next_active + 1) % _active.size()
		var body := _active[_next_active]
		if body.has_steps(true):
			body.run_step()
			idle = 0
		else:
			idle += 1
	if idle >= _active.size() and (not _waiting.is_empty() or library.is_baking()):
		_update_loading(maxi(FRAME_BUDGET_USEC - (Time.get_ticks_usec() - start), 0))
	last_frame_usec = Time.get_ticks_usec() - start


func _physics_process(delta: float) -> void:
	for fragment in _fragments:
		if fragment.alive:
			fragment.update(delta)
			if fragment.age > FRAGMENT_LIFETIME:
				fragment.retire()
	for piece in _pieces:
		piece.age += delta
	_update_ore(delta)


## Keeps calling AsteroidBody.update until the body has nothing left to do.
func wake(body: AsteroidBody) -> void:
	if body not in _active:
		_active.append(body)


## True once per frame: only one breaking rock at a time looks for a place to blow dust from.
func take_vent() -> bool:
	if _vent_taken:
		return false
	_vent_taken = true
	return true


func note_dig(usec: int) -> void:
	last_dig_usec = usec


func remove_rock(body: AsteroidBody) -> void:
	_active.erase(body)
	_refining.erase(body)
	_rocks.erase(body)
	_pieces.erase(body)
	_promoted.erase(body)
	body.finish_jobs()
	body.queue_free()


func get_rocks() -> Array[AsteroidBody]:
	return _rocks


func get_pieces() -> Array[AsteroidBody]:
	return _pieces


# --- Loose debris ------------------------------------------------------------------------------------

func get_live_count() -> int:
	var count := 0
	for fragment in _fragments:
		if fragment.alive and not fragment.is_retiring():
			count += 1
	for piece in _pieces:
		if not piece.is_retiring():
			count += 1
	return count


## A piece of a split rock enters the world.
func adopt_piece(piece: AsteroidBody) -> void:
	_pieces.append(piece)
	wake(piece)
	get_tree().create_timer(2.5).timeout.connect(_end_exceptions.bind(piece.get_instance_id()))
	_limit_debris()


## Fitted pieces start in contact; they ignore each other until they have drifted apart.
func _end_exceptions(piece_id: int) -> void:
	var piece := instance_from_id(piece_id) as AsteroidBody
	if piece == null:
		return
	for other in piece.get_collision_exceptions():
		piece.remove_collision_exception_with(other)


## Spreads bursts of chips and fragments over a few frames.
func queue_effect(effect: Callable) -> void:
	_effect_queue.append(effect)


func spawn_fragment(point: Vector3, velocity: Vector3, metres: float, source: AsteroidBody) -> void:
	if metres < 0.3 or _effect_queue.size() >= 24:
		return
	var ware := source.ore_ware
	var density := source.ore_density
	_effect_queue.append(func() -> void:
		if _free_fragments.is_empty():
			# Make room for the next ones, but never let everything vanish at once.
			if get_live_count() > MAX_LIVE / 2:
				_retire_oldest_fragment()
			return
		var fragment := _free_fragments.pop_back() as AsteroidFragment
		fragment.launch(point, velocity, metres, ware, density)
		_limit_debris())


func release_fragment(fragment: AsteroidFragment) -> void:
	_free_fragments.append(fragment)


func _limit_debris() -> void:
	for i in get_live_count() - MAX_LIVE:
		if _retire_oldest_fragment():
			continue
		var oldest: AsteroidBody = null
		for piece in _pieces:
			if piece.state == AsteroidBody.State.WHOLE and (oldest == null or piece.age - piece.radius > oldest.age - oldest.radius):
				oldest = piece
		if oldest != null:
			oldest.retire()


func _retire_oldest_fragment() -> bool:
	var oldest: AsteroidFragment = null
	for fragment in _fragments:
		if fragment.alive and not fragment.is_retiring() and (oldest == null or fragment.age > oldest.age):
			oldest = fragment
	if oldest != null:
		oldest.retire()
	return oldest != null


## Shoves loose bodies away from a blast.
func push_loose(point: Vector3, reach: float, speed: float, except: Node) -> void:
	for fragment in _fragments:
		if fragment.alive:
			_push(fragment, fragment.radius, point, reach, speed)
	for piece in _pieces:
		if piece != except:
			_push(piece, piece.radius, point, reach, speed)


func _push(body: RigidBody3D, body_radius: float, point: Vector3, reach: float, speed: float) -> void:
	var offset := body.global_position - point
	var gap := maxf(offset.length() - body_radius, 0.0)
	if gap < reach:
		body.apply_central_impulse(offset.normalized() * body.mass * speed * (1.0 - gap / reach) * minf(1.5 / body_radius, 1.0))


func on_rock_split(body: AsteroidBody, pieces: Array[AsteroidBody]) -> void:
	rock_split.emit(body.global_position, body.radius, pieces.size())


func on_rock_destroyed(body: AsteroidBody) -> void:
	rock_destroyed.emit(body.global_position, body.radius)


# --- Far belt ----------------------------------------------------------------------------------------

func _show_far(index: int, shown: bool) -> void:
	_far_state[index] = 0 if shown else 1
	var slot := _far_slots[index]
	var xf := _far_transforms[index]
	xf.origin -= slot[3] as Vector3
	if not shown:
		xf.basis = Basis.from_scale(Vector3.ONE * 0.0001)
	(slot[0] as MultiMesh).set_instance_transform(slot[2], xf)
	(slot[1] as MultiMesh).set_instance_transform(slot[2], xf)


## Looks at a slice of the far rocks per frame and swaps those near the camera for real ones.
func _update_far() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _far_positions.is_empty():
		return
	var eye := to_local(camera.global_position)
	var ahead := global_basis.inverse() * -camera.global_basis.z
	if _promoted.size() + _waiting.size() < MAX_PROMOTED:
		for i in mini(50, _far_positions.size()):
			_far_cursor = (_far_cursor + 1) % _far_positions.size()
			if _far_state[_far_cursor] != 0:
				continue
			var offset := _far_positions[_far_cursor] - eye
			var dist := offset.length()
			if dist > promote_ahead or (dist > promote_distance and offset.dot(ahead) < dist * 0.985):
				continue
			var xf := _far_transforms[_far_cursor]
			var size := xf.basis.x.length()
			_far_state[_far_cursor] = 1  # taken; stays drawn until the body is there
			_queue_rock(xf.orthonormalized(), _far_variants[_far_cursor], size, "FarAsteroid_%04d" % _far_cursor, _far_cursor)
			break
	if _promoted.is_empty():
		return
	# Untouched ones go back once they are well out of reach.
	var body := _promoted[Engine.get_process_frames() % _promoted.size()]
	var gap := body.position.distance_to(eye)
	if not body.damaged and gap > promote_distance * 1.4 \
			and (gap > promote_ahead * 1.15 or (body.position - eye).dot(ahead) < gap * 0.96) \
			and body.position.distance_squared_to(_far_positions[body.far_index]) < 1.0:
		_show_far(body.far_index, true)
		remove_rock(body)


# --- Ore ---------------------------------------------------------------------------------------------

func emit_yield(ware: StringName, units: float, point: Vector3, shooter: Node, velocity: Vector3) -> void:
	if units <= 0.0:
		return
	rock_yield.emit(ware, units, point, shooter)
	if not spawn_ore_chunks:
		return
	# Chunks hold whole units; the rest is kept for the next hit.
	var bank: float = _ore_bank.get(ware, 0.0) + units
	var whole := int(bank)
	_ore_bank[ware] = bank - whole
	var count := clampi(ceili(whole / 4.0), 0, 4)
	for i in count:
		var share := whole / count + (1 if i < whole % count else 0)
		_spawn_ore(ware, share, point, velocity + CombatEffects._random_unit() * randf_range(1.5, 5.0))


func _spawn_ore(ware: StringName, units: int, point: Vector3, velocity: Vector3) -> void:
	if _ore_chunks.size() >= MAX_ORE_CHUNKS:
		# Full: put it into the nearest chunk of the same kind instead of losing it.
		for chunk in _ore_chunks:
			if chunk.ware == ware:
				chunk.units += units
				return
		_remove_ore(_ore_chunks[0])
	var chunk := AsteroidOreChunk.new()
	chunk.ware = ware
	chunk.units = units
	chunk.velocity = velocity
	chunk.spin = CombatEffects._random_unit() * randf_range(0.4, 1.6)
	chunk.setup(library)
	add_child(chunk)
	chunk.global_position = point
	chunk.reset_physics_interpolation()
	_ore_chunks.append(chunk)


func _remove_ore(chunk: AsteroidOreChunk) -> void:
	_ore_chunks.erase(chunk)
	chunk.queue_free()


func _update_ore(delta: float) -> void:
	for i in range(_ore_chunks.size() - 1, -1, -1):
		var chunk := _ore_chunks[i]
		var ship := chunk.advance(delta, _ships)
		if ship != null:
			ore_collected.emit(chunk.ware, chunk.units, ship)
			debris.play(&"collect", chunk.global_position, -4.0)
			_remove_ore(chunk)
		elif chunk.age > AsteroidOreChunk.LIFETIME:
			_remove_ore(chunk)


func _on_node_added(node: Node) -> void:
	if node is ShipController:
		_ships.append(node as ShipController)
		node.tree_exiting.connect(func() -> void: _ships.erase(node), CONNECT_ONE_SHOT)
