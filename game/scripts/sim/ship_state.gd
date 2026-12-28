class_name ShipState
extends RefCounted
## A ship as the simulation knows it. When its sector is loaded, the world layer flies it as a
## physics body (`in_world` = true) and reports back; otherwise the simulation moves it.

var id := 0
var name := ""
var ship_class: StringName = &""
var owner: StringName = &""
var pilot_name := ""
## 0 (rookie) .. 5 (ace). Speeds up loading and mining, helps in fights, improves with experience.
var pilot_skill := 2.0
## Credits per hour, paid by the player's company.
var pilot_wage := 0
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
## Runtime only: the sector whose list this ship is in, kept by GalaxySim.
var listed_sector := -1

## The job an NPC ship returns to when its orders run out, and which its replacement inherits.
var duty: Array[Dictionary] = []
## The trade being carried out: {ware, amount, from, to, stage: 0 = fetching | 1 = delivering, cost}.
var deal: Dictionary = {}
## Player company ships: the last trades, newest last: {time, kind: &"buy" | &"sell", ware, amount, price, station}.
var history: Array[Dictionary] = []
## Player company ships: trade profit so far (sales minus purchases) and number of sales.
var profit := 0
var trips := 0
var kills := 0
## Who shot at it last, and when.
var attacker_id := -1
var attacked_at := -1000.0

## Simulation bookkeeping: the time this ship has been worked out to, the time it waits for, the
## next look around, and notes of the current order.
var clock := 0.0
var wake := 0.0
var next_scan := 0.0
var plan: Dictionary = {}


func def() -> Dictionary:
	return GameData.SHIP_CLASSES[ship_class]


func cargo_free() -> float:
	return float(def().cargo) - GameData.cargo_volume(cargo)


func is_docked() -> bool:
	return docked_at >= 0


func to_dict() -> Dictionary:
	return {id = id, name = name, ship_class = ship_class, owner = owner, pilot_name = pilot_name,
		pilot_skill = pilot_skill, pilot_wage = pilot_wage, sector_id = sector_id, pos = pos, vel = vel, rot = rot,
		docked_at = docked_at, hull = hull, shield = shield, cargo = cargo.duplicate(), orders = orders.duplicate(true),
		task = task.duplicate(true), duty = duty.duplicate(true), deal = deal.duplicate(true),
		history = history.duplicate(true), profit = profit, trips = trips, kills = kills, attacker_id = attacker_id,
		attacked_at = attacked_at, clock = clock, wake = wake, next_scan = next_scan, plan = plan.duplicate(true)}


static func from_dict(d: Dictionary) -> ShipState:
	var s := ShipState.new()
	for key: String in d:
		match key:
			"orders": s.orders.assign(d.orders)
			"duty": s.duty.assign(d.duty)
			"history": s.history.assign(d.history)
			_: s.set(key, d[key])
	return s
