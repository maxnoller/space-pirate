class_name ShipState
extends RefCounted
## A ship as the simulation knows it. When its sector is loaded, the world layer flies it as a
## physics body (`in_world` = true) and reports back; otherwise the simulation moves it.

var id := 0
var name := ""
var ship_class: StringName = &""
var owner: StringName = &""
var pilot_name := ""
var sector_id := 0
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var rot := Quaternion.IDENTITY
## Station id while docked, else -1.
var docked_at := -1
var hull := 1.0    # 0..1
var shield := 1.0  # 0..1
var cargo: Dictionary = {}  # ware id -> units (int)
## Standing orders, first = current. {type: StringName, ...}; see docs/game-design.md.
var orders: Array[Dictionary] = []
## What to do this very moment, derived from the order by the simulation and executed either by
## the simulation (far away) or by an AiPilot (loaded sector).
## {kind: &"idle" | &"goto" | &"dock" | &"gate" | &"attack" | &"flee" | &"mine", target_id: int, pos: Vector3}
var task: Dictionary = {kind = &"idle"}
## Runtime only, not saved.
var in_world := false


func def() -> Dictionary:
	return GameData.SHIP_CLASSES[ship_class]


func cargo_free() -> float:
	return float(def().cargo) - GameData.cargo_volume(cargo)


func is_docked() -> bool:
	return docked_at >= 0


func to_dict() -> Dictionary:
	return {id = id, name = name, ship_class = ship_class, owner = owner, pilot_name = pilot_name,
		sector_id = sector_id, pos = pos, vel = vel, rot = rot, docked_at = docked_at, hull = hull,
		shield = shield, cargo = cargo.duplicate(), orders = orders.duplicate(true), task = task.duplicate(true)}


static func from_dict(d: Dictionary) -> ShipState:
	var s := ShipState.new()
	for key: String in d:
		if key == "orders":
			s.orders.assign(d.orders)
		else:
			s.set(key, d[key])
	return s
