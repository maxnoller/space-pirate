class_name StationState
extends RefCounted
## A station and its market.

var id := 0
var name := ""
var type: StringName = &""
var sector_id := 0
var pos := Vector3.ZERO
var rot := Vector3.ZERO
var owner: StringName = &""
var credits := 1000000
## ware id -> units (float: production is continuous; only whole units are traded)
var stock: Dictionary = {}
## ware id -> units the station can hold. Its keys are the wares this station trades.
var capacity: Dictionary = {}


func def() -> Dictionary:
	return GameData.STATION_TYPES[type]


func trades(ware: StringName) -> bool:
	return capacity.has(ware)


func buys(ware: StringName) -> bool:
	return trades(ware) and not def().produces.has(ware)


func sells(ware: StringName) -> bool:
	return trades(ware) and (def().produces.has(ware) or type == &"trade_hub")


func units(ware: StringName) -> int:
	return int(stock.get(ware, 0.0))


## Price per unit right now: empty shelves pay the maximum, full ones the minimum.
func price(ware: StringName) -> int:
	var w: Dictionary = GameData.WARES[ware]
	var fill := clampf(float(stock.get(ware, 0.0)) / float(capacity.get(ware, 1.0)), 0.0, 1.0)
	return roundi(lerpf(w.max, w.min, fill))


func to_dict() -> Dictionary:
	return {id = id, name = name, type = type, sector_id = sector_id, pos = pos, rot = rot, owner = owner,
		credits = credits, stock = stock.duplicate(), capacity = capacity.duplicate()}


static func from_dict(d: Dictionary) -> StationState:
	var s := StationState.new()
	for key: String in d:
		s.set(key, d[key])
	return s
