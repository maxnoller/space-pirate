class_name MenuBackdrop
extends Node3D
## The live picture behind the main menu: the Marlin cruising past the planet while the camera
## drifts around it. Only the sky, one ship and some dust, so it costs little.

const CRUISE_SPEED := 7.0
## The dust repeats every 140 m, so jumping back by a multiple is invisible; far from the origin
## positions would lose precision.
const WRAP := 140.0 * 100.0

var space_env: SpaceEnvironment
var dust: SpaceDust
var camera: Camera3D
## 1 = the menu root (ship beside the list), 0 = a page covers the middle.
var stage := 1.0

var _convoy: Node3D
var _time := 0.0
var _stage_now := 1.0


func _ready() -> void:
	space_env = SpaceEnvironment.new()
	space_env.name = "SpaceEnvironment"
	space_env.planet_direction = Vector3(-0.74, -0.20, 0.64)
	space_env.planet_radius = 26000.0
	space_env.sun_direction = Vector3(0.62, 0.78, 0.05)
	add_child(space_env)
	space_env.sun.light_specular = 0.15  # the sea would mirror a second sun right above the ship
	_convoy = Node3D.new()
	_convoy.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_convoy)
	var ship := (load("res://scenes/ship/player_ship.tscn") as PackedScene).instantiate() as ShipController
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true
	_convoy.add_child(ship)
	ship.throttle = 0.8  # lights the engine
	ship.set_physics_process(false)
	for trail in ship.find_children("*", "ExhaustTrail", true, false):
		(trail as Node3D).visible = false
	camera = Camera3D.new()
	camera.fov = 34.0
	camera.near = 0.5
	camera.far = 300000.0
	_convoy.add_child(camera)
	camera.make_current()
	dust = SpaceDust.new()
	add_child(dust)
	(dust.material_override as ShaderMaterial).set_shader_parameter("velocity", Vector3(0, 0, -CRUISE_SPEED * 6.0))
	_place_camera()


func _process(delta: float) -> void:
	var still: bool = Settings.get_value(&"accessibility/reduced_motion")
	_stage_now = stage if still else lerpf(_stage_now, stage, 1.0 - exp(-2.5 * delta))
	if not still:
		_time += delta
		_convoy.position.z = fmod(_convoy.position.z - CRUISE_SPEED * delta, WRAP)
	_place_camera()


func _place_camera() -> void:
	var yaw := deg_to_rad(148.0) + sin(_time * 0.045) * 0.16
	var pitch := deg_to_rad(9.0) + sin(_time * 0.031 + 1.0) * 0.05
	var distance := 25.0 + sin(_time * 0.023) * 1.5 + (1.0 - _stage_now) * 7.0
	var from := Basis.from_euler(Vector3(-pitch, yaw, 0.0)) * Vector3(0, 0, distance)
	camera.transform = Transform3D(Basis.looking_at(-from, Vector3.UP), from)
	# Shift the picture instead of the camera, so the ship stands to the right of the menu.
	camera.h_offset = -5.2 * _stage_now
	camera.v_offset = 0.6
