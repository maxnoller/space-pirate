class_name AsteroidShape
extends RefCounted
## The outline of one asteroid variant: how far its skin is from the centre in every direction.
##
## Both the light display meshes (RockMeshGenerator) and the diggable volumes (AsteroidVolume)
## sample this one function, so a rock keeps its silhouette when it switches between them.
## Rocks are about 1 unit in radius; the body scales them to metres. Safe to use on any thread
## as long as every thread has its own instance.

var squash := Vector3.ONE
var _lumpiness := 0.0
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _crater_dirs := PackedVector3Array()
var _crater_sizes := PackedFloat32Array()
var _crater_cos := PackedFloat32Array()


func _init(shape_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	_noise.seed = shape_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.75
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_detail.seed = shape_seed + 17
	_detail.noise_type = FastNoiseLite.TYPE_CELLULAR
	_detail.frequency = 2.2
	_detail.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	squash = Vector3(rng.randf_range(0.75, 1.2), rng.randf_range(0.55, 0.95), rng.randf_range(0.8, 1.35))
	_lumpiness = rng.randf_range(0.28, 0.45)
	for i in rng.randi_range(3, 7):
		_crater_dirs.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized())
		var size := rng.randf_range(0.18, 0.5)
		_crater_sizes.append(size)
		_crater_cos.append(cos(size * 1.4))


## Height of the skin above the unit sphere in direction `n` (unit length, before the squash).
func displacement(n: Vector3) -> float:
	var disp := _noise.get_noise_3dv(n * 1.3) * _lumpiness + _detail.get_noise_3dv(n) * 0.1
	for i in _crater_dirs.size():
		var c := n.dot(_crater_dirs[i])
		if c <= _crater_cos[i]:
			continue
		var size := _crater_sizes[i]
		var x := acos(minf(c, 1.0)) / size
		if x < 1.0:
			disp -= (1.0 - x * x) * size * 0.45
		else:
			disp += sin((x - 1.0) / 0.4 * PI) * size * 0.06  # raised rim
	return disp


## Brightness of the weathered skin: hollows are darker.
static func shade_of(disp: float) -> float:
	return clampf(0.8 + disp * 1.3, 0.35, 1.1)
