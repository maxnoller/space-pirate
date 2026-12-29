extends "reference.gd"
## Rays against the real collision shapes, and ships thrown at things: what the physics engine makes of it.

const SHIPS: Array[StringName] = [
	&"mule", &"burrow", &"jackal", &"warden", &"skiff", &"tern", &"drover", &"quarry", &"reaver", &"bastion",
]
## The trade hub is missing: Godot's importer breaks its wheel.
const STATIONS: Array[StringName] = [&"solar_plant", &"refinery", &"farm", &"factory", &"shipyard"]
const TICKS := 60

var bodies: Array[Node3D] = []
var throws: Array[Throw] = []
var tick := 0


func _initialize() -> void:
	open("collide.bin")


func _build() -> void:
	for ship_class in SHIPS + SHIPS:
		var ship := Thrown.of(ship_class)
		ship.freeze = true
		_put(ship, Vector3(rng.randf_range(-120, 120), rng.randf_range(-120, 120), rng.randf_range(-120, 120)), true)
	for i in STATIONS.size():
		_put(_station(STATIONS[i], i), Vector3(4000.0 * (i + 1), 300.0, -2000.0 * i), false)
	_put(JumpGate.create({to = 1, pos = Vector3(-6000, 0, 0)}, ""), Vector3(-6000, 100, 0), true)
	for i in cases:
		throws.append(_throw(Vector3(i % 20, 5 + i / 400, i / 20 % 20) * 3000.0, i))


func _physics_process(_delta: float) -> bool:
	tick += 1
	if tick == 1:
		_build()
	elif tick == 4:
		_rays()
		for throw in throws:
			throw.start()
	elif tick > 4 and tick <= 4 + TICKS:
		for throw in throws:
			throw.watch(tick - 4)
	elif tick == 5 + TICKS:
		put_i64(throws.size())
		for throw in throws:
			out.store_buffer(throw.file.data_array)
		close()
	return false


func _station(type: StringName, id: int) -> WorldStation:
	var state := StationState.new()
	state.type = type
	state.id = id
	var node := WorldStation.create(state)
	node.ready.connect(func() -> void: node.set_physics_process(false))
	return node


func _put(node: Node3D, at: Vector3, turned: bool) -> void:
	root.add_child(node)
	node.global_transform = Transform3D(Basis(some_quaternion()) if turned else Basis.IDENTITY, at)
	bodies.append(node)


func some_quaternion() -> Quaternion:
	return Quaternion(some_direction(), rng.randf_range(-PI, PI)).normalized()


func _rays() -> void:
	put_i64(bodies.size())
	for body in bodies:
		_name(body)
		put_vec3(body.global_position)
		_quat(body.global_basis.get_rotation_quaternion())
	var query := PhysicsRayQueryParameters3D.new()
	put_i64(cases)
	for i in cases:
		var target := bodies[rng.randi() % bodies.size()]
		var size: float = target.get_half_length() if target is ShipController else target.radius
		query.from = target.global_position + some_direction() * size * rng.randf_range(0.1, 1.8)
		query.to = target.global_position + some_direction() * size * rng.randf_range(0.0, 0.9)
		if rng.randf() < 0.7:
			query.to += (query.to - query.from) * rng.randf()
		var ignored := rng.randf() < 0.1 and target is ShipController
		query.exclude = [(target as ShipController).get_rid()] if ignored else []
		put_vec3(query.from)
		put_vec3(query.to)
		put_i64(bodies.find(target) if ignored else -1)
		for inside: bool in [true, false]:
			query.hit_from_inside = inside
			var hit := root.world_3d.direct_space_state.intersect_ray(query)
			put_bool(not hit.is_empty())
			if not hit.is_empty():
				put_i64(bodies.find(_owner_of(hit.collider)))
				put_vec3(hit.position)
				put_vec3(hit.normal)


func _name(body: Node3D) -> void:
	put_text(body.ship_class if body is ShipController else body.station.type if body is WorldStation else "gate")


func put_text(text: String) -> void:
	var bytes := text.to_utf8_buffer()
	put_i64(bytes.size())
	out.store_buffer(bytes)


func _quat(q: Quaternion) -> void:
	for part: float in [q.x, q.y, q.z, q.w]:
		put_f32(part)


func _owner_of(node: Node) -> Node3D:
	while not bodies.has(node):
		node = node.get_parent()
	return node


## A ship on its way to something solid, a third of a second from it.
func _throw(at: Vector3, i: int) -> Throw:
	var out_throw := Throw.new()
	var target: Node3D
	match i % 4:
		0, 1:
			target = _station(STATIONS[rng.randi() % STATIONS.size()], 0)
		2:
			target = JumpGate.create({to = 1, pos = Vector3.ZERO}, "")
		3:
			target = Thrown.of(SHIPS[rng.randi() % SHIPS.size()])
	root.add_child(target)
	target.global_transform = Transform3D(Basis(some_quaternion()) if i % 4 >= 2 else Basis.IDENTITY, at)
	var ship := Thrown.of([&"marlin", &"kestrel", SHIPS[rng.randi() % SHIPS.size()]][mini(rng.randi() % 6, 2)])
	ship.freeze = true
	root.add_child(ship)
	ship.global_position = at + Vector3(0, 0, 1500)
	out_throw.ship = ship
	out_throw.target = target
	var size: float = target.get_half_length() * 0.6 if target is ShipController else target.radius
	var speed := rng.randf_range(5.0, 220.0)
	if i % 10 == 9:
		speed = rng.randf_range(700.0, 3000.0)
	out_throw.from = at + some_direction() * size * 1.1
	out_throw.goal = at + some_direction() * size * rng.randf_range(0.0, 0.9)
	out_throw.speed = speed
	out_throw.turn = some_quaternion()
	out_throw.spin = some_direction() * rng.randf_range(0.0, 1.0)
	return out_throw


class Throw:
	var file := StreamPeerBuffer.new()
	var ship: Thrown
	var target: Node3D
	var from: Vector3
	var goal: Vector3
	var speed: float
	var turn: Quaternion
	var spin: Vector3
	var _hit := false
	var _last_velocity := Vector3.ZERO

	## Puts the ship a little before the first thing on its way.
	func start() -> void:
		var way := (goal - from).normalized()
		var query := PhysicsRayQueryParameters3D.create(from, from + way * 2000.0)
		var hit := ship.get_world_3d().direct_space_state.intersect_ray(query)
		var at := (hit.position if not hit.is_empty() else goal) as Vector3
		at -= way * (ship.get_half_length() * 1.6 + 2.0 + speed / 60.0 * 5.0)
		ship.freeze = false
		ship.global_transform = Transform3D(Basis(turn), at)
		ship.linear_velocity = way * speed
		ship.angular_velocity = spin
		_last_velocity = ship.linear_velocity
		_text(ship.ship_class)
		_text(target.ship_class if target is ShipController else target.station.type if target is WorldStation else &"gate")
		_vec3(target.global_position)
		_quat(target.global_basis.get_rotation_quaternion())
		_vec3(at)
		_quat(ship.global_basis.get_rotation_quaternion())
		_vec3(ship.linear_velocity)
		_vec3(ship.angular_velocity)

	## Notes the velocity after the first impact.
	func watch(tick: int) -> void:
		var velocity := ship.linear_velocity
		if not _hit and velocity.distance_to(_last_velocity) > 0.05:
			_hit = true
			file.put_64(tick)
			_vec3(velocity)
		_last_velocity = velocity
		if tick == TICKS:
			if not _hit:
				file.put_64(-1)
			_vec3(ship.pivot)

	func _text(text: String) -> void:
		var bytes := text.to_utf8_buffer()
		file.put_64(bytes.size())
		file.put_data(bytes)

	func _vec3(v: Vector3) -> void:
		file.put_float(v.x)
		file.put_float(v.y)
		file.put_float(v.z)

	func _quat(q: Quaternion) -> void:
		for part: float in [q.x, q.y, q.z, q.w]:
			file.put_float(part)


## A ship without a pilot.
class Thrown:
	extends ShipController

	var pivot := Vector3.ZERO

	static func of(ship_class: StringName) -> Thrown:
		var def: Dictionary = GameData.SHIP_CLASSES[ship_class]
		var ship := Thrown.new()
		ship.ship_class = ship_class
		ship.simple = true
		ship.stats = ShipFactory.stats_for(ship_class)
		var health := ShipHealth.new()
		health.name = "Health"
		health.max_health = def.hull
		ship.add_child(health)
		var model := ShipModel.new()
		model.name = "Model"
		model.ship_class = ship_class
		model.shared = true
		ship.add_child(model)
		return ship

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		pivot = state.center_of_mass_local
