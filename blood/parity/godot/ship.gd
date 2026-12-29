extends "reference.gd"
## Ships of every class in the hands of random pilots, in the real physics engine. The file has what
## the pilots did in every tick and what came of it in every PARITY_EVERY-th, for flight.Ship to fly
## the same.

const CLASSES := preload("flight.gd").CLASSES
const DELTA := 1.0 / 60.0

var ships: Array[Pilot] = []
var ticks := cases * 9
var every := int(OS.get_environment("PARITY_EVERY")) if OS.has_environment("PARITY_EVERY") else 60


func _initialize() -> void:
	open("ship.bin")
	for i in CLASSES.size() * 2:
		var ship := Pilot.new()
		ship.ship_class = CLASSES[i % CLASSES.size()]
		ship.stats = ShipFactory.stats_for(ship.ship_class)
		ship.simple = true
		ship.collision_layer = 0
		ship.collision_mask = 0
		# Half of them turn around their origin, the others around the middle of their hull.
		if i % 2 == 0:
			ship.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		ship.piloted = i % 5 != 4
		ship.rng.seed = 1000 + i
		ship.ticks = ticks
		ship.every = every
		ship.number = i
		ship.tick_divisor = [1, 1, 2, 1, 4, 3][i / 4]
		root.add_child(ship)
		ships.append(ship)


func _physics_process(_delta: float) -> bool:
	if ships.any(func(ship: Pilot) -> bool: return ship.done <= ticks):
		return false
	put_i64(ships.size())
	put_i64(ticks)
	for ship in ships:
		put_i64(CLASSES.find(ship.ship_class))
		put_i64(ship.tick_divisor)
		put_bool(ship.piloted)
		put_vec3(ship.pivot)
		out.store_buffer(ship.file.data_array)
	close()
	return false


class Pilot:
	extends ShipController

	enum { COMMAND = 1, ACT = 2, PLACE = 4, RESULT = 8 }
	enum { ASSIST, THROTTLE, STOP, TRAVEL, STOP_TRAVEL, STOP_TRAVEL_HARD, STOP_TRAVEL_SLOW, CANCEL_STOP }

	var file := StreamPeerBuffer.new()
	var rng := RandomNumberGenerator.new()
	var number := 0
	var piloted := true
	var pivot := Vector3.ZERO
	var ticks := 0
	var every := 1
	var done := 0
	var _hold := 0
	var _what := -1
	var _record := false


	func _ready() -> void:
		super()
		_tick = number % 8
		set_physics_process(true)


	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		pivot = state.center_of_mass_local
		# The result of the tick before is complete only now.
		if _record:
			_put_vec3(state.transform.origin)
			_put_vec3(state.transform.basis.x)
			_put_vec3(state.transform.basis.y)
			_put_vec3(state.transform.basis.z)
			file.put_u8(travel_state)
			file.put_double(travel_charge)
			file.put_u8(int(full_stop_active) + 2 * int(flight_assist) + 4 * int(is_boosting) + 8 * int(boost_locked))
			_record = false
		if done >= ticks:
			done += 1
			return
		_hold -= 1
		var what := 0
		if _hold <= 0:
			what |= COMMAND
			_hold = rng.randi_range(1, 90)
			command.translation = _some_stick()
			command.rotation = _some_stick()
			command.boost = rng.randf() < 0.4
		if rng.randf() < 1.0 / 80.0:
			what |= ACT
		if done == 0 or rng.randf() < 1.0 / 2000.0:
			what |= PLACE
		if done % every == every - 1:
			what |= RESULT
			_record = true
		file.put_u8(what)
		if what & COMMAND:
			_put_vec3(command.translation)
			_put_vec3(command.rotation)
			file.put_u8(int(command.boost))
		if what & ACT:
			var action := rng.randi_range(0, 7)
			var value := rng.randf_range(-1.2, 1.2)
			file.put_u8(action)
			file.put_double(value)
			match action:
				ASSIST:
					toggle_flight_assist()
				THROTTLE:
					set_throttle(value)
				STOP:
					request_full_stop()
				TRAVEL:
					engage_travel()
				STOP_TRAVEL:
					stop_travel("")
				STOP_TRAVEL_HARD:
					stop_travel("", true)
				STOP_TRAVEL_SLOW:
					stop_travel("", value > 0.0, absf(value) * 100.0)
				CANCEL_STOP:
					cancel_full_stop()
		super(state)
		if _record:
			_put_vec3(state.linear_velocity)
			_put_vec3(state.angular_velocity)
			_put_vec3(thruster_accel_local)
			_put_vec3(angular_accel_local)
			file.put_double(main_engine_output)
			file.put_double(boost_energy)
		_what = what


	func _physics_process(delta: float) -> void:
		# The engine calls this once before the first _integrate_forces.
		if done >= ticks or _what < 0:
			return
		if piloted:
			super(delta)
		if _record:
			file.put_double(throttle)
			_put_vec3(felt_acceleration)
		if _what & PLACE:
			var turn := _some_turn()
			var at := _some_stick() * 3000.0
			var speed := _some_stick() * 200.0
			place(Transform3D(turn, at), speed)
			var q := Quaternion(turn).normalized()
			_put_vec3(at)
			for part: float in [q.x, q.y, q.z, q.w]:
				file.put_float(part)
			_put_vec3(speed)
		done += 1


	## A rotation that arrives in the physics engine unchanged. It splits off the scale of what it is
	## given and multiplies with it again, and for most rotations that is not 1 to the last bit.
	func _some_turn() -> Basis:
		while true:
			var turn := Basis.from_euler(PI * Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)))
			var x := turn.x
			var y := turn.y - x * (turn.y.dot(x) / x.dot(x))
			var z := turn.z - x * (turn.z.dot(x) / x.dot(x))
			z -= y * (z.dot(y) / y.dot(y))
			if x.dot(x) == 1.0 and y.dot(y) == 1.0 and z.dot(z) == 1.0 and Basis(x, y, z) == turn \
					and turn.orthonormalized() == turn:
				return turn
		return Basis.IDENTITY


	func _put_vec3(v: Vector3) -> void:
		file.put_float(v.x)
		file.put_float(v.y)
		file.put_float(v.z)


	## Keys are -1, 0 or 1; a stick is anything between.
	func _some_stick() -> Vector3:
		var v := Vector3.ZERO
		for i in 3:
			v[i] = [0.0, 0.0, 1.0, -1.0, rng.randf_range(-1.0, 1.0)][rng.randi() % 5]
		return v
