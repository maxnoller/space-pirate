class_name StationBuilder
extends RefCounted
## Placeholder stations out of primitives, one silhouette per station type, merged into one mesh
## with a surface per material. Used until assets/stations/<type>.glb exists.
## Every Dock_* marker's local -Z points out of the port.

const EXTRA := {
	&"amber": Color(1.0, 0.5, 0.15), &"green": Color(0.35, 1.0, 0.45), &"cyan": Color(0.3, 0.85, 1.0),
}

static var _materials := {}

var _root: StaticBody3D
var _tools := {}
var _dock_count := 0


static func materials() -> Dictionary:
	if _materials.is_empty():
		_materials = SpaceStation.shared_materials().duplicate()
		for key: StringName in EXTRA:
			_materials[key] = SpaceStation._emissive(EXTRA[key], 2.2)
		_materials[&"rust"] = _tinted(Color(0.5, 0.3, 0.2))
		_materials[&"white"] = _tinted(Color(0.95, 0.95, 0.93))
		_materials[&"olive"] = _tinted(Color(0.42, 0.5, 0.36))
	return _materials


static func _tinted(color: Color) -> StandardMaterial3D:
	var m := (_materials["hull"] as StandardMaterial3D).duplicate() as StandardMaterial3D
	m.albedo_color = color
	return m


static func build(type: StringName) -> Node3D:
	var b := StationBuilder.new()
	b._root = StaticBody3D.new()
	b._root.name = "Structure"
	match type:
		&"refinery":
			b._refinery()
		&"solar_plant":
			b._solar_plant()
		&"farm":
			b._farm()
		&"shipyard":
			b._shipyard()
		_:
			b._factory()
	return b._commit()


func _refinery() -> void:
	_box(Vector3(60, 34, 190), "hull", Vector3.ZERO)
	_box(Vector3(66, 8, 150), "dark", Vector3(0, -10, 0))
	for i in 3:
		for side: float in [-1.0, 1.0]:
			var p := Vector3(side * 62.0, 4, -62 + i * 62)
			_sphere(26.0, "rust", p)
			_box(Vector3(26, 7, 7), "dark", Vector3(side * 34.0, 4, p.z))
			_torus(26.0, 28.5, "dark", p)
	for i in 4:
		var h := 70.0 + (i % 2) * 34.0
		_cyl(7.0, 9.0, h, "hull", Vector3(-15 + 10 * (i % 2) * 3, 17 + h * 0.5, -60 + i * 34))
		_cyl(5.0, 7.0, 4.0, "amber", Vector3(-15 + 10 * (i % 2) * 3, 19 + h, -60 + i * 34), false)
	_strip("window_warm", Vector3(60.6, 2.5, 120), Vector3(0, 8, 0))
	_box(Vector3(16, 90, 16), "hull", Vector3(0, -60, 0))
	_box(Vector3(70, 18, 70), "dark", Vector3(0, -110, 0))
	_docks(4, -110.0, 35.0)


func _solar_plant() -> void:
	_cyl(24, 24, 90, "hull", Vector3.ZERO)
	_cyl(12, 24, 16, "white", Vector3(0, 53, 0))
	_cyl(24.5, 24.5, 3, "window_cool", Vector3(0, 12, 0), false)
	_cyl(24.5, 24.5, 3, "window_cool", Vector3(0, -8, 0), false)
	for i in 4:
		var a := i * TAU / 4.0
		var dir := Vector3(cos(a), 0, sin(a))
		var turn := Basis(Vector3.UP, -a)
		_box(Vector3(250, 5, 5), "dark", dir * 145.0 + Vector3(0, 14, 0), turn)
		for j in 5:
			var at := dir * (62.0 + j * 46.0) + Vector3(0, 14, 0)
			for side: float in [-1.0, 1.0]:
				_box(Vector3(40, 1, 62), "solar", at + turn * Vector3(0, 0, side * 36.0), turn * Basis(Vector3.RIGHT, 0.22 * side))
	_cyl(4, 4, 50, "dark", Vector3(0, 80, 0))
	_beacon(Vector3(0, 106, 0))
	_docks(4, -34.0, 24.0)


func _farm() -> void:
	_cyl(18, 18, 200, "white", Vector3.ZERO)
	for level in 3:
		var y := -60.0 + level * 60.0
		for i in 5:
			var a := i * TAU / 5.0 + level * 0.6
			var dir := Vector3(cos(a), 0, sin(a))
			var turn := Basis(Vector3.UP, -a)
			_box(Vector3(42, 5, 5), "dark", dir * 36.0 + Vector3(0, y, 0), turn)
			_cyl(15, 15, 58, "olive", dir * 92.0 + Vector3(0, y, 0), true, turn * Basis(Vector3.BACK, PI * 0.5))
			_cyl(15.6, 15.6, 40, "green", dir * 92.0 + Vector3(0, y, 0), false, turn * Basis(Vector3.BACK, PI * 0.5), 12)
			_cyl(16.4, 16.4, 4, "white", dir * 92.0 + Vector3(0, y, 0), false, turn * Basis(Vector3.BACK, PI * 0.5))
	_sphere(27.0, "white", Vector3(0, 110, 0))
	_cyl(27.6, 27.6, 3, "window_warm", Vector3(0, 110, 0), false)
	_beacon(Vector3(0, 139, 0))
	_box(Vector3(60, 16, 60), "hull", Vector3(0, -110, 0))
	_docks(4, -110.0, 30.0)


func _factory() -> void:
	for side: float in [-1.0, 1.0]:
		_box(Vector3(46, 60, 240), "hull", Vector3(side * 58, 0, 0))
		_strip("window_cool", Vector3(46.6, 3, 200), Vector3(side * 58, 14, 0))
		_strip("window_cool", Vector3(46.6, 3, 200), Vector3(side * 58, -6, 0))
		_box(Vector3(10, 92, 10), "dark", Vector3(side * 58, 0, -126))
		_beacon(Vector3(side * 58, 48, -126))
	for i in 5:
		_box(Vector3(72, 9, 16), "dark", Vector3(0, 18 - (i % 2) * 36, -100 + i * 50))
		_box(Vector3(20, 12, 20), "rust", Vector3(0, 0, -100 + i * 50))
		_strip("amber", Vector3(20.4, 2, 12), Vector3(0, 0, -100 + i * 50))
	_box(Vector3(120, 14, 50), "white", Vector3(0, 40, 60))
	_cyl(10, 16, 40, "hull", Vector3(0, 66, 60))
	_cyl(16.4, 16.4, 3, "window_warm", Vector3(0, 49, 60), false)
	_box(Vector3(14, 70, 14), "hull", Vector3(0, -45, 0))
	_box(Vector3(60, 18, 60), "dark", Vector3(0, -88, 0))
	_docks(4, -88.0, 30.0)


func _shipyard() -> void:
	# An open frame around a hull under construction.
	for i in 6:
		var z := -150.0 + i * 60.0
		for side: float in [-1.0, 1.0]:
			_box(Vector3(9, 130, 9), "rust", Vector3(side * 75, 0, z))
		_box(Vector3(160, 9, 9), "rust", Vector3(0, 65, z))
		_box(Vector3(160, 9, 9), "rust", Vector3(0, -65, z))
		_strip("amber", Vector3(60, 1.4, 1.4), Vector3(0, 59.8, z))
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			_box(Vector3(11, 11, 320), "dark", Vector3(sx * 75, sy * 65, 0))
	_cyl(9, 22, 150, "dark", Vector3(0, -6, 10), true, Basis(Vector3.RIGHT, PI * 0.5))
	_box(Vector3(64, 5, 50), "dark", Vector3(0, -8, 50))
	_box(Vector3(18, 14, 60), "white", Vector3(0, 12, 20))
	_box(Vector3(56, 70, 90), "hull", Vector3(118, 0, 0))
	_strip("window_warm", Vector3(56.6, 3, 70), Vector3(118, 16, 0))
	_strip("window_warm", Vector3(56.6, 3, 70), Vector3(118, -4, 0))
	_beacon(Vector3(118, 37, 0))
	_box(Vector3(14, 60, 14), "hull", Vector3(118, -60, 0))
	_box(Vector3(60, 18, 60), "dark", Vector3(118, -98, 0))
	_docks(4, -98.0, 30.0, Vector3(118, 0, 0))


# --- Parts -------------------------------------------------------------------------------

## Ports around a square docking block, each with a lit collar.
func _docks(count: int, y: float, half: float, center := Vector3.ZERO) -> void:
	for i in count:
		var a := i * TAU / count
		var out := Vector3(cos(a), 0, sin(a))
		var turn := Basis.looking_at(out)
		var face := center + Vector3(0, y, 0) + out * half
		_cyl(7.5, 9.0, 10.0, "hull", face + out * 5.0, true, turn * Basis(Vector3.RIGHT, -PI * 0.5))
		_cyl(6.0, 6.0, 0.6, "cyan", face + out * 10.1, false, turn * Basis(Vector3.RIGHT, -PI * 0.5))
		for side: float in [-1.0, 1.0]:
			_box(Vector3(1.2, 1.2, 22), "dark", face + turn * Vector3(side * 13.0, 0, -11.0), turn)
			_beacon(face + turn * Vector3(side * 13.0, 0, -22.5))
		_dock_count += 1
		var marker := Marker3D.new()
		marker.name = "Dock_%d" % _dock_count
		marker.transform = Transform3D(turn, face + out * 10.5)
		_root.add_child(marker)


func _add(mesh: Mesh, material: String, xf: Transform3D) -> void:
	if not _tools.has(material):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[material] = tool
	(_tools[material] as SurfaceTool).append_from(mesh, 0, xf)


func _collide(shape: Shape3D, xf: Transform3D) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = xf
	_root.add_child(node)


func _box(size: Vector3, material: String, pos: Vector3, basis := Basis.IDENTITY) -> void:
	_strip(material, size, pos, basis)
	var shape := BoxShape3D.new()
	shape.size = size
	_collide(shape, Transform3D(basis, pos))


## A box without collision: window bands and lamps.
func _strip(material: String, size: Vector3, pos: Vector3, basis := Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(mesh, material, Transform3D(basis, pos))


func _cyl(top: float, bottom: float, height: float, material: String, pos: Vector3, collide := true,
		basis := Basis.IDENTITY, segments := 28) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	_add(mesh, material, Transform3D(basis, pos))
	if collide:
		var shape := CylinderShape3D.new()
		shape.radius = maxf(top, bottom)
		shape.height = height
		_collide(shape, Transform3D(basis, pos))


func _sphere(radius: float, material: String, pos: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 28
	mesh.rings = 14
	_add(mesh, material, Transform3D(Basis.IDENTITY, pos))
	var shape := SphereShape3D.new()
	shape.radius = radius
	_collide(shape, Transform3D(Basis.IDENTITY, pos))


func _torus(inner: float, outer: float, material: String, pos: Vector3) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 32
	mesh.ring_segments = 6
	_add(mesh, material, Transform3D(Basis.IDENTITY, pos))


func _beacon(pos: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 1.2
	mesh.height = 2.4
	mesh.radial_segments = 10
	mesh.rings = 5
	_add(mesh, "beacon", Transform3D(Basis.IDENTITY, pos))


func _commit() -> Node3D:
	var mats := materials()
	var mesh: ArrayMesh = null
	for key: String in _tools:
		var tool := _tools[key] as SurfaceTool
		tool.set_material(mats[key] if mats.has(key) else mats[StringName(key)])
		mesh = tool.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	_root.add_child(mi)
	var node := Node3D.new()
	node.add_child(_root)
	return node
