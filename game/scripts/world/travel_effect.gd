class_name TravelEffect
extends MeshInstance3D
## Speed lines for the travel drive. One draw call; does nothing while the drive is off.

const SHADER := preload("res://shaders/travel_streaks.gdshader")
const LINES := 170
const SPAN := 900.0
const SCROLL_SPEED := 420.0

var ship: ShipController
var dust: SpaceDust
## 0 = no lines, 1 = as designed (gameplay/speed_effect).
var strength := 1.0

var _material: ShaderMaterial
var _amount := 0.0
var _scroll := 0.0
var _axis := Vector3.BACK


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 5  # after CameraRig
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("span", SPAN)
	material_override = _material
	mesh = _build_mesh()
	visible = false


func get_material() -> ShaderMaterial:
	return _material


func _process(delta: float) -> void:
	if ship == null:
		return
	var velocity := ship.get_linear_velocity_interpolated()
	var speed := velocity.length()
	var goal := 0.0
	if ship.travel_state == ShipController.Travel.CHARGING:
		goal = 0.12 * ship.travel_charge
	elif ship.is_travelling():
		goal = clampf((speed - 200.0) / 1600.0, 0.1, 1.0)
	_amount = lerpf(_amount, goal, 1.0 - exp(-2.5 * delta))
	visible = _amount * strength > 0.004
	if dust != null:
		dust.set_fade(clampf(_amount * 1.6, 0.0, 1.0))
	if not visible:
		return
	if speed > 5.0:
		_axis = _axis.slerp(-velocity / speed, 1.0 - exp(-10.0 * delta)).normalized() \
			if _axis.dot(-velocity / speed) > -0.95 else -velocity / speed
	_scroll = fmod(_scroll + SCROLL_SPEED * (0.25 + 0.75 * _amount) * delta, SPAN)
	_material.set_shader_parameter("axis", _axis)
	_material.set_shader_parameter("scroll", _scroll)
	_material.set_shader_parameter("amount", minf(_amount * strength, 1.5))


func _build_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in LINES:
		var line := Vector3(rng.randf() * TAU, lerpf(16.0, 95.0, sqrt(rng.randf())), rng.randf())
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			verts.append(line)
			uvs.append(corner)
		for k: int in [0, 1, 2, 2, 1, 3]:
			indices.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)
	return out
