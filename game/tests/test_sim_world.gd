extends "res://tests/test_sim_base.gd"
## The contract with the 3D world: a stand-in for it flies all ships of the home sector as crudely as possible, only through
## in_world and the report_*() calls, for half an hour. Nobody may get stuck and business has to go on.

const SPEED := 900.0
const STEP := 0.1


func run() -> void:
	var sim := GalaxySim.new_game({seed = 5})
	var loaded := home(sim)
	var player := sim.player_ship()
	player.in_world = true
	var since := {}  # ship -> [task, time it began]
	var stuck := {}
	var count := {docked = 0, undocked = 0, jumped = 0, killed = 0}
	sim.ship_undocked.connect(func(s: ShipState, _st: StationState) -> void:
		if s.sector_id == loaded:
			count.undocked += 1)
	var end := sim.time + 1800.0
	while sim.time < end:
		sim.advance(STEP)
		for ship in sim.ships_in_sector(loaded):
			ship.in_world = true
			if ship.is_docked() or ship == player or not sim.ships.has(ship.id):
				continue
			var entry: Array = since.get(ship.id, [null, 0.0])
			if not is_same(entry[0], ship.task):
				since[ship.id] = [ship.task, sim.time]
			elif ship.task.kind in [&"dock", &"gate", &"goto", &"flee"] and sim.time - entry[1] > 120.0:
				stuck[ship.name] = ship.task
			_fly(sim, ship, count)
		for ship: ShipState in sim.ships.values():
			if ship.sector_id != loaded and ship.in_world:
				ship.in_world = false
	print("  in 30 min: %s" % count)
	check(stuck.is_empty(), "no ship hangs on to a task it cannot finish %s" % stuck)
	check(count.docked > 60 and count.undocked > 60, "ships come and go at the stations")
	check(count.jumped > 40, "and through the gates")
	var idle := 0
	for ship in sim.ships_in_sector(loaded):
		if ship.def().role == &"freighter" and ship.deal.is_empty() and ship.owner != &"player":
			idle += 1
	check(idle < sim.ships_in_sector(loaded).size() / 2, "freighters have work")
	var smelter := station_of_type(sim, &"refinery", loaded)
	check(smelter.spent > 100000 and smelter.earned > 50000, "the smelter was supplied and served")


func _fly(sim: GalaxySim, ship: ShipState, count: Dictionary) -> void:
	var task := ship.task
	if task.kind == &"idle":
		return
	var goal: Vector3 = task.pos
	var target: ShipState = sim.ships.get(task.get("target_id", -1)) if task.kind == &"attack" else null
	if target != null:
		goal = target.pos
	var pos := ship.pos.move_toward(goal, SPEED * STEP)
	sim.report_motion(ship.id, pos, (goal - ship.pos).limit_length(SPEED), Quaternion.IDENTITY)
	if pos.distance_to(goal) > 200.0:
		return
	match task.kind:
		&"dock":
			sim.report_docked(ship.id, task.target_id)
			count.docked += 1
		&"gate":
			sim.report_gate_jump(ship.id, task.target_id)
			count.jumped += 1
		&"flee":
			if task.target_id >= 0:
				sim.report_docked(ship.id, task.target_id)
			else:
				sim.report_task_done(ship.id)
		&"goto":
			sim.report_task_done(ship.id)
		&"attack":
			if target != null:
				if target.hull <= 0.01:
					sim.report_destroyed(target.id, ship.id)
					count.killed += 1
				else:
					sim.report_damage(target.id, target.hull - 0.01, 0.0, ship.id)
