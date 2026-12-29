class_name ShipWeapon
extends Node3D
## Fixed forward weapon of a ShipController: automatic (heat limited) or charged (hold to
## charge, release to fire), depending on its WeaponStats. Reads ShipCommand.fire, or
## fire_secondary when `secondary` is set. Several muzzles fire in turn.
## Rounds are handed to `projectiles`, which must be assigned by the scene (see main.gd).

## power: 0..1 damage multiplier (always 1 for automatic weapons).
signal fired(power: float)
signal overheated_changed(overheated: bool)
signal charge_started
signal charge_cancelled
## A charged weapon can be charged again after its last shot.
signal rearmed
## Trigger pulled while the weapon cannot fire.
signal dry_fired

enum Mount { NOSE, WINGTIPS }

const FLASH_TIME := 0.05
const DEFAULT_CONVERGENCE := 1000.0
const GLOW_SHADER := preload("res://shaders/glow_sprite.gdshader")

@export var stats: WeaponStats
@export var mount := Mount.NOSE
@export var secondary := false

var ship: ShipController
var projectiles: ProjectileSystem
## Optional: bends shots towards the tracked target's intercept point.
var aim_assist: AimAssist
var tracker: TargetTracker
var heat := 0.0
var overheated := false
## 0..1, charged weapons only.
var charge := 0.0
var shots_fired := 0
## Distance at which rounds cross the ship's nose line. TargetTracker sets it on the primary
## weapon; the secondary follows it.
var convergence := DEFAULT_CONVERGENCE
var muzzles: Array[Node3D] = []
## Computer pilots aim their guns a few degrees off the nose: a world direction, or zero.
var gimbal_direction := Vector3.ZERO

var _cooldown := 0.0
var _since_shot := 1000.0
var _was_pressed := false
var _next_muzzle := 0
var _flash := 0.0
var _flash_index := 0
var _flash_materials: Array[ShaderMaterial] = []
var _flash_meshes: Array[MeshInstance3D] = []
var _flash_lights: Array[OmniLight3D] = []


func _ready() -> void:
	if stats == null:
		stats = WeaponStats.new()
	ship = get_parent() as ShipController
	# The Model sibling comes first in the scene, so its markers exist already.
	var model := get_parent().get_node_or_null("Model") as ShipModel
	if model != null:
		if mount == Mount.WINGTIPS:
			muzzles = WingGunMounts.attach(model)
		else:
			muzzles = model.get_gun_muzzles(secondary)
	if muzzles.is_empty():
		muzzles.append(self)
	if ship != null and ship.simple:
		set_process(false)
		return
	for muzzle in muzzles:
		_build_flash(muzzle)


func get_heat_fraction() -> float:
	return heat / stats.heat_capacity


## 0..1 progress of the pause after a charged shot; 1 = ready to charge.
func get_rearm_fraction() -> float:
	return 1.0 - clampf(_cooldown * stats.rounds_per_second, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	var was_cooling := _cooldown > 0.0
	_cooldown -= delta
	_since_shot += delta
	var pressed := ship != null and projectiles != null and not ship.is_travelling() \
		and (ship.command.fire_secondary if secondary else ship.command.fire)
	if pressed and not _was_pressed and (overheated or (stats.is_charged() and _cooldown > 0.0)):
		dry_fired.emit()
	_was_pressed = pressed
	if stats.is_charged():
		_update_charged(pressed, was_cooling, delta)
	else:
		while pressed and not overheated and _cooldown <= 0.00001:
			_fire(1.0)
			_cooldown += 1.0 / stats.rounds_per_second
	_cooldown = maxf(_cooldown, 0.0)

	if _since_shot > stats.cooling_delay:
		heat = maxf(heat - stats.cooling_per_second * delta, 0.0)
	if overheated and get_heat_fraction() <= stats.overheat_reset_fraction:
		overheated = false
		overheated_changed.emit(false)


func _update_charged(pressed: bool, was_cooling: bool, delta: float) -> void:
	if was_cooling and _cooldown <= 0.0:
		rearmed.emit()
	if pressed:
		if _cooldown > 0.0:
			return
		if charge == 0.0:
			charge_started.emit()
		charge = minf(charge + delta / stats.charge_time, 1.0)
	elif charge > 0.0:
		if charge >= stats.min_charge:
			_fire(charge)
			_cooldown = 1.0 / stats.rounds_per_second
		else:
			charge_cancelled.emit()
		charge = 0.0


## Unassisted firing direction from a muzzle: converges with the nose line.
func get_aim_direction(origin: Vector3) -> Vector3:
	var distance := ship.weapon.convergence if secondary and ship.weapon != null else convergence
	return (ship.global_position - ship.global_basis.z.normalized() * distance - origin).normalized()


## True while aim assist would put the next shot on the tracked target.
func is_assist_engaged() -> bool:
	if aim_assist == null or tracker == null or tracker.target == null:
		return false
	var origin := muzzles[_next_muzzle].global_position
	return aim_assist.is_engaged(origin, get_aim_direction(origin), ship.linear_velocity,
		tracker.target, stats.muzzle_speed, stats.lifetime)


## Where turrets should point: at the target if the pilot has one, else ahead.
func get_turret_direction() -> Vector3:
	if gimbal_direction != Vector3.ZERO:
		return gimbal_direction
	var ahead := -ship.global_basis.z.normalized()
	if tracker == null or tracker.target == null or not is_instance_valid(tracker.target):
		return ahead
	var velocity := Vector3.ZERO
	if tracker.target is RigidBody3D:
		velocity = (tracker.target as RigidBody3D).linear_velocity
	var lead := Ballistics.lead_offset(tracker.target.global_position - ship.global_position,
		velocity - ship.linear_velocity, stats.muzzle_speed, stats.lifetime)
	return lead.normalized() if lead.is_finite() else ahead


## The next barrel that has turned far enough towards `dir`, or -1.
func _bearing_muzzle(dir: Vector3) -> int:
	for i in muzzles.size():
		var index := (_next_muzzle + i) % muzzles.size()
		if ShipTurrets.bears(muzzles[index], dir):
			return index
	return -1


func _fire(power: float) -> void:
	var index := _next_muzzle
	var turreted := ship.turrets != null and not secondary
	if turreted:
		index = _bearing_muzzle(get_turret_direction())
		if index < 0:
			return
	_next_muzzle = (index + 1) % muzzles.size()
	var origin := muzzles[index].global_position
	var dir := get_turret_direction() if turreted else gimbal_direction if gimbal_direction != Vector3.ZERO \
		else get_aim_direction(origin)
	if aim_assist != null and tracker != null:
		dir = aim_assist.resolve_direction(origin, dir, ship.linear_velocity, tracker.target,
			stats.muzzle_speed, stats.lifetime)
	var spread := deg_to_rad(stats.spread_deg)
	if spread > 0.0:
		var offset := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * tan(spread)
		dir = (dir + ship.global_basis.x * offset.x + ship.global_basis.y * offset.y).normalized()
	projectiles.spawn(origin, dir, ship.linear_velocity, stats, ship, power)
	if stats.recoil_impulse > 0.0:
		ship.apply_central_impulse(-dir * stats.recoil_impulse * power)
	if ship.simple and projectiles.effects != null:
		projectiles.effects.add_glow(origin, ship.linear_velocity, stats.tracer_color * 2.5, 3.0, 0.07)
	shots_fired += 1
	_since_shot = 0.0
	_flash = FLASH_TIME * (3.0 if stats.is_charged() else 1.0)
	_flash_index = index
	heat = minf(heat + stats.heat_per_shot, stats.heat_capacity)
	if heat >= stats.heat_capacity:
		overheated = true
		overheated_changed.emit(true)
	fired.emit(power)


func _process(delta: float) -> void:
	var duration := FLASH_TIME * (3.0 if stats.is_charged() else 1.0)
	var k := clampf(_flash / duration, 0.0, 1.0) * Settings.flash_scale
	_flash = maxf(_flash - delta, 0.0)
	for i in _flash_meshes.size():
		# A charging weapon glows at the muzzle, trembling once it is full.
		var level := k if i == _flash_index else 0.0
		var glow := charge * 0.45 * (randf_range(0.85, 1.15) if charge >= 1.0 else 1.0)
		level = maxf(level, glow)
		_flash_meshes[i].visible = level > 0.0
		_flash_lights[i].visible = level > 0.0
		if level > 0.0:
			_flash_materials[i].set_shader_parameter("glow_scale", 0.4 + 0.6 * level)
			_flash_materials[i].set_shader_parameter("intensity", 2.5 * level)
			_flash_lights[i].light_energy = 2.5 * level


func get_flash_material() -> Material:
	return _flash_materials[0]


func _build_flash(muzzle: Node3D) -> void:
	var material := ShaderMaterial.new()
	material.shader = GLOW_SHADER
	material.set_shader_parameter("color", stats.tracer_color)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * stats.flash_size
	var mesh := MeshInstance3D.new()
	mesh.name = "MuzzleFlash"
	mesh.mesh = quad
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.visible = false
	muzzle.add_child(mesh)
	var light := OmniLight3D.new()
	light.name = "MuzzleLight"
	light.light_color = stats.tracer_color
	light.omni_range = 5.0 + stats.flash_size * 3.0
	light.shadow_enabled = false
	light.visible = false
	muzzle.add_child(light)
	# Slightly ahead of the barrel along the ship's nose, whatever the marker's own axes.
	var ahead := (get_parent() as Node3D).global_basis.orthonormalized() * Vector3(0.0, 0.0, -0.35)
	mesh.global_position = muzzle.global_position + ahead
	light.global_position = muzzle.global_position + ahead
	_flash_materials.append(material)
	_flash_meshes.append(mesh)
	_flash_lights.append(light)
