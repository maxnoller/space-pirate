class_name ShipHull
extends RefCounted
## The model of a ship class boiled down to one mesh (a surface per material, with LODs) and its
## marker positions. Dozens of ships share it, so each costs a few draw calls and no loading.
## Built once per class: call `prepare_all()` behind a loading screen.

## Interior details nobody can see from outside.
const SKIPPED: Array[String] = ["Cockpit"]

var mesh: ArrayMesh
var bounds := AABB()
var markers: Dictionary[String, Transform3D] = {}
var is_placeholder := true
## Nozzle exits in ship space and the radius of their glow.
var nozzles := PackedVector3Array()
var nozzle_radius := 0.5

static var _cache: Dictionary[StringName, ShipHull] = {}


static func of(ship_class: StringName) -> ShipHull:
	if not _cache.has(ship_class):
		_cache[ship_class] = _build(ship_class)
	return _cache[ship_class]


static func prepare_all() -> void:
	for ship_class: StringName in GameData.SHIP_CLASSES:
		of(ship_class)


## The model named in GameData, or the one at the contract path once a model has been delivered.
static func model_path(ship_class: StringName) -> String:
	var path: String = GameData.SHIP_CLASSES.get(ship_class, {}).get("model", "")
	return path if not path.is_empty() else "res://assets/ships/%s/%s.glb" % [ship_class, ship_class]


static func get_warmup_materials() -> Array[Material]:
	var out: Array[Material] = []
	for hull: ShipHull in _cache.values():
		for i in hull.mesh.get_surface_count():
			out.append(hull.mesh.surface_get_material(i))
	return out


static func _build(ship_class: StringName) -> ShipHull:
	var hull := ShipHull.new()
	var root := ShipModel.load_model(model_path(ship_class))
	hull.is_placeholder = root == null
	if root == null:
		root = PlaceholderShipBuilder.build_class(ship_class)
	var tools: Dictionary[Material, SurfaceTool] = {}
	var order: Array[Material] = []
	hull._collect(root, Transform3D.IDENTITY, tools, order)
	var importer := ImporterMesh.new()
	for material in order:
		var out_material := material
		var base := material as BaseMaterial3D
		if base != null and base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			out_material = ShipModel.make_glass(base)
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, tools[material].commit_to_arrays(), [], {}, out_material)
	importer.generate_lods(25.0, 60.0, [])
	hull.mesh = importer.get_mesh()
	hull.bounds = hull.mesh.get_aabb()
	for marker_name: String in ["Thruster_Main", "Thruster_L", "Thruster_R"]:
		if hull.markers.has(marker_name):
			hull.nozzles.append(hull.markers[marker_name].origin)
	if hull.nozzles.size() == 3 and GameData.SHIP_CLASSES[ship_class].size != "S":
		hull.nozzles.remove_at(0)  # twin engines: the main marker is only the middle between them
	if hull.nozzles.is_empty():
		hull.nozzles.append(Vector3(0.0, 0.0, hull.bounds.end.z))
	hull.nozzle_radius = clampf(minf(hull.bounds.size.x, hull.bounds.size.y) * 0.16, 0.4, 3.0)
	root.free()
	return hull


## Walks the model with its accumulated transform (it is not in the tree, so there are no
## global transforms).
func _collect(node: Node, xf: Transform3D, tools: Dictionary[Material, SurfaceTool], order: Array[Material]) -> void:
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
	elif node.get_child_count() == 0 and node is Node3D:
		markers[String(node.name)] = xf
	for child in node.get_children():
		if String(child.name) not in SKIPPED:
			_collect(child, xf, tools, order)
