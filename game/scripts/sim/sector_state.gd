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
## Array of {ware, pos: Vector3, radius: float, amount: float}
var resources: Array[Dictionary] = []
## Look of the sector, read by the world layer: seed, sun_color, planet, belt_density...
var look: Dictionary = {}


func gate_to(sector_id: int) -> Dictionary:
	for gate in gates:
		if gate.to == sector_id:
			return gate
	return {}


func to_dict() -> Dictionary:
	return {id = id, name = name, map_pos = map_pos, radius = radius, owner = owner, security = security,
		gates = gates.duplicate(true), resources = resources.duplicate(true), look = look.duplicate(true)}


static func from_dict(d: Dictionary) -> SectorState:
	var s := SectorState.new()
	s.id = d.id
	s.name = d.name
	s.map_pos = d.map_pos
	s.radius = d.radius
	s.owner = d.owner
	s.security = d.security
	s.gates.assign(d.gates)
	s.resources.assign(d.resources)
	s.look = d.look
	return s
