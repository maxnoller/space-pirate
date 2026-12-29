extends SceneTree
## How long GDScript takes for one tick of 40 ships, like bench_40_ships in flight/ship_bench.blood.

const CLASSES := preload("flight.gd").CLASSES
const ROUNDS := 2000

var ships: Array[ShipController] = []
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	rng.seed = 1
	for i in 40:
		var ship := ShipController.new()
		ship.ship_class = CLASSES[i % CLASSES.size()]
		ship.stats = ShipFactory.stats_for(ship.ship_class)
		ship.simple = true
		ship.collision_layer = 0
		ship.collision_mask = 0
		root.add_child(ship)
		ships.append(ship)


func _physics_process(_delta: float) -> bool:
	if Engine.get_physics_frames() < 5:
		return false
	var states: Array[PhysicsDirectBodyState3D] = []
	for ship in ships:
		states.append(PhysicsServer3D.body_get_direct_state(ship.get_rid()))
	var start := Time.get_ticks_usec()
	for i in ROUNDS:
		var command := ships[i % 40].command
		command.translation = _some_stick()
		command.rotation = _some_stick()
		command.boost = rng.randf() < 0.4
		for k in 40:
			ships[k]._integrate_forces(states[k])
	print("40 ships, thrusters only: %.1f us per tick" % (float(Time.get_ticks_usec() - start) / ROUNDS))
	return true


func _some_stick() -> Vector3:
	return Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
