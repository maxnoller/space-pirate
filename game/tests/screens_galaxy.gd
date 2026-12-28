extends RefCounted
## A galaxy of the size the game aims for (12 sectors, 60 stations, 400 ships), built only with
## GalaxySim's public methods. Used by test_screens.gd, so the tests do not depend on what the
## galaxy generator currently makes.

const NAMES := ["Asher Deep", "Corvane", "Pale Harbour", "Vessel's Rest", "Tidewell", "Ombra", "Ninth Lantern", "Kesh Verge", "Marrow Gap"]


static func grow(sim: GalaxySim) -> GalaxySim:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var owners: Array[StringName] = [&"meridian", &"free_haulers", &"free_haulers", &"red_wake"]
	var last: SectorState = sim.sectors.values()[0]
	for i in 12 - sim.sectors.size():
		var s := SectorState.new()
		s.name = NAMES[i]
		s.map_pos = Vector2(-1.1 + (i % 3) * -1.05, 0.9 - floorf(i / 3.0) * 1.05) + Vector2(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15))
		s.owner = owners[i % 4]
		s.security = [0.9, 0.6, 0.3, 0.05][i % 4]
		sim.add_sector(s)
		s.resources.append({ware = [&"ore", &"ice"][i % 2], pos = Vector3(rng.randf_range(-15000, 15000), 0, rng.randf_range(-15000, 15000)), radius = 5000.0, amount = 1.0e6})
		var a := rng.randf() * TAU
		s.gates.append({to = last.id, pos = Vector3(cos(a), 0, sin(a)) * 20000.0})
		last.gates.append({to = s.id, pos = Vector3(-cos(a), 0, -sin(a)) * 21000.0})
		if i % 3 == 2:
			last = s
	var types := [&"solar_plant", &"refinery", &"farm", &"factory", &"shipyard", &"trade_hub"]
	var sectors := sim.sectors.values()
	for i in 60 - sim.stations.size():
		var s: SectorState = sectors[i % sectors.size()]
		var type: StringName = types[i % types.size()]
		var a := rng.randf() * TAU
		sim.add_station(type, "%s %d" % [["Bright Array", "Smelting", "Greens", "Works", "Drydock", "Exchange"][i % 6], i + 1], s.id,
			Vector3(cos(a), 0, sin(a)) * rng.randf_range(5000, 22000), s.owner)
	var classes := [&"mule", &"mule", &"burrow", &"jackal", &"warden"]
	while sim.ships.size() < 400:
		var s: SectorState = sectors[rng.randi() % sectors.size()]
		var ship := sim.add_ship(classes[rng.randi() % classes.size()], s.id, _spot(rng, 24000), s.owner)
		ship.vel = _spot(rng, 1500)
	return sim


static func _spot(rng: RandomNumberGenerator, reach: float) -> Vector3:
	return Vector3(rng.randf_range(-reach, reach), 0, rng.randf_range(-reach, reach)).limit_length(reach)
