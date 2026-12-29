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
## Budget the owner keeps the station at. Company stations send what they earn above it home.
var budget := 1000000
## 0..1, how much of its full production the station ran at lately.
var efficiency := 0.0
## Not empty while the station is being built: {needs: {ware: units}, finish_at: float (-1 = waiting for materials)}.
var construction: Dictionary = {}
## Shipyards: {ship_class, owner, orders, materials, finish_at (-1 = waiting for materials)}, first = current.
var build_queue: Array[Dictionary] = []
## Credits earned and spent by trading since it was built.
var earned := 0
var spent := 0
## Simulated time up to which production has been worked out.
var clock := 0.0
## Units promised by / to ships on their way. Rebuilt from the ships when loading, not saved.
var reserved_in: Dictionary = {}
var reserved_out: Dictionary = {}


func def() -> Dictionary:
	return GameData.STATION_TYPES[type]


func is_built() -> bool:
	return construction.is_empty()


func trades(ware: StringName) -> bool:
	return capacity.has(ware)


func buys(ware: StringName) -> bool:
	return trades(ware) and (not construction.is_empty() or not def().produces.has(ware))


func sells(ware: StringName) -> bool:
	return trades(ware) and construction.is_empty() and (def().produces.has(ware) or def().has("trader"))


func units(ware: StringName) -> int:
	return int(stock.get(ware, 0.0))


## Whole units that still fit.
func room(ware: StringName) -> int:
	return int(float(capacity.get(ware, 0.0)) - float(stock.get(ware, 0.0)))


## Credits it would spend on a ware now. A company station keeps a reserve once it has some of the ware, so that
## it cannot put its last credit into ore and then lack the energy to smelt it.
func funds_for(ware: StringName) -> int:
	if owner != &"player" or not construction.is_empty() or float(stock.get(ware, 0.0)) < float(capacity[ware]) * 0.3:
		return credits
	return maxi(credits - budget / 3, 0)


## Price per unit right now: empty shelves pay the maximum, full ones the minimum.
func price(ware: StringName) -> int:
	var w: Dictionary = GameData.WARES[ware]
	var fill := clampf(float(stock.get(ware, 0.0)) / float(capacity.get(ware, 1.0)), 0.0, 1.0)
	return roundi(lerpf(w.max, w.min, fill))


## Average price per unit when a ship buys (or sells) that many at once: a big load moves the price while
## it is traded. For a few units this is price(). GalaxySim.buy() and sell() charge amount * this.
func bulk_price(ware: StringName, amount: int, ship_buys: bool) -> int:
	var w: Dictionary = GameData.WARES[ware]
	var middle := float(stock.get(ware, 0.0)) + amount * (-0.5 if ship_buys else 0.5)
	return roundi(lerpf(w.max, w.min, clampf(middle / float(capacity.get(ware, 1.0)), 0.0, 1.0)))


func to_dict() -> Dictionary:
	return {id = id, name = name, type = type, sector_id = sector_id, pos = pos, rot = rot, owner = owner,
		credits = credits, stock = stock.duplicate(), capacity = capacity.duplicate(), budget = budget,
		efficiency = efficiency, construction = construction.duplicate(true), build_queue = build_queue.duplicate(true),
		earned = earned, spent = spent, clock = clock}


static func from_dict(d: Dictionary) -> StationState:
	var s := StationState.new()
	for key: String in d:
		if key == "build_queue":
			s.build_queue.assign(d.build_queue)
		else:
			s.set(key, d[key])
	return s
