class_name PlaceholderShipBuilder
extends RefCounted
## Builds a primitive-mesh stand-in for the Marlin with the node names and materials of
## the real asset (docs/asset-contract.md). Forward is -Z, up is +Y, units are meters,
## origin near the center of mass. Overall ~11 m long, ~8.6 m wingspan.


## Stand-in for any class of GameData.SHIP_CLASSES until its glb exists.
static func build_class(ship_class: StringName) -> Node3D:
	match ship_class:
		&"mule":
			return _freighter()
		&"burrow":
			return _miner()
		&"jackal":
			return _raider()
		&"warden":
			return _escort()
		&"marlin":
			return build()
	match GameData.SHIP_CLASSES.get(ship_class, {}).get("role", &"fighter"):
		&"freighter":
			return _freighter()
		&"miner":
			return _miner()
		&"escort":
			return _escort()
	return build()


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


## Long spine with a cab in front, cargo boxes along it and two engines, ~46 m.
static func _freighter() -> Node3D:
	var m := _materials()
	var paint := _std("Hull_Ochre", Color(0.62, 0.4, 0.13), 0.25, 0.5)
	var crate := _std("Hull_Crate", Color(0.3, 0.36, 0.4), 0.3, 0.6)
	var root := Node3D.new()
	root.name = "MulePlaceholder"
	_mesh(root, "Spine", _box(Vector3(3.2, 3.0, 34.0)), m["Metal_Dark"], Vector3(0, 0, 1))
	_mesh(root, "Cab", _box(Vector3(7.5, 5.5, 7.0)), paint, Vector3(0, 0.6, -18))
	_mesh(root, "CabNose", _cyl(2.0, 3.8, 3.4, 8), paint, Vector3(0, 0.2, -23), Vector3(-90, 22.5, 0), Vector3(1.0, 1.0, 0.75))
	_mesh(root, "Bridge", _box(Vector3(5.4, 1.5, 0.3)), m["Screen_Glow"], Vector3(0, 2.0, -21.55))
	_mesh(root, "CabRoof", _box(Vector3(5.0, 1.2, 5.0)), m["Hull_Light"], Vector3(0, 3.8, -17.2))
	for row in 4:
		var z := -11.0 + row * 7.6
		_mesh(root, "Frame_%d" % row, _box(Vector3(14.6, 7.8, 0.5)), m["Metal_Dark"], Vector3(0, 0, z - 3.7))
		for side: float in [-1.0, 1.0]:
			_mesh(root, "Crate_%d_%d" % [row, int(side)], _box(Vector3(5.2, 6.8, 6.6)),
				crate if (row + int(side)) % 2 == 0 else paint, Vector3(4.4 * side, 0, z))
			_mesh(root, "CrateBand_%d_%d" % [row, int(side)], _box(Vector3(5.4, 0.7, 6.7)), m["Hull_Light"], Vector3(4.4 * side, 1.6, z))
	_mesh(root, "EngineBlock", _box(Vector3(12.5, 5.6, 5.5)), m["Metal_Dark"], Vector3(0, 0, 19.3))
	for side: float in [-1.0, 1.0]:
		_engine(root, m, paint, Vector3(4.2 * side, 0, 20.5), 2.3, "L" if side < 0 else "R")
		_mesh(root, "Nav_%d" % int(side), _sphere(0.35), m["Nav_Red"] if side < 0 else m["Nav_Green"], Vector3(7.4 * side, 3.6, -3.4))
	_marker(root, "Cockpit_Eye", Vector3(0, 2.4, -22.3))
	_marker(root, "Thruster_Main", Vector3(0, 0, 22.2))
	_marker(root, "Gun_Muzzle", Vector3(0, -2.6, -24.0))
	return root


## Stubby hull with a drill boom and round ore tanks, ~34 m.
static func _miner() -> Node3D:
	var m := _materials()
	var paint := _std("Hull_Hazard", Color(0.72, 0.5, 0.08), 0.25, 0.5)
	var tank := _std("Hull_Tank", Color(0.4, 0.42, 0.42), 0.55, 0.45)
	var root := Node3D.new()
	root.name = "BurrowPlaceholder"
	_mesh(root, "Core", _box(Vector3(6.0, 6.0, 20.0)), m["Metal_Dark"], Vector3(0, 0, 2.5))
	_mesh(root, "Cab", _cyl(2.2, 3.6, 6.0, 10), paint, Vector3(0, 1.6, -9.5), Vector3(-90, 18, 0))
	_mesh(root, "Bridge", _box(Vector3(3.2, 1.2, 0.3)), m["Screen_Glow"], Vector3(0, 3.0, -12.3), Vector3(-25, 0, 0))
	_mesh(root, "Boom", _box(Vector3(1.4, 1.4, 11.0)), m["Metal_Dark"], Vector3(0, -3.0, -11.0))
	_mesh(root, "Drill", _cyl(0.2, 2.0, 3.6, 10), m["Hull_Light"], Vector3(0, -3.0, -17.2), Vector3(-90, 0, 0))
	for side: float in [-1.0, 1.0]:
		for row in 3:
			_mesh(root, "Tank_%d_%d" % [row, int(side)], _sphere(3.1, 20), tank, Vector3(5.0 * side, -0.2, -3.0 + row * 5.6))
			_mesh(root, "TankBand_%d_%d" % [row, int(side)], _torus(2.95, 3.3), paint, Vector3(5.0 * side, -0.2, -3.0 + row * 5.6), Vector3(0, 0, 90))
		_engine(root, m, paint, Vector3(3.4 * side, 0, 12.0), 1.9, "L" if side < 0 else "R")
		_mesh(root, "Nav_%d" % int(side), _sphere(0.3), m["Nav_Red"] if side < 0 else m["Nav_Green"], Vector3(3.2 * side, 3.4, 0))
	_marker(root, "Cockpit_Eye", Vector3(0, 3.4, -12.6))
	_marker(root, "Thruster_Main", Vector3(0, 0, 13.6))
	_marker(root, "Gun_Muzzle", Vector3(0, -3.0, -19.2))
	return root


## Lean black raider: a dart with forward-swept blades, ~12 m.
static func _raider() -> Node3D:
	var m := _materials()
	var paint := _std("Hull_Soot", Color(0.13, 0.125, 0.13), 0.5, 0.42)
	var accent := _std("Hull_Rust", Color(0.55, 0.13, 0.05), 0.35, 0.45)
	var root := Node3D.new()
	root.name = "JackalPlaceholder"
	_mesh(root, "Hull", _cyl(0.5, 1.25, 7.0, 6), paint, Vector3(0, 0, -1.2), Vector3(-90, 0, 0), Vector3(1.0, 1.0, 0.62))
	_mesh(root, "Beak", _cyl(0.05, 0.5, 2.0, 6), accent, Vector3(0, 0, -5.7), Vector3(-90, 0, 0), Vector3(1.0, 1.0, 0.62))
	_mesh(root, "Rear", _box(Vector3(2.9, 1.5, 3.2)), m["Metal_Dark"], Vector3(0, 0, 3.4))
	_mesh(root, "Canopy", _sphere(0.6, 16), m["Nav_Red_Dim"], Vector3(0, 0.55, -2.3), Vector3.ZERO, Vector3(0.8, 0.55, 2.0))
	for side: float in [-1.0, 1.0]:
		var name_ := "L" if side < 0 else "R"
		_mesh(root, "Blade_" + name_, _box(Vector3(4.2, 0.16, 1.7)), paint, Vector3(2.7 * side, -0.1, 2.1), Vector3(0, 28.0 * side, -9.0 * side))
		_mesh(root, "BladeEdge_" + name_, _box(Vector3(4.1, 0.2, 0.35)), accent, Vector3(2.35 * side, -0.05, 1.25), Vector3(0, 28.0 * side, -9.0 * side))
		_mesh(root, "Fin_" + name_, _box(Vector3(0.14, 1.9, 1.7)), accent, Vector3(1.4 * side, 1.0, 4.0), Vector3(20, 0, -22.0 * side))
		_mesh(root, "Gun_" + name_, _cyl(0.1, 0.13, 3.4, 8), m["Metal_Dark"], Vector3(1.35 * side, -0.35, -1.6), Vector3(-90, 0, 0))
		_marker(root, "Gun_Muzzle_" + name_, Vector3(1.35 * side, -0.35, -3.4))
		_engine(root, m, m["Metal_Dark"], Vector3(0.8 * side, 0, 4.7), 0.55, name_)
	_marker(root, "Cockpit_Eye", Vector3(0, 0.7, -2.5))
	_marker(root, "Thruster_Main", Vector3(0, 0, 5.3))
	_marker(root, "Gun_Muzzle", Vector3(0, -0.4, -6.0))
	return root


## Broad-shouldered patrol corvette, ~32 m.
static func _escort() -> Node3D:
	var m := _materials()
	var paint := _std("Hull_Navy", Color(0.12, 0.18, 0.28), 0.4, 0.4)
	var root := Node3D.new()
	root.name = "WardenPlaceholder"
	_mesh(root, "Hull", _cyl(1.6, 3.7, 20.0, 8), paint, Vector3(0, 0, -5.0), Vector3(-90, 22.5, 0), Vector3(1.15, 1.0, 0.72))
	_mesh(root, "Aft", _box(Vector3(9.5, 5.0, 10.0)), paint, Vector3(0, 0, 9.0))
	_mesh(root, "Belt", _box(Vector3(9.8, 0.8, 10.2)), m["Hull_Light"], Vector3(0, 0.9, 9.0))
	_mesh(root, "Tower", _box(Vector3(3.6, 2.4, 5.0)), m["Hull_Light"], Vector3(0, 3.4, 5.0))
	_mesh(root, "Bridge", _box(Vector3(3.1, 0.7, 0.2)), m["Screen_Glow"], Vector3(0, 3.9, 2.45))
	_mesh(root, "Mast", _cyl(0.08, 0.16, 4.0, 6), m["Metal_Dark"], Vector3(0, 6.4, 6.0))
	for side: float in [-1.0, 1.0]:
		var name_ := "L" if side < 0 else "R"
		_mesh(root, "Pylon_" + name_, _box(Vector3(5.0, 1.1, 5.4)), m["Metal_Dark"], Vector3(6.4 * side, 0, 8.0), Vector3(0, 0, -8.0 * side))
		_mesh(root, "Pod_" + name_, _capsule(1.5, 12.0), paint, Vector3(8.8 * side, -0.4, 7.0), Vector3(90, 0, 0))
		_mesh(root, "Barrel_" + name_, _cyl(0.22, 0.3, 6.0, 10), m["Metal_Dark"], Vector3(8.8 * side, -0.4, -0.8), Vector3(-90, 0, 0))
		_mesh(root, "Nav_" + name_, _sphere(0.25), m["Nav_Red"] if side < 0 else m["Nav_Green"], Vector3(10.3 * side, -0.4, 7.0))
		_marker(root, "Gun_Muzzle_" + name_, Vector3(8.8 * side, -0.4, -4.0))
		_engine(root, m, m["Metal_Dark"], Vector3(2.7 * side, 0, 13.6), 1.7, name_)
	_marker(root, "Cockpit_Eye", Vector3(0, 4.1, 2.2))
	_marker(root, "Thruster_Main", Vector3(0, 0, 15.4))
	_marker(root, "Gun_Muzzle", Vector3(0, -1.6, -15.2))
	return root


## Nozzle with a glowing throat and a Thruster_L/R marker.
static func _engine(root: Node3D, m: Dictionary, cowl: Material, pos: Vector3, radius: float, suffix: String) -> void:
	_mesh(root, "Cowl_" + suffix, _cyl(radius, radius * 0.92, radius * 1.6, 16), cowl, pos, Vector3(90, 0, 0))
	_mesh(root, "Throat_" + suffix, _cyl(radius * 0.78, radius * 0.78, 0.1, 16), m["Engine_Glow"],
		pos + Vector3(0, 0, radius * 0.82), Vector3(90, 0, 0))
	_marker(root, "Thruster_" + suffix, pos + Vector3(0, 0, radius * 0.9))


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
	d["Nav_Red_Dim"] = _emissive("Nav_Red_Dim", Color(1.0, 0.16, 0.06), 0.9)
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
