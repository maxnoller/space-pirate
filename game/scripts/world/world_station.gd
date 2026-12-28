class_name WorldStation
extends Node3D
## Body of one StationState in the loaded sector: the model (or a placeholder), its collision and
## its docking ports.

## Free space needed around a station before the travel drive may run.
const TRAVEL_MARGIN := 700.0

var station: StationState
var station_id := -1
## Radius of a sphere around everything solid.
var radius := 200.0
## Ports in sector space; -Z points out of the bay.
var docks: Array[Transform3D] = []
## Ship id using each port, -1 = free.
var occupants := PackedInt32Array()

static var _shapes: Dictionary[StringName, ConcavePolygonShape3D] = {}


static func create(state: StationState) -> WorldStation:
	var node := WorldStation.new()
	node.station = state
	node.station_id = state.id
	node.name = "Station_%d" % state.id
	return node


static func model_path(type: StringName) -> String:
	return "res://assets/stations/%s.glb" % type


func _ready() -> void:
	position = station.pos
	rotation = station.rot
	var visual := ShipModel.load_model(model_path(station.type))
	if visual == null:
		visual = SpaceStation.new() if station.type == &"trade_hub" else StationBuilder.build(station.type)
	elif visual.find_children("*", "CollisionObject3D", true, false).is_empty():
		_add_model_collision(visual)
	visual.name = "Visual"
	add_child(visual)
	radius = 60.0
	for node in visual.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var box := (global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
			for i in 8:
				radius = maxf(radius, minf(box.get_endpoint(i).length(), box.size.length() * 0.5 + box.get_center().length()))
	for node in visual.find_children("Dock_*", "Node3D", true, false):
		docks.append((node as Node3D).global_transform.orthonormalized())
	if docks.is_empty():
		var out := Basis(Vector3.UP, 0.0)
		docks.append(global_transform * Transform3D(out, Vector3(0, 0, -radius)))
	occupants.resize(docks.size())
	occupants.fill(-1)


## Exact collision from the visible meshes, shared by all stations of a type.
func _add_model_collision(visual: Node3D) -> void:
	if not _shapes.has(station.type):
		var faces := PackedVector3Array()
		_collect_faces(visual, Transform3D.IDENTITY, faces)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		_shapes[station.type] = shape
	var body := StaticBody3D.new()
	body.name = "Structure"
	var node := CollisionShape3D.new()
	node.shape = _shapes[station.type]
	body.add_child(node)
	visual.add_child(body)
	body.transform = visual.transform.affine_inverse()


static func _collect_faces(node: Node, xf: Transform3D, faces: PackedVector3Array) -> void:
	if node is Node3D:
		xf = xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		faces.append_array(xf * (node as MeshInstance3D).mesh.get_faces())
	for child in node.get_children():
		_collect_faces(child, xf, faces)


## Where the centre of a ship of the given half length sits while docked at a port.
func dock_position(dock: int, half_length: float) -> Vector3:
	return docks[dock].origin - docks[dock].basis.z * (half_length + 3.0)


## Start of the straight final approach.
func approach_position(dock: int, half_length: float) -> Vector3:
	return docks[dock].origin - docks[dock].basis.z * (half_length * 3.0 + 260.0)


func occupant_dock(ship_id: int) -> int:
	return occupants.find(ship_id)


## Reserves the free port that is easiest to reach from `from`. Returns -1 if all are taken.
func reserve_dock(ship_id: int, from: Vector3) -> int:
	var own := occupant_dock(ship_id)
	if own >= 0:
		return own
	var best := -1
	var best_score := INF
	for i in docks.size():
		if occupants[i] >= 0:
			continue
		var out := -docks[i].basis.z
		var score := -out.dot((from - docks[i].origin).normalized())
		if score < best_score:
			best_score = score
			best = i
	if best >= 0:
		occupants[best] = ship_id
	return best


func release_dock(ship_id: int) -> void:
	var dock := occupant_dock(ship_id)
	if dock >= 0:
		occupants[dock] = -1
