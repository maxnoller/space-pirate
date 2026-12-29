class_name PlaceholderShipBuilder
extends RefCounted
## Builds a primitive-mesh stand-in for the Marlin with the node names and materials of
## the real asset (docs/asset-contract.md). Forward is -Z, up is +Y, units are meters,
## origin near the center of mass. Overall ~11 m long, ~8.6 m wingspan.


static func build() -> Node3D:
	var m := _materials()
	var root := Node3D.new()
	root.name = "MarlinPlaceholder"

	# --- Fuselage ----------------------------------------------------------------
	# Capsule/cylinder axes are +Y; rotating +90° about X points +Y backward (+Z).
	var flat := Vector3(1.0, 1.0, 0.82)  # local Z scale squashes world Y after the rotation
	_mesh(root, "Hull", _capsule(0.78, 7.6), m["Hull_Red"], Vector3(0, 0, 0.4), Vector3(90, 0, 0), flat)
	_mesh(root, "Belly", _capsule(0.7, 6.4), m["Hull_Light"], Vector3(0, -0.14, 0.3), Vector3(90, 0, 0), Vector3(0.96, 1.0, 0.72))
	_mesh(root, "Nose", _cyl(0.04, 0.74, 2.6), m["Hull_Red"], Vector3(0, 0, -4.25), Vector3(-90, 0, 0), flat)
	_mesh(root, "EngineBlock", _cyl(0.92, 0.92, 2.0), m["Metal_Dark"], Vector3(0, 0, 4.0), Vector3(90, 0, 0))
	_mesh(root, "EngineCowl", _cyl(0.98, 0.98, 1.0), m["Hull_Red"], Vector3(0, 0, 3.3), Vector3(90, 0, 0))
	var nozzle := _cyl(0.62, 0.84, 0.5)
	nozzle.cap_top = false
	_mesh(root, "Nozzle", nozzle, m["Metal_Dark"], Vector3(0, 0, 5.2), Vector3(90, 0, 0))
	_mesh(root, "NozzleGlow", _cyl(0.6, 0.6, 0.04), m["Engine_Glow"], Vector3(0, 0, 5.15), Vector3(90, 0, 0))
	for side in [-1.0, 1.0]:
		_mesh(root, "Intake_%s" % ("L" if side < 0 else "R"), _cyl(0.3, 0.36, 2.6), m["Metal_Dark"],
			Vector3(0.95 * side, -0.15, 2.4), Vector3(90, 0, 0))

	# --- Wings (pivot nodes at the hinge, for future wing animation) --------------
	for side in [-1.0, 1.0]:
		var suffix := "L" if side < 0 else "R"
		var wing := Node3D.new()
		wing.name = "Wing_" + suffix
		wing.position = Vector3(0.6 * side, -0.22, 1.5)
		wing.rotation_degrees = Vector3(0, -18.0 * side, -4.0 * side)
		root.add_child(wing)
		_mesh(wing, "WingPanel_" + suffix, _box(Vector3(3.9, 0.14, 2.3)), m["Hull_Red"], Vector3(1.95 * side, 0, 0))
		_mesh(wing, "WingTip_" + suffix, _box(Vector3(0.6, 0.18, 1.5)), m["Hull_Light"], Vector3(3.75 * side, 0, 0.25))
		_mesh(wing, "NavLight_" + suffix, _sphere(0.07), m["Nav_Red"] if side < 0 else m["Nav_Green"], Vector3(4.07 * side, 0, 0.2))

	# --- Fins ------------------------------------------------------------------------
	_mesh(root, "TailFin", _box(Vector3(0.12, 1.6, 1.9)), m["Hull_Red"], Vector3(0, 1.05, 3.7), Vector3(25, 0, 0))
	_mesh(root, "TailLight", _sphere(0.06), m["Nav_White"], Vector3(0, 1.78, 4.15))
	for side in [-1.0, 1.0]:
		_mesh(root, "VentralFin_%s" % ("L" if side < 0 else "R"), _box(Vector3(0.1, 1.0, 1.3)), m["Hull_Light"],
			Vector3(0.55 * side, -0.85, 3.9), Vector3(-25, 0, 20.0 * side))

	# --- Nose cannon -------------------------------------------------------------------
	_mesh(root, "GunHousing", _box(Vector3(0.36, 0.3, 1.8)), m["Metal_Dark"], Vector3(0, -0.6, -2.6))
	_mesh(root, "GunBarrel", _cyl(0.085, 0.085, 2.8), m["Metal_Dark"], Vector3(0, -0.62, -4.0), Vector3(-90, 0, 0))
	_mesh(root, "GunMuzzleRing", _cyl(0.12, 0.12, 0.2), m["Metal_Dark"], Vector3(0, -0.62, -5.35), Vector3(-90, 0, 0))

	# --- Canopy -------------------------------------------------------------------------
	_mesh(root, "Canopy", _sphere(0.72, 32), m["Canopy_Glass"], Vector3(0, 0.7, -1.55), Vector3.ZERO, Vector3(0.95, 0.83, 2.0))
	var frame := Node3D.new()
	frame.name = "Canopy_Frame"
	root.add_child(frame)
	# Torus lies in XZ; +90° about X stands it up in XY. Scale (x, 1, z) -> world (x, ., y).
	_mesh(frame, "Hoop_Front", _torus(0.6, 0.66), m["Metal_Dark"], Vector3(0, 0.7, -1.95), Vector3(90, 0, 0), Vector3(1.03, 1.0, 0.91))
	_mesh(frame, "Hoop_Rear", _torus(0.46, 0.55), m["Metal_Dark"], Vector3(0, 0.7, -0.6), Vector3(90, 0, 0), Vector3(1.02, 1.0, 0.9))
	for side in [-1.0, 1.0]:
		_mesh(frame, "Sill_%s" % ("L" if side < 0 else "R"), _box(Vector3(0.07, 0.07, 2.9)), m["Metal_Dark"], Vector3(0.64 * side, 0.72, -1.55))

	# --- Cockpit interior ----------------------------------------------------------------
	var cockpit := Node3D.new()
	cockpit.name = "Cockpit"
	root.add_child(cockpit)
	_mesh(cockpit, "Tub", _box(Vector3(1.05, 0.06, 2.4)), m["Cockpit_Interior"], Vector3(0, 0.66, -1.55))
	_mesh(cockpit, "SeatBase", _box(Vector3(0.55, 0.12, 0.55)), m["Cockpit_Interior"], Vector3(0, 0.74, -1.05))
	_mesh(cockpit, "SeatBack", _box(Vector3(0.55, 0.8, 0.1)), m["Cockpit_Interior"], Vector3(0, 1.1, -0.78), Vector3(12, 0, 0))
	# Dash top stays ~12° below the eye line so the nose stays visible.
	_mesh(cockpit, "Dashboard", _box(Vector3(0.95, 0.14, 0.4)), m["Cockpit_Interior"], Vector3(0, 0.68, -2.35), Vector3(-15, 0, 0))
	for i in 3:
		var x := (i - 1) * 0.27
		var size := Vector2(0.2, 0.13) if i != 1 else Vector2(0.17, 0.11)
		_mesh(cockpit, "Screen_%d" % i, _quad(size), m["Screen_Glow"], Vector3(x, 0.75, -2.15), Vector3(-30, 0, 0))
	_mesh(cockpit, "Stick", _cyl(0.018, 0.018, 0.2), m["Metal_Dark"], Vector3(0, 0.72, -1.5), Vector3(10, 0, 0))
	_mesh(cockpit, "StickGrip", _sphere(0.035), m["Cockpit_Interior"], Vector3(0, 0.83, -1.52))
	for side in [-1.0, 1.0]:
		_mesh(cockpit, "SideConsole_%s" % ("L" if side < 0 else "R"), _box(Vector3(0.16, 0.12, 0.8)), m["Cockpit_Interior"],
			Vector3(0.43 * side, 0.75, -1.4))

	# --- Markers -------------------------------------------------------------------------
	_marker(root, "Cockpit_Eye", Vector3(0, 0.98, -1.35))
	_marker(root, "Thruster_Main", Vector3(0, 0, 5.45))
	_marker(root, "Gun_Muzzle", Vector3(0, -0.62, -5.5))
	return root


static func _materials() -> Dictionary:
	var d := {}
	var red := _std("Hull_Red", Color(0.6, 0.06, 0.045), 0.3, 0.32)
	red.clearcoat_enabled = true
	red.clearcoat = 0.6
	red.clearcoat_roughness = 0.15
	d["Hull_Red"] = red
	d["Hull_Light"] = _std("Hull_Light", Color(0.8, 0.78, 0.74), 0.15, 0.4)
	d["Metal_Dark"] = _std("Metal_Dark", Color(0.11, 0.11, 0.12), 0.8, 0.35)
	d["Cockpit_Interior"] = _std("Cockpit_Interior", Color(0.07, 0.07, 0.08), 0.3, 0.7)

	var glass := StandardMaterial3D.new()
	glass.resource_name = "Canopy_Glass"
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.55, 0.75, 0.85, 0.12)
	glass.metallic = 0.0
	glass.roughness = 0.04
	glass.metallic_specular = 0.9
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	glass.disable_receive_shadows = true
	d["Canopy_Glass"] = glass

	d["Engine_Glow"] = _emissive("Engine_Glow", Color(0.45, 0.7, 1.0), 3.0)
	d["Screen_Glow"] = _emissive("Screen_Glow", Color(0.25, 0.85, 1.0), 0.7)
	d["Nav_Red"] = _emissive("Nav_Red", Color(1.0, 0.1, 0.05), 5.0)
	d["Nav_Green"] = _emissive("Nav_Green", Color(0.1, 1.0, 0.25), 5.0)
	d["Nav_White"] = _emissive("Nav_White", Color(1.0, 1.0, 1.0), 4.0)
	return d


static func _std(mat_name: String, color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = mat_name
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


static func _emissive(mat_name: String, color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = mat_name
	mat.albedo_color = Color(0.02, 0.02, 0.02)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


static func _mesh(parent: Node3D, node_name: String, mesh: Mesh, mat: Material, pos: Vector3,
		rot_deg: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	parent.add_child(mi)
	return mi


static func _marker(parent: Node3D, node_name: String, pos: Vector3) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = node_name
	marker.position = pos
	parent.add_child(marker)
	return marker


static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 32
	mesh.rings = 12
	return mesh


static func _cyl(top: float, bottom: float, height: float, segments: int = 28) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 2
	return mesh


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _sphere(radius: float, segments: int = 16) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = segments
	mesh.rings = segments / 2
	return mesh


static func _torus(inner: float, outer: float) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 48
	mesh.ring_segments = 10
	return mesh


static func _quad(size: Vector2) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = size
	return mesh
