class_name ExhaustTrail
extends MeshInstance3D
## Camera-facing ribbon trail in world space behind a moving node. Fades with age.
## Uses a fixed-capacity ring buffer (zero per-frame allocations) and runs after CameraRig.

@export var lifetime := 0.14
@export var max_points := 96
@export var base_width := 0.5
@export var color := Color(0.35, 0.6, 1.0)

var source: Node3D
## 0..~2, driven by EngineExhaust.
var intensity := 0.0

var _points := PackedVector3Array()
var _times := PackedFloat64Array()
var _head := 0  # index of newest entry
var _count := 0
var _time := 0.0
var _imesh: ImmediateMesh
var _mat: StandardMaterial3D


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 10  # run after CameraRig so cam.global_position is current-frame
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_points.resize(max_points)
	_times.resize(max_points)
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mat.vertex_color_use_as_albedo = true


func get_trail_material() -> Material:
	return _mat


func _process(delta: float) -> void:
	_time += delta
	if source == null:
		return
	var pos := source.get_global_transform_interpolated().origin
	if _count == 0 or pos.distance_squared_to(_points[_head]) >= 0.0025:
		_head = (_head - 1 + max_points) % max_points
		_points[_head] = pos
		_times[_head] = _time
		if _count < max_points:
			_count += 1
	else:
		_points[_head] = pos
		_times[_head] = _time
	while _count > 0:
		var tail := (_head + _count - 1) % max_points
		if _time - _times[tail] > lifetime:
			_count -= 1
		else:
			break
	_rebuild()


func _rebuild() -> void:
	_imesh.clear_surfaces()
	if _count < 3 or intensity < 0.02:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cam_pos := cam.global_position
	var strength := minf(intensity, 2.0)
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
	for i in _count:
		var idx := (_head + i) % max_points
		var p := _points[idx]
		var age := clampf(float(_time - _times[idx]) / lifetime, 0.0, 1.0)
		var dir: Vector3
		if i < _count - 1:
			dir = _points[(_head + i + 1) % max_points] - p
		else:
			dir = p - _points[(_head + i - 1) % max_points]
		if dir.length_squared() < 1e-6:
			dir = Vector3.BACK
		var side := dir.cross(cam_pos - p).normalized() * base_width * (1.0 - age * 0.5) * (0.6 + 0.4 * strength)
		var fade := (1.0 - age) * (1.0 - age) * strength * 0.22
		# Fade out where the ribbon passes close to the camera (chase view looks along it).
		fade *= smoothstep(15.0, 60.0, p.distance_to(cam_pos))
		if i == 0:
			fade *= 0.3  # soften the joint with the plume
		var c := Color(color.r * fade, color.g * fade, color.b * fade, 1.0)
		_imesh.surface_set_color(c)
		_imesh.surface_add_vertex(p - side)
		_imesh.surface_set_color(c)
		_imesh.surface_add_vertex(p + side)
	_imesh.surface_end()
