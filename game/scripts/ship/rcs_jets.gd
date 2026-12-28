class_name RcsJets
extends Node3D
## Short gas jets from the model's RCS_* nozzles whenever the ship strafes, brakes sideways
## drift or turns. Each nozzle fires according to how much its thrust helps the acceleration
## the flight model is asking for, so the right jets light up without any mapping table.
## Every marker's local -Z points along its exhaust (docs/asset-contract.md).

const JET_SHADER := preload("res://shaders/rcs_jet.gdshader")
const JET_LENGTH := 2.2
const JET_WIDTH := 0.8
const COLOR := Color(0.72, 0.86, 1.0)

var ship: ShipController

var _names := PackedStringArray()
var _positions := PackedVector3Array()  # ship space
var _directions := PackedVector3Array()
var _levels := PackedFloat32Array()
var _multimesh: MultiMesh
var _material: ShaderMaterial


func _ready() -> void:
	process_priority = 10
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_material = ShaderMaterial.new()
	_material.shader = JET_SHADER
	if ship == null or ship.model == null or ship.model.visual_root == null:
		return
	var to_ship := ship.global_transform.affine_inverse()
	for marker: Node3D in ship.model.visual_root.find_children("RCS_*", "Node3D", true, false):
		var xf := to_ship * marker.global_transform
		_names.append(marker.name)
		_positions.append(xf.origin)
		_directions.append(-xf.basis.z.normalized())
	_levels.resize(_positions.size())
	if not _positions.is_empty():
		_multimesh = CombatEffects.make_batch(self, "Jets", _material, _positions.size())


func get_material() -> Material:
	return _material


func get_jet_count() -> int:
	return _positions.size()


## Output (0..1) of every nozzle for a wanted acceleration in ship space.
func get_levels(linear_accel: Vector3, angular_accel: Vector3) -> Dictionary[String, float]:
	var levels: Dictionary[String, float] = {}
	for i in _positions.size():
		levels[_names[i]] = jet_level(_positions[i], _directions[i], linear_accel, angular_accel)
	return levels


## 0..1 output of the nozzle whose exhaust leaves at `pos` along `dir` (ship space).
static func jet_level(pos: Vector3, dir: Vector3, linear_accel: Vector3, angular_accel: Vector3) -> float:
	var push := -dir
	var lateral := Vector3(linear_accel.x, linear_accel.y, 0.0) / 14.0
	var turning := pos.cross(push).normalized().dot(angular_accel / 3.0)
	return clampf(push.dot(lateral) + maxf(turning, 0.0) - 0.12, 0.0, 1.0)


func _process(delta: float) -> void:
	if _multimesh == null:
		return
	var xf := ship.get_global_transform_interpolated()
	var shown := 0
	for i in _positions.size():
		var target := jet_level(_positions[i], _directions[i], ship.thruster_accel_local, ship.angular_accel_local)
		# Valves snap open and the gas thins out a little slower.
		_levels[i] = lerpf(_levels[i], target, 1.0 - exp(-(40.0 if target > _levels[i] else 14.0) * delta))
		var level := _levels[i]
		if level < 0.03:
			continue
		var axis := xf.basis * _directions[i] * JET_LENGTH * (0.35 + 0.65 * level) * randf_range(0.85, 1.1)
		_multimesh.set_instance_transform(shown, CombatEffects.streak_transform(
			xf * _positions[i] + axis * 0.5, axis, JET_WIDTH * (0.6 + 0.4 * level)))
		_multimesh.set_instance_color(shown, Color(COLOR * 2.4 * level, 1.0))
		shown += 1
	_multimesh.visible_instance_count = shown
