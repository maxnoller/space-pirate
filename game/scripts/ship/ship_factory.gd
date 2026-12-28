class_name ShipFactory
extends RefCounted
## Builds a flyable body for any class in GameData.SHIP_CLASSES. Stats come from the class's
## .tres, or from its role until somebody has tuned one.

const WING_GUNS := preload("res://resources/weapons/marlin_wing_guns.tres")
const PLASMA := preload("res://resources/weapons/marlin_plasma_cannon.tres")
const LIGHT_GUNS := preload("res://resources/weapons/light_pulse_guns.tres")
const ESCORT_GUNS := preload("res://resources/weapons/escort_autocannons.tres")

static var _stats: Dictionary[StringName, ShipStats] = {}


static func stats_for(ship_class: StringName) -> ShipStats:
	if not _stats.has(ship_class):
		_stats[ship_class] = _load_stats(ship_class)
	return _stats[ship_class]


static func _load_stats(ship_class: StringName) -> ShipStats:
	var def: Dictionary = GameData.SHIP_CLASSES.get(ship_class, {})
	for path: String in [def.get("stats", ""), "res://resources/ships/%s_stats.tres" % ship_class]:
		if not path.is_empty() and ResourceLoader.exists(path):
			return load(path) as ShipStats
	match def.get("role", &"fighter"):
		&"freighter":
			return _make(def, 180.0, Vector3(13, 9, 7), 130.0, 200.0, Vector3(24, 24, 34))
		&"miner":
			return _make(def, 150.0, Vector3(12, 9, 7), 120.0, 190.0, Vector3(24, 24, 34))
		&"escort":
			return _make(def, 110.0, Vector3(20, 14, 12), 170.0, 290.0, Vector3(48, 42, 80))
	return _make(def, 12.0, Vector3(28, 20, 16), 205.0, 350.0, Vector3(84, 62, 130))


## `accel`: forward, reverse, sideways in m/s².
static func _make(def: Dictionary, tons: float, accel: Vector3, speed: float, boost: float, turn: Vector3) -> ShipStats:
	var s := ShipStats.new()
	var kg := tons * 1000.0
	s.display_name = def.get("name", "Ship")
	s.mass_kg = kg
	s.thrust_forward = accel.x * kg
	s.thrust_reverse = accel.y * kg
	s.thrust_lateral = accel.z * kg
	s.thrust_up = accel.z * kg * 1.1
	s.thrust_down = accel.z * kg * 0.9
	s.max_speed_forward = speed
	s.max_speed_reverse = speed * 0.3
	s.max_speed_lateral = speed * 0.35
	s.max_speed_vertical = speed * 0.35
	s.max_rotation_rate_deg = turn
	s.rotation_accel_deg = turn * 2.4
	s.fa_linear_response = 0.4
	s.fa_angular_response = 0.12
	s.boost_max_speed = boost
	return s


## A ship for a computer pilot: shared hull, no lights, guns only on warships.
static func create_npc(ship_class: StringName) -> ShipController:
	var ship := _create(ship_class, true)
	match GameData.SHIP_CLASSES[ship_class].role:
		&"fighter":
			_add_weapon(ship, "Weapon", LIGHT_GUNS, false)
		&"escort":
			_add_weapon(ship, "Weapon", ESCORT_GUNS, false)
	return ship


## A ship for the player, with the full engine effects and cockpit.
static func create_player(ship_class: StringName) -> ShipController:
	if ship_class == &"marlin":
		return (load("res://scenes/ship/player_ship.tscn") as PackedScene).instantiate() as ShipController
	var ship := _create(ship_class, false)
	var role: StringName = GameData.SHIP_CLASSES[ship_class].role
	_add_weapon(ship, "Weapon", ESCORT_GUNS if role == &"escort" else WING_GUNS, false)
	if role == &"fighter" or role == &"escort":
		_add_weapon(ship, "HeavyWeapon", PLASMA, true)
	return ship


static func _create(ship_class: StringName, simple: bool) -> ShipController:
	var def: Dictionary = GameData.SHIP_CLASSES[ship_class]
	var ship := ShipController.new()
	ship.name = "PlayerShip" if not simple else String(def.name)
	ship.ship_class = ship_class
	ship.simple = simple
	ship.stats = stats_for(ship_class)
	var health := ShipHealth.new()
	health.name = "Health"
	health.max_health = def.hull
	health.max_shield = def.shield
	ship.add_child(health)
	var model := ShipModel.new()
	model.name = "Model"
	model.ship_class = ship_class
	model.model_path = ShipHull.model_path(ship_class)
	model.shared = simple
	ship.add_child(model)
	return ship


static func _add_weapon(ship: ShipController, node_name: String, stats: WeaponStats, secondary: bool) -> void:
	var weapon := ShipWeapon.new()
	weapon.name = node_name
	weapon.stats = stats
	weapon.secondary = secondary
	ship.add_child(weapon)
