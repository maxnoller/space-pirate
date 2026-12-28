class_name DroneRange
extends Node3D
## Practice range: a handful of target drones patrolling around this node.
## Keep its area free of rocks with an AsteroidField clear zone.

var effects: CombatEffects
var drones: Array[TargetDrone] = []

## orbit center (local), radius, speed, tilt (rad), phase
const PATROLS: Array[Array] = [
	[Vector3(0, 0, 60), 20.0, 6.0, 0.0, 0.0],
	[Vector3(0, 10, 0), 70.0, 22.0, 0.25, 1.0],
	[Vector3(0, -15, -20), 95.0, 32.0, -0.4, 3.0],
	[Vector3(20, 25, -30), 110.0, 42.0, 0.6, 4.6],
	[Vector3(-10, 0, 0), 125.0, 55.0, 0.1, 5.6],
]


func _ready() -> void:
	for patrol in PATROLS:
		var drone := TargetDrone.new()
		drone.name = "Drone%d" % (drones.size() + 1)
		drone.orbit_center = global_position + patrol[0]
		drone.orbit_radius = patrol[1]
		drone.orbit_speed = patrol[2]
		drone.orbit_tilt = patrol[3]
		drone.orbit_phase = patrol[4]
		add_child(drone)
		drones.append(drone)


func set_effects(value: CombatEffects) -> void:
	effects = value
	for drone in drones:
		drone.effects = value
