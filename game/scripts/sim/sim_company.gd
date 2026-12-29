class_name SimCompany
extends RefCounted
## The player's company: ships, pilots, own stations, bookkeeping, customs and insurance.

const BUCKET := 300.0
const BUCKETS_KEPT := 288
const LEDGER_KEPT := 300
const HISTORY_KEPT := 30
const WAGE_INTERVAL := 600.0
const RESALE := 0.6
const INSURANCE_SHARE := 0.1
const RELIEF := 2000
const START_CLASS := &"marlin"
const MIN_DISTANCE := 3000.0


# --- Books -----------------------------------------------------------------------------------

static func book(sim: GalaxySim, delta: int, reason: String, category: StringName, source: int) -> void:
	if delta == 0:
		return
	sim.ledger.append({time = sim.time, delta = delta, reason = reason, category = category, source = source})
	if sim.ledger.size() > LEDGER_KEPT:
		sim.ledger.pop_front()
	var slot := int(sim.time / BUCKET)
	if sim.ledger_buckets.is_empty() or int(sim.ledger_buckets[-1].slot) != slot:
		sim.ledger_buckets.append({slot = slot, income = {}, expense = {}})
		if sim.ledger_buckets.size() > BUCKETS_KEPT:
			sim.ledger_buckets.pop_front()
	var side: Dictionary = sim.ledger_buckets[-1].income if delta > 0 else sim.ledger_buckets[-1].expense
	side[category] = int(side.get(category, 0)) + absi(delta)


static func ledger_totals(sim: GalaxySim, seconds: float) -> Dictionary:
	var out := {income = 0, expense = 0, net = 0, by_category = {}}
	var first := int((sim.time - seconds) / BUCKET)
	for bucket in sim.ledger_buckets:
		if int(bucket.slot) < first:
			continue
		for category: StringName in bucket.income:
			out.income += bucket.income[category]
			out.by_category[category] = int(out.by_category.get(category, 0)) + int(bucket.income[category])
		for category: StringName in bucket.expense:
			out.expense += bucket.expense[category]
			out.by_category[category] = int(out.by_category.get(category, 0)) - int(bucket.expense[category])
	out.net = out.income - out.expense
	return out


static func ledger_series(sim: GalaxySim, count: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	out.resize(count)
	var last := int(sim.time / BUCKET)
	for bucket in sim.ledger_buckets:
		var index := count - 1 - (last - int(bucket.slot))
		if index >= 0:
			for category: StringName in bucket.income:
				out[index] += int(bucket.income[category])
			for category: StringName in bucket.expense:
				out[index] -= int(bucket.expense[category])
	return out


static func company_value(sim: GalaxySim) -> int:
	var total := sim.credits
	for ship in sim.ships_of(GalaxySim.PLAYER):
		total += resale_value(sim, ship.id)
	for station in sim.stations_of(GalaxySim.PLAYER):
		total += station.credits + int(station_cost(station.type).fee)
	return total


static func record_trade(sim: GalaxySim, ship: ShipState, station: StationState, kind: StringName, ware: StringName,
		amount: int, price: int) -> void:
	if kind == &"sell":
		sim.count_stat(&"trade_volume", amount * price)
	if ship.owner != GalaxySim.PLAYER:
		# What a faction's freighters earn or spend is the faction's money.
		sim.treasuries[ship.owner] = int(sim.treasuries.get(ship.owner, 0)) + (amount * price if kind == &"sell" else -amount * price)
		return
	SimMissions.on_trade(sim, ship, station, kind, ware, amount)
	ship.history.append({time = sim.time, kind = kind, ware = ware, amount = amount, price = price, station = station.id})
	if ship.history.size() > HISTORY_KEPT:
		ship.history.pop_front()
	ship.profit += amount * price if kind == &"sell" else -amount * price
	if kind == &"sell":
		ship.trips += 1
		if ship.id != sim.player_ship_id:
			ship.pilot_skill = minf(ship.pilot_skill + 0.01, 5.0)
			sim.message.emit(&"trade", "%s sold %d %s at %s for %d Cr" % [ship.name, amount, GameData.ware_name(ware), station.name, amount * price])
	if station.owner != GalaxySim.PLAYER:
		SimFactions.change_reputation(sim, station.owner, minf(amount * price * 1.0e-7, 0.005))


## Once a minute: wages, and the surplus of company stations.
static func update(sim: GalaxySim) -> void:
	for station in sim.stations_of(GalaxySim.PLAYER):
		if station.is_built() and station.credits > station.budget + 5000:
			var surplus := station.credits - station.budget
			station.credits -= surplus
			sim.add_credits(surplus, "Income of %s" % station.name, &"stations", station.id)
	if sim.due(&"wages", WAGE_INTERVAL):
		_pay_wages(sim)


static func _pay_wages(sim: GalaxySim) -> void:
	var total := 0
	var dearest: ShipState = null
	for ship in sim.ships_of(GalaxySim.PLAYER):
		if ship.pilot_wage > 0:
			total += ship.pilot_wage
			if dearest == null or ship.pilot_wage > dearest.pilot_wage:
				dearest = ship
	total = roundi(total * WAGE_INTERVAL / 3600.0)
	if total <= 0:
		return
	if total <= sim.credits:
		sim.stats[&"unpaid"] = 0
		sim.add_credits(-total, "Pilot wages", &"pilots")
		return
	sim.count_stat(&"unpaid")
	sim.message.emit(&"company", "You cannot pay your pilots")
	if int(sim.stats[&"unpaid"]) >= 3:
		sim.message.emit(&"company", "%s has quit" % dearest.pilot_name)
		_remove_pilot(sim, dearest)


# --- Ships -----------------------------------------------------------------------------------------

static func ship_price(sim: GalaxySim, station_id: int, ship_class: StringName) -> int:
	var station: StationState = sim.stations.get(station_id)
	var standing := float(sim.reputation.get(station.owner, 0.0)) if station != null else 0.0
	return roundi(float(GameData.SHIP_CLASSES[ship_class].price) * (1.0 - 0.1 * clampf(standing, -1.0, 1.0)) / 100.0) * 100


static func ships_for_sale(sim: GalaxySim, station_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var station: StationState = sim.stations.get(station_id)
	if station == null or not station.def().has("yard") or not station.is_built():
		return out
	for ship_class: StringName in GameData.SHIP_CLASSES:
		if (ship_class in [&"jackal", &"reaver"]) != (station.type == &"breaker_yard"):
			continue
		var reason := _why_not_sold(sim, station, ship_class)
		out.append({ship_class = ship_class, price = ship_price(sim, station_id, ship_class), available = reason.is_empty(), reason = reason})
	return out


static func _why_not_sold(sim: GalaxySim, station: StationState, ship_class: StringName) -> String:
	if ship_class == &"bastion" and float(sim.reputation.get(station.owner, 0.0)) < 0.5:
		return "Only for friends of %s" % GameData.FACTIONS[station.owner].name
	var missing := SimEconomy.missing_material(station, SimEconomy.yard_materials(station, ship_class))
	return "" if missing == &"" else "The yard is short of %s" % GameData.ware_name(missing)


static func buy_ship(sim: GalaxySim, station_id: int, ship_class: StringName) -> String:
	var offer: Dictionary = {}
	for entry in ships_for_sale(sim, station_id):
		if entry.ship_class == ship_class:
			offer = entry
	if offer.is_empty():
		return "Not sold here"
	var station := sim.stations[station_id]
	if sim.is_hostile(GalaxySim.PLAYER, station.owner):
		return "%s does not deal with you" % GameData.FACTIONS[station.owner].name
	if not offer.available:
		return offer.reason
	if offer.price > sim.credits:
		return "Not enough credits"
	SimEconomy.take_materials(station, SimEconomy.yard_materials(station, ship_class))
	station.credits += offer.price
	var ship := sim.add_ship(ship_class, station.sector_id, station.pos, GalaxySim.PLAYER)
	ship.docked_at = station_id
	sim.add_credits(-int(offer.price), "Bought %s" % ship.name, &"ships", ship.id)
	sim.message.emit(&"company", "%s is ready at %s" % [ship.name, station.name])
	return ""


static func resale_value(sim: GalaxySim, ship_id: int) -> int:
	var ship: ShipState = sim.ships.get(ship_id)
	return roundi(float(ship.def().price) * RESALE * (0.4 + 0.6 * ship.hull)) if ship != null else 0


static func sell_ship(sim: GalaxySim, ship_id: int) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null or ship.owner != GalaxySim.PLAYER:
		return "Not your ship"
	if ship_id == sim.player_ship_id:
		return "You are flying this ship"
	if not ship.is_docked() or not sim.stations[ship.docked_at].def().has("yard"):
		return "Only shipyards buy ships"
	var value := resale_value(sim, ship_id)
	sim.remove_ship(ship)
	sim.stations[ship.docked_at].credits -= value
	sim.add_credits(value, "Sold %s" % ship.name, &"ships", ship_id)
	return ""


static func repair_cost(sim: GalaxySim, ship_id: int) -> int:
	var ship: ShipState = sim.ships.get(ship_id)
	return ceili(float(ship.def().price) * 0.08 * (1.0 - ship.hull)) if ship != null else 0


static func repair_ship(sim: GalaxySim, ship_id: int) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null or ship.owner != GalaxySim.PLAYER or not ship.is_docked():
		return "Not docked"
	var cost := repair_cost(sim, ship_id)
	if cost > sim.credits:
		return "Not enough credits"
	ship.hull = 1.0
	if cost > 0:
		sim.add_credits(-cost, "Repaired %s" % ship.name, &"repairs", ship_id)
	return ""


static func switch_ship(sim: GalaxySim, ship_id: int) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	var current := sim.player_ship()
	if ship == null or ship.owner != GalaxySim.PLAYER:
		return "Not your ship"
	if ship == current:
		return "You are flying this ship"
	if not ship.is_docked() or not current.is_docked() or ship.docked_at != current.docked_at:
		return "Both ships must be docked at the same station"
	var none: Array[Dictionary] = []
	SimShips.replace_orders(sim, ship, none)
	SimShips.replace_orders(sim, current, none.duplicate())
	# The pilot, if any, moves to the ship the player leaves.
	if current.pilot_name.is_empty():
		current.pilot_name = ship.pilot_name
		current.pilot_skill = ship.pilot_skill
		current.pilot_wage = ship.pilot_wage
		_remove_pilot(sim, ship)
	sim.player_ship_id = ship_id
	sim.player_ship_changed.emit(ship)
	return ""


static func hire_pilot(sim: GalaxySim, ship_id: int, pilot_id: int) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null or ship.owner != GalaxySim.PLAYER:
		return "Not your ship"
	if not ship.pilot_name.is_empty():
		return "This ship already has a pilot"
	var choice: Dictionary = {}
	for recruit in sim.recruits:
		if recruit.id == pilot_id or (pilot_id < 0 and (choice.is_empty() or recruit.wage < choice.wage)):
			choice = recruit
	if choice.is_empty():
		return "This pilot is no longer available"
	if choice.fee > sim.credits:
		return "Not enough credits"
	sim.recruits.erase(choice)
	ship.pilot_name = choice.name
	ship.pilot_skill = choice.skill
	ship.pilot_wage = choice.wage
	sim.add_credits(-int(choice.fee), "Hired %s" % choice.name, &"pilots", ship_id)
	return ""


static func dismiss_pilot(sim: GalaxySim, ship_id: int) -> String:
	var ship: ShipState = sim.ships.get(ship_id)
	if ship == null or ship.owner != GalaxySim.PLAYER or ship.pilot_name.is_empty():
		return "No pilot aboard"
	_remove_pilot(sim, ship)
	return ""


static func _remove_pilot(sim: GalaxySim, ship: ShipState) -> void:
	ship.pilot_name = ""
	ship.pilot_wage = 0
	ship.pilot_skill = 2.0
	var none: Array[Dictionary] = []
	SimShips.replace_orders(sim, ship, none)


static func transfer_cargo(sim: GalaxySim, from_id: int, to_id: int, ware: StringName, amount: int) -> String:
	var from: ShipState = sim.ships.get(from_id)
	var to: ShipState = sim.ships.get(to_id)
	if from == null or to == null or from == to or from.owner != GalaxySim.PLAYER or to.owner != GalaxySim.PLAYER:
		return "Not your ship"
	if not from.is_docked() or from.docked_at != to.docked_at:
		return "Both ships must be docked at the same station"
	if amount <= 0 or int(from.cargo.get(ware, 0)) < amount:
		return "Not enough cargo"
	if float(GameData.WARES[ware].volume) * amount > to.cargo_free() + 0.001:
		return "Not enough cargo space"
	sim.jettison(from_id, ware, amount)
	to.cargo[ware] = int(to.cargo.get(ware, 0)) + amount
	return ""


# --- Customs and insurance ----------------------------------------------------------------------------

## Lawful stations search company ships now and then.
static func customs(sim: GalaxySim, ship: ShipState, station: StationState) -> void:
	var sector := sim.sectors[station.sector_id]
	if ship.owner != GalaxySim.PLAYER or station.owner == GalaxySim.PLAYER or GameData.FACTIONS[station.owner].has("pirate"):
		return
	for ware: StringName in ship.cargo.keys():
		if GameData.is_legal(ware) or sim.rng.randf() > sector.security * 0.7:
			continue
		var fine := mini(int(ship.cargo[ware]) * int(GameData.WARES[ware].avg) / 2, maxi(sim.credits, 0))
		sim.message.emit(&"info", "Customs seized %d %s aboard %s" % [ship.cargo[ware], GameData.ware_name(ware), ship.name])
		ship.cargo.erase(ware)
		sim.add_credits(-fine, "Fine for smuggling", &"fines", ship.id)
		SimFactions.change_reputation(sim, station.owner, -0.05)


## The player's ship is gone. The insurance puts them back at their last station: in the same class for a
## deductible, or in a free Skiff with a little relief money, so nobody is ever stuck for good.
static func respawn_player(sim: GalaxySim, lost: ShipState) -> void:
	sim.count_stat(&"player_deaths")
	var station: StationState = sim.stations.get(sim.last_station_id)
	if station == null or not station.is_built() or sim.is_hostile(GalaxySim.PLAYER, station.owner):
		station = null
		var hops := sim.hops_from(lost.sector_id)
		for candidate in sim._station_ring:
			if candidate.is_built() and not sim.is_hostile(GalaxySim.PLAYER, candidate.owner) and (station == null
					or int(hops.get(candidate.sector_id, 99)) < int(hops.get(station.sector_id, 99))):
				station = candidate
	if station == null:
		station = sim._station_ring[0]  # hated by everyone: the first station of the home sector takes pity
	var deductible := roundi(float(lost.def().price) * INSURANCE_SHARE)
	var insured := deductible <= sim.credits
	var ship := sim.add_ship(lost.ship_class if insured else &"skiff", station.sector_id, station.pos, GalaxySim.PLAYER,
		lost.name if insured else "")
	ship.docked_at = station.id
	sim.player_ship_id = ship.id
	sim.last_station_id = station.id
	if insured:
		sim.add_credits(-deductible, "Insurance deductible for %s" % lost.name, &"ships", ship.id)
		sim.message.emit(&"company", "The insurance replaced %s for %d Cr. You are at %s" % [lost.name, deductible, station.name])
	else:
		if sim.credits < RELIEF:
			sim.add_credits(RELIEF - sim.credits, "Pilots' relief fund", &"other")
		sim.message.emit(&"company", "The insurance could only offer a Skiff. You are at %s" % station.name)
	sim.player_ship_changed.emit(ship)


# --- Stations -------------------------------------------------------------------------------------------

static func station_cost(type: StringName) -> Dictionary:
	var def: Dictionary = GameData.STATION_TYPES.get(type, {})
	var materials: Dictionary = def.get("build", {})
	var deposit := 0
	for ware: StringName in materials:
		deposit += int(materials[ware]) * int(GameData.WARES[ware].max)
	var fee := int(def.get("fee", 0))
	return {fee = fee, materials = materials, deposit = deposit, total = fee + deposit,
		capital = SimEconomy.working_capital(type) if not def.is_empty() else 0}


static func can_build_at(sim: GalaxySim, type: StringName, sector_id: int, pos: Vector3) -> String:
	var sector: SectorState = sim.sectors.get(sector_id)
	if not GameData.STATION_TYPES.get(type, {}).has("fee"):
		return "No licence is sold for this type of station"
	if sector == null or not sector.known:
		return "Unknown sector"
	if sim.is_hostile(GalaxySim.PLAYER, sector.owner):
		return "%s does not let you build here" % GameData.FACTIONS[sector.owner].name
	if pos.length() > sector.radius * 0.85:
		return "Too far from the centre of the sector"
	for station in sim.stations_in_sector(sector_id):
		if station.pos.distance_to(pos) < MIN_DISTANCE:
			return "Too close to %s" % station.name
	for gate in sector.gates:
		if pos.distance_to(gate.pos) < MIN_DISTANCE:
			return "Too close to a gate"
	return ""


static func build_station(sim: GalaxySim, type: StringName, sector_id: int, pos: Vector3) -> String:
	var problem := can_build_at(sim, type, sector_id, pos)
	if not problem.is_empty():
		return problem
	var cost := station_cost(type)
	if cost.total > sim.credits:
		return "Not enough credits"
	var station := sim.add_station(type, GalaxyBuilder.station_name(sim, type), sector_id, pos, GalaxySim.PLAYER)
	station.credits = cost.deposit
	SimEconomy.start_construction(sim, station)
	sim.add_credits(-int(cost.total), "Founded %s" % station.name, &"stations", station.id)
	sim.message.emit(&"company", "Construction of %s has begun in %s" % [station.name, sim.sectors[sector_id].name])
	return ""


static func transfer_station_credits(sim: GalaxySim, station_id: int, amount: int) -> String:
	var station: StationState = sim.stations.get(station_id)
	if station == null or station.owner != GalaxySim.PLAYER:
		return "Not your station"
	if amount > sim.credits or -amount > station.credits:
		return "Not enough credits"
	station.credits += amount
	sim.add_credits(-amount, "Transfer %s %s" % ["to" if amount > 0 else "from", station.name], &"stations", station_id)
	return ""
