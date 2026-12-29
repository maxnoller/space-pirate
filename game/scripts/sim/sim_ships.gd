class_name SimShips
extends RefCounted
## Turns orders into tasks, and flies the tasks of ships that are not in the loaded sector.
## Every ship has its own clock: update() works it forward to the galaxy's time in as many steps as
## things happen to it, so the result barely depends on how large the ticks are.

const LEG_TIME := 6.0      # charging the travel drive and braking, per flight leg
const DOCK_TIME := 20.0    # approach and landing
const LOAD_TIME := 36.0
const UNDOCK_TIME := 6.0
const JUMP_TIME := 3.0
const HIT_SLOWS_FOR := 5.0      # seconds a hit keeps the travel drive offline
const COMBAT_SPEED := 230.0
const CHASE_SPEED := 460.0
const ESCAPE_SPEED := 1100.0  # small fighters shake off pursuers
const NEAR := 400.0
const FIELD_REACH := 6000.0


# --- Clockwork ---------------------------------------------------------------------------------

static func update(sim: GalaxySim, ship: ShipState) -> void:
	if ship.shield < 1.0 and (not ship.in_world or ship.docked_at >= 0) and sim.time - ship.attacked_at > 15.0:
		ship.shield = minf(ship.shield + maxf(sim.time - ship.clock, 0.0) * 0.02, 1.0)
	if ship.id == sim.player_ship_id and ship.orders.is_empty():
		ship.clock = sim.time
		return
	if ship.in_world and ship.docked_at < 0:
		_update_loaded(sim, ship)
		return
	for i in 8:
		if ship.wake > ship.clock:
			if ship.wake > sim.time:
				ship.clock = sim.time
				return
			ship.clock = ship.wake
		var left := sim.time - ship.clock
		if left <= 0.0:
			return
		var task := ship.task
		match task.kind:
			&"idle":
				think(sim, ship)
				if ship.task.kind == &"idle" and ship.wake <= ship.clock:
					ship.wake = ship.clock + (3.0 if GameData.is_combat_ship(ship.ship_class) else 6.0)
				if not sim.ships.has(ship.id):
					return
				if ship.in_world and ship.docked_at < 0:
					ship.clock = sim.time
					return
			&"attack":
				if not SimCombat.fight(sim, ship, left):
					task_done(sim, ship)
			&"mine":
				if (task.pos - ship.pos).length_squared() > NEAR * NEAR:
					_fly(sim, ship, task.pos, left)
				else:
					_dig(sim, ship, left)
			_:
				if ship.clock >= ship.next_scan and SimCombat.look_around(sim, ship):
					continue
				if _fly(sim, ship, task.pos, left):
					_arrive(sim, ship)


## Moves in a straight line; true on arrival. The clock advances by the time it took.
static func _fly(sim: GalaxySim, ship: ShipState, target: Vector3, left: float) -> bool:
	var way := target - ship.pos
	var distance := way.length()
	var def := ship.def()
	var speed: float = def.travel_speed
	if ship.clock - ship.attacked_at < HIT_SLOWS_FOR:
		speed = COMBAT_SPEED if not GameData.is_combat_ship(ship.ship_class) else (ESCAPE_SPEED if def.size == "S" else CHASE_SPEED)
	if distance <= speed * left:
		ship.pos = target
		ship.vel = Vector3.ZERO
		ship.clock += distance / speed
		return true
	ship.vel = way * (speed / distance)
	ship.pos += ship.vel * left
	ship.clock = sim.time
	return false


static func _arrive(sim: GalaxySim, ship: ShipState) -> void:
	var task := ship.task
	match task.kind:
		&"dock":
			if not task.has("landing"):
				task.landing = true
				ship.wake = ship.clock + DOCK_TIME
			else:
				sim.report_docked(ship.id, task.target_id)
		&"gate":
			sim.report_gate_jump(ship.id, task.target_id)
		&"flee":
			if sim.stations.has(task.get("target_id", -1)):
				sim.report_docked(ship.id, task.target_id)
			elif task.has("gate"):
				sim.report_gate_jump(ship.id, task.gate)
			else:
				task_done(sim, ship)
		_:
			task_done(sim, ship)


## Ships flown by the world: choose tasks, but never move them.
static func _update_loaded(sim: GalaxySim, ship: ShipState) -> void:
	var left := sim.time - ship.clock
	ship.clock = sim.time
	var task := ship.task
	match task.kind:
		&"idle":
			if ship.wake <= ship.clock:
				think(sim, ship)
				if ship.task.kind == &"idle" and ship.wake <= ship.clock:
					ship.wake = ship.clock + 2.0
		&"attack":
			if SimCombat.target_of(sim, ship) == null:
				task_done(sim, ship)
			elif SimCombat.wants_out(ship):
				SimCombat.run_away(sim, ship)
		&"mine":
			if (task.pos - ship.pos).length_squared() < FIELD_REACH * FIELD_REACH:
				_dig(sim, ship, left)
				ship.clock = sim.time
		_:
			if ship.clock >= ship.next_scan and SimCombat.look_around(sim, ship):
				return
			if task.has("follow") and ship.clock >= ship.wake:
				think(sim, ship)  # the escorted ship moves on, keep up


static func set_task(sim: GalaxySim, ship: ShipState, kind: StringName, target_id := -1, pos := Vector3.ZERO) -> void:
	var was_idle: bool = ship.task.kind == &"idle"
	if kind != &"idle" and ship.docked_at >= 0:
		sim.undock(ship.id)
		ship.wake = ship.clock + UNDOCK_TIME
	ship.task = {kind = kind, target_id = target_id, pos = pos}
	if kind == &"attack" or kind == &"flee":
		ship.wake = ship.clock
	if kind == &"goto" or kind == &"dock" or kind == &"gate" or kind == &"mine":
		ship.wake = maxf(ship.wake, ship.clock) + LEG_TIME
		if not ship.in_world and ship.pos.distance_squared_to(pos) > 1.0:
			ship.rot = Basis.looking_at(pos - ship.pos, Vector3.UP if absf((pos - ship.pos).normalized().y) < 0.99 else Vector3.RIGHT).get_rotation_quaternion()
	if kind != &"idle" or not was_idle:
		sim.ship_task_changed.emit(ship)


static func set_idle(sim: GalaxySim, ship: ShipState, seconds := 0.0) -> void:
	set_task(sim, ship, &"idle")
	ship.vel = Vector3.ZERO if not ship.in_world else ship.vel
	ship.wake = ship.clock + seconds


static func task_done(sim: GalaxySim, ship: ShipState) -> void:
	if ship.task.kind == &"idle":
		return
	if ship.in_world:
		ship.clock = maxf(ship.clock, sim.time)
	set_idle(sim, ship)
	if ship.id != sim.player_ship_id or not ship.orders.is_empty():
		think(sim, ship)


## The world or _arrive() landed the ship: loading takes a while, then it thinks again.
static func docked(sim: GalaxySim, ship: ShipState, station: StationState) -> void:
	SimCompany.customs(sim, ship, station)
	if ship.in_world:
		ship.clock = maxf(ship.clock, sim.time)
	var fleeing: bool = ship.task.kind == &"flee"
	set_idle(sim, ship, LOAD_TIME * (1.25 - 0.1 * ship.pilot_skill) + (30.0 if fleeing else 0.0))
	if ship.owner != GalaxySim.PLAYER:
		if ship.hull < 1.0:
			ship.wake += 60.0 * (1.0 - ship.hull)
			ship.hull = 1.0
	elif ship.id != sim.player_ship_id and ship.hull < 0.95:
		sim.repair_ship(ship.id)


static func dock_refused(sim: GalaxySim, ship: ShipState) -> void:
	SimTrade.clear_deal(sim, ship)
	ship.plan = {}
	if ship.task.kind != &"idle":
		set_idle(sim, ship, 5.0)
	if not ship.orders.is_empty() and ship.orders[0].type in [&"dock", &"trade"]:
		finish_order(sim, ship)


static func jumped(sim: GalaxySim, ship: ShipState) -> void:
	if ship.in_world:
		ship.clock = maxf(ship.clock, sim.time)
	if ship.task.kind == &"idle":
		return  # the player flew through by hand
	set_idle(sim, ship)
	ship.wake = ship.clock + JUMP_TIME
	if ship.id != sim.player_ship_id or not ship.orders.is_empty():
		think(sim, ship)


# --- Orders ----------------------------------------------------------------------------------------

static func replace_orders(sim: GalaxySim, ship: ShipState, orders: Array[Dictionary]) -> void:
	SimTrade.clear_deal(sim, ship)
	ship.orders = orders
	ship.plan = {}
	ship.clock = maxf(ship.clock, sim.time)
	set_idle(sim, ship)
	sim.ship_orders_changed.emit(ship)


static func finish_order(sim: GalaxySim, ship: ShipState) -> void:
	SimTrade.clear_deal(sim, ship)
	ship.plan = {}
	if not ship.orders.is_empty():
		ship.orders.pop_front()
	if ship.orders.is_empty() and not ship.duty.is_empty():
		ship.orders.assign(ship.duty.duplicate(true))
	set_idle(sim, ship)
	sim.ship_orders_changed.emit(ship)


## Decides the next task from the first order. Runs when a task ended, never while one is under way.
static func think(sim: GalaxySim, ship: ShipState) -> void:
	if ship.orders.is_empty():
		if ship.duty.is_empty() or ship.id == sim.player_ship_id:
			return
		ship.orders.assign(ship.duty.duplicate(true))
	var order := ship.orders[0]
	match order.type:
		&"hold":
			if ship.docked_at < 0:
				SimCombat.look_around(sim, ship)
		&"move":
			if go_to(sim, ship, order.sector, order.pos):
				finish_order(sim, ship)
		&"dock":
			if go_dock(sim, ship, order.station):
				finish_order(sim, ship)
		&"trade":
			if ship.deal.is_empty() and not ship.plan.has("begun"):
				ship.plan.begun = true
				SimTrade.set_deal(sim, ship, {ware = order.ware, amount = order.amount, from = order.get("from", -1), to = order.get("to", -1),
					stage = 1 if int(order.get("from", -1)) < 0 else 0, cost = 0})
			if ship.deal.is_empty() or not _run_deal(sim, ship):
				finish_order(sim, ship)
		&"auto_trade", &"supply":
			_auto_trade(sim, ship, order)
		&"mine":
			_mine(sim, ship, order)
		&"patrol":
			_patrol(sim, ship, order)
		&"escort":
			_escort(sim, ship, order)
		&"attack":
			_attack(sim, ship, order)
		&"raid":
			_raid(sim, ship)
		&"wait_for":
			_wait_for(sim, ship, order)
		_:
			finish_order(sim, ship)


## True once the ship is in that sector near that place; otherwise it is on its way.
static func go_to(sim: GalaxySim, ship: ShipState, sector_id: int, pos: Vector3) -> bool:
	if not go_to_sector(sim, ship, sector_id):
		return false
	var near := 1500.0 if ship.in_world else NEAR  # real pilots do not stop on a point
	if ship.docked_at < 0 and ship.pos.distance_squared_to(pos) < near * near:
		return true
	set_task(sim, ship, &"goto", -1, pos)
	return false


static func go_to_sector(sim: GalaxySim, ship: ShipState, sector_id: int) -> bool:
	if ship.sector_id == sector_id:
		return true
	var next := sim.next_sector(ship.sector_id, sector_id)
	if next < 0:
		finish_order(sim, ship)
		return false
	set_task(sim, ship, &"gate", next, sim.sectors[ship.sector_id].gate_to(next).pos)
	return false


static func go_dock(sim: GalaxySim, ship: ShipState, station_id: int) -> bool:
	if ship.docked_at == station_id:
		return true
	var station: StationState = sim.stations.get(station_id)
	if station == null:
		finish_order(sim, ship)
	elif go_to_sector(sim, ship, station.sector_id):
		set_task(sim, ship, &"dock", station_id, station.pos)
	return false


# --- Trading ----------------------------------------------------------------------------------------

## Carries `ship.deal` one step further. False when it is over, done or not.
static func _run_deal(sim: GalaxySim, ship: ShipState) -> bool:
	var deal := ship.deal
	if int(deal.stage) == 0:
		if not go_dock(sim, ship, deal.from):
			return not ship.deal.is_empty()
		var from := sim.stations[deal.from]
		var ware: StringName = deal.ware
		var amount := mini(int(deal.amount), mini(from.units(ware), int((ship.cargo_free() + 0.001) / float(GameData.WARES[ware].volume))))
		var price := from.price(ware)
		if ship.owner == GalaxySim.PLAYER:
			amount = mini(amount, int(sim.credits / price))
		if amount <= 0 or not sim.buy(ship.id, ware, amount).is_empty():
			if ship.owner == GalaxySim.PLAYER:
				sim.message.emit(&"trade", "%s could not buy %s at %s" % [ship.name, GameData.ware_name(ware), from.name])
			SimTrade.clear_deal(sim, ship)
			return false
		SimTrade.picked_up(sim, ship, amount, price * amount)
	if int(deal.to) < 0:
		SimTrade.clear_deal(sim, ship)
		return false
	if not go_dock(sim, ship, deal.to):
		return not ship.deal.is_empty()
	sell_all(sim, ship, deal.ware)
	SimTrade.clear_deal(sim, ship)
	return false


## Sells as much of a ware as the station takes and can pay. Returns the number of units.
static func sell_all(sim: GalaxySim, ship: ShipState, ware: StringName) -> int:
	var station := sim.stations[ship.docked_at]
	if not station.buys(ware):
		return 0
	var amount := mini(int(ship.cargo.get(ware, 0)), mini(station.room(ware), int(station.funds_for(ware) / station.price(ware))))
	return amount if amount > 0 and sim.sell(ship.id, ware, amount).is_empty() else 0


static func _auto_trade(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	if ship.plan.has("searching"):
		ship.wake = ship.clock + 5.0
		return
	if not ship.deal.is_empty():
		if _run_deal(sim, ship):
			return
		if ship.orders.is_empty() or ship.orders[0] != order or ship.task.kind != &"idle":
			return
	if not ship.cargo.is_empty():
		if _get_rid_of_cargo(sim, ship, 6 if ship.owner != GalaxySim.PLAYER else int(order.get("max_jumps", 3)) + 1):
			return
	SimTrade.enqueue(sim, ship)
	ship.wake = ship.clock + 5.0


## Sells what is left in the hold wherever it pays best. False if nobody wants it.
static func _get_rid_of_cargo(sim: GalaxySim, ship: ShipState, max_jumps: int) -> bool:
	for ware: StringName in ship.cargo.keys():
		if ship.docked_at >= 0 and sell_all(sim, ship, ware) > 0 and not ship.cargo.has(ware):
			continue
		var buyer := SimTrade.find_buyer(sim, ship, ware, max_jumps)
		if buyer != null and buyer.id != ship.docked_at:
			SimTrade.set_deal(sim, ship, {ware = ware, amount = ship.cargo[ware], from = -1, to = buyer.id, stage = 1, cost = 0})
			_run_deal(sim, ship)
			return true
		if ship.owner != GalaxySim.PLAYER:
			ship.cargo.erase(ware)  # dumped: an NPC hold full of unsellable goods helps nobody
	return false


## Answer to SimTrade.enqueue(); an empty deal means the market has nothing worth flying for.
static func deal_found(sim: GalaxySim, ship: ShipState, deal: Dictionary) -> void:
	if not deal.is_empty():
		ship.plan.erase("idle_runs")
		SimTrade.set_deal(sim, ship, deal)
		ship.wake = minf(ship.wake, maxf(ship.clock, sim.time))
		return
	ship.plan.idle_runs = int(ship.plan.get("idle_runs", 0)) + 1
	if ship.docked_at < 0 and ship.task.kind == &"idle":
		var station := nearest_station(sim, ship)
		if station != null and go_dock(sim, ship, station.id):
			pass
		else:
			return
	ship.wake = maxf(ship.clock, sim.time) + sim.rng.randf_range(45.0, 90.0)


# --- Mining -----------------------------------------------------------------------------------------

static func _mine(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	if not ship.deal.is_empty():
		if _run_deal(sim, ship):
			return
		if ship.orders.is_empty() or ship.orders[0] != order or ship.task.kind != &"idle":
			return
	var sector: SectorState = sim.sectors.get(order.sector)
	var field := find_field(sector, order.get("ware", &""))
	if field.is_empty():
		finish_order(sim, ship)
		return
	var ware: StringName = field.ware
	if ship.cargo_free() < float(ship.def().cargo) * 0.08 or (ship.docked_at >= 0 and not ship.cargo.is_empty()):
		if ship.docked_at >= 0:
			for other: StringName in ship.cargo.keys():
				sell_all(sim, ship, other)
		if not ship.cargo.is_empty():
			var load_ware: StringName = ware if ship.cargo.has(ware) else ship.cargo.keys()[0]
			var buyer: StationState = sim.stations.get(order.get("station", -1))
			if buyer == null or not buyer.buys(load_ware) or buyer.room(load_ware) <= 0:
				# Faction miners wait rather than ruin the price; that leaves the market worth something to the player.
				buyer = SimTrade.find_buyer(sim, ship, load_ware, int(order.get("max_jumps", 3)),
					1.0 if ship.owner == GalaxySim.PLAYER else 0.65)
			if buyer != null and buyer.id != ship.docked_at:
				SimTrade.set_deal(sim, ship, {ware = load_ware, amount = ship.cargo[load_ware], from = -1, to = buyer.id, stage = 1, cost = 0})
				_run_deal(sim, ship)
				return
			if ship.cargo_free() < float(ship.def().cargo) * 0.08:
				ship.wake = ship.clock + 45.0  # every refinery is full: wait
				return
	if not go_to_sector(sim, ship, sector.id):
		return
	if not ship.plan.has("spot"):
		ship.plan.spot = (field.pos as Vector3) + _random_offset(sim, float(field.radius) * 0.6)
	set_task(sim, ship, &"mine", -1, ship.plan.spot)


## The richest field of a ware (&"" = any) in a sector, or {}.
static func find_field(sector: SectorState, ware: StringName) -> Dictionary:
	var best := {}
	if sector != null:
		for field in sector.resources:
			if (ware == &"" or field.ware == ware) and (best.is_empty() or field.amount > best.amount):
				best = field
	return best


static func _dig(sim: GalaxySim, ship: ShipState, left: float) -> void:
	var field := find_field(sim.sectors[ship.sector_id], ship.orders[0].get("ware", &"") if not ship.orders.is_empty() else &"")
	var rate := float(GameData.SHIP_WORK[ship.ship_class].mine) * (0.8 + 0.1 * ship.pilot_skill)
	if field.is_empty() or rate <= 0.0:
		task_done(sim, ship)
		return
	var volume := float(GameData.WARES[field.ware].volume)
	var missing := ship.cargo_free()
	var seconds := minf(left, missing / rate)
	# A depleted field yields less and less instead of nothing.
	var yield_: float = rate * seconds * clampf(float(field.amount) / (float(field.max) * 0.2), 0.1, 1.0)
	ship.clock += seconds
	var dug := float(ship.plan.get("dug", 0.0)) + yield_ / volume
	var units := int(dug)
	ship.plan.dug = dug - units
	if units > 0:
		ship.cargo[field.ware] = int(ship.cargo.get(field.ware, 0)) + units
		field.amount = maxf(float(field.amount) - units, 0.0)
	if ship.cargo_free() < volume + rate * 0.05:
		ship.plan.erase("spot")
		task_done(sim, ship)
	elif seconds <= 0.0:
		ship.clock = sim.time


# --- Fighting orders ----------------------------------------------------------------------------------

static func _patrol(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	if SimCombat.wants_out(ship) and _go_repair(sim, ship):
		return
	if not go_to_sector(sim, ship, order.sector) or SimCombat.look_around(sim, ship):
		return
	if ship.plan.get("arrived", false) and ship.docked_at < 0:
		ship.plan.arrived = false
		ship.wake = ship.clock + sim.rng.randf_range(8.0, 25.0)
		return
	ship.plan.arrived = true
	set_task(sim, ship, &"goto", -1, place_of_interest(sim, ship.sector_id) + _random_offset(sim, 1800.0))


## A gate, station or resource field, where there is something to see.
static func place_of_interest(sim: GalaxySim, sector_id: int) -> Vector3:
	var sector := sim.sectors[sector_id]
	var stations: Array = sim._sector_stations.get(sector_id, [])
	var pick := sim.rng.randi_range(0, sector.gates.size() + stations.size() + sector.resources.size() - 1)
	if pick < sector.gates.size():
		return sector.gates[pick].pos
	pick -= sector.gates.size()
	if pick < stations.size():
		return stations[pick].pos
	return sector.resources[pick - stations.size()].pos


static func _go_repair(sim: GalaxySim, ship: ShipState) -> bool:
	var station := nearest_station(sim, ship)
	if station == null or ship.docked_at >= 0:
		return false
	go_dock(sim, ship, station.id)
	return true


static func _escort(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	var ward: ShipState = sim.ships.get(order.get("ship", -1))
	if ward == null:
		if order.get("any", false):
			order.ship = _find_ward(sim, ship)
			ship.wake = ship.clock + 20.0
		else:
			finish_order(sim, ship)
		return
	if SimCombat.wants_out(ship) and _go_repair(sim, ship):
		return
	if not go_to_sector(sim, ship, ward.sector_id):
		return
	var attacker: ShipState = sim.ships.get(ward.attacker_id)
	if attacker != null and sim.time - ward.attacked_at < 20.0 and attacker != ship and SimCombat.can_attack(ship, attacker):
		set_task(sim, ship, &"attack", attacker.id, attacker.pos)
		return
	if SimCombat.look_around(sim, ship):
		return
	if ward.docked_at >= 0:
		if ship.docked_at < 0 and ship.pos.distance_squared_to(ward.pos) > 3000.0 * 3000.0:
			set_task(sim, ship, &"goto", ward.id, ward.pos + _random_offset(sim, 1500.0))
		return
	if ship.pos.distance_squared_to(ward.pos) < 6000.0 * 6000.0 and not ship.in_world:
		ship.pos = ward.pos + Vector3(200, 60, 200)  # in formation; nobody is there to see how
		ship.vel = ward.vel
		ship.wake = ship.clock + 3.0
		return
	# Aim ahead of the ward, it is moving at travel speed.
	set_task(sim, ship, &"goto", ward.id, ward.pos + ward.vel * 1.5 + _random_offset(sim, 300.0))
	ship.task.follow = true
	ship.wake = ship.clock + 1.0


## A big freighter of the escort's own faction, preferably in its sector.
static func _find_ward(sim: GalaxySim, ship: ShipState) -> int:
	var candidates := PackedInt32Array()
	var near := PackedInt32Array()
	for other in sim._ship_ring:
		if other.owner == ship.owner and other.ship_class in [&"drover", &"mule", &"quarry"]:
			candidates.append(other.id)
			if other.sector_id == ship.sector_id:
				near.append(other.id)
	if not near.is_empty():
		return near[sim.rng.randi() % near.size()]
	return candidates[sim.rng.randi() % candidates.size()] if not candidates.is_empty() else -1


static func _attack(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	var target: ShipState = sim.ships.get(order.ship)
	if target == null or target == ship:
		finish_order(sim, ship)
	elif SimCombat.wants_out(ship) and _go_repair(sim, ship):
		pass
	elif go_to_sector(sim, ship, target.sector_id):
		if target.docked_at < 0:
			set_task(sim, ship, &"attack", target.id, target.pos)
		elif ship.pos.distance_squared_to(target.pos) > 4000.0 * 4000.0:
			set_task(sim, ship, &"goto", -1, target.pos + _random_offset(sim, 2000.0))


## Pirates: hunt as a pack in a sector for a while, bring loot home, choose the next sector.
static func _raid(sim: GalaxySim, ship: ShipState) -> void:
	var loaded := GameData.cargo_volume(ship.cargo) > float(ship.def().cargo) * 0.4
	if ship.docked_at >= 0:
		for ware: StringName in ship.cargo.keys():
			if sell_all(sim, ship, ware) == 0:
				ship.cargo.erase(ware)
		if ship.plan.has("lie_low"):
			ship.plan.erase("lie_low")
			ship.wake = ship.clock + sim.rng.randf_range(300.0, 800.0)
			return
	elif loaded or SimCombat.wants_out(ship) or ship.plan.has("lie_low"):
		var den := _home_base(sim, ship)
		if den != null:
			go_dock(sim, ship, den.id)
			return
	var ground := SimFactions.hunting_ground(sim, ship)
	if ship.sector_id != ground:
		go_to_sector(sim, ship, ground)
		return
	if SimCombat.look_around(sim, ship):
		return
	if ship.plan.get("arrived", false) and ship.docked_at < 0:
		ship.plan.arrived = false
		ship.wake = ship.clock + sim.rng.randf_range(15.0, 40.0)
		return
	ship.plan.arrived = true
	# Gates are the best place to wait: everybody passes, and stations are far away.
	var gates := sim.sectors[ship.sector_id].gates
	var gate: Dictionary = gates[hash([ship.plan.slot, ship.orders[0].get("wing", 0)]) % gates.size()]
	set_task(sim, ship, &"goto", -1, gate.pos + _random_offset(sim, 2500.0))


static func _home_base(sim: GalaxySim, ship: ShipState) -> StationState:
	var hops := sim.hops_from(ship.sector_id)
	var best: StationState = null
	for station in sim._station_ring:
		if station.owner == ship.owner and station.is_built() and (best == null
				or int(hops.get(station.sector_id, 99)) < int(hops.get(best.sector_id, 99))):
			best = station
	return best


## An escorted freighter waits until its escort (the player) is there, but not forever.
static func _wait_for(sim: GalaxySim, ship: ShipState, order: Dictionary) -> void:
	var other: ShipState = sim.ships.get(order.ship)
	if not order.has("until"):
		order.until = sim.time + 600.0
	if other == null or sim.time > float(order.until) or (other.sector_id == ship.sector_id
			and (other.pos.distance_squared_to(ship.pos) < 8000.0 * 8000.0)):
		finish_order(sim, ship)


static func nearest_station(sim: GalaxySim, ship: ShipState) -> StationState:
	var hostile := sim.hostile_map(ship.owner)
	var best: StationState = null
	var best_distance := INF
	for station: StationState in sim._sector_stations.get(ship.sector_id, []):
		var distance := station.pos.distance_squared_to(ship.pos)
		if not hostile[station.owner] and station.is_built() and distance < best_distance:
			best = station
			best_distance = distance
	return best


static func _random_offset(sim: GalaxySim, radius: float) -> Vector3:
	return Vector3(sim.rng.randf_range(-1.0, 1.0), sim.rng.randf_range(-0.25, 0.25), sim.rng.randf_range(-1.0, 1.0)) * radius


# --- Helpers for queries --------------------------------------------------------------------------------

static func travel_time(sim: GalaxySim, speed: float, from_sector: int, from_pos: Vector3, to_sector: int, to_pos: Vector3) -> float:
	if from_sector == to_sector:
		return from_pos.distance_to(to_pos) / speed + LEG_TIME
	var first := sim.next_sector(from_sector, to_sector)
	var last := sim.next_sector(to_sector, from_sector)
	if first < 0 or last < 0:
		return INF
	var length := from_pos.distance_to(sim.sectors[from_sector].gate_to(first).pos) + sim.leg_length(from_sector, to_sector) \
		+ (sim.sectors[to_sector].gate_to(last).pos as Vector3).distance_to(to_pos)
	return length / speed + sim.jumps(from_sector, to_sector) * (LEG_TIME + JUMP_TIME) + LEG_TIME


static func eta(sim: GalaxySim, ship: ShipState) -> float:
	var speed := float(ship.def().travel_speed)
	var target: StationState = null
	if not ship.deal.is_empty():
		target = sim.stations.get(ship.deal.from if int(ship.deal.stage) == 0 else ship.deal.to)
	elif not ship.orders.is_empty() and ship.orders[0].type == &"dock":
		target = sim.stations.get(ship.orders[0].station)
	if target != null and target.id != ship.docked_at:
		return travel_time(sim, speed, ship.sector_id, ship.pos, target.sector_id, target.pos) + DOCK_TIME
	if not ship.orders.is_empty() and ship.orders[0].type == &"move":
		return travel_time(sim, speed, ship.sector_id, ship.pos, ship.orders[0].sector, ship.orders[0].pos)
	if ship.task.kind == &"idle" or not ship.task.has("pos"):
		return maxf(ship.wake - sim.time, 0.0)
	return ship.pos.distance_to(ship.task.pos) / speed


static func check_order(sim: GalaxySim, ship: ShipState, order: Dictionary) -> String:
	if ship.id != sim.player_ship_id and ship.pilot_name.is_empty():
		return "This ship has no pilot"
	match order.get("type", &""):
		&"hold":
			return ""
		&"move":
			return "" if sim.sectors.has(order.get("sector", -1)) and order.get("pos") is Vector3 else "No destination"
		&"dock":
			return sim.can_dock(ship.id, order.get("station", -1))
		&"trade":
			if not GameData.WARES.has(order.get("ware", &"")) or int(order.get("amount", 0)) <= 0:
				return "Choose a ware and an amount"
			for key: String in ["from", "to"]:
				if int(order.get(key, -1)) >= 0:
					var station: StationState = sim.stations.get(order[key])
					var refusal := sim.can_dock(ship.id, order[key])
					if not refusal.is_empty():
						return refusal
					if key == "from" and not station.sells(order.ware):
						return "%s does not sell %s" % [station.name, GameData.ware_name(order.ware)]
					if key == "to" and not station.buys(order.ware):
						return "%s does not buy %s" % [station.name, GameData.ware_name(order.ware)]
			return "" if int(order.get("from", -1)) >= 0 or int(order.get("to", -1)) >= 0 else "Choose a station"
		&"auto_trade":
			return "" if float(ship.def().cargo) >= 200.0 else "This ship is too small for a trade route"
		&"supply":
			return "" if sim.stations.has(order.get("station", -1)) else "No such station"
		&"mine":
			if float(GameData.SHIP_WORK[ship.ship_class].mine) <= 0.0:
				return "This ship has no mining equipment"
			return "Nothing to mine there" if find_field(sim.sectors.get(order.get("sector", -1)), order.get("ware", &"")).is_empty() else ""
		&"patrol":
			return "" if sim.sectors.has(order.get("sector", -1)) else "No such sector"
		&"escort", &"attack":
			return "" if sim.ships.has(order.get("ship", -1)) and int(order.ship) != ship.id else "No such ship"
	return "Unknown order"


static func order_text(sim: GalaxySim, order: Dictionary) -> String:
	var text: String = GameData.ORDER_NAMES.get(order.get("type", &""), "No orders")
	var station: StationState = sim.stations.get(order.get("station", order.get("to", -1)))
	var sector: SectorState = sim.sectors.get(order.get("sector", -1))
	var ship: ShipState = sim.ships.get(order.get("ship", -1))
	if order.has("ware") and order.ware != &"":
		text += ": " + GameData.ware_name(order.ware)
	if station != null:
		text += " to " + station.name
	if sector != null:
		text += " in " + sector.name
	if ship != null:
		text += " " + ship.name
	return text


static func status_text(sim: GalaxySim, ship: ShipState) -> String:
	if ship.docked_at >= 0:
		return "Docked at %s" % sim.stations[ship.docked_at].name
	match ship.task.kind:
		&"dock":
			return "Flying to %s" % sim.stations[ship.task.target_id].name
		&"gate":
			return "Heading for the gate to %s" % sim.sectors[ship.task.target_id].name
		&"attack":
			var target: ShipState = sim.ships.get(ship.task.target_id)
			return "Attacking %s" % (target.name if target != null else "a target")
		&"flee":
			return "Fleeing"
		&"mine":
			return "Mining"
		&"goto":
			return "Escorting" if ship.task.has("follow") else "In flight"
	if ship.plan.has("searching"):
		return "Looking for a trade"
	return "Waiting"
