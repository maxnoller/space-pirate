class_name SpaceEnvironment
extends Node3D
## Sky, sun, lighting/post-processing and the distant planet.

const SKY_SHADER := preload("res://shaders/starfield_sky.gdshader")
const NEBULA_BAKE_SHADER := preload("res://shaders/nebula_bake.gdshader")

## Direction *toward* the sun (world space).
@export var sun_direction := Vector3(1.0, 0.35, 0.15)
@export var sun_color := Color(1.0, 0.95, 0.88)
@export var sun_energy := 2.2
@export var shadow_distance := 900.0
@export_group("Galaxy")
## Pole of the galactic band. The band rises from behind the planet across the start view.
@export var galaxy_normal := Vector3(-0.45, 0.726, 0.386)
## Brightest part of the band (projected onto the galactic plane).
@export var galaxy_core := Vector3(0.22, 0.5, -0.8)
@export var cool_nebula_direction := Vector3(0.15, -0.35, 0.9)
@export var warm_nebula_direction := Vector3(-0.95, -0.12, 0.2)
@export_group("Planet")
@export var planet_direction := Vector3(-0.55, 0.12, -0.83)
@export var planet_distance := 75000.0
@export var planet_radius := 22000.0

var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var planet: Planet
var stars: StarField
var sky_material: ShaderMaterial


func _ready() -> void:
	# Breaks up 8-bit color steps in the dark sky gradients (noise below one color step, invisible).
	get_viewport().use_debanding = true
	var to_sun := sun_direction.normalized()
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = _make_environment()
	add_child(world_environment)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = sun_color
	sun.light_energy = sun_energy
	# Angular distance > 0 enables PCSS, whose per-pixel noise shows as a dotted pattern
	# in penumbrae (no TAA here). Plain PCF + blur gives clean soft edges instead.
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = shadow_distance
	sun.directional_shadow_blend_splits = true
	# Tight first split so cockpit/hull details get crisp shadows.
	sun.directional_shadow_split_1 = 0.02
	sun.directional_shadow_split_2 = 0.08
	sun.directional_shadow_split_3 = 0.3
	# Higher biases stop self-shadowing acne (dots/sawtooth) on the curved, normal-mapped hull.
	sun.shadow_bias = 0.1
	sun.shadow_normal_bias = 4.0
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.95 else Vector3.FORWARD)
	add_child(sun)

	# Faint cool fill from the opposite side so shadowed hulls keep some shape.
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_color = Color(0.45, 0.55, 0.8)
	fill.light_energy = 0.22
	fill.shadow_enabled = false
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	fill.basis = Basis.looking_at(to_sun + Vector3(0.0, 0.4, 0.0), Vector3.UP)
	add_child(fill)

	stars = StarField.new()
	stars.name = "Stars"
	stars.galaxy_normal = galaxy_normal
	stars.sun_direction = to_sun
	add_child(stars)

	planet = Planet.new()
	planet.name = "Planet"
	planet.radius = planet_radius
	planet.sun_direction = to_sun
	planet.position = planet_direction.normalized() * planet_distance
	add_child(planet)


func get_sun_direction() -> Vector3:
	return sun_direction.normalized()


## Parameters for NEBULA_BAKE_SHADER, which ShaderWarmup renders once.
func get_nebula_bake_parameters() -> Dictionary:
	var pole := galaxy_normal.normalized()
	return {
		"galaxy_normal": pole,
		"galaxy_core": galaxy_core.slide(pole).normalized(),
		"cool_nebula_dir": cool_nebula_direction.normalized(),
		"warm_nebula_dir": warm_nebula_direction.normalized(),
	}


func set_baked_nebula(tex: Texture2D) -> void:
	sky_material.set_shader_parameter("nebula_map", tex)
	stars.set_nebula_map(tex)


func _make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.14, 0.16, 0.22)
	env.ambient_light_sky_contribution = 0.4
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0

	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.7
	env.glow_strength = 1.0
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.0
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	var levels := [0.0, 0.4, 0.9, 1.0, 0.7, 0.4, 0.2]
	for i in levels.size():
		env.set_glow_level(i, levels[i])

	env.ssao_enabled = false
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.sdfgi_enabled = false
	env.fog_enabled = false
	env.volumetric_fog_enabled = false

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.12
	return env
