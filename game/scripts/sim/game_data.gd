class_name GameData
extends RefCounted
## Static definitions: wares, ship classes, station types, factions. Plain dictionaries keyed by
## StringName ids. Ids are written into save files: never rename one, only add.

## volume in m³ per unit, prices in credits per unit.
const WARES := {
	&"energy_cells": {name = "Energy Cells", volume = 1.0, min = 8, avg = 14, max = 22, tier = 0},
	&"ore": {name = "Ore", volume = 8.0, min = 32, avg = 48, max = 66, tier = 0},
	&"ice": {name = "Ice", volume = 6.0, min = 20, avg = 30, max = 42, tier = 0},
	&"metals": {name = "Refined Metals", volume = 10.0, min = 95, avg = 140, max = 200, tier = 1},
	&"food": {name = "Food Rations", volume = 2.0, min = 22, avg = 36, max = 55, tier = 1},
	&"hull_parts": {name = "Hull Parts", volume = 12.0, min = 210, avg = 320, max = 460, tier = 2},
	&"electronics": {name = "Electronics", volume = 5.0, min = 260, avg = 410, max = 600, tier = 2},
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
}

## produces / consumes: units per hour of simulated time. capacity: stock target per ware.
const STATION_TYPES := {
	&"solar_plant": {name = "Solar Plant", produces = {&"energy_cells": 3600.0}, consumes = {}},
	&"refinery": {name = "Refinery", produces = {&"metals": 300.0}, consumes = {&"ore": 600.0, &"energy_cells": 900.0}},
	&"farm": {name = "Hydroponics", produces = {&"food": 900.0}, consumes = {&"ice": 300.0, &"energy_cells": 600.0}},
	&"factory": {name = "Fabricator", produces = {&"hull_parts": 120.0, &"electronics": 60.0},
		consumes = {&"metals": 260.0, &"energy_cells": 900.0}},
	&"shipyard": {name = "Shipyard", produces = {}, consumes = {&"hull_parts": 90.0, &"electronics": 45.0}},
	&"trade_hub": {name = "Trade Hub", produces = {}, consumes = {&"food": 500.0}},
}

const FACTIONS := {
	&"player": {name = "Your Company", color = Color(0.35, 0.9, 1.0)},
	&"meridian": {name = "Meridian Combine", color = Color(0.95, 0.75, 0.3)},
	&"free_haulers": {name = "Free Haulers", color = Color(0.5, 0.85, 0.45)},
	&"red_wake": {name = "Red Wake", color = Color(1.0, 0.25, 0.2)},
}


static func ware_name(id: StringName) -> String:
	return WARES[id].name


static func cargo_volume(cargo: Dictionary) -> float:
	var total := 0.0
	for id: StringName in cargo:
		total += float(WARES[id].volume) * int(cargo[id])
	return total
