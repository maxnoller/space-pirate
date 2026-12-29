class_name NewGameOptions
extends RefCounted
## The choices of the New Game page and what they mean for the simulation.

const DIFFICULTIES: Array[Dictionary] = [
	{id = &"relaxed", label = "Relaxed", credits = 60000, text = "Plenty of money to begin with. Good for finding your way around."},
	{id = &"standard", label = "Standard", credits = 25000, text = "Enough for a first load of cargo and a few mistakes."},
	{id = &"hard", label = "Hard", credits = 6000, text = "Almost broke. The first trades have to work."},
]

const SCENARIOS: Array[Dictionary] = [
	{id = &"pilot", label = "Free pilot", share = 1.0, fleet = "Marlin fighter",
		text = "One fighter, no obligations. You begin near Lantern Station in the best guarded sector."},
	{id = &"hauler", label = "Small hauler", share = 0.4, fleet = "Marlin fighter, Mule freighter",
		text = "A Mule freighter already trades for you, but most of your money went into buying it."},
	{id = &"frontier", label = "Lawless edge", share = 2.0, fleet = "Marlin fighter",
		text = "You begin by the gate of a sector that nobody polices, with twice the money and hostile neighbours."},
]


static func find(list: Array[Dictionary], id: StringName) -> Dictionary:
	for entry in list:
		if entry.id == id:
			return entry
	return list[0]


static func difficulty_choices() -> Array:
	var out: Array = []
	for entry in DIFFICULTIES:
		out.append([entry.id, entry.label])
	return out


static func starting_credits(difficulty: StringName, scenario: StringName) -> int:
	return roundi(find(DIFFICULTIES, difficulty).credits * find(SCENARIOS, scenario).share / 1000.0) * 1000


## options: {seed: int, name: String, difficulty: StringName, scenario: StringName}
static func start(options: Dictionary) -> void:
	var difficulty: StringName = options.get("difficulty", Settings.get_value(&"gameplay/difficulty"))
	var scenario: StringName = options.get("scenario", &"pilot")
	Game.new_game({seed = options.get("seed", 1), difficulty = difficulty, scenario = scenario,
		credits = starting_credits(difficulty, scenario)})
	var sim := Game.sim
	var ship := sim.player_ship()
	if ship == null:
		return
	ship.pilot_name = options.get("name", "")
	match scenario:
		&"hauler":
			var hauler := sim.add_ship(&"mule", ship.sector_id, ship.pos + Vector3(300, 40, 500), &"player", "First Haul")
			var orders: Array[Dictionary] = [{type = &"auto_trade", max_jumps = 2}]
			sim.set_orders(hauler.id, orders)
		&"frontier":
			var wildest: SectorState = sim.sectors.values().reduce(func(a: SectorState, b: SectorState) -> SectorState:
				return b if b.security < a.security else a)
			ship.sector_id = wildest.id
			if not wildest.gates.is_empty():
				var gate: Vector3 = wildest.gates[0].pos
				ship.pos = gate - gate.normalized() * 600.0


static func random_seed() -> int:
	return randi() % 1000000


## Any text works as a seed; numbers mean themselves.
static func seed_from_text(text: String) -> int:
	var clean := text.strip_edges()
	return clean.to_int() if clean.is_valid_int() else clean.hash() % 1000000
