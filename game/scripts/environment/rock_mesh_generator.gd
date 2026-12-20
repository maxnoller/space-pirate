class_name RockMeshGenerator
extends RefCounted
## Procedural asteroid meshes: subdivided icosphere displaced by fractal noise and craters.
## Same seed + different subdivision level = same shape at a different level of detail.


static func generate(seed: int, subdivisions: int = 3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var faces := PackedInt32Array()
	_icosphere(subdivisions, verts, faces)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.75
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var detail := FastNoiseLite.new()
	detail.seed = seed + 17
	detail.noise_type = FastNoiseLite.TYPE_CELLULAR
	detail.frequency = 2.2
	detail.cellular_return_type = FastNoiseLite.RETURN_DISTANCE

	var squash := Vector3(rng.randf_range(0.75, 1.2), rng.randf_range(0.55, 0.95), rng.randf_range(0.8, 1.35))
	var lumpiness := rng.randf_range(0.28, 0.45)
	var craters: Array[Vector4] = []  # xyz = direction, w = angular radius
	for i in rng.randi_range(3, 7):
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		craters.append(Vector4(dir.x, dir.y, dir.z, rng.randf_range(0.18, 0.5)))

	var colors := PackedColorArray()
	colors.resize(verts.size())
	for i in verts.size():
		var n := verts[i]
		var disp := noise.get_noise_3dv(n * 1.3) * lumpiness
		disp += detail.get_noise_3dv(n * 1.0) * 0.1
		for c in craters:
			var cdir := Vector3(c.x, c.y, c.z)
			var ang := n.angle_to(cdir)
			var x := ang / c.w
			if x < 1.0:
				disp -= (1.0 - x * x) * c.w * 0.45
			elif x < 1.4:
				disp += sin((x - 1.0) / 0.4 * PI) * c.w * 0.06  # raised rim
		verts[i] = n * (1.0 + disp) * squash
		var shade := clampf(0.8 + disp * 1.3, 0.35, 1.1)
		colors[i] = Color(shade, shade * 0.96, shade * 0.92)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in verts.size():
		st.set_color(colors[i])
		st.add_vertex(verts[i])
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		# Godot treats clockwise triangles (seen from outside) as front faces.
		var normal := (verts[b] - verts[a]).cross(verts[c] - verts[a])
		if normal.dot(verts[a] + verts[b] + verts[c]) > 0.0:
			var tmp := b
			b = c
			c = tmp
		st.add_index(a)
		st.add_index(b)
		st.add_index(c)
	st.generate_normals()
	return st.commit()


static func _icosphere(subdivisions: int, verts: PackedVector3Array, faces: PackedInt32Array) -> void:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var base := [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for v in base:
		verts.append((v as Vector3).normalized())
	faces.append_array([
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
		1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
		4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
	for _s in subdivisions:
		var cache := {}
		var next := PackedInt32Array()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			var ab := _midpoint(a, b, verts, cache)
			var bc := _midpoint(b, c, verts, cache)
			var ca := _midpoint(c, a, verts, cache)
			next.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		faces.resize(0)
		faces.append_array(next)


static func _midpoint(a: int, b: int, verts: PackedVector3Array, cache: Dictionary) -> int:
	var key := mini(a, b) * 1000003 + maxi(a, b)
	if cache.has(key):
		return cache[key]
	var idx := verts.size()
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	cache[key] = idx
	return idx
