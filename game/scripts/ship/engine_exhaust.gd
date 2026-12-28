class_name EngineExhaust
extends Node3D
## Volumetric plume, nozzle glow, light and ribbon trail at a nozzle marker. Scales with thrust.
## Extends along local +Z (the ship sets this node's basis to the ship's basis).

const PLUME_SHADER := preload("res://shaders/exhaust_plume.gdshader")
const GLOW_SHADER := preload("res://shaders/glow_sprite.gdshader")
const TRAIL_COLOR := Color(0.24, 0.42, 1.0)

@export var exhaust_color := Color(0.32, 0.58, 1.0)
@export var nozzle_radius := 0.55
@export var size_scale := 1.0
@export var with_trail := true

var ship: ShipController
var output := 0.0

var _plume_mat: ShaderMaterial
var _glow_mat: ShaderMaterial
var _light: OmniLight3D
var _trail: ExhaustTrail
var _ignition := 0.0
var _was_boosting := false


func _ready() -> void:
	var r := nozzle_radius * size_scale
	var plume := MeshInstance3D.new()
	plume.name = "Plume"
	plume.mesh = _unit_box()
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader resizes the box, so tell culling how big it can get.
	plume.custom_aabb = AABB(Vector3(-2.0, -2.0, -0.5) * r * 2.0, Vector3(8.0 * r, 8.0 * r, 26.0 * size_scale))
	_plume_mat = ShaderMaterial.new()
	_plume_mat.shader = PLUME_SHADER
	_plume_mat.set_shader_parameter("radius", r)
	_plume_mat.set_shader_parameter("seed", position.x * 3.7 + get_index() + randf() * 10.0)
	plume.material_override = _plume_mat
	add_child(plume)

	var glow := MeshInstance3D.new()
	glow.name = "Glow"
	var quad := QuadMesh.new()
	quad.size = Vector2(r * 3.0, r * 3.0)
	glow.mesh = quad
	glow.position = Vector3(0, 0, 0.25 * size_scale)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.extra_cull_margin = 4.0 * size_scale
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER
	_glow_mat.set_shader_parameter("color", exhaust_color)
	glow.material_override = _glow_mat
	add_child(glow)

	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.light_color = exhaust_color.lerp(Color.WHITE, 0.3)
	_light.omni_range = 9.0 * size_scale
	_light.position = Vector3(0, 0, 1.2 * size_scale)
	_light.shadow_enabled = false
	add_child(_light)

	if with_trail:
		_trail = ExhaustTrail.new()
		_trail.name = "Trail"
		_trail.source = self
		_trail.color = TRAIL_COLOR
		_trail.base_width = r * 0.7
		add_child(_trail)


func _process(delta: float) -> void:
	if ship == null:
		return
	# Cruise glow keeps the engine lit while FA holds a forward speed with little thrust.
	var cruise := maxf(ship.throttle, 0.0) * 0.4 if ship.flight_assist else 0.0
	var target := clampf(maxf(ship.get_main_engine_output_interpolated(), cruise) + 0.06, 0.0, 2.6)
	output = lerpf(output, target, 1.0 - exp(-9.0 * delta))
	# Boost lights with a kick: a brief flare that overshoots, then settles.
	if ship.is_boosting and not _was_boosting:
		_ignition = Settings.flash_scale
	_was_boosting = ship.is_boosting
	_ignition *= exp(-5.0 * delta)

	var o := output
	var flicker := 1.0 + 0.05 * sin(Time.get_ticks_msec() * 0.061 + size_scale * 9.0) + randf_range(-0.03, 0.03)
	_plume_mat.set_shader_parameter("plume_length",
		(0.7 + 4.6 * o + 4.0 * _ignition) * size_scale * lerpf(1.0, flicker, 0.6))
	_plume_mat.set_shader_parameter("intensity", (0.35 + 0.75 * minf(o, 1.6) + 0.9 * _ignition) * flicker)
	_plume_mat.set_shader_parameter("power", clampf(o * 0.95 + _ignition * 0.5, 0.0, 2.2))
	_glow_mat.set_shader_parameter("intensity", (0.05 + 0.32 * o + 0.8 * _ignition) * flicker)
	_glow_mat.set_shader_parameter("glow_scale", 0.75 + 0.35 * o + 0.7 * _ignition)
	_light.light_energy = (0.15 + 1.5 * o + 2.5 * _ignition) * size_scale * flicker
	if _trail != null:
		_trail.intensity = maxf(o - 0.1, 0.0)
		if ship.model != null:
			ship.model.set_engine_glow(0.35 + 0.75 * o + _ignition)


## x/y -0.5..0.5, z 0..1.
static func _unit_box() -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var arrays := box.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		vertices[i].z += 0.5
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
