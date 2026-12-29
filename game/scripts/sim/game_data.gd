class_name GameData
extends RefCounted
## Static definitions: wares, ship classes, station types, factions. Plain dictionaries keyed by
## StringName ids. Ids are written into save files: never rename one, only add.

## volume in m³ per unit, prices in credits per unit. `illegal` wares are confiscated by lawful stations.
const WARES := {
	&"energy_cells": {name = "Energy Cells", volume = 1.0, min = 8, avg = 14, max = 22, tier = 0},
	&"ore": {name = "Ore", volume = 8.0, min = 32, avg = 48, max = 66, tier = 0},
	&"ice": {name = "Ice", volume = 6.0, min = 20, avg = 30, max = 42, tier = 0},
	&"metals": {name = "Refined Metals", volume = 10.0, min = 95, avg = 140, max = 200, tier = 1},
	&"food": {name = "Food Rations", volume = 2.0, min = 22, avg = 36, max = 55, tier = 1},
	&"hull_parts": {name = "Hull Parts", volume = 12.0, min = 210, avg = 320, max = 460, tier = 2},
	&"electronics": {name = "Electronics", volume = 5.0, min = 260, avg = 410, max = 600, tier = 2},
	&"silicates": {name = "Silicates", volume = 7.0, min = 28, avg = 42, max = 60, tier = 0},
	&"gas": {name = "Helion Gas", volume = 5.0, min = 18, avg = 27, max = 38, tier = 0},
	&"salvage": {name = "Wreck Salvage", volume = 9.0, min = 60, avg = 95, max = 140, tier = 0},
	&"wafers": {name = "Silicon Wafers", volume = 5.0, min = 105, avg = 155, max = 220, tier = 1},
	&"polymers": {name = "Polymers", volume = 5.0, min = 48, avg = 72, max = 104, tier = 1},
	&"fuel": {name = "Reactor Fuel", volume = 4.0, min = 38, avg = 58, max = 86, tier = 1},
	&"medicine": {name = "Medical Supplies", volume = 3.0, min = 130, avg = 200, max = 295, tier = 2},
	&"weapon_parts": {name = "Weapon Parts", volume = 8.0, min = 380, avg = 570, max = 830, tier = 2},
	&"drive_cores": {name = "Drive Cores", volume = 15.0, min = 650, avg = 940, max = 1340, tier = 3},
	&"shield_emitters": {name = "Shield Emitters", volume = 10.0, min = 520, avg = 760, max = 1090, tier = 3},
	&"luxuries": {name = "Luxury Goods", volume = 4.0, min = 210, avg = 320, max = 470, tier = 3},
	&"veil": {name = "Veil", volume = 1.0, min = 260, avg = 420, max = 680, tier = 2, illegal = true},
}

## role: fighter | freighter | miner | escort. size: S | M | L.
## model: glb following docs/asset-contract.md ("" = placeholder). stats: ShipStats .tres.
const SHIP_CLASSES := {
	&"marlin": {name = "Marlin", role = &"fighter", size = "S", price = 185000, hull = 600.0, shield = 300.0,
		cargo = 60.0, travel_speed = 3000.0, model = "res://assets/ships/marlin/marlin.glb",
		stats = "res://resources/ships/marlin_stats.tres"},
	&"mule": {name = "Mule", role = &"freighter", size = "M", price = 240000, hull = 2200.0, shield = 600.0,
		cargo = 2400.0, travel_speed = 2200.0, model = "", stats = ""},
	&"burrow": {name = "Burrow", role = &"miner", size = "M", price = 210000, hull = 2000.0, shield = 500.0,
		cargo = 1800.0, travel_speed = 2000.0, model = "", stats = ""},
	&"jackal": {name = "Jackal", role = &"fighter", size = "S", price = 95000, hull = 380.0, shield = 120.0,
		cargo = 40.0, travel_speed = 2800.0, model = "", stats = ""},
	&"warden": {name = "Warden", role = &"escort", size = "M", price = 420000, hull = 3200.0, shield = 1500.0,
		cargo = 200.0, travel_speed = 2400.0, model = "", stats = ""},
	# The ship the insurance hands out for free: enough to run errands and start over.
	&"skiff": {name = "Skiff", role = &"fighter", size = "S", price = 18000, hull = 300.0, shield = 120.0,
		cargo = 50.0, travel_speed = 2600.0, model = "", stats = ""},
	&"tern": {name = "Tern", role = &"freighter", size = "S", price = 78000, hull = 750.0, shield = 260.0,
		cargo = 800.0, travel_speed = 2600.0, model = "", stats = ""},
	&"drover": {name = "Drover", role = &"freighter", size = "L", price = 680000, hull = 6500.0, shield = 1800.0,
		cargo = 7200.0, travel_speed = 1700.0, model = "", stats = ""},
	&"quarry": {name = "Quarry", role = &"miner", size = "L", price = 560000, hull = 5600.0, shield = 1500.0,
		cargo = 5400.0, travel_speed = 1600.0, model = "", stats = ""},
	&"kestrel": {name = "Kestrel", role = &"fighter", size = "S", price = 150000, hull = 500.0, shield = 280.0,
		cargo = 30.0, travel_speed = 3200.0, model = "", stats = ""},
	&"reaver": {name = "Reaver", role = &"fighter", size = "M", price = 230000, hull = 1500.0, shield = 500.0,
		cargo = 600.0, travel_speed = 2500.0, model = "", stats = ""},
	&"bastion": {name = "Bastion", role = &"escort", size = "L", price = 2400000, hull = 16000.0, shield = 6000.0,
		cargo = 800.0, travel_speed = 1500.0, model = "", stats = ""},
}

## Simulation-only numbers per class: dps in statistical combat, mine = m³ extracted per second.
const SHIP_WORK := {
	&"marlin": {dps = 42.0, mine = 0.0},
	&"mule": {dps = 8.0, mine = 0.0},
	&"burrow": {dps = 6.0, mine = 7.0},
	&"jackal": {dps = 27.0, mine = 0.0},
	&"warden": {dps = 70.0, mine = 0.0},
	&"skiff": {dps = 14.0, mine = 0.0},
	&"tern": {dps = 4.0, mine = 0.0},
	&"drover": {dps = 20.0, mine = 0.0},
	&"quarry": {dps = 14.0, mine = 16.0},
	&"kestrel": {dps = 34.0, mine = 0.0},
	&"reaver": {dps = 50.0, mine = 0.0},
	&"bastion": {dps = 240.0, mine = 0.0},
}

## produces / consumes: units per hour of simulated time (a station stores two hours of each).
## storage: wares traded without continuous use. trader: sells and buys everything it stores.
## yard: builds ships. fee: what a company pays for plot and licence, build: materials for the hull.
const STATION_TYPES := {
	&"solar_plant": {name = "Solar Plant", produces = {&"energy_cells": 24000.0}, consumes = {},
		fee = 1100000, build = {&"hull_parts": 160, &"wafers": 240}},
	&"refinery": {name = "Refinery", produces = {&"metals": 2250.0}, consumes = {&"ore": 3600.0, &"energy_cells": 3000.0},
		fee = 260000, build = {&"hull_parts": 260, &"electronics": 60}},
	&"farm": {name = "Hydroponics", produces = {&"food": 7200.0}, consumes = {&"ice": 2400.0, &"energy_cells": 3600.0},
		fee = 520000, build = {&"hull_parts": 220, &"polymers": 300}},
	&"factory": {name = "Fabricator", produces = {&"hull_parts": 720.0, &"electronics": 240.0},
		consumes = {&"metals": 1200.0, &"wafers": 300.0, &"energy_cells": 3000.0},
		fee = 250000, build = {&"hull_parts": 420, &"electronics": 160}},
	&"shipyard": {name = "Shipyard", produces = {}, consumes = {&"hull_parts": 90.0, &"electronics": 45.0, &"energy_cells": 1500.0},
		storage = {&"hull_parts": 1800.0, &"electronics": 900.0, &"drive_cores": 260.0, &"weapon_parts": 400.0,
		&"shield_emitters": 300.0}, yard = true},
	&"trade_hub": {name = "Trade Hub", produces = {}, consumes = {&"food": 1500.0, &"fuel": 300.0, &"medicine": 90.0, &"luxuries": 60.0},
		trader = true, fee = 900000, build = {&"hull_parts": 600, &"electronics": 240}},
	&"wafer_mill": {name = "Wafer Mill", produces = {&"wafers": 1500.0}, consumes = {&"silicates": 2700.0, &"energy_cells": 3000.0},
		fee = 200000, build = {&"hull_parts": 260, &"electronics": 80}},
	&"gas_works": {name = "Gas Works", produces = {&"polymers": 1300.0, &"fuel": 1500.0}, consumes = {&"gas": 3300.0, &"energy_cells": 1800.0},
		fee = 180000, build = {&"hull_parts": 280, &"electronics": 50}},
	&"chip_plant": {name = "Microfoundry", produces = {&"electronics": 600.0}, consumes = {&"wafers": 660.0, &"metals": 180.0, &"energy_cells": 2400.0},
		fee = 250000, build = {&"hull_parts": 300, &"electronics": 140}},
	&"med_lab": {name = "Medical Lab", produces = {&"medicine": 600.0}, consumes = {&"food": 800.0, &"polymers": 400.0, &"energy_cells": 900.0},
		fee = 160000, build = {&"hull_parts": 200, &"electronics": 120}},
	&"arsenal": {name = "Arsenal", produces = {&"weapon_parts": 300.0}, consumes = {&"metals": 400.0, &"electronics": 100.0, &"fuel": 250.0},
		fee = 220000, build = {&"hull_parts": 340, &"electronics": 120}},
	&"drive_works": {name = "Drive Works", produces = {&"drive_cores": 120.0, &"shield_emitters": 120.0},
		consumes = {&"metals": 400.0, &"electronics": 130.0, &"fuel": 350.0},
		fee = 240000, build = {&"hull_parts": 360, &"electronics": 180}},
	&"atelier": {name = "Atelier", produces = {&"luxuries": 300.0}, consumes = {&"polymers": 300.0, &"food": 500.0, &"wafers": 100.0},
		fee = 120000, build = {&"hull_parts": 180, &"electronics": 80}},
	&"habitat": {name = "Habitat", produces = {}, consumes = {&"food": 2700.0, &"medicine": 240.0, &"luxuries": 120.0,
		&"energy_cells": 3600.0, &"hull_parts": 60.0, &"electronics": 45.0}},
	&"garrison": {name = "Garrison", produces = {}, consumes = {&"weapon_parts": 90.0, &"fuel": 450.0, &"food": 900.0,
		&"medicine": 90.0, &"hull_parts": 90.0, &"shield_emitters": 30.0}},
	&"breaker_yard": {name = "Breaker Yard", produces = {&"hull_parts": 300.0, &"electronics": 120.0},
		consumes = {&"salvage": 900.0, &"energy_cells": 1800.0}, yard = true},
	&"still": {name = "Still", produces = {&"veil": 180.0}, consumes = {&"food": 400.0, &"energy_cells": 900.0}},
	&"pirate_den": {name = "Den", produces = {}, consumes = {&"food": 900.0, &"veil": 60.0, &"energy_cells": 1500.0}, trader = true},
}

## Wares that a drug-friendly habitat (security 0.5 or less) also buys.
const BLACK_MARKET := {&"veil": 240.0}

const FACTIONS := {
	&"player": {name = "Your Company", color = Color(0.35, 0.9, 1.0)},
	&"meridian": {name = "Meridian Combine", color = Color(0.95, 0.75, 0.3),
		text = "Old money, long contracts. Runs the core sectors by the book."},
	&"free_haulers": {name = "Free Haulers", color = Color(0.5, 0.85, 0.45),
		text = "A guild of owner-pilots. Trades with everyone, fights for nobody."},
	&"red_wake": {name = "Red Wake", color = Color(1.0, 0.25, 0.2), pirate = true,
		text = "Raider clans that live on other people's freight."},
	&"halcyon": {name = "Halcyon Accord", color = Color(0.45, 0.6, 1.0),
		text = "Science cities behind clean glass. Best electronics in known space."},
	&"korrin": {name = "Korrin Hegemony", color = Color(0.8, 0.4, 0.85),
		text = "Forge worlds with an officer class. Wants the Span back."},
}

## Starting relations between factions. Pairs not listed are neutral (0). The Red Wake is at war with all.
const RELATIONS := [
	[&"meridian", &"free_haulers", 0.4],
	[&"meridian", &"halcyon", 0.3],
	[&"meridian", &"korrin", -0.15],
	[&"free_haulers", &"halcyon", 0.2],
	[&"free_haulers", &"korrin", 0.15],
	[&"halcyon", &"korrin", -0.7],
]

## Order types a ship can be given, with a label for menus.
const ORDER_NAMES := {
	&"hold": "Hold position", &"move": "Fly to", &"dock": "Dock", &"trade": "Trade run", &"auto_trade": "Trade automatically",
	&"supply": "Supply station", &"mine": "Mine", &"patrol": "Patrol", &"escort": "Escort", &"attack": "Attack", &"raid": "Raid",
	&"wait_for": "Wait for escort",
}


static func ware_name(id: StringName) -> String:
	return WARES[id].name


static func cargo_volume(cargo: Dictionary) -> float:
	var total := 0.0
	for id: StringName in cargo:
		total += float(WARES[id].volume) * int(cargo[id])
	return total


static func is_legal(ware: StringName) -> bool:
	return not WARES[ware].has("illegal")


static func is_combat_ship(ship_class: StringName) -> bool:
	var role: StringName = SHIP_CLASSES[ship_class].role
	return role == &"fighter" or role == &"escort"


## Wares a shipyard needs to build this class, about 30 % of the price.
static func ship_materials(ship_class: StringName) -> Dictionary:
	var value := float(SHIP_CLASSES[ship_class].price) * 0.3
	var armed := is_combat_ship(ship_class)
	var shares := {&"hull_parts": 0.45 if armed else 0.55, &"electronics": 0.25, &"drive_cores": 0.1, &"shield_emitters": 0.1}
	if armed:
		shares[&"weapon_parts"] = 0.1
	var out := {}
	for ware: StringName in shares:
		out[ware] = maxi(1, roundi(value * float(shares[ware]) / float(WARES[ware].avg)))
	return out


## Seconds a shipyard works on this class.
static func ship_build_time(ship_class: StringName) -> float:
	return 90.0 + float(SHIP_CLASSES[ship_class].price) * 0.0009


## Station types a company may build.
static func buildable_stations() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in STATION_TYPES:
		if STATION_TYPES[type].has("fee"):
			out.append(type)
	return out
