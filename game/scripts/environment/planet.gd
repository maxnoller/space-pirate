class_name Planet
extends Node3D
## Distant planet: procedural surface shader (pre-baked once on GPU into a static texture)
## on a sphere plus an additive atmosphere shell.

const SURFACE_SHADER := preload("res://shaders/planet_surface.gdshader")
const ATMOSPHERE_SHADER := preload("res://shaders/planet_atmosphere.gdshader")
const BAKE_SHADER := preload("res://shaders/planet_bake.gdshader")

@export var radius := 22000.0
@export var atmosphere_thickness := 0.06  # fraction of the radius
@export var sun_direction := Vector3(1.0, 0.3, 0.1)
@export var atmosphere_color := Color(0.32, 0.58, 1.0)

var _surface_mat: ShaderMaterial
var _atmosphere_mat: ShaderMaterial
var _baked_tex: ImageTexture


func _ready() -> void:
	var surface := MeshInstance3D.new()
	surface.name = "Surface"
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	surface.mesh = sphere
	surface.scale = Vector3.ONE * radius
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface_mat = ShaderMaterial.new()
	_surface_mat.shader = SURFACE_SHADER
	_surface_mat.set_shader_parameter("sun_direction", sun_direction)
	_surface_mat.set_shader_parameter("atmosphere_color", atmosphere_color)
	surface.material_override = _surface_mat
	# Slight axial tilt so the bands/ice caps don't line up with the screen.
	surface.rotation_degrees = Vector3(18.0, 40.0, -12.0)
	add_child(surface)

	var shell_radius := radius * (1.0 + atmosphere_thickness)
	var atmosphere := MeshInstance3D.new()
	atmosphere.name = "Atmosphere"
	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 2.0
	shell.radial_segments = 64
	shell.rings = 32
	atmosphere.mesh = shell
	atmosphere.scale = Vector3.ONE * shell_radius
	atmosphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_atmosphere_mat = ShaderMaterial.new()
	_atmosphere_mat.shader = ATMOSPHERE_SHADER
	_atmosphere_mat.set_shader_parameter("planet_radius", radius)
	_atmosphere_mat.set_shader_parameter("atmosphere_radius", shell_radius)
	_atmosphere_mat.set_shader_parameter("sun_direction", sun_direction)
	_atmosphere_mat.set_shader_parameter("atmosphere_color", atmosphere_color)
	atmosphere.material_override = _atmosphere_mat
	add_child(atmosphere)
	_atmosphere_mat.set_shader_parameter("planet_center", global_position)


func set_baked_surface(tex: Texture2D) -> void:
	if tex is ImageTexture:
		_baked_tex = tex as ImageTexture
	if _surface_mat != null and tex != null:
		_surface_mat.set_shader_parameter("surface_map", tex)
		_surface_mat.set_shader_parameter("use_surface_map", true)


func get_warmup_materials() -> Array[Material]:
	var mats: Array[Material] = []
	if _surface_mat != null:
		mats.append(_surface_mat)
	if _atmosphere_mat != null:
		mats.append(_atmosphere_mat)
	return mats


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _atmosphere_mat != null:
		_atmosphere_mat.set_shader_parameter("planet_center", global_position)
