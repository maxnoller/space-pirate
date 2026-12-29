class_name TargetTracker
extends Node
## Picks the target whose lead point is closest to the ship's nose and solves the lead for
## its weapon. Targets are RigidBody3Ds in GROUP with a Health child. Only hostile ones are
## picked up automatically; anything else has to be chosen with cycle_target().

const GROUP := &"targets"
const MAX_RANGE := 3000.0
## A target chosen by hand can be followed this far.
const MANUAL_RANGE := 8000.0
## Targets are picked up within this angle of the nose.
const ACQUIRE_ANGLE := deg_to_rad(45.0)
## A target chosen with cycle_target() is kept until it is this far off the nose.
const MANUAL_KEEP_ANGLE := deg_to_rad(90.0)
## A new target must be this much closer to the nose before the lock switches. Smaller than
## AimAssist's full angle, so shots are not pulled off the target the nose is on.
const SWITCH_MARGIN := deg_to_rad(1.5)
const SCAN_INTERVAL_TICKS := 6

var ship: ShipController
var target: RigidBody3D
## True while `target` was chosen with cycle_target(). Clear it to return to automatic.
var manual_lock := false

var _ticks := 0


func _physics_process(_delta: float) -> void:
	if ship == null or ship.weapon == null:
		return
	if not is_targetable(target):
		target = null
		manual_lock = false
		_ticks = 0
	if _ticks <= 0:
		_ticks = SCAN_INTERVAL_TICKS
		_scan()
	_ticks -= 1
	ship.weapon.convergence = ShipWeapon.DEFAULT_CONVERGENCE if target == null \
		else maxf(ship.global_position.distance_to(target.global_position), 60.0)


## False for null, freed, removed and dead bodies. The parameter is a Variant because Godot
## refuses to pass a freed object to a typed one.
static func is_targetable(candidate: Variant) -> bool:
	if not is_instance_valid(candidate):
		return false
	var body := candidate as RigidBody3D
	if body == null or not body.is_inside_tree() or body.is_queued_for_deletion():
		return false
	var health := Health.of(body)
	return health != null and health.is_alive()


## Ships say what they are; anything else that can be shot at (drones) counts as hostile.
static func relation_of(body: Node) -> ShipController.Relation:
	return (body as ShipController).relation if body is ShipController else ShipController.Relation.HOSTILE


## Locks the next target in front of the ship (in scene order, so repeated calls visit all of
## them). It stays locked until it dies, leaves MAX_RANGE or falls behind the ship.
func cycle_target() -> void:
	if ship == null or ship.weapon == null:
		return
	var choices: Array[RigidBody3D] = []
	var others: Array[RigidBody3D] = []
	for node in get_tree().get_nodes_in_group(GROUP):
		var body := node as RigidBody3D
		if body == ship or not is_targetable(body) or _nose_angle(body, MANUAL_RANGE) >= ACQUIRE_ANGLE:
			continue
		if relation_of(body) == ShipController.Relation.HOSTILE:
			choices.append(body)
		else:
			others.append(body)
	# Enemies come first, then everybody else.
	choices.append_array(others)
	if not choices.is_empty():
		target = choices[(choices.find(target) + 1) % choices.size()]
		manual_lock = true


## Angle between the nose and the target's lead point (or the target itself while the weapon
## cannot reach it). INF beyond `reach`.
func _nose_angle(body: RigidBody3D, reach := MAX_RANGE) -> float:
	var to := body.global_position - ship.global_position
	if to.length() > reach:
		return INF
	var stats := ship.weapon.stats
	var lead := Ballistics.lead_offset(to, body.linear_velocity - ship.linear_velocity,
		stats.muzzle_speed, stats.lifetime)
	return (-ship.global_basis.z).angle_to(lead if lead.is_finite() else to)


func _scan() -> void:
	var best: RigidBody3D = null
	var best_angle := ACQUIRE_ANGLE
	if target != null:
		var current := _nose_angle(target, MANUAL_RANGE if manual_lock else MAX_RANGE)
		if manual_lock and current < MANUAL_KEEP_ANGLE:
			return
		manual_lock = false
		if current < ACQUIRE_ANGLE and relation_of(target) == ShipController.Relation.HOSTILE:
			best = target
			best_angle = current - SWITCH_MARGIN
	for node in get_tree().get_nodes_in_group(GROUP):
		var body := node as RigidBody3D
		if body == target or body == ship or not is_targetable(body) \
				or relation_of(body) != ShipController.Relation.HOSTILE:
			continue
		var angle := _nose_angle(body)
		if angle < best_angle:
			best = body
			best_angle = angle
	target = best


## World point to put the nose on to hit the target now with the ship's current weapon, or
## Vector3.INF if out of range.
func get_lead_point() -> Vector3:
	if ship == null or ship.weapon == null:
		return Vector3.INF
	return get_lead_point_for(ship.weapon.stats.muzzle_speed, ship.weapon.stats.lifetime)


## Same for any weapon's muzzle speed and round lifetime.
## Uses interpolated positions, so it is smooth when called from _process/_draw.
func get_lead_point_for(muzzle_speed: float, lifetime: float) -> Vector3:
	if ship == null or not is_targetable(target):
		return Vector3.INF
	var origin := ship.get_global_transform_interpolated().origin
	var offset := Ballistics.lead_offset(
		target.get_global_transform_interpolated().origin - origin,
		target.linear_velocity - ship.get_linear_velocity_interpolated(), muzzle_speed, lifetime)
	return origin + offset if offset.is_finite() else Vector3.INF
