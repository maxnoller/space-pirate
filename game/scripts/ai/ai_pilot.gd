class_name AiPilot
extends RefCounted
## Computer pilot. Turns the simulation's task for a ship (goto, dock, gate, attack, flee, mine,
## idle) into the same ShipCommand a player's hands would produce. Also flies the player's ship
## when the autopilot is on.
##
## `update()` runs every few physics ticks. Decisions ("think") happen a few times per second,
## at a different moment for every pilot; in between only the steering is refreshed.
## Reflexes come before the task: warships shoot back and help their own side, everybody else
## runs away from whoever attacks them.

enum Combat { CHASE, BREAK, EVADE }

const TRAVEL_MIN_DISTANCE := 4500.0
## Seconds without being hit after which an attack is considered over.
const GRUDGE_TIME := 14.0
const HELP_RANGE := 4500.0
const ENGAGE_RANGE := 2600.0
const LAUNCH_SPEED := 60.0
const GIMBAL_ANGLE := deg_to_rad(6.0)

var ship: ShipController
var state: ShipState
var world: SectorView
## 0 = trainee, 1 = ace. Sets aim, reaction time, evasion and burst length.
var skill := 0.5
## True for the player's autopilot: only does what it is told.
var autopilot := false
## Overrides the simulation's task when not empty.
var own_task: Dictionary = {}
## Who the pilot is dealing with right now (attacker, or the target of an attack task).
var enemy: ShipController
var is_fighting := false
var is_fleeing := false
## Straight launch out of a dock, in seconds.
var launch_time := 0.0
var phase := 0

var _armed := false
var _calm := false  # freighters and miners turn and accelerate gently
var _time := 0.0
var _think_wait := 0.0
var _grudge := 0.0
var _waypoint := Vector3.ZERO
var _avoid_dir := Vector3.ZERO
var _avoid_time := 0.0
var _avoid_brake := false
var _probe := 0
var _dock_stage := 0
var _dock_time := 0.0
var _task_kind: StringName = &""
var _task_target := -1
var _task_pos := Vector3.ZERO
var _done := false
var _work_time := 0.0
var _last_pos := Vector3.ZERO
var _combat := Combat.CHASE
var _combat_time := 0.0
var _evade_wait := 0.0
var _burst := 0.0
var _settle := 0.0  # how well the pilot has got used to the target's motion, 0..1
var _enemy_velocity := Vector3.ZERO
var _side := Vector3.RIGHT
var _rock := Vector3.INF
var _rock_normal := Vector3.UP
var _brake := 10.0
var _half := 6.0
var _stuck := 0.0
var _backing := 0.0


func _init(body: ShipController, ship_state: ShipState, view: SectorView) -> void:
	ship = body
	state = ship_state
	world = view
	_half = body.get_half_length()
	_brake = body.stats.thrust_reverse / body.stats.mass_kg * 0.6
	var role: StringName = ship_state.def().role
	_armed = body.weapon != null and (role == &"fighter" or role == &"escort")
	_calm = not _armed
	phase = ship_state.id % 8
	_last_pos = body.global_position
	_think_wait = (ship_state.id % 11) * 0.03
	var roll := float((ship_state.id * 7919) % 1000) / 1000.0
	skill = lerpf(0.5, 0.8, roll) if role == &"escort" else lerpf(0.3, 0.7, roll)
	skill = clampf(lerpf(skill, 0.2 + 0.15 * ship_state.pilot_skill, 0.6), 0.2, 0.9)


func task() -> Dictionary:
	return own_task if not own_task.is_empty() else state.task


## Called when someone shoots at this ship, or at a friend nearby.
func provoke(attacker: ShipController) -> void:
	if autopilot or attacker == null or attacker == ship:
		return
	if is_instance_valid(enemy) and enemy != attacker and is_fighting and randf() > 0.25:
		return
	enemy = attacker
	_grudge = GRUDGE_TIME
	_think_wait = minf(_think_wait, lerpf(0.7, 0.15, skill))


func update(delta: float) -> void:
	_time += delta
	_grudge -= delta
	_avoid_time -= delta
	_combat_time -= delta
	_evade_wait -= delta
	_think_wait -= delta
	if not autopilot:
		ship.command.fire = false
	if launch_time > 0.0:
		launch_time -= delta
		_launch()
		_last_pos = ship.global_position
		return
	if _think_wait <= 0.0:
		_think()
	if _back_off(delta):
		pass
	elif is_fleeing:
		_flee()
	elif is_fighting:
		_fight(delta)
	else:
		_work(delta)
	_last_pos = ship.global_position


## Pressed against something without moving: reverse out of it for a moment.
func _back_off(delta: float) -> bool:
	if _backing > 0.0:
		_backing -= delta
		ship.throttle = -1.0
		ship.command.translation = Vector3(0.0, 1.0, 0.0)
		ship.command.boost = false
		return true
	_stuck = _stuck + delta if ship.throttle > 0.3 and ship.get_speed() < 2.0 else 0.0
	if _stuck > 4.0:
		_stuck = 0.0
		_backing = 3.0
	return false


# --- Decisions -----------------------------------------------------------------------------

func _think() -> void:
	var busy := is_fighting or is_fleeing or ship.travel_state != ShipController.Travel.OFF
	_think_wait = (0.1 if busy else 0.3) * randf_range(0.85, 1.15)
	if not autopilot:
		_pick_enemy()
	var t := task()
	var kind: StringName = t.get("kind", &"idle")
	var target: int = t.get("target_id", -1)
	var pos: Vector3 = t.get("pos", Vector3.ZERO)
	if kind != _task_kind or target != _task_target or pos != _task_pos:
		_task_kind = kind
		_task_target = target
		_task_pos = pos
		_done = false
		_dock_stage = 0
		_work_time = 0.0
		_rock = Vector3.INF
	_look_out()


func _pick_enemy() -> void:
	if enemy != null and (not TargetTracker.is_targetable(enemy) or enemy.sim_id < 0):
		enemy = null
	var t := task()
	if t.get("kind") == &"attack":
		var target := world.get_ship_body(int(t.target_id))
		if target != null and _armed:
			enemy = target
			_grudge = maxf(_grudge, 1.0)
	if enemy != null and _grudge <= 0.0:
		enemy = null
	var fleeing_task: bool = t.get("kind") == &"flee"
	if enemy == null and _armed and not fleeing_task:
		enemy = world.nearest_hostile(ship, ENGAGE_RANGE)
		if enemy != null:
			_grudge = 4.0
	var was_fighting := is_fighting
	is_fighting = enemy != null and _armed and not fleeing_task
	# A beaten fighter breaks off; the bolder ones wait longer.
	if is_fighting and ship.health.get_fraction() < lerpf(0.15, 0.3, 1.0 - skill) and t.get("kind") != &"attack":
		is_fighting = false
	is_fleeing = enemy != null and not is_fighting
	if is_fighting and not was_fighting:
		_combat = Combat.CHASE
		_burst = 0.4
	if is_fighting and ship.travel_state != ShipController.Travel.OFF:
		ship.stop_travel()


## Looks for things to fly around: one ray along the flight path, moved around the hull's
## outline from think to think, plus the nearby ships.
func _look_out() -> void:
	var speed := ship.get_speed()
	if speed < 5.0 or (_dock_stage == 1 and task().get("kind") == &"dock" and not is_fighting and not is_fleeing):
		return
	var pos := ship.global_position
	var dir := ship.linear_velocity / speed
	if ship.is_travelling():
		if not world.is_travel_clear(ship, dir, ShipController.travel_brake_distance(speed) + 500.0, _travel_ignores()):
			ship.stop_travel("OBSTACLE", true)
		return
	_probe = (_probe + 1) % 5
	var offset := Vector3.ZERO
	var width := minf(_half, 12.0)
	if _probe > 0:
		var a := _probe * PI * 0.5
		offset = (ship.global_basis.x * cos(a) + ship.global_basis.y * sin(a)) * width
	var reach := clampf(speed * 2.6, 60.0, 900.0) + _half
	var hit := world.raycast(pos + offset, pos + offset + dir * reach, ship)
	if not hit.is_empty() and not hit.collider is ShipController:
		var normal: Vector3 = hit.normal
		var slide := dir - normal * dir.dot(normal)
		_avoid_dir = (slide.normalized() if slide.length() > 0.15 else _side) + normal * 0.6
		_avoid_dir = _avoid_dir.normalized()
		_avoid_time = 1.0
		_avoid_brake = pos.distance_to(hit.position) < speed * 1.3 + _half
		return
	var other := world.collision_threat(ship, _half, 2.2)
	if other != null and other != enemy:
		var relative := other.global_position - pos
		var closing := other.linear_velocity - ship.linear_velocity
		var t := clampf(-relative.dot(closing) / maxf(closing.length_squared(), 1.0), 0.0, 2.5)
		var miss := relative + closing * t
		_avoid_dir = (dir * 0.6 - (miss.normalized() if miss.length() > 3.0 else ship.global_basis.y)).normalized()
		_avoid_time = 0.6
		_avoid_brake = false


func _travel_ignores() -> Node3D:
	if task().get("kind") == &"gate":
		return world.get_gate(int(task().target_id))
	return null


# --- Tasks ---------------------------------------------------------------------------------

func _work(delta: float) -> void:
	if ship.weapon != null and not autopilot:
		ship.weapon.gimbal_direction = Vector3.ZERO
	var t := task()
	match t.get("kind", &"idle"):
		&"goto", &"flee":
			if t.get("follow", false):
				# Escort duty: stay with the leader, whose place is refreshed all the time.
				var leader := world.get_ship_body(int(t.get("target_id", -1)))
				if leader != null:
					_follow(leader)
				else:
					_fly_to(t.pos, ship.stats.max_speed_forward * 0.7, 300.0)
			elif t.kind == &"flee" and world.get_station(int(t.get("target_id", -1))) != null:
				_dock(int(t.target_id), delta)
			elif _fly_to(t.pos, 0.0, 120.0 + _half) and not _done:
				_done = true
				world.finish_task(self)
		&"dock":
			_dock(int(t.target_id), delta)
		&"gate":
			_enter_gate(int(t.target_id))
		&"attack":
			# The target is too far away to have a body: go where the simulation says it is.
			var target: ShipState = world.sim.ships.get(int(t.target_id))
			if target == null or target.sector_id != state.sector_id or target.is_docked():
				_hold()
				if not _done:
					_done = true
					world.finish_task(self)
			else:
				_fly_to(target.pos, ship.stats.max_speed_forward, 400.0)
		&"mine":
			_mine(t.pos, delta)
		_:
			_hold()


## Formation flying: a place beside and behind the leader, at the leader's speed.
func _follow(leader: ShipController) -> void:
	var gap := 70.0 + _half + leader.get_half_length() * 1.5
	var side := 1.0 if phase % 2 else -1.0
	var spot := leader.global_transform * Vector3(gap * side, 12.0 * (phase - 3), gap * 0.8)
	var to := spot - ship.global_position
	var distance := to.length()
	if distance > 1500.0 and not leader.is_travelling():
		_fly_to(spot, leader.get_speed(), 100.0)
		return
	if ship.travel_state == ShipController.Travel.OFF and leader.travel_state == ShipController.Travel.ACTIVE \
			and (-ship.global_basis.z).dot(-leader.global_basis.z) > 0.99:
		ship.engage_travel()
	elif ship.travel_state != ShipController.Travel.OFF and leader.travel_state != ShipController.Travel.ACTIVE:
		ship.stop_travel()
	var nose := -leader.global_basis.z
	_steer(_clear_dir((nose * 260.0 + to).normalized()))
	var speed := leader.get_speed() + to.dot(-ship.global_basis.z) * 0.4
	ship.throttle = clampf(speed / ship.stats.max_speed_forward, 0.0, 1.0)
	ship.command.translation = Vector3.ZERO
	ship.command.boost = speed > ship.stats.max_speed_forward * 1.2 and not ship.boost_locked


func _hold() -> void:
	ship.command.boost = false
	ship.command.translation = Vector3.ZERO
	ship.command.rotation = Vector3.ZERO
	ship.throttle = 0.0
	if ship.travel_state != ShipController.Travel.OFF:
		ship.stop_travel()
	if _armed and _avoid_time > 0.0:
		_steer(_avoid_dir)


func _launch() -> void:
	ship.command.rotation = Vector3.ZERO
	ship.command.translation = Vector3.ZERO
	ship.throttle = clampf(LAUNCH_SPEED / ship.stats.max_speed_forward, 0.0, 1.0)


## Flies to a point, by travel drive when it is far. Returns true on arrival.
func _fly_to(goal: Vector3, final_speed: float, radius: float) -> bool:
	var pos := ship.global_position
	var distance := pos.distance_to(goal)
	if distance <= radius and not ship.is_travelling():
		if final_speed <= 0.0:
			_hold()
		return true
	_waypoint = world.route_point(pos, goal, _half)
	var to := _waypoint - pos
	var leg := to.length()
	var dir := to / maxf(leg, 0.01)
	var is_final := _waypoint == goal
	var speed_max := ship.stats.max_speed_forward * (0.85 if _calm else 1.0)
	var speed := speed_max
	if is_final:
		speed = minf(speed_max, final_speed + sqrt(2.0 * _brake * maxf(distance - radius * 0.7, 0.0)))
	if _avoid_time > 0.0 and not ship.is_travelling():
		dir = _avoid_dir
		if _avoid_brake:
			speed = minf(speed, speed_max * 0.3)
	_update_travel(dir, leg, 500.0 + radius if is_final else 300.0)
	_steer(dir)
	var ahead := (-ship.global_basis.z).dot(dir)
	ship.throttle = clampf(speed / ship.stats.max_speed_forward, 0.0, 1.0) * clampf((ahead - 0.3) / 0.6, 0.06, 1.0)
	ship.command.translation = Vector3.ZERO
	ship.command.boost = false
	return false


func _update_travel(dir: Vector3, distance: float, margin: float) -> void:
	match ship.travel_state:
		ShipController.Travel.OFF:
			if distance > TRAVEL_MIN_DISTANCE and _avoid_time <= 0.0 and ship.health.since_hit > 4.0 \
					and (-ship.global_basis.z).dot(dir) > 0.9995 \
					and world.is_travel_clear(ship, dir, minf(distance, 6000.0), _travel_ignores()):
				ship.engage_travel()
		ShipController.Travel.ACTIVE:
			var speed := ship.get_speed()
			if distance <= ShipController.travel_brake_distance(speed) + margin:
				ship.stop_travel()
			elif speed > 1500.0 and ship.linear_velocity.dot(dir) < speed * 0.8:
				ship.stop_travel()


func _enter_gate(sector_id: int) -> void:
	var gate := world.get_gate(sector_id)
	if gate == null:
		_hold()
		return
	var inward := -gate.global_basis.z
	var pos := ship.global_position
	var from_gate := pos - gate.global_position
	var along := from_gate.dot(inward)
	var off_axis := (from_gate - inward * along).length()
	if gate.is_crossed(_last_pos, pos):
		world.pilot_crossed_gate(self, gate)
		return
	if along > 0.0 and along < 1600.0 and off_axis < gate.opening * (0.45 + along / 1600.0) - minf(_half, 30.0) * 0.5:
		# Lined up: straight through.
		var aim := gate.global_position - inward * 200.0
		var dir := (aim - pos).normalized()
		if ship.travel_state != ShipController.Travel.OFF:
			ship.stop_travel()
		_steer(dir)
		ship.throttle = clampf(120.0 / ship.stats.max_speed_forward, 0.0, 1.0)
		ship.command.translation = Vector3.ZERO
	else:
		_fly_to(gate.global_position + inward * 900.0, 80.0, 60.0)


func _dock(station_id: int, delta: float) -> void:
	var station := world.get_station(station_id)
	if station == null:
		_hold()
		return
	var pos := ship.global_position
	var dock := station.occupant_dock(state.id)
	if dock < 0 and pos.distance_to(station.global_position) < station.radius + 3500.0:
		dock = world.request_port(station, ship, state.id)
	if dock < 0:
		# Too far to ask for a port, or all are taken: wait outside.
		var away := (pos - station.global_position).normalized()
		_fly_to(station.global_position + away * (station.radius + 1100.0), 0.0, 250.0)
		return
	var gate := station.approach_position(dock, _half)
	var target := station.dock_position(dock, _half)
	if _dock_stage == 0:
		_dock_time = 0.0
		# Heavy ships cannot hit a point exactly: close is enough, the thrusters do the rest.
		if _fly_to(gate, 15.0, clampf(_half * 5.0, 45.0, 130.0)):
			_dock_stage = 1
		return
	_dock_time += delta
	var out := -station.docks[dock].basis.z
	var offset := pos - target
	var along := offset.dot(out)
	var side := offset - out * along
	if side.length() > 220.0 or _dock_time > 120.0:
		_dock_stage = 0
		return
	_steer(-out, 1.0)
	# Glide down the approach line; the side thrusters keep the ship on it.
	var aligned := (-ship.global_basis.z).dot(-out)
	var speed := clampf(along * 0.28, 5.0, 60.0) if aligned > 0.97 and side.length() < 3.0 + along * 0.08 else 0.0
	ship.throttle = speed / ship.stats.max_speed_forward
	var drift := side.length()
	var push := ship.stats.thrust_lateral / ship.stats.mass_kg
	var local := ship.global_basis.transposed() * (side * -(minf(sqrt(push * drift), drift * 0.6) / maxf(drift, 0.01)))
	ship.command.translation = Vector3(
		clampf(local.x / ship.stats.max_speed_lateral, -1.0, 1.0),
		clampf(local.y / ship.stats.max_speed_vertical, -1.0, 1.0), 0.0)
	ship.command.boost = false
	if offset.length() < 7.0:
		world.pilot_docked(self, station)


func _mine(pos: Vector3, delta: float) -> void:
	if _rock == Vector3.INF:
		if not _fly_to(pos, 20.0, 500.0):
			return
		var hit := world.find_rock(ship)
		_rock = hit.get("position", pos)
		_rock_normal = hit.get("normal", Vector3.UP)
	var stand := _rock + _rock_normal * (_half + 35.0)
	if ship.global_position.distance_to(stand) > 40.0:
		_fly_to(stand, 0.0, 30.0)
		return
	_hold()
	_steer((_rock - ship.global_position).normalized())
	var before := int(_work_time * 3.0)
	_work_time += delta
	if int(_work_time * 3.0) != before and world.is_near_player(_rock, 1500.0):
		world.effects.impact(_rock, _rock_normal, Vector3.ZERO, Color(1.0, 0.7, 0.35))


# --- Fight and flight ----------------------------------------------------------------------

func _flee() -> void:
	if not is_instance_valid(enemy):
		is_fleeing = false
		return
	var pos := ship.global_position
	var away := (pos - enemy.global_position).normalized()
	var shelter := world.nearest_station(pos)
	var dir := away
	if shelter != null and state.owner != &"red_wake":
		var to := shelter.global_position - pos
		if to.length() > shelter.radius + 900.0 and to.normalized().dot(away) > -0.3:
			dir = (away * 0.55 + to.normalized()).normalized()
	# Weave a little, slowly: these ships are heavy.
	var wave := _time * 0.7 + phase
	dir = (dir + (ship.global_basis.x * sin(wave) + ship.global_basis.y * cos(wave * 0.8)) * 0.16).normalized()
	if _avoid_time > 0.0:
		dir = _avoid_dir
	var distance := pos.distance_to(enemy.global_position)
	if ship.travel_state == ShipController.Travel.OFF and ship.health.since_hit > 2.5 and distance > 700.0 \
			and (-ship.global_basis.z).dot(dir) > 0.9 and world.is_travel_clear(ship, -ship.global_basis.z, 5000.0, null):
		ship.engage_travel()
	elif ship.travel_state == ShipController.Travel.ACTIVE and distance > 12000.0:
		ship.stop_travel()
		_grudge = 0.0
	_steer(dir)
	ship.throttle = 1.0
	ship.command.translation = Vector3.ZERO
	ship.command.boost = not ship.boost_locked and distance < 3000.0
	if distance > 6000.0:
		_grudge = minf(_grudge, 2.0)


func _fight(delta: float) -> void:
	if not is_instance_valid(enemy) or not enemy.is_inside_tree():
		is_fighting = false
		return
	var pos := ship.global_position
	var to := enemy.global_position - pos
	var distance := to.length()
	var toward := to / maxf(distance, 0.01)
	var closing := (ship.linear_velocity - enemy.linear_velocity).dot(toward)
	var safe := _half + enemy.get_half_length() + 60.0

	# Break off before ramming; jink when the enemy has the range.
	if _combat != Combat.BREAK and distance < safe + maxf(closing, 0.0) * 1.1:
		_combat = Combat.BREAK
		_combat_time = randf_range(1.6, 2.8)
		_side = _random_side(toward)
	elif _combat == Combat.CHASE and _evade_wait <= 0.0 and ship.health.since_hit < 0.5:
		var under_fire := (-enemy.global_basis.z).dot(-toward) > 0.9
		_evade_wait = lerpf(7.0, 2.5, skill)
		if under_fire and randf() < 0.4 + skill * 0.5:
			_combat = Combat.EVADE
			_combat_time = randf_range(0.9, 1.9)
			_side = _random_side(ship.global_basis.z)
	if _combat != Combat.CHASE and _combat_time <= 0.0:
		_combat = Combat.CHASE

	ship.command.fire = false
	ship.command.translation = Vector3.ZERO
	var aim := _aim(to, distance, toward, delta)
	match _combat:
		Combat.BREAK:
			# Out to the side and past the target, then come round again.
			_steer(_clear_dir((_side + (-toward) * 0.35).normalized()))
			ship.throttle = 1.0
			ship.command.boost = not ship.boost_locked and ship.boost_energy > 25.0
			return
		Combat.EVADE:
			_steer(_clear_dir((_side + ship.linear_velocity.normalized()).normalized()))
			ship.command.translation = Vector3(signf(sin(_time * 4.0 + phase)), signf(cos(_time * 3.1)), 0.0)
			ship.throttle = 1.0
			ship.command.boost = not ship.boost_locked and ship.boost_energy > 40.0
			return

	_steer(_clear_dir(aim))
	var stay := 280.0 + _half * 4.0 + enemy.get_half_length() * 3.0
	# As fast as it can still brake to the target's speed at gun distance.
	var gap := distance - stay
	var pace := enemy.linear_velocity.dot(-ship.global_basis.z) + (sqrt(2.0 * _brake * gap) if gap > 0.0 else gap * 0.3)
	var top := ship.stats.max_speed_forward
	ship.throttle = clampf(pace / top, 0.18, 1.0)
	ship.command.boost = pace > top * 1.15 and distance > 900.0 and not ship.boost_locked and ship.boost_energy > 20.0


## Points the guns and pulls the trigger. Returns where the nose should go: the lead point.
func _aim(to: Vector3, distance: float, toward: Vector3, delta: float) -> Vector3:
	var gun := ship.weapon.stats
	# The aim wanders, less so the longer the target flies
	# steadily: dodging is worth it, sitting still is not.
	var dodge := (enemy.linear_velocity - _enemy_velocity).length() / maxf(delta, 0.001)
	_enemy_velocity = enemy.linear_velocity
	_settle = clampf(_settle + (0.4 if dodge < 45.0 else -0.6) * delta, 0.0, 1.0)
	var lead := Ballistics.lead_offset(to, enemy.linear_velocity - ship.linear_velocity, gun.muzzle_speed, gun.lifetime)
	var aim := lead.normalized() if lead.is_finite() else toward
	var error := lerpf(0.013, 0.004, skill) * lerpf(1.0, 0.25, _settle)
	aim = (aim + ship.global_basis.x * sin(_time * 1.7 + phase) * error
		+ ship.global_basis.y * sin(_time * 2.3 + phase * 2.0) * error).normalized()
	var off := (-ship.global_basis.z).angle_to(aim)
	_burst -= delta
	if _burst < -lerpf(1.1, 0.35, skill):
		_burst = lerpf(0.8, 1.8, skill) * randf_range(0.7, 1.3)
	var in_range := lead.is_finite() and distance < gun.get_range() * 0.8
	if ship.turrets != null:
		# Turrets keep shooting whatever the ship itself is doing.
		ship.weapon.gimbal_direction = aim
		ship.command.fire = in_range and _burst > 0.0
	elif off < GIMBAL_ANGLE and in_range and _avoid_time <= 0.0 and _combat == Combat.CHASE:
		ship.weapon.gimbal_direction = aim
		ship.command.fire = _burst > 0.0
	else:
		ship.weapon.gimbal_direction = Vector3.ZERO
	return aim


func _clear_dir(dir: Vector3) -> Vector3:
	return _avoid_dir if _avoid_time > 0.0 else dir


static func _random_side(axis: Vector3) -> Vector3:
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	return side.rotated(axis.normalized(), randf() * TAU)


# --- Steering ------------------------------------------------------------------------------

## Turns the nose towards `dir`: as fast as the ship can while still stopping on the mark.
func _steer(dir: Vector3, upright := 0.0) -> void:
	var stats := ship.stats
	var basis := ship.global_basis
	var x := basis.x.dot(dir)
	var y := basis.y.dot(dir)
	var ahead := -basis.z.dot(dir)
	var sideways := sqrt(x * x + y * y)
	var angle := atan2(sideways, ahead)
	var pitch := 1.0
	var yaw := 0.0
	if sideways > 0.0001:
		pitch = y / sideways
		yaw = x / sideways
	var rates := stats.max_rotation_rate_deg * (PI / 180.0)
	var limit := minf(rates.x, rates.y)
	var alpha := minf(stats.rotation_accel_deg.x, stats.rotation_accel_deg.y) * (PI / 180.0)
	var rate := minf(angle * 3.2, sqrt(alpha * angle))
	var gain := minf(rate / limit, 1.0) * (0.75 if _calm else 1.0)
	# Bank into turns like a pilot would; level out when flying straight.
	var level := Vector2(basis.x.y, basis.y.y)
	var bank := Vector2(x, y) * (1.4 if _calm else 5.0) + level * (0.4 + upright)
	var roll := 0.0
	if bank.length_squared() > 0.0004:
		roll = clampf(atan2(bank.x, bank.y) * 1.3, -1.0, 1.0) * clampf(bank.length() * 2.0, 0.0, 1.0)
		if absf(basis.z.y) > 0.92 and angle < 0.2:
			roll = 0.0  # flying straight up or down has no "level"
	ship.command.rotation = Vector3(pitch * gain, yaw * gain, roll * (0.5 if _calm else 0.8))
