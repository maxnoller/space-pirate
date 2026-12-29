extends "reference.gd"
## Rocks: noise, outlines, and volumes that are built, dug into and broken.

const RESOLUTIONS: Array[int] = [48, 72, 96, 48]


func _initialize() -> void:
	open("rock.bin")
	_noise()
	_outlines()
	_ball()
	var volumes := mini(maxi(cases / 200, 1), 40)
	put_i64(volumes)
	for i in volumes:
		_volume(1337 + 101 * i, RESOLUTIONS[i % 4] if cases > 200 else 32)
	close()


func _noise() -> void:
	for i in cases:
		var noise := FastNoiseLite.new()
		noise.seed = rng.randi_range(-1000, 100000)
		noise.frequency = rng.randf_range(0.1, 2.0)
		noise.fractal_octaves = rng.randi_range(1, 4)
		put_i64(noise.seed)
		put_f32(noise.frequency)
		put_i64(noise.fractal_octaves)
		var p := some_vec3(20.0)
		put_vec3(p)
		put_f32(noise.get_noise_3dv(p))
		noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		put_f32(noise.get_noise_3dv(p))


func _outlines() -> void:
	for i in cases / 10:
		var shape_seed := rng.randi_range(0, 100000)
		var shape := AsteroidShape.new(shape_seed)
		put_i64(shape_seed)
		put_vec3(shape.squash)
		for k in 20:
			var n := some_direction()
			put_vec3(n)
			put_f64(shape.displacement(n))


func _ball() -> void:
	var shape_seed := rng.randi_range(0, 100000)
	put_i64(shape_seed)
	var arrays := RockMeshGenerator.generate(shape_seed, 2).surface_get_arrays(0)
	put_i64((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size())
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	put_i64(points.size())
	for i in points.size():
		put_vec3(points[i])
		put_vec3(arrays[Mesh.ARRAY_NORMAL][i])
		put_f32(arrays[Mesh.ARRAY_COLOR][i].r)


func _volume(shape_seed: int, resolution: int) -> void:
	put_i64(shape_seed)
	put_i64(resolution)
	var volume := AsteroidVolume.from_shape(shape_seed, resolution)
	_describe(volume)
	volume = volume.duplicate_volume()
	var noise := FastNoiseLite.new()
	noise.frequency = 1.0
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.seed = rng.randi_range(0, 1000000)
	put_i64(noise.seed)
	for round in 6:
		var craters := rng.randi_range(1, 5)
		put_i64(craters)
		var dirty: Array[Vector3i] = []
		var removed := 0.0
		# All on one side: the game takes a rock for a crumb if craters are all around it.
		var toward := some_direction()
		for i in craters:
			var dir := (toward + some_direction() * 0.4).normalized()
			var t := volume.raycast(dir * 2.2, -dir, 3.0)
			var center := dir * (2.2 - t)
			var radius := volume.cell * rng.randf_range(1.5, 5.0)
			put_vec3(center)
			put_f64(radius)
			removed += volume.carve(center, radius, noise, 0.32, dirty)
		if not dirty.is_empty():
			removed += volume.drop_floaters(dirty[0] - Vector3i.ONE * 2, dirty[1] + Vector3i.ONE * 2)
		put_f64(removed)
		put_f64(volume.solid_cells)
	_describe(volume)
	var sites := PackedVector3Array()
	for i in rng.randi_range(3, 6):
		sites.append(some_direction() * rng.randf_range(0.2, 0.7))
	put_i64(sites.size())
	for site in sites:
		put_vec3(site)
	var phase := rng.randf() * 6.0
	put_f64(phase)
	for i in sites.size():
		var refine := 1 + i % 2
		put_i64(refine)
		var piece := volume.extract_piece(sites, i, 0.045, phase, refine)
		put_bool(piece != null)
		if piece != null:
			_describe(piece)
			_mesh(piece)


func _describe(volume: AsteroidVolume) -> void:
	for n: int in [volume.dims.x, volume.dims.y, volume.dims.z]:
		put_i64(n)
	put_vec3(volume.origin)
	put_f64(volume.cell)
	put_f64(volume.solid_cells)
	put_vec3(volume.centroid)
	put_i64(cases)
	for i in cases:
		var at := rng.randi() % volume.field.size()
		# Mostly near the surface.
		for attempt in 8:
			if absf(volume.field[at]) < 3.0:
				break
			at = rng.randi() % volume.field.size()
		put_i64(at)
		put_f32(volume.field[at])
		put_f32(volume.skin[at])
		put_i64(volume.shade[at])


func _mesh(volume: AsteroidVolume) -> void:
	var count := volume.get_chunk_count()
	for n: int in [count.x, count.y, count.z]:
		put_i64(n)
	for z in count.z:
		for y in count.y:
			for x in count.x:
				var mesh := volume.mesh_chunk(Vector3i(x, y, z), 0)
				if mesh.is_empty():
					put_i64(0)
					continue
				var points: PackedVector3Array = mesh.arrays[Mesh.ARRAY_VERTEX]
				var normals: PackedVector3Array = mesh.arrays[Mesh.ARRAY_NORMAL]
				var colors: PackedColorArray = mesh.arrays[Mesh.ARRAY_COLOR]
				var indices: PackedInt32Array = mesh.arrays[Mesh.ARRAY_INDEX]
				put_i64(points.size())
				put_i64(indices.size())
				var i := rng.randi() % points.size()
				put_i64(i)
				put_vec3(points[i])
				put_vec3(normals[i])
				put_f32(colors[i].r)
				put_f32(colors[i].g)
				for k in 6:
					var at := rng.randi() % indices.size()
					put_i64(at)
					put_i64(indices[at])
