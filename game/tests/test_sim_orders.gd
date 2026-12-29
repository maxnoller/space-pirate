extends "res://tests/test_sim_base.gd"
## Orders and tasks for ships near and far, the player's company, combat, death and insurance.


func run() -> void:
	if "station" in OS.get_cmdline_user_args():
		_check_building()
		return
	_check_flying()
	_check_trading()
	_check_mining()
	_check_fighting()
	_check_loaded_ships()
	_check_company()
	_check_building()
	_check_factions()
	_check_death()


func _new(seed_ := 7) -> GalaxySim:
	var sim := GalaxySim.new_game({seed = seed_, credits = 5000000})
	disarm(sim)
	return sim


func _check_flying() -> void:
	var sim := _new()
	var hub := sim.stations_in_sector(home(sim))[0]
	var ship := company_ship(sim, &"mule", hub)
	var far := station_of_type(sim, &"factory")
	var expected := sim.travel_time(&"mule", ship.sector_id, ship.pos, far.sector_id, far.pos)
	check(sim.set_orders(ship.id, orders([{type = &"dock", station = far.id}])) == "", "dock order is accepted")
	var start := sim.time
	sim.advance(1.0)
	check(ship.task.kind == &"gate" and not ship.is_docked(), "a dock order far away starts with a gate")
	var ok := wait_for(sim, 600.0, func() -> bool: return ship.docked_at == far.id)
	check(ok and absf(sim.time - start - expected - SimShips.DOCK_TIME) < 15.0,
		"it arrives when travel_time() says (%.0f s, predicted %.0f)" % [sim.time - start, expected + SimShips.DOCK_TIME])
	wait_for(sim, 60.0, func() -> bool: return ship.orders.is_empty())
	check(ship.orders.is_empty() and ship.is_docked(), "a finished order is removed and the ship stays")
	sim.set_orders(ship.id, orders([{type = &"move", sector = home(sim), pos = Vector3(3000, 0, 3000)}]))
	check(wait_for(sim, 400.0, func() -> bool: return ship.orders.is_empty()) and ship.sector_id == home(sim)
		and ship.pos.distance_to(Vector3(3000, 0, 3000)) < 500.0, "move order")
	# The same trip in one coarse step and in ticks must take about the same time.
	var a := _new()
	var b := _new()
	var ships: Array[ShipState] = []
	for each: GalaxySim in [a, b]:
		var s := company_ship(each, &"mule", each.stations_in_sector(home(each))[0])
		each.set_orders(s.id, orders([{type = &"dock", station = far.id}]))
		ships.append(s)
	for i in 6:
		a.advance(10.0)
	for i in 3600:
		b.advance(1.0 / 60.0)
	check(ships[0].sector_id == ships[1].sector_id and ships[0].pos.distance_to(ships[1].pos) < 3000.0, "big steps and ticks agree")


func _check_trading() -> void:
	var sim := _new()
	var smelter := station_of_type(sim, &"refinery", home(sim))
	var works := station_of_type(sim, &"factory")
	smelter.stock[&"metals"] = 3000.0
	works.stock[&"metals"] = 300.0
	var ship := company_ship(sim, &"mule", sim.stations_in_sector(home(sim))[0])
	check(sim.set_orders(ship.id, orders([{type = &"trade", ware = &"metals", amount = 200, from = works.id, to = smelter.id}])) != "",
		"an impossible trade is refused")
	check(sim.set_orders(ship.id, orders([{type = &"trade", ware = &"metals", amount = 200, from = smelter.id, to = works.id}])) == "",
		"trade order is accepted")
	sim.advance(1.0)
	check(int(smelter.reserved_out.get(&"metals", 0)) >= 200 and int(works.reserved_in.get(&"metals", 0)) >= 200, "goods and shelf space are reserved")
	check(sim.eta(ship.id) > 0.0 and sim.ship_status(ship.id).contains(smelter.name), "eta and status text")
	check(wait_for(sim, 900.0, func() -> bool: return ship.orders.is_empty()) and ship.profit > 0 and ship.trips == 1,
		"trade order earns %d Cr" % ship.profit)
	check(ship.history.size() == 2 and ship.history[0].kind == &"buy" and ship.cargo.is_empty(), "the ship's history has both halves")

	sim.set_orders(ship.id, orders([{type = &"auto_trade", max_jumps = 3}]))
	var before := ship.profit
	check(wait_for(sim, 3600.0, func() -> bool: return ship.trips >= 5), "auto trade keeps going")
	check(ship.profit > before, "and earns %d Cr in 4 runs" % (ship.profit - before))
	sim.set_orders(ship.id, orders([]))
	var leaked := 0
	for station: StationState in sim.stations.values():
		for ware: StringName in station.reserved_out:
			var promised := 0
			for other: ShipState in sim.ships.values():
				if not other.deal.is_empty() and other.deal.from == station.id and int(other.deal.stage) == 0 and other.deal.ware == ware:
					promised += int(other.deal.amount)
			leaked += absi(promised - int(station.reserved_out[ware]))
	check(leaked == 0, "no reservation is left behind")


func _check_mining() -> void:
	var sim := _new()
	var ship := company_ship(sim, &"burrow", sim.stations_in_sector(home(sim))[0])
	check(sim.set_orders(ship.id, orders([{type = &"mine", sector = home(sim), ware = &"food"}])) != "", "you cannot mine food")
	check(sim.set_orders(ship.id, orders([{type = &"mine", sector = home(sim), ware = &"ore"}])) == "", "mine order is accepted")
	check(wait_for(sim, 900.0, func() -> bool: return int(ship.cargo.get(&"ore", 0)) >= 200), "the hold fills with ore")
	check(wait_for(sim, 900.0, func() -> bool: return ship.trips >= 1) and ship.profit > 0, "the ore is sold")
	check(wait_for(sim, 1500.0, func() -> bool: return ship.trips >= 2), "and it goes back for more")


func _check_fighting() -> void:
	var sim := _new()
	var ring := sim.sectors[home(sim) + 1]
	var pirate := sim.add_ship(&"jackal", ring.id, Vector3(2000, 0, 2000), &"red_wake")
	pirate.orders.append({type = &"hold"})
	var warden := company_ship(sim, &"bastion", sim.stations_in_sector(home(sim))[0])
	sim.set_orders(warden.id, orders([{type = &"attack", ship = pirate.id}]))
	var before: int
	check(wait_for(sim, 900.0, func() -> bool: return not sim.ships.has(pirate.id)), "an attack order across a gate ends with a kill")
	wait_for(sim, 30.0, func() -> bool: return warden.orders.is_empty())
	check(warden.orders.is_empty(), "the attack order is finished then")
	var target := sim.add_ship(&"jackal", ring.id, Vector3.ZERO, &"red_wake")
	before = sim.credits
	sim.report_destroyed(target.id, warden.id)
	check(sim.credits == before + 5700, "a pirate pays a bounty where there is law")

	# A pack against a lone freighter in the Shoals.
	var shoals := sim.sectors[home(sim) + 2]
	var prey := sim.add_ship(&"mule", shoals.id, Vector3(9000, 0, 9000), &"free_haulers")
	prey.cargo = {&"electronics": 100}
	prey.orders.append({type = &"hold"})
	prey.duty.append({type = &"auto_trade", max_jumps = 3})
	var pack: Array[ShipState] = []
	for i in 4:
		var raider := sim.add_ship(&"reaver", shoals.id, Vector3(8000, 0, 9000 + i * 100), &"red_wake")
		raider.orders.append({type = &"raid", home = shoals.id, wing = 1})
		raider.plan = {slot = int(sim.time / SimFactions.HUNT_TIME + 0.37), ground = shoals.id}
		pack.append(raider)
	check(wait_for(sim, 600.0, func() -> bool: return not sim.ships.has(prey.id)), "a pirate pack takes a lone freighter")
	check(pack.any(func(s: ShipState) -> bool: return not s.cargo.is_empty()), "and part of its cargo")
	check(sim.rebuilds.any(func(r: Dictionary) -> bool: return r.ship_class == &"mule"), "a replacement is on order")
	check(wait_for(sim, 3600.0, func() -> bool: return int(sim.stats.get(&"ships_built", 0)) >= 1, 2.0), "a shipyard builds one")

	# Patrols answer an attack in a policed sector.
	var victim := sim.add_ship(&"mule", home(sim), Vector3(5000, 0, 5000), &"meridian")
	victim.orders.append({type = &"hold"})
	var robber := sim.add_ship(&"reaver", home(sim), Vector3(5000, 0, 5200), &"red_wake")
	robber.orders.append({type = &"attack", ship = victim.id})
	check(wait_for(sim, 300.0, func() -> bool: return _is_hunted(sim, robber.id)), "a patrol answers the distress call")

	var guard := company_ship(sim, &"kestrel", sim.stations_in_sector(home(sim))[0])
	var ward := company_ship(sim, &"mule", sim.stations_in_sector(home(sim))[0])
	sim.set_orders(guard.id, orders([{type = &"escort", ship = ward.id}]))
	sim.set_orders(ward.id, orders([{type = &"move", sector = ring.id, pos = Vector3(0, 0, 9000)}]))
	var together := func() -> bool: return ward.orders.is_empty() and guard.sector_id == ring.id and guard.pos.distance_to(ward.pos) < 2500.0
	check(wait_for(sim, 300.0, together), "an escort follows through the gate")


func _is_hunted(sim: GalaxySim, ship_id: int) -> bool:
	for ship: ShipState in sim.ships.values():
		if ship.owner != &"red_wake" and ship.task.kind == &"attack" and ship.task.target_id == ship_id:
			return true
	return false


## The world flies these: the simulation may only choose tasks and react to reports.
func _check_loaded_ships() -> void:
	var sim := _new()
	var hub := sim.stations_in_sector(home(sim))[0]
	var smelter := station_of_type(sim, &"refinery", home(sim))
	var ship := company_ship(sim, &"mule", hub)
	ship.in_world = true
	hub.stock[&"ore"] = hub.capacity[&"ore"]
	smelter.stock[&"ore"] = 0.0
	var tasks: Array[StringName] = []
	sim.ship_task_changed.connect(func(s: ShipState) -> void:
		if s == ship:
			tasks.append(s.task.kind))
	sim.set_orders(ship.id, orders([{type = &"trade", ware = &"ore", amount = 100, from = hub.id, to = smelter.id}]))
	check(wait_for(sim, 60.0, func() -> bool: return ship.task.kind == &"dock", 1.0 / 60.0) and not ship.is_docked(), "a loaded ship is undocked and gets its task")
	var pos := ship.pos
	for i in 600:
		sim.advance(1.0 / 60.0)
	check(ship.pos == pos and ship.task.kind == &"dock", "but is never moved")
	sim.report_docked(ship.id, smelter.id)
	check(wait_for(sim, 90.0, func() -> bool: return ship.orders.is_empty(), 1.0 / 60.0) and ship.profit != 0 and ship.trips == 1, "after report_docked it trades")
	sim.set_orders(ship.id, orders([{type = &"move", sector = home(sim) + 1, pos = Vector3.ZERO}]))
	wait_for(sim, 5.0, func() -> bool: return ship.task.kind == &"gate")
	check(ship.task.kind == &"gate" and ship.task.target_id == home(sim) + 1, "gate task")
	sim.report_gate_jump(ship.id, home(sim) + 1)
	check(ship.sector_id == home(sim) + 1 and ship.task.kind == &"goto", "after report_gate_jump the next task follows at once")
	sim.report_motion(ship.id, Vector3(700, 0, 0), Vector3.ZERO, Quaternion.IDENTITY)
	sim.report_task_done(ship.id)
	wait_for(sim, 5.0, func() -> bool: return ship.orders.is_empty())
	check(ship.orders.is_empty(), "report_task_done ends the order")

	var pirate := sim.add_ship(&"jackal", ship.sector_id, Vector3(500, 0, 0), &"red_wake")
	pirate.in_world = true
	pirate.orders.append({type = &"hold"})
	sim.report_damage(ship.id, 0.8, 0.0, pirate.id)
	check(ship.task.kind == &"flee" and sim.stations.has(ship.task.target_id), "a freighter that is shot at flees to a station")
	var fighter := company_ship(sim, &"kestrel", hub)
	fighter.docked_at = -1
	fighter.in_world = true
	fighter.sector_id = ship.sector_id
	sim.advance(1.0)
	sim.report_damage(fighter.id, 0.9, 0.0, pirate.id)
	check(fighter.task.kind == &"attack" and fighter.task.target_id == pirate.id, "a fighter shoots back")
	var hull := pirate.hull
	for i in 300:
		sim.advance(1.0 / 60.0)
	check(pirate.hull == hull, "the simulation never hurts loaded ships itself")
	sim.report_destroyed(pirate.id, fighter.id)
	sim.advance(1.0)
	check(fighter.task.kind == &"idle" and fighter.kills == 1, "and the fight is over when the target is reported dead")

	var miner := company_ship(sim, &"burrow", hub)
	miner.in_world = true
	sim.set_orders(miner.id, orders([{type = &"mine", sector = home(sim), ware = &"ore"}]))
	wait_for(sim, 5.0, func() -> bool: return miner.task.kind == &"mine")
	sim.report_motion(miner.id, miner.task.pos, Vector3.ZERO, Quaternion.IDENTITY)
	check(wait_for(sim, 400.0, func() -> bool: return miner.task.kind == &"dock") and int(miner.cargo.get(&"ore", 0)) > 200,
		"a loaded miner at the field fills up and heads for a buyer")

	var player := sim.player_ship()
	player.in_world = true
	for i in 120:
		sim.advance(1.0 / 60.0)
	check(player.task.kind == &"idle" and player.pos == Vector3.ZERO, "the player ship has no task without orders")
	sim.set_orders(player.id, orders([{type = &"dock", station = hub.id}]))
	wait_for(sim, 3.0, func() -> bool: return player.task.kind == &"dock")
	check(player.task.kind == &"dock", "with orders the autopilot gets one")
	sim.report_docked(player.id, hub.id)
	wait_for(sim, 60.0, func() -> bool: return player.orders.is_empty())
	sim.advance(120.0)
	check(player.docked_at == hub.id, "and the player stays docked afterwards")


func _check_company() -> void:
	var sim := _new()
	var yard := station_of_type(sim, &"shipyard")
	var before := sim.credits
	var parts: float = yard.stock[&"hull_parts"]
	var price := sim.ship_price(yard.id, &"tern")
	check(sim.buy_ship(yard.id, &"tern") == "" and sim.credits == before - price, "buy_ship costs its price")
	var ship := sim.ships_of(&"player")[-1]
	check(ship.docked_at == yard.id and ship.ship_class == &"tern" and yard.stock[&"hull_parts"] < parts, "delivered docked, built from the yard's stock")
	check(sim.buy_ship(sim.stations_in_sector(home(sim))[0].id, &"tern") != "", "only shipyards sell ships")
	yard.stock[&"hull_parts"] = 0.0
	check(sim.buy_ship(yard.id, &"tern").contains("Hull Parts"), "a yard without hull parts says so")
	check(sim.set_orders(ship.id, orders([{type = &"hold"}])) != "", "no pilot, no orders")
	sim.advance(10.0)
	check(not sim.pilots_for_hire().is_empty() and sim.hire_pilot(ship.id) == "" and not ship.pilot_name.is_empty() and ship.pilot_wage > 0, "hire_pilot")
	check(sim.set_orders(ship.id, orders([{type = &"auto_trade"}])) == "", "then it takes orders")
	for i in 80:
		sim.advance(10.0)
	check(sim.ledger.any(func(e: Dictionary) -> bool: return e.category == &"pilots" and e.reason == "Pilot wages"), "wages are paid")
	check(sim.rename_ship(ship.id, "Second Wind") == "" and ship.name == "Second Wind", "rename")
	check(sim.dismiss_pilot(ship.id) == "" and ship.orders.is_empty(), "dismissing the pilot stops the ship")

	var other := company_ship(sim, &"mule", yard)
	var player := sim.player_ship()
	sim.undock(ship.id)
	ship.sector_id = yard.sector_id
	sim.report_docked(ship.id, yard.id)
	check(sim.switch_ship(other.id) != "", "you cannot board a ship elsewhere")
	sim.report_docked(player.id, yard.id)
	other.cargo = {&"food": 10}
	check(sim.transfer_cargo(other.id, player.id, &"food", 5) == "" and player.cargo[&"food"] == 5 and other.cargo[&"food"] == 5, "cargo moves between ships")
	check(sim.switch_ship(other.id) == "" and sim.player_ship() == other and sim.sell_ship(player.id) == "" and not sim.ships.has(player.id),
		"switch ships and sell the old one")
	other.hull = 0.5
	var cost := sim.repair_cost(other.id)
	before = sim.credits
	check(cost > 0 and sim.repair_ship(other.id) == "" and other.hull == 1.0 and sim.credits == before - cost, "repairs")


func _check_building() -> void:
	var sim := _new()
	var pos := GalaxyBuilder.free_spot(sim, sim.sectors[home(sim)])
	check(sim.can_build_at(&"shipyard", home(sim), pos) != "" and sim.can_build_at(&"refinery", home(sim), Vector3(-280, 60, -760)) != "",
		"no licence for shipyards, no building on top of others")
	var before := sim.credits
	var cost := sim.station_cost(&"refinery")
	var built: Array[StationState] = []
	sim.station_built.connect(func(s: StationState) -> void: built.append(s))
	check(sim.build_station(&"refinery", home(sim), pos) == "" and sim.credits == before - cost.total, "build_station costs %d Cr" % cost.total)
	var site := sim.stations_of(&"player")[0]
	check(not site.is_built() and site.buys(&"hull_parts") and not site.sells(&"metals"), "a construction site only buys materials")
	var ship := company_ship(sim, &"mule", sim.stations_in_sector(home(sim))[0])
	sim.set_orders(ship.id, orders([{type = &"supply", station = site.id, max_jumps = 4}]))
	check(wait_for(sim, 5400.0, func() -> bool: return site.is_built(), 5.0) and built == [site], "freighters deliver and it is finished after %d min" % (sim.time / 60.0))
	check(ship.trips > 0, "the supply order helped (%d deliveries)" % ship.trips)
	check(site.sells(&"metals") and site.buys(&"ore"), "now it is a refinery")
	sim.transfer_station_credits(site.id, site.budget - site.credits)
	for i in 1080:
		sim.advance(10.0)
	var income: int = 0
	for entry in sim.ledger:
		if entry.category == &"stations" and entry.delta > 0 and entry.source == site.id:
			income += entry.delta
	print("  refinery: ", site.stock, site.reserved_in, " ", site.credits, " earned ", site.earned, " spent ", site.spent, " price ", site.price(&"ore"))
	check(site.efficiency > 0.2, "it runs at %d %%" % (site.efficiency * 100.0))
	check(income > 0, "and sends money home (%d Cr in 3 h)" % income)


func _check_factions() -> void:
	var sim := _new()
	var meridian_ship: ShipState = sim.ships_of(&"meridian")[0]
	var before: float = sim.reputation[&"meridian"]
	sim.report_damage(meridian_ship.id, 0.5, 0.0, sim.player_ship_id)
	sim.report_destroyed(meridian_ship.id, sim.player_ship_id)
	check(sim.reputation[&"meridian"] < before - 0.05, "killing a neutral ship costs reputation")
	sim.change_reputation(&"meridian", -1.0)
	var hub := sim.stations_in_sector(home(sim))[0]
	check(sim.is_hostile(&"player", &"meridian") and sim.can_dock(sim.player_ship_id, hub.id) != "", "an enemy is refused")
	sim.report_docked(sim.player_ship_id, hub.id)
	check(not sim.player_ship().is_docked(), "and cannot dock")
	var guard := sim.add_ship(&"kestrel", home(sim), Vector3(1500, 0, 0), &"meridian")
	guard.orders.append({type = &"patrol", sector = home(sim)})
	sim.advance(8.0)
	check(guard.task.kind == &"attack" and guard.task.target_id == sim.player_ship_id, "and attacked on sight")
	check(sim.settle_fine(&"meridian") == "" and not sim.is_hostile(&"player", &"meridian"), "a fine settles it")
	sim.player_ship().cargo = {&"veil": 20}
	var seized := false
	for i in 20:
		sim.report_docked(sim.player_ship_id, hub.id)
		seized = seized or not sim.player_ship().cargo.has(&"veil")
		sim.undock(sim.player_ship_id)
	check(seized, "customs find contraband sooner or later")
	# A lost border sector changes hands.
	var span: SectorState
	for sector: SectorState in sim.sectors.values():
		if not sector.core:
			span = sector
	for ship: ShipState in sim.ships.values().duplicate():
		if ship.owner == &"halcyon" and GameData.is_combat_ship(ship.ship_class):
			sim.remove_ship(ship)
	for i in 6:
		sim.add_ship(&"bastion", span.id, Vector3(i * 500.0, 0, 0), &"korrin").orders.append({type = &"patrol", sector = span.id})
	span.control = 0.1
	var taken: Array[StringName] = []
	sim.sector_owner_changed.connect(func(_s: SectorState, from: StringName) -> void: taken.append(from))
	check(wait_for(sim, 2400.0, func() -> bool: return span.owner == &"korrin", 5.0) and taken == [&"halcyon"], "a border sector without defenders is captured")


func _check_death() -> void:
	var sim := _new()
	var hub := sim.stations_in_sector(home(sim))[0]
	sim.report_docked(sim.player_ship_id, hub.id)
	sim.undock(sim.player_ship_id)
	var old := sim.player_ship_id
	var before := sim.credits
	var changed: Array[ShipState] = []
	sim.player_ship_changed.connect(func(s: ShipState) -> void: changed.append(s))
	sim.report_destroyed(old)
	var ship := sim.player_ship()
	check(ship != null and ship.id != old and ship.docked_at == hub.id and ship.ship_class == &"marlin" and sim.credits < before and changed == [ship],
		"insurance replaces the ship at the last station for %d Cr" % (before - sim.credits))
	sim.add_credits(100 - sim.credits, "test")
	sim.undock(ship.id)
	sim.report_destroyed(ship.id)
	check(sim.player_ship().ship_class == &"skiff" and sim.player_ship().is_docked() and sim.credits >= 2000, "a ruined player gets a Skiff and relief money")
	for faction: StringName in sim.reputation:
		sim.reputation[faction] = -1.0
	sim.report_destroyed(sim.player_ship_id)
	check(sim.player_ship() != null and sim.player_ship().is_docked(), "even when everybody hates you")
