class_name CameraRig
extends Node3D
## Owns the gameplay camera: cockpit (first person) and chase (third person) views with a
## smooth blend between them, free-look, zoom, G-force head motion and boost shake.
##
## Runs in _process on the ship's *interpolated* transform (physics interpolation is on),
## so the camera is smooth at any refresh rate.

enum Mode { FIRST_PERSON, THIRD_PERSON }

signal mode_changed(mode: Mode)

@export var ship_path: NodePath
@export var start_mode: Mode = Mode.THIRD_PERSON

@export_group("First person")
@export var fp_fov := 76.0
## Head offset per m/s² of felt acceleration (head lags opposite to acceleration).
@export var head_accel_offset := 0.004
@export var head_max_offset := 0.12
## Head rotation lag per rad/s of turn rate.
@export var head_rotation_lag := 0.03
@export var boost_shake := 0.0035
## Faint tremble at full thrust.
@export var engine_shake := 0.0004
## A hit or a collision.
@export var jolt_shake := 0.012

@export_group("Third person")
@export var tp_fov := 68.0
## Camera offset from the ship (right, up, back) in meters at zoom 1.
@export var tp_offset := Vector3(0.0, 3.6, 17.0)
@export var tp_look_ahead := 40.0
@export var tp_look_height := 1.2
## How fast the chase position follows the ship's orientation (1/s). Lower = more lag.
@export var tp_follow_rate := 5.0
## Meters the aim point shifts into the turn per rad/s of turn rate.
@export var tp_turn_lead := 9.0
## Meters the camera drops back per m/s² of forward acceleration.
@export var tp_accel_pull := 0.035
## The chase camera only partly follows the ship's roll: it catches up with at most this
## angular speed (deg/s), so the ship visibly rolls instead of the whole universe spinning.
@export var tp_max_roll_follow_deg := 40.0
## How eagerly the camera catches up on roll (1/s) below that speed limit.
@export var tp_roll_follow_rate := 1.5
@export var zoom_min := 0.6
@export var zoom_max := 3.0

@export_group("Common")
@export var blend_time := 0.5
@export var free_look_sensitivity := 0.003
@export var speed_fov_gain := 8.0
@export var travel_fov_gain := 5.0

var mode: Mode = Mode.THIRD_PERSON
var camera: Camera3D
var ship: ShipController
## Cinematic override (used by the capture director).
var override_enabled := false
var override_transform := Transform3D.IDENTITY
## Seconds to glide into and out of the override. 0 = cut.
var override_blend_time := 0.0
var free_look := Vector2.ZERO  # (yaw, pitch) radians

var _blend := 1.0  # 0 = first person, 1 = third person
var _tp_basis := Basis.IDENTITY
var _head_offset := Vector3.ZERO
var _head_velocity := Vector3.ZERO
var _head_rotation := Vector3.ZERO
var _zoom := 1.0
var _zoom_target := 1.0
var _time := 0.0
var _initialized := false
var _eye_local := Vector3(0.0, 1.0, -1.4)
var _tp_distance_scale := 1.0
## Ship roll (rad) the chase camera has not followed yet.
var _tp_roll_lag := 0.0
var _override := 0.0
var _shake := 0.0
var _travel := 0.0
var _ray_query: PhysicsRayQueryParameters3D


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 0
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.05
	camera.far = 300000.0
	add_child(camera)
	camera.make_current()
	ship = get_node_or_null(ship_path) as ShipController
	mode = start_mode
	_blend = 1.0 if mode == Mode.THIRD_PERSON else 0.0


func set_mode(new_mode: Mode, instant: bool = false) -> void:
	if new_mode != mode:
		mode = new_mode
		mode_changed.emit(mode)
	if instant:
		_blend = 1.0 if mode == Mode.THIRD_PERSON else 0.0


## Follows another ship from now on.
func set_ship(new_ship: ShipController) -> void:
	ship = new_ship
	_initialized = false
	_tp_roll_lag = 0.0


## Snaps the chase camera behind the ship, e.g. after it was moved somewhere else.
func reset_chase() -> void:
	if ship != null:
		_tp_basis = ship.global_basis.orthonormalized()
	_tp_roll_lag = 0.0
	_head_offset = Vector3.ZERO
	_head_velocity = Vector3.ZERO


## Short jolt from a hit or collision. `amount` 0..1.
func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


func toggle_mode() -> void:
	set_mode(Mode.FIRST_PERSON if mode == Mode.THIRD_PERSON else Mode.THIRD_PERSON)


func get_zoom() -> float:
	return _zoom_target


func is_free_looking() -> bool:
	return GameInput.is_held(GameInput.FREE_LOOK)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(GameInput.TOGGLE_CAMERA):
		toggle_mode()
	elif event.is_action_pressed(GameInput.ZOOM_IN):
		_zoom_target = clampf(_zoom_target / 1.12, zoom_min, zoom_max)
	elif event.is_action_pressed(GameInput.ZOOM_OUT):
		_zoom_target = clampf(_zoom_target * 1.12, zoom_min, zoom_max)
	elif event is InputEventMouseMotion and is_free_looking() \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel := (event as InputEventMouseMotion).relative
		free_look += Vector2(-rel.x, -rel.y) * free_look_sensitivity
		_clamp_free_look()


func _clamp_free_look() -> void:
	free_look.x = clampf(free_look.x, -2.6, 2.6)
	free_look.y = clampf(free_look.y, -1.3, 1.3)


func _process(delta: float) -> void:
	if ship == null:
		return
	if not _initialized:
		_initialize()
	_time += delta

	_blend = move_toward(_blend, 1.0 if mode == Mode.THIRD_PERSON else 0.0, delta / blend_time)
	var s := smoothstep(0.0, 1.0, _blend)
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-8.0 * delta))

	if is_free_looking():
		var pad := Vector2(
			Input.get_axis(GameInput.YAW_RIGHT, GameInput.YAW_LEFT),
			Input.get_axis(GameInput.PITCH_DOWN, GameInput.PITCH_UP))
		free_look += pad * 2.5 * delta
		_clamp_free_look()
	else:
		free_look = free_look.lerp(Vector2.ZERO, 1.0 - exp(-6.0 * delta))

	var ship_xf := ship.get_global_transform_interpolated()
	var basis := ship_xf.basis.orthonormalized()
	var to_local := basis.transposed()
	var w_local := to_local * ship.get_angular_velocity_interpolated()
	var a_local := to_local * ship.get_felt_acceleration_interpolated()

	var fp := _first_person(ship_xf, basis, w_local, a_local, delta)
	var tp := _third_person(ship_xf, basis, w_local, a_local, delta, s > 0.0001)
	var xf := fp.interpolate_with(tp, s)
	_override = move_toward(_override, 1.0 if override_enabled else 0.0,
		delta / override_blend_time if override_blend_time > 0.0 else 1.0)
	if _override > 0.0:
		xf = xf.interpolate_with(override_transform, smoothstep(0.0, 1.0, _override))
	if _shake > 0.001:
		_shake *= exp(-6.0 * delta)
		var jolt := Vector3(sin(_time * 83.0), sin(_time * 71.0 + 1.0), sin(_time * 59.0 + 2.0)) * _shake * jolt_shake
		xf.basis = xf.basis * Basis.from_euler(jolt)
	global_transform = xf

	var speed_k := clampf((ship.get_speed_interpolated() - 120.0) / 280.0, 0.0, 1.0)
	# The travel drive widens the view slowly and only a little: fast changes make people sick.
	_travel = move_toward(_travel, 1.0 if ship.travel_state == ShipController.Travel.ACTIVE else 0.0, delta * 0.6)
	camera.fov = lerpf(fp_fov + speed_k * speed_fov_gain * 0.4, tp_fov + speed_k * speed_fov_gain, s) \
		+ smoothstep(0.0, 1.0, _travel) * travel_fov_gain
	camera.near = lerpf(0.03, 0.25, s)


func _initialize() -> void:
	_initialized = true
	if ship.model != null and ship.model.cockpit_eye != null:
		_eye_local = ship.model.marker_local_position(ship.model.cockpit_eye)
		var aabb := ship.model.compute_local_aabb()
		# Keep the chase camera clear of bigger hulls.
		_tp_distance_scale = maxf(1.0, aabb.size.length() / 14.0)
	_tp_basis = ship.global_basis.orthonormalized()
	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.exclude = [ship.get_rid()]


func _first_person(ship_xf: Transform3D, basis: Basis, w_local: Vector3, a_local: Vector3, delta: float) -> Transform3D:
	# G-forces: the head lags opposite to the felt acceleration (critically damped spring).
	var target := (-a_local * head_accel_offset).limit_length(head_max_offset)
	# Implicit (backward Euler) spring: unconditionally stable, even on long frames.
	var k := 70.0
	var c := 2.0 * sqrt(k)
	var dt := minf(delta, 0.1)
	_head_velocity = (_head_velocity + dt * k * (target - _head_offset)) / (1.0 + dt * c + dt * dt * k)
	_head_offset = (_head_offset + _head_velocity * dt).limit_length(head_max_offset * 1.5)
	if not _head_offset.is_finite() or not _head_velocity.is_finite():
		_head_offset = Vector3.ZERO
		_head_velocity = Vector3.ZERO
	# Rotation lag: the view trails slightly behind the ship's turn.
	var rot_target := Vector3(-w_local.x, -w_local.y, -w_local.z * 0.4) * head_rotation_lag
	rot_target = rot_target.clamp(Vector3.ONE * -0.07, Vector3.ONE * 0.07)
	_head_rotation = _head_rotation.lerp(rot_target, 1.0 - exp(-10.0 * delta))
	# Shake while boosting (sum of sines = cheap smooth noise).
	var shake := Vector3.ZERO
	var shake_amount := boost_shake * (1.0 if ship.is_boosting else 0.0) + engine_shake * minf(ship.main_engine_output, 1.0)
	if shake_amount > 0.0:
		var t := _time
		shake = Vector3(
			sin(t * 47.0) + sin(t * 31.3 + 1.7) * 0.6,
			sin(t * 53.0 + 0.4) + sin(t * 27.1 + 2.9) * 0.6,
			sin(t * 41.0 + 2.2) * 0.5) * shake_amount
	var look := Basis.from_euler(Vector3(
		free_look.y + _head_rotation.x + shake.x,
		free_look.x + _head_rotation.y + shake.y,
		_head_rotation.z + shake.z), EULER_ORDER_YXZ)
	var origin := ship_xf * (_eye_local + _head_offset)
	return Transform3D(basis * look, origin)


func _third_person(ship_xf: Transform3D, basis: Basis, w_local: Vector3, a_local: Vector3, delta: float,
		check_obstacles: bool) -> Transform3D:
	# Chase position follows the ship's orientation with lag (swings wide in turns).
	_tp_basis = _tp_basis.slerp(basis, 1.0 - exp(-tp_follow_rate * delta)).orthonormalized()
	# Roll comfort: accumulate the ship's roll, then let the camera catch up slowly.
	_tp_roll_lag += w_local.z * delta
	var catch_up := clampf(_tp_roll_lag * tp_roll_follow_rate,
			-deg_to_rad(tp_max_roll_follow_deg), deg_to_rad(tp_max_roll_follow_deg))
	_tp_roll_lag -= catch_up * delta
	_tp_roll_lag = wrapf(_tp_roll_lag, -PI, PI)
	var cam_basis := _tp_basis * Basis(Vector3.BACK, -_tp_roll_lag)
	var offset := tp_offset * _zoom * _tp_distance_scale
	var orbit := Basis.from_euler(Vector3(free_look.y * 0.8, free_look.x, 0.0), EULER_ORDER_YXZ)
	var local_offset := orbit * offset
	local_offset.z += clampf(-a_local.z * tp_accel_pull, -1.5, 3.0)
	var ship_pos := ship_xf.origin
	var cam_pos := ship_pos + cam_basis * local_offset
	# Aim ahead of the ship and into the turn.
	var lead := Vector3(-w_local.y, w_local.x, 0.0) * tp_turn_lead
	var look_local := Vector3(0.0, tp_look_height, -tp_look_ahead) + lead
	look_local = look_local.lerp(Vector3(0.0, tp_look_height * 0.5, 0.0), clampf(free_look.length() * 1.5, 0.0, 1.0))
	var look_target := ship_pos + basis * look_local
	if check_obstacles:
		cam_pos = _avoid_obstacles(ship_pos, cam_pos)
	var forward := look_target - cam_pos
	if forward.length_squared() < 0.01:
		forward = -basis.z
	return Transform3D(Basis.looking_at(forward, cam_basis.y), cam_pos)


func _avoid_obstacles(from: Vector3, to: Vector3) -> Vector3:
	var world := get_world_3d()
	if world == null or _ray_query == null:
		return to
	_ray_query.from = from
	_ray_query.to = to
	var hit := world.direct_space_state.intersect_ray(_ray_query)
	if hit.is_empty():
		return to
	var hit_pos: Vector3 = hit["position"]
	return hit_pos + (from - to).normalized() * 0.8
