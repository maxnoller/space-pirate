class_name SimMissions
extends RefCounted
## Missions grown from the real state of the galaxy, and the opening chain for a new player.
##
## Every mission: {id, type, title, text, reward, state, faction, expires (offer), deadline (once active, 0 = none),
## time_limit, progress, goal, station, sector, ship, ware, rep}. Ids that do not apply are -1.
## Types: deliver, courier, bounty, escort, supply, patrol, story (with `step`).

const MAX_OFFERS := 14
const MAX_ACTIVE := 5
const KEEP_FINISHED := 900.0
const STORY := {
	&"dock": {next = &"trade", reward = 1500, title = "Clearance",
		text = "Fly to Lantern Station, request docking and land. The bureau there pays newcomers a welcome bonus."},
	&"trade": {next = &"fight", reward = 5000, title = "First freight",
		text = "Buy goods where they are cheap and sell them at another station. Electronics are worth the most per cubic metre."},
	&"fight": {next = &"freighter", reward = 12000, title = "Stray wolf",
		text = "A damaged Red Wake Jackal hides in the asteroid field of Cinder Reach. Destroy it. Every pirate pays a bounty."},
	&"freighter": {next = &"automate", reward = 20000, title = "A second hull",
		text = "Buy a freighter at a shipyard. A Tern is the cheapest that can live on trade."},
	&"automate": {next = &"", reward = 10000, title = "Somebody else's turn",
		text = "Hire a pilot for the freighter and order it to trade automatically."},
}


# --- Lifecycle -------------------------------------------------------------------------------------

static func _make(sim: GalaxySim, type: StringName, title: String, text: String, reward: int, extra: Dictionary) -> Dictionary:
	var m := {id = sim._take_id(), type = type, title = title, text = text, reward = reward, state = &"offered", faction = &"",
		expires = sim.time + sim.rng.randf_range(900.0, 2400.0), deadline = 0.0, time_limit = 1800.0, progress = 0.0, goal = 1.0,
		station = -1, sector = -1, ship = -1, ware = &"", rep = 0.03, finished = 0.0}
	m.merge(extra, true)
	sim.missions.append(m)
	sim.missions_changed.emit()
	return m


static func accept(sim: GalaxySim, mission_id: int) -> String:
	var m := sim.mission(mission_id)
	if m.is_empty() or m.state != &"offered":
		return "This mission is no longer available"
	var active := 0
	for other in sim.missions:
		if other.state == &"active" and other.type != &"story":
			active += 1
	if active >= MAX_ACTIVE:
		return "You already have %d missions" % MAX_ACTIVE
	if m.type == &"escort":
		var ship: ShipState = sim.ships.get(m.ship)
		if ship == null or not sim.stations.has(m.station):
			return "The freighter has already left"
		var orders: Array[Dictionary] = [{type = &"wait_for", ship = sim.player_ship_id}, {type = &"dock", station = m.station}]
		SimShips.replace_orders(sim, ship, orders)
		_set_ambush(sim, ship)
	m.state = &"active"
	m.deadline = sim.time + float(m.time_limit)
	if sim.tracked_mission_id < 0 or sim.mission(sim.tracked_mission_id).get("state", &"") != &"active":
		sim.tracked_mission_id = mission_id
	sim.missions_changed.emit()
	return ""


static func abandon(sim: GalaxySim, mission_id: int) -> String:
	var m := sim.mission(mission_id)
	if m.is_empty() or m.state != &"active":
		return "Not an active mission"
	if m.type == &"story":
		m.state = &"failed"
		m.finished = sim.time
		_changed(sim, m)
		return ""
	fail(sim, m, "Mission abandoned: %s" % m.title, true)
	return ""


static func complete(sim: GalaxySim, m: Dictionary) -> void:
	if m.state != &"active":
		return
	m.state = &"done"
	m.finished = sim.time
	m.progress = m.goal
	sim.count_stat(&"missions_done")
	sim.add_credits(int(m.reward), "Mission: %s" % m.title, &"missions")
	if m.faction != &"":
		SimFactions.change_reputation(sim, m.faction, float(m.rep))
	sim.message.emit(&"mission", "Mission complete: %s (+%d Cr)" % [m.title, m.reward])
	if m.type == &"story" and STORY[m.step].next != &"":
		_begin_step(sim, STORY[m.step].next)
	_changed(sim, m)


## Fails without blame if somebody else got there first.
static func fail(sim: GalaxySim, m: Dictionary, text: String, blame: bool) -> void:
	m.state = &"failed"
	m.finished = sim.time
	if blame and m.faction != &"":
		SimFactions.change_reputation(sim, m.faction, -float(m.rep))
	sim.message.emit(&"mission", text)
	_changed(sim, m)


static func _changed(sim: GalaxySim, m: Dictionary) -> void:
	if sim.tracked_mission_id == m.id and m.state != &"active":
		sim.tracked_mission_id = -1
		for other in sim.missions:
			if other.state == &"active":
				sim.tracked_mission_id = other.id
	sim.missions_changed.emit()


static func update(sim: GalaxySim) -> void:
	var player := sim.player_ship()
	var changed := false
	for i in range(sim.missions.size() - 1, -1, -1):
		var m := sim.missions[i]
		if m.state == &"offered":
			if sim.time > float(m.expires) or not _still_valid(sim, m):
				sim.missions.remove_at(i)
				changed = true
		elif m.state != &"active":
			if sim.time - float(m.finished) > KEEP_FINISHED:
				sim.missions.remove_at(i)
				changed = true
	if changed:
		sim.missions_changed.emit()
	for m: Dictionary in sim.missions.duplicate():
		if m.state != &"active":
			continue
		if m.type == &"story":
			_check_step(sim, m)
			continue
		if float(m.deadline) > 0.0 and sim.time > float(m.deadline):
			fail(sim, m, "Out of time: %s" % m.title, true)
			continue
		var elapsed := sim.time - float(m.get("checked", sim.time))
		m.checked = sim.time
		if player == null:
			continue
		if m.type == &"patrol" and player.sector_id == m.sector and not player.is_docked():
			m.progress = minf(float(m.progress) + elapsed, m.goal)
			sim.mission_updated.emit(m)
			if m.progress >= m.goal:
				complete(sim, m)
		elif m.type == &"escort":
			var ship: ShipState = sim.ships.get(m.ship)
			if ship != null:
				m.sector = ship.sector_id
				m.total = float(m.get("total", 0.0)) + elapsed
				if ship.sector_id == player.sector_id:
					m.progress = float(m.progress) + elapsed
		elif m.type == &"bounty":
			var prey: ShipState = sim.ships.get(m.ship)
			if prey != null and prey.sector_id != m.sector:
				m.sector = prey.sector_id
				sim.mission_updated.emit(m)


static func _still_valid(sim: GalaxySim, m: Dictionary) -> bool:
	if int(m.ship) >= 0:
		var ship: ShipState = sim.ships.get(m.ship)
		if ship == null or (m.type == &"escort" and int(ship.deal.get("to", -1)) != int(m.station)):
			return false
	if m.type == &"supply" and (not sim.stations.has(m.station) or not sim.stations[m.station].buys(m.ware)
			or sim.stations[m.station].room(m.ware) < int(m.goal)):
		return false
	return m.faction == &"" or not sim.is_hostile(GalaxySim.PLAYER, m.faction)


static func target(sim: GalaxySim, mission_id: int) -> Dictionary:
	var m := sim.mission(mission_id)
	if m.is_empty():
		return {}
	var ship: ShipState = sim.ships.get(m.ship)
	if ship != null:
		return {sector = ship.sector_id, pos = ship.pos, station = -1, ship = ship.id}
	var station: StationState = sim.stations.get(m.station)
	if station != null:
		return {sector = station.sector_id, pos = station.pos, station = station.id, ship = -1}
	if sim.sectors.has(m.sector):
		return {sector = m.sector, pos = Vector3.ZERO, station = -1, ship = -1}
	return {}


# --- Offers ------------------------------------------------------------------------------------------

## Adds one offer near the player if the board is not full.
static func refresh_offers(sim: GalaxySim) -> void:
	var player := sim.player_ship()
	if player == null:
		return
	var offers := 0
	var by_type := {}
	for m in sim.missions:
		if m.state == &"offered":
			offers += 1
			by_type[m.type] = int(by_type.get(m.type, 0)) + 1
	if offers >= MAX_OFFERS:
		return
	var hops := sim.hops_from(player.sector_id)
	var types: Array[StringName] = [&"deliver", &"courier", &"bounty", &"escort", &"supply", &"patrol"]
	var type := types[sim.rng.randi() % types.size()]
	if int(by_type.get(type, 0)) >= 4:
		return
	match type:
		&"deliver": _offer_deliver(sim, player, hops)
		&"courier": _offer_courier(sim, player, hops)
		&"bounty": _offer_bounty(sim, player, hops)
		&"escort": _offer_escort(sim, player, hops)
		&"supply": _offer_supply(sim, player, hops)
		&"patrol": _offer_patrol(sim, hops)


static func _pick_station(sim: GalaxySim, hops: Dictionary, reach: int) -> StationState:
	for i in 12:
		var station := sim._station_ring[sim.rng.randi() % sim._station_ring.size()]
		if int(hops.get(station.sector_id, 99)) <= reach and station.owner != GalaxySim.PLAYER and station.is_built() \
				and not sim.is_hostile(GalaxySim.PLAYER, station.owner) and not GameData.FACTIONS[station.owner].has("pirate"):
			return station
	return null


static func _round_reward(value: float) -> int:
	return roundi(value / 100.0) * 100


static func _offer_deliver(sim: GalaxySim, player: ShipState, hops: Dictionary) -> void:
	var station := _pick_station(sim, hops, 3)
	if station == null:
		return
	var ware: StringName = &""
	var fill := 0.35
	for id: StringName in station.capacity:
		if station.buys(id) and GameData.is_legal(id) and float(station.stock[id]) / float(station.capacity[id]) < fill:
			ware = id
			fill = float(station.stock[id]) / float(station.capacity[id])
	if ware == &"":
		return
	# Sized for the hold of the ship the player flies.
	var hold := float(player.def().cargo)
	var amount := mini(int(hold * sim.rng.randf_range(0.4, 0.95) / float(GameData.WARES[ware].volume)), station.room(ware) / 2)
	if amount <= 0:
		return
	var value := float(amount * int(GameData.WARES[ware].avg))
	_make(sim, &"deliver", "%s for %s" % [GameData.ware_name(ware), station.name],
		"%s is running out of %s. Deliver %d units. The station also pays the market price." % [station.name, GameData.ware_name(ware), amount],
		_round_reward(5000.0 + 1500.0 * hops[station.sector_id] + minf(value * 0.3, 40000.0)),
		{station = station.id, sector = station.sector_id, ware = ware, goal = float(amount), faction = station.owner})


static func _offer_courier(sim: GalaxySim, _player: ShipState, hops: Dictionary) -> void:
	var station := _pick_station(sim, hops, 4)
	if station == null or int(hops[station.sector_id]) == 0:
		return
	var distance: int = hops[station.sector_id]
	_make(sim, &"courier", "Sealed documents for %s" % station.name,
		"Carry sealed documents to %s in %s, %s away. They take no cargo space." % [station.name, sim.sectors[station.sector_id].name, "1 jump" if distance == 1 else "%d jumps" % distance],
		_round_reward(3500.0 + 2500.0 * distance), {station = station.id, sector = station.sector_id, faction = station.owner,
		time_limit = 600.0 + 300.0 * distance, rep = 0.02})


static func _offer_bounty(sim: GalaxySim, _player: ShipState, hops: Dictionary) -> void:
	var prey: ShipState = null
	for i in 40:
		var ship := sim._ship_ring[sim.rng.randi() % sim._ship_ring.size()]
		if ship.owner == &"red_wake" and GameData.is_combat_ship(ship.ship_class) and int(hops.get(ship.sector_id, 99)) <= 4 \
				and not sim.missions.any(func(m: Dictionary) -> bool: return m.ship == ship.id and m.state != &"done"):
			prey = ship
			break
	var issuer := _pick_station(sim, hops, 4)
	if prey == null or issuer == null:
		return
	_make(sim, &"bounty", "Wanted: %s" % prey.pilot_name,
		"%s flies the %s %s for the Red Wake and was last seen in %s. Destroy the ship." % [prey.pilot_name, prey.def().name, prey.name,
		sim.sectors[prey.sector_id].name], _round_reward(8000.0 + float(prey.def().price) * 0.07),
		{ship = prey.id, sector = prey.sector_id, faction = issuer.owner, time_limit = 2700.0, rep = 0.04})


static func _offer_escort(sim: GalaxySim, _player: ShipState, hops: Dictionary) -> void:
	for i in 60:
		var ship := sim._ship_ring[sim.rng.randi() % sim._ship_ring.size()]
		if ship.def().role != &"freighter" or ship.owner == GalaxySim.PLAYER or int(ship.deal.get("stage", 0)) != 1 or ship.cargo.is_empty() \
				or int(hops.get(ship.sector_id, 99)) > 2 or sim.is_hostile(GalaxySim.PLAYER, ship.owner):
			continue
		var station: StationState = sim.stations.get(ship.deal.to)
		if station == null or station.sector_id == ship.sector_id:
			continue
		var distance := sim.jumps(ship.sector_id, station.sector_id)
		_make(sim, &"escort", "Escort for %s" % ship.name,
			"%s carries %s to %s in %s and expects trouble. Meet it, then stay in its sector until it docks." % [ship.name,
			GameData.ware_name(ship.deal.ware), station.name, sim.sectors[station.sector_id].name],
			_round_reward(9000.0 + 4000.0 * distance), {ship = ship.id, station = station.id, sector = ship.sector_id, faction = ship.owner,
			expires = sim.time + 400.0, time_limit = 2400.0, rep = 0.04})
		return


static func _offer_supply(sim: GalaxySim, player: ShipState, hops: Dictionary) -> void:
	for station in sim._station_ring:
		var site := not station.is_built()
		if (not site and not station.def().has("yard")) or station.owner == GalaxySim.PLAYER or int(hops.get(station.sector_id, 99)) > 5 \
				or sim.is_hostile(GalaxySim.PLAYER, station.owner) or GameData.FACTIONS[station.owner].has("pirate"):
			continue
		for ware: StringName in [&"hull_parts", &"electronics", &"polymers", &"wafers", &"drive_cores", &"weapon_parts"]:
			if not station.buys(ware) or float(station.stock[ware]) > float(station.capacity[ware]) * 0.6:
				continue
			if sim.missions.any(func(m: Dictionary) -> bool: return m.type == &"supply" and m.station == station.id and m.ware == ware):
				continue
			var hold := maxf(float(player.def().cargo), 50.0) * sim.rng.randf_range(1.0, 2.0)
			var amount := mini(int(hold / float(GameData.WARES[ware].volume)), station.room(ware) / 2)
			if amount <= 0:
				continue
			_make(sim, &"supply", "Building material for %s" % station.name,
				"%s in %s needs %d %s to go on building. Several trips are fine, any of your ships counts." % [station.name,
				sim.sectors[station.sector_id].name, amount, GameData.ware_name(ware)],
				_round_reward(6000.0 + minf(float(amount * int(GameData.WARES[ware].avg)) * 0.35, 60000.0)),
				{station = station.id, sector = station.sector_id, ware = ware, goal = float(amount), faction = station.owner, time_limit = 3600.0})
			return


static func _offer_patrol(sim: GalaxySim, hops: Dictionary) -> void:
	var station := _pick_station(sim, hops, 3)
	if station == null or sim.sectors[station.sector_id].security > 0.75:
		return
	var sector := sim.sectors[station.sector_id]
	var minutes := sim.rng.randi_range(4, 7)
	_make(sim, &"patrol", "Patrol %s" % sector.name,
		"Show the flag in %s for %d minutes and keep the pirates off the shipping lanes." % [sector.name, minutes],
		_round_reward(5000.0 + minutes * 1800.0), {sector = sector.id, goal = minutes * 60.0, faction = station.owner})


## Real pirates from nearby hear about the convoy.
static func _set_ambush(sim: GalaxySim, ship: ShipState) -> void:
	var hops := sim.hops_from(ship.sector_id)
	var sent := 0
	for pirate in sim._ship_ring:
		if sent < 2 and pirate.ship_class == &"jackal" and pirate.owner == &"red_wake" and int(hops.get(pirate.sector_id, 99)) <= 4 \
				and pirate.orders.size() == 1 and pirate.hull > 0.8:
			var orders: Array[Dictionary] = [{type = &"attack", ship = ship.id}]
			SimShips.replace_orders(sim, pirate, orders)
			sent += 1


# --- Events from the rest of the simulation ---------------------------------------------------------------

static func on_docked(sim: GalaxySim, ship: ShipState, station: StationState) -> void:
	for m: Dictionary in sim.missions.duplicate():
		if m.state != &"active":
			continue
		if ship.id == sim.player_ship_id:
			if m.type == &"courier" and m.station == station.id:
				complete(sim, m)
			elif m.type == &"story" and m.step == &"dock" and m.station == station.id:
				complete(sim, m)
		if m.type == &"escort" and m.ship == ship.id and m.station == station.id:
			if float(m.progress) >= float(m.get("total", 0.0)) * 0.4:
				complete(sim, m)
			else:
				fail(sim, m, "%s made it without you" % ship.name, true)


static func on_undocked(_sim: GalaxySim, _ship: ShipState, _station: StationState) -> void:
	pass


static func on_trade(sim: GalaxySim, ship: ShipState, station: StationState, kind: StringName, ware: StringName, amount: int) -> void:
	if kind != &"sell":
		return
	for m: Dictionary in sim.missions.duplicate():
		if m.state != &"active":
			continue
		if (m.type == &"deliver" or m.type == &"supply") and m.station == station.id and m.ware == ware:
			m.progress = float(m.progress) + amount
			sim.mission_updated.emit(m)
			if m.progress >= m.goal:
				complete(sim, m)
		elif m.type == &"story" and m.step == &"trade":
			for h in ship.history:
				if h.kind == &"buy" and h.ware == ware and h.station != station.id:
					complete(sim, m)


static func on_destroyed(sim: GalaxySim, ship: ShipState, killer: ShipState) -> void:
	var by_player := killer != null and killer.owner == GalaxySim.PLAYER
	for m: Dictionary in sim.missions.duplicate():
		if m.state != &"active":
			continue
		if m.type == &"bounty" and m.ship == ship.id:
			if by_player:
				complete(sim, m)
			else:
				fail(sim, m, "Somebody else got to %s first" % ship.name, false)
		elif m.type == &"escort" and m.ship == ship.id:
			fail(sim, m, "%s was lost" % ship.name, true)
		elif m.type == &"story" and m.step == &"fight" and by_player and GameData.FACTIONS[ship.owner].has("pirate"):
			complete(sim, m)


static func on_station_built(sim: GalaxySim, station: StationState) -> void:
	for m: Dictionary in sim.missions.duplicate():
		if m.state == &"active" and m.type == &"supply" and m.station == station.id:
			fail(sim, m, "%s was finished without your delivery" % station.name, false)


# --- The opening -------------------------------------------------------------------------------------------

static func start_opening(sim: GalaxySim) -> void:
	_begin_step(sim, &"dock")


static func _begin_step(sim: GalaxySim, step: StringName) -> void:
	var def: Dictionary = STORY[step]
	var m := _make(sim, &"story", def.title, def.text, def.reward, {step = step, state = &"active", rep = 0.0})
	var home: int = sim.sectors.keys()[0]
	match step:
		&"dock":
			m.station = sim.stations_in_sector(home)[0].id
		&"fight":
			_spawn_stray(sim, m, home)
		&"freighter":
			var hops := sim.hops_from(home)
			for station in sim._station_ring:
				if station.type == &"shipyard" and (int(m.station) < 0
						or int(hops[station.sector_id]) < int(hops[sim.stations[m.station].sector_id])):
					m.station = station.id
	sim.tracked_mission_id = m.id


static func _spawn_stray(sim: GalaxySim, m: Dictionary, home: int) -> void:
	var spot: Vector3 = sim.sectors[home].resources[0].pos if not sim.sectors[home].resources.is_empty() else Vector3(4000, 0, 4000)
	var stray := sim.add_ship(&"jackal", home, spot + Vector3(1500, 200, -1500), &"red_wake", "Stray Jackal")
	SimFactions.crew(sim, stray)
	stray.pilot_skill = 0.5
	stray.hull = 0.6
	stray.shield = 0.3
	stray.orders.append({type = &"hold"})
	m.ship = stray.id
	m.sector = home


static func _check_step(sim: GalaxySim, m: Dictionary) -> void:
	match m.step:
		&"fight":
			if not sim.ships.has(m.ship):
				_spawn_stray(sim, m, sim.sectors.keys()[0])  # a patrol was faster: send the next one
		&"freighter":
			for ship in sim.ships_of(GalaxySim.PLAYER):
				if ship.def().role == &"freighter":
					complete(sim, m)
		&"automate":
			for ship in sim.ships_of(GalaxySim.PLAYER):
				if ship.id != sim.player_ship_id and not ship.orders.is_empty() \
						and ship.orders[0].type in [&"auto_trade", &"supply", &"mine", &"trade"]:
					complete(sim, m)
