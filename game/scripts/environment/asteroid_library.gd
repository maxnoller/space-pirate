class_name AsteroidLibrary
extends RefCounted
## Everything rocks share: materials, loose fragment meshes and, per shape and grid size, a diggable
## volume with its mesh and collision blocks. Volumes are sampled on worker threads on first use;
## rocks that nobody has damaged all point at the same data.

const ROCK_SHADER := preload("res://shaders/asteroid.gdshader")
const FRAGMENT_SHAPES := 6

## Shared data of one shape at one grid size.
class Variant3D extends RefCounted:
	var shape_seed := 0
	var resolution := 48
	var block := 0
	var volume: AsteroidVolume
	## Chunk index -> mesh, in rock space.
	var chunk_meshes: Dictionary[int, ArrayMesh] = {}
	## Block index -> collision shape, in rock space.
	var shapes: Dictionary[int, Shape3D] = {}
	## The whole surface in one mesh, for undamaged rocks.
	var mesh: ArrayMesh
	var ready := false

	var task := -1
	var _chunks: Dictionary[int, Dictionary] = {}

	## Worker thread.
	func bake() -> void:
		volume = AsteroidVolume.from_shape(shape_seed, resolution)
		var count := volume.get_chunk_count()
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		for z in count.z:
			for y in count.y:
				for x in count.x:
					var out := volume.mesh_chunk(Vector3i(x, y, z), block)
					if out.is_empty():
						continue
					_chunks[x + (y + z * count.y) * count.x] = out
					var base := verts.size()
					verts.append_array(out.arrays[Mesh.ARRAY_VERTEX])
					normals.append_array(out.arrays[Mesh.ARRAY_NORMAL])
					colors.append_array(out.arrays[Mesh.ARRAY_COLOR])
					for index in out.arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
						indices.append(index + base)
		var merged := []
		merged.resize(Mesh.ARRAY_MAX)
		merged[Mesh.ARRAY_VERTEX] = verts
		merged[Mesh.ARRAY_NORMAL] = normals
		merged[Mesh.ARRAY_COLOR] = colors
		merged[Mesh.ARRAY_INDEX] = indices
		# Big enough to be felt on the main thread; the rendering server accepts it from here.
		mesh = AsteroidLibrary.make_mesh(merged)

	## Main thread, in small steps: turns the baked arrays into engine resources.
	func finish_steps(library: AsteroidLibrary) -> Array[Callable]:
		var steps: Array[Callable] = []
		for index: int in _chunks:
			var chunk := _chunks[index]
			steps.append(func() -> void: chunk_meshes[index] = AsteroidLibrary.make_mesh(chunk.arrays))
			for key: int in chunk.blocks:
				steps.append(func() -> void: shapes[key] = library.make_shape(chunk.blocks[key], block))
		steps.append(func() -> void:
			_chunks = {}
			ready = true)
		return steps


var rock_material: ShaderMaterial
var noise_textures: Array[NoiseTexture2D] = []
var fragment_meshes: Array[ArrayMesh] = []
var fragment_shapes: Array[ConvexPolygonShape3D] = []

var _variants: Dictionary[Vector2i, Variant3D] = {}
var _queued: Array[Variant3D] = []
var _forge: StaticBody3D


func _init(texture_seed: int) -> void:
	var albedo := ProceduralTextures.noise_texture(texture_seed + 3, 0.03, false, 512, 0.35)
	var normal := ProceduralTextures.noise_texture(texture_seed + 5, 0.02, true)
	var facets := _cellular(texture_seed + 9, 0.022, FastNoiseLite.RETURN_DISTANCE, true)
	var lines := _cellular(texture_seed + 11, 0.012, FastNoiseLite.RETURN_DISTANCE2_SUB, false)
	noise_textures = [albedo, normal, facets, lines]
	rock_material = ShaderMaterial.new()
	rock_material.resource_name = "AsteroidRock"
	rock_material.shader = ROCK_SHADER
	rock_material.set_shader_parameter(&"albedo_noise", albedo)
	rock_material.set_shader_parameter(&"normal_noise", normal)
	rock_material.set_shader_parameter(&"facet_normal", facets)
	rock_material.set_shader_parameter(&"crack_lines", lines)
	for i in FRAGMENT_SHAPES:
		var volume := AsteroidVolume.from_shards(texture_seed + 40 + i, 18)
		fragment_meshes.append(make_mesh(volume.mesh_chunk(Vector3i.ZERO, 0).arrays))
		var hull := ConvexPolygonShape3D.new()
		hull.points = volume.whole_hull(0.97)
		fragment_shapes.append(hull)


static func _cellular(noise_seed: int, frequency: float, kind: FastNoiseLite.CellularReturnType, as_normal: bool) -> NoiseTexture2D:
	var tex := ProceduralTextures.noise_texture(noise_seed, frequency, as_normal)
	var noise := tex.noise as FastNoiseLite
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_return_type = kind
	noise.cellular_jitter = 1.0
	noise.fractal_octaves = 3 if as_normal else 1
	noise.fractal_gain = 0.45
	if not as_normal:
		noise.domain_warp_enabled = true
		noise.domain_warp_amplitude = 14.0
		noise.domain_warp_frequency = 0.02
	else:
		tex.bump_strength = 14.0
	return tex


## Collision shapes are cooked by Jolt when a body first uses them. The forge is an empty body that
## takes them one at a time, so attaching dozens to a real rock later costs almost nothing.
func attach_forge(parent: Node) -> void:
	_forge = StaticBody3D.new()
	_forge.name = "ShapeForge"
	_forge.collision_layer = 0
	_forge.collision_mask = 0
	parent.add_child(_forge)
	_forge.create_shape_owner(_forge)


func make_shape(points: PackedVector3Array, block: int) -> Shape3D:
	var shape: Shape3D
	if block == AsteroidVolume.MESH_BLOCK:
		var soup := ConcavePolygonShape3D.new()
		soup.set_faces(points)
		shape = soup
	else:
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		shape = hull
	if _forge != null and _forge.is_inside_tree():
		_forge.shape_owner_clear_shapes(0)
		_forge.shape_owner_add_shape(0, shape)
	return shape


static func make_mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Shared data for a shape; starts baking it if needed. Check `ready` before use.
func get_variant(shape_seed: int, resolution: int, block: int) -> Variant3D:
	var key := Vector2i(shape_seed, resolution)
	if not _variants.has(key):
		var v := Variant3D.new()
		v.shape_seed = shape_seed
		v.resolution = resolution
		v.block = block
		_variants[key] = v
		_queued.append(v)
		_start_bakes()
	return _variants[key]


## Bakes take long, and Jolt runs its steps on the same threads: some always stay free for it.
func _start_bakes() -> void:
	var running := 0
	for v: Variant3D in _variants.values():
		if v.task >= 0:
			running += 1
	while not _queued.is_empty() and running < maxi(OS.get_processor_count() - 3, 1):
		var v: Variant3D = _queued.pop_front()
		v.task = WorkerThreadPool.add_task(v.bake, true, "Asteroid volume")
		running += 1


## Finished bakes, once each, as main thread work.
func collect_steps() -> Array[Callable]:
	var steps: Array[Callable] = []
	for v: Variant3D in _variants.values():
		if v.task >= 0 and WorkerThreadPool.is_task_completed(v.task):
			WorkerThreadPool.wait_for_task_completion(v.task)
			v.task = -1
			steps.append_array(v.finish_steps(self))
	_start_bakes()
	return steps


func is_baking() -> bool:
	for v: Variant3D in _variants.values():
		if not v.ready:
			return true
	return false


func shutdown() -> void:
	_queued.clear()
	for v: Variant3D in _variants.values():
		if v.task >= 0:
			WorkerThreadPool.wait_for_task_completion(v.task)
			v.task = -1
