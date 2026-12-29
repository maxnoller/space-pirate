class_name AsteroidFragment
extends RigidBody3D
## A loose lump of rock knocked off an asteroid: drifts, tumbles, collides and bursts when shot.
## Pooled by AsteroidField; it has no volume of its own.

var field: AsteroidField
var radius := 0.5
var alive := false
var age := 0.0
var ore_ware := &""
var ore_density := 0.0

var _mesh: MeshInstance3D
var _shrink := -1.0
var _health := 0.0


func _init() -> void:
	gravity_scale = 0.0
	linear_damp = 0.03
	angular_damp = 0.03
	collision_layer = 0
	collision_mask = 0
	freeze = true
	visible = false
	_mesh = MeshInstance3D.new()
	add_child(_mesh)
	create_shape_owner(self)


func setup(owner_field: AsteroidField, kind: int) -> void:
	field = owner_field
	_mesh.mesh = field.library.fragment_meshes[kind]
	_mesh.material_override = field.library.rock_material
	_mesh.visibility_range_end = 1500.0
	shape_owner_add_shape(0, field.library.fragment_shapes[kind])


func launch(point: Vector3, velocity: Vector3, metres: float, ware: StringName, density: float) -> void:
	alive = true
	age = 0.0
	radius = metres
	ore_ware = ware
	ore_density = density
	_shrink = -1.0
	_health = 6.0 + metres * 14.0
	mass = maxf(4.19 * metres * metres * metres * AsteroidBody.DENSITY, 20.0)
	_mesh.scale = Vector3.ONE * metres
	AsteroidField.set_rock_uniforms(_mesh, metres * 2.0, Vector3(randf(), randf(), randf()) * 5.0, ware, density)
	shape_owner_set_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * metres), Vector3.ZERO))
	global_transform = Transform3D(Basis(CombatEffects._random_unit(), randf() * TAU), point)
	reset_physics_interpolation()
	visible = true
	collision_layer = 1
	collision_mask = 1
	freeze = false
	sleeping = false
	linear_velocity = velocity
	angular_velocity = CombatEffects._random_unit() * randf_range(0.5, 4.0) / maxf(sqrt(metres), 0.6)


func on_projectile_hit(point: Vector3, normal: Vector3, dir: Vector3, stats: WeaponStats, power: float,
		shooter: Node, _effects: CombatEffects) -> void:
	if not alive or _shrink >= 0.0:
		return
	apply_impulse(dir * (6000.0 * power if stats.splash_radius > 0.0 else 260.0) * minf(radius, 1.0), point - global_position)
	field.debris.chips(point, normal, linear_velocity, 4, radius * 0.25, 18.0, 0.9)
	_health -= stats.damage * power
	if _health <= 0.0:
		burst(shooter)


func burst(shooter: Node) -> void:
	field.debris.chips(global_position, Vector3.UP, linear_velocity, 12, radius * 0.5, 9.0, 3.0, radius * 0.6, 0.4 if ore_density > 0.0 else 0.0)
	for i in 3:
		field.debris.dust(global_position, linear_velocity + CombatEffects._random_unit() * 4.0, radius * randf_range(3.0, 5.0), randf_range(1.0, 2.2), 0.5)
	field.debris.play(&"crumble", global_position, -4.0)
	if ore_density > 0.0:
		field.emit_yield(ore_ware, 4.19 * radius * radius * radius * ore_density, global_position, shooter, linear_velocity)
	_park()


## Shrinks away smoothly (debris limit or old age).
func retire() -> void:
	if _shrink < 0.0:
		_shrink = 1.0
		collision_layer = 0
		collision_mask = 0


func is_retiring() -> bool:
	return _shrink >= 0.0


func update(delta: float) -> void:
	age += delta
	if _shrink >= 0.0:
		_shrink -= delta / 1.2
		if _shrink <= 0.0:
			_park()
		else:
			_mesh.scale = Vector3.ONE * radius * maxf(smoothstep(0.0, 1.0, _shrink), 0.01)


func _park() -> void:
	alive = false
	visible = false
	freeze = true
	collision_layer = 0
	collision_mask = 0
	field.release_fragment(self)
