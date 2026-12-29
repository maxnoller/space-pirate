class_name GalaxyBuilder
extends RefCounted
## Fills a new GalaxySim with sectors, stations, factions and ships. The map of the galaxy (who lives
## where, what is made where) is written by hand so that the production chains connect; the seed decides
## positions, names, stocks and the ships.

## The first sector is the player's home. look: [sun colour, planet palette or &"", nebula, belt density]
const SECTORS := [
	{id = &"reach", name = "Cinder Reach", map = Vector2(0, 0), owner = &"meridian", security = 0.8,
		look = [Color(1.0, 0.93, 0.82), &"ocean", &"ember", 0.7], ores = [[&"ore", 1.0], [&"silicates", 0.5]],
		stations = [&"chip_plant", &"habitat", &"wafer_mill"]},
	{id = &"ring", name = "Halden's Ring", map = Vector2(1, 0.35), owner = &"free_haulers", security = 0.5,
		look = [Color(1.0, 0.85, 0.65), &"ringed_gas", &"jade", 0.8], ores = [[&"ice", 1.0], [&"silicates", 0.6]],
		stations = [&"habitat", &"wafer_mill"]},
	{id = &"shoals", name = "The Shoals", map = Vector2(0.55, -0.9), owner = &"red_wake", security = 0.05,
		look = [Color(1.0, 0.55, 0.4), &"", &"rust", 1.0], ores = [[&"ore", 3.0], [&"salvage", 1.0]],
		stations = [&"pirate_den", &"breaker_yard", &"solar_plant"]},
	{id = &"court", name = "Aurum Court", map = Vector2(-1, 0.2), owner = &"meridian", security = 0.95,
		look = [Color(1.0, 0.96, 0.88), &"terran", &"gold", 0.2], ores = [[&"ore", 0.8]],
		stations = [&"trade_hub", &"shipyard", &"habitat", &"habitat", &"garrison", &"drive_works", &"med_lab"]},
	{id = &"tallow", name = "Tallow Deep", map = Vector2(-0.9, -0.8), owner = &"meridian", security = 0.7,
		look = [Color(0.8, 0.9, 1.0), &"gas", &"amber", 0.5], ores = [[&"gas", 1.5], [&"ore", 1.0]],
		stations = [&"gas_works", &"gas_works", &"refinery", &"solar_plant", &"arsenal"]},
	{id = &"orchard", name = "Pale Orchard", map = Vector2(-0.1, 1.0), owner = &"meridian", security = 0.75,
		look = [Color(1.0, 0.98, 0.95), &"ice", &"pearl", 0.4], ores = [[&"ice", 1.5]],
		stations = [&"farm", &"farm", &"habitat", &"med_lab", &"atelier", &"solar_plant"]},
	{id = &"thornwell", name = "Thornwell", map = Vector2(-1.9, -0.3), owner = &"meridian", security = 0.45,
		look = [Color(1.0, 0.7, 0.45), &"desert", &"violet", 0.8], ores = [[&"ore", 1.5], [&"silicates", 1.0]],
		stations = [&"refinery", &"wafer_mill", &"factory", &"garrison"]},
	{id = &"tether", name = "Long Tether", map = Vector2(1.9, -0.1), owner = &"free_haulers", security = 0.4,
		look = [Color(0.75, 0.85, 1.0), &"", &"cobalt", 0.6], ores = [[&"ore", 1.0], [&"gas", 1.0]],
		stations = [&"trade_hub", &"refinery", &"gas_works", &"solar_plant"]},
	{id = &"ledger", name = "Open Ledger", map = Vector2(1.3, 1.3), owner = &"free_haulers", security = 0.6,
		look = [Color(1.0, 0.9, 0.7), &"terran", &"teal", 0.3], ores = [[&"ice", 1.0], [&"silicates", 0.8]],
		stations = [&"trade_hub", &"shipyard", &"habitat", &"atelier", &"farm", &"chip_plant", &"garrison"]},
	{id = &"vanta", name = "Vantablack", map = Vector2(1.5, -1.2), owner = &"red_wake", security = 0.0,
		look = [Color(0.6, 0.5, 0.75), &"", &"void", 0.9], ores = [[&"salvage", 1.5], [&"ice", 1.0]],
		stations = [&"pirate_den", &"still", &"breaker_yard", &"farm", &"solar_plant"]},
	{id = &"meadow", name = "Glass Meadow", map = Vector2(0.4, 2.0), owner = &"halcyon", security = 0.9,
		look = [Color(0.9, 0.96, 1.0), &"ocean", &"azure", 0.2], ores = [[&"silicates", 1.0]],
		stations = [&"trade_hub", &"shipyard", &"habitat", &"habitat", &"chip_plant", &"drive_works", &"garrison"]},
	{id = &"choir", name = "Choirlight", map = Vector2(-0.7, 1.9), owner = &"halcyon", security = 0.75,
		look = [Color(0.7, 0.85, 1.0), &"ringed_gas", &"aurora", 0.5], ores = [[&"silicates", 1.2], [&"ore", 1.0], [&"ice", 0.8]],
		stations = [&"wafer_mill", &"solar_plant", &"farm", &"med_lab", &"atelier", &"factory", &"refinery"]},
	{id = &"span", name = "Sorrow's Span", map = Vector2(2.2, 1.5), owner = &"halcyon", security = 0.3, border = true,
		look = [Color(1.0, 0.6, 0.55), &"lava", &"crimson", 0.9], ores = [[&"ore", 1.5], [&"gas", 1.0], [&"silicates", 1.0]],
		stations = [&"refinery", &"gas_works", &"wafer_mill", &"garrison"]},
	{id = &"sabbath", name = "Iron Sabbath", map = Vector2(2.9, 0.5), owner = &"korrin", security = 0.85,
		look = [Color(1.0, 0.75, 0.55), &"desert", &"iron", 0.4], ores = [[&"ore", 1.5], [&"silicates", 0.8]],
		stations = [&"trade_hub", &"shipyard", &"habitat", &"habitat", &"garrison", &"arsenal", &"factory"]},
	{id = &"anvil", name = "Anvil Drift", map = Vector2(2.6, -0.9), owner = &"korrin", security = 0.6,
		look = [Color(1.0, 0.65, 0.4), &"lava", &"ash", 1.0], ores = [[&"ore", 2.0], [&"ice", 1.0]],
		stations = [&"refinery", &"refinery", &"solar_plant", &"arsenal", &"factory", &"farm"]},
	{id = &"ember", name = "Low Ember", map = Vector2(3.7, -0.3), owner = &"korrin", security = 0.55,
		look = [Color(1.0, 0.5, 0.3), &"gas", &"magenta", 0.5], ores = [[&"gas", 1.5], [&"ice", 1.0], [&"silicates", 1.0]],
		stations = [&"farm", &"solar_plant", &"drive_works", &"med_lab", &"gas_works", &"wafer_mill"]},
]

const LINKS := [[&"reach", &"court"], [&"reach", &"orchard"], [&"ring", &"ledger"], [&"ring", &"tether"], [&"shoals", &"vanta"],
	[&"court", &"tallow"], [&"court", &"thornwell"], [&"thornwell", &"tallow"], [&"orchard", &"choir"], [&"choir", &"meadow"],
	[&"meadow", &"ledger"], [&"ledger", &"span"], [&"meadow", &"span"], [&"span", &"sabbath"], [&"tether", &"anvil"],
	[&"anvil", &"sabbath"], [&"anvil", &"ember"], [&"sabbath", &"ember"], [&"tether", &"vanta"], [&"tallow", &"shoals"]]

## Ships per faction: class -> count. What they do follows from the class.
const FLEETS := {
	&"meridian": {&"tern": 14, &"mule": 30, &"drover": 5, &"burrow": 14, &"quarry": 3, &"kestrel": 14, &"marlin": 8, &"warden": 12, &"bastion": 2},
	&"free_haulers": {&"tern": 17, &"mule": 32, &"drover": 5, &"burrow": 11, &"quarry": 2, &"kestrel": 9, &"warden": 9},
	&"halcyon": {&"tern": 11, &"mule": 22, &"drover": 4, &"burrow": 11, &"quarry": 2, &"kestrel": 14, &"marlin": 4, &"warden": 10, &"bastion": 3},
	&"korrin": {&"tern": 10, &"mule": 22, &"drover": 4, &"burrow": 12, &"quarry": 4, &"kestrel": 16, &"warden": 12, &"bastion": 3},
	&"red_wake": {&"jackal": 40, &"reaver": 16, &"mule": 4, &"burrow": 6},
}

const STATION_WORDS := ["Bright", "Hollow", "Tarn", "Marrow", "Kindle", "Ferrow", "Osprey", "Quiet", "Saffron", "Tidewell", "Umber",
	"Verity", "Winter", "Yarrow", "Zenith", "Alder", "Basalt", "Copper", "Dunmore", "Eider", "Fallow", "Gannet", "Harrow", "Isolde",
	"Jasper", "Kelp", "Linden", "Mistral", "Nettle", "Opal", "Pewter", "Quarrel", "Russet", "Sable", "Thistle", "Ursa", "Vesper",
	"Willow", "Amity", "Brindle", "Cormorant", "Drift", "Everard", "Fathom", "Gravel", "Heron", "Indigo", "Juniper", "Knoll", "Lantana",
	"Meridian", "Novak", "Onyx", "Plover", "Rook", "Sorrel", "Tamarisk", "Ulmer", "Vigil", "Wessex"]

const STATION_NOUNS := {&"solar_plant": "Array", &"refinery": "Smelting", &"farm": "Greens", &"factory": "Works", &"shipyard": "Drydock",
	&"trade_hub": "Exchange", &"wafer_mill": "Mill", &"gas_works": "Gasworks", &"chip_plant": "Foundry", &"med_lab": "Clinic",
	&"arsenal": "Arsenal", &"drive_works": "Drives", &"atelier": "Atelier", &"habitat": "Landing", &"garrison": "Bastion",
	&"breaker_yard": "Breakers", &"still": "Still", &"pirate_den": "Den"}


static func build(sim: GalaxySim) -> void:
	SimFactions.set_up(sim)
	var by_key: Dictionary[StringName, SectorState] = {}
	for def: Dictionary in SECTORS:
		by_key[def.id] = _sector(sim, def)
	var home := by_key[&"reach"]
	var ring := by_key[&"ring"]
	var deep := by_key[&"shoals"]
	_link(home, Vector3(14000, 0, -9000), ring, Vector3(-15000, 500, 2000))
	_link(home, Vector3(-9000, -1200, 13000), deep, Vector3(3000, 0, -14000))
	_link(ring, Vector3(6000, -800, 14000), deep, Vector3(-13000, 900, -3000))
	for pair: Array in LINKS:
		var a := by_key[pair[0]]
		var b := by_key[pair[1]]
		_link(a, _gate_spot(sim, a, b), b, _gate_spot(sim, b, a))

	# The stations the first hours are played around stay where they are, whatever the seed.
	home.resources.append(_field(&"ore", Vector3(600, -150, -2800), 4000.0, 1.0e6))
	sim.add_station(&"trade_hub", "Lantern Station", home.id, Vector3(-280, 60, -760), &"meridian")
	sim.add_station(&"refinery", "Cinder Smelting", home.id, Vector3(7200, -400, -5200), &"meridian")
	sim.add_station(&"solar_plant", "Bright Array", home.id, Vector3(-6500, 900, 3800), &"meridian")
	sim.add_station(&"farm", "Halden Greens", ring.id, Vector3(1500, 200, -2500), &"free_haulers")
	sim.add_station(&"factory", "Ringworks", ring.id, Vector3(-5200, 0, 5600), &"free_haulers")
	sim.add_station(&"shipyard", "Drydock Nine", ring.id, Vector3(7800, -600, -4200), &"free_haulers")
	for def: Dictionary in SECTORS:
		var sector := by_key[def.id]
		for type: StringName in def.stations:
			sim.add_station(type, station_name(sim, type), sector.id, free_spot(sim, sector), sector.owner)
		for entry: Array in def.ores:
			if def.id != &"reach" or entry[0] != &"ore":
				sector.resources.append(_field(entry[0], free_spot(sim, sector, 4000.0), sim.rng.randf_range(3500.0, 6000.0), 1.0e6 * float(entry[1])))

	var player := sim.add_ship(&"marlin", home.id, Vector3.ZERO, &"player", "Marlin")
	sim.player_ship_id = player.id
	sim.last_station_id = sim.stations_in_sector(home.id)[0].id
	for sector: SectorState in [home, ring, by_key[&"court"], by_key[&"orchard"]]:
		sector.known = true
	for faction: StringName in FLEETS:
		_fleet(sim, faction)
	for i in 6:
		SimFactions.update(sim)


static func _sector(sim: GalaxySim, def: Dictionary) -> SectorState:
	var s := SectorState.new()
	s.name = def.name
	s.map_pos = def.map
	s.owner = def.owner
	s.security = def.security
	s.core = not def.has("border")
	var look: Array = def.look
	s.look = {seed = 11 if def.id == &"reach" else sim.rng.randi() % 100000, sun_color = look[0], planet = look[1] != &"",
		planet_palette = look[1], nebula = look[2], belt_density = look[3]}
	return sim.add_sector(s)


static func _link(a: SectorState, a_pos: Vector3, b: SectorState, b_pos: Vector3) -> void:
	a.gates.append({to = b.id, pos = a_pos})
	b.gates.append({to = a.id, pos = b_pos})


static func _field(ware: StringName, pos: Vector3, radius: float, amount: float) -> Dictionary:
	return {ware = ware, pos = pos, radius = radius, amount = amount, max = amount}


## Gates lie roughly in the direction of the sector they lead to, map up = -Z.
static func _gate_spot(sim: GalaxySim, from: SectorState, to: SectorState) -> Vector3:
	var way := to.map_pos - from.map_pos
	var angle := atan2(-way.y, way.x)
	for i in 30:
		var turned := angle + sim.rng.randf_range(-0.2, 0.2) * (1.0 + i * 0.2)
		var pos := Vector3(cos(turned), 0.0, sin(turned)) * sim.rng.randf_range(14000.0, 19000.0)
		pos.y = sim.rng.randf_range(-1200.0, 1200.0)
		if from.gates.all(func(g: Dictionary) -> bool: return pos.distance_to(g.pos) > 6000.0) or i == 29:
			return pos
	return Vector3.ZERO


## A place in the sector with room around it: away from stations, gates and the start point.
static func free_spot(sim: GalaxySim, sector: SectorState, spacing := 5200.0) -> Vector3:
	var pos := Vector3.ZERO
	for i in 80:
		var angle := sim.rng.randf() * TAU
		pos = Vector3(cos(angle), 0.0, sin(angle)) * sqrt(sim.rng.randf_range(0.02, 1.0)) * (13000.0 + i * 80.0)
		pos.y = sim.rng.randf_range(-1200.0, 1200.0)
		var free := pos.length() > 3500.0
		for station: StationState in sim._sector_stations.get(sector.id, []):
			free = free and station.pos.distance_to(pos) > spacing
		for gate in sector.gates:
			free = free and (gate.pos as Vector3).distance_to(pos) > 4000.0
		if free:
			break
	return pos


static func station_name(sim: GalaxySim, type: StringName) -> String:
	var used := {}
	for station in sim._station_ring:
		used[station.name] = true
		used[station.name.get_slice(" ", 0)] = true
	var start := sim.rng.randi() % STATION_WORDS.size()
	for i in STATION_WORDS.size():
		var word: String = STATION_WORDS[(start + i) % STATION_WORDS.size()]
		if not used.has(word):
			return "%s %s" % [word, STATION_NOUNS[type]]
	var number := 2
	while used.has("%s %s %d" % [STATION_WORDS[start], STATION_NOUNS[type], number]):
		number += 1
	return "%s %s %d" % [STATION_WORDS[start], STATION_NOUNS[type], number]


static func _fleet(sim: GalaxySim, faction: StringName) -> void:
	var own: Array[SectorState] = []
	var fields: Array[Array] = []  # [sector, ware], listed more often the more is needed
	for sector: SectorState in sim.sectors.values():
		if sector.owner != faction:
			continue
		own.append(sector)
		for field in sector.resources:
			# Only the Red Wake breaks wrecks, and it has no smelter for ore.
			if field.ware == (&"ore" if faction == &"red_wake" else &"salvage"):
				continue
			for i in (3 if field.ware == &"ore" else 2):
				fields.append([sector, field.ware])
	var posts: Array[SectorState] = []  # patrols concentrate where the law counts
	for sector in own:
		for i in maxi(int(sector.security * 10.0) - 2, 1):
			posts.append(sector)
	var wing := 0
	var guard := 0
	for ship_class: StringName in FLEETS[faction]:
		for i in int(FLEETS[faction][ship_class]):
			var home := own[i % own.size()]
			var duty: Dictionary = {}
			match GameData.SHIP_CLASSES[ship_class].role:
				&"freighter":
					duty = {type = &"auto_trade", home = home.id, max_jumps = 2 + i % 3}
				&"miner":
					var pick: Array = fields[i % fields.size()]
					home = pick[0]
					duty = {type = &"mine", sector = home.id, ware = pick[1], max_jumps = 3}
				_:
					if faction == &"red_wake":
						duty = {type = &"raid", home = home.id, wing = wing + i / 3}
					elif ship_class == &"warden" and i % 3 == 0:
						duty = {type = &"escort", ship = -1, any = true}
					else:
						guard += 1
						home = posts[guard * 7 % posts.size()]
						duty = {type = &"patrol", sector = home.id, home = home.id, fleet = i % 2 == 1 or ship_class == &"bastion"}
			var pos := Vector3(sim.rng.randf_range(-1, 1), sim.rng.randf_range(-0.06, 0.06), sim.rng.randf_range(-1, 1)) * 11000.0
			var ship := sim.add_ship(ship_class, home.id, pos, faction)
			SimFactions.crew(sim, ship)
			ship.duty.append(duty)
			ship.orders.append(duty.duplicate(true))
			ship.wake = sim.rng.randf_range(0.0, 60.0)
		if faction == &"red_wake":
			wing += int(FLEETS[faction][ship_class]) / 3 + 1
