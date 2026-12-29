class_name AsteroidOreChunk
extends Node3D
## A lump of ore floating in space. Ships that fly close pull it in and collect it.
## Not a physics body: AsteroidField moves all chunks in one loop.

const GROUP := &"ore_chunks"
const PULL_RADIUS := 110.0
const COLLECT_RADIUS := 13.0
const LIFETIME := 240.0

var ware := &"ore"
var units := 1
var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var age := 0.0


func setup(library: AsteroidLibrary) -> void:
	add_to_group(GROUP)
	var mesh := MeshInstance3D.new()
	mesh.mesh = library.fragment_meshes[randi() % library.fragment_meshes.size()]
	mesh.material_override = library.rock_material
	mesh.scale = Vector3.ONE * (0.55 + 0.12 * sqrt(units))
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.visibility_range_end = 900.0
	var look: Color = AsteroidField.ORE_LOOKS.get(ware, Color(0.7, 0.7, 0.5)).srgb_to_linear()
	look.a = 1.0
	mesh.set_instance_shader_parameter(&"rock_size", 1.5)
	mesh.set_instance_shader_parameter(&"ore", look)
	mesh.set_instance_shader_parameter(&"ore_metal", 0.0 if ware == &"ice" else 1.0)
	# A faint glow, so chunks can be found on the night side of a rock.
	mesh.set_instance_shader_parameter(&"ore_glow", 0.35)
	add_child(mesh)


## Moves one tick. Returns the ship that collected this chunk, or null.
func advance(delta: float, ships: Array[ShipController]) -> ShipController:
	age += delta
	var nearest: ShipController = null
	var best := PULL_RADIUS
	for ship in ships:
		var gap := ship.global_position.distance_to(global_position)
		if gap < best:
			best = gap
			nearest = ship
	if nearest != null:
		if best < COLLECT_RADIUS:
			return nearest
		# Steer towards the ship, faster the closer it is, matching its own speed.
		var wanted := nearest.linear_velocity + (nearest.global_position - global_position) / best * lerpf(70.0, 12.0, best / PULL_RADIUS)
		velocity = velocity.lerp(wanted, minf(delta * lerpf(9.0, 1.5, best / PULL_RADIUS), 1.0))
	else:
		velocity *= 1.0 - minf(delta * 0.25, 1.0)
	global_position += velocity * delta
	rotate(spin.normalized(), spin.length() * delta)
	return null
