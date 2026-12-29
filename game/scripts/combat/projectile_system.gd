class_name ProjectileSystem
extends Node3D
## Simulates every round in flight and draws them in one MultiMesh.
##
## Rounds are plain data, not nodes. Each physics tick sweeps a ray over the distance a round
## travels, so fast rounds cannot skip through thin targets. Drawing interpolates between the
## last two ticks (like the ship) for smooth motion above 60 Hz.

## `health` is null for things that cannot be damaged (rocks, station).
signal hit(body: Node3D, shooter: Node, health: Health, killed: bool)
## Once per round that strikes something (area damage may emit `hit` for several bodies).
signal impacted(point: Vector3, body: Node3D, stats: WeaponStats)
signal spawned(origin: Vector3, stats: WeaponStats, shooter: Node)

const MAX_ROUNDS := 512
const MAX_BOLTS := 16
const STREAK_SHADER := preload("res://shaders/streak.gdshader")

var effects: CombatEffects

var _count := 0
var _prev := PackedVector3Array()
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _dir := PackedVector3Array()
var _age := PackedFloat32Array()
## Damage/size multiplier (charge level of heavy weapons).
var _power := PackedFloat32Array()
var _stats: Array[WeaponStats] = []
var _shooter_ids := PackedInt64Array()
var _excludes: Array[Array] = []

var _query := PhysicsRayQueryParameters3D.new()
var _splash_shape := SphereShape3D.new()
var _splash_query := PhysicsShapeQueryParameters3D.new()
var _multimesh: MultiMesh
var _bolt_mm: MultiMesh
var _material: ShaderMaterial


func _ready() -> void:
	# After ships and weapons, so a new round already moves during the tick it was fired in.
	process_physics_priority = 10
	process_priority = 10
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_prev.resize(MAX_ROUNDS)
	_pos.resize(MAX_ROUNDS)
	_vel.resize(MAX_ROUNDS)
	_dir.resize(MAX_ROUNDS)
	_age.resize(MAX_ROUNDS)
	_power.resize(MAX_ROUNDS)
	_stats.resize(MAX_ROUNDS)
	_shooter_ids.resize(MAX_ROUNDS)
	_excludes.resize(MAX_ROUNDS)
	# A target can move over a round's position between two ticks; still count that as a hit.
	_query.hit_from_inside = true
	_material = ShaderMaterial.new()
	_material.shader = STREAK_SHADER
	_multimesh = CombatEffects.make_batch(self, "Tracers", _material, MAX_ROUNDS)
	var bolt_material := ShaderMaterial.new()
	bolt_material.shader = CombatEffects.GLOW_SHADER
	_bolt_mm = CombatEffects.make_batch(self, "Bolts", bolt_material, MAX_BOLTS * 2)
	_splash_query.shape = _splash_shape


func get_material() -> Material:
	return _material


func get_active_count() -> int:
	return _count


## Removes every round, e.g. when the sector around them is replaced.
func clear() -> void:
	_count = 0


func spawn(origin: Vector3, dir: Vector3, inherited_velocity: Vector3, stats: WeaponStats, shooter: Node, power: float = 1.0) -> void:
	if _count >= MAX_ROUNDS:
		return
	var i := _count
	_count += 1
	_prev[i] = origin
	_pos[i] = origin
	_dir[i] = dir
	_vel[i] = inherited_velocity + dir * stats.muzzle_speed
	_age[i] = 0.0
	_power[i] = power
	_stats[i] = stats
	_shooter_ids[i] = shooter.get_instance_id() if shooter != null else 0
	_excludes[i] = [(shooter as CollisionObject3D).get_rid()] if shooter is CollisionObject3D else []
	spawned.emit(origin, stats, shooter)


func _physics_process(delta: float) -> void:
	if _count == 0:
		return
	var space := get_world_3d().direct_space_state
	var i := 0
	while i < _count:
		var from := _pos[i]
		var to := from + _vel[i] * delta
		_query.from = from
		_query.to = to
		_query.exclude = _excludes[i]
		var result := space.intersect_ray(_query)
		if not result.is_empty():
			_resolve_hit(i, result)
			_remove(i)
			continue
		if _stats[i].proximity_fuse > 0.0 and _check_fuse(i, from, to):
			_remove(i)
			continue
		_prev[i] = from
		_pos[i] = to
		_age[i] += delta
		if _age[i] >= _stats[i].lifetime:
			_remove(i)
			continue
		i += 1


func _resolve_hit(i: int, result: Dictionary) -> void:
	var body := result.collider as Node3D
	var point: Vector3 = result.position
	var normal: Vector3 = result.normal
	if normal.length_squared() < 0.5:  # ray started inside the shape
		normal = -_dir[i]
	var stats := _stats[i]
	var body_velocity := Vector3.ZERO
	if body is RigidBody3D:
		var rb := body as RigidBody3D
		body_velocity = rb.linear_velocity
		rb.apply_impulse(_dir[i] * stats.impact_impulse * _power[i], point - rb.global_position)
	var health := Health.of(body)
	if effects != null:
		if stats.bolt_glow_size > 0.0:
			effects.plasma_burst(point, normal, body_velocity, stats.tracer_color, _power[i])
		elif health is ShipHealth and (health as ShipHealth).shield > 0.0:
			effects.shield_impact(point, normal, body_velocity)
		else:
			effects.impact(point, normal, body_velocity, stats.tracer_color)
		# Marks are placed in world space, so only on bodies that never move.
		if body is StaticBody3D and not body is AnimatableBody3D:
			effects.scorch(point, normal, 3.0 if stats.splash_radius > 0.0 else 1.0)
	var shooter := _shooter_of(i)
	var killed := _damage(health, stats.damage * _power[i], body, shooter)
	var power := _power[i]
	if body.has_method(&"on_projectile_hit"):  # rocks deform instead of losing Health
		body.on_projectile_hit(point, normal, _dir[i], stats, power, shooter, effects)
	impacted.emit(point, body, stats)
	hit.emit(body, shooter, health, killed)
	if stats.splash_radius > 0.0:
		_splash(point, stats, power, body, shooter)


## Detonates round i if it passes its closest point to a target during this step.
func _check_fuse(i: int, from: Vector3, to: Vector3) -> bool:
	var fuse := _stats[i].proximity_fuse
	for node in get_tree().get_nodes_in_group(TargetTracker.GROUP):
		if node.get_instance_id() == _shooter_ids[i] or not TargetTracker.is_targetable(node):
			continue
		var center := (node as Node3D).global_position
		var point := Geometry3D.get_closest_point_to_segment(center, from, to)
		# Still approaching: wait, it may yet hit directly.
		if point.distance_to(center) > fuse or point.is_equal_approx(to):
			continue
		var stats := _stats[i]
		var shooter := _shooter_of(i)
		if effects != null:
			effects.plasma_burst(point, -_dir[i], Vector3.ZERO, stats.tracer_color, _power[i])
		impacted.emit(point, null, stats)
		_splash(point, stats, _power[i], null, shooter)
		return true
	return false


func _splash(point: Vector3, stats: WeaponStats, power: float, direct: Node3D, shooter: Node) -> void:
	_splash_shape.radius = stats.splash_radius
	_splash_query.transform = Transform3D(Basis.IDENTITY, point)
	for result in get_world_3d().direct_space_state.intersect_shape(_splash_query, 16):
		var body := result.collider as Node3D
		if body == direct or body == shooter:
			continue
		var health := Health.of(body)
		if health == null or not health.is_alive():
			continue
		var falloff := 1.0 - clampf(body.global_position.distance_to(point) / stats.splash_radius, 0.0, 1.0)
		if falloff > 0.0:
			hit.emit(body, shooter, health, _damage(health, stats.damage * power * falloff, body, shooter))


func _shooter_of(i: int) -> Node:
	var id := _shooter_ids[i]
	return instance_from_id(id) as Node if id != 0 and is_instance_id_valid(id) else null


## Returns true for the killing blow. Computer pilots do not hurt their own side by accident.
func _damage(health: Health, amount: float, body: Node, shooter: Node) -> bool:
	if health == null:
		return false
	var by := shooter as ShipController
	var ship := body as ShipController
	if by != null and ship != null and by.simple and by.faction == ship.faction:
		return false
	health.last_attacker_id = shooter.get_instance_id() if shooter != null else 0
	return health.apply_damage(amount)


func _remove(i: int) -> void:
	_count -= 1
	var last := _count
	if i != last:
		_prev[i] = _prev[last]
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_dir[i] = _dir[last]
		_age[i] = _age[last]
		_power[i] = _power[last]
		_stats[i] = _stats[last]
		_shooter_ids[i] = _shooter_ids[last]
		_excludes[i] = _excludes[last]


func _process(_delta: float) -> void:
	_multimesh.visible_instance_count = _count
	if _count == 0:
		_bolt_mm.visible_instance_count = 0
		return
	var f := Engine.get_physics_interpolation_fraction()
	var tick := 1.0 / Engine.physics_ticks_per_second
	var bolts := 0
	for i in _count:
		var s := _stats[i]
		var travelled := maxf(_age[i] - (1.0 - f) * tick, 0.0) * s.muzzle_speed
		# The streak grows out of the barrel instead of reaching back through the ship.
		var length := clampf(travelled, 0.01, s.tracer_length)
		var head := _prev[i].lerp(_pos[i], f)
		var fade := clampf((s.lifetime - _age[i]) / 0.25, 0.0, 1.0)
		_multimesh.set_instance_transform(i, CombatEffects.streak_transform(
			head - _dir[i] * length * 0.5, _dir[i] * length, s.tracer_width * _power[i]))
		_multimesh.set_instance_color(i, Color(s.tracer_color * 5.0 * fade, 1.0))
		if s.bolt_glow_size > 0.0 and bolts <= MAX_BOLTS * 2 - 2:
			# Coloured halo plus a white-hot core, with a slight shimmer.
			var size := s.bolt_glow_size * _power[i] * randf_range(0.92, 1.08)
			_bolt_mm.set_instance_transform(bolts, Transform3D(Basis.from_scale(Vector3.ONE * size), head))
			_bolt_mm.set_instance_color(bolts, Color(s.tracer_color * 2.5 * fade, 1.0))
			_bolt_mm.set_instance_transform(bolts + 1, Transform3D(Basis.from_scale(Vector3.ONE * size * 0.4), head))
			_bolt_mm.set_instance_color(bolts + 1, Color(Color(0.8, 1.0, 0.95) * 8.0 * fade, 1.0))
			bolts += 2
	_bolt_mm.visible_instance_count = bolts
