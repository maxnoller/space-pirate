class_name SimEconomy
extends RefCounted
## Rules for stations: production, demand, budgets, shipyards and construction sites.
## Static functions on a GalaxySim, which holds all state.

const HOURS_STORED := 2.0
## Company stations are smaller, so that less of the player's money lies on their shelves.
const COMPANY_HOURS_STORED := 1.0
## Share of the gap to its budget a faction station closes per hour, from and to the faction's treasury.
const BUDGET_PULL := 0.8
const BUILD_TIME := 420.0
const MAX_QUEUE := 4


## Fills in what a new station trades, with half-full shelves.
static func set_up_market(sim: GalaxySim, s: StationState) -> void:
	var def := s.def()
	s.capacity = {}
	var fill := {}
	var hours := COMPANY_HOURS_STORED if s.owner == GalaxySim.PLAYER else HOURS_STORED
	if def.has("trader"):
		for ware: StringName in GameData.WARES:
			var legal := GameData.is_legal(ware)
			if legal or s.type == &"pirate_den":
				s.capacity[ware] = float(roundi(400000.0 / float(GameData.WARES[ware].avg)))
	for side: Dictionary in [def.produces, def.consumes]:
		for ware: StringName in side:
			s.capacity[ware] = maxf(maxf(float(side[ware]) * hours, 200.0), float(s.capacity.get(ware, 0.0)))
	var storage: Dictionary = def.get("storage", {})
	for ware: StringName in storage:
		s.capacity[ware] = storage[ware]
		fill[ware] = 0.75
	if s.type == &"habitat" and sim.sectors[s.sector_id].security <= 0.5:
		s.capacity.merge(GameData.BLACK_MARKET)
	for ware: StringName in s.capacity:
		s.stock[ware] = floorf(s.capacity[ware] * float(fill.get(ware, 0.5)) * sim.rng.randf_range(0.7, 1.2))
	s.budget = working_capital(s.type) if s.owner == GalaxySim.PLAYER else (6000000 if def.has("trader") else 1500000)
	s.credits = s.budget


## Credits a company station needs to keep its shelves of raw material filled.
static func working_capital(type: StringName) -> int:
	var total := 0.0
	var consumes: Dictionary = GameData.STATION_TYPES[type].consumes
	for ware: StringName in consumes:
		total += maxf(float(consumes[ware]) * COMPANY_HOURS_STORED, 200.0) * float(GameData.WARES[ware].avg)
	return maxi(ceili(total * 1.2 / 10000.0) * 10000, 50000)


static func update_station(sim: GalaxySim, s: StationState) -> void:
	var dt := sim.time - s.clock
	s.clock = sim.time
	if dt <= 0.0:
		return
	if not s.construction.is_empty():
		_construct(sim, s)
		return
	var def := s.def()
	_produce(s, def, dt / 3600.0)
	if def.has("yard") and not s.build_queue.is_empty():
		_work_yard(sim, s)
	if s.owner != GalaxySim.PLAYER:
		var move := roundi((s.budget - s.credits) * minf(BUDGET_PULL * dt / 3600.0, 1.0))
		s.credits += move
		sim.treasuries[s.owner] = int(sim.treasuries.get(s.owner, 0)) - move


static func _produce(s: StationState, def: Dictionary, hours: float) -> void:
	var produces: Dictionary = def.produces
	var consumes: Dictionary = def.consumes
	var stock := s.stock
	if produces.is_empty():
		# People and shipyards use up each ware on its own; what is missing is simply missed.
		var met := 0.0
		for ware: StringName in consumes:
			var have := float(stock.get(ware, 0.0))
			# Plenty is used up faster than the last crate; this keeps shelves away from both ends.
			var want := float(consumes[ware]) * hours * (0.5 + have / float(s.capacity[ware]))
			stock[ware] = maxf(have - want, 0.0)
			met += 1.0 if have >= want else have / maxf(want, 1.0e-9)
		s.efficiency = met / maxf(consumes.size(), 1.0)
		return
	var share := 1.0  # limited by the scarcest input and by free space
	for ware: StringName in consumes:
		share = minf(share, float(stock.get(ware, 0.0)) / (float(consumes[ware]) * hours))
	var room := 0.0
	for ware: StringName in produces:
		room = maxf(room, (float(s.capacity[ware]) - float(stock.get(ware, 0.0))) / (float(produces[ware]) * hours))
	var fill := 1.0
	for ware: StringName in produces:
		fill = minf(fill, float(stock.get(ware, 0.0)) / float(s.capacity[ware]))
	# Nobody works at full speed for a full store.
	share = clampf(minf(minf(share, room), (1.0 - fill) * 2.5), 0.0, 1.0)
	s.efficiency = lerpf(s.efficiency, share, minf(hours * 6.0, 1.0))
	if share <= 0.0:
		return
	for ware: StringName in consumes:
		stock[ware] = maxf(float(stock.get(ware, 0.0)) - float(consumes[ware]) * hours * share, 0.0)
	for ware: StringName in produces:
		stock[ware] = minf(float(stock.get(ware, 0.0)) + float(produces[ware]) * hours * share, float(s.capacity[ware]))


# --- Shipyards -----------------------------------------------------------------------------

## What this yard takes from its shelves for a ship. The breaker yards of the Red Wake make do without the finer parts.
static func yard_materials(s: StationState, ship_class: StringName) -> Dictionary:
	var out := GameData.ship_materials(ship_class)
	for ware: StringName in out.keys():
		if not s.capacity.has(ware):
			out.erase(ware)
	return out


## The first material that is short, or &"".
static func missing_material(s: StationState, materials: Dictionary) -> StringName:
	for ware: StringName in materials:
		if float(s.stock.get(ware, 0.0)) < float(materials[ware]):
			return ware
	return &""


static func take_materials(s: StationState, materials: Dictionary) -> void:
	for ware: StringName in materials:
		s.stock[ware] = float(s.stock[ware]) - float(materials[ware])


static func _work_yard(sim: GalaxySim, s: StationState) -> void:
	var job := s.build_queue[0]
	if float(job.finish_at) < 0.0:
		if missing_material(s, job.materials) == &"":
			take_materials(s, job.materials)
			job.finish_at = sim.time + GameData.ship_build_time(job.ship_class)
		elif s.build_queue.size() > 1:
			# Do not let one big order block the slipway: try the next one.
			s.build_queue.append(s.build_queue.pop_front())
		return
	if sim.time < float(job.finish_at):
		return
	s.build_queue.pop_front()
	var ship := sim.add_ship(job.ship_class, s.sector_id, s.pos, job.owner)
	ship.docked_at = s.id
	SimFactions.crew(sim, ship)
	ship.duty.assign(job.duty)
	ship.orders.assign(ship.duty.duplicate(true))
	ship.wake = sim.time + sim.rng.randf_range(10.0, 40.0)
	sim.count_stat(&"ships_built")


# --- Construction sites ----------------------------------------------------------------------

static func start_construction(sim: GalaxySim, s: StationState) -> void:
	var needs: Dictionary = s.def().build
	s.construction = {needs = needs.duplicate(), finish_at = -1.0}
	s.capacity = {}
	s.stock = {}
	for ware: StringName in needs:
		s.capacity[ware] = float(needs[ware])
		s.stock[ware] = 0.0
	sim.market_changed()
	sim.station_started.emit(s)


static func _construct(sim: GalaxySim, s: StationState) -> void:
	if float(s.construction.finish_at) < 0.0:
		for ware: StringName in s.construction.needs:
			if float(s.stock[ware]) < float(s.construction.needs[ware]):
				return
		s.construction.finish_at = sim.time + BUILD_TIME
		if s.owner == GalaxySim.PLAYER:
			sim.message.emit(&"company", "%s has all its materials and is being assembled" % s.name)
	elif sim.time >= float(s.construction.finish_at):
		s.construction = {}
		var credits := s.credits
		set_up_market(sim, s)
		if s.owner == GalaxySim.PLAYER:
			s.credits = credits
		for ware: StringName in s.stock:
			s.stock[ware] = 0.0
		s.reserved_in.clear()
		s.reserved_out.clear()
		sim.market_changed()
		if s.owner == GalaxySim.PLAYER and s.credits < s.budget / 2:
			sim.message.emit(&"company", "%s needs working capital: transfer about %d Cr" % [s.name, s.budget - s.credits])
		sim.station_built.emit(s)
		SimMissions.on_station_built(sim, s)
		sim.message.emit(&"company" if s.owner == GalaxySim.PLAYER else &"info",
			"%s is finished in %s" % [s.name, sim.sectors[s.sector_id].name])


## Fields drift back to their full size, so a galaxy never runs out of ore.
static func regrow_resources(sim: GalaxySim, seconds: float) -> void:
	for sector: SectorState in sim.sectors.values():
		for field in sector.resources:
			field.amount = minf(float(field.amount) + float(field.max) * 0.03 * seconds / 3600.0, float(field.max))
