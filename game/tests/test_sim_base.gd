extends SceneTree
## Shared helpers of the test_sim_*.gd scripts. Override run().

var _passed := 0
var _failed := 0


func _initialize() -> void:
	run()
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func run() -> void:
	pass


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)


## Advances until `done` returns true; false if that takes longer than `limit` simulated seconds.
func wait_for(sim: GalaxySim, limit: float, done: Callable, step := 0.5) -> bool:
	var end := sim.time + limit
	while sim.time < end:
		sim.advance(step)
		if done.call():
			return true
	return false


func home(sim: GalaxySim) -> int:
	return sim.sectors.keys()[0]


func station_of_type(sim: GalaxySim, type: StringName, sector := -1) -> StationState:
	for station: StationState in sim.stations.values():
		if station.type == type and (sector < 0 or station.sector_id == sector):
			return station
	return null


## A company ship with a pilot, docked at `station`.
func company_ship(sim: GalaxySim, ship_class: StringName, station: StationState) -> ShipState:
	var ship := sim.add_ship(ship_class, station.sector_id, station.pos, &"player")
	ship.docked_at = station.id
	ship.pilot_name = "Test Pilot"
	return ship


func orders(list: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(list)
	return out


## Removes everything that could shoot, so that a test about flying is not about luck.
func disarm(sim: GalaxySim) -> void:
	for ship: ShipState in sim.ships.values().duplicate():
		if ship.owner == &"red_wake":
			sim.remove_ship(ship)
