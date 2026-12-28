class_name SimAdapter
extends RefCounted
## The one place where the screens touch parts of GalaxySim that are optional or need explaining to a
## player: wording of orders, price comparisons, and features a given GalaxySim may not have. Every
## optional feature has a `can_*` question and returns a plain reason when it is missing, so a screen
## shows "not available" instead of inventing data.

const MISSING := "Not available in this version of the simulation"


## Calls an optional method, or returns `fallback` when this GalaxySim does not have it.
static func ask(sim: GalaxySim, method: StringName, args: Array, fallback: Variant) -> Variant:
	return sim.callv(method, args) if sim.has_method(method) else fallback


## Same for commands, which answer with "" or a reason.
static func command(sim: GalaxySim, method: StringName, args: Array) -> String:
	return ask(sim, method, args, MISSING)


static func has(sim: Object, member: StringName) -> bool:
	return sim != null and (sim.has_method(member) or member in sim)


# --- Names and colours -------------------------------------------------------------------

static func faction_name(id: StringName) -> String:
	return GameData.FACTIONS[id].name if GameData.FACTIONS.has(id) else "Unclaimed"


static func faction_color(id: StringName) -> Color:
	return UiTheme.faction_color(id)


static func sector_name(sim: GalaxySim, id: int) -> String:
	return sim.sectors[id].name if sim.sectors.has(id) else "Unknown space"


static func ship_name(sim: GalaxySim, id: int) -> String:
	return sim.ships[id].name if sim.ships.has(id) else "a lost ship"


static func station_name(sim: GalaxySim, id: int) -> String:
	return sim.stations[id].name if sim.stations.has(id) else "a lost station"


static func role_name(role: StringName) -> String:
	return String(role).capitalize()


static func security_name(value: float) -> String:
	return "Safe" if value >= 0.7 else "Patrolled" if value >= 0.4 else "Risky" if value >= 0.15 else "Lawless"


static func security_color(value: float) -> Color:
	return UiTheme.good() if value >= 0.7 else UiTheme.TEXT if value >= 0.4 else UiTheme.warn() if value >= 0.15 else UiTheme.bad()


static func standing_name(value: float) -> String:
	return "Allied" if value >= 0.6 else "Friendly" if value >= 0.2 else "Neutral" if value > -0.2 \
		else "Unfriendly" if value > -0.5 else "Hostile"


static func standing_color(value: float) -> Color:
	return UiTheme.good() if value >= 0.2 else UiTheme.TEXT if value > -0.2 else UiTheme.warn() if value > -0.5 else UiTheme.bad()


static func location(sim: GalaxySim, ship: ShipState) -> String:
	if ship.is_docked():
		return "%s (docked)" % station_name(sim, ship.docked_at)
	return sector_name(sim, ship.sector_id)


static func cargo_text(cargo: Dictionary) -> String:
	var parts: PackedStringArray = []
	for ware: StringName in cargo:
		parts.append("%s %s" % [UiKit.num(cargo[ware]), GameData.ware_name(ware)])
	return ", ".join(parts) if not parts.is_empty() else "Empty"


# --- Orders ------------------------------------------------------------------------------

static func order_text(sim: GalaxySim, order: Dictionary) -> String:
	match order.get("type", &""):
		&"hold":
			return "Hold position"
		&"move":
			return "Fly to %s" % sector_name(sim, order.get("sector", -1))
		&"dock":
			return "Dock at %s" % station_name(sim, order.get("station", -1))
		&"trade":
			return "Bring %d %s from %s to %s" % [order.get("amount", 0), GameData.ware_name(order.ware),
				station_name(sim, order.get("from", -1)), station_name(sim, order.get("to", -1))]
		&"auto_trade":
			return "Trade automatically"
		&"supply":
			return "Supply %s" % station_name(sim, order.get("station", -1))
		&"mine":
			return "Mine %s in %s" % [GameData.ware_name(order.ware) if order.get("ware", &"") else "anything",
				sector_name(sim, order.get("sector", -1))]
		&"patrol":
			return "Patrol %s" % sector_name(sim, order.get("sector", -1))
		&"escort":
			return "Escort %s" % ship_name(sim, order.get("ship", -1))
		&"attack":
			return "Attack %s" % ship_name(sim, order.get("ship", -1))
		&"raid":
			return "Hunting for prey"
	return ask(sim, &"order_text", [order], String(order.get("type", &"none")).capitalize())


static func current_order_text(sim: GalaxySim, ship: ShipState) -> String:
	if ship.id == sim.player_ship_id:
		return "Flown by you"
	return order_text(sim, ship.orders[0]) if not ship.orders.is_empty() else "No orders"


static func task_text(sim: GalaxySim, ship: ShipState) -> String:
	if sim.has_method(&"ship_status"):
		return sim.call(&"ship_status", ship.id)
	var task := ship.task
	var target: int = task.get("target_id", -1)
	match task.get("kind", &"idle"):
		&"goto":
			return "Flying to a point in %s" % sector_name(sim, ship.sector_id)
		&"dock":
			return "Docked" if ship.is_docked() else "On approach to %s" % station_name(sim, target)
		&"gate":
			return "Heading for the gate to %s" % sector_name(sim, target)
		&"attack":
			return "Attacking %s" % ship_name(sim, target)
		&"flee":
			return "Fleeing"
		&"mine":
			return "Mining"
	return "Docked" if ship.is_docked() else "Waiting"


## Where an order leads: [{sector, pos}, ...], one entry per stop.
static func order_stops(sim: GalaxySim, order: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match order.get("type", &""):
		&"move":
			out.append({sector = order.sector, pos = order.get("pos", Vector3.ZERO)})
		&"dock", &"supply":
			_station_stop(sim, order.get("station", -1), out)
		&"trade":
			_station_stop(sim, order.get("from", -1), out)
			_station_stop(sim, order.get("to", -1), out)
		&"patrol", &"mine":
			if sim.sectors.has(order.get("sector", -1)):
				var pos := Vector3.ZERO
				for field in sim.sectors[order.sector].resources:
					if field.ware == order.get("ware", &""):
						pos = field.pos
				out.append({sector = order.sector, pos = pos})
		&"escort", &"attack":
			var other: ShipState = sim.ships.get(order.get("ship", -1))
			if other != null:
				out.append({sector = other.sector_id, pos = other.pos})
	return out


static func _station_stop(sim: GalaxySim, id: int, out: Array[Dictionary]) -> void:
	if sim.stations.has(id):
		out.append({sector = sim.stations[id].sector_id, pos = sim.stations[id].pos})


## Flight path as [{sector, pos}, ...] through every gate on the way, starting at the ship.
static func path_to(sim: GalaxySim, from_sector: int, from_pos: Vector3, stops: Array[Dictionary]) -> Array[Dictionary]:
	var path: Array[Dictionary] = [{sector = from_sector, pos = from_pos}]
	var here := from_sector
	for stop in stops:
		var route := sim.find_route(here, stop.sector) if sim.sectors.has(stop.sector) else []
		for i in range(1, route.size()):
			path.append({sector = route[i - 1], pos = sim.sectors[route[i - 1]].gate_to(route[i]).get("pos", Vector3.ZERO)})
			path.append({sector = route[i], pos = sim.sectors[route[i]].gate_to(route[i - 1]).get("pos", Vector3.ZERO)})
		path.append(stop)
		here = stop.sector
	return path


static func ship_path(sim: GalaxySim, ship: ShipState) -> Array[Dictionary]:
	var stops: Array[Dictionary] = []
	for i in ship.orders.size():
		var order := ship.orders[i]
		var order_stops_ := order_stops(sim, order)
		# A freighter that already loaded only has the delivery left.
		if i == 0 and order.get("type", &"") == &"trade" and ship.cargo.has(order.ware) and order_stops_.size() == 2:
			order_stops_.remove_at(0)
		stops.append_array(order_stops_)
	if stops.is_empty() and ship.task.get("kind", &"idle") != &"idle" and ship.task.get("pos") is Vector3:
		stops.append({sector = ship.sector_id, pos = ship.task.pos})
	return path_to(sim, ship.sector_id, ship.pos, stops)


static func jumps(sim: GalaxySim, a: int, b: int) -> int:
	return sim.call(&"jumps", a, b) if sim.has_method(&"jumps") else sim.find_route(a, b).size() - 1


# --- Prices ------------------------------------------------------------------------------

## What a unit costs on average over all stations trading the ware right now.
static func average_price(sim: GalaxySim, ware: StringName) -> float:
	var total := 0.0
	var n := 0
	for station: StationState in sim.stations.values():
		if station.trades(ware) and sector_known(sim.sectors[station.sector_id]):
			total += station.price(ware)
			n += 1
	return total / n if n > 0 else float(GameData.WARES[ware].avg)


## Best station to sell to (or buy from), by unit price less a little for every jump.
## {station: StationState, price, jumps, units} or {}.
static func best_partner(sim: GalaxySim, ware: StringName, from_sector: int, selling: bool, except := -1) -> Dictionary:
	var best := {}
	var best_score := -INF
	var spread := float(GameData.WARES[ware].max - GameData.WARES[ware].min)
	for station: StationState in sim.stations.values():
		if station.id == except or not (station.buys(ware) if selling else station.sells(ware)) \
				or sim.is_hostile(&"player", station.owner) or not sector_known(sim.sectors[station.sector_id]):
			continue
		var units := int(station.capacity[ware]) - station.units(ware) if selling else station.units(ware)
		if units <= 0:
			continue
		var hops := jumps(sim, from_sector, station.sector_id)
		if hops < 0:
			continue
		var price := station.price(ware)
		var score := (price if selling else -price) - hops * spread * 0.05
		if score > best_score:
			best_score = score
			best = {station = station, price = price, jumps = hops, units = units}
	return best


static func jumps_text(n: int) -> String:
	return "This sector" if n == 0 else "1 jump" if n == 1 else "%d jumps" % n


# --- Stations ----------------------------------------------------------------------------

static func is_shipyard(station: StationState) -> bool:
	return station.type == &"shipyard" or station.def().get("yard", false)


## What is still missing while a station is being built, {} once it stands.
static func construction(station: StationState) -> Dictionary:
	var c: Variant = station.get(&"construction")
	return c if c is Dictionary else {}


static func under_construction(station: StationState) -> bool:
	return not construction(station).is_empty()


## 0..1 of full production lately, or -1 if this simulation does not measure it.
static func efficiency(station: StationState) -> float:
	var e: Variant = station.get(&"efficiency")
	return float(e) if e != null else -1.0


static func can_dock(sim: GalaxySim, station_id: int) -> String:
	return ask(sim, &"can_dock", [sim.player_ship_id, station_id], "")


# --- Orders the player can give --------------------------------------------------------------

## Replaces a ship's orders, or adds one behind them. Returns "" or the reason why not.
static func give_order(sim: GalaxySim, ship_id: int, order: Dictionary, append := false) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null:
		return "This ship no longer exists"
	if ship.owner != &"player":
		return "%s does not take your orders" % ship.name
	if ship_id == sim.player_ship_id:
		return "You are flying this ship yourself"
	var orders: Array[Dictionary] = []
	if append:
		orders.append_array(ship.orders.duplicate(true))
	orders.append(order)
	if pilot_needed(sim, ship):
		return "%s has no pilot. Hire one at a station" % ship.name
	return sim.set_orders(ship_id, orders)


## The best hauls a ship could start at this station: [{ware, amount, to: StationState, profit}, ...].
static func hauls_from(sim: GalaxySim, station: StationState, ship: ShipState, limit := 4) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if is_hostile_station(sim, station):
		return out
	for ware: StringName in station.capacity:
		if not station.sells(ware) or station.units(ware) <= 0:
			continue
		var best := best_partner(sim, ware, station.sector_id, true, station.id)
		if best.is_empty() or best.price <= station.price(ware):
			continue
		var amount := mini(mini(station.units(ware), best.units), int(float(ship.def().cargo) / float(GameData.WARES[ware].volume)))
		if amount > 0:
			out.append({ware = ware, amount = amount, to = best.station, profit = (int(best.price) - station.price(ware)) * amount})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.profit > b.profit)
	return out.slice(0, limit)


static func is_hostile_station(sim: GalaxySim, station: StationState) -> bool:
	return sim.is_hostile(&"player", station.owner)


## Seconds until the ship arrives, 0 if it is not travelling or this simulation cannot tell.
static func eta(sim: GalaxySim, ship_id: int) -> float:
	return ask(sim, &"eta", [ship_id], 0.0)


# --- Knowledge ---------------------------------------------------------------------------------

## Sectors the company has not been to show only their name and gates.
static func sector_known(sector: SectorState) -> bool:
	return sector.get(&"known") != false


# --- Pilots and ships of the company ---------------------------------------------------------

## True if this simulation knows pilots and the ship has none.
static func pilot_needed(sim: GalaxySim, ship: ShipState) -> bool:
	return sim.has_method(&"hire_pilot") and ship.pilot_name.is_empty() and ship.id != sim.player_ship_id


static func pilot_skill(ship: ShipState) -> float:
	var skill: Variant = ship.get(&"pilot_skill")
	return float(skill) if skill != null and not ship.pilot_name.is_empty() else -1.0


static func skill_text(skill: float) -> String:
	if skill < 0.0:
		return ""
	var names := ["Rookie", "Novice", "Capable", "Skilled", "Expert", "Ace"]
	return "%s (%.1f of 5)" % [names[clampi(int(skill), 0, 5)], skill]


static func pilots_for_hire(sim: GalaxySim) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(ask(sim, &"pilots_for_hire", [], []))
	return out


## Trade profit of a ship so far; null if it is not recorded.
static func ship_profit(ship: ShipState) -> Variant:
	return ship.get(&"profit")


static func ship_history(ship: ShipState) -> Array:
	var h: Variant = ship.get(&"history")
	return h if h is Array else []


static func own_ships_at(sim: GalaxySim, station_id: int) -> Array[ShipState]:
	var out: Array[ShipState] = []
	for ship in sim.ships_of(&"player"):
		if ship.docked_at == station_id:
			if ship.id == sim.player_ship_id:
				out.push_front(ship)
			else:
				out.append(ship)
	return out


static func own_stations(sim: GalaxySim) -> Array[StationState]:
	var out: Array[StationState] = []
	for station: StationState in sim.stations.values():
		if station.owner == &"player":
			out.append(station)
	return out


## [{ship_class, price, available, reason}, ...]
static func ships_for_sale(sim: GalaxySim, station: StationState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if sim.has_method(&"ships_for_sale"):
		out.assign(sim.call(&"ships_for_sale", station.id))
	elif is_shipyard(station):
		for id: StringName in GameData.SHIP_CLASSES:
			out.append({ship_class = id, price = GameData.SHIP_CLASSES[id].price, available = true, reason = ""})
	return out


static func repair_cost(sim: GalaxySim, ship_id: int) -> int:
	return ask(sim, &"repair_cost", [ship_id], -1)


# --- Money ---------------------------------------------------------------------------------------

## Company bookings, newest first: [{time, delta, reason, category, source}, ...]
static func ledger(sim: GalaxySim, limit := 200) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var all: Variant = sim.get(&"ledger")
	if all is Array:
		for i in range(all.size() - 1, maxi(all.size() - 1 - limit, -1), -1):
			out.append(all[i])
	return out


## {income, expense, net, by_category} or {} if there is no ledger.
static func totals(sim: GalaxySim, seconds: float) -> Dictionary:
	return ask(sim, &"ledger_totals", [seconds], {})


## Net result per five minutes, oldest first.
static func income_points(sim: GalaxySim, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var series: PackedInt64Array = ask(sim, &"ledger_series", [count], PackedInt64Array())
	var start := floorf(sim.time / 300.0) * 300.0 - (series.size() - 1) * 300.0
	for i in series.size():
		if start + i * 300.0 >= 0.0:
			out.append(Vector2(start + i * 300.0, series[i]))
	return out


## Everything the company owns in credits, or -1 if this simulation cannot tell.
static func company_value(sim: GalaxySim) -> int:
	return ask(sim, &"company_value", [], -1)


# --- Building ------------------------------------------------------------------------------------

static func buildable(sim: GalaxySim) -> Array[StringName]:
	var out: Array[StringName] = []
	if sim.has_method(&"station_cost"):
		for id: StringName in GameData.STATION_TYPES:
			if GameData.STATION_TYPES[id].has("fee"):
				out.append(id)
	return out


## {fee, materials, deposit, total} or {}
static func station_cost(sim: GalaxySim, type: StringName) -> Dictionary:
	return ask(sim, &"station_cost", [type], {})


## "" or why a station cannot stand there.
static func can_build_at(sim: GalaxySim, type: StringName, sector_id: int, pos: Vector3) -> String:
	return ask(sim, &"can_build_at", [type, sector_id, pos], "")


## Value made per hour at average prices when everything it needs arrives.
static func station_margin(type: StringName) -> int:
	var def: Dictionary = GameData.STATION_TYPES[type]
	var value := 0.0
	for ware: StringName in def.produces:
		value += float(def.produces[ware]) * float(GameData.WARES[ware].avg)
	for ware: StringName in def.consumes:
		value -= float(def.consumes[ware]) * float(GameData.WARES[ware].avg)
	return roundi(value)


# --- Missions --------------------------------------------------------------------------------------

## {sector, pos, station, ship} or {}
static func mission_target(sim: GalaxySim, mission: Dictionary) -> Dictionary:
	return ask(sim, &"mission_target", [mission.id], {})


static func is_tracked(sim: GalaxySim, mission: Dictionary) -> bool:
	return sim.get(&"tracked_mission_id") == mission.id
