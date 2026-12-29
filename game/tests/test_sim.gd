extends SceneTree
## Galaxy simulation tests, no 3D world. Exit code 0 = pass.

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var sim := GalaxySim.new_game({seed = 5})
	_check(sim.player_ship() != null and sim.sectors.size() >= 3, "a new game has sectors and a player ship")
	var ids: Array = sim.sectors.keys()
	_check(not sim.find_route(ids[0], ids[-1]).is_empty(), "every sector can be reached")

	var hub: StationState = sim.stations_in_sector(sim.player_ship().sector_id)[0]
	_check(not sim.buy(sim.player_ship_id, &"food", 1).is_empty(), "trading needs docking")
	sim.report_docked(sim.player_ship_id, hub.id)
	var before := sim.credits
	var price := hub.price(&"food")
	_check(sim.buy(sim.player_ship_id, &"food", 10) == "" and sim.credits == before - price * 10, "buying costs credits")
	_check(sim.sell(sim.player_ship_id, &"food", 10) == "" and sim.player_ship().cargo.is_empty(), "selling empties the hold")
	_check(sim.report_collected(sim.player_ship_id, &"ore", 5000) == 7 and sim.player_ship().cargo_free() < 8.0, "loose ore fills the hold and no more")
	sim.player_ship().cargo.clear()
	hub.stock[&"food"] = 0.0
	_check(hub.price(&"food") > price, "scarcity raises the price")

	for i in 600:
		sim.advance(6.0)
	for station: StationState in sim.stations.values():
		for ware: StringName in station.stock:
			if station.stock[ware] < 0.0 or station.stock[ware] > station.capacity[ware] + 0.01:
				_check(false, "stock of %s stays within limits" % ware)
	var fresh := GalaxySim.new_game({seed = 5})
	var clearance := func() -> bool: return fresh.missions.any(func(m: Dictionary) -> bool: return m.type == &"story" and m.step == &"dock" and m.state == &"active")
	var local := fresh.stations_in_sector(fresh.player_ship().sector_id)
	fresh.report_docked(fresh.player_ship_id, local[1].id)
	_check(clearance.call(), "the first mission wants Lantern Station, not any other")
	fresh.undock(fresh.player_ship_id)
	fresh.report_docked(fresh.player_ship_id, local[0].id)
	_check(local[0].name == "Lantern Station" and not clearance.call(), "and ends there")
	var copy := GalaxySim.from_dict(bytes_to_var(var_to_bytes(sim.to_dict())))
	_check(copy != null and copy.to_dict() == sim.to_dict(), "saving and loading changes nothing")

	Game.sim = sim
	_check(Game.save_game("unit test") == "" and Game.load_game("unit test") == "" and Game.sim != sim, "save slot works")
	_check(Game.list_saves().any(func(h: Dictionary) -> bool: return h.slot == "unit test"), "save is listed")
	Game.delete_save("unit test")
	Game.sim = null
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
