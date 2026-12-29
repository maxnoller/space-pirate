class_name RockMeshGenerator
extends RefCounted
## Light display meshes of an AsteroidShape: subdivided icosphere displaced by noise and craters.
## Same seed + different subdivision level = same shape at a different level of detail.


static func generate(seed: int, subdivisions: int = 3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var faces := PackedInt32Array()
	_icosphere(subdivisions, verts, faces)

	var shape := AsteroidShape.new(seed)
	var colors := PackedColorArray()
	colors.resize(verts.size())
	for i in verts.size():
		var n := verts[i]
		var disp := shape.displacement(n)
		verts[i] = n * (1.0 + disp) * shape.squash
		var shade := AsteroidShape.shade_of(disp)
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
