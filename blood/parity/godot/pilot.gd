extends "reference.gd"
## Computer pilots in a sector with stations, a gate and enemies, flown by the game itself. Every few ticks this
## script writes where all ships are, lets the pilots look around, and writes what they command. The Blood test
## puts its ships in the same places and compares the commands, so an early difference does not grow.

enum { PROVOKE, TASK, RELAUNCH, PARK }

const TICKS := 3
const DELTA := TICKS / 60.0
const FACTIONS := [&"player", &"meridian", &"free_haulers", &"red_wake", &"halcyon", &"korrin"]
const TASKS := [&"idle", &"goto", &"dock", &"gate", &"attack", &"flee", &"mine"]
const CREW := [[&"jackal", &"meridian"], [&"jackal", &"red_wake"], [&"warden", &"halcyon"], [&"bastion", &"meridian"],
	[&"reaver", &"red_wake"], [&"kestrel", &"free_haulers"], [&"mule", &"free_haulers"], [&"tern", &"halcyon"],
	[&"quarry", &"red_wake"], [&"burrow", &"meridian"]]
const STATIONS := [[&"refinery", Vector3(0, 0, 0)], [&"farm", Vector3(5200, 300, -3000)], [&"factory", Vector3(-4500, -200, 1500)]]
const GATE := {to = 7, pos = Vector3(9000, 400, 4000)}

var sim: GalaxySim
var view: View
var player: ShipController
var crew: Array[Pilot] = []
var ghosts: Array[ShipState] = []
var classes: Dictionary = {}
var types: Dictionary = {}
var parked := 0
var frame := 0
var row := 0
var dice := 0
## What happened since the last row, as [kind, ship, ...].
var events: Array[Array] = []
## What a pilot said during its update: [kind, number].
var said: Array = [0, -1]


## A sector that only does what the script says.
class View extends SectorView:
	var book: SceneTree
	var drilled := 0

	func _physics_process(_delta: float) -> void:
		pass

	func finish_task(_pilot: AiPilot) -> void:
		book.said = [1, -1]

	func pilot_docked(_pilot: AiPilot, station: WorldStation) -> void:
		book.said = [2, station.station_id]

	func pilot_crossed_gate(_pilot: AiPilot, gate: JumpGate) -> void:
		book.said = [3, gate.to_sector]

	func is_near_player(_pos: Vector3, _distance: float) -> bool:
		drilled += 1
		return false

	func _on_damaged(_amount: float, ship: ShipController) -> void:
		var attacker := ship.health.get_attacker() as ShipController
		if attacker != null:
			alarm(ship, attacker)
			if ship.travel_state != ShipController.Travel.OFF:
				ship.stop_travel("HIT")

	func _on_died(ship: ShipController) -> void:
		ship.health.setup(ship.health.max_health, ship.health.max_shield)


class Pilot extends AiPilot:
	var book: SceneTree

	func provoke(attacker: ShipController) -> void:
		book.events.append([PROVOKE, ship.sim_id, attacker.sim_id])
		book.roll()
		super(attacker)


func _initialize() -> void:
	open("pilot.bin")


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame == 1:
		_build()
	elif frame > 4 and frame % TICKS == 0:
		_row()
		row += 1
		if row == cases:
			close()
	return false


## The same luck for both.
func roll() -> void:
	dice += 1
	seed(dice)


func _build() -> void:
	for table: Array in [[classes, GameData.SHIP_CLASSES], [types, GameData.STATION_TYPES]]:
		for id: StringName in table[1]:
			table[0][id] = table[0].size()
	sim = GalaxySim.new_game({seed = 1})
	var home: SectorState = sim.sectors.values()[0]
	view = View.new()
	view.book = self
	root.add_child(view)
	view.sim = sim
	view.sector = home
	view.projectiles = ProjectileSystem.new()
	view.add_child(view.projectiles)
	put_i64(STATIONS.size())
	for i in STATIONS.size():
		var state := StationState.new()
		state.id = 9001 + i
		state.name = "Station"
		state.type = STATIONS[i][0]
		state.pos = STATIONS[i][1]
		view.add_station(state).set_physics_process(false)
		put_i64(state.id)
		put_i64(types[state.type])
		put_vec3(state.pos)
	var gate := JumpGate.create(GATE, "Elsewhere")
	view.add_child(gate)
	view.gates.append(gate)
	put_i64(GATE.to)
	put_vec3(GATE.pos)
	var own := sim.add_ship(&"marlin", home.id, Vector3(500, 900, 0), &"player", "Own")
	put_i64(own.id)
	player = ShipFactory.create_player(&"marlin")
	player.sim_id = own.id
	player.faction = &"player"
	view.add_child(player)
	player.weapon.projectiles = view.projectiles
	player.health.setup(own.def().hull, own.def().shield)
	player.health.damaged.connect(view._on_damaged.bind(player))
	player.health.died.connect(view._on_died.bind(player))
	player.place(Transform3D(Basis.IDENTITY, own.pos))
	view.player = player
	put_i64(CREW.size())
	for i in CREW.size():
		var state := sim.add_ship(CREW[i][0], home.id, Vector3(400 * i, 1500, -1500), CREW[i][1], "Crew")
		state.pilot_skill = rng.randf_range(0.0, 5.0)
		var ship := view._create_body(state)
		ship.place(Transform3D(Basis.IDENTITY, state.pos))
		var pilot := Pilot.new(ship, state, view)
		pilot.book = self
		view.bodies[state.id] = ship
		view.pilots.append(pilot)
		crew.append(pilot)
		put_i64(state.id)
		put_i64(classes[state.ship_class])
		put_i64(FACTIONS.find(state.owner))
		put_f64(state.pilot_skill)
		put_f64(pilot.skill)
	# Two that only the simulation knows: one far away, one in another sector.
	for i in 2:
		var state := sim.add_ship(&"mule", sim.sectors.values()[i].id, Vector3(-9000, 500, -12000), &"red_wake", "Ghost")
		ghosts.append(state)
		put_i64(state.id)


func _row() -> void:
	view.drilled = 0
	if row % 100 == 0:
		_park()
		player.command.rotation = some_direction() * 0.3
		player.throttle = rng.randf()
		player.command.fire = rng.randf() < 0.7
	for pilot in crew:
		if row == 0 or rng.randf() < 1.0 / 300.0:
			_new_scene(pilot)
		elif rng.randf() < 1.0 / 400.0:
			_new_task(pilot)
		if rng.randf() < 1.0 / 400.0:
			var other := _somebody(pilot)
			pilot.provoke(other)
		pilot.ship.health.regenerate(DELTA)
		pilot.state.pos = pilot.ship.global_position
	put_i64(events.size())
	for event in events:
		_put_event(event)
	events.clear()
	_put_ship(player)
	for pilot in crew:
		_put_ship(pilot.ship)
	for pilot in crew:
		roll()
		said = [0, -1]
		pilot.update(DELTA)
		_put_answer(pilot)
		match said[0]:
			1:
				if rng.randf() < 0.5:
					_new_task(pilot)
			2:
				var station := view.get_station(said[1])
				var id: int = pilot.state.id
				pilot.launch_time = station.exit_distance(station.occupant_dock(id), pilot.ship.get_half_length()) / AiPilot.LAUNCH_SPEED + 1.0
				station.release_dock(id)
				events.append([RELAUNCH, id, said[1], pilot.launch_time])
				_new_task(pilot)
			3:
				_new_task(pilot)
	put_i64(view.drilled)


func _put_event(event: Array) -> void:
	put_i64(event[0])
	put_i64(event[1])
	match event[0]:
		PROVOKE:
			put_i64(event[2])
		TASK:
			var task: Dictionary = event[2]
			put_i64(TASKS.find(task.kind))
			put_i64(task.target_id)
			put_bool(task.has("follow"))
			put_vec3(task.pos)
		RELAUNCH:
			put_i64(event[2])
			put_f64(event[3])
		PARK:
			put_i64(event[2])


func _put_ship(ship: ShipController) -> void:
	put_vec3(ship.global_position)
	var q := ship.global_basis.get_rotation_quaternion()
	for part: float in [q.x, q.y, q.z, q.w]:
		put_f32(part)
	put_vec3(ship.linear_velocity)
	put_f32(ship.health.get_fraction())
	put_f32(ship.health.since_hit)
	put_f32(ship.throttle)
	put_f32(ship.boost_energy)
	put_bool(ship.boost_locked)
	out.store_8(ship.travel_state)


func _put_answer(pilot: Pilot) -> void:
	var ship := pilot.ship
	put_vec3(ship.command.rotation)
	put_vec3(ship.command.translation)
	put_f32(ship.throttle)
	put_vec3(ship.weapon.gimbal_direction if ship.weapon != null else Vector3.ZERO)
	put_bool(ship.command.boost)
	put_bool(ship.command.fire)
	out.store_8(ship.travel_state)
	out.store_8(1 if pilot.is_fighting else 2 if pilot.is_fleeing else 0)
	out.store_8(said[0])
	put_i64(said[1])
	put_i64(pilot.enemy.sim_id if pilot.enemy != null else -1)
	put_i64(view.stations.map(func(s: WorldStation) -> int: return s.occupant_dock(pilot.state.id)).reduce(func(a: int, b: int) -> int: return a * 10 + b + 1, 0))


func _somebody(pilot: Pilot) -> ShipController:
	var i := rng.randi() % crew.size()
	return player if crew[i] == pilot else crew[i].ship


## A docked ship at every big port that is free.
func _park() -> void:
	for station in view.stations:
		if station.count_free(true) == 0 or rng.randf() < 0.3:
			continue
		var state := ShipState.new()
		parked += 1
		state.id = 1000000 + parked
		state.ship_class = &"mule"
		state.owner = &"korrin"
		var dock := station.reserve_dock(state.id, Vector3.ZERO, true)
		var ship := view._create_body(state)
		ship.place(Transform3D(station.docks[dock].basis, station.dock_position(dock, ship.get_half_length())))
		view._park(ship, dock, station)
		events.append([PARK, state.id, station.station_id])


func _new_task(pilot: Pilot) -> void:
	var task := {kind = TASKS[rng.randi() % TASKS.size()], target_id = -1, pos = Vector3.ZERO}
	var station := view.stations[rng.randi() % view.stations.size()]
	match task.kind:
		&"goto":
			task.pos = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.2), rng.randf_range(-1, 1)) * [1500.0, 9000.0, 14000.0][rng.randi() % 3]
			if rng.randf() < 0.4:
				var leader := _somebody(pilot)
				task.target_id = leader.sim_id
				task.pos = leader.global_position
				task.follow = true
		&"dock":
			task.target_id = station.station_id
			task.pos = station.position
		&"gate":
			task.target_id = GATE.to
			task.pos = GATE.pos
		&"attack":
			task.target_id = ghosts[rng.randi() % 2].id if rng.randf() < 0.2 else _somebody(pilot).sim_id
		&"flee":
			if rng.randf() < 0.5:
				task.target_id = station.station_id
			task.pos = station.position + some_direction() * 2500.0
		&"mine":
			task.pos = station.position + some_direction() * 2500.0
	pilot.state.task = task
	events.append([TASK, pilot.state.id, task])


## Somewhere where something is about to happen.
func _new_scene(pilot: Pilot) -> void:
	_new_task(pilot)
	var task := pilot.state.task
	var goal: Vector3 = task.pos
	var at := goal + some_direction() * rng.randf_range(300.0, 9000.0)
	match task.kind:
		&"dock", &"flee":
			at = goal + some_direction() * rng.randf_range(600.0, 3000.0)
		&"gate":
			at = goal + view.gates[0].global_basis * (Vector3(0, 0, rng.randf_range(-2500, 300)) + some_direction() * rng.randf_range(0.0, 400.0))
		&"attack", &"idle":
			goal = _somebody(pilot).global_position
			at = goal + some_direction() * rng.randf_range(300.0, 3000.0)
	for station in view.stations:
		if at.distance_to(station.position) < station.radius + 100.0:
			at = station.position + (at - station.position).normalized() * (station.radius + 100.0)
	var way := (goal - at).normalized() + some_direction() * rng.randf_range(0.0, 0.8)
	pilot.ship.place(Transform3D(Basis.looking_at(way, some_direction()), at), way * rng.randf_range(0.0, 150.0))
	pilot.ship.force_update_transform()
