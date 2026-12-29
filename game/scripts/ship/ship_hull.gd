class_name ShipHull
extends RefCounted
## The model of a ship class boiled down to one mesh (a surface per material, with LODs), its
## collision shapes and marker positions. Dozens of ships share it, so each costs a few draw
## calls and no loading. Built once per class: call `prepare_all()` behind a loading screen.

## Interior details nobody can see from outside.
const SKIPPED: Array[String] = ["Cockpit"]
## Classes without a model of their own borrow another one at a different size: [class, scale].
const STAND_INS := {
	&"skiff": [&"jackal", 0.8], &"kestrel": [&"marlin", 0.95], &"reaver": [&"jackal", 1.9], &"tern": [&"mule", 0.5],
	&"drover": [&"mule", 1.5], &"quarry": [&"burrow", 1.5], &"bastion": [&"warden", 2.0],
}


## A gun mount that turns: `xf` in ship space, `barrel_xf` in the turret's space, muzzles in the
## barrel's space.
class Turret:
	var label := ""
	var xf := Transform3D.IDENTITY
	var mesh: ArrayMesh
	var barrel_label := ""
	var barrel_xf := Transform3D.IDENTITY
	var barrel_mesh: ArrayMesh
	var muzzles: Dictionary[String, Transform3D] = {}


## Everything at rest, cargo aboard.
var mesh: ArrayMesh
## Without cargo, and without the parts that `turrets` draw. The same as `mesh` if there are none.
var empty_mesh: ArrayMesh
var body_mesh: ArrayMesh
var turrets: Array[Turret] = []
var collision: Array = []
var bounds := AABB()
var markers: Dictionary[String, Transform3D] = {}
var is_placeholder := true
## Nozzle exits in ship space and their radius.
var nozzles := PackedVector3Array()
var nozzle_radii := PackedFloat32Array()

static var _cache: Dictionary[StringName, ShipHull] = {}


static func of(ship_class: StringName) -> ShipHull:
	if not _cache.has(ship_class):
		_cache[ship_class] = _build(ship_class)
	return _cache[ship_class]


static func prepare_all() -> void:
	for ship_class: StringName in GameData.SHIP_CLASSES:
		of(ship_class)


## The model named in GameData, the one at the contract path, or a stand-in.
static func model_path(ship_class: StringName) -> String:
	var path: String = GameData.SHIP_CLASSES.get(ship_class, {}).get("model", "")
	if path.is_empty():
		path = "res://assets/ships/%s/%s.glb" % [ship_class, ship_class]
	if not ResourceLoader.exists(path) and STAND_INS.has(ship_class):
		return model_path(STAND_INS[ship_class][0])
	return path


static func model_scale(ship_class: StringName) -> float:
	if not STAND_INS.has(ship_class) or model_path(ship_class).contains("/%s/" % ship_class):
		return 1.0
	return STAND_INS[ship_class][1]


## The model as a scene, scaled and without its Col_* nodes.
static func load_scene(ship_class: StringName) -> Node3D:
	var path := model_path(ship_class)
	var root := ShipModel.load_model(path)
	if root == null:
		return null
	ModelParts.take_collision(root, path)
	root.scale = Vector3.ONE * model_scale(ship_class)
	return root


static func _build(ship_class: StringName) -> ShipHull:
	var hull := ShipHull.new()
	var root := load_scene(ship_class)
	hull.is_placeholder = root == null
	if root == null:
		root = PlaceholderShipBuilder.build()
	else:
		hull._scale_collision(ModelParts.take_collision(root, model_path(ship_class)), root.scale.x)
	hull._find_turrets(root)
	hull.mesh = _merge(root, [])
	hull.bounds = hull.mesh.get_aabb()
	hull.empty_mesh = _merge(root, ["Cargo_"]) if not root.find_children("Cargo_*", "", true, false).is_empty() else hull.mesh
	hull.body_mesh = _merge(root, ["Turret_"]) if not hull.turrets.is_empty() else hull.mesh
	hull._collect_markers(root, Transform3D.IDENTITY)
	for marker_name: String in ["Thruster_Main", "Thruster_L", "Thruster_R"]:
		var marker := root.find_child(marker_name, true, false)
		if marker != null:
			hull.nozzles.append(hull.markers[marker_name].origin)
			hull.nozzle_radii.append(ModelParts.extra(marker, "radius", 0.62 if marker_name == "Thruster_Main" else 0.3) * root.scale.x)
	root.free()
	return hull


func _scale_collision(parts: Array, by: float) -> void:
	if by == 1.0:
		collision = parts
		return
	for part: ModelParts.Part in parts:
		var copy := ModelParts.Part.new()
		copy.shape = ConvexPolygonShape3D.new()
		var points := part.shape.points
		for i in points.size():
			points[i] = part.xf * points[i] * by
		copy.shape.points = points
		collision.append(copy)


func _find_turrets(root: Node3D) -> void:
	for node in root.find_children("Turret_*", "Node3D", true, false):
		var barrel := node.find_child("Barrel_*", true, false) as Node3D
		if barrel == null:
			continue
		var turret := Turret.new()
		turret.label = node.name
		turret.xf = _transform_to(node as Node3D, root)
		turret.barrel_label = barrel.name
		turret.barrel_xf = barrel.transform
		for muzzle in barrel.find_children("Gun_Muzzle*", "Node3D", true, false):
			turret.muzzles[String(muzzle.name)] = (muzzle as Node3D).transform
		turret.mesh = _merge(node as Node3D, ["Barrel_"], true)
		turret.barrel_mesh = _merge(barrel, [], true)
		turrets.append(turret)


static func _transform_to(node: Node3D, root: Node3D) -> Transform3D:
	var xf := node.transform
	while node != root:
		node = node.get_parent() as Node3D
		xf = node.transform * xf
	return xf


## One mesh from everything below `root` except nodes whose name starts with a `without` entry.
## `local` ignores the root's own transform.
static func _merge(root: Node3D, without: Array, local := false) -> ArrayMesh:
	var tools: Dictionary[Material, SurfaceTool] = {}
	var order: Array[Material] = []
	_collect(root, root.transform.affine_inverse() if local else Transform3D.IDENTITY, tools, order, without)
	var importer := ImporterMesh.new()
	for material in order:
		var out_material := material
		var base := material as BaseMaterial3D
		if base != null and base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			out_material = ShipModel.make_glass(base)
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, tools[material].commit_to_arrays(), [], {}, out_material)
	importer.generate_lods(25.0, 60.0, [])
	return importer.get_mesh()


## Walks the model with its accumulated transform (it is not in the tree, so there are no
## global transforms).
static func _collect(node: Node, xf: Transform3D, tools: Dictionary[Material, SurfaceTool], order: Array[Material], without: Array) -> void:
	if node is Node3D:
		xf = xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var material := mi.material_override if mi.material_override != null \
				else mi.get_surface_override_material(i) if mi.get_surface_override_material(i) != null \
				else mi.mesh.surface_get_material(i)
			if not tools.has(material):
				var tool := SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[material] = tool
				order.append(material)
			tools[material].append_from(mi.mesh, i, xf)
	for child in node.get_children():
		var child_name := String(child.name)
		if child_name in SKIPPED or without.any(func(prefix: String) -> bool: return child_name.begins_with(prefix)):
			continue
		_collect(child, xf, tools, order, without)


func _collect_markers(node: Node, xf: Transform3D) -> void:
	if node is Node3D:
		xf = xf * (node as Node3D).transform
		if not node is MeshInstance3D and not node.name.begins_with("RCS_"):
			markers[String(node.name)] = xf.orthonormalized()
	for child in node.get_children():
		if not child.name.begins_with("Turret_"):
			_collect_markers(child, xf)
