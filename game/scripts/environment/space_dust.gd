class_name SpaceDust
extends MeshInstance3D
## Dust motes that always surround the camera and streak with the ship's velocity
## (see shaders/space_dust.gdshader). One draw call, no per-frame CPU work.

const DUST_SHADER := preload("res://shaders/space_dust.gdshader")

@export var ship_path: NodePath
@export var count := 1600
@export var box_size := 140.0
@export var seed := 7

var _ship: ShipController
var _mat: ShaderMaterial


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 5  # after CameraRig
	mesh = _build_mesh(count)
	_mat = ShaderMaterial.new()
	_mat.shader = DUST_SHADER
	_mat.set_shader_parameter("box_size", box_size)
	material_override = _mat
	_ship = get_node_or_null(ship_path) as ShipController


func set_mote_count(new_count: int) -> void:
	if new_count == count and mesh != null:
		return
	count = maxi(new_count, 0)
	if count == 0:
		visible = false
		return
	visible = true
	mesh = _build_mesh(count)


func set_ship(ship: ShipController) -> void:
	_ship = ship


## 0..1: fades the motes out, for speeds at which they would only flicker (travel drive).
func set_fade(amount: float) -> void:
	_mat.set_shader_parameter("intensity", 0.9 * (1.0 - amount))


func _process(_delta: float) -> void:
	if _ship != null:
		_mat.set_shader_parameter("velocity", _ship.get_linear_velocity_interpolated().limit_length(450.0))


func _build_mesh(mote_count: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize(mote_count * 4)
	uvs.resize(mote_count * 4)
	indices.resize(mote_count * 6)
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
	for i in mote_count:
		var p := Vector3(rng.randf(), rng.randf(), rng.randf()) * box_size
		for c in 4:
			verts[i * 4 + c] = p
			uvs[i * 4 + c] = corners[c]
		var b := i * 4
		var k := i * 6
		indices[k] = b
		indices[k + 1] = b + 1
		indices[k + 2] = b + 2
		indices[k + 3] = b + 2
		indices[k + 4] = b + 1
		indices[k + 5] = b + 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Vertices are repositioned around the camera in the shader: never cull.
	am.custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)
	return am
