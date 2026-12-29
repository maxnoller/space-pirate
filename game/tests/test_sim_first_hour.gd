extends "res://tests/test_sim_base.gd"
## Proves the income numbers of docs/game-design.md: what a company freighter earns, and how long a scripted
## newcomer (trading, errands, a few pirates, no reloading) needs for their first 100,000 Cr.

const FIGHT_TIME := 75.0  # seconds a player needs for one pirate, once there


func run() -> void:
	_check_freighters()
	var minutes: Array[float] = []
	for seed_ in [1, 2, 3]:
		minutes.append(_play(seed_))
	minutes.sort()
	check(minutes[0] > 25.0 and minutes[1] > 35.0 and minutes[2] < 90.0, "first 100,000 Cr after about an hour (%s min)" % [minutes.map(roundi)])


func _check_freighters() -> void:
	var sim := GalaxySim.new_game({seed = 5})
	for i in 360:
		sim.advance(10.0)
	var fleet: Array[ShipState] = []
	for i in 4:
		var ship := company_ship(sim, &"mule", station_of_type(sim, &"shipyard"))
		sim.set_orders(ship.id, orders([{type = &"auto_trade", max_jumps = 3}]))
		fleet.append(ship)
	sim.credits = 3000000
	for i in 1080:
		sim.advance(10.0)
	var profit := 0
	var trips := 0
	var biggest := 0
	for ship in fleet:
		profit += ship.profit
		for entry in ship.history:
			if entry.kind == &"sell":
				biggest = maxi(biggest, entry.amount * entry.price)
		trips += ship.trips
		print("  %s: %d Cr/h, %d trips, biggest recent sale %d Cr" % [ship.name, ship.profit / 3, ship.trips, biggest])
	var per_trip := float(profit) / trips
	var length := 3.0 * 60.0 * fleet.size() / trips
	var per_hour := profit / 3.0 / fleet.size()
	check(per_hour > 35000.0 and per_hour < 120000.0, "a Mule earns %d Cr per hour" % per_hour)
	check(per_trip > 2500.0 and per_trip < 8000.0, "a Mule earns %d Cr per round trip" % per_trip)
	check(length > 2.8 and length < 8.0, "a round trip takes %.1f min" % length)


## Minutes until the pilot owns 100,000 Cr more than at the start.
func _play(seed_: int) -> float:
	var sim := GalaxySim.new_game({seed = seed_})
	var start := sim.credits
	while sim.credits < start + 100000 and sim.time < 3.0 * 3600.0:
		sim.advance(1.0)
		for m: Dictionary in sim.missions.duplicate():
			if m.state == &"offered" and m.type in [&"courier", &"deliver", &"bounty"] and _active(sim).size() < 2:
				sim.accept_mission(m.id)
		var next := _next_job(sim)
		if next.is_empty():
			_trade(sim)
		elif next.type == &"deliver":
			_deliver(sim, next)
		elif sim.mission_target(next.id).ship >= 0:
			_hunt(sim, next)
		elif sim.mission_target(next.id).station >= 0:
			_go(sim, sim.mission_target(next.id).station)
	var by := sim.ledger_totals(10800.0)
	print("  seed %d: %d min, %s" % [seed_, sim.time / 60.0, by.by_category])
	return sim.time / 60.0


## This pilot is careful: whoever shoots at them is outrun.
func wait_for(sim: GalaxySim, limit: float, done: Callable, step := 0.5) -> bool:
	return super(sim, limit, func() -> bool:
		sim.player_ship().hull = 1.0
		sim.player_ship().shield = 1.0
		return done.call(), step)


func _active(sim: GalaxySim) -> Array[Dictionary]:
	return sim.missions.filter(func(m: Dictionary) -> bool: return m.state == &"active" and m.type != &"story")


func _next_job(sim: GalaxySim) -> Dictionary:
	for m in sim.missions:
		if m.state == &"active" and m.type == &"story" and m.step in [&"dock", &"fight"]:
			return m
	var active := _active(sim)
	return active[0] if not active.is_empty() else {}


## Flies there on autopilot and spends 40 seconds in the station menus.
func _go(sim: GalaxySim, station_id: int) -> void:
	var id := sim.player_ship_id
	if sim.player_ship().docked_at == station_id:
		return
	sim.set_orders(id, orders([{type = &"dock", station = station_id}]))
	wait_for(sim, 900.0, func() -> bool: return sim.player_ship().docked_at == station_id or sim.player_ship().orders.is_empty(), 1.0)
	sim.set_orders(id, orders([]))
	wait_for(sim, 40.0, func() -> bool: return false, 1.0)


func _trade(sim: GalaxySim) -> void:
	var trades := sim.best_trades({limit = 1})
	if trades.is_empty():
		sim.advance(20.0)
		return
	_go(sim, trades[0].from)
	var amount := mini(trades[0].amount, sim.stations[trades[0].from].units(trades[0].ware))
	if sim.buy(sim.player_ship_id, trades[0].ware, amount) == "":
		_go(sim, trades[0].to)
		_sell(sim, trades[0].ware)


func _sell(sim: GalaxySim, ware: StringName) -> void:
	var ship := sim.player_ship()
	if ship.is_docked() and ship.cargo.has(ware):
		if sim.sell(ship.id, ware, ship.cargo[ware]) != "":
			sim.jettison(ship.id, ware, ship.cargo[ware])


func _deliver(sim: GalaxySim, m: Dictionary) -> void:
	var trades := sim.best_trades({limit = 60, max_jumps = 6, ware = m.ware})
	var source := -1
	for station: StationState in sim.sellers_of(m.ware):
		if sim.sectors[station.sector_id].known and sim.can_dock(sim.player_ship_id, station.id) == "" and station.units(m.ware) >= int(m.goal) \
				and station.id != m.station:
			source = station.id
			break
	if source < 0 and trades.is_empty():
		sim.abandon_mission(m.id)
		return
	_go(sim, source if source >= 0 else trades[0].from)
	if sim.buy(sim.player_ship_id, m.ware, int(m.goal)) != "":
		sim.abandon_mission(m.id)
		return
	_go(sim, m.station)
	_sell(sim, m.ware)
	if m.state == &"active":
		sim.abandon_mission(m.id)


func _hunt(sim: GalaxySim, m: Dictionary) -> void:
	var target: ShipState = sim.ships.get(m.ship)
	if target == null:
		return
	var id := sim.player_ship_id
	sim.set_orders(id, orders([{type = &"move", sector = target.sector_id, pos = target.pos}]))
	wait_for(sim, 200.0, func() -> bool: return sim.player_ship().orders.is_empty(), 1.0)
	sim.set_orders(id, orders([]))
	if sim.ships.has(m.ship) and target.sector_id == sim.player_ship().sector_id and not target.is_docked():
		wait_for(sim, FIGHT_TIME, func() -> bool: return false, 1.0)
		if not sim.ships.has(m.ship):
			return
		sim.report_destroyed(m.ship, id)
