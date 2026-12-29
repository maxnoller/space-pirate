class_name ShipTurrets
extends Node
## Turns the gun turrets of a corvette towards what its weapon aims at. Yaw goes around the
## turret's up axis, pitch around the barrel's side axis (docs/asset-contract.md).

const RATE := 1.5  # radians per second
const PITCH_MIN := -0.12
const PITCH_MAX := 1.35
## A barrel may fire when it points this close to where it should.
const ON_TARGET := 0.9975

var ship: ShipController

var _turrets: Array[Node3D] = []
var _barrels: Array[Node3D] = []
var _rest: Array[Basis] = []
var _barrel_rest: Array[Basis] = []
var _yaw := PackedFloat32Array()
var _pitch := PackedFloat32Array()


## Null for ships without turrets.
static func attach(to: ShipController) -> ShipTurrets:
	if to.model == null or to.model.visual_root == null:
		return null
	var out := ShipTurrets.new()
	for node in to.model.visual_root.find_children("Turret_*", "Node3D", true, false):
		var barrel := node.find_child("Barrel_*", true, false) as Node3D
		if barrel != null:
			out._turrets.append(node as Node3D)
			out._barrels.append(barrel)
			out._rest.append((node as Node3D).basis)
			out._barrel_rest.append(barrel.basis)
			out._yaw.append(0.0)
			out._pitch.append(0.0)
	if out._turrets.is_empty():
		out.free()
		return null
	out.name = "Turrets"
	out.ship = to
	to.add_child(out)
	return out


func _physics_process(delta: float) -> void:
	if ship.weapon == null:
		return
	var aim := ship.weapon.get_turret_direction()
	for i in _turrets.size():
		var turret := _turrets[i]
		var local := ((turret.get_parent() as Node3D).global_basis * _rest[i]).orthonormalized().transposed() * aim
		var yaw := atan2(-local.x, -local.z)
		var pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()), PITCH_MIN, PITCH_MAX)
		_yaw[i] = rotate_toward(_yaw[i], yaw, RATE * delta)
		_pitch[i] = move_toward(_pitch[i], pitch, RATE * delta)
		turret.basis = _rest[i] * Basis(Vector3.UP, _yaw[i])
		_barrels[i].basis = _barrel_rest[i] * Basis(Vector3.RIGHT, _pitch[i])


## Does the barrel that carries this muzzle point the way the shot should go?
static func bears(muzzle: Node3D, dir: Vector3) -> bool:
	return (-muzzle.global_basis.z.normalized()).dot(dir) > ON_TARGET
