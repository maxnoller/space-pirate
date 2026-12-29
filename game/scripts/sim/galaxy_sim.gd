class_name GalaxySim
extends RefCounted
## The whole galaxy as plain data: no nodes, no rendering, runs headless and saves to a
## dictionary. UI and the 3D world read its state and change it only through the methods below.
## Commands return "" on success or a short player-readable reason why not.
##
## All state lives here; the rules are static functions in the other sim_*.gd files, so there are
## no reference cycles and nothing that a save could miss.

signal ship_spawned(ship: ShipState)
signal ship_destroyed(ship: ShipState, killer: StringName)
signal ship_sector_changed(ship: ShipState, from_sector: int)
signal ship_docked(ship: ShipState, station: StationState)
signal ship_undocked(ship: ShipState, station: StationState)
signal ship_orders_changed(ship: ShipState)
## `ship.task` was replaced (the world layer can hand it to the AiPilot).
signal ship_task_changed(ship: ShipState)
signal credits_changed(credits: int, delta: int, reason: String)
signal reputation_changed(faction: StringName, value: float)
signal relation_changed(a: StringName, b: StringName, value: float)
signal sector_owner_changed(sector: SectorState, from: StringName)
signal station_built(station: StationState)
## A construction site was set up (it is already in `stations`, `is_built()` is false).
signal station_started(station: StationState)
## The player now flies another ship: after switch_ship(), or a replacement after being destroyed.
signal player_ship_changed(ship: ShipState)
signal missions_changed
## Progress of one active mission moved.
signal mission_updated(mission: Dictionary)
## Log entry for the player. category: &"trade" | &"combat" | &"company" | &"mission" | &"info"
signal message(category: StringName, text: String)

const SAVE_VERSION := 2
## Longest slice of time worked out in one go; longer advances are split. Fights need the short steps.
const MAX_STEP := 2.0
const SHIP_INTERVAL := 0.5     # every ship is looked at this often...
const STATION_INTERVAL := 2.0  # ...and every station this often, spread evenly over the ticks
## Hops of a route through a lawless sector count this much extra.
const LAWLESS_DETOUR := 1.5
const PLAYER := &"player"
## Seconds between two values of price_history(), and how many are kept (24 hours).
const PRICE_INTERVAL := 300.0
const PRICES_KEPT := 288
## [job, seconds between runs]; rare ones first, so a frequent one cannot starve them.
const SLOW_JOBS := [[&"expansion", 1800.0], [&"diplomacy", 1500.0], [&"wars", 60.0], [&"company", 60.0], [&"resources", 60.0],
	[&"prices", PRICE_INTERVAL / 19.0], [&"mission_offers", 13.0], [&"factions", 5.0], [&"missions", 1.0]]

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

## Where the player docked last: the place the insurance brings them back to.
var last_station_id := -1
## The mission whose target the HUD points at, or -1.
var tracked_mission_id := -1
## faction -> {faction -> -1..1}, symmetric, without the player (see `reputation`).
var relations: Dictionary = {}
## faction -> credits
var treasuries: Dictionary = {}
## Destroyed NPC ships waiting for a shipyard: {ship_class, owner, duty, since}
var rebuilds: Array[Dictionary] = []
## Pilots looking for work: {id, name, skill, wage, fee}
var recruits: Array[Dictionary] = []
## The company's last bookings, newest last: {time, delta, reason, category, source: ship or station id or -1}
var ledger: Array[Dictionary] = []
## Counters since the start of the game: ships_lost, ships_built, kills, player_kills, player_deaths, missions_done, trade_volume...
var stats: Dictionary = {}

## ware -> PackedInt32Array of average prices, see price_history()
var price_log: Dictionary = {}

var rng := RandomNumberGenerator.new()
var _next_id := 1

# Saved helpers of the sim_*.gd rules.
var trade_jobs: Array[Dictionary] = []      # ships waiting for a deal, see SimTrade
var ledger_buckets: Array[Dictionary] = []  # five-minute sums, see SimCompany
var _due: Dictionary = {}
var _price_cursor := 0
var _ship_credit := 0.0
var _ship_cursor := 0
var _station_credit := 0.0
var _station_cursor := 0

# Derived from the state above, never saved.
var _ship_ring: Array[ShipState] = []
var _station_ring: Array[StationState] = []
var _sector_ships: Dictionary[int, Array] = {}  # order matters for a repeatable future, so this one is saved
var _sector_stations: Dictionary[int, Array] = {}
var _sellers: Dictionary = {}  # ware -> Array[StationState]
var _buyers: Dictionary = {}
var _market_dirty := true
var _routes_dirty := true
var _next_hop: Dictionary = {}   # from -> {to -> next sector}
var _hops: Dictionary = {}       # from -> {to -> number of jumps}
var _legs: Dictionary = {}       # from -> {to -> metres between the first and the last gate}
var _hostile: Dictionary = {}    # faction -> {faction -> bool}, refreshed every second


# --- Time --------------------------------------------------------------------------------

## Advances the galaxy. Called every physics tick by the game, or in big steps by tests.
func advance(delta: float) -> void:
	while delta > MAX_STEP:
		_step(MAX_STEP)
		delta -= MAX_STEP
	if delta > 0.0:
		_step(delta)


func _step(delta: float) -> void:
	time += delta
	if _hostile.is_empty() or due(&"hostility", 1.0):
		refresh_hostility()

	var count := _station_ring.size()
	_station_credit = minf(_station_credit + count * delta / STATION_INTERVAL, count)
	while _station_credit >= 1.0:
		_station_credit -= 1.0
		if _station_cursor >= _station_ring.size():
			_station_cursor = 0
		var station := _station_ring[_station_cursor]
		_station_cursor += 1
		SimEconomy.update_station(self, station)

	count = _ship_ring.size()
	_ship_credit = minf(_ship_credit + count * delta / SHIP_INTERVAL, count)
	while _ship_credit >= 1.0 and not _ship_ring.is_empty():
		_ship_credit -= 1.0
		if _ship_cursor >= _ship_ring.size():
			_ship_cursor = 0
		var ship := _ship_ring[_ship_cursor]
		_ship_cursor += 1
		if ship.listed_sector != ship.sector_id:
			_list_ship(ship)
		SimShips.update(self, ship)

	SimTrade.process(self, maxi(1, roundi(delta * 60.0)))

	# Slow business. In real time one kind per tick at most, so it never adds up to a spike.
	for job: Array in SLOW_JOBS:
		if due(job[0], job[1]):
			_run_slow(job[0])
			if delta < 0.5:
				break


func _run_slow(job: StringName) -> void:
	match job:
		&"missions": SimMissions.update(self)
		&"factions": SimFactions.update(self)
		&"prices": SimTrade.log_next_price(self)
		&"mission_offers": SimMissions.refresh_offers(self)
		&"company": SimCompany.update(self)
		&"wars": SimFactions.update_wars(self, 60.0)
		&"diplomacy": SimFactions.diplomacy(self)
		&"expansion": SimFactions.expand(self)
		&"resources": SimEconomy.regrow_resources(self, 60.0)


## True once per `interval` of simulated time.
func due(job: StringName, interval: float) -> bool:
	if time < float(_due.get(job, 0.0)):
		return false
	_due[job] = time + interval
	return true


# --- Queries -----------------------------------------------------------------------------

func player_ship() -> ShipState:
	return ships.get(player_ship_id)


func ships_in_sector(sector_id: int) -> Array[ShipState]:
	var out: Array[ShipState] = []
	for ship: ShipState in _sector_ships.get(sector_id, []):
		if ship.sector_id == sector_id:
			out.append(ship)
	return out


func stations_in_sector(sector_id: int) -> Array[StationState]:
	var out: Array[StationState] = []
	out.assign(_sector_stations.get(sector_id, []))
	return out


func ships_of(faction: StringName) -> Array[ShipState]:
	var out: Array[ShipState] = []
	for ship: ShipState in _ship_ring:
		if ship.owner == faction:
			out.append(ship)
	return out


func stations_of(faction: StringName) -> Array[StationState]:
	var out: Array[StationState] = []
	for station: StationState in _station_ring:
		if station.owner == faction:
			out.append(station)
	return out


func is_hostile(a: StringName, b: StringName) -> bool:
	if a == b:
		return false
	if a == PLAYER:
		return float(reputation.get(b, 0.0)) <= -0.5
	if b == PLAYER:
		return float(reputation.get(a, 0.0)) <= -0.5
	return relation(a, b) <= -0.5


## Standing between two factions, -1..1. With the player it is the reputation.
func relation(a: StringName, b: StringName) -> float:
	if a == b:
		return 1.0
	if a == PLAYER:
		return float(reputation.get(b, 0.0))
	if b == PLAYER:
		return float(reputation.get(a, 0.0))
	return float(relations.get(a, {}).get(b, 0.0))


## Sector ids from `from_id` to `to_id` including both, or [] if unreachable. Ships fly this very
## route: the fewest jumps, avoiding lawless sectors unless that costs two jumps more.
func find_route(from_id: int, to_id: int) -> Array[int]:
	_ensure_routes()
	if from_id == to_id:
		return [from_id]
	if not _next_hop.get(from_id, {}).has(to_id):
		return []
	var route: Array[int] = [from_id]
	while route[-1] != to_id:
		route.append(_next_hop[route[-1]][to_id])
	return route


## Number of jumps between two sectors on that route, -1 if unreachable.
func jumps(from_id: int, to_id: int) -> int:
	_ensure_routes()
	return int(_hops.get(from_id, {}).get(to_id, -1))


## Flight time in seconds of a ship class between two places, without docking.
func travel_time(ship_class: StringName, from_sector: int, from_pos: Vector3, to_sector: int, to_pos: Vector3) -> float:
	_ensure_routes()
	return SimShips.travel_time(self, float(GameData.SHIP_CLASSES[ship_class].travel_speed), from_sector, from_pos, to_sector, to_pos)


## Seconds until the ship reaches the place it is heading for, 0 if it is not going anywhere.
func eta(ship_id: int) -> float:
	var ship: ShipState = ships.get(ship_id)
	return SimShips.eta(self, ship) if ship != null else 0.0


## The best runs between stations the company knows, best first:
## {ware, from, to, amount, buy_price, sell_price, profit, seconds, jumps, per_hour}.
## options: {ship: id (cargo, position and speed; default the player ship), max_jumps := 4, limit := 10, ware}.
## Looks through the whole market, about 2 ms: call it when a screen opens, not every frame.
func best_trades(options: Dictionary = {}) -> Array[Dictionary]:
	return SimTrade.best_trades(self, options)


## Prices of a ware in all known stations: {min, max, avg, cheapest: station id that sells it or -1,
## dearest: station id that buys it or -1, sellers, buyers}.
func price_range(ware: StringName) -> Dictionary:
	return SimTrade.price_range(self, ware)


## Average price of a ware over all lawful stations every PRICE_INTERVAL seconds, oldest first, the last 24 hours at most.
func price_history(ware: StringName) -> PackedInt32Array:
	return price_log.get(ware, PackedInt32Array())


## {id, name, text, color, reputation, sectors, stations, ships, freighters, miners, warships, treasury,
## allies: [ids], enemies: [ids], relations: {id: value}, fine: cost of settle_fine() or 0}
func faction_info(faction: StringName) -> Dictionary:
	return SimFactions.info(self, faction)


## Sums of the last `seconds` (five-minute resolution, at most 24 h): {income, expense, net, by_category: {category: net}}.
## Categories: trade, ships, pilots, stations, missions, bounties, repairs, fines, other.
func ledger_totals(seconds := 3600.0) -> Dictionary:
	return SimCompany.ledger_totals(self, seconds)


## Net result per five minutes for a graph, oldest first, `count` values.
func ledger_series(count := 24) -> PackedInt64Array:
	return SimCompany.ledger_series(self, count)


## Cash plus resale value of ships and stations.
func company_value() -> int:
	return SimCompany.company_value(self)


## "" if the ship may dock there, else why not.
func can_dock(ship_id: int, station_id: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	var station: StationState = stations.get(station_id)
	if ship == null or station == null:
		return "No such station"
	if is_hostile(ship.owner, station.owner):
		return "%s refuses docking" % GameData.FACTIONS[station.owner].name
	return ""


## Nearest station in the ship's sector that lets it dock, or null.
func nearest_station(ship: ShipState) -> StationState:
	return SimShips.nearest_station(self, ship)


## What a shipyard offers: {ship_class, price, available: bool, reason: "" or what is missing}.
func ships_for_sale(station_id: int) -> Array[Dictionary]:
	return SimCompany.ships_for_sale(self, station_id)


## Price of a new ship at this shipyard now.
func ship_price(station_id: int, ship_class: StringName) -> int:
	return SimCompany.ship_price(self, station_id, ship_class)


func resale_value(ship_id: int) -> int:
	return SimCompany.resale_value(self, ship_id)


func repair_cost(ship_id: int) -> int:
	return SimCompany.repair_cost(self, ship_id)


## Pilots who want a job: {id, name, skill: 0..5, wage: credits per hour, fee: paid once}. Refreshed now and then.
func pilots_for_hire() -> Array[Dictionary]:
	return recruits


## Cost of a company station: {fee, materials: {ware: units}, deposit: paid into its budget to buy them, total,
## capital: credits it should have (transfer_station_credits) once it runs}.
func station_cost(type: StringName) -> Dictionary:
	return SimCompany.station_cost(type)


func can_build_at(type: StringName, sector_id: int, pos: Vector3) -> String:
	return SimCompany.can_build_at(self, type, sector_id, pos)


## Where a mission leads: {sector, pos, station: id or -1, ship: id or -1}, or {} if nowhere special.
func mission_target(mission_id: int) -> Dictionary:
	return SimMissions.target(self, mission_id)


func mission(mission_id: int) -> Dictionary:
	for m in missions:
		if m.id == mission_id:
			return m
	return {}


## One line for lists: "Trade run: Ore to Cinder Smelting".
func order_text(order: Dictionary) -> String:
	return SimShips.order_text(self, order)


## What the ship is doing right now, one line.
func ship_status(ship_id: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	return SimShips.status_text(self, ship) if ship != null else "Lost"


# --- Commands (player and AI use the same ones) ---------------------------------------------

## The docked ship buys from / sells to the station it is docked at, for StationState.bulk_price() per unit.
func buy(ship_id: int, ware: StringName, amount: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not ship.is_docked():
		return "Not docked"
	var station := stations[ship.docked_at]
	if not station.sells(ware) or amount <= 0 or station.units(ware) < amount:
		return "Not enough in stock"
	if float(GameData.WARES[ware].volume) * amount > ship.cargo_free() + 0.001:
		return "Not enough cargo space"
	var price := station.bulk_price(ware, amount, true)
	var cost := price * amount
	if ship.owner == PLAYER:
		if cost > credits:
			return "Not enough credits"
		add_credits(-cost, "Bought %d %s" % [amount, GameData.ware_name(ware)], &"trade", ship.id)
	station.credits += cost
	station.earned += cost
	station.stock[ware] = float(station.stock[ware]) - amount
	ship.cargo[ware] = int(ship.cargo.get(ware, 0)) + amount
	SimCompany.record_trade(self, ship, station, &"buy", ware, amount, price)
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
	var price := station.bulk_price(ware, amount, false)
	var pay := price * amount
	if pay > station.credits:
		return "The station cannot pay"
	station.credits -= pay
	station.spent += pay
	station.stock[ware] = float(station.stock.get(ware, 0.0)) + amount
	ship.cargo[ware] = int(ship.cargo[ware]) - amount
	if ship.cargo[ware] == 0:
		ship.cargo.erase(ware)
	if ship.owner == PLAYER:
		add_credits(pay, "Sold %d %s" % [amount, GameData.ware_name(ware)], &"trade", ship.id)
	SimCompany.record_trade(self, ship, station, &"sell", ware, amount, price)
	return ""


## `category` and `source` (ship or station id) sort the booking in the ledger.
func add_credits(delta: int, reason: String, category: StringName = &"other", source := -1) -> void:
	credits += delta
	SimCompany.book(self, delta, reason, category, source)
	credits_changed.emit(credits, delta, reason)


## Replaces the ship's orders. Order dictionaries are described in docs/game-design.md.
func set_orders(ship_id: int, orders: Array[Dictionary]) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null:
		return "No such ship"
	if ship.owner == PLAYER:
		for order in orders:
			var problem := SimShips.check_order(self, ship, order)
			if not problem.is_empty():
				return problem
	SimShips.replace_orders(self, ship, orders)
	return ""


## Appends one order to the ship's list.
func add_order(ship_id: int, order: Dictionary) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null:
		return "No such ship"
	var problem := SimShips.check_order(self, ship, order) if ship.owner == PLAYER else ""
	if problem.is_empty():
		ship.orders.append(order)
		if ship.orders.size() == 1:
			SimShips.replace_orders(self, ship, ship.orders)
		else:
			ship_orders_changed.emit(ship)
	return problem


## Buys a ship at a shipyard. It is delivered at once, docked there, without a pilot. If the player is docked
## at the same yard, switch_ship() moves over to it. The newest ship is the last of ships_of(&"player").
func buy_ship(station_id: int, ship_class: StringName) -> String:
	return SimCompany.buy_ship(self, station_id, ship_class)


## Sells a docked company ship to the shipyard it is docked at.
func sell_ship(ship_id: int) -> String:
	return SimCompany.sell_ship(self, ship_id)


## Repairs a docked company ship for repair_cost().
func repair_ship(ship_id: int) -> String:
	return SimCompany.repair_ship(self, ship_id)


## The player takes over another company ship docked at the same station. The old ship stays there.
func switch_ship(ship_id: int) -> String:
	return SimCompany.switch_ship(self, ship_id)


func rename_ship(ship_id: int, new_name: String) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or ship.owner != PLAYER:
		return "Not your ship"
	if new_name.strip_edges().is_empty():
		return "A ship needs a name"
	ship.name = new_name.strip_edges().left(40)
	return ""


## Puts a pilot from pilots_for_hire() on a company ship; -1 = the cheapest one.
func hire_pilot(ship_id: int, pilot_id := -1) -> String:
	return SimCompany.hire_pilot(self, ship_id, pilot_id)


func dismiss_pilot(ship_id: int) -> String:
	return SimCompany.dismiss_pilot(self, ship_id)


## Moves cargo between two company ships docked at the same station.
func transfer_cargo(from_ship: int, to_ship: int, ware: StringName, amount: int) -> String:
	return SimCompany.transfer_cargo(self, from_ship, to_ship, ware, amount)


## Throws cargo overboard.
func jettison(ship_id: int, ware: StringName, amount: int) -> String:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or amount <= 0 or int(ship.cargo.get(ware, 0)) < amount:
		return "Not enough cargo"
	ship.cargo[ware] = int(ship.cargo[ware]) - amount
	if ship.cargo[ware] == 0:
		ship.cargo.erase(ware)
	return ""


## Moves credits from the company to one of its stations, or back if negative.
func transfer_station_credits(station_id: int, amount: int) -> String:
	return SimCompany.transfer_station_credits(self, station_id, amount)


## The budget a company station keeps; what it earns above that is sent to the company every minute.
func set_station_budget(station_id: int, budget: int) -> String:
	var station: StationState = stations.get(station_id)
	if station == null or station.owner != PLAYER:
		return "Not your station"
	station.budget = maxi(budget, 0)
	return ""


## Pays off a bad reputation so that the faction lets the player dock again. Pirates do not take fines.
func settle_fine(faction: StringName) -> String:
	return SimFactions.settle_fine(self, faction)


func accept_mission(mission_id: int) -> String:
	return SimMissions.accept(self, mission_id)


func abandon_mission(mission_id: int) -> String:
	return SimMissions.abandon(self, mission_id)


func track_mission(mission_id: int) -> void:
	tracked_mission_id = mission_id
	missions_changed.emit()


## Founds a construction site for station_cost(). It buys its materials from freighters and is
## finished some minutes after the last delivery (station_built).
func build_station(type: StringName, sector_id: int, pos: Vector3) -> String:
	return SimCompany.build_station(self, type, sector_id, pos)


func change_reputation(faction: StringName, delta: float) -> void:
	SimFactions.change_reputation(self, faction, delta)


# --- Reports from the 3D world about ships it flies (ShipState.in_world) --------------------

func report_motion(ship_id: int, pos: Vector3, vel: Vector3, rot: Quaternion) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship != null:
		ship.pos = pos
		ship.vel = vel
		ship.rot = rot


func report_damage(ship_id: int, hull: float, shield: float, attacker_id: int = -1) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship != null:
		ship.hull = hull
		ship.shield = shield
		var attacker: ShipState = ships.get(attacker_id)
		if attacker != null:
			SimCombat.attacked(self, ship, attacker)


## Also used by the simulation itself, so every ship ends here exactly once. If it was the player's own ship,
## player_ship() is the insured replacement, docked at a station, when this returns.
func report_destroyed(ship_id: int, killer_id: int = -1) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null:
		return
	var killer: ShipState = ships.get(killer_id)
	remove_ship(ship)
	SimCombat.destroyed(self, ship, killer)
	ship_destroyed.emit(ship, killer.owner if killer != null else &"")
	if ship_id == player_ship_id:
		SimCompany.respawn_player(self, ship)


func report_docked(ship_id: int, station_id: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	var station: StationState = stations.get(station_id)
	if ship == null or station == null or ship.is_docked():
		return
	var refusal := can_dock(ship_id, station_id)
	if not refusal.is_empty():
		if ship.owner == PLAYER:
			message.emit(&"info", refusal)
		SimShips.dock_refused(self, ship)
		return
	ship.docked_at = station_id
	move_to_sector(ship, station.sector_id)
	ship.pos = station.pos
	ship.vel = Vector3.ZERO
	if ship_id == player_ship_id:
		last_station_id = station_id
	SimShips.docked(self, ship, station)
	ship_docked.emit(ship, station)
	SimMissions.on_docked(self, ship, station)


func undock(ship_id: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not ship.is_docked():
		return
	var station := stations[ship.docked_at]
	ship.docked_at = -1
	ship_undocked.emit(ship, station)
	SimMissions.on_undocked(self, ship, station)


## The ship flew through the gate leading to `to_sector`.
func report_gate_jump(ship_id: int, to_sector: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or not sectors.has(to_sector):
		return
	var from := ship.sector_id
	move_to_sector(ship, to_sector)
	ship.pos = sectors[to_sector].gate_to(from).get("pos", Vector3.ZERO)
	ship_sector_changed.emit(ship, from)
	SimShips.jumped(self, ship)


## The ship picked up loose cargo, for example ore from a broken rock. Returns the units that fitted.
func report_collected(ship_id: int, ware: StringName, units: int) -> int:
	var ship: ShipState = ships.get(ship_id)
	if ship == null or units <= 0:
		return 0
	var taken := mini(units, int((ship.cargo_free() + 0.001) / float(GameData.WARES[ware].volume)))
	if taken > 0:
		ship.cargo[ware] = int(ship.cargo.get(ware, 0)) + taken
	return maxi(taken, 0)


## The current task (goto, dock...) reached its goal.
func report_task_done(ship_id: int) -> void:
	var ship: ShipState = ships.get(ship_id)
	if ship != null:
		SimShips.task_done(self, ship)


# --- Creation ----------------------------------------------------------------------------

func add_sector(sector: SectorState) -> SectorState:
	sector.id = _take_id()
	sectors[sector.id] = sector
	_routes_dirty = true
	return sector


func add_station(type: StringName, station_name: String, sector_id: int, pos: Vector3, owner: StringName) -> StationState:
	var s := StationState.new()
	s.id = _take_id()
	s.type = type
	s.name = station_name
	s.sector_id = sector_id
	s.pos = pos
	s.owner = owner
	s.clock = time
	SimEconomy.set_up_market(self, s)
	stations[s.id] = s
	_index_station(s)
	return s


func add_ship(ship_class: StringName, sector_id: int, pos: Vector3, owner: StringName, ship_name := "") -> ShipState:
	var s := ShipState.new()
	s.id = _take_id()
	s.ship_class = ship_class
	s.sector_id = sector_id
	s.pos = pos
	s.owner = owner
	s.name = ship_name if not ship_name.is_empty() else "%s %d" % [s.def().name, s.id]
	s.clock = time
	ships[s.id] = s
	_ship_ring.append(s)
	_list_ship(s)
	ship_spawned.emit(s)
	return s


## options: {seed: int, credits: int, difficulty: StringName (&"easy" | &"normal" | &"hard")}
static func new_game(options: Dictionary = {}) -> GalaxySim:
	var sim := GalaxySim.new()
	sim.seed_value = options.get("seed", 1)
	sim.rng.seed = sim.seed_value
	sim.credits = options.get("credits", 25000)
	sim.difficulty = options.get("difficulty", &"normal")
	GalaxyBuilder.build(sim)
	SimMissions.start_opening(sim)
	for i in GameData.WARES.size():
		SimTrade.log_next_price(sim)
	sim._prepare()
	return sim


# --- Used by the sim_*.gd rules, not by UI or world ---------------------------------------

## &"easy" | &"normal" | &"hard": how often pirates find the company's ships worth it.
var difficulty: StringName = &"normal"


## Works out the derived tables now instead of in the middle of the first ticks.
func _prepare() -> void:
	_ensure_routes()
	if _market_dirty:
		_rebuild_market()


func _take_id() -> int:
	_next_id += 1
	return _next_id - 1


func count_stat(key: StringName, amount := 1) -> void:
	stats[key] = int(stats.get(key, 0)) + amount


func move_to_sector(ship: ShipState, sector_id: int) -> void:
	ship.sector_id = sector_id
	if ship.listed_sector != sector_id:
		_list_ship(ship)
	if ship.owner == PLAYER:
		sectors[sector_id].known = true


## Files the ship under the sector it is in.
func _list_ship(ship: ShipState) -> void:
	if _sector_ships.has(ship.listed_sector):
		_sector_ships[ship.listed_sector].erase(ship)
	if not _sector_ships.has(ship.sector_id):
		_sector_ships[ship.sector_id] = []
	_sector_ships[ship.sector_id].append(ship)
	ship.listed_sector = ship.sector_id


func remove_ship(ship: ShipState) -> void:
	SimTrade.clear_deal(self, ship)
	ships.erase(ship.id)
	if _sector_ships.has(ship.listed_sector):
		_sector_ships[ship.listed_sector].erase(ship)
	var index := _ship_ring.find(ship)
	if index >= 0:
		_ship_ring.remove_at(index)
		if index < _ship_cursor:
			_ship_cursor -= 1


func _index_station(station: StationState) -> void:
	_station_ring.append(station)
	if not _sector_stations.has(station.sector_id):
		_sector_stations[station.sector_id] = []
	_sector_stations[station.sector_id].append(station)
	_market_dirty = true


## Call after a station started or stopped trading wares.
func market_changed() -> void:
	_market_dirty = true


func sellers_of(ware: StringName) -> Array:
	if _market_dirty:
		_rebuild_market()
	return _sellers[ware]


func buyers_of(ware: StringName) -> Array:
	if _market_dirty:
		_rebuild_market()
	return _buyers[ware]


func _rebuild_market() -> void:
	_market_dirty = false
	for ware: StringName in GameData.WARES:
		_sellers[ware] = []
		_buyers[ware] = []
	for station in _station_ring:
		for ware: StringName in station.capacity:
			if station.sells(ware):
				_sellers[ware].append(station)
			if station.buys(ware):
				_buyers[ware].append(station)


func refresh_hostility() -> void:
	for a: StringName in GameData.FACTIONS:
		var row := {}
		for b: StringName in GameData.FACTIONS:
			row[b] = is_hostile(a, b)
		_hostile[a] = row


## Factions this one shoots at, as {faction: bool}. Up to a second old; is_hostile() is exact.
func hostile_map(faction: StringName) -> Dictionary:
	if _hostile.is_empty():
		refresh_hostility()
	return _hostile.get(faction, {})


func hops_from(sector_id: int) -> Dictionary:
	_ensure_routes()
	return _hops[sector_id]


func next_sector(from_id: int, to_id: int) -> int:
	_ensure_routes()
	return int(_next_hop.get(from_id, {}).get(to_id, -1))


## Metres between arriving behind the first gate and reaching the last one.
func leg_length(from_id: int, to_id: int) -> float:
	return float(_legs[from_id][to_id])


## Call after changing gates of an existing sector.
func invalidate_routes() -> void:
	_routes_dirty = true


func _ensure_routes() -> void:
	if not _routes_dirty:
		return
	_routes_dirty = false
	_next_hop.clear()
	_hops.clear()
	_legs.clear()
	for source: int in sectors:
		# Dijkstra; the galaxy is small, so a plain scan for the cheapest open sector will do.
		var cost := {source: 0.0}
		var came := {}
		var open := {source: true}
		while not open.is_empty():
			var current := -1
			for id: int in open:
				if current < 0 or cost[id] < cost[current]:
					current = id
			open.erase(current)
			for gate in sectors[current].gates:
				var enter: Vector3 = sectors[current].gate_to(came[current]).pos if came.has(current) else gate.pos
				var step := 1.0 + enter.distance_to(gate.pos) * 1.0e-6
				if sectors[gate.to].security < 0.15:
					step += LAWLESS_DETOUR
				if not cost.has(gate.to) or cost[current] + step < cost[gate.to] - 1.0e-9:
					cost[gate.to] = cost[current] + step
					came[gate.to] = current
					open[gate.to] = true
		_next_hop[source] = {}
		_hops[source] = {source: 0}
		_legs[source] = {source: 0.0}
		for target: int in came:
			var length := 0.0
			var count := 1
			var at := target
			while came[at] != source:
				var before: int = came[at]
				length += (sectors[before].gate_to(came[before]).pos as Vector3).distance_to(sectors[before].gate_to(at).pos)
				at = before
				count += 1
			_next_hop[source][target] = at
			_hops[source][target] = count
			_legs[source][target] = length


# --- Saving ------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := {version = SAVE_VERSION, seed_value = seed_value, time = time, credits = credits,
		player_ship_id = player_ship_id, reputation = reputation.duplicate(), missions = missions.duplicate(true),
		next_id = _next_id, rng_state = rng.state, sectors = [], stations = [], ships = [],
		difficulty = difficulty, last_station_id = last_station_id, tracked_mission_id = tracked_mission_id,
		relations = relations.duplicate(true), treasuries = treasuries.duplicate(), rebuilds = rebuilds.duplicate(true),
		recruits = recruits.duplicate(true), ledger = ledger.duplicate(true), stats = stats.duplicate(),
		trade_jobs = trade_jobs.duplicate(true), ledger_buckets = ledger_buckets.duplicate(true), due = _due.duplicate(),
		hostile = _hostile.duplicate(true), ship_credit = _ship_credit, ship_cursor = _ship_cursor,
		station_credit = _station_credit, station_cursor = _station_cursor, sector_ships = {},
		price_log = {}, price_cursor = _price_cursor}
	for ware: StringName in price_log:
		d.price_log[ware] = price_log[ware].duplicate()
	for s: SectorState in sectors.values():
		d.sectors.append(s.to_dict())
	for s: StationState in stations.values():
		d.stations.append(s.to_dict())
	for s: ShipState in ships.values():
		d.ships.append(s.to_dict())
	for id: int in _sector_ships:
		d.sector_ships[id] = _sector_ships[id].map(func(s: ShipState) -> int: return s.id)
	return d


## Returns null if the save is from an unknown version.
static func from_dict(d: Dictionary) -> GalaxySim:
	d = _migrate(d)
	if d.is_empty():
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
	sim.difficulty = d.difficulty
	sim.last_station_id = d.last_station_id
	sim.tracked_mission_id = d.tracked_mission_id
	sim.relations = d.relations
	sim.treasuries = d.treasuries
	sim.rebuilds.assign(d.rebuilds)
	sim.recruits.assign(d.recruits)
	sim.ledger.assign(d.ledger)
	sim.stats = d.stats
	sim.trade_jobs.assign(d.trade_jobs)
	sim.ledger_buckets.assign(d.ledger_buckets)
	sim._due = d.due
	sim._price_cursor = d.get("price_cursor", 0)
	var log: Dictionary = d.get("price_log", {})
	for ware: StringName in log:
		sim.price_log[ware] = log[ware].duplicate()
	sim._hostile = d.hostile
	sim._ship_credit = d.ship_credit
	sim._ship_cursor = d.ship_cursor
	sim._station_credit = d.station_credit
	sim._station_cursor = d.station_cursor
	for e: Dictionary in d.sectors:
		sim.sectors[e.id] = SectorState.from_dict(e)
	for e: Dictionary in d.stations:
		var station := StationState.from_dict(e)
		sim.stations[station.id] = station
		sim._index_station(station)
	for e: Dictionary in d.ships:
		var ship := ShipState.from_dict(e)
		sim.ships[ship.id] = ship
		sim._ship_ring.append(ship)
		SimTrade.reserve(sim, ship)
	for id: int in d.sector_ships:
		var list := []
		for ship_id: int in d.sector_ships[id]:
			list.append(sim.ships[ship_id])
			sim.ships[ship_id].listed_sector = id
		sim._sector_ships[id] = list
	for ship in sim._ship_ring:
		if ship.listed_sector < 0:
			sim._list_ship(ship)
	sim._prepare()
	return sim


## Brings an older save to the current version one step at a time; {} if that is impossible.
## The input is left alone. To change the format: raise SAVE_VERSION and add a step here.
static func _migrate(d: Dictionary) -> Dictionary:
	var version: int = d.get("version", 0)
	if version < 1 or version > SAVE_VERSION:
		return {}
	d = d.duplicate(true)
	if version == 1:
		# The foundation version: three sectors, no company, no factions at war. Fields that are new in
		# sectors, stations and ships fall back to their defaults.
		var fresh := GalaxySim.new()
		SimFactions.set_up(fresh)
		var defaults := fresh.to_dict()
		for key: String in defaults:
			if not d.has(key):
				d[key] = defaults[key]
		for faction: StringName in fresh.reputation:
			if not d.reputation.has(faction):
				d.reputation[faction] = fresh.reputation[faction]
		for list: Array in [d.stations, d.ships]:
			for e: Dictionary in list:
				e.clock = d.time
		for e: Dictionary in d.stations:
			# Station types need more wares now than they used to.
			var def: Dictionary = GameData.STATION_TYPES[e.type]
			for side: Dictionary in [def.produces, def.consumes, def.get("storage", {})]:
				for ware: StringName in side:
					if not e.capacity.has(ware):
						e.capacity[ware] = maxf(float(side[ware]) * SimEconomy.HOURS_STORED, 200.0)
						e.stock[ware] = floorf(e.capacity[ware] * 0.5)
		for e: Dictionary in d.sectors:
			for field: Dictionary in e.resources:
				field.max = field.amount
		for e: Dictionary in d.ships:
			if e.owner != PLAYER:
				e.duty = e.orders.duplicate(true)
		version = 2
	d.version = version
	return d
