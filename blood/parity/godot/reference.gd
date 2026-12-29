extends SceneTree
## Base of the scripts that write what the GDScript game computes to blood/parity/data, for the Blood
## tests to compare with. Plain little-endian numbers in a fixed order: no names, no padding. The Blood
## side reads them in the same order (parity.Reader). Run them with blood/parity/make.sh.

const VERSION := 1

var out: FileAccess
var rng := RandomNumberGenerator.new()
## Cases per function: a few for the files in the repository, many for a thorough run.
var cases := int(OS.get_environment("PARITY_CASES")) if OS.has_environment("PARITY_CASES") else 200


func open(file_name: String) -> void:
	var path := OS.get_environment("PARITY_DIR").path_join(file_name)
	out = FileAccess.open(path, FileAccess.WRITE)
	if out == null:
		push_error("Cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	out.store_32(VERSION)
	out.store_32(cases)
	rng.seed = 20261229


func close() -> void:
	print("%s: %d KB" % [out.get_path().get_file(), out.get_length() / 1024])
	out.close()
	quit()


func put_f32(value: float) -> void:
	out.store_float(value)


func put_f64(value: float) -> void:
	out.store_double(value)


func put_i64(value: int) -> void:
	out.store_64(value)


func put_bool(value: bool) -> void:
	out.store_8(1 if value else 0)


func put_vec3(v: Vector3) -> void:
	out.store_float(v.x)
	out.store_float(v.y)
	out.store_float(v.z)


## Column by column.
func put_basis(b: Basis) -> void:
	put_vec3(b.x)
	put_vec3(b.y)
	put_vec3(b.z)


## Mostly ordinary values, with zeros, whole numbers and extremes mixed in.
func some_float(scale: float) -> float:
	match rng.randi() % 12:
		0:
			return 0.0
		1:
			return scale
		2:
			return -scale
		3:
			return roundf(rng.randf_range(-scale, scale))
		4:
			return rng.randf_range(-scale, scale) * 1e-4
	return rng.randf_range(-scale, scale)


func some_vec3(scale: float) -> Vector3:
	return Vector3(some_float(scale), some_float(scale), some_float(scale))


func some_direction() -> Vector3:
	return (Vector3(rng.randfn(), rng.randfn(), rng.randfn()) + Vector3(1e-6, 0, 0)).normalized()


func some_basis() -> Basis:
	return Basis(some_direction(), rng.randf_range(-PI, PI))
