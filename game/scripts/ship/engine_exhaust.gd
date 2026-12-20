class_name EngineExhaust
extends Node3D
## Engine plume + glow + light + ribbon trail at a nozzle marker. Scales with thrust.
## Extends along local +Z (the ship sets this node's basis to the ship's basis).

const PLUME_SHADER := preload("res://shaders/exhaust_plume.gdshader")
const GLOW_SHADER := preload("res://shaders/glow_sprite.gdshader")

@export var exhaust_color := Color(0.32, 0.58, 1.0)
@export var core_color := Color(1.0, 0.93, 0.85)
@export var nozzle_radius := 0.55
@export var size_scale := 1.0
@export var with_trail := true

var ship: ShipController
var output := 0.0

var _plume_pivot: Node3D
var _plume_mat: ShaderMaterial
var _glow: MeshInstance3D
var _glow_mat: ShaderMaterial
var _light: OmniLight3D
var _trail: ExhaustTrail


func _ready() -> void:
	var r := nozzle_radius * size_scale
	_plume_pivot = Node3D.new()
	_plume_pivot.name = "Plume"
	add_child(_plume_pivot)
	var cone := CylinderMesh.new()
	cone.top_radius = r * 0.12
	cone.bottom_radius = r
	cone.height = 1.0
	cone.radial_segments = 16
	cone.rings = 4
	cone.cap_top = false
	cone.cap_bottom = false
	var plume := MeshInstance3D.new()
	plume.mesh = cone
	# +90° about X maps mesh +Y to +Z: the wide end (nozzle) sits at z=0, the tip at z=1.
	plume.rotation_degrees = Vector3(90, 0, 0)
	plume.position = Vector3(0, 0, 0.5)
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plume.extra_cull_margin = 18.0 * size_scale
	_plume_mat = ShaderMaterial.new()
	_plume_mat.shader = PLUME_SHADER
	_plume_mat.set_shader_parameter("core_color", core_color)
	_plume_mat.set_shader_parameter("edge_color", exhaust_color)
	plume.material_override = _plume_mat
	_plume_pivot.add_child(plume)

	_glow = MeshInstance3D.new()
	_glow.name = "Glow"
	var quad := QuadMesh.new()
	quad.size = Vector2(r * 3.0, r * 3.0)
	_glow.mesh = quad
	_glow.position = Vector3(0, 0, 0.25 * size_scale)
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.extra_cull_margin = 4.0 * size_scale
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = GLOW_SHADER
	_glow_mat.set_shader_parameter("color", exhaust_color)
	_glow.material_override = _glow_mat
	add_child(_glow)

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
		_trail.color = exhaust_color
		_trail.base_width = r * 0.6
		add_child(_trail)


func _process(delta: float) -> void:
	if ship == null:
		return
	# Cruise glow keeps the engine lit while FA holds a forward speed with little thrust.
	var cruise := maxf(ship.throttle, 0.0) * 0.4 if ship.flight_assist else 0.0
	var target := clampf(maxf(ship.get_main_engine_output_interpolated(), cruise) + 0.06, 0.0, 2.6)
	output = lerpf(output, target, 1.0 - exp(-9.0 * delta))
	var o := output
	var boost := 1.0 if not ship.is_boosting else 1.25
	# Drive plume/glow scaling via shader uniforms so we never mutate transforms of
	# physics-interpolated child nodes inside _process.
	_plume_mat.set_shader_parameter("plume_scale", Vector3(1.0 + 0.25 * o, 1.0 + 0.25 * o, (0.5 + 4.5 * o * boost) * size_scale))
	_plume_mat.set_shader_parameter("intensity", (0.35 + 1.5 * o) * boost)
	_glow_mat.set_shader_parameter("intensity", 0.12 + 0.5 * o)
	_glow_mat.set_shader_parameter("glow_scale", 0.8 + 0.5 * o)
	_light.light_energy = (0.2 + 1.6 * o) * size_scale
	if _trail != null:
		_trail.intensity = maxf(o - 0.1, 0.0)
