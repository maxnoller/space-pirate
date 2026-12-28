class_name SectorState
extends RefCounted
## One sector of the galaxy. Positions are metres in the sector's own space (origin = centre).

var id := 0
var name := ""
var map_pos := Vector2.ZERO  # galaxy map coordinates
var radius := 30000.0
var owner: StringName = &""
## 0 = lawless, 1 = heavily policed.
var security := 0.5
## Array of {to: sector id, pos: Vector3}. You arrive at the matching gate of the other sector.
var gates: Array[Dictionary] = []
## Array of {ware, pos: Vector3, radius: float, amount: float, max: float}
var resources: Array[Dictionary] = []
## Look of the sector, read by the world layer: {seed: int, sun_color: Color, planet: bool,
## planet_palette: StringName, nebula: StringName, belt_density: 0..1}. Names are listed in docs/game-design.md.
var look: Dictionary = {}
## Core sectors never change hands in a war.
var core := true
## How firmly the owner holds the sector, 0..1. At 0 an enemy takes over.
var control := 1.0
## The player's company has been here (or bought the chart), so its stations are on the map.
var known := false
## Simulated time of the last attack reported here; patrols react to it.
var alarm_time := -1000.0


func gate_to(sector_id: int) -> Dictionary:
	for gate in gates:
		if gate.to == sector_id:
			return gate
	return {}


func to_dict() -> Dictionary:
	return {id = id, name = name, map_pos = map_pos, radius = radius, owner = owner, security = security,
		gates = gates.duplicate(true), resources = resources.duplicate(true), look = look.duplicate(true),
		core = core, control = control, known = known, alarm_time = alarm_time}


static func from_dict(d: Dictionary) -> SectorState:
	var s := SectorState.new()
	for key: String in d:
		match key:
			"gates": s.gates.assign(d.gates)
			"resources": s.resources.assign(d.resources)
			_: s.set(key, d[key])
	return s
