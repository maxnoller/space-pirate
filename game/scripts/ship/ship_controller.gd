class_name ShipController
extends RigidBody3D
## Ship body with a Newtonian flight model and optional flight assist (FA).
##
## The body is a regular RigidBody3D (collisions with asteroids/stations are resolved by
## the physics engine), but thrusters change the velocity directly inside
## _integrate_forces. That keeps the handling independent of the collision shape's
## inertia tensor and makes it exactly match FlightModel (which is unit tested).
##
## FA on : W/S set a persistent throttle (commanded forward speed), strafe/vertical inputs
##         command a lateral velocity, rotation inputs command a turn rate. Thrusters
##         counter every deviation (drift, spin) automatically.
## FA off: inputs fire the thrusters directly. Nothing is damped: drift and spin persist.
## Local frame: +X right, +Y up, -Z forward.

signal flight_assist_changed(enabled: bool)
signal full_stop_changed(active: bool)
## Emitted when the hull touches another body (for damage/sfx later). Speed in m/s.
signal collided(body: Node, impact_speed: float)
## A collision changed the ship's velocity by `delta_v` m/s within one physics step.
signal crashed(delta_v: float)
signal travel_changed(state: Travel, reason: String)

## How the player's company stands to this ship; decides colours and automatic targeting.
enum Relation { NEUTRAL, HOSTILE, FRIENDLY, OWN }
## Travel drive: charge up, race along the nose, brake back to flight speed.
enum Travel { OFF, CHARGING, ACTIVE, BRAKING }

const TRAVEL_CHARGE_TIME := 1.8
const TRAVEL_ACCEL := 750.0
const TRAVEL_BRAKE := 1400.0
## Emergency braking, when something solid is ahead.
const TRAVEL_HARD_BRAKE := 6000.0
## Turn rate while travelling, as a fraction of the normal one.
const TRAVEL_TURN := 0.4

@export var stats: ShipStats
@export var ship_class: StringName = &"marlin"
## Computer-flown ships skip the per-ship lights, plumes and jets. The world draws the engines of
## all of them in one batch instead (EngineGlows).
@export var simple := false

## Id of the ShipState this body stands for, -1 = none.
var sim_id := -1
var faction: StringName = &""
var relation := Relation.NEUTRAL
var health: ShipHealth
## Far ships run the flight model only every n-th tick; between, they coast.
var tick_divisor := 1
var travel_state := Travel.OFF
var travel_charge := 0.0
var travel_speed := 2500.0

var command := ShipCommand.new()
var flight_assist := true
## -1..1. Positive maps to max_speed_forward, negative to max_speed_reverse.
var throttle := 0.0
var boost_energy := 0.0
var is_boosting := false
## True after the boost tank ran dry, until boost_min_to_start is regenerated.
var boost_locked := false
var full_stop_active := false
## Smoothed world-space acceleration the pilot feels (thrust + collisions). Used by cameras.
var felt_acceleration := Vector3.ZERO
## Thruster acceleration commanded during the last physics step (local space).
var thruster_accel_local := Vector3.ZERO
## Angular acceleration commanded during the last physics step (local space, rad/s²).
var angular_accel_local := Vector3.ZERO
## Main engine output: 0..1 at normal thrust, up to boost_thrust_multiplier while boosting.
var main_engine_output := 0.0

var model: ShipModel
## Optional guns (child nodes "Weapon" and "HeavyWeapon"); null when not fitted.
var weapon: ShipWeapon
var heavy_weapon: ShipWeapon
## Null unless the model has turrets.
var turrets: ShipTurrets

var _boost_regen_timer := 0.0
var _prev_velocity := Vector3.ZERO
var _throttle_detent := false
var _prev_lin_vel := Vector3.ZERO
var _curr_lin_vel := Vector3.ZERO
var _prev_ang_vel := Vector3.ZERO
var _curr_ang_vel := Vector3.ZERO
var _prev_felt_accel := Vector3.ZERO
var _prev_engine_output := 0.0
var _hard_brake := false
## Speed the travel drive brakes to; INF = ordinary flight speed.
var _brake_to := INF
var _tick := 0
# Limits from `stats`, which never change after _ready.
var _accel_pos := Vector3.ZERO
var _accel_neg := Vector3.ZERO
var _accel_neg_boost := Vector3.ZERO
var _max_rate := Vector3.ZERO
var _max_alpha := Vector3.ZERO


func _ready() -> void:
	if stats == null:
		stats = ShipStats.new()
	_accel_pos = FlightModel.accel_limits_positive(stats)
	_accel_neg = FlightModel.accel_limits_negative(stats)
	_accel_neg_boost = FlightModel.accel_limits_negative(stats, stats.boost_thrust_multiplier)
	_max_rate = stats.max_rotation_rate_rad()
	_max_alpha = stats.rotation_accel_rad()
	_tick = get_instance_id() % 8
	mass = stats.mass_kg
	gravity_scale = 0.0
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false
	continuous_cd = true
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.3
	mat.friction = 0.3
	physics_material_override = mat
	boost_energy = stats.boost_energy_max
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(func(body: Node) -> void: collided.emit(body, _prev_velocity.length()))
	model = get_node_or_null("Model") as ShipModel
	weapon = get_node_or_null("Weapon") as ShipWeapon
	heavy_weapon = get_node_or_null("HeavyWeapon") as ShipWeapon
	health = Health.of(self) as ShipHealth
	travel_speed = float(GameData.SHIP_CLASSES.get(ship_class, {}).get("travel_speed", travel_speed))
	_build_collision()
	turrets = ShipTurrets.attach(self)
	if simple:
		# The pilot sets the throttle directly and nobody sits in this cockpit.
		set_physics_process(false)
	else:
		_attach_engine_effects()


# --- Public API ------------------------------------------------------------------------

func toggle_flight_assist() -> void:
	set_flight_assist(not flight_assist)


func set_flight_assist(enabled: bool) -> void:
	if enabled == flight_assist:
		return
	flight_assist = enabled
	if flight_assist:
		# Pick up the current forward speed so switching FA on doesn't slam the brakes.
		throttle = FlightModel.speed_to_throttle(stats, get_forward_speed())
	flight_assist_changed.emit(flight_assist)


## Kill all velocity (works with FA off too). Cancelled by any translation input.
func request_full_stop() -> void:
	throttle = 0.0
	if not full_stop_active:
		full_stop_active = true
		full_stop_changed.emit(true)


## Gives the controls back after a full stop, for an autopilot taking over.
func cancel_full_stop() -> void:
	_set_full_stop(false)


## Moves the ship somewhere else at once, without drawing the way there.
func place(xf: Transform3D, velocity := Vector3.ZERO) -> void:
	global_transform = xf.orthonormalized()
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO
	_prev_velocity = velocity
	_prev_lin_vel = velocity
	_curr_lin_vel = velocity
	_prev_ang_vel = Vector3.ZERO
	_curr_ang_vel = Vector3.ZERO
	felt_acceleration = Vector3.ZERO
	_prev_felt_accel = Vector3.ZERO
	reset_physics_interpolation()


## Back to a parked, cold ship: used when a body is recycled for another ship.
func reset_controls() -> void:
	command.reset()
	throttle = 0.0
	flight_assist = true
	is_boosting = false
	boost_locked = false
	boost_energy = stats.boost_energy_max
	full_stop_active = false
	main_engine_output = 0.0
	travel_state = Travel.OFF
	travel_charge = 0.0


## Largest half extent of the hull along the flight direction.
func get_half_length() -> float:
	return model.get_bounds().size.z * 0.5 if model != null else 6.0


## Starts charging the travel drive.
func engage_travel() -> void:
	if travel_state == Travel.OFF or travel_state == Travel.BRAKING:
		_set_travel(Travel.CHARGING, "")


## Ends or cancels travel. `hard` brakes as quickly as the frame can take.
## `to_speed` brakes below flight speed, for something solid ahead.
func stop_travel(reason := "", hard := false, to_speed := INF) -> void:
	if travel_state == Travel.CHARGING:
		_set_travel(Travel.OFF, reason)
	elif travel_state == Travel.ACTIVE:
		_hard_brake = hard
		_brake_to = to_speed
		_set_travel(Travel.BRAKING, reason)
	elif travel_state == Travel.BRAKING:
		_hard_brake = _hard_brake or hard
		_brake_to = minf(_brake_to, to_speed)


func is_travelling() -> bool:
	return travel_state == Travel.ACTIVE or travel_state == Travel.BRAKING


## Metres needed to brake from `speed` to flight speed.
static func travel_brake_distance(speed: float) -> float:
	return speed * speed / (2.0 * TRAVEL_BRAKE)


func _set_travel(state: Travel, reason: String) -> void:
	travel_state = state
	travel_charge = 0.0
	if state == Travel.CHARGING:
		_hard_brake = false
	travel_changed.emit(state, reason)


func set_throttle(value: float) -> void:
	throttle = clampf(value, -1.0, 1.0)


func get_local_velocity() -> Vector3:
	return global_basis.orthonormalized().transposed() * linear_velocity


func get_forward_speed() -> float:
	return -get_local_velocity().z


func get_speed() -> float:
	return linear_velocity.length()


## Forward speed FA is currently trying to hold.
func get_commanded_forward_speed() -> float:
	if full_stop_active:
		return 0.0
	if is_boosting:
		return stats.boost_max_speed
	return FlightModel.throttle_to_speed(stats, throttle)


func get_boost_fraction() -> float:
	return boost_energy / stats.boost_energy_max


## Physics-interpolated getters for _process consumers (camera, HUD, dust, exhaust)
## so 165+ Hz displays get smooth motion without 60 Hz stepping.
func get_linear_velocity_interpolated() -> Vector3:
	return _prev_lin_vel.lerp(_curr_lin_vel, Engine.get_physics_interpolation_fraction())


func get_angular_velocity_interpolated() -> Vector3:
	return _prev_ang_vel.lerp(_curr_ang_vel, Engine.get_physics_interpolation_fraction())


func get_felt_acceleration_interpolated() -> Vector3:
	return _prev_felt_accel.lerp(felt_acceleration, Engine.get_physics_interpolation_fraction())


func get_speed_interpolated() -> float:
	return get_linear_velocity_interpolated().length()


func get_forward_speed_interpolated() -> float:
	var basis := get_global_transform_interpolated().basis.orthonormalized()
	return -(basis.transposed() * get_linear_velocity_interpolated()).z


func get_main_engine_output_interpolated() -> float:
	return lerpf(_prev_engine_output, main_engine_output, Engine.get_physics_interpolation_fraction())


# --- Simulation --------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_update_throttle(delta)
	# The travel drive carries the pilot along: only a hint of its huge acceleration is felt.
	var limit := 250.0 if travel_state == Travel.OFF else 30.0
	var raw_accel := ((linear_velocity - _prev_velocity) / delta).limit_length(limit)
	_prev_velocity = linear_velocity
	_prev_felt_accel = felt_acceleration
	felt_acceleration = felt_acceleration.lerp(raw_accel, 1.0 - exp(-14.0 * delta))


func _update_throttle(delta: float) -> void:
	var axis := command.translation.z
	if full_stop_active:
		if command.translation.length() > 0.1:
			_set_full_stop(false)
		else:
			return
	if not flight_assist:
		return
	if absf(axis) < 0.05:
		_throttle_detent = false
		return
	if _throttle_detent:
		return
	var new_throttle := clampf(throttle + axis * stats.throttle_rate * delta, -1.0, 1.0)
	# Detent at zero: crossing from forward to reverse (or back) needs a fresh key press.
	if throttle != 0.0 and signf(new_throttle) != signf(throttle):
		new_throttle = 0.0
		_throttle_detent = true
	throttle = new_throttle


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var velocity := state.linear_velocity
	if state.get_contact_count() > 0:
		var delta_v := velocity.distance_to(_curr_lin_vel)
		if delta_v > 5.0:
			crashed.emit.call_deferred(delta_v)
	_tick += 1
	if tick_divisor > 1 and _tick % tick_divisor != 0 and travel_state == Travel.OFF:
		_curr_lin_vel = velocity
		return
	var dt := state.step * (tick_divisor if travel_state == Travel.OFF else 1)
	_prev_lin_vel = velocity
	_prev_ang_vel = state.angular_velocity
	_prev_engine_output = main_engine_output
	var basis := state.transform.basis.orthonormalized()
	var to_local := basis.transposed()
	var v_local := to_local * velocity
	var w_local := to_local * state.angular_velocity

	_update_boost(dt)
	var assisted := flight_assist or full_stop_active or travel_state != Travel.OFF

	# Linear
	if is_travelling():
		state.linear_velocity = _travel_velocity(velocity, -basis.z, dt)
	else:
		if travel_state == Travel.CHARGING:
			travel_charge += dt / TRAVEL_CHARGE_TIME
			if travel_charge >= 1.0:
				_set_travel.call_deferred(Travel.ACTIVE, "")
		var neg_limits := _accel_neg_boost if is_boosting else _accel_neg
		var accel: Vector3
		if assisted:
			var target := Vector3.ZERO
			if not full_stop_active:
				target = FlightModel.target_local_velocity(stats, command.translation, get_commanded_forward_speed())
			accel = FlightModel.assist_linear_accel(v_local, target, stats.fa_linear_response, _accel_pos, neg_limits, dt)
		else:
			var input := Vector3(command.translation.x, command.translation.y, -command.translation.z)
			if is_boosting:
				input.z = -1.0
			accel = FlightModel.raw_thrust_accel(input, _accel_pos, neg_limits)
		thruster_accel_local = accel
		main_engine_output = maxf(-accel.z, 0.0) / _accel_neg.z
		var new_velocity := basis * (v_local + accel * dt)
		state.linear_velocity = new_velocity.limit_length(stats.max_speed_absolute)

	# Angular
	var rot_cmd := FlightModel.command_to_local_rotation(command.rotation)
	var alpha: Vector3
	if assisted:
		var rate := _max_rate * (TRAVEL_TURN if is_travelling() else 1.0)
		alpha = FlightModel.assist_angular_accel(w_local, rot_cmd * rate, stats.fa_angular_response, _max_alpha, dt)
	else:
		alpha = rot_cmd * _max_alpha
	angular_accel_local = alpha
	var new_w := (w_local + alpha * dt).clamp(-_max_rate * 2.5, _max_rate * 2.5)
	state.angular_velocity = basis * new_w
	_curr_lin_vel = state.linear_velocity
	_curr_ang_vel = state.angular_velocity

	if full_stop_active and v_local.length() < 0.3 and w_local.length() < 0.02 \
			and command.rotation.length() < 0.05:
		_set_full_stop.call_deferred(false)


## The drive drags the velocity along the nose, so steering at 3 km/s stays easy.
func _travel_velocity(velocity: Vector3, nose: Vector3, dt: float) -> Vector3:
	var speed := velocity.length()
	var dir := nose
	if speed > 1.0:
		var along := velocity / speed
		if along.dot(nose) > -0.95:
			dir = along.slerp(nose, 1.0 - exp(-5.0 * dt)).normalized()
	thruster_accel_local = Vector3.ZERO
	if travel_state == Travel.ACTIVE:
		main_engine_output = 2.0
		speed = move_toward(speed, travel_speed, TRAVEL_ACCEL * dt)
	else:
		main_engine_output = 0.2
		var top := minf(stats.max_speed_forward, _brake_to)
		var goal := minf(stats.max_speed_forward * clampf(throttle, 0.0, 1.0), top)
		speed = move_toward(speed, goal, (TRAVEL_HARD_BRAKE if _hard_brake else TRAVEL_BRAKE) * dt)
		if speed <= top:
			_set_travel.call_deferred(Travel.OFF, "")
	return dir * speed


func _update_boost(dt: float) -> void:
	if boost_locked and (not command.boost) and boost_energy >= stats.boost_min_to_start:
		boost_locked = false
	var wants := command.boost and not full_stop_active and not boost_locked and not is_travelling()
	if wants and boost_energy > 0.0:
		is_boosting = true
		boost_energy = maxf(boost_energy - stats.boost_drain_per_second * dt, 0.0)
		_boost_regen_timer = stats.boost_regen_delay
		if boost_energy <= 0.0:
			boost_locked = true
	else:
		is_boosting = false
		if _boost_regen_timer > 0.0:
			_boost_regen_timer -= dt
		else:
			boost_energy = minf(boost_energy + stats.boost_regen_per_second * dt, stats.boost_energy_max)


func _set_full_stop(active: bool) -> void:
	if full_stop_active == active:
		return
	full_stop_active = active
	full_stop_changed.emit(active)


# --- Setup -----------------------------------------------------------------------------

func _build_collision() -> void:
	var aabb := AABB(Vector3(-4.3, -0.9, -5.5), Vector3(8.6, 2.2, 11.0))
	if model != null:
		aabb = model.get_bounds()
	var center := aabb.get_center()
	var length := aabb.size.z
	# Box inertia approximation; only matters for collision response since thrusters set
	# velocities directly.
	var s := aabb.size
	inertia = Vector3(
		mass / 12.0 * (s.y * s.y + s.z * s.z),
		mass / 12.0 * (s.x * s.x + s.z * s.z),
		mass / 12.0 * (s.x * s.x + s.y * s.y))
	var parts: Array = ShipHull.of(ship_class).collision if model != null and not model.is_placeholder else []
	if not parts.is_empty():
		ModelParts.add_shapes(self, parts)
		return

	var hull := CollisionShape3D.new()
	hull.name = "HullShape"
	var capsule := CapsuleShape3D.new()
	capsule.radius = clampf(aabb.size.y * 0.42, 0.6, 1.6)
	capsule.height = maxf(length, capsule.radius * 2.0 + 0.1)
	hull.shape = capsule
	hull.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	hull.position = Vector3(0.0, center.y, center.z)
	add_child(hull)

	var wings := CollisionShape3D.new()
	wings.name = "WingShape"
	var box := BoxShape3D.new()
	box.size = Vector3(aabb.size.x * 0.95, maxf(aabb.size.y * 0.15, 0.3), length * 0.3)
	wings.shape = box
	wings.position = Vector3(0.0, center.y - aabb.size.y * 0.1, center.z + length * 0.12)
	add_child(wings)


func _attach_engine_effects() -> void:
	if model == null:
		return
	var jets := RcsJets.new()
	jets.name = "RcsJets"
	jets.ship = self
	add_child(jets)
	var nozzles: Array[Node3D] = [model.thruster_main]
	for extra_name in ["Thruster_L", "Thruster_R"]:
		var extra := model.find_marker(extra_name)
		if extra != null:
			nozzles.append(extra)
	for i in nozzles.size():
		var nozzle := nozzles[i]
		if nozzle == null:
			continue
		var exhaust := EngineExhaust.new()
		exhaust.name = "EngineExhaust"
		exhaust.ship = self
		exhaust.size_scale = ModelParts.extra(nozzle, "radius", 0.62 if i == 0 else 0.341) / 0.62 * model.visual_root.scale.x
		exhaust.with_trail = i == 0
		nozzle.add_child(exhaust)
		# Always exhaust along the ship's +Z, whatever the marker's own orientation/scale.
		exhaust.global_basis = global_basis.orthonormalized()
