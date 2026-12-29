class_name SimTrade
extends RefCounted
## Finding and reserving trades. Comparing every seller with every buyer is far too much for one
## tick, so ships queue up in `GalaxySim.trade_jobs` and one ware is searched per tick.

## Seconds of docking and loading that a run costs on top of flying.
const HANDLING := 112.0


# --- Reservations ----------------------------------------------------------------------------

## Promises the goods and the shelf space of `ship.deal`, so that ten freighters do not chase one load.
static func reserve(sim: GalaxySim, ship: ShipState) -> void:
	_book(sim, ship, 1)


static func clear_deal(sim: GalaxySim, ship: ShipState) -> void:
	if not ship.deal.is_empty():
		_book(sim, ship, -1)
		ship.deal = {}


static func _book(sim: GalaxySim, ship: ShipState, sign_: int) -> void:
	var deal := ship.deal
	if deal.is_empty():
		return
	var from: StationState = sim.stations.get(deal.from)
	var to: StationState = sim.stations.get(deal.to)
	if from != null and int(deal.stage) == 0:
		from.reserved_out[deal.ware] = maxi(int(from.reserved_out.get(deal.ware, 0)) + sign_ * int(deal.amount), 0)
	if to != null:
		to.reserved_in[deal.ware] = maxi(int(to.reserved_in.get(deal.ware, 0)) + sign_ * int(deal.amount), 0)


static func set_deal(sim: GalaxySim, ship: ShipState, deal: Dictionary) -> void:
	clear_deal(sim, ship)
	ship.deal = deal
	reserve(sim, ship)


## The goods are aboard (or fewer than planned): only the buyer's shelf space stays reserved.
static func picked_up(sim: GalaxySim, ship: ShipState, amount: int, cost: int) -> void:
	_book(sim, ship, -1)
	ship.deal.stage = 1
	ship.deal.amount = amount
	ship.deal.cost = cost
	_book(sim, ship, 1)


# --- Search --------------------------------------------------------------------------------------

static func enqueue(sim: GalaxySim, ship: ShipState) -> void:
	ship.plan.searching = true
	# An NPC looks at every other ware only: half the work, and not everybody finds the same bargain.
	var is_player := ship.owner == GalaxySim.PLAYER
	sim.trade_jobs.append({ship = ship.id, ware = 0 if is_player else sim.rng.randi() % 2, step = 1 if is_player else 2, score = 0.0, deal = {}})


static func process(sim: GalaxySim, budget: int) -> void:
	while budget > 0 and not sim.trade_jobs.is_empty():
		var job := sim.trade_jobs[0]
		var ship: ShipState = sim.ships.get(job.ship)
		if ship == null or not ship.plan.has("searching") or ship.orders.is_empty():
			sim.trade_jobs.pop_front()
			continue
		var wares := GameData.WARES.keys()
		budget -= 1
		_search_ware(sim, ship, job, wares[job.ware])
		job.ware += int(job.step)
		if int(job.ware) >= wares.size():
			sim.trade_jobs.pop_front()
			ship.plan.erase("searching")
			SimShips.deal_found(sim, ship, job.deal)


## Compares all sellers and buyers of one ware for this ship and keeps the best run in the job.
## This is the most expensive function of the simulation, hence the inlined prices and early exits.
static func _search_ware(sim: GalaxySim, ship: ShipState, job: Dictionary, ware: StringName) -> void:
	var order := ship.orders[0]
	var is_player := ship.owner == GalaxySim.PLAYER
	if order.has("wares") and not order.wares.is_empty() and not order.wares.has(ware):
		return
	var info: Dictionary = GameData.WARES[ware]
	if info.has("illegal") and not GameData.FACTIONS[ship.owner].has("pirate") and not order.get("contraband", false):
		return
	var def := ship.def()
	var hold := int(ship.cargo_free() / float(info.volume))
	if hold <= 0:
		return
	var speed := float(def.travel_speed)
	var hostile := sim.hostile_map(ship.owner)
	var only := int(order.get("station", -1))
	var home := int(order.get("home", -1))
	var hops := sim.hops_from(home if home >= 0 else ship.sector_id)
	var max_jumps := int(order.get("max_jumps", 3))
	var high := float(info.max)
	var slope := high - float(info.min)

	var sellers: Array[StationState] = []
	var costs := PackedInt32Array()
	var amounts := PackedInt32Array()
	var lowest := 1 << 30
	for s: StationState in sim.sellers_of(ware):
		if hostile[s.owner] or hops.get(s.sector_id, 99) > max_jumps:
			continue
		# What others have reserved counts as gone, so the price is the one this ship will meet.
		var stock: float = s.stock[ware] - s.reserved_out.get(ware, 0)
		var cost := roundi(high - slope * maxf(stock, 0.0) / float(s.capacity[ware]))
		var have := mini(int(stock), hold)
		if is_player:
			have = mini(have, int(sim.credits / cost))
		if have > 0:
			sellers.append(s)
			costs.append(cost)
			amounts.append(have)
			lowest = mini(lowest, cost)
	if sellers.is_empty():
		return

	var buyers: Array[StationState] = []
	var prices := PackedInt32Array()
	var rooms := PackedInt32Array()
	var drops := PackedFloat32Array()
	var top_price := 0
	for b: StationState in sim.buyers_of(ware):
		if hostile[b.owner] or hops.get(b.sector_id, 99) > max_jumps:
			continue
		var stock: float = b.stock[ware] + b.reserved_in.get(ware, 0)
		var capacity: float = b.capacity[ware]
		if stock >= capacity:
			continue
		var price := roundi(high - slope * stock / capacity)
		if price <= lowest and only < 0:
			continue
		var room := mini(int(capacity - stock), int(b.funds_for(ware) / price))
		if room > 0:
			buyers.append(b)
			prices.append(price)
			rooms.append(room)
			drops.append(slope / capacity)
			top_price = maxi(top_price, price)

	# Faction freighters leave small change to others, big ones more than small ones.
	var min_profit := int(order.get("min_profit", 200 if is_player else 500 + int(float(def.cargo) * 1.7)))
	var best := float(job.score)
	for j in sellers.size():
		var s := sellers[j]
		var cost := costs[j]
		var have := amounts[j]
		var supply := only >= 0 and s.id != only
		if not supply and (top_price - cost) * have / HANDLING <= best:
			continue
		var rise := slope / float(s.capacity[ware])  # how much one unit moves the price
		var before := HANDLING + travel_time(sim, speed, ship.sector_id, ship.pos, s.sector_id, s.pos)
		for i in buyers.size():
			var margin := prices[i] - cost
			if margin <= 0 and only < 0:
				continue
			var amount := mini(have, rooms[i])
			if only >= 0:
				if supply and buyers[i].id != only:
					continue
				margin = maxi(margin, 1) + 4  # the station needs it, even if the run itself earns little
			else:
				amount = mini(amount, maxi(int(margin / (rise + drops[i])), 1))  # more would only spoil the price
			var gain := amount * (margin - amount * 0.5 * (rise + drops[i])) if only < 0 else float(margin * amount)
			if gain / before <= best or (gain < min_profit and only < 0):
				continue
			var b := buyers[i]
			var score := gain / (before + travel_time(sim, speed, s.sector_id, s.pos, b.sector_id, b.pos))
			if score > best and b != s:
				best = score
				job.score = score
				job.deal = {ware = ware, amount = amount, from = s.id, to = b.id, stage = 0, cost = 0}


## The station where the ship gets the most per second for a ware in its hold, or null.
## Stations filled above `max_fill` (deliveries under way included) are left out.
static func find_buyer(sim: GalaxySim, ship: ShipState, ware: StringName, max_jumps: int, max_fill := 1.0) -> StationState:
	var hostile := sim.hostile_map(ship.owner)
	var hops := sim.hops_from(ship.sector_id)
	var speed := float(ship.def().travel_speed)
	var amount := int(ship.cargo.get(ware, 0))
	var best: StationState = null
	var best_score := 0.0
	for b: StationState in sim.buyers_of(ware):
		if hostile[b.owner] or int(hops.get(b.sector_id, 99)) > max_jumps:
			continue
		if float(b.stock[ware]) + int(b.reserved_in.get(ware, 0)) > float(b.capacity[ware]) * max_fill:
			continue
		var price := b.price(ware)
		var fits := mini(mini(amount, b.room(ware) - int(b.reserved_in.get(ware, 0))), int(b.funds_for(ware) / price))
		if fits <= 0:
			continue
		var score := fits * price / (HANDLING + travel_time(sim, speed, ship.sector_id, ship.pos, b.sector_id, b.pos))
		if score > best_score:
			best_score = score
			best = b
	return best


static func travel_time(sim: GalaxySim, speed: float, from_sector: int, from_pos: Vector3, to_sector: int, to_pos: Vector3) -> float:
	return SimShips.travel_time(sim, speed, from_sector, from_pos, to_sector, to_pos)


# --- For the UI -----------------------------------------------------------------------------------

static func best_trades(sim: GalaxySim, options: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ship: ShipState = sim.ships.get(options.get("ship", sim.player_ship_id))
	if ship == null:
		return out
	var limit := int(options.get("limit", 10))
	var max_jumps := int(options.get("max_jumps", 4))
	var hops := sim.hops_from(ship.sector_id)
	var hostile := sim.hostile_map(GalaxySim.PLAYER)
	var speed := float(ship.def().travel_speed)
	var worst := 0.0
	for ware: StringName in ([options.ware] if options.has("ware") else GameData.WARES.keys()):
		var hold := int(float(ship.def().cargo) / float(GameData.WARES[ware].volume))
		var slope := float(GameData.WARES[ware].max) - float(GameData.WARES[ware].min)
		var buyers: Array[StationState] = []
		var prices := PackedInt32Array()
		var top_price := 0
		for b: StationState in sim.buyers_of(ware):
			if not hostile[b.owner] and sim.sectors[b.sector_id].known and int(hops.get(b.sector_id, 99)) <= max_jumps:
				buyers.append(b)
				prices.append(b.price(ware))
				top_price = maxi(top_price, prices[-1])
		for s: StationState in sim.sellers_of(ware):
			if hostile[s.owner] or not sim.sectors[s.sector_id].known or int(hops.get(s.sector_id, 99)) > max_jumps:
				continue
			var cost := s.price(ware)
			var have := mini(mini(hold, s.units(ware)), int(sim.credits / cost))
			if have <= 0 or cost >= top_price:
				continue
			var fetch := travel_time(sim, speed, ship.sector_id, ship.pos, s.sector_id, s.pos)
			for i in buyers.size():
				var b := buyers[i]
				if prices[i] <= cost:
					continue
				var amount := mini(have, mini(b.room(ware), int(b.funds_for(ware) / prices[i])))
				var slip := slope / float(s.capacity[ware]) + slope / float(b.capacity[ware])
				amount = mini(amount, maxi(int((prices[i] - cost) / slip), 1))
				var profit := (b.bulk_price(ware, amount, false) - s.bulk_price(ware, amount, true)) * amount
				if b == s or profit <= 0 or profit / (fetch + HANDLING) <= worst:
					continue
				var seconds := fetch + HANDLING + travel_time(sim, speed, s.sector_id, s.pos, b.sector_id, b.pos)
				if profit / seconds <= worst:
					continue
				out.append({ware = ware, from = s.id, to = b.id, amount = amount, buy_price = cost, sell_price = prices[i],
					profit = profit, seconds = seconds, jumps = sim.jumps(s.sector_id, b.sector_id), per_hour = profit / seconds * 3600.0})
				if out.size() > limit * 4:
					out.sort_custom(_better_trade)
					out.resize(limit)
					worst = float(out[-1].per_hour) / 3600.0
	out.sort_custom(_better_trade)
	return out.slice(0, limit)


static func _better_trade(a: Dictionary, b: Dictionary) -> bool:
	return a.per_hour > b.per_hour


## Adds one value to the history of one ware; the wares take turns, so no tick has to look at every shelf.
static func log_next_price(sim: GalaxySim) -> void:
	var wares := GameData.WARES.keys()
	var ware: StringName = wares[sim._price_cursor % wares.size()]
	sim._price_cursor = (sim._price_cursor + 1) % wares.size()
	var lawful := GameData.is_legal(ware)
	var sum := 0
	var count := 0
	for station in sim._station_ring:
		if station.trades(ware) and (not lawful or not GameData.FACTIONS[station.owner].has("pirate")):
			sum += station.price(ware)
			count += 1
	if count == 0:
		return
	var values: PackedInt32Array = sim.price_log.get(ware, PackedInt32Array())
	values.append(roundi(float(sum) / count))
	if values.size() > GalaxySim.PRICES_KEPT:
		values = values.slice(values.size() - GalaxySim.PRICES_KEPT)
	sim.price_log[ware] = values


static func price_range(sim: GalaxySim, ware: StringName) -> Dictionary:
	var out := {min = 0, max = 0, avg = 0, cheapest = -1, dearest = -1, sellers = 0, buyers = 0}
	var sum := 0
	var count := 0
	var low := 1 << 30
	var high := 0
	for station in sim._station_ring:
		if not station.trades(ware) or not sim.sectors[station.sector_id].known:
			continue
		var price := station.price(ware)
		sum += price
		out.min = price if count == 0 else mini(out.min, price)
		out.max = maxi(out.max, price)
		count += 1
		if station.sells(ware):
			out.sellers += 1
			if price < low and station.units(ware) > 0:
				low = price
				out.cheapest = station.id
		if station.buys(ware):
			out.buyers += 1
			if price > high:
				high = price
				out.dearest = station.id
	if count > 0:
		out.avg = roundi(float(sum) / count)
	return out
