extends "reference.gd"
## Guns, turrets, target tracking and rounds of ships that this script moves: for every step it calls what the
## game calls, in the same order, but no physics engine runs in between.

const DT := 1.0 / 60.0
const STRETCH := 30
const FLOWN: Array[StringName] = [&"marlin", &"jackal", &"bastion", &"kestrel"]
const COMPUTER: Array[StringName] = [&"jackal", &"warden", &"bastion", &"skiff", &"mule", &"reaver"]

var projectiles := ProjectileSystem.new()
var ships: Array[ShipController] = []
var trackers: Array[TargetTracker] = []
var drones: Array[TargetDrone] = []
var impacts: Array[Array] = []
var hits := 0
var kills := 0
var frame := 0


func _initialize() -> void:
	open("fight.bin")


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame == 1:
		_build()
	elif frame == 4:
		var steps := cases * 2
		put_i64(steps)
		for step in steps:
			_step(step)
		close()
	return false


func _build() -> void:
	for i in 3:
		var drone := TargetDrone.new()
		drone.orbit_center = Vector3(300 * i - 300, 40, -200)
		drone.orbit_radius = 60.0 + 30.0 * i
		drone.orbit_speed = 20.0 + 10.0 * i
		drone.orbit_tilt = 0.3 * i
		drone.orbit_phase = i
		root.add_child(drone)
		drone.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		drone.process_mode = Node.PROCESS_MODE_DISABLED
		drones.append(drone)
	root.add_child(projectiles)
	projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	projectiles.impacted.connect(func(point: Vector3, body: Node3D, _stats: WeaponStats) -> void:
		impacts.append([point, body]))
	projectiles.hit.connect(func(_body: Node3D, _shooter: Node, health: Health, killed: bool) -> void:
		hits += int(health != null)
		kills += int(killed))
	for ship_class in COMPUTER + FLOWN:
		var flown := ships.size() >= COMPUTER.size()
		var ship := ShipFactory.create_player(ship_class) if flown else ShipFactory.create_npc(ship_class)
		ship.sim_id = ships.size() + 1
		ship.faction = [&"player", &"red_wake", &"halcyon"][ships.size() % 3]
		ship.relation = [ShipController.Relation.OWN, ShipController.Relation.HOSTILE, ShipController.Relation.NEUTRAL][ships.size() % 3]
		ship.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		root.add_child(ship)
		ship.process_mode = Node.PROCESS_MODE_DISABLED
		if not flown:
			ship.add_to_group(TargetTracker.GROUP)
		for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
			if gun != null:
				gun.projectiles = projectiles
		if flown:
			var tracker := TargetTracker.new()
			root.add_child(tracker)
			tracker.process_mode = Node.PROCESS_MODE_DISABLED
			tracker.ship = ship
			trackers.append(tracker)
			var assist := AimAssist.new()
			assist.level = trackers.size() % 3 as AimAssist.Level
			for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
				if gun != null:
					gun.tracker = tracker
					gun.aim_assist = assist
		ships.append(ship)


func _step(step: int) -> void:
	if step % STRETCH == 0:
		_place()
	if step % (STRETCH * 10) == 0:
		_start_anew()
	for ship in ships:
		ship.global_position += ship.linear_velocity * DT
		ship.force_update_transform()
	impacts.clear()
	hits = 0
	kills = 0
	for i in ships.size():
		var ship := ships[i]
		seed(step * 100 + i)
		for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
			if gun != null:
				gun._physics_process(DT)
		if ship.turrets != null:
			ship.turrets._physics_process(DT)
	for drone in drones:
		drone._physics_process(DT)
		if drone.is_alive():
			drone.global_position += drone.linear_velocity * DT
			drone.force_update_transform()
	for i in trackers.size():
		if step % 50 == 10 * i + 7:
			trackers[i].cycle_target()
		trackers[i]._physics_process(DT)
	projectiles._physics_process(DT)
	put_i64(projectiles.get_active_count())
	put_i64(impacts.size())
	for impact in impacts:
		put_i64(_number(impact[1]))
		put_vec3(impact[0])
	put_i64(hits)
	put_i64(kills)
	for tracker in trackers:
		put_i64(_number(tracker.target))
	if step % 10 == 9:
		_state()


## Forgets all that depends on what happened so far.
func _start_anew() -> void:
	projectiles.clear()
	for drone in drones:
		drone._respawn()
		drone.force_update_transform()
	for tracker in trackers:
		tracker.target = null
		tracker.manual_lock = false
		tracker._ticks = 0
	for ship in ships:
		for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
			if gun == null:
				continue
			gun.heat = 0.0
			gun.overheated = false
			gun.charge = 0.0
			gun._cooldown = 0.0
			gun._since_shot = 1000.0
			gun._was_pressed = false
			gun._next_muzzle = 0
		if ship.turrets != null:
			ship.turrets._yaw.fill(0.0)
			ship.turrets._pitch.fill(0.0)
			for i in ship.turrets._turrets.size():
				ship.turrets._turrets[i].basis = ship.turrets._rest[i]
				ship.turrets._barrels[i].basis = ship.turrets._barrel_rest[i]


## Everything else, now and then.
func _state() -> void:
	for ship in ships:
		put_f64(ship.health.current)
		put_f64(ship.health.shield)
		put_i64(_number(ship.health.get_attacker()))
		for gun: ShipWeapon in [ship.weapon, ship.heavy_weapon]:
			if gun != null:
				put_f64(gun.heat)
				put_f64(gun.charge)
				put_bool(gun.overheated)
				put_f64(gun.get_rearm_fraction())
		if ship.turrets != null:
			for i in ship.turrets._yaw.size():
				put_f32(ship.turrets._yaw[i])
				put_f32(ship.turrets._pitch[i])
	for tracker in trackers:
		put_bool(tracker.manual_lock)
		put_f64(tracker.ship.weapon.convergence)
		put_bool(tracker.ship.weapon.is_assist_engaged())
	for drone in drones:
		put_vec3(drone.global_position)
		put_vec3(drone.linear_velocity)
		put_f64(drone.health.current)
	for i in projectiles.get_active_count():
		put_vec3(projectiles._pos[i])
		put_f32(projectiles._age[i])


## Ids of ships, -1 for nothing, -2 and below for drones.
func _number(body: Node) -> int:
	return -1 if body == null else (body as ShipController).sim_id if body is ShipController else -2 - drones.find(body)


## New places for everybody: near each other, mostly looking at somebody.
func _place() -> void:
	for i in ships.size():
		var ship := ships[i]
		ship.global_position = Vector3(rng.randf_range(-300, 300), rng.randf_range(-80, 80), rng.randf_range(-300, 300))
		var target: Node3D = ships[(i + 1 + rng.randi() % (ships.size() - 1)) % ships.size()]
		if rng.randf() < 0.3:
			target = drones[rng.randi() % drones.size()]
		var to := (target.global_position - ship.global_position).normalized() + some_direction() * rng.randf_range(0.0, 0.03)
		ship.global_basis = Basis(Basis.looking_at(to).get_rotation_quaternion())
		ship.linear_velocity = some_direction() * rng.randf_range(0.0, 80.0)
		put_vec3(ship.global_position)
		var q := ship.global_basis.get_rotation_quaternion()
		for part: float in [q.x, q.y, q.z, q.w]:
			put_f32(part)
		ship.global_basis = Basis(q)
		put_vec3(ship.linear_velocity)
		ship.command.fire = rng.randf() < 0.8
		ship.command.fire_secondary = rng.randf() < 0.6
		put_bool(ship.command.fire)
		put_bool(ship.command.fire_secondary)
		var health := rng.randf()
		put_f64(health)
		ship.health.setup(GameData.SHIP_CLASSES[ship.ship_class].hull * 0.1, 40.0, health, 1.0 - health)
		if ship.weapon != null:
			ship.weapon.gimbal_direction = Vector3.ZERO
			if ship.simple and rng.randf() < 0.6:
				ship.weapon.gimbal_direction = (to.normalized() + some_direction() * 0.02).normalized()
			put_vec3(ship.weapon.gimbal_direction)
