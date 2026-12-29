class_name SectorView
extends Node3D
## Shows the player's sector of the galaxy: stations, gates, rocks and the nearest ships as real
## bodies flown by AiPilots. Everything that happens to those bodies is reported to the
## simulation, which stays the single source of truth. Ships further away have no body; they
## are drawn as lights (EngineGlows) and listed on the HUD.

signal sector_loaded(sector: SectorState)
signal pilot_arrived(pilot: AiPilot)
signal docked(pilot: AiPilot, station: WorldStation)
signal gate_crossed(pilot: AiPilot, gate: JumpGate)
## A ship with a body was shot at. `attacker` may be null (collision).
signal ship_attacked(victim: ShipController, attacker: ShipController)

const MAX_BODIES := 40
const SPAWN_RANGE := 9000.0
const DESPAWN_RANGE := 11000.0
## Physics ticks between two looks at who is near.
const POPULATION_TICKS := 15
## Every ship reports its motion once in this many ticks.
const REPORT_TICKS := 10
const HOME_BELT := AABB(Vector3(-900, -300, -1900), Vector3(2200, 600, 1800))
## Where the practice drones live, in the player's first sector.
const TRAINING_SPOT := Vector3(2300, 260, 1500)

var sim: GalaxySim
var sector: SectorState
var player: ShipController
var projectiles: ProjectileSystem
var effects: CombatEffects
var stations: Array[WorldStation] = []
var gates: Array[JumpGate] = []
var asteroids: AsteroidField
## Bodies flown by computer pilots, by ship id.
var bodies: Dictionary[int, ShipController] = {}
var pilots: Array[AiPilot] = []
## Every ship of the sector except the player's and docked ones, refreshed a few times a second.
var contacts: Array[ShipState] = []
var glows: EngineGlows
## Docked ships that still sit visibly at their port: ship id -> body.
var parked: Dictionary[int, ShipController] = {}

var _tick := 0
var _spawn_queue: Array[ShipState] = []
var _ray := PhysicsRayQueryParameters3D.new()
var _exclude: Array[RID] = []
var _belt_quality := Vector3(12000.0, 4800.0, 1200.0)


func _ready() -> void:
	process_physics_priority = -5  # pilots fill their commands before the ships read them
	glows = EngineGlows.new()
	glows.name = "EngineGlows"
	glows.view = self
	add_child(glows)


func setup(galaxy: GalaxySim, player_body: ShipController) -> void:
	if sim != null:
		sim.ship_destroyed.disconnect(_on_sim_destroyed)
		sim.station_built.disconnect(_on_station_built)
	sim = galaxy
	player = player_body
	sim.ship_destroyed.connect(_on_sim_destroyed)
	sim.station_built.connect(_on_station_built)


# --- Loading -------------------------------------------------------------------------------

## Replaces the shown sector. Returns after a few frames; hide the switch behind a transition.
## With `at_once` everything is built in this call.
func load_sector(sector_id: int, at_once := false) -> void:
	_clear()
	if not at_once:
		await get_tree().process_frame
	sector = sim.sectors[sector_id]
	for gate in sector.gates:
		var node := JumpGate.create(gate, sim.sectors[gate.to].name)
		add_child(node)
		gates.append(node)
	for state in sim.stations_in_sector(sector_id):
		add_station(state)
		if not at_once:
			await get_tree().process_frame
	_build_belt()
	if not at_once:
		await get_tree().process_frame
	_refresh_population()
	_fill_docks()
	if at_once:
		while not _spawn_queue.is_empty():
			_spawn_next()
	sector_loaded.emit(sector)


func add_station(state: StationState) -> WorldStation:
	var node := WorldStation.create(state)
	add_child(node)
	stations.append(node)
	return node


func _on_station_built(state: StationState) -> void:
	if sector != null and state.sector_id == sector.id and get_station(state.id) == null:
		add_station(state)


func _clear() -> void:
	for id: int in bodies.keys():
		_remove_body(id, true)
	for body: ShipController in parked.values():
		body.queue_free()
	parked.clear()
	for node: Node in stations + gates:
		node.queue_free()
	stations.clear()
	gates.clear()
	if asteroids != null:
		_belt_quality = Vector3(asteroids.far_visibility, asteroids.far_lod_distance, asteroids.near_lod_distance)
		asteroids.queue_free()
		asteroids = null
	contacts.clear()
	_spawn_queue.clear()
	glows._smooth.clear()
	if projectiles != null:
		projectiles.clear()
	if effects != null:
		effects.clear()
	sector = null


func is_home() -> bool:
	return sector != null and sector.id == sim.sectors.keys()[0]


func _build_belt() -> void:
	if sector.resources.is_empty():
		return
	var resource: Dictionary = sector.resources[0]
	var center: Vector3 = resource.pos
	asteroids = AsteroidField.new()
	asteroids.name = "AsteroidField"
	asteroids.far_center = center
	if is_home():
		asteroids.near_region = HOME_BELT
	else:
		asteroids.seed = 1000 + int(sector.look.get("seed", sector.id)) * 13
		asteroids.near_region = AABB(center - Vector3(1300, 350, 1300), Vector3(2600, 700, 2600))
		asteroids.near_count = 90
		asteroids.far_radii = Vector3(resource.radius * 1.5, 900.0, resource.radius)
	var clear: Array[Vector4] = [Vector4(0, 0, 0, 180), _zone(TRAINING_SPOT, 220.0)]
	for station in stations:
		clear.append(_zone(station.position, station.radius + 450.0))
	for gate in gates:
		clear.append(_zone(gate.position, 1500.0))
	asteroids.clear_zones = clear
	# Veins of what can be mined here; gas and wrecks are not found in rock.
	var wares: Array[StringName] = []
	for entry in sector.resources:
		if AsteroidField.ORE_LOOKS.has(entry.ware):
			wares.append(entry.ware)
	asteroids.ore_wares = wares
	asteroids.ore_collected.connect(_on_ore_collected)
	add_child(asteroids)
	asteroids.apply_quality(_belt_quality.x, _belt_quality.y, _belt_quality.z)


static func _zone(center: Vector3, zone_radius: float) -> Vector4:
	return Vector4(center.x, center.y, center.z, zone_radius)


# --- Every tick ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if sector == null or player == null:
		return
	_tick += 1
	if _tick % POPULATION_TICKS == 0:
		_refresh_population()
	elif not _spawn_queue.is_empty():
		_spawn_next()
	# Backwards: a pilot may dock or jump away during its own update.
	for i in range(pilots.size() - 1, -1, -1):
		if i >= pilots.size():
			continue
		var pilot := pilots[i]
		var divisor := maxi(pilot.ship.tick_divisor, 2)  # 30 decisions a second are plenty
		if (_tick + pilot.phase) % divisor == 0:
			pilot.update(delta * divisor)
	for i in range((_tick % REPORT_TICKS), pilots.size(), REPORT_TICKS):
		_report(pilots[i], delta * REPORT_TICKS)
	for id in parked:
		_turn_parked(parked[id], delta)


func _report(pilot: AiPilot, elapsed: float) -> void:
	var ship := pilot.ship
	var health := ship.health
	var before := health.shield
	health.regenerate(elapsed)
	if health.shield != before:
		sim.report_damage(ship.sim_id, health.get_fraction(), health.get_shield_fraction())
	sim.report_motion(ship.sim_id, ship.global_position, ship.linear_velocity,
		ship.global_basis.get_rotation_quaternion())
	var distance := ship.global_position.distance_squared_to(player.global_position)
	var busy: bool = pilot.is_fighting or pilot.state.task.get("kind", &"idle") == &"dock"
	update_relation(ship, pilot)
	ship.model.set_loaded(not pilot.state.cargo.is_empty())
	ship.tick_divisor = 1 if distance < 2.25e6 else 2 if distance < 1.6e7 or busy else 4


# --- Population --------------------------------------------------------------------------------

func _refresh_population() -> void:
	contacts.clear()
	for state in sim.ships_in_sector(sector.id):
		if state.id != sim.player_ship_id and not state.is_docked():
			contacts.append(state)
	var eye := player.global_position
	contacts.sort_custom(func(a: ShipState, b: ShipState) -> bool:
		return a.pos.distance_squared_to(eye) < b.pos.distance_squared_to(eye))
	_spawn_queue.clear()
	var wanted := {}
	for i in mini(contacts.size(), MAX_BODIES):
		var state := contacts[i]
		var distance := state.pos.distance_to(eye)
		if distance > DESPAWN_RANGE:
			break
		if bodies.has(state.id):
			wanted[state.id] = true
		elif distance < SPAWN_RANGE:
			wanted[state.id] = true
			_spawn_queue.append(state)
	for id: int in bodies.keys():
		if not wanted.has(id):
			_remove_body(id, true)
	for id: int in parked.keys():
		var state: ShipState = sim.ships.get(id)
		if state != null and not state.is_docked() and state.sector_id == sector.id and not _faces_out(parked[id]):
			state.in_world = true  # let it finish turning round in the bay
		elif state == null or not state.is_docked():
			_release_parked(id, state)
		elif parked[id].global_position.distance_to(eye) > DESPAWN_RANGE:
			_free_parked(id)


func _spawn_next() -> void:
	var state: ShipState = _spawn_queue.pop_front()
	if sim.ships.get(state.id) == state and not bodies.has(state.id) and not parked.has(state.id) \
			and not state.is_docked() and state.sector_id == sector.id and bodies.size() < MAX_BODIES:
		spawn_ship(state)


## Gives a ship of the simulation a body and a pilot.
func spawn_ship(state: ShipState) -> ShipController:
	var ship := _create_body(state)
	var xf := Transform3D(Basis(state.rot.normalized()), state.pos)
	var velocity := state.vel.limit_length(ship.stats.max_speed_forward)
	var half := ship.get_half_length()
	var pilot := AiPilot.new(ship, state, self)
	for station in stations:
		if state.pos.distance_to(station.position) < station.radius + half:
			# It just left the station: start it from a port.
			var dock := station.reserve_dock(state.id, player.global_position if state.id % 2 else Vector3.ZERO, is_large(state.ship_class))
			if dock >= 0:
				xf = Transform3D(station.docks[dock].basis, station.dock_position(dock, half))
				pilot.launch_time = station.exit_distance(dock, half) / AiPilot.LAUNCH_SPEED + 1.0
				station.release_dock(state.id)
			else:
				var out := Vector3(sin(state.id), 0.3, cos(state.id)).normalized()
				xf = Transform3D(Basis.looking_at(out), station.position + out * (station.radius + half + 60.0))
				pilot.launch_time = 3.0
			velocity = -xf.basis.z * 15.0
			break
	for gate in gates:
		if state.pos.distance_to(gate.position) < 200.0:
			xf = JumpGate.arrival_transform(gate.position, (state.id % 5 - 2) * 28.0)
			velocity = -xf.basis.z * 90.0
			effects.add_glow(gate.position, Vector3.ZERO, Color(0.4, 0.7, 1.0) * 3.0, gate.opening * 1.6, 0.5)
	ship.place(xf, velocity)
	pilot._last_pos = xf.origin
	bodies[state.id] = ship
	pilots.append(pilot)
	state.in_world = true
	return ship


func _create_body(state: ShipState) -> ShipController:
	var ship := ShipFactory.create_npc(state.ship_class)
	ship.sim_id = state.id
	ship.faction = state.owner
	add_child(ship)
	ship.add_to_group(TargetTracker.GROUP)
	ship.health.setup(state.def().hull, state.def().shield, state.hull, state.shield)
	ship.model.set_loaded(not state.cargo.is_empty())
	ship.health.damaged.connect(_on_damaged.bind(ship))
	ship.health.died.connect(_on_died.bind(ship))
	ship.crashed.connect(_on_crashed.bind(ship))
	if ship.weapon != null:
		ship.weapon.projectiles = projectiles
	update_relation(ship)
	return ship


func _remove_body(id: int, back_to_sim: bool) -> void:
	var ship := bodies[id]
	bodies.erase(id)
	for i in pilots.size():
		if pilots[i].ship == ship:
			pilots.remove_at(i)
			break
	for station in stations:
		station.release_dock(id)
	if back_to_sim:
		sim.report_motion(id, ship.global_position, ship.linear_velocity, ship.global_basis.get_rotation_quaternion())
		var state: ShipState = sim.ships.get(id)
		if state != null:
			state.in_world = false
	ship.sim_id = -1
	ship.queue_free()


func update_relation(ship: ShipController, pilot: AiPilot = null) -> void:
	# A neutral ship that shoots at the player counts as hostile while it does.
	if pilot != null and pilot.is_fighting and pilot.enemy == player:
		ship.relation = ShipController.Relation.HOSTILE
	else:
		ship.relation = relation_to_player(ship.faction)


func relation_to_player(faction: StringName) -> ShipController.Relation:
	if faction == &"player":
		return ShipController.Relation.OWN
	if sim.is_hostile(&"player", faction):
		return ShipController.Relation.HOSTILE
	if float(sim.reputation.get(faction, 0.0)) >= 0.5:
		return ShipController.Relation.FRIENDLY
	return ShipController.Relation.NEUTRAL


# --- Docked ships ------------------------------------------------------------------------------

## Shows some of the ships that are already docked, but keeps a port free per station.
func _fill_docks() -> void:
	for state in sim.ships_in_sector(sector.id):
		if not state.is_docked() or state.id == sim.player_ship_id:
			continue
		var station := get_station(state.docked_at)
		if station == null or station.count_free(is_large(state.ship_class)) <= 1:
			continue
		var dock := station.reserve_dock(state.id, Vector3(state.id * 37 % 11 - 5, 0, state.id * 53 % 13 - 6) * 1000.0, is_large(state.ship_class))
		var ship := _create_body(state)
		ship.place(Transform3D(station.docks[dock].basis, station.dock_position(dock, ship.get_half_length())))
		_park(ship, dock, station)


static func is_large(ship_class: StringName) -> bool:
	return GameData.SHIP_CLASSES[ship_class].size != "S"


## A port for a ship on its way in, or -1. If all are taken, a docked ship that nobody is looking
## at is moved into the hangar.
func request_port(station: WorldStation, ship: ShipController, id: int) -> int:
	var large := is_large(ship.ship_class)
	var dock := station.reserve_dock(id, ship.global_position, large)
	if dock >= 0:
		return dock
	for i in station.docks.size():
		var guest := station.occupants[i]
		if station.fits(i, large) and parked.has(guest) and (ship == player
				or station.docks[i].origin.distance_to(player.global_position) > 700.0):
			_free_parked(guest)
			return station.reserve_dock(id, ship.global_position, large)
	return -1


func _park(ship: ShipController, dock: int, station: WorldStation) -> void:
	ship.reset_controls()
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true
	ship.health.invulnerable = true
	ship.remove_from_group(TargetTracker.GROUP)
	ship.set_meta(&"parked_basis", station.docks[dock].basis)
	parked[ship.sim_id] = ship


## Docked ships slowly turn round on the port, so they leave nose first.
func _turn_parked(ship: ShipController, delta: float) -> void:
	var goal: Basis = ship.get_meta(&"parked_basis")
	var basis := ship.global_basis
	var angle := (-basis.z).angle_to(-goal.z)
	if angle < 0.002:
		return
	if angle > PI - 0.05:
		basis = basis.rotated(goal.y, 0.06)
	var step := minf(0.6 * delta / angle, 1.0)
	ship.global_transform = Transform3D(basis.slerp(goal, step).orthonormalized(), ship.global_position)


static func _faces_out(ship: ShipController) -> bool:
	var goal: Basis = ship.get_meta(&"parked_basis")
	return ship.global_basis.z.dot(goal.z) > 0.98


func _free_parked(id: int) -> void:
	var ship := parked[id]
	parked.erase(id)
	for station in stations:
		station.release_dock(id)
	ship.sim_id = -1
	ship.queue_free()


## A parked ship undocked in the simulation: hand it back to a pilot.
func _release_parked(id: int, state: ShipState) -> void:
	if state == null or state.sector_id != sector.id:
		_free_parked(id)
		return
	var ship := parked[id]
	parked.erase(id)
	var way_out := 300.0
	for station in stations:
		var dock := station.occupant_dock(id)
		if dock >= 0:
			way_out = station.exit_distance(dock, ship.get_half_length())
		station.release_dock(id)
	ship.freeze = false
	ship.health.setup(state.def().hull, state.def().shield, state.hull, state.shield)
	ship.add_to_group(TargetTracker.GROUP)
	ship.place(ship.global_transform, -ship.global_basis.z * 12.0)
	var pilot := AiPilot.new(ship, state, self)
	pilot.launch_time = way_out / AiPilot.LAUNCH_SPEED + 1.0
	bodies[id] = ship
	pilots.append(pilot)
	state.in_world = true


# --- What pilots tell us -------------------------------------------------------------------------

func finish_task(pilot: AiPilot) -> void:
	if not pilot.autopilot:
		sim.report_task_done(pilot.state.id)
	pilot_arrived.emit(pilot)


func pilot_docked(pilot: AiPilot, station: WorldStation) -> void:
	docked.emit(pilot, station)
	if pilot.autopilot:
		return
	var ship := pilot.ship
	var id := pilot.state.id
	sim.report_docked(id, station.station_id)
	if not pilot.state.is_docked():
		# The station refused: leave again and see what the simulation wants next.
		pilot.launch_time = station.exit_distance(station.occupant_dock(id), ship.get_half_length()) / AiPilot.LAUNCH_SPEED + 1.0
		station.release_dock(id)
		return
	bodies.erase(id)
	pilots.erase(pilot)
	pilot.state.in_world = false
	_park(ship, station.occupant_dock(id), station)


func pilot_crossed_gate(pilot: AiPilot, gate: JumpGate) -> void:
	gate_crossed.emit(pilot, gate)
	if pilot.autopilot:
		return
	var id := pilot.state.id
	effects.add_glow(pilot.ship.global_position, Vector3.ZERO, Color(0.45, 0.75, 1.0) * 4.0, gate.opening * 1.2, 0.45)
	_remove_body(id, false)
	sim.report_gate_jump(id, gate.to_sector)
	pilot.state.in_world = false


# --- Damage ----------------------------------------------------------------------------------------

## Damage points for a collision that changed the velocity by `delta_v` m/s.
static func crash_damage(delta_v: float) -> float:
	return pow(maxf(delta_v - 8.0, 0.0), 2.0) * 0.012


func _on_crashed(delta_v: float, ship: ShipController) -> void:
	if ship.sim_id >= 0:
		ship.health.last_attacker_id = 0
		# Computer pilots get off lightly: a dented hull must not ruin the economy.
		ship.health.apply_damage(minf(crash_damage(delta_v) * 0.25, ship.health.max_health * 0.3))


func _on_damaged(_amount: float, ship: ShipController) -> void:
	var attacker := ship.health.get_attacker() as ShipController
	sim.report_damage(ship.sim_id, ship.health.get_fraction(), ship.health.get_shield_fraction(),
		attacker.sim_id if attacker != null else -1)
	if attacker != null:
		alarm(ship, attacker)
		if ship.travel_state != ShipController.Travel.OFF:
			ship.stop_travel("HIT")
	ship_attacked.emit(ship, attacker)


## The victim reacts, and armed ships of its faction come to help.
func alarm(victim: ShipController, attacker: ShipController) -> void:
	for pilot in pilots:
		if pilot.ship == victim:
			pilot.provoke(attacker)
		elif pilot._armed and not pilot.is_fighting and pilot.ship.faction == victim.faction \
				and attacker.faction != victim.faction \
				and pilot.ship.global_position.distance_to(victim.global_position) < AiPilot.HELP_RANGE:
			pilot.provoke(attacker)


func _on_died(ship: ShipController) -> void:
	if ship.sim_id < 0:
		return
	var attacker := ship.health.get_attacker() as ShipController
	effects.explosion(ship.global_position, ship.linear_velocity * 0.4, clampf(ship.get_half_length() / 6.0, 0.9, 4.0))
	var id := ship.sim_id
	_remove_body(id, false)
	sim.report_destroyed(id, attacker.sim_id if attacker != null else -1)


## The simulation removed a ship on its own.
func _on_sim_destroyed(state: ShipState, _killer: StringName) -> void:
	if bodies.has(state.id):
		var ship := bodies[state.id]
		effects.explosion(ship.global_position, ship.linear_velocity * 0.4, clampf(ship.get_half_length() / 6.0, 0.9, 4.0))
		_remove_body(state.id, false)
	contacts.erase(state)


# --- Questions pilots ask --------------------------------------------------------------------------

func get_ship_body(id: int) -> ShipController:
	if player != null and id == player.sim_id:
		return player if player.visible and player.health.is_alive() else null
	return bodies.get(id)


func pilot_of(id: int) -> AiPilot:
	for pilot in pilots:
		if pilot.state.id == id:
			return pilot
	return null


func get_station(id: int) -> WorldStation:
	for station in stations:
		if station.station_id == id:
			return station
	return null


func get_gate(sector_id: int) -> JumpGate:
	for gate in gates:
		if gate.to_sector == sector_id:
			return gate
	return null


func nearest_station(pos: Vector3) -> WorldStation:
	var best: WorldStation = null
	var best_distance := INF
	for station in stations:
		var d := station.position.distance_squared_to(pos)
		if d < best_distance:
			best_distance = d
			best = station
	return best


func is_near_player(pos: Vector3, distance: float) -> bool:
	return player != null and player.global_position.distance_squared_to(pos) < distance * distance


## The closest ship this one should attack without being told to.
func nearest_hostile(ship: ShipController, reach: float) -> ShipController:
	var best: ShipController = null
	var best_distance := reach * reach
	var pos := ship.global_position
	if player != null and player.sim_id >= 0 and player.visible and player.health.is_alive() \
			and not player.health.invulnerable and sim.is_hostile(ship.faction, &"player"):
		var d := pos.distance_squared_to(player.global_position)
		if d < best_distance:
			best_distance = d
			best = player
	for id in bodies:
		var other := bodies[id]
		if other.faction == ship.faction:
			continue
		var d := pos.distance_squared_to(other.global_position)
		if d < best_distance and sim.is_hostile(ship.faction, other.faction):
			best_distance = d
			best = other
	return best


func raycast(from: Vector3, to: Vector3, ship: ShipController) -> Dictionary:
	_exclude.clear()
	_exclude.append(ship.get_rid())
	_ray.from = from
	_ray.to = to
	_ray.exclude = _exclude
	return get_world_3d().direct_space_state.intersect_ray(_ray)


## A ship that will come dangerously close within `seconds`, or null.
func collision_threat(ship: ShipController, half: float, seconds: float) -> ShipController:
	var pos := ship.global_position
	var worst: ShipController = null
	var soonest := seconds
	for id in bodies:
		var other := bodies[id]
		if other == ship:
			continue
		var relative := other.global_position - pos
		if relative.length_squared() > 640000.0:
			continue
		var closing := other.linear_velocity - ship.linear_velocity
		var t := clampf(-relative.dot(closing) / maxf(closing.length_squared(), 1.0), 0.0, seconds)
		if t < soonest and (relative + closing * t).length() < half + other.get_half_length() + 18.0:
			soonest = t
			worst = other
	return worst


## Straight to the goal, or a point beside the station that is in the way.
func route_point(from: Vector3, to: Vector3, half: float) -> Vector3:
	var way := to
	var nearest := INF
	for station in stations:
		way = _around(station.position, station.radius + half + 60.0, from, to, way, nearest)
		if way != to:
			nearest = minf(nearest, from.distance_to(station.position))
	return way


static func _around(center: Vector3, clearance: float, from: Vector3, to: Vector3, way: Vector3, nearest: float) -> Vector3:
	var closest := Geometry3D.get_closest_point_to_segment(center, from, to)
	var away := closest - center
	var distance := away.length()
	var inside := from - center
	if inside.length() < clearance and (to - from).dot(inside) < 0.0 and to.distance_to(center) > clearance:
		# Among the station's arms with the goal behind it: get clear first.
		return center + inside.normalized() * clearance * 1.3
	# Already leaving, or the goal itself is that close: fly straight.
	if distance >= clearance or closest.is_equal_approx(from) or closest.is_equal_approx(to) \
			or from.distance_to(center) > nearest:
		return way
	if distance < 1.0:
		away = (to - from).cross(Vector3.UP)
		if away.length_squared() < 1.0:
			away = Vector3.RIGHT
	return center + away.normalized() * clearance * 1.3


## May the travel drive run along `dir` for `distance` metres? Checks big things by distance and
## rocks with a ray.
func is_travel_clear(ship: ShipController, dir: Vector3, distance: float, ignore: Node3D) -> bool:
	return travel_obstacle(ship, dir, distance, ignore).is_empty()


## Name of what blocks the travel drive, or "".
## `offset` shifts the ray sideways, so repeated calls can sweep the width of the hull.
func travel_obstacle(ship: ShipController, dir: Vector3, distance: float, ignore: Node3D, offset := Vector3.ZERO) -> String:
	var pos := ship.global_position
	var end := pos + dir * distance
	for station in stations:
		if _blocks(station.position, station.radius + 250.0, pos, end) \
				or pos.distance_to(station.position) < station.radius + WorldStation.TRAVEL_MARGIN * 0.5:
			return station.station.name
	for gate in gates:
		if gate != ignore and _blocks(gate.position, gate.radius + 60.0, pos, end):
			return "jump gate"
	var hit := raycast(pos + offset, end + offset, ship)
	if not hit.is_empty():
		return "obstacle ahead"
	return ""


static func _blocks(center: Vector3, clearance: float, from: Vector3, to: Vector3) -> bool:
	return Geometry3D.get_closest_point_to_segment(center, from, to).distance_to(center) < clearance


## The surface point of a rock near the ship: {position, normal}, or {} if there is none.
func find_rock(ship: ShipController) -> Dictionary:
	if asteroids == null:
		return {}
	var best: Node3D = null
	var best_distance := 2500.0 * 2500.0
	for rock in asteroids.get_rocks():
		if rock.freeze:  # anchored; small loose rocks drift away from the drill
			var d := rock.global_position.distance_squared_to(ship.global_position)
			if d < best_distance:
				best_distance = d
				best = rock
	if best == null:
		return {}
	return raycast(ship.global_position, best.global_position, ship)


func _on_ore_collected(ware: StringName, units: int, body: Node3D) -> void:
	var ship := body as ShipController
	if ship == null or ship.sim_id < 0:
		return
	var taken := sim.report_collected(ship.sim_id, ware, units)
	if ship == player:
		sim.message.emit(&"info", "Picked up %d %s" % [taken, GameData.ware_name(ware)] if taken > 0
			else "Cargo hold full, %s lost" % GameData.ware_name(ware))
