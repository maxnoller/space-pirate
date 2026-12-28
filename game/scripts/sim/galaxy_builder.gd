class_name GalaxyBuilder
extends RefCounted
## Fills a new GalaxySim with sectors, stations, factions and ships.


static func build(sim: GalaxySim) -> void:
	sim.reputation = {&"meridian": 0.0, &"free_haulers": 0.1, &"red_wake": -1.0}
	var home := _sector(sim, "Cinder Reach", Vector2(0, 0), &"meridian", 0.8, 11)
	var ring := _sector(sim, "Halden's Ring", Vector2(1, 0.35), &"free_haulers", 0.5, 23)
	var deep := _sector(sim, "The Shoals", Vector2(0.55, -0.9), &"red_wake", 0.05, 37)
	_link(home, Vector3(14000, 0, -9000), ring, Vector3(-15000, 500, 2000))
	_link(home, Vector3(-9000, -1200, 13000), deep, Vector3(3000, 0, -14000))
	_link(ring, Vector3(6000, -800, 14000), deep, Vector3(-13000, 900, -3000))
	home.resources.append({ware = &"ore", pos = Vector3(600, -150, -2800), radius = 4000.0, amount = 1.0e6})
	ring.resources.append({ware = &"ice", pos = Vector3(4000, 0, 5000), radius = 5000.0, amount = 1.0e6})
	deep.resources.append({ware = &"ore", pos = Vector3(-2000, 0, 2000), radius = 6000.0, amount = 3.0e6})

	var hub := sim.add_station(&"trade_hub", "Lantern Station", home.id, Vector3(-280, 60, -760), &"meridian")
	for ware: StringName in GameData.WARES:
		hub.capacity[ware] = 2000.0
		hub.stock[ware] = 800.0
	sim.add_station(&"refinery", "Cinder Smelting", home.id, Vector3(7200, -400, -5200), &"meridian")
	sim.add_station(&"solar_plant", "Bright Array", home.id, Vector3(-6500, 900, 3800), &"meridian")
	sim.add_station(&"farm", "Halden Greens", ring.id, Vector3(1500, 200, -2500), &"free_haulers")
	sim.add_station(&"factory", "Ringworks", ring.id, Vector3(-5200, 0, 5600), &"free_haulers")
	sim.add_station(&"shipyard", "Drydock Nine", ring.id, Vector3(7800, -600, -4200), &"free_haulers")

	var player := sim.add_ship(&"marlin", home.id, Vector3.ZERO, &"player", "Marlin")
	sim.player_ship_id = player.id
	for i in 6:
		var sector: SectorState = [home, ring][i % 2]
		var ship := sim.add_ship(&"mule", sector.id, Vector3(sim.rng.randf_range(-6000, 6000), sim.rng.randf_range(-500, 500),
			sim.rng.randf_range(-6000, 6000)), &"free_haulers" if i % 3 else &"meridian")
		ship.orders.append({type = &"auto_trade"})
	for i in 3:
		sim.add_ship(&"jackal", deep.id, Vector3(i * 300.0, 0, 2000), &"red_wake").orders.append({type = &"raid"})


static func _sector(sim: GalaxySim, name: String, map_pos: Vector2, owner: StringName, security: float, look_seed: int) -> SectorState:
	var s := SectorState.new()
	s.name = name
	s.map_pos = map_pos
	s.owner = owner
	s.security = security
	s.look = {seed = look_seed}
	return sim.add_sector(s)


static func _link(a: SectorState, a_pos: Vector3, b: SectorState, b_pos: Vector3) -> void:
	a.gates.append({to = b.id, pos = a_pos})
	b.gates.append({to = a.id, pos = b_pos})
