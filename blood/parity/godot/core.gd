extends "reference.gd"
## Random numbers and vector functions of the engine itself.


func _initialize() -> void:
	open("core.bin")
	_random_numbers()
	_vectors()
	_scalars()
	close()


func _random_numbers() -> void:
	var seeds: Array[int] = [0, 1, 7, 42, 2026, 123456789, -1, -987654321, 9223372036854775807]
	put_i64(seeds.size())
	for value in seeds:
		put_i64(value)
		var r := RandomNumberGenerator.new()
		r.seed = value
		for i in cases:
			put_i64(r.randi())
			put_f64(r.randf())
			var from := some_float(5000.0)
			var to := some_float(5000.0)
			put_f64(from)
			put_f64(to)
			put_f64(r.randf_range(from, to))
			var low := rng.randi_range(-1000, 1000)
			var high := rng.randi_range(-2147483648, 2147483647) if i % 5 == 0 else low + i % 9
			put_i64(low)
			put_i64(high)
			put_i64(r.randi_range(low, high))
		put_i64(r.state)
		# The global functions: shuffles, and floats with all 53 bits.
		seed(value)
		var deck := range(52)
		deck.shuffle()
		for card: int in deck:
			put_i64(card)
		for i in cases:
			put_f64(randf_range(-1.0, 3.0))
			put_f64(randf())


func _vectors() -> void:
	for i in cases:
		var a := some_vec3(3000.0)
		var b := some_vec3(3000.0)
		var k := rng.randf()
		put_vec3(a)
		put_vec3(b)
		put_f64(k)
		put_f64(a.length())
		put_f64(a.distance_to(b))
		put_f64(a.dot(b))
		put_vec3(a.cross(b))
		put_vec3(a / (k + 0.1))
		put_vec3(a.normalized())
		put_vec3(a.limit_length(700.0))
		put_vec3(a.lerp(b, k))
		var skewed := Basis(a, b, a.cross(b) + Vector3(1, 2, 3))
		put_basis(skewed.orthonormalized())
		var axis := some_direction()
		var angle := rng.randf_range(-7.0, 7.0)
		var turn := Basis(axis, angle)
		put_vec3(axis)
		put_f64(angle)
		put_basis(turn)
		put_vec3(turn * a)
		put_vec3(turn.transposed() * a)
		put_vec3(a.rotated(axis, angle))
		var u := some_direction()
		put_vec3(u)
		put_vec3(u.slerp(axis, k))
		put_f64(u.angle_to(axis))
		var c := some_vec3(3000.0)
		put_vec3(c)
		put_vec3(Geometry3D.get_closest_point_to_segment(c, a, b))
		var near := c + some_direction() * c.length() * rng.randf_range(0.0, 3e-5)
		put_vec3(near)
		put_bool(c.is_equal_approx(near))
		var q := Quaternion(axis, angle)
		put_f32(q.x)
		put_f32(q.y)
		put_f32(q.z)
		put_f32(q.w)
		put_basis(Basis(q))
		for up: Vector3 in [Vector3.UP, Vector3.RIGHT]:
			var looking := Basis.looking_at(axis, up).get_rotation_quaternion()
			put_f32(looking.x)
			put_f32(looking.y)
			put_f32(looking.z)
			put_f32(looking.w)


func _scalars() -> void:
	for i in cases:
		var x := rng.randf_range(-8.0, 8.0)
		var y := rng.randf_range(-8.0, 8.0)
		put_f64(x)
		put_f64(y)
		put_f64(sin(x))
		put_f64(cos(x))
		put_f64(exp(x))
		put_f64(sqrt(absf(x)))
		put_f64(log(absf(x)))
		put_f64(pow(absf(x), y))
		put_f64(atan2(x, y))
		put_f64(move_toward(x, y, 3.0))
		put_f64(snappedf(x, 0.1))
		put_f64(signf(x))
		put_f64(lerpf(x, y, 0.3))
		put_i64(roundi(x))
		put_i64(roundi(roundf(y * 2.0) * 0.5))
		put_f64(rotate_toward(x, y, 0.4))
		put_f64(smoothstep(-2.0, 3.0, x))
		var whole := rng.randi() - rng.randi()
		put_i64(whole)
		put_i64(hash([whole, i, -1]))
		put_i64(hash([i, whole]))
