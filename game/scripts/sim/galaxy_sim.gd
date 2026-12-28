class_name GalaxySim
extends RefCounted
## The whole galaxy as plain data: no nodes, no rendering, runs headless and saves to a
## dictionary. UI and the 3D world read its state and change it only through the methods below.
## Commands return "" on success or a short player-readable reason why not.

signal ship_spawned(ship: ShipState)
signal ship_destroyed(ship: ShipState, killer: StringName)
signal ship_sector_changed(ship: ShipState, from_sector: int)
signal ship_docked(ship: ShipState, station: StationState)
signal ship_undocked(ship: ShipState, station: StationState)
signal ship_orders_changed(ship: ShipState)
signal credits_changed(credits: int, delta: int, reason: String)
signal reputation_changed(faction: StringName, value: float)
signal station_built(station: StationState)
signal missions_changed
## Log entry for the player. category: &"trade" | &"combat" | &"company" | &"mission" | &"info"
signal message(category: StringName, text: String)

const SAVE_VERSION := 1

var seed_value := 0
var time := 0.0  # simulated seconds since the game began
var sectors: Dictionary[int, SectorState] = {}
var stations: Dictionary[int, StationState] = {}
var ships: Dictionary[int, ShipState] = {}
var credits := 0
var player_ship_id := -1
## faction id -> standing with the player, -1 (hostile) .. 1 (allied)
var reputation: Dictionary = {}
## Array of {id, type, title, text, reward, state: &"offered"|&"active"|&"done"|&"failed", ...}
var missions: Array[Dictionary] = []

var rng := RandomNumberGenerator.new()
var _next_id := 1


# --- Time --------------------------------------------------------------------------------

## Advances the galaxy. Called every physics tick by the game, or in big steps by tests.
func advance(delta: float) -> void:
	time += delta
	for station: StationState in stations.values():
		_produce(station, delta)


func _produce(station: StationState, delta: float) -> void:
	var def := station.def()
	var hours := delta / 3600.0
	var share := 1.0  # limited by the scarcest input and by free space
	for ware: StringName in def.consumes:
		share = minf(share, float(station.stock.get(ware, 0.0)) / (float(def.consumes[ware]) * hours))
	var room := 0.0 if not def.produces.is_empty() else 1.0
	for ware: StringName in def.produces:
		room = maxf(room, (float(station.capacity[ware]) - float(station.stock.get(ware, 0.0)))
			/ (float(def.produces[ware]) * hours))
	share = clampf(minf(share, room), 0.0, 1.0)
	for ware: StringName in def.consumes:
		station.stock[ware] = maxf(float(station.stock.get(ware, 0.0)) - float(def.consumes[ware]) * hours * share, 0.0)
	for ware: StringName in def.produces:
		station.stock[ware] = minf(float(station.stock.get(ware, 0.0)) + float(def.produces[ware]) * hours * share,
			float(station.capacity[ware]))


# --- Queries -----------------------------------------------------------------------------

func player_ship() -> ShipState:
	return ships.get(player_ship_id)


func ships_in_sector(sector_id: int) -> Array[ShipState]:
	var out: Array[ShipState] = []
	for ship: ShipState in ships.values():
		if ship.sector_id == sector_id:
			out.append(ship)
	return out


func stations_in_sector(sector_id: int) -> Array[StationState]:
	var out: Array[StationState] = []
	for station: StationState in stations.values():
		if station.sector_id == sector_id:
			out.append(station)
	return out


func ships_of(faction: StringName) -> Array[ShipState]:
	var out: Array[ShipState] = []
	for ship: ShipState in ships.values():
		if ship.owner == faction:
			out.append(ship)
	return out


func is_hostile(a: StringName, b: StringName) -> bool:
	if a == b:
		return false
	if a == &"red_wake" or b == &"red_wake":
		return true
	if a == &"player":
		return float(reputation.get(b, 0.0)) <= -0.5
	if b == &"player":
		return float(reputation.get(a, 0.0)) <= -0.5
	return false


## Sector ids from `from_id` to `to_id` including both, or [] if unreachable.
func find_route(from_id: int, to_id: int) -> Array[int]:
	var came := {from_id: from_id}
	var queue: Array[int] = [from_id]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		if current == to_id:
			var route: Array[int] = [to_id]
			while route[0] != from_id:
				route.push_front(came[route[0]])
			return route
		for gate in sectors[current].gates:
			if not came.has(gate.to):
				came[gate.to] = current
				queue.append(gate.to)
	return []


# --- Commands (player and AI use the same ones) ---------------------------------------------

## The docked ship buys from / sells to the station it is docked at.
func buy(ship_id: int, ware: StringName, amount: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not ship.is_docked():
		return "Not docked"
	var station := stations[ship.docked_at]
	if not station.sells(ware) or amount <= 0 or station.units(ware) < amount:
		return "Not enough in stock"
	if float(GameData.WARES[ware].volume) * amount > ship.cargo_free() + 0.001:
		return "Not enough cargo space"
	var cost := station.price(ware) * amount
	if ship.owner == &"player":
		if cost > credits:
			return "Not enough credits"
		add_credits(-cost, "Bought %d %s" % [amount, GameData.ware_name(ware)])
	station.credits += cost
	station.stock[ware] = float(station.stock[ware]) - amount
	ship.cargo[ware] = int(ship.cargo.get(ware, 0)) + amount
	return ""


func sell(ship_id: int, ware: StringName, amount: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not ship.is_docked():
		return "Not docked"
	var station := stations[ship.docked_at]
	if not station.buys(ware):
		return "%s does not buy %s" % [station.name, GameData.ware_name(ware)]
	if amount <= 0 or int(ship.cargo.get(ware, 0)) < amount:
		return "Not enough cargo"
	if float(station.stock.get(ware, 0.0)) + amount > float(station.capacity[ware]):
		return "The station is full"
	var pay := station.price(ware) * amount
	if pay > station.credits:
		return "The station cannot pay"
	station.credits -= pay
	station.stock[ware] = float(station.stock.get(ware, 0.0)) + amount
	ship.cargo[ware] = int(ship.cargo[ware]) - amount
	if ship.cargo[ware] == 0:
		ship.cargo.erase(ware)
	if ship.owner == &"player":
		add_credits(pay, "Sold %d %s" % [amount, GameData.ware_name(ware)])
	return ""


func add_credits(delta: int, reason: String) -> void:
	credits += delta
	credits_changed.emit(credits, delta, reason)


## Replaces the ship's orders. Order dictionaries are described in docs/game-design.md.
func set_orders(ship_id: int, orders: Array[Dictionary]) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null:
		return "No such ship"
	ship.orders = orders
	ship_orders_changed.emit(ship)
	return ""


func buy_ship(_station_id: int, _ship_class: StringName) -> String:
	return "Not available yet"


func accept_mission(_mission_id: int) -> String:
	return "Not available yet"


func build_station(_type: StringName, _sector_id: int, _pos: Vector3) -> String:
	return "Not available yet"


# --- Reports from the 3D world about ships it flies (ShipState.in_world) --------------------

func report_motion(ship_id: int, pos: Vector3, vel: Vector3, rot: Quaternion) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship != null:
		ship.pos = pos
		ship.vel = vel
		ship.rot = rot


func report_damage(ship_id: int, hull: float, shield: float, _attacker_id: int = -1) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship != null:
		ship.hull = hull
		ship.shield = shield


func report_destroyed(ship_id: int, killer_id: int = -1) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null:
		return
	ships.erase(ship_id)
	var killer: ShipState = ships.get(killer_id)
	ship_destroyed.emit(ship, killer.owner if killer != null else &"")


func report_docked(ship_id: int, station_id: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	var station: StationState = stations.get(station_id)
	if ship == null or station == null or ship.is_docked():
		return
	ship.docked_at = station_id
	ship.sector_id = station.sector_id
	ship.pos = station.pos
	ship.vel = Vector3.ZERO
	ship_docked.emit(ship, station)


func undock(ship_id: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not ship.is_docked():
		return
	var station := stations[ship.docked_at]
	ship.docked_at = -1
	ship_undocked.emit(ship, station)


## The ship flew through the gate leading to `to_sector`.
func report_gate_jump(ship_id: int, to_sector: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not sectors.has(to_sector):
		return
	var from := ship.sector_id
	ship.sector_id = to_sector
	ship.pos = sectors[to_sector].gate_to(from).get("pos", Vector3.ZERO)
	ship_sector_changed.emit(ship, from)


## The current task (goto, dock...) reached its goal.
func report_task_done(_ship_id: int) -> void:
	pass


# --- Creation ----------------------------------------------------------------------------

func add_sector(sector: SectorState) -> SectorState:
	sector.id = _take_id()
	sectors[sector.id] = sector
	return sector


func add_station(type: StringName, station_name: String, sector_id: int, pos: Vector3, owner: StringName) -> StationState:
	var s := StationState.new()
	s.id = _take_id()
	s.type = type
	s.name = station_name
	s.sector_id = sector_id
	s.pos = pos
	s.owner = owner
	var def := s.def()
	for side: Dictionary in [def.produces, def.consumes]:
		for ware: StringName in side:
			s.capacity[ware] = maxf(float(side[ware]) * 4.0, 200.0)
			s.stock[ware] = s.capacity[ware] * rng.randf_range(0.3, 0.7)
	stations[s.id] = s
	return s


func add_ship(ship_class: StringName, sector_id: int, pos: Vector3, owner: StringName, ship_name := "") -> ShipState:
	var s := ShipState.new()
	s.id = _take_id()
	s.ship_class = ship_class
	s.sector_id = sector_id
	s.pos = pos
	s.owner = owner
	s.name = ship_name if not ship_name.is_empty() else "%s %d" % [s.def().name, s.id]
	ships[s.id] = s
	ship_spawned.emit(s)
	return s


func _take_id() -> int:
	_next_id += 1
	return _next_id - 1


## options: {seed: int, credits: int, difficulty: StringName}
static func new_game(options: Dictionary = {}) -> GalaxySim:
	var sim := GalaxySim.new()
	sim.seed_value = options.get("seed", 1)
	sim.rng.seed = sim.seed_value
	sim.credits = options.get("credits", 25000)
	GalaxyBuilder.build(sim)
	return sim


# --- Saving ------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := {version = SAVE_VERSION, seed_value = seed_value, time = time, credits = credits,
		player_ship_id = player_ship_id, reputation = reputation.duplicate(), missions = missions.duplicate(true),
		next_id = _next_id, rng_state = rng.state, sectors = [], stations = [], ships = []}
	for s: SectorState in sectors.values():
		d.sectors.append(s.to_dict())
	for s: StationState in stations.values():
		d.stations.append(s.to_dict())
	for s: ShipState in ships.values():
		d.ships.append(s.to_dict())
	return d


## Returns null if the save is from an unknown version.
static func from_dict(d: Dictionary) -> GalaxySim:
	if d.get("version", 0) != SAVE_VERSION:
		return null
	var sim := GalaxySim.new()
	sim.seed_value = d.seed_value
	sim.time = d.time
	sim.credits = d.credits
	sim.player_ship_id = d.player_ship_id
	sim.reputation = d.reputation
	sim.missions.assign(d.missions)
	sim._next_id = d.next_id
	sim.rng.seed = d.seed_value
	sim.rng.state = d.rng_state
	for e: Dictionary in d.sectors:
		sim.sectors[e.id] = SectorState.from_dict(e)
	for e: Dictionary in d.stations:
		sim.stations[e.id] = StationState.from_dict(e)
	for e: Dictionary in d.ships:
		sim.ships[e.id] = ShipState.from_dict(e)
	return sim
