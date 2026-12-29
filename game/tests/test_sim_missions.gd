extends "res://tests/test_sim_base.gd"
## Missions: the opening chain and every type of generated mission.


func run() -> void:
	_check_opening()
	_check_offers()
	_check_types()


func _active_story(sim: GalaxySim) -> StringName:
	for m in sim.missions:
		if m.type == &"story" and m.state == &"active":
			return m.step
	return &""


func _check_opening() -> void:
	var sim := GalaxySim.new_game({seed = 3})
	var id := sim.player_ship_id
	var hub := sim.stations_in_sector(home(sim))[0]
	check(_active_story(sim) == &"dock" and sim.tracked_mission_id >= 0 and sim.mission_target(sim.tracked_mission_id).station == hub.id,
		"a new game starts with a tracked mission to Lantern Station")
	sim.report_docked(id, sim.stations_in_sector(home(sim))[1].id)
	check(_active_story(sim) == &"dock", "another station does not count")
	sim.undock(id)
	sim.report_docked(id, hub.id)
	check(_active_story(sim) == &"trade", "docking leads to the first trade")
	sim.buy(id, &"electronics", 10)
	sim.sell(id, &"electronics", 5)
	check(_active_story(sim) == &"trade", "selling back at the same station does not count")
	sim.undock(id)
	sim.report_docked(id, station_of_type(sim, &"habitat", home(sim)).id)
	sim.sell(id, &"electronics", 5)
	check(_active_story(sim) == &"fight", "a sale elsewhere leads to the fight")
	var prey: int = sim.mission_target(sim.tracked_mission_id).ship
	check(sim.ships.has(prey) and sim.ships[prey].sector_id == home(sim), "a real stray pirate is waiting")
	sim.remove_ship(sim.ships[prey])
	sim.advance(2.0)
	prey = sim.mission_target(sim.tracked_mission_id).ship
	check(sim.ships.has(prey), "if somebody else gets it there is another one")
	sim.report_destroyed(prey, id)
	check(_active_story(sim) == &"freighter", "the kill leads to the first freighter")
	sim.credits = 100000
	var yard := station_of_type(sim, &"shipyard")
	check(sim.buy_ship(yard.id, &"tern") == "", "a Tern is affordable by then")
	sim.advance(2.0)
	check(_active_story(sim) == &"automate", "buying it leads to automation")
	var tern := sim.ships_of(&"player")[-1]
	sim.advance(10.0)
	sim.hire_pilot(tern.id)
	sim.set_orders(tern.id, orders([{type = &"auto_trade", max_jumps = 3}]))
	sim.advance(2.0)
	check(_active_story(sim) == &"" and sim.missions.all(func(m: Dictionary) -> bool: return m.type != &"story" or m.state == &"done"), "and the opening is complete")


func _check_offers() -> void:
	var sim := GalaxySim.new_game({seed = 4})
	var seen := {}
	for i in 1000:
		sim.advance(6.0)
		sim.player_ship().hull = 1.0
		for m in sim.missions:
			if m.state == &"offered" and not seen.has(m.id):
				seen[m.id] = true
				seen[m.type] = int(seen.get(m.type, 0)) + 1
				var target := sim.mission_target(m.id)
				if target.is_empty() or m.reward <= 0 or m.text.is_empty() or m.expires <= sim.time:
					check(false, "offer is complete: %s" % m)
	var types := [&"deliver", &"courier", &"bounty", &"escort", &"supply", &"patrol"]
	print("  offers in 100 min: ", types.map(func(t: StringName) -> String: return "%s %d" % [t, seen.get(t, 0)]))
	check(types.all(func(t: StringName) -> bool: return seen.has(t)), "all types of missions come up")
	check(sim.missions.filter(func(m: Dictionary) -> bool: return m.state == &"offered").size() <= SimMissions.MAX_OFFERS, "the board does not overflow")


## The first offer of a type, waiting for one if need be.
func _offer(sim: GalaxySim, type: StringName) -> Dictionary:
	for i in 3000:
		for m in sim.missions:
			if m.type == type and m.state == &"offered":
				return m
		sim.advance(4.0)
		sim.player_ship().hull = 1.0
	return {}


func _check_types() -> void:
	var sim := GalaxySim.new_game({seed = 8, credits = 1000000})
	var id := sim.player_ship_id
	var deliver := _offer(sim, &"deliver")
	check(sim.accept_mission(deliver.id) == "" and deliver.state == &"active" and sim.accept_mission(deliver.id) != "", "accept once")
	sim.player_ship().cargo = {deliver.ware: int(deliver.goal)}
	sim.player_ship().docked_at = -1
	sim.report_docked(id, deliver.station)
	var before := sim.credits
	sim.stations[deliver.station].stock[deliver.ware] = 0.0
	check(sim.sell(id, deliver.ware, int(deliver.goal)) == "" and deliver.state == &"done" and sim.credits > before + deliver.reward, "deliver")
	sim.undock(id)

	var courier := _offer(sim, &"courier")
	sim.accept_mission(courier.id)
	sim.report_docked(id, courier.station)
	check(courier.state == &"done", "courier")
	sim.undock(id)

	var bounty := _offer(sim, &"bounty")
	sim.accept_mission(bounty.id)
	sim.report_destroyed(bounty.ship, id)
	check(bounty.state == &"done", "bounty")

	var patrol := _offer(sim, &"patrol")
	sim.accept_mission(patrol.id)
	sim.move_to_sector(sim.player_ship(), patrol.sector)
	sim.player_ship().pos = Vector3(0, 9000, 0)
	check(wait_for(sim, 900.0, func() -> bool: return patrol.state != &"active", 1.0) and patrol.state == &"done", "patrol")

	var supply := _offer(sim, &"supply")
	sim.accept_mission(supply.id)
	var station := sim.stations[supply.station]
	station.stock[supply.ware] = 0.0
	id = sim.player_ship_id
	sim.report_docked(id, station.id)
	for i in 2:
		sim.player_ship().cargo = {supply.ware: ceili(supply.goal / 2.0)}
		sim.sell(id, supply.ware, ceili(supply.goal / 2.0))
	check(supply.state == &"done", "supply in two trips")
	sim.undock(id)

	var escort := _offer(sim, &"escort")
	check(sim.accept_mission(escort.id) == "", "escort accepted")
	var freighter: ShipState = sim.ships[escort.ship]
	# The player keeps up by magic; pirates are kept off by luck.
	for i in 1500:
		sim.advance(1.0)
		if escort.state != &"active":
			break
		freighter.hull = 1.0
		sim.player_ship().hull = 1.0
		sim.move_to_sector(sim.player_ship(), freighter.sector_id)
		sim.player_ship().pos = freighter.pos + Vector3(0, 500, 0)
	check(escort.state == &"done", "escort (%s)" % escort.state)
	wait_for(sim, 120.0, func() -> bool: return freighter.orders[0].type == &"auto_trade")
	check(freighter.orders[0].type == &"auto_trade", "the freighter goes back to its own business")

	var late := _offer(sim, &"courier")
	sim.accept_mission(late.id)
	var standing: float = sim.reputation[late.faction]
	late.deadline = sim.time + 1.0
	sim.advance(3.0)
	check(late.state == &"failed" and sim.reputation[late.faction] < standing, "missing a deadline fails and costs reputation")
	var dropped := _offer(sim, &"patrol")
	sim.accept_mission(dropped.id)
	check(sim.abandon_mission(dropped.id) == "" and dropped.state == &"failed", "abandon")
