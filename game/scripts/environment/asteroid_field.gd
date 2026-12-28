class_name AsteroidField
extends Node3D
## Asteroid field: a set of procedurally generated rock meshes reused for
##  - "near" rocks: individual StaticBody3D with convex collision and 2-tier distance LOD,
##  - "far" rocks: decorative MultiMesh instances in spatial chunks with 2-tier distance LOD.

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
@export_group("Keep clear")
## xyz = center, w = radius. No rocks are placed inside these spheres.
@export var clear_zones: Array[Vector4] = [Vector4(0, 0, 0, 180)]

var _material: StandardMaterial3D
var _noise_textures: Array[NoiseTexture2D] = []
var _far_med_nodes: Array[MultiMeshInstance3D] = []
var _far_lo_nodes: Array[MultiMeshInstance3D] = []
var _near_hi_nodes: Array[MeshInstance3D] = []
var _near_lo_nodes: Array[MeshInstance3D] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	_material = _make_material()
	var hi_meshes: Array[ArrayMesh] = []
	var med_meshes: Array[ArrayMesh] = []
	var lo_meshes: Array[ArrayMesh] = []
	var shapes: Array[Shape3D] = []
	var far_vars := clampi(far_variant_count, 1, variant_count)
	for i in variant_count:
		var vseed := seed + i * 101
		var hi := RockMeshGenerator.generate(vseed, 3)
		hi.surface_set_material(0, _material)
		hi_meshes.append(hi)
		var med := RockMeshGenerator.generate(vseed, 2)
		med.surface_set_material(0, _material)
		med_meshes.append(med)
		if i < far_vars:
			var lo := RockMeshGenerator.generate(vseed, 1)
			lo.surface_set_material(0, _material)
			lo_meshes.append(lo)
		shapes.append(hi.create_convex_shape(true, false))
	_spawn_near(rng, hi_meshes, med_meshes, shapes)
	_spawn_far(rng, med_meshes.slice(0, far_vars), lo_meshes)


func get_material() -> Material:
	return _material


func get_noise_textures() -> Array[NoiseTexture2D]:
	return _noise_textures


func apply_quality(vis_end: float, lod_dist: float, near_lod_dist: float) -> void:
	far_visibility = vis_end
	far_lod_distance = minf(lod_dist, vis_end)
	near_lod_distance = near_lod_dist
	for mmi in _far_med_nodes:
		mmi.visibility_range_end = far_lod_distance
	for mmi in _far_lo_nodes:
		mmi.visibility_range_begin = far_lod_distance
		mmi.visibility_range_end = far_visibility
	for mi in _near_hi_nodes:
		mi.visibility_range_end = near_lod_distance
	for mi in _near_lo_nodes:
		mi.visibility_range_begin = near_lod_distance


func _is_clear(p: Vector3, radius: float) -> bool:
	for zone in clear_zones:
		if p.distance_to(Vector3(zone.x, zone.y, zone.z)) < zone.w + radius:
			return false
	return true


## Power-law size distribution: many small rocks, few big ones.
func _random_size(rng: RandomNumberGenerator, size_range: Vector2) -> float:
	return lerpf(size_range.x, size_range.y, pow(rng.randf(), 2.6))


func _spawn_near(rng: RandomNumberGenerator, hi_meshes: Array[ArrayMesh],
		med_meshes: Array[ArrayMesh], shapes: Array[Shape3D]) -> void:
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
		var variant := rng.randi() % hi_meshes.size()
		var body := StaticBody3D.new()
		body.name = "Asteroid_%03d" % placed.size()
		body.position = p
		body.basis = Basis(_random_quat(rng))

		var mi_hi := MeshInstance3D.new()
		mi_hi.mesh = hi_meshes[variant]
		mi_hi.scale = Vector3.ONE * size
		mi_hi.visibility_range_end = near_lod_distance
		body.add_child(mi_hi)
		_near_hi_nodes.append(mi_hi)

		var mi_lo := MeshInstance3D.new()
		mi_lo.mesh = med_meshes[variant]
		mi_lo.scale = Vector3.ONE * size
		mi_lo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi_lo.visibility_range_begin = near_lod_distance
		body.add_child(mi_lo)
		_near_lo_nodes.append(mi_lo)

		var col := CollisionShape3D.new()
		col.shape = shapes[variant]
		col.scale = Vector3.ONE * size
		body.add_child(col)
		add_child(body)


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


func _make_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "Asteroid"
	m.albedo_color = Color(0.42, 0.39, 0.36)
	m.vertex_color_use_as_albedo = true
	var albedo_noise := ProceduralTextures.noise_texture(seed + 3, 0.03, false, 512, 0.35)
	var normal_noise := ProceduralTextures.noise_texture(seed + 5, 0.02, true)
	_noise_textures = [albedo_noise, normal_noise]
	m.albedo_texture = albedo_noise
	m.roughness = 0.95
	m.metallic = 0.0
	m.normal_enabled = true
	m.normal_texture = normal_noise
	m.normal_scale = 1.0
	m.uv1_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * 0.9
	return m
