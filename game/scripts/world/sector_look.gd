class_name SectorLook
extends RefCounted
## Gives every sector its own sky: sun colour and direction, planet, and the part of the nebula
## in view, all derived from SectorState.look. Keys that are missing come from its seed.

const SUNS: Array[Color] = [
	Color(1.0, 0.95, 0.88), Color(1.0, 0.82, 0.62), Color(0.82, 0.9, 1.0), Color(1.0, 0.72, 0.55), Color(0.95, 0.97, 1.0),
]
const AIR: Array[Color] = [
	Color(0.32, 0.58, 1.0), Color(1.0, 0.55, 0.3), Color(0.35, 0.9, 0.75), Color(0.7, 0.5, 1.0), Color(0.9, 0.8, 0.5),
]


static func apply(space_env: SpaceEnvironment, sector: SectorState, is_home: bool) -> void:
	if space_env.has_method("apply_look"):
		space_env.call("apply_look", sector.look)
		return
	var look := sector.look
	var rng := RandomNumberGenerator.new()
	rng.seed = int(look.get("seed", sector.id)) * 7919
	var pick := rng.randi() % SUNS.size()
	var azimuth := rng.randf() * TAU
	var to_sun := Vector3(cos(azimuth), rng.randf_range(0.15, 0.5), sin(azimuth)).normalized()
	var planet_azimuth := azimuth + rng.randf_range(1.4, 2.6)
	var planet_dir := Vector3(cos(planet_azimuth), rng.randf_range(-0.2, 0.25), sin(planet_azimuth)).normalized()
	var planet_radius := rng.randf_range(9000.0, 26000.0)
	var turn := Vector3(rng.randf() * TAU, rng.randf() * TAU, 0.0)
	var sun_color: Color = look.get("sun_color", SUNS[pick])
	var air: Color = look.get("planet_color", AIR[rng.randi() % AIR.size()])
	if is_home:
		# The first sector keeps the view the game opens with.
		sun_color = look.get("sun_color", space_env.sun_color)
		to_sun = space_env.sun_direction.normalized()
		planet_dir = space_env.planet_direction.normalized()
		planet_radius = space_env.planet_radius
		air = AIR[0]
		turn = Vector3.ZERO
	space_env.sun.light_color = sun_color
	space_env.sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	space_env.world_environment.environment.sky_rotation = turn
	var old := space_env.planet
	var planet := Planet.new()
	planet.name = "Planet"
	planet.radius = planet_radius
	planet.sun_direction = to_sun
	planet.atmosphere_color = air
	planet.position = planet_dir * space_env.planet_distance
	space_env.planet = planet
	if old != null:
		old.name = "OldPlanet"
		old.queue_free()
	space_env.add_child(planet)
	if old != null and old._baked_tex != null:
		planet.set_baked_surface(old._baked_tex)
