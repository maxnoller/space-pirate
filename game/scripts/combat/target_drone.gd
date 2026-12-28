class_name TargetDrone
extends RigidBody3D
## Unarmed practice target. Flies a circular patrol, gets knocked about by hits and
## collisions, explodes at zero health and comes back after `respawn_delay`.

signal destroyed(drone: TargetDrone)

const RADIUS := 2.4
const MAX_ACCEL := 40.0

var orbit_center := Vector3.ZERO
var orbit_radius := 80.0
var orbit_speed := 30.0
var orbit_tilt := 0.0
var orbit_phase := 0.0
var respawn_delay := 12.0
var effects: CombatEffects
var health: Health

var _angle := 0.0
var _dead_time := 0.0


func _ready() -> void:
	add_to_group(TargetTracker.GROUP)
	mass = 1500.0
	can_sleep = false
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.8
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = RADIUS
	shape.shape = sphere
	add_child(shape)
	health = Health.new()
	health.name = "Health"
	health.max_health = 80.0
	add_child(health)
	health.died.connect(_on_died)
	_build_visual()
	_place_on_orbit()


func is_alive() -> bool:
	return health.is_alive()


func _orbit_point(angle: float) -> Vector3:
	return orbit_center + Basis(Vector3.RIGHT, orbit_tilt) * Vector3(cos(angle), 0.0, sin(angle)) * orbit_radius


func _tangent(angle: float) -> Vector3:
	return (_orbit_point(angle + 0.01) - _orbit_point(angle)).normalized()


func _place_on_orbit() -> void:
	_angle = orbit_phase
	global_transform = Transform3D(Basis.IDENTITY, _orbit_point(_angle))
	linear_velocity = _tangent(_angle) * orbit_speed
	angular_velocity = Vector3(0.0, 0.7, 0.0)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if not is_alive():
		_dead_time -= delta
		if _dead_time <= 0.0:
			_respawn()
		return
	_angle = fposmod(_angle + orbit_speed / orbit_radius * delta, TAU)
	var target := _orbit_point(_angle)
	var desired := _tangent(_angle) * orbit_speed + (target - global_position).limit_length(20.0)
	linear_velocity = linear_velocity.move_toward(desired, MAX_ACCEL * delta)


func _on_died() -> void:
	if effects != null:
		effects.explosion(global_position, linear_velocity * 0.5)
	_dead_time = respawn_delay
	_set_active(false)
	destroyed.emit(self)


func _respawn() -> void:
	_set_active(true)
	health.reset()
	_place_on_orbit()


func _set_active(active: bool) -> void:
	visible = active
	freeze = not active
	collision_layer = 1 if active else 0
	collision_mask = 1 if active else 0


# --- Visual --------------------------------------------------------------------------------

static var _materials: Array[Material] = []


static func get_warmup_materials() -> Array[Material]:
	if _materials.is_empty():
		var hull := StandardMaterial3D.new()
		hull.albedo_color = Color(0.72, 0.55, 0.16)
		hull.metallic = 0.4
		hull.roughness = 0.5
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.36, 0.39, 0.42)
		dark.metallic = 0.3
		dark.roughness = 0.45
		var lamp := StandardMaterial3D.new()
		lamp.albedo_color = Color(0.1, 0.02, 0.01)
		lamp.emission_enabled = true
		lamp.emission = Color(1.0, 0.2, 0.08)
		lamp.emission_energy_multiplier = 5.0
		_materials = [hull, dark, lamp]
	return _materials


func _build_visual() -> void:
	var mats := get_warmup_materials()
	# Squat dark body between two tapered caps, a lit seam, and a yellow bumper ring on struts.
	_add_mesh(_drum(0.55, 1.15, 0.7), mats[1], Vector3(0.0, 0.5, 0.0))
	_add_mesh(_drum(1.15, 1.15, 0.12), mats[2], Vector3(0.0, 0.09, 0.0))
	_add_mesh(_drum(1.15, 0.55, 0.7), mats[1], Vector3(0.0, -0.32, 0.0))
	_add_mesh(_drum(0.5, 0.5, 0.25), mats[0], Vector3(0.0, 0.95, 0.0))
	_add_mesh(_drum(0.05, 0.05, 1.3), mats[1], Vector3(0.0, 1.6, 0.0))
	_add_mesh(_drum(0.12, 0.12, 0.16), mats[2], Vector3(0.0, 2.25, 0.0))
	_add_mesh(_drum(0.32, 0.45, 0.4), mats[0], Vector3(0.0, -0.85, 0.0))
	var ring := TorusMesh.new()
	ring.inner_radius = 1.95
	ring.outer_radius = 2.35
	ring.rings = 32
	ring.ring_segments = 8
	_add_mesh(ring, mats[0], Vector3.ZERO)
	for i in 4:
		var strut := BoxMesh.new()
		strut.size = Vector3(1.0, 0.16, 0.22)
		var a := i * TAU / 4.0
		_add_mesh(strut, mats[1], Vector3(cos(a), 0.0, -sin(a)) * 1.6).rotation.y = a


static func _drum(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	return mesh


func _add_mesh(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi
