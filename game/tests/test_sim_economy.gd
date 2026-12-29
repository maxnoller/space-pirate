extends "res://tests/test_sim_base.gd"
## The galaxy left alone for days: stays alive, neither dries up nor explodes, and feels the loss of its freighters.
## Takes several minutes. `-- 10` runs 10 simulated hours instead of 50.


func run() -> void:
	var args := OS.get_cmdline_user_args()
	_check_shortage()
	_check_long_run(int(args[0]) if not args.is_empty() else 50)


func _average_fill(sim: GalaxySim, ware: StringName) -> float:
	var sum := 0.0
	var count := 0
	for station: StationState in sim.buyers_of(ware):
		if not station.def().has("trader") and station.is_built():
			sum += station.stock[ware] / station.capacity[ware]
			count += 1
	return sum / maxi(count, 1)


func _check_long_run(hours: int) -> void:
	var sim := GalaxySim.new_game({seed = 5})
	sim.report_docked(sim.player_ship_id, sim.last_station_id)
	var ships := sim.ships.size()
	var idle_since := {}  # station -> hour it was last seen working
	var worst_idle := 0
	var low := 1 << 60
	var high := 0
	var fewest := ships
	var waiting := 0
	var trade_before := 0
	var lost_before := 0
	var start := Time.get_ticks_msec()
	print("  hour ships lost built waiting | trade/h  stations working | station credits (sum) treasuries (sum)")
	for hour in range(1, hours + 1):
		for i in 360:
			sim.advance(10.0)
		var working := 0
		var producers := 0
		var budget := 0
		for station: StationState in sim.stations.values():
			budget += station.credits
			low = mini(low, station.credits)
			high = maxi(high, station.credits)
			if station.is_built() and not station.def().produces.is_empty():
				producers += 1
				if station.efficiency > 0.05:
					working += 1
					idle_since.erase(station.id)
				else:
					idle_since.get_or_add(station.id, hour)
					worst_idle = maxi(worst_idle, hour - int(idle_since[station.id]))
		var treasury := 0
		for faction: StringName in sim.treasuries:
			treasury += int(sim.treasuries[faction])
		fewest = mini(fewest, sim.ships.size())
		waiting = maxi(waiting, sim.rebuilds.size())
		if hour % maxi(hours / 10, 1) == 0:
			var trade := int(sim.stats.get(&"trade_volume", 0))
			var lost := int(sim.stats.get(&"ships_lost", 0))
			print("  %4d %5d %4d %5d %7d | %6.1f M %9d/%d | %11.1f M %15.1f M" % [hour, sim.ships.size(), lost - lost_before,
				sim.stats.get(&"ships_built", 0), sim.rebuilds.size(), (trade - trade_before) / 1.0e6 / maxi(hours / 10, 1), working, producers,
				budget / 1.0e6, treasury / 1.0e6])
			trade_before = trade
			lost_before = lost
	print("  %d h in %.0f s; %s" % [hours, (Time.get_ticks_msec() - start) / 1000.0, sim.stats])
	print("  ware               shelves of users   average price (min..max)")
	var extreme := []
	for ware: StringName in GameData.WARES:
		var history := sim.price_history(ware)
		var recent := history.slice(maxi(history.size() - 60, 0))
		var mean := 0.0
		for price in recent:
			mean += price
		mean /= recent.size()
		var info: Dictionary = GameData.WARES[ware]
		print("  %-18s %6.0f %%          %5.0f  (%d..%d)" % [info.name, _average_fill(sim, ware) * 100.0, mean, info.min, info.max])
		var place := (mean - float(info.min)) / (float(info.max) - float(info.min))
		if GameData.is_legal(ware) and ware != &"salvage" and (place < 0.04 or place > 0.96):
			extreme.append(ware)
	check(extreme.is_empty(), "no ware is stuck at its lowest or highest price %s" % [extreme])
	check(fewest > ships * 0.92, "losses are made good (never fewer than %d of %d ships)" % [fewest, ships])
	check(waiting < 40, "shipyards keep up (at most %d replacements waiting)" % waiting)
	check(int(sim.stats.get(&"ships_built", 0)) > hours * 3, "ships are really lost and built (%d)" % sim.stats.get(&"ships_built", 0))
	check(int(sim.stats.get(&"ships_chartered", 0)) <= hours / 5, "nearly none has to come from outside (%d)" % sim.stats.get(&"ships_chartered", 0))
	for id: int in idle_since:
		var station: StationState = sim.stations[id]
		print("  idle since hour %d: %s (%s, %s) %s" % [idle_since[id], station.name, station.type, station.owner,
			station.stock.keys().map(func(w: StringName) -> String: return "%s %d%%" % [w, station.stock[w] / station.capacity[w] * 100.0])])
	check(worst_idle <= 8, "no station stands still for good (longest %d h)" % worst_idle)
	check(low > 100000 and high < 20000000, "station budgets stay between %.1f M and %.1f M" % [low / 1.0e6, high / 1.0e6])
	var poorest := 1 << 60
	var richest := 0
	for faction: StringName in sim.treasuries:
		poorest = mini(poorest, sim.treasuries[faction])
		richest = maxi(richest, sim.treasuries[faction])
	check(poorest > 0 and richest < 100000000, "treasuries stay between %.1f M and %.1f M" % [poorest / 1.0e6, richest / 1.0e6])


func _check_shortage() -> void:
	var sim := GalaxySim.new_game({seed = 6})
	for i in 720:
		sim.advance(10.0)
	var before := _average_fill(sim, &"food")
	for ship: ShipState in sim.ships.values().duplicate():
		if ship.def().role == &"freighter" and ship.owner != &"player":
			sim.report_destroyed(ship.id)
	# Hold the replacements back for an hour: this is about the shortage, not about fast shipyards.
	var orders_ := sim.rebuilds.duplicate()
	sim.rebuilds.clear()
	for i in 360:
		sim.advance(10.0)
	var after := _average_fill(sim, &"food")
	print("  food on the shelves of its users: %.0f %%, an hour after losing all freighters %.0f %%, %d ships on order" % [before * 100, after * 100, orders_.size()])
	sim.rebuilds.append_array(orders_)
	check(after < before * 0.7, "without freighters there is a real shortage")
	for i in 360 * 8:
		sim.advance(10.0)
	var freighters := 0
	for ship: ShipState in sim.ships.values():
		if ship.def().role == &"freighter":
			freighters += 1
	print("  9 h later: %.0f %%, %d freighters, %d on order" % [_average_fill(sim, &"food") * 100, freighters, sim.rebuilds.size()])
	check(_average_fill(sim, &"food") > after and freighters > 60, "and the shipyards bring the trade back")
