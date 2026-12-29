class_name SimFactions
extends RefCounted
## Factions as actors: standing with each other and the player, replacing lost ships, wars over
## border sectors, new stations where a ware is short.

const TREASURY := 20000000
const HUNT_TIME := 1200.0       # a pirate pack changes its hunting ground this often
const CHARTER_AFTER := 14400.0  # a loss no yard could replace for so long is made good from outside
const CAPTURE_RATE := 0.012     # control lost per minute against a clearly stronger enemy
const OFFENSIVE_TIME := 7200.0   # for so long one side of a war presses and the other holds
const MAX_NEW_STATIONS := 10
const PILOT_FIRST := ["Ada", "Bram", "Cyra", "Dov", "Esme", "Falk", "Greer", "Hanno", "Ines", "Joss", "Kaya", "Lio", "Mara", "Nils",
	"Oona", "Pell", "Quin", "Rhea", "Sten", "Tova", "Uri", "Vesna", "Wren", "Yara", "Zeno"]
const PILOT_LAST := ["Abara", "Birk", "Castellan", "Dray", "Ekholm", "Fenn", "Garrow", "Holt", "Ivers", "Juno", "Kestner", "Lark",
	"Morrow", "Nakai", "Orlov", "Pryce", "Quill", "Rask", "Sorn", "Tamsin", "Ulver", "Voss", "Wick", "Yates"]


static func set_up(sim: GalaxySim) -> void:
	sim.reputation = {&"meridian": 0.0, &"free_haulers": 0.1, &"red_wake": -1.0, &"halcyon": 0.0, &"korrin": -0.1}
	for a: StringName in sim.reputation:
		sim.relations[a] = {}
		sim.treasuries[a] = TREASURY
		for b: StringName in sim.reputation:
			if a != b:
				sim.relations[a][b] = -1.0 if &"red_wake" in [a, b] else 0.0
	for pair: Array in GameData.RELATIONS:
		sim.relations[pair[0]][pair[1]] = pair[2]
		sim.relations[pair[1]][pair[0]] = pair[2]


static func pilot_name(sim: GalaxySim) -> String:
	return "%s %s" % [PILOT_FIRST[sim.rng.randi() % PILOT_FIRST.size()], PILOT_LAST[sim.rng.randi() % PILOT_LAST.size()]]


## Gives an NPC ship its pilot.
static func crew(sim: GalaxySim, ship: ShipState) -> void:
	ship.pilot_name = pilot_name(sim)
	ship.pilot_skill = snappedf(sim.rng.randf_range(1.0, 4.0), 0.1)


static func update(sim: GalaxySim) -> void:
	for i in mini(4, sim.rebuilds.size()):
		var request: Dictionary = sim.rebuilds.pop_front()
		if not _order_replacement(sim, request):
			sim.rebuilds.append(request)
	if sim.recruits.size() < 6 or sim.due(&"recruits", 900.0):
		if sim.recruits.size() >= 6:
			sim.recruits.pop_front()
		var skill := snappedf(clampf(sim.rng.randf_range(0.5, 3.0) + sim.rng.randf_range(0.0, 1.5), 0.5, 4.5), 0.1)
		sim.recruits.append({id = sim._take_id(), name = pilot_name(sim), skill = skill, wage = 900 + roundi(skill * skill * 32.0) * 10,
			fee = 1000 + roundi(skill * 80.0) * 10})


static func _order_replacement(sim: GalaxySim, request: Dictionary) -> bool:
	var best: StationState = null
	var best_score := 1000
	for yard in sim._station_ring:
		if not yard.def().has("yard") or not yard.is_built() or yard.build_queue.size() >= SimEconomy.MAX_QUEUE \
				or yard.owner == GalaxySim.PLAYER or sim.hostile_map(request.owner)[yard.owner]:
			continue
		var score := yard.build_queue.size() + (0 if yard.owner == request.owner else 2)
		if SimEconomy.missing_material(yard, SimEconomy.yard_materials(yard, request.ship_class)) != &"":
			score += 10
		if score < best_score:
			best = yard
			best_score = score
	if best != null and best_score < 10:
		var price := int(float(GameData.SHIP_CLASSES[request.ship_class].price) * 0.5)
		sim.treasuries[request.owner] = int(sim.treasuries[request.owner]) - price
		best.credits += price
		best.build_queue.append({ship_class = request.ship_class, owner = request.owner, duty = request.duty,
			materials = SimEconomy.yard_materials(best, request.ship_class), finish_at = -1.0})
		return true
	if sim.time - float(request.since) > CHARTER_AFTER:
		for station in sim._station_ring:
			if station.owner == request.owner:
				var ship := sim.add_ship(request.ship_class, station.sector_id, station.pos, request.owner)
				ship.docked_at = station.id
				crew(sim, ship)
				ship.duty.assign(request.duty)
				sim.count_stat(&"ships_chartered")
				return true
	return false


## The sector a pack hunts in for now: the same for all its ships, without them having to talk.
static func hunting_ground(sim: GalaxySim, ship: ShipState) -> int:
	var order := ship.orders[0]
	var wing := int(order.get("wing", ship.id))
	var home := int(order.get("home", ship.sector_id))
	var slot := int(sim.time / HUNT_TIME + wing * 0.37)
	if int(ship.plan.get("slot", -1)) == slot:
		return ship.plan.ground
	var hops := sim.hops_from(home)
	var total := 0.0
	var weights: Dictionary = {}
	var start_sector: int = sim.sectors.keys()[0]
	for id: int in hops:
		var sector := sim.sectors[id]
		if int(hops[id]) > 3 or (id == start_sector and (sim.time < SimCombat.GRACE_PERIOD or sim.difficulty == &"easy")):
			continue
		weights[id] = pow(1.05 - sector.security, 2.0) * (0.15 if GameData.FACTIONS[sector.owner].has("pirate") else 1.0)
		total += weights[id]
	var pick := float(hash([sim.seed_value, wing, slot]) % 10000) / 10000.0 * total
	var ground := ship.sector_id
	for id: int in weights:
		pick -= float(weights[id])
		if pick <= 0.0:
			ground = id
			break
	ship.plan.slot = slot
	ship.plan.ground = ground
	return ground


# --- Reputation ------------------------------------------------------------------------------

static func change_reputation(sim: GalaxySim, faction: StringName, delta: float) -> void:
	if not sim.reputation.has(faction) or delta == 0.0:
		return
	var before := float(sim.reputation[faction])
	var value := clampf(before + delta, -1.0, 1.0)
	sim.reputation[faction] = value
	sim.refresh_hostility()
	sim.reputation_changed.emit(faction, value)
	var faction_name: String = GameData.FACTIONS[faction].name
	if before > -0.5 and value <= -0.5:
		sim.message.emit(&"info", "%s now treats you as an enemy" % faction_name)
	elif before <= -0.5 and value > -0.5:
		sim.message.emit(&"info", "%s no longer treats you as an enemy" % faction_name)
	elif before < 0.5 and value >= 0.5:
		sim.message.emit(&"info", "%s counts you among its friends" % faction_name)


## The player's company destroyed a ship.
static func judge_kill(sim: GalaxySim, victim: ShipState, sector: SectorState) -> void:
	if GameData.FACTIONS[victim.owner].has("pirate"):
		change_reputation(sim, sector.owner, 0.012)
		change_reputation(sim, victim.owner, -0.02)
		return
	var weight := 0.6 if victim.def().size == "S" else (1.0 if victim.def().size == "M" else 2.0)
	change_reputation(sim, victim.owner, -0.12 * weight)
	for other: StringName in sim.reputation:
		if other != victim.owner and sim.relation(other, victim.owner) <= -0.5:
			change_reputation(sim, other, 0.02 * weight)


static func fine_cost(sim: GalaxySim, faction: StringName) -> int:
	var value := float(sim.reputation.get(faction, 0.0))
	if value > -0.3 or GameData.FACTIONS[faction].has("pirate"):
		return 0
	return roundi((-0.3 - value) * 120.0) * 1000 + 5000


static func settle_fine(sim: GalaxySim, faction: StringName) -> String:
	var cost := fine_cost(sim, faction) if sim.reputation.has(faction) else 0
	if cost == 0:
		return "Nothing to settle"
	if cost > sim.credits:
		return "Not enough credits"
	sim.add_credits(-cost, "Settled charges with %s" % GameData.FACTIONS[faction].name, &"fines")
	change_reputation(sim, faction, -0.25 - float(sim.reputation[faction]))
	return ""


static func info(sim: GalaxySim, faction: StringName) -> Dictionary:
	var def: Dictionary = GameData.FACTIONS[faction]
	var out := {id = faction, name = def.name, text = def.get("text", ""), color = def.color,
		reputation = float(sim.reputation.get(faction, 0.0)) if faction != GalaxySim.PLAYER else 1.0, sectors = 0,
		stations = sim.stations_of(faction).size(), ships = 0, freighters = 0, miners = 0, warships = 0,
		treasury = int(sim.treasuries.get(faction, 0)) if faction != GalaxySim.PLAYER else sim.credits,
		allies = [], enemies = [], relations = {}, fine = fine_cost(sim, faction)}
	for sector: SectorState in sim.sectors.values():
		if sector.owner == faction:
			out.sectors += 1
	for ship in sim._ship_ring:
		if ship.owner == faction:
			out.ships += 1
			var role: StringName = ship.def().role
			out[&"freighters" if role == &"freighter" else (&"miners" if role == &"miner" else &"warships")] += 1
	for other: StringName in GameData.FACTIONS:
		if other != faction:
			var value := sim.relation(faction, other)
			out.relations[other] = value
			if value >= 0.5:
				out.allies.append(other)
			elif sim.is_hostile(faction, other):
				out.enemies.append(other)
	return out


# --- War and peace --------------------------------------------------------------------------------

static func set_relation(sim: GalaxySim, a: StringName, b: StringName, value: float) -> void:
	var before := float(sim.relations[a][b])
	value = clampf(value, -0.9, 0.8)
	sim.relations[a][b] = value
	sim.relations[b][a] = value
	sim.refresh_hostility()
	sim.relation_changed.emit(a, b, value)
	var names := [GameData.FACTIONS[a].name, GameData.FACTIONS[b].name]
	if before > -0.5 and value <= -0.5:
		sim.message.emit(&"info", "War: %s and %s have broken off all contact" % names)
	elif before <= -0.5 and value > -0.5:
		sim.message.emit(&"info", "Ceasefire between %s and %s" % names)


## Lawful factions drift apart and together again, around where they started.
static func diplomacy(sim: GalaxySim) -> void:
	var lawful := _lawful()
	for i in lawful.size():
		for j in range(i + 1, lawful.size()):
			var a := lawful[i]
			var b := lawful[j]
			var base := 0.0
			for pair: Array in GameData.RELATIONS:
				if a in pair and b in pair:
					base = pair[2]
			var value := float(sim.relations[a][b])
			set_relation(sim, a, b, value + (base - value) * 0.1 + sim.rng.randf_range(-0.08, 0.08))


static func _lawful() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in GameData.FACTIONS:
		if id != GalaxySim.PLAYER and not GameData.FACTIONS[id].has("pirate"):
			out.append(id)
	return out


## Every minute: who holds the border sectors, and where the fleets go next.
static func update_wars(sim: GalaxySim, seconds: float) -> void:
	for sector: SectorState in sim.sectors.values():
		if not sector.core:
			_contest(sim, sector, seconds / 60.0)
	for faction: StringName in sim.treasuries:
		# Taxes and upkeep: a rich faction spends more, a broke one recovers within a day.
		sim.treasuries[faction] = int(sim.treasuries[faction]) + int((TREASURY - int(sim.treasuries[faction])) * 0.004)
	if sim.due(&"fleets", 600.0):
		_send_fleets(sim)


static func _contest(sim: GalaxySim, sector: SectorState, minutes: float) -> void:
	var strength := {}
	for ship: ShipState in sim._sector_ships.get(sector.id, []):
		if GameData.is_combat_ship(ship.ship_class) and not GameData.FACTIONS[ship.owner].has("pirate") and ship.owner != GalaxySim.PLAYER:
			strength[ship.owner] = float(strength.get(ship.owner, 0.0)) + float(ship.def().hull) * ship.hull
	var own := float(strength.get(sector.owner, 0.0))
	var enemy := &""
	for faction: StringName in strength:
		if sim.is_hostile(faction, sector.owner) and (enemy == &"" or strength[faction] > strength[enemy]):
			enemy = faction
	if enemy == &"":
		sector.control = minf(sector.control + 0.01 * minutes, 1.0)
		return
	var other := float(strength[enemy])
	sector.control = clampf(sector.control + (own - other) / (own + other) * CAPTURE_RATE * minutes, 0.0, 1.0)
	if sector.control <= 0.0:
		_capture(sim, sector, enemy)


static func _capture(sim: GalaxySim, sector: SectorState, winner: StringName) -> void:
	var loser := sector.owner
	sector.owner = winner
	sector.control = 0.5
	for station: StationState in sim._sector_stations.get(sector.id, []):
		if station.owner == loser:
			station.owner = winner
	set_relation(sim, winner, loser, float(sim.relations[winner][loser]) + 0.1)
	sim.count_stat(&"sectors_captured")
	sim.sector_owner_changed.emit(sector, loser)
	sim.message.emit(&"info", "%s has taken %s from %s" % [GameData.FACTIONS[winner].name, sector.name, GameData.FACTIONS[loser].name])


## Fleet ships guard their home sector in peace and go to the contested sector in war: most of them on the
## side whose offensive it is, a few on the other. So a front moves back and forth.
static func _send_fleets(sim: GalaxySim) -> void:
	var defenders_press := hash([sim.seed_value, int(sim.time / OFFENSIVE_TIME)]) % 2 == 0
	var goal := {}
	var lawful := _lawful()
	for a in lawful:
		for sector: SectorState in sim.sectors.values():
			if sector.core or goal.has(a):
				continue
			for b in lawful:
				if a != b and sim.is_hostile(a, b) and sector.owner in [a, b]:
					goal[a] = sector.id
	for ship in sim._ship_ring:
		if ship.duty.is_empty() or not ship.duty[0].get("fleet", false):
			continue
		var sector_id: int = ship.duty[0].home
		if goal.has(ship.owner):
			var defending := sim.sectors[goal[ship.owner]].owner == ship.owner
			var share := 3 if defending == defenders_press else 1  # of four ships
			if ship.id % 4 < share:
				sector_id = goal[ship.owner]
		if ship.duty[0].sector != sector_id:
			ship.duty[0].sector = sector_id
			if not ship.orders.is_empty() and ship.orders[0].type == &"patrol":
				ship.orders[0].sector = sector_id


# --- Growth ------------------------------------------------------------------------------------------

## Now and then a faction founds a factory for the ware the galaxy misses most.
static func expand(sim: GalaxySim) -> void:
	if int(sim.stats.get(&"stations_founded", 0)) >= MAX_NEW_STATIONS or sim.time < 3600.0:
		return
	for station in sim._station_ring:
		if not station.is_built() and station.owner != GalaxySim.PLAYER:
			return
	var worst: StringName = &""
	var worst_fill := 0.3
	for ware: StringName in GameData.WARES:
		if not GameData.is_legal(ware) or sim.sellers_of(ware).is_empty():
			continue
		var fill := 0.0
		var count := 0
		for buyer: StationState in sim.buyers_of(ware):
			if not GameData.FACTIONS[buyer.owner].has("pirate") and not buyer.def().has("trader"):
				fill += float(buyer.stock[ware]) / float(buyer.capacity[ware])
				count += 1
		if count > 0 and fill / count < worst_fill and _producer_of(ware) != &"":
			worst = ware
			worst_fill = fill / count
	if worst == &"":
		return
	var type := _producer_of(worst)
	var sites: Array[SectorState] = []
	for sector: SectorState in sim.sectors.values():
		if not GameData.FACTIONS[sector.owner].has("pirate") and sector.owner != GalaxySim.PLAYER and sim.stations_in_sector(sector.id).size() < 9:
			sites.append(sector)
	if sites.is_empty():
		return
	var site := sites[sim.rng.randi() % sites.size()]
	var pos := GalaxyBuilder.free_spot(sim, site)
	var station := sim.add_station(type, GalaxyBuilder.station_name(sim, type), site.id, pos, site.owner)
	SimEconomy.start_construction(sim, station)
	sim.treasuries[site.owner] = int(sim.treasuries[site.owner]) - int(station.def().fee)
	sim.count_stat(&"stations_founded")
	sim.message.emit(&"info", "%s is building a %s in %s: %s is scarce" % [GameData.FACTIONS[site.owner].name,
		station.def().name, site.name, GameData.ware_name(worst)])


static func _producer_of(ware: StringName) -> StringName:
	for type: StringName in GameData.STATION_TYPES:
		if GameData.STATION_TYPES[type].produces.has(ware) and GameData.STATION_TYPES[type].has("fee"):
			return type
	return &""
