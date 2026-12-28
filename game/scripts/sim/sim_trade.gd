class_name SimTrade
extends RefCounted
## Finding and reserving trades. Comparing every seller with every buyer is far too much for one
## tick, so ships queue up in `GalaxySim.trade_jobs` and one ware is searched per tick.

## Seconds of docking and loading that a run costs on top of flying.
const HANDLING := 95.0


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
	sim.trade_jobs.append({ship = ship.id, ware = 0, score = 0.0, deal = {}})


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
		job.ware += 1
		if int(job.ware) >= wares.size():
			sim.trade_jobs.pop_front()
			ship.plan.erase("searching")
			SimShips.deal_found(sim, ship, job.deal)


## Compares all sellers and buyers of one ware for this ship and keeps the best run in the job.
static func _search_ware(sim: GalaxySim, ship: ShipState, job: Dictionary, ware: StringName) -> void:
	var order := ship.orders[0]
	var is_player := ship.owner == GalaxySim.PLAYER
	if order.has("wares") and not order.wares.is_empty() and not order.wares.has(ware):
		return
	var pirate: bool = GameData.FACTIONS[ship.owner].has("pirate")
	if not GameData.is_legal(ware) and not pirate and not order.get("contraband", false):
		return
	var def := ship.def()
	var hold := int(ship.cargo_free() / float(GameData.WARES[ware].volume))
	if hold <= 0:
		return
	var speed := float(def.travel_speed)
	var hostile := sim.hostile_map(ship.owner)
	var only := int(order.get("station", -1))
	var home := int(order.get("home", -1))
	var hops := sim.hops_from(home if home >= 0 else ship.sector_id)
	var max_jumps := int(order.get("max_jumps", 3))
	# The buyers once, in flat arrays: they are compared with every seller.
	var buyers: Array[StationState] = []
	var prices := PackedInt32Array()
	var rooms := PackedInt32Array()
	var top_price := 0
	for b: StationState in sim.buyers_of(ware):
		if hostile[b.owner] or int(hops.get(b.sector_id, 99)) > max_jumps:
			continue
		var room := b.room(ware) - int(b.reserved_in.get(ware, 0))
		if room <= 0:
			continue
		var price := b.price(ware)
		buyers.append(b)
		prices.append(price)
		rooms.append(mini(room, int(b.credits / price)))
		top_price = maxi(top_price, price)
	if buyers.is_empty():
		return
	var min_profit := int(order.get("min_profit", 200))
	var best := float(job.score)
	for s: StationState in sim.sellers_of(ware):
		if hostile[s.owner] or int(hops.get(s.sector_id, 99)) > max_jumps:
			continue
		var cost := s.price(ware)
		var supply := only >= 0 and s.id != only
		if cost >= top_price and not supply:
			continue
		var have := mini(s.units(ware) - int(s.reserved_out.get(ware, 0)), hold)
		if is_player:
			have = mini(have, int(sim.credits / cost))
		if have <= 0:
			continue
		var fetch := travel_time(sim, speed, ship.sector_id, ship.pos, s.sector_id, s.pos)
		for i in buyers.size():
			var b := buyers[i]
			if b == s or (supply and b.id != only):
				continue
			var margin := prices[i] - cost
			if only >= 0:
				margin = maxi(margin, 1) + 4  # the station needs it, even if the run itself earns little
			elif margin <= 0:
				continue
			var amount := mini(have, rooms[i])
			var gain := margin * amount
			if amount <= 0 or (gain < min_profit and only < 0) or gain / (fetch + HANDLING) <= best:
				continue
			var score := gain / (fetch + HANDLING + travel_time(sim, speed, s.sector_id, s.pos, b.sector_id, b.pos))
			if score > best:
				best = score
				job.score = score
				job.deal = {ware = ware, amount = amount, from = s.id, to = b.id, stage = 0, cost = 0}


## The station where the ship gets the most per second for a ware in its hold, or null.
static func find_buyer(sim: GalaxySim, ship: ShipState, ware: StringName, max_jumps: int) -> StationState:
	var hostile := sim.hostile_map(ship.owner)
	var hops := sim.hops_from(ship.sector_id)
	var speed := float(ship.def().travel_speed)
	var amount := int(ship.cargo.get(ware, 0))
	var best: StationState = null
	var best_score := 0.0
	for b: StationState in sim.buyers_of(ware):
		if hostile[b.owner] or int(hops.get(b.sector_id, 99)) > max_jumps:
			continue
		var price := b.price(ware)
		var fits := mini(mini(amount, b.room(ware) - int(b.reserved_in.get(ware, 0))), int(b.credits / price))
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
				var amount := mini(have, mini(b.room(ware), int(b.credits / prices[i])))
				var profit := (prices[i] - cost) * amount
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
