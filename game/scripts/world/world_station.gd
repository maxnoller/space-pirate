class_name WorldStation
extends Node3D
## Body of one StationState in the loaded sector: the model, its collision, the parts that turn
## and its docking ports.

## Free space needed around a station before the travel drive may run.
const TRAVEL_MARGIN := 700.0
const SPIN_RATE := 0.05  # radians per second
## Station types without a model of their own borrow the closest one.
const STAND_INS := {
	&"wafer_mill": &"factory", &"gas_works": &"refinery", &"chip_plant": &"factory", &"med_lab": &"farm",
	&"arsenal": &"factory", &"drive_works": &"shipyard", &"atelier": &"farm", &"habitat": &"trade_hub",
	&"garrison": &"shipyard", &"breaker_yard": &"shipyard", &"still": &"refinery", &"pirate_den": &"refinery",
}
const BEACON_COLORS := {
	"red": Color(1.0, 0.15, 0.1), "green": Color(0.2, 1.0, 0.4), "blue": Color(0.35, 0.65, 1.0),
	"amber": Color(1.0, 0.6, 0.2), "white": Color(0.9, 0.95, 1.0),
}

var station: StationState
var station_id := -1
## Radius of a sphere around everything solid.
var radius := 200.0
## Parking positions in sector space; -Z points out of the bay.
var docks: Array[Transform3D] = []
## Ports for medium and large ships; the others only take small ones.
var large_docks: Array[bool] = []
## What the sign at the port says.
var dock_names := PackedStringArray()
## Ship id using each port, -1 = free.
var occupants := PackedInt32Array()
## Signal lamps, drawn by EngineGlows.
var beacons: Array[Node3D] = []
var beacon_colors := PackedColorArray()

var _spins: Array[Node3D] = []


static func create(state: StationState) -> WorldStation:
	var node := WorldStation.new()
	node.station = state
	node.station_id = state.id
	node.name = "Station_%d" % state.id
	return node


static func model_path(type: StringName) -> String:
	var path := "res://assets/stations/%s.glb" % type
	return path if ResourceLoader.exists(path) else "res://assets/stations/%s.glb" % STAND_INS.get(type, &"trade_hub")


func _ready() -> void:
	position = station.pos
	rotation = station.rot
	var path := model_path(station.type)
	var visual := ShipModel.load_model(path)
	if visual == null:
		visual = SpaceStation.new()
		radius = 320.0
	else:
		var parts := ModelParts.take_collision(visual, path)
		radius = ModelParts.reach(visual, parts)
		var body := StaticBody3D.new()
		body.name = "Structure"
		ModelParts.add_shapes(body, parts)
		visual.add_child(body)
		for node in visual.find_children("Spin_*", "Node3D", true, false):
			var moving := AnimatableBody3D.new()
			moving.name = "Moving"
			moving.sync_to_physics = false
			ModelParts.add_shapes(moving, parts, String(node.name))
			node.add_child(moving)
			_spins.append(node as Node3D)
	visual.name = "Visual"
	add_child(visual)
	for node in visual.find_children("Dock_*", "Node3D", true, false):
		docks.append((node as Node3D).global_transform.orthonormalized())
		large_docks.append(not node.name.begins_with("Dock_S"))
		var parts := String(node.name).split("_")  # Dock_S_7 is signed 07, Dock_M_2 is signed M2
		var number := parts[parts.size() - 1].to_int()
		dock_names.append("%02d" % number if parts[1] == "S" else parts[1] + str(number))
	for node in visual.find_children("Light_*", "Node3D", true, false):
		beacons.append(node as Node3D)
		beacon_colors.append(BEACON_COLORS.get((node.get_meta(&"extras", {}) as Dictionary).get("color"), Color.WHITE))
	if docks.is_empty():
		docks.append(global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, -radius - 40.0)))
		large_docks.append(true)
		dock_names.append("1")
	occupants.resize(docks.size())
	occupants.fill(-1)
	set_physics_process(not _spins.is_empty())


func _physics_process(delta: float) -> void:
	for spin in _spins:
		spin.rotate_object_local(Vector3.UP, SPIN_RATE * delta)


## Where the centre of a ship of the given half length sits while docked at a port. Very long
## ships stick out a little.
func dock_position(dock: int, half_length: float) -> Vector3:
	return docks[dock].origin - docks[dock].basis.z * maxf(half_length - 26.0, 0.0)


## How far a ship has to fly straight out of a port until it is clear of the station.
func exit_distance(dock: int, half_length: float) -> float:
	var out := -docks[dock].basis.z
	var from := docks[dock].origin - global_position
	var clear := radius + half_length + 70.0
	var b := from.dot(out)
	return -b + sqrt(maxf(b * b - from.length_squared() + clear * clear, 0.0))


## Start of the straight final approach, outside of everything solid.
func approach_position(dock: int, half_length: float) -> Vector3:
	return docks[dock].origin - docks[dock].basis.z * maxf(exit_distance(dock, half_length), 200.0 + half_length * 3.0)


func occupant_dock(ship_id: int) -> int:
	return occupants.find(ship_id)


func fits(dock: int, large: bool) -> bool:
	return large_docks[dock] or not large


func count_free(large: bool) -> int:
	var free := 0
	for i in docks.size():
		free += int(occupants[i] < 0 and large_docks[i] == large)
	return free


## Reserves the free port that is easiest to reach from `from`. Returns -1 if all are taken.
func reserve_dock(ship_id: int, from: Vector3, large := false) -> int:
	var own := occupant_dock(ship_id)
	if own >= 0:
		return own
	var best := -1
	var best_score := INF
	for i in docks.size():
		if occupants[i] >= 0 or not fits(i, large):
			continue
		var out := -docks[i].basis.z
		var score := -out.dot((from - docks[i].origin).normalized())
		if large_docks[i] != large:
			score += 3.0  # leave the big bays to the big ships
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
