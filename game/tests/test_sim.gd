extends "res://tests/test_sim_base.gd"
## Galaxy simulation: the generated galaxy, markets, saving. No 3D world. Exit code 0 = pass.
## The other test_sim_*.gd scripts cover orders, missions, the long-run economy and performance.


func run() -> void:
	var sim := GalaxySim.new_game({seed = 5})
	_check_galaxy(sim)
	_check_market(sim)
	_check_saving(sim)
	_check_step_sizes()
	_check_migration()


func _check_galaxy(sim: GalaxySim) -> void:
	check(sim.player_ship() != null and sim.sectors.size() >= 12 and sim.stations.size() >= 60 and sim.ships.size() >= 400,
		"a new game has %d sectors, %d stations, %d ships" % [sim.sectors.size(), sim.stations.size(), sim.ships.size()])
	var reachable := true
	for a: int in sim.sectors:
		for b: int in sim.sectors:
			var route := sim.find_route(a, b)
			reachable = reachable and not route.is_empty() and route[0] == a and route[-1] == b and route.size() == sim.jumps(a, b) + 1
	check(reachable, "every sector can be reached from every other")
	var names: Array = sim.sectors.values().map(func(s: SectorState) -> String: return s.name)
	check("Cinder Reach" in names and "Halden's Ring" in names and "The Shoals" in names, "the three founding sectors are still there")
	var hub := sim.stations_in_sector(home(sim))[0]
	check(hub.name == "Lantern Station" and hub.pos == Vector3(-280, 60, -760) and sim.player_ship().pos == Vector3.ZERO,
		"Lantern Station lies next to the start")
	var made := {}
	var mined := {}
	for station: StationState in sim.stations.values():
		if station.owner != &"red_wake":
			made.merge(station.def().produces)
	for sector: SectorState in sim.sectors.values():
		for field in sector.resources:
			mined[field.ware] = true
	var missing := []
	for station: StationState in sim.stations.values():
		for ware: StringName in station.def().consumes:
			if station.owner != &"red_wake" and not made.has(ware) and not mined.has(ware):
				missing.append(ware)
	check(missing.is_empty(), "every ware somebody needs is made or mined somewhere")
	var crowded := 0
	for a: StationState in sim.stations.values():
		for b: StationState in sim.stations_in_sector(a.sector_id):
			if a.id < b.id and a.pos.distance_to(b.pos) < 3000.0:
				crowded += 1
	check(crowded == 0, "stations keep their distance")
	for sector: SectorState in sim.sectors.values():
		for key: String in ["seed", "sun_color", "planet", "planet_palette", "nebula", "belt_density"]:
			if not sector.look.has(key):
				check(false, "%s has a look (%s)" % [sector.name, key])
	check(GalaxySim.new_game({seed = 5}).to_dict() == sim.to_dict(), "the same seed gives the same galaxy")
	check(GalaxySim.new_game({seed = 6}).stations.values()[20].pos != sim.stations.values()[20].pos, "another seed gives another one")


func _check_market(sim: GalaxySim) -> void:
	var hub := sim.stations_in_sector(home(sim))[0]
	var id := sim.player_ship_id
	check(not sim.buy(id, &"food", 1).is_empty(), "trading needs docking")
	sim.report_docked(id, hub.id)
	var before := sim.credits
	var price := hub.price(&"food")
	check(sim.buy(id, &"food", 10) == "" and sim.credits == before - price * 10, "buying costs credits")
	check(sim.sell(id, &"food", 10) == "" and sim.player_ship().cargo.is_empty(), "selling empties the hold")
	check(sim.credits == before, "buying and selling back earns nothing")
	check(sim.report_collected(id, &"ore", 5000) == 7 and sim.player_ship().cargo_free() < 8.0, "loose ore fills the hold and no more")
	sim.player_ship().cargo.clear()
	hub.stock[&"food"] = 0.0
	check(hub.price(&"food") > price, "scarcity raises the price")
	hub.stock[&"food"] = hub.capacity[&"food"] * 0.5
	check(hub.bulk_price(&"food", 4000, true) > hub.price(&"food") and hub.bulk_price(&"food", 4000, false) < hub.price(&"food"),
		"a big load moves the price while it is traded")
	var freighter := company_ship(sim, &"drover", hub)
	sim.credits = 10000000
	before = sim.credits
	sim.buy(freighter.id, &"food", 3000)
	sim.sell(freighter.id, &"food", 3000)
	check(sim.credits <= before, "big loads cannot milk one station")
	sim.sell_ship(freighter.id)
	sim.remove_ship(freighter)
	sim.credits = 25000
	var totals := sim.ledger_totals(3600.0)
	check(totals.net == totals.income - totals.expense and totals.by_category.has(&"trade"), "the ledger adds up")
	var trades := sim.best_trades({limit = 5})
	check(trades.size() == 5 and trades[0].per_hour >= trades[4].per_hour and trades[0].profit > 0, "best trades are found and sorted")
	var span := sim.price_range(&"food")
	check(span.min <= span.avg and span.avg <= span.max and sim.stations.has(span.cheapest) and sim.stations.has(span.dearest),
		"price range across the known galaxy")
	var info := sim.faction_info(&"meridian")
	check(info.stations > 10 and info.ships > 50 and &"red_wake" in info.enemies, "faction summary")


func _check_saving(sim: GalaxySim) -> void:
	for i in 400:
		sim.advance(6.0)
	for station: StationState in sim.stations.values():
		for ware: StringName in station.stock:
			if station.stock[ware] < 0.0 or station.stock[ware] > station.capacity[ware] + 0.01:
				check(false, "stock of %s stays within limits" % ware)
	var data := bytes_to_var(var_to_bytes(sim.to_dict())) as Dictionary
	var copy := GalaxySim.from_dict(data)
	check(copy != null and copy.to_dict() == sim.to_dict(), "saving and loading changes nothing")
	for i in 6000:
		sim.advance(1.0 / 60.0)
		copy.advance(1.0 / 60.0)
	for i in 120:
		sim.advance(5.0)
		copy.advance(5.0)
	check(copy.to_dict() == sim.to_dict(), "a loaded game has the same future")
	Game.sim = sim
	check(Game.save_game("unit test") == "" and Game.load_game("unit test") == "" and Game.sim != sim, "save slot works")
	check(Game.list_saves().any(func(h: Dictionary) -> bool: return h.slot == "unit test"), "save is listed")
	Game.delete_save("unit test")
	Game.sim = null


## Every periodic job has to run at its own pace, whatever the caller's step is.
func _check_step_sizes() -> void:
	for step: float in [1.0 / 60.0, 0.1, 0.25, 0.4, 0.5, 1.0, 1.7, 5.0, 30.0]:
		var sim := GalaxySim.new_game({seed = 5})
		var counts := {}
		var last := sim._due.duplicate()
		while sim.time < (150.0 if step < 0.1 else 700.0):
			sim.advance(step)
			for job: StringName in sim._due:
				if sim._due[job] != last.get(job):
					counts[job] = int(counts.get(job, 0)) + 1
			last = sim._due.duplicate()
		var late := []
		for job: Array in GalaxySim.SLOW_JOBS:
			# A job more frequent than the step can only be counted once per step; beyond that allow for being late.
			var expected: float = sim.time / maxf(maxf(job[1], step), 1.0 / 60.0)
			if int(counts.get(job[0], 0)) < floorf(expected * 0.6) or (sim._due.get(job[0], 0.0) as float) + 3.0 < sim.time:
				late.append("%s %d of %.0f" % [job[0], counts.get(job[0], 0), expected])
		check(late.is_empty(), "periodic jobs keep their pace with steps of %.3f s %s" % [step, late])
	var sim := GalaxySim.new_game({seed = 5})
	for i in 700:
		sim.advance(2.0)
	var history := sim.price_history(&"food")
	check(history.size() >= 5 and history.size() <= 6 and history[0] > 0, "the price history grows by one value every five minutes")
	for i in 19 * 400:
		SimTrade.log_next_price(sim)
	check(sim.price_history(&"food").size() == GalaxySim.PRICES_KEPT
		and GalaxySim.from_dict(sim.to_dict()).price_history(&"food") == sim.price_history(&"food"), "it is bounded and saved")


## A save written by the first foundation version (three sectors, version 1).
func _check_migration() -> void:
	var old := {version = 1, seed_value = 1, time = 100.0, credits = 7000, player_ship_id = 10, reputation = {&"meridian": 0.2},
		missions = [], next_id = 12, rng_state = 5,
		sectors = [{id = 1, name = "Cinder Reach", map_pos = Vector2.ZERO, radius = 30000.0, owner = &"meridian", security = 0.8,
			gates = [], resources = [], look = {seed = 11}}],
		stations = [{id = 4, name = "Lantern Station", type = &"trade_hub", sector_id = 1, pos = Vector3(-280, 60, -760), rot = Vector3.ZERO,
			owner = &"meridian", credits = 1000000, stock = {&"food": 800.0}, capacity = {&"food": 2000.0}}],
		ships = [{id = 10, name = "Marlin", ship_class = &"marlin", owner = &"player", pilot_name = "", sector_id = 1, pos = Vector3.ZERO,
			vel = Vector3.ZERO, rot = Quaternion.IDENTITY, docked_at = -1, hull = 1.0, shield = 1.0, cargo = {}, orders = [], task = {kind = &"idle"}},
			{id = 11, name = "Mule 11", ship_class = &"mule", owner = &"meridian", pilot_name = "", sector_id = 1, pos = Vector3.ZERO,
			vel = Vector3.ZERO, rot = Quaternion.IDENTITY, docked_at = -1, hull = 1.0, shield = 1.0, cargo = {}, orders = [{type = &"auto_trade"}], task = {kind = &"idle"}}]}
	var before := old.duplicate(true)
	var sim := GalaxySim.from_dict(old)
	check(sim != null and sim.credits == 7000 and sim.is_hostile(&"red_wake", &"meridian"), "a version 1 save is migrated")
	check(old == before, "migration leaves the loaded data alone")
	if sim != null:
		for i in 100:
			sim.advance(5.0)
		check(sim.time > 500.0, "and runs on")
	check(GalaxySim.from_dict({version = 99}) == null and GalaxySim.from_dict({}) == null, "unknown versions are refused")
