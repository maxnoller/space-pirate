extends "reference.gd"
## Whole galaxies over hours: a new game for each seed, then time in steps of different length and random
## commands and world reports in between, each written down with its answer. The Blood test repeats them and
## compares everything the simulation keeps at every checkpoint: as a hash per kind of thing, or with
## PARITY_FULL=1 byte by byte, which names the first field that differs.

enum { END, ADVANCE, CHECK, IN_WORLD, MOTION, DAMAGE, DESTROYED, DOCKED, UNDOCK, JUMP, COLLECTED, TASK_DONE,
	BUY, SELL, JETTISON, ORDERS, ADD_ORDER, BUY_SHIP, SELL_SHIP, REPAIR, SWITCH, RENAME, HIRE, DISMISS, TRANSFER,
	STATION_CREDITS, STATION_BUDGET, FINE, ACCEPT, ABANDON, TRACK, BUILD, REPUTATION }

const FACTIONS := [&"player", &"meridian", &"free_haulers", &"red_wake", &"halcyon", &"korrin"]
const DIFFICULTIES := [&"easy", &"normal", &"hard"]
const PALETTES := [&"ocean", &"ringed_gas", &"gas", &"terran", &"ice", &"desert", &"lava"]
const NEBULAE := [&"ember", &"jade", &"rust", &"gold", &"amber", &"pearl", &"violet", &"cobalt", &"teal", &"void", &"azure",
	&"aurora", &"crimson", &"iron", &"ash", &"magenta"]
const TOPICS := [&"trade", &"combat", &"company", &"mission", &"info"]
const CATEGORIES := [&"trade", &"ships", &"pilots", &"stations", &"missions", &"bounties", &"repairs", &"fines", &"other"]
const ORDERS_KNOWN := [&"hold", &"move", &"dock", &"trade", &"auto_trade", &"supply", &"mine", &"patrol", &"escort", &"attack",
	&"raid", &"wait_for"]
const TASKS := [&"idle", &"goto", &"dock", &"gate", &"attack", &"flee", &"mine"]
const MISSIONS := [&"deliver", &"courier", &"bounty", &"escort", &"supply", &"patrol", &"story"]
const STEPS := [&"dock", &"trade", &"fight", &"freighter", &"automate"]
const STATES := [&"offered", &"active", &"done", &"failed"]
const JOBS := [&"expansion", &"diplomacy", &"wars", &"company", &"resources", &"prices", &"mission_offers", &"factions", &"missions",
	&"hostility", &"recruits", &"wages", &"fleets"]
const STATS := [&"ships_lost", &"lost_fighter", &"lost_freighter", &"lost_miner", &"lost_escort", &"ships_built", &"ships_chartered",
	&"stations_founded", &"sectors_captured", &"trade_volume", &"player_kills", &"player_deaths", &"missions_done", &"unpaid"]

var full := OS.get_environment("PARITY_FULL") == "1"
var sim: GalaxySim
var wares: Dictionary = {}     # id -> index, in the order of the Blood enums
var classes: Dictionary = {}
var types: Dictionary = {}
var sector_index: Dictionary = {-1: -1}
var station_index: Dictionary = {}
## What the signals said, as [kind, value, text].
var events: Array = []
## What is compared, one kind of thing after the other.
var dump := StreamPeerBuffer.new()
var starts: Array[int] = []
var used: Dictionary = {}


func _initialize() -> void:
	for table: Array in [[wares, GameData.WARES], [classes, GameData.SHIP_CLASSES], [types, GameData.STATION_TYPES]]:
		for id: StringName in table[1]:
			table[0][id] = table[0].size()
	open("sim.bin")
	put_bool(full)
	var hours := clampf(cases / 100.0, 1.0, 12.0)
	var games := 3 if cases < 2000 else 10
	put_i64(games)
	for i in games:
		_play(i, hours)
	print("commands: ", used)
	close()


func _play(number: int, hours: float) -> void:
	var seed_value: int = [1, 7, 20261229][number] if number < 3 else rng.randi()
	var options := {seed = seed_value, credits = [25000, 40000000, 900000][number % 3], difficulty = DIFFICULTIES[(number + 1) % 3]}
	put_i64(options.seed)
	put_i64(options.credits)
	out.store_8((number + 1) % 3)
	sim = GalaxySim.new_game(options)
	sector_index = {-1: -1}
	for id: int in sim.sectors:
		sector_index[id] = sector_index.size() - 1
	station_index = {}
	events = []
	# Those that the 3D world and the screens listen to.
	sim.message.connect(func(about: StringName, text: String) -> void: events.append([0, TOPICS.find(about), text]))
	sim.credits_changed.connect(func(_now: int, delta: int, reason: String) -> void: events.append([1, delta, reason]))
	sim.ship_destroyed.connect(func(ship: ShipState, _by: StringName) -> void: events.append([2, ship.id, ""]))
	sim.ship_undocked.connect(func(ship: ShipState, _from: StationState) -> void: events.append([3, ship.id, ""]))
	sim.ship_orders_changed.connect(func(ship: ShipState) -> void: events.append([4, ship.id, ""]))
	sim.station_built.connect(func(station: StationState) -> void: events.append([5, _station(station.id), ""]))
	_check()
	var stretch := 0
	while sim.time < hours * 3600.0:
		# Now and then a few seconds of the real game's ticks, else longer ones.
		match rng.randi() % 4:
			0: _advance(1.0 / 60.0, 300)
			1: _advance(rng.randf_range(0.1, 1.0), 60)
			2: _advance(2.0, 60)
			3: _advance(rng.randf_range(2.0, 30.0), 10)
		for i in rng.randi() % 16:
			_do_something()
		stretch += 1
		if stretch % 12 == 0:
			_check()
	_check()
	out.store_8(END)
	var own := sim.stations_of(&"player")
	print("seed %d, %.1f h: %s, company: %d ships, %d of %d stations built, %d Cr" % [options.seed, sim.time / 3600.0, sim.stats,
		sim.ships_of(&"player").size(), own.filter(func(s: StationState) -> bool: return s.is_built()).size(), own.size(), sim.credits])


func _advance(seconds: float, times: int) -> void:
	out.store_8(ADVANCE)
	put_f64(seconds)
	put_i64(times)
	for i in times:
		sim.advance(seconds)


# --- Commands and reports -----------------------------------------------------------------------------------

func _say(text: String) -> void:
	var bytes := text.to_utf8_buffer()
	put_i64(bytes.size())
	out.store_buffer(bytes)


func _begin(op: int) -> void:
	out.store_8(op)
	used[op] = int(used.get(op, 0)) + 1


func _some(list: Array) -> Variant:
	return list[rng.randi() % list.size()]


func _some_station() -> int:
	# Mostly one of the player's sector.
	var near := sim.stations_in_sector(sim.player_ship().sector_id)
	return _some(near).id if not near.is_empty() and rng.randf() < 0.7 else _some(sim.stations.keys())


func _some_ship() -> ShipState:
	return _some(sim.ships_of(&"player")) if rng.randf() < 0.95 else _some(sim._ship_ring)


func _station(id: int) -> int:
	if station_index.size() != sim.stations.size() + 1:
		station_index = {-1: -1}
		for known: int in sim.stations:
			station_index[known] = station_index.size() - 1
	return station_index[id]


func _do_something() -> void:
	var player := sim.player_ship()
	var roll := rng.randi() % 100
	if roll < 30:
		_fly_player(player)
	elif roll < 50:
		_trade()
	elif roll < 62:
		_command_ship()
	elif roll < 80:
		_run_company(player)
	elif roll < 86:
		_missions()
	else:
		_world(player)


## The player's own ship is moved by the world alone: by reports.
func _fly_player(player: ShipState) -> void:
	if player.is_docked():
		if rng.randf() < 0.4:
			_undock(player.id)
		return
	if rng.randf() < 0.65:
		_dock(player.id, _some_station())
	else:
		_jump(player.id, _some(sim.sectors[player.sector_id].gates).to)


func _undock(id: int) -> void:
	_begin(UNDOCK)
	put_i64(id)
	sim.undock(id)
	_say("")


func _dock(id: int, station: int) -> void:
	_begin(DOCKED)
	put_i64(id)
	put_i64(_station(station))
	sim.report_docked(id, station)
	_say("")


func _jump(id: int, to: int) -> void:
	_begin(JUMP)
	put_i64(id)
	put_i64(sector_index[to])
	sim.report_gate_jump(id, to)
	_say("")


func _trade() -> void:
	var ship := _some_ship()
	var ware: StringName = _some(GameData.WARES.keys())
	var amount := rng.randi_range(0, 200)
	if ship.is_docked() and rng.randf() < 0.9:
		var station := sim.stations[ship.docked_at]
		ware = _some(station.capacity.keys())
		if not ship.cargo.is_empty() and rng.randf() < 0.6:
			ware = _some(ship.cargo.keys())
			amount = ceili(int(ship.cargo[ware]) * rng.randf_range(0.2, 1.1))
	var op: int = [BUY, BUY, SELL, SELL, SELL, JETTISON][rng.randi() % 6]
	if op == JETTISON and rng.randf() < 0.7:
		return
	_begin(op)
	put_i64(ship.id)
	put_i64(wares[ware])
	put_i64(amount)
	match op:
		BUY: _say(sim.buy(ship.id, ware, amount))
		SELL: _say(sim.sell(ship.id, ware, amount))
		JETTISON: _say(sim.jettison(ship.id, ware, amount))


func _some_order() -> Dictionary:
	var sector: int = _some(sim.sectors.keys())
	match rng.randi() % 11:
		0:
			return {type = &"hold"}
		1:
			return {type = &"move", sector = sector, pos = some_vec3(12000.0)}
		2:
			return {type = &"dock", station = _some_station()}
		3:
			var order := {type = &"trade", ware = _some(GameData.WARES.keys()), amount = rng.randi_range(0, 300)}
			for i in 30:
				# Something that can work, usually.
				var from: StationState = sim.stations[_some_station()]
				order.ware = _some(from.capacity.keys())
				var buyers := sim.buyers_of(order.ware)
				if from.sells(order.ware) and not buyers.is_empty():
					order.from = from.id
					order.to = _some(buyers).id
					break
			if rng.randf() < 0.1:
				order.erase("from")
			if rng.randf() < 0.1:
				order.erase("to")
			return order
		4, 5, 6:
			return {type = &"auto_trade"}.merged(_some_route())
		7:
			var own := sim.stations_of(&"player")
			return {type = &"supply", station = _some_station() if own.is_empty() else _some(own).id}.merged(_some_route())
		8:
			var order := {type = &"mine", sector = sector, ware = &"" if rng.randf() < 0.3 else _some([&"ore", &"ice", &"gas", &"silicates"]),
				max_jumps = rng.randi_range(1, 5)}
			if rng.randf() < 0.3:
				order.station = _some_station()
			return order
		9:
			return {type = &"patrol", sector = sector, home = sector, fleet = false}
	return {type = _some([&"escort", &"attack"]), ship = _some(sim._ship_ring).id, any = false}


func _some_route() -> Dictionary:
	var route := {max_jumps = rng.randi_range(1, 6)}
	if rng.randf() < 0.3:
		route.home = _some(sim.sectors.keys())
	if rng.randf() < 0.3:
		route.min_profit = rng.randi_range(0, 5000)
	if rng.randf() < 0.3:
		route.wares = [_some(GameData.WARES.keys()), _some(GameData.WARES.keys())]
	if rng.randf() < 0.3:
		route.contraband = true
	return route


func _command_ship() -> void:
	var ship := _some_ship()
	var order := _some_order()
	if rng.randf() < 0.6:
		var orders: Array[Dictionary] = []
		if rng.randf() < 0.95:
			orders.append(order)
		_begin(ORDERS)
		put_i64(ship.id)
		put_i64(orders.size())
		if not orders.is_empty():
			_order(out, order)
		_say(sim.set_orders(ship.id, orders))
	else:
		_begin(ADD_ORDER)
		put_i64(ship.id)
		_order(out, order)
		_say(sim.add_order(ship.id, order))


func _run_company(player: ShipState) -> void:
	var ship := _some_ship()
	var station := _some_station() if not player.is_docked() or rng.randf() < 0.3 else player.docked_at
	match rng.randi() % 16:
		0, 1, 2:
			var ship_class: StringName = _some(GameData.SHIP_CLASSES.keys())
			var yards := sim.stations.values().filter(func(s: StationState) -> bool: return s.def().has("yard"))
			if rng.randf() < 0.8:
				station = _some(yards).id
			if rng.randf() < 0.5:
				ship_class = _some([&"tern", &"mule", &"burrow"])
			_begin(BUY_SHIP)
			put_i64(_station(station))
			put_i64(classes[ship_class])
			_say(sim.buy_ship(station, ship_class))
		3:
			if rng.randf() < 0.3:
				_begin(SELL_SHIP)
				put_i64(ship.id)
				_say(sim.sell_ship(ship.id))
		4:
			_begin(REPAIR)
			put_i64(ship.id)
			_say(sim.repair_ship(ship.id))
		5:
			_begin(SWITCH)
			put_i64(ship.id)
			_say(sim.switch_ship(ship.id))
		6:
			_begin(RENAME)
			put_i64(ship.id)
			var new_name: String = _some(["", "  ", " Wayfarer ", "Överraskning", "A name that is far too long to be shown on any screen"])
			_say(new_name)
			_say(sim.rename_ship(ship.id, new_name))
		7, 8, 9, 10:
			for other in sim.ships_of(&"player"):
				if other.pilot_name.is_empty() and other != player:
					ship = other
			var pilot: int = -1 if rng.randf() < 0.5 or sim.recruits.is_empty() else _some(sim.recruits).id
			_begin(HIRE)
			put_i64(ship.id)
			put_i64(pilot)
			_say(sim.hire_pilot(ship.id, pilot))
		11:
			if rng.randf() < 0.3:
				_begin(DISMISS)
				put_i64(ship.id)
				_say(sim.dismiss_pilot(ship.id))
		12:
			var ware: StringName = _some(GameData.WARES.keys() if ship.cargo.is_empty() else ship.cargo.keys())
			var to := _some_ship()
			var amount := rng.randi_range(0, 60)
			_begin(TRANSFER)
			put_i64(ship.id)
			put_i64(to.id)
			put_i64(wares[ware])
			put_i64(amount)
			_say(sim.transfer_cargo(ship.id, to.id, ware, amount))
		13:
			var own := sim.stations_of(&"player")
			if not own.is_empty() and rng.randf() < 0.9:
				station = _some(own).id
			if rng.randf() < 0.7:
				var amount := rng.randi_range(-100000, 400000)
				_begin(STATION_CREDITS)
				put_i64(_station(station))
				put_i64(amount)
				_say(sim.transfer_station_credits(station, amount))
			else:
				var budget := rng.randi_range(-100, 500000)
				_begin(STATION_BUDGET)
				put_i64(_station(station))
				put_i64(budget)
				_say(sim.set_station_budget(station, budget))
		14:
			var faction: StringName = _some(FACTIONS)
			_begin(FINE)
			put_i64(FACTIONS.find(faction))
			_say(sim.settle_fine(faction))
		15:
			var type: StringName = _some(GameData.STATION_TYPES.keys())
			var sector: int = _some(sim.sectors.keys())
			var pos := some_vec3(20000.0)
			_begin(BUILD)
			put_i64(types[type])
			put_i64(sector_index[sector])
			put_vec3(pos)
			_say(sim.build_station(type, sector, pos))


func _missions() -> void:
	if sim.missions.is_empty():
		return
	var id: int = _some(sim.missions).id
	match rng.randi() % 8:
		0:
			_begin(ABANDON)
			put_i64(id)
			_say(sim.abandon_mission(id))
		1:
			_begin(TRACK)
			put_i64(id)
			sim.track_mission(id)
			_say("")
		_:
			_begin(ACCEPT)
			put_i64(id)
			_say(sim.accept_mission(id))


## What the 3D world reports about ships of the loaded sector.
func _world(player: ShipState) -> void:
	var near := sim.ships_in_sector(player.sector_id)
	var ship: ShipState = _some(near)
	if not ship.in_world:
		_begin(IN_WORLD)
		put_i64(ship.id)
		put_bool(true)
		_say("")
		ship.in_world = true
		return
	match rng.randi() % 9:
		0, 1:
			var pos: Vector3 = ship.task.get("pos", some_vec3(9000.0)) + some_vec3(200.0)
			var vel := some_vec3(300.0)
			var rot := some_basis().get_rotation_quaternion()
			_begin(MOTION)
			put_i64(ship.id)
			put_vec3(pos)
			put_vec3(vel)
			_quat(out, rot)
			sim.report_motion(ship.id, pos, vel, rot)
			_say("")
		2, 3:
			var attacker: int = _some(near).id if rng.randf() < 0.9 else -1
			var hull := rng.randf_range(0.05, 1.0)
			var shield := rng.randf()
			_begin(DAMAGE)
			put_i64(ship.id)
			put_f64(hull)
			put_f64(shield)
			put_i64(attacker)
			sim.report_damage(ship.id, hull, shield, attacker)
			_say("")
		4:
			var killer: int = _some(near).id
			if killer == ship.id:
				killer = -1
			_begin(DESTROYED)
			put_i64(ship.id)
			put_i64(killer)
			sim.report_destroyed(ship.id, killer)
			_say("")
		5:
			var ware: StringName = _some([&"ore", &"ice", &"salvage"])
			var units := rng.randi_range(-1, 20)
			_begin(COLLECTED)
			put_i64(ship.id)
			put_i64(wares[ware])
			put_i64(units)
			put_i64(sim.report_collected(ship.id, ware, units))
			_say("")
		6, 7:
			match ship.task.kind:
				&"dock":
					_dock(ship.id, ship.task.target_id)
				&"gate":
					_jump(ship.id, ship.task.target_id)
				_:
					_begin(TASK_DONE)
					put_i64(ship.id)
					sim.report_task_done(ship.id)
					_say("")
		8:
			if rng.randf() < 0.2:
				var faction: StringName = _some(FACTIONS)
				var delta := rng.randf_range(-0.3, 0.3)
				_begin(REPUTATION)
				put_i64(FACTIONS.find(faction))
				put_f64(delta)
				sim.change_reputation(faction, delta)
				_say("")
	for other: ShipState in sim._ship_ring:
		if other.in_world and other.sector_id != sim.player_ship().sector_id:
			_begin(IN_WORLD)
			put_i64(other.id)
			put_bool(false)
			_say("")
			other.in_world = false


# --- Checkpoints --------------------------------------------------------------------------------------------

## One kind of thing is finished: write down what is compared.
func _section() -> void:
	var bytes := dump.data_array
	if full:
		put_i64(starts.size())
		for i in starts.size():
			var end := starts[i + 1] if i + 1 < starts.size() else bytes.size()
			put_i64(end - starts[i])
			out.store_buffer(bytes.slice(starts[i], end))
	else:
		put_i64(starts.size())
		var hasher := HashingContext.new()
		hasher.start(HashingContext.HASH_SHA256)
		if not bytes.is_empty():
			hasher.update(bytes)
		out.store_buffer(hasher.finish().slice(0, 8))
	dump = StreamPeerBuffer.new()
	starts = []


func _thing() -> void:
	starts.append(dump.get_position())


func _i(value: int) -> void:
	dump.put_64(value)


func _f(value: float) -> void:
	dump.put_double(value)


func _v(v: Vector3) -> void:
	_vector(dump, v)


func _s(text: String) -> void:
	dump.put_utf8_string(text)


func _b(value: bool) -> void:
	dump.put_64(1 if value else 0)


func _vector(to: Variant, v: Vector3) -> void:
	if to is FileAccess:
		put_vec3(v)
		return
	to.put_float(v.x)
	to.put_float(v.y)
	to.put_float(v.z)


func _quat(to: Variant, q: Quaternion) -> void:
	_vector(to, Vector3(q.x, q.y, q.z))
	if to is FileAccess:
		put_f32(q.w)
	else:
		to.put_float(q.w)


func _number(to: Variant, value: int) -> void:
	if to is FileAccess:
		to.store_64(value)
	else:
		to.put_64(value)


## The same fields for every order; what does not apply is -1.
func _order(to: Variant, order: Dictionary) -> void:
	_number(to, ORDERS_KNOWN.find(order.type))
	_number(to, sector_index[order.get("sector", order.get("home", -1) if order.type != &"patrol" else -1)])
	_number(to, _station(order.get("station", -1)))
	_number(to, wares[order.ware] if order.get("ware", &"") != &"" else -1)
	_number(to, order.get("amount", -1))
	_number(to, _station(order.get("from", -1)))
	_number(to, _station(order.get("to", -1)))
	_number(to, order.get("max_jumps", -1 if order.type != &"supply" and order.type != &"auto_trade" else 3))
	_number(to, order.get("min_profit", -1))
	var bits := 0
	for ware: StringName in order.get("wares", []):
		bits |= 1 << int(wares[ware])
	_number(to, bits)
	_number(to, 1 if order.get("contraband", false) else 0)
	_number(to, order.get("ship", -1))
	_number(to, 1 if order.get("any", false) else 0)
	_number(to, sector_index[order.home] if order.type == &"patrol" else -1)
	_number(to, 1 if order.get("fleet", false) else 0)
	_number(to, order.get("wing", -1))
	_vector(to, order.get("pos", Vector3.ZERO))
	var until: float = order.get("until", -1.0)
	if to is FileAccess:
		put_f64(until)
	else:
		_f(until)


func _duty(list: Array) -> void:
	_b(not list.is_empty())
	if not list.is_empty():
		_order(dump, list[0])


func _check() -> void:
	out.store_8(CHECK)
	put_f64(sim.time)
	_dump_galaxy()
	_dump_sectors()
	_dump_stations()
	_dump_ships()
	_dump_missions()
	_dump_books()
	_dump_waiting()
	_dump_answers()
	for event: Array in events:
		_thing()
		_i(event[0])
		_i(event[1])
		_s(event[2])
	_section()
	events.clear()


func _dump_galaxy() -> void:
	_thing()
	_i(sim.rng.state)
	_i(sim._next_id)
	_i(sim.credits)
	_i(sim.player_ship_id)
	_i(_station(sim.last_station_id))
	_i(sim.tracked_mission_id)
	_f(sim._ship_credit)
	_i(sim._ship_cursor)
	_f(sim._station_credit)
	_i(sim._station_cursor)
	_i(sim._price_cursor)
	_thing()
	for key: StringName in STATS:
		_i(sim.stats.get(key, 0))
	_thing()
	for job: StringName in JOBS:
		_f(sim._due.get(job, 0.0))
	for a: StringName in FACTIONS.slice(1):
		_thing()
		_f(sim.reputation[a])
		_i(sim.treasuries[a])
		for b: StringName in FACTIONS.slice(1):
			_f(0.0 if a == b else sim.relations[a][b])
	_section()


func _dump_sectors() -> void:
	for sector: SectorState in sim.sectors.values():
		_thing()
		_s(sector.name)
		_f(sector.map_pos.x)
		_f(sector.map_pos.y)
		_f(sector.radius)
		_i(FACTIONS.find(sector.owner))
		_f(sector.security)
		_i(sector.gates.size())
		for gate in sector.gates:
			_i(sector_index[gate.to])
			_v(gate.pos)
		_i(sector.resources.size())
		for field in sector.resources:
			_i(wares[field.ware])
			_v(field.pos)
			_f(field.radius)
			_f(field.amount)
			_f(field.max)
		_i(sector.look.seed)
		_v(Vector3(sector.look.sun_color.r, sector.look.sun_color.g, sector.look.sun_color.b))
		_i(PALETTES.find(sector.look.planet_palette))
		_i(NEBULAE.find(sector.look.nebula))
		_f(sector.look.belt_density)
		_b(sector.core)
		_f(sector.control)
		_b(sector.known)
		_f(sector.alarm_time)
		var stations: Array = sim._sector_stations.get(sector.id, [])
		_i(stations.size())
		for station: StationState in stations:
			_i(_station(station.id))
		var ships: Array = sim._sector_ships.get(sector.id, [])
		_i(ships.size())
		for ship: ShipState in ships:
			_i(ship.id)
	_section()


func _dump_stations() -> void:
	for station: StationState in sim.stations.values():
		_thing()
		_s(station.name)
		_i(types[station.type])
		_i(sector_index[station.sector_id])
		_v(station.pos)
		_i(FACTIONS.find(station.owner))
		_i(station.credits)
		_i(station.budget)
		_f(station.efficiency)
		_i(station.earned)
		_i(station.spent)
		_f(station.clock)
		var phase := 2
		if not station.construction.is_empty():
			phase = 0 if float(station.construction.finish_at) < 0.0 else 1
		_i(phase)
		_f(station.construction.finish_at if phase == 1 else 0.0)
		_i(station.capacity.size())
		for ware: StringName in station.capacity:
			_i(wares[ware])
			_f(station.stock[ware])
			_f(station.capacity[ware])
			_i(station.reserved_in.get(ware, 0))
			_i(station.reserved_out.get(ware, 0))
		_i(station.build_queue.size())
		for job in station.build_queue:
			_i(classes[job.ship_class])
			_i(FACTIONS.find(job.owner))
			_f(job.finish_at)
			_duty(job.duty)
	_section()


func _dump_ships() -> void:
	for ship: ShipState in sim._ship_ring:
		_thing()
		_i(ship.id)
		_s(ship.name)
		_i(classes[ship.ship_class])
		_i(FACTIONS.find(ship.owner))
		_s(ship.pilot_name)
		_f(ship.pilot_skill)
		_i(ship.pilot_wage)
		_i(sector_index[ship.sector_id])
		_i(_station(ship.docked_at))
		_f(ship.hull)
		_f(ship.shield)
		_f(ship.clock)
		_f(ship.wake)
		_f(ship.next_scan)
		_b(ship.in_world)
		_v(ship.pos)
		_v(ship.vel)
		_quat(dump, ship.rot)
		_dump_task(ship)
		_i(ship.orders.size())
		for order in ship.orders:
			_order(dump, order)
		_duty(ship.duty)
		_i(ship.cargo.size())
		for ware: StringName in ship.cargo:
			_i(wares[ware])
			_i(ship.cargo[ware])
		_b(not ship.deal.is_empty())
		if not ship.deal.is_empty():
			_dump_deal(ship.deal)
		_b(ship.plan.has("begun"))
		_b(ship.plan.has("searching"))
		_b(ship.plan.get("arrived", false))
		_b(ship.plan.has("lie_low"))
		_v(ship.plan.get("spot", Vector3.ZERO))
		_f(ship.plan.get("dug", 0.0))
		_i(ship.plan.get("slot", -1))
		_i(sector_index[ship.plan.get("ground", -1)])
		_i(ship.attacker_id)
		_f(ship.attacked_at)
		_i(ship.profit)
		_i(ship.trips)
		_i(ship.kills)
		_i(ship.history.size())
		for entry in ship.history:
			_f(entry.time)
			_i(1 if entry.kind == &"sell" else 0)
			_i(wares[entry.ware])
			_i(entry.amount)
			_i(entry.price)
			_i(_station(entry.station))
	_section()


func _dump_task(ship: ShipState) -> void:
	var task := ship.task
	_i(TASKS.find(task.kind))
	if task.kind == &"idle":
		return
	_v(task.pos)
	var target: int = task.get("target_id", -1)
	match task.kind:
		&"goto": _i(target if task.has("follow") else -1)
		&"dock", &"flee": _i(_station(target))
		&"gate": _i(sector_index[target])
		&"attack": _i(target)
		&"mine": _i(-1)
	_b(task.has("landing"))
	_i(sector_index[task.get("gate", -1)])


func _dump_deal(deal: Dictionary) -> void:
	_i(wares[deal.ware])
	_i(deal.amount)
	_i(_station(deal.from))
	_i(_station(deal.to))
	_i(deal.stage)
	_i(deal.cost)


func _dump_missions() -> void:
	for m in sim.missions:
		_thing()
		_i(m.id)
		_i(MISSIONS.find(m.type))
		_i(STEPS.find(m.get("step", &"")))
		_s(m.title)
		_s(m.text)
		_i(STATES.find(m.state))
		_i(m.reward)
		_i(FACTIONS.find(m.faction))
		_f(m.rep)
		_i(_station(m.station))
		_i(sector_index[m.sector])
		_i(m.ship)
		_i(wares.get(m.ware, -1))
		_f(m.progress)
		_f(m.goal)
		_f(m.expires)
		_f(m.time_limit)
		_f(m.deadline)
		_f(m.get("total", 0.0))
		_f(m.get("checked", -1.0))
		_f(m.finished)
	_section()


func _dump_books() -> void:
	for entry in sim.ledger:
		_thing()
		_f(entry.time)
		_i(entry.delta)
		_s(entry.reason)
		_i(CATEGORIES.find(entry.category))
	for bucket in sim.ledger_buckets:
		_thing()
		_i(bucket.slot)
		for category: StringName in CATEGORIES:
			_i(bucket.income.get(category, 0))
			_i(bucket.expense.get(category, 0))
	for ware: StringName in GameData.WARES:
		_thing()
		var prices := sim.price_history(ware)
		_i(prices.size())
		for price in prices:
			_i(price)
	_section()


func _dump_waiting() -> void:
	for job in sim.trade_jobs:
		_thing()
		_i(job.ship)
		_i(job.ware)
		_i(job.step)
		_f(job.score)
		_b(not job.deal.is_empty())
		if not job.deal.is_empty():
			_dump_deal(job.deal)
	for request in sim.rebuilds:
		_thing()
		_i(classes[request.ship_class])
		_i(FACTIONS.find(request.owner))
		_f(request.since)
		_duty(request.duty)
	for recruit in sim.recruits:
		_thing()
		_i(recruit.id)
		_s(recruit.name)
		_f(recruit.skill)
		_i(recruit.wage)
		_i(recruit.fee)
	_section()


## What the screens ask for. None of it changes anything.
func _dump_answers() -> void:
	var player := sim.player_ship()
	_thing()
	_i(sim.company_value())
	for seconds: float in [600.0, 3600.0, 86400.0]:
		var totals := sim.ledger_totals(seconds)
		_i(totals.income)
		_i(totals.expense)
		for category: StringName in CATEGORIES:
			_i(totals.by_category.get(category, 0))
	for value in sim.ledger_series(24):
		_i(value)
	for faction: StringName in FACTIONS:
		_thing()
		var info := sim.faction_info(faction)
		for key: String in ["sectors", "stations", "ships", "freighters", "miners", "warships", "treasury", "fine"]:
			_i(info[key])
		for list: Array in [info.allies, info.enemies]:
			_i(list.size())
			for other: StringName in list:
				_i(FACTIONS.find(other))
	for ware: StringName in GameData.WARES:
		_thing()
		var span := sim.price_range(ware)
		for value: int in [span.min, span.max, span.avg, _station(span.cheapest), _station(span.dearest), span.sellers, span.buyers]:
			_i(value)
	for options: Dictionary in [{}, {limit = 3, max_jumps = 7}, {ware = &"food"}, {ship = sim._ship_ring[-1].id, limit = 5}]:
		_thing()
		var trades := sim.best_trades(options)
		_i(trades.size())
		for run in trades:
			for value: int in [wares[run.ware], _station(run.from), _station(run.to), run.amount, run.buy_price, run.sell_price, run.profit, run.jumps]:
				_i(value)
			_f(run.seconds)
			_f(run.per_hour)
	for m in sim.missions:
		_thing()
		var target := sim.mission_target(m.id)
		_i(sector_index[target.get("sector", -1)])
		_v(target.get("pos", Vector3.ZERO))
		_i(_station(target.get("station", -1)))
		_i(target.get("ship", -1))
	for ship: ShipState in sim._ship_ring:
		_thing()
		_s(sim.ship_status(ship.id))
		_f(sim.eta(ship.id))
		_i(sim.resale_value(ship.id))
		_i(sim.repair_cost(ship.id))
		var nearest := sim.nearest_station(ship)
		_i(-1 if nearest == null else _station(nearest.id))
		_i(ship.orders.size())
		for order in ship.orders:
			_s(sim.order_text(order))
	for station: StationState in sim.stations.values():
		_thing()
		_s(sim.can_dock(player.id, station.id))
		var offers := sim.ships_for_sale(station.id)
		_i(offers.size())
		for offer in offers:
			_i(classes[offer.ship_class])
			_i(offer.price)
			_s(offer.reason)
		for ware: StringName in station.capacity:
			_i(1 if station.sells(ware) else 0)
			_i(1 if station.buys(ware) else 0)
			_i(station.price(ware))
			_i(station.bulk_price(ware, 500, true))
			_i(station.bulk_price(ware, 500, false))
	for type: StringName in GameData.STATION_TYPES:
		_thing()
		var cost := sim.station_cost(type)
		_i(cost.total)
		_i(cost.capital)
		_i(cost.materials.size())
		for ware: StringName in cost.materials:
			_i(wares[ware])
			_i(cost.materials[ware])
		_s(sim.can_build_at(type, player.sector_id, Vector3(0, 9000, 0)))
	for sector: SectorState in sim.sectors.values():
		_thing()
		_i(sim.jumps(player.sector_id, sector.id))
		for step in sim.find_route(player.sector_id, sector.id):
			_i(sector_index[step])
		_f(sim.travel_time(&"mule", player.sector_id, player.pos, sector.id, Vector3(100, 200, -3000)))
		for pos: Vector3 in [Vector3.ZERO, Vector3(9000, 0, 0), Vector3(0, 4000, -12000), Vector3(0, 0, sector.radius * 0.9)]:
			_s(sim.can_build_at(&"refinery", sector.id, pos))
	_section()
