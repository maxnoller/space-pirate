extends "reference.gd"
## Where the rocks of a belt are.


## Notes near rocks instead of making them.
class NotedField extends AsteroidField:
	var near: Array[Dictionary] = []

	func _queue_rock(xf: Transform3D, variant: int, size: float, _rock_name: String, _far_index: int) -> void:
		near.append({xf = xf, variant = variant, size = size})


func _initialize() -> void:
	open("belt.bin")
	for i in 3:
		_belt(i)
	close()


func _belt(number: int) -> void:
	var field := NotedField.new()
	field.seed = 1337 if number == 0 else rng.randi_range(1000, 3000)
	field.near_region = AABB(some_vec3(500.0), Vector3(2200, 600, 1800))
	field.near_count = 70 + 10 * number
	field.far_center = some_vec3(3000.0)
	field.clear_zones = [Vector4(0, 0, 0, 180)] as Array[Vector4]
	for i in number * 2:
		var center := field.near_region.position + Vector3(rng.randf(), rng.randf(), rng.randf()) * field.near_region.size
		field.clear_zones.append(Vector4(center.x, center.y, center.z, 400.0))
	put_i64(field.seed)
	put_vec3(field.near_region.position)
	put_vec3(field.near_region.position + field.near_region.size)
	put_i64(field.near_count)
	put_vec3(field.far_center)
	put_i64(field.clear_zones.size())
	for zone in field.clear_zones:
		put_vec3(Vector3(zone.x, zone.y, zone.z))
		put_f64(zone.w)
	var placer := RandomNumberGenerator.new()
	placer.seed = field.seed
	field._place_near(placer)
	put_i64(field.near.size())
	for rock in field.near:
		_rock(rock.xf, rock.size, rock.variant)
	var meshes: Array[ArrayMesh] = []
	for i in field.far_variant_count:
		meshes.append(ArrayMesh.new())
	field._spawn_far(placer, meshes, meshes)
	put_i64(field._far_transforms.size())
	for i in field._far_transforms.size():
		var xf := field._far_transforms[i]
		_rock(xf.orthonormalized(), xf.basis.x.length(), field._far_variants[i])
	field.free()


func _rock(xf: Transform3D, size: float, variant: int) -> void:
	put_vec3(xf.origin)
	put_vec3(xf.basis.x)
	put_vec3(xf.basis.z)
	put_f64(size)
	put_i64(variant)
