class_name SpaceStation
extends Node3D
## Placeholder station built from primitives: central spindle + hub, a slowly rotating
## habitat ring on spokes, docking arms, solar arrays, window bands and blinking beacons.
## Station local axis: the ring spins around +Y. Everything has collision.
## Static visual meshes are merged by material per body (Core / Ring) to minimize draw calls.

@export var ring_radius := 130.0
@export var ring_tube := 9.0
@export var ring_spin_speed := 0.05  # rad/s
@export var spindle_length := 320.0

var _ring_body: AnimatableBody3D
var _beacon_mat: StandardMaterial3D
var _beacon_lit := false
var _time := 0.0
var _mats := {}


func _ready() -> void:
	_mats = shared_materials()
	_beacon_mat = _mats["beacon"]
	var core := StaticBody3D.new()
	core.name = "Core"
	add_child(core)
	var core_batches := {}

	# Spindle + hub
	_cyl(core, core_batches, 8.0, 8.0, spindle_length, "hull", Vector3.ZERO)
	_cyl(core, core_batches, 26.0, 26.0, 50.0, "hull", Vector3.ZERO)
	_cyl(core, core_batches, 18.0, 26.0, 10.0, "hull", Vector3(0, 30, 0))
	_cyl(core, core_batches, 26.0, 18.0, 10.0, "hull", Vector3(0, -30, 0))
	for y in [-14.0, 0.0, 14.0]:
		_cyl(core, core_batches, 26.6, 26.6, 2.0, "dark", Vector3(0, y, 0), Vector3.ZERO, false)
	_cyl(core, core_batches, 26.3, 26.3, 1.2, "window_warm", Vector3(0, 7, 0), Vector3.ZERO, false)
	_cyl(core, core_batches, 26.3, 26.3, 1.2, "window_cool", Vector3(0, -7, 0), Vector3.ZERO, false)

	# Upper docking section
	var top := spindle_length * 0.5
	_cyl(core, core_batches, 16.0, 16.0, 40.0, "hull", Vector3(0, top - 60.0, 0))
	for i in 4:
		var ang := i * TAU / 4.0 + PI / 4.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		var arm_basis := Basis(Vector3.UP, -ang)
		_box(core, core_batches, Vector3(44, 7, 7), "hull", Vector3(0, top - 60.0, 0) + dir * 36.0, arm_basis)
		_box(core, core_batches, Vector3(6, 16, 16), "dark", Vector3(0, top - 60.0, 0) + dir * 60.0, arm_basis)
		_beacon(core_batches, Vector3(0, top - 60.0 + 9.0, 0) + dir * 60.0)
	_box(core, core_batches, Vector3(2, 60, 2), "dark", Vector3(0, top + 30.0, 0))
	_beacon(core_batches, Vector3(0, top + 61.0, 0))
	_beacon(core_batches, Vector3(0, -top - 2.0, 0))

	# Docking ports at the ends of the arms.
	for i in 4:
		var ang := i * TAU / 4.0 + PI / 4.0
		var out := Vector3(cos(ang), 0, sin(ang))
		var dock := Marker3D.new()
		dock.name = "Dock_%d" % (i + 1)
		dock.transform = Transform3D(Basis.looking_at(out), Vector3(0, top - 60.0, 0) + out * 63.0)
		add_child(dock)

	# Lower solar arrays
	var bottom := -spindle_length * 0.5
	_box(core, core_batches, Vector3(150, 4, 4), "dark", Vector3(0, bottom + 40.0, 0))
	for side in [-1.0, 1.0]:
		for j in 2:
			var px: float = side * (40.0 + j * 38.0)
			_box(core, core_batches, Vector3(34, 0.6, 26), "solar", Vector3(px, bottom + 40.0, 0),
				Basis(Vector3.RIGHT, deg_to_rad(20.0)))

	_commit_batches(core, "Core", core_batches)

	# Rotating ring
	_ring_body = AnimatableBody3D.new()
	_ring_body.name = "Ring"
	_ring_body.sync_to_physics = true
	add_child(_ring_body)
	var ring_batches := {}

	var torus := TorusMesh.new()
	torus.inner_radius = ring_radius - ring_tube
	torus.outer_radius = ring_radius + ring_tube
	torus.rings = 96
	torus.ring_segments = 20
	_batch_mesh(ring_batches, torus, "hull", Transform3D.IDENTITY)
	var band := TorusMesh.new()
	band.inner_radius = ring_radius + ring_tube - 0.2
	band.outer_radius = ring_radius + ring_tube + 0.6
	band.rings = 96
	band.ring_segments = 6
	_batch_mesh(ring_batches, band, "window_warm", Transform3D.IDENTITY)
	var inner_band := TorusMesh.new()
	inner_band.inner_radius = ring_radius - ring_tube - 0.6
	inner_band.outer_radius = ring_radius - ring_tube + 0.2
	inner_band.rings = 96
	inner_band.ring_segments = 6
	_batch_mesh(ring_batches, inner_band, "window_cool", Transform3D.IDENTITY)
	var segments := 36
	var seg_len := TAU * ring_radius / segments * 1.08
	for i in segments:
		var ang := i * TAU / segments
		var shape := BoxShape3D.new()
		shape.size = Vector3(ring_tube * 2.0, ring_tube * 2.0, seg_len)
		var col := CollisionShape3D.new()
		col.shape = shape
		col.transform = Transform3D(Basis(Vector3.UP, -ang), Vector3(cos(ang), 0, sin(ang)) * ring_radius)
		_ring_body.add_child(col)
	for i in 6:
		var ang := i * TAU / 6.0
		var spoke_len := ring_radius - ring_tube - 24.0
		var center := Vector3(cos(ang), 0, sin(ang)) * (24.0 + spoke_len * 0.5)
		var spoke_basis := Basis(Vector3.UP, -ang)
		var size := Vector3(spoke_len + 4.0, 5.0, 5.0) if i % 2 == 0 else Vector3(spoke_len + 4.0, 2.5, 2.5)
		_box(_ring_body, ring_batches, size, "hull" if i % 2 == 0 else "dark", center, spoke_basis)
		if i % 2 == 0:
			_beacon(ring_batches, Vector3(cos(ang), 0, sin(ang)) * ring_radius + Vector3(0, ring_tube + 0.8, 0))

	_commit_batches(_ring_body, "Ring", ring_batches)

	# A few local lights
	_omni(Vector3(0, top - 60.0, 0) + Vector3(30, 10, 30), Color(1.0, 0.75, 0.45), 4.0, 70.0)
	_omni(Vector3(30, 0, -30), Color(0.5, 0.75, 1.0), 3.0, 60.0)


func get_warmup_materials() -> Array[Material]:
	var out: Array[Material] = []
	for m in _mats.values():
		if m is Material:
			out.append(m as Material)
	return out


func _physics_process(delta: float) -> void:
	_ring_body.rotate_object_local(Vector3.UP, ring_spin_speed * delta)


func _process(delta: float) -> void:
	_time += delta
	var lit := fmod(_time, 1.6) < 0.18
	if lit != _beacon_lit:
		_beacon_lit = lit
		_beacon_mat.emission_energy_multiplier = 12.0 if lit else 0.6


static var _shared := {}


## One set of materials for every station in the game.
static func shared_materials() -> Dictionary:
	if _shared.is_empty():
		_shared = _make_materials()
	return _shared


static func _make_materials() -> Dictionary:
	var tex := ProceduralTextures.hull_panels(512, 42)
	var hull := StandardMaterial3D.new()
	hull.resource_name = "Station_Hull"
	hull.albedo_color = Color(0.78, 0.79, 0.82)
	hull.albedo_texture = tex["albedo"]
	hull.normal_enabled = true
	hull.normal_texture = tex["normal"]
	hull.normal_scale = 0.7
	hull.metallic = 0.45
	hull.roughness = 0.5
	hull.uv1_triplanar = true
	hull.uv1_scale = Vector3.ONE * 0.05
	var dark := StandardMaterial3D.new()
	dark.resource_name = "Station_Dark"
	dark.albedo_color = Color(0.16, 0.16, 0.18)
	dark.albedo_texture = tex["albedo"]
	dark.uv1_triplanar = true
	dark.uv1_scale = Vector3.ONE * 0.08
	dark.metallic = 0.7
	dark.roughness = 0.4
	var solar := StandardMaterial3D.new()
	solar.resource_name = "Station_Solar"
	solar.albedo_color = Color(0.05, 0.08, 0.2)
	solar.metallic = 0.85
	solar.roughness = 0.2
	solar.albedo_texture = tex["albedo"]
	solar.uv1_triplanar = true
	solar.uv1_scale = Vector3.ONE * 0.25
	var beacon := StandardMaterial3D.new()
	beacon.albedo_color = Color(0.1, 0.0, 0.0)
	beacon.emission_enabled = true
	beacon.emission = Color(1.0, 0.12, 0.08)
	beacon.emission_energy_multiplier = 0.6
	return {
		"hull": hull,
		"dark": dark,
		"solar": solar,
		"window_warm": _emissive(Color(1.0, 0.78, 0.45), 3.0),
		"window_cool": _emissive(Color(0.45, 0.8, 1.0), 3.0),
		"beacon": beacon,
	}


static func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.05, 0.05)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _batch_mesh(batches: Dictionary, mesh: Mesh, mat_key: String, xf: Transform3D) -> void:
	var st: SurfaceTool
	if batches.has(mat_key):
		st = batches[mat_key] as SurfaceTool
	else:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		batches[mat_key] = st
	st.append_from(mesh, 0, xf)


func _commit_batches(parent: Node3D, prefix: String, batches: Dictionary) -> void:
	for mat_key in batches:
		var key_str: String = mat_key
		var st := batches[key_str] as SurfaceTool
		var mi := MeshInstance3D.new()
		mi.name = "%s_%s" % [prefix, key_str]
		mi.mesh = st.commit()
		mi.material_override = _mats[key_str]
		if key_str == "beacon" or key_str == "window_warm" or key_str == "window_cool":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


func _cyl(parent: Node3D, batches: Dictionary, top: float, bottom: float, height: float, mat_key: String,
		pos: Vector3, rot: Vector3 = Vector3.ZERO, collide: bool = true) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 48
	var xf := Transform3D(Basis.from_euler(rot), pos)
	_batch_mesh(batches, mesh, mat_key, xf)
	if collide:
		var shape := CylinderShape3D.new()
		shape.radius = maxf(top, bottom)
		shape.height = height
		var col := CollisionShape3D.new()
		col.shape = shape
		col.transform = xf
		parent.add_child(col)


func _box(parent: Node3D, batches: Dictionary, size: Vector3, mat_key: String, pos: Vector3,
		basis: Basis = Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var xf := Transform3D(basis, pos)
	_batch_mesh(batches, mesh, mat_key, xf)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.transform = xf
	parent.add_child(col)


func _beacon(batches: Dictionary, pos: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	_batch_mesh(batches, mesh, "beacon", Transform3D(Basis.IDENTITY, pos))


func _omni(pos: Vector3, color: Color, energy: float, light_range: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.position = pos
	add_child(light)
