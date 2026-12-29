class_name PlayerSession
extends Node
## Everything that happens to the player's ship between the simulation and the flight scene:
## taking over a ship, docking, the autopilot, travel drive safety, jumps, damage, death and
## the replacement ship.

signal ship_changed(ship: ShipController)
signal notice(text: String)
signal hurt(from: Vector3, fraction: float, on_shield: bool)
signal died(killer: String)
signal sector_entered(sector: SectorState)

enum Dock { NONE, GRANTED, CAPTURE, DOCKED }

const REQUEST_RANGE := 5000.0
const CAPTURE_DISTANCE := 18.0
## Speed left when the travel drive stops in front of an obstacle, m/s.
const OBSTACLE_EXIT_SPEED := 40.0
const CAPTURE_SPEED := 30.0
const CAPTURE_TIME := 1.6
const RESPAWN_DELAY := 4.5
## How far off the nose P looks for something to fly to.
const PICK_ANGLE := deg_to_rad(14.0)

var sim: GalaxySim
var view: SectorView
var ship: ShipController
var flight_input: PlayerFlightInput
var camera_rig: CameraRig
var transition: Transition
var effects: CombatEffects
var audio: CombatAudio
var screens: ScreenManager

var dock_state := Dock.NONE
var dock_station: WorldStation
var dock_index := -1
## Where the player wants to go: {sector, pos, station (-1 = none), ship (-1 = none), label}.
## Empty = nowhere.
var nav: Dictionary = {}
## Where we were heading before the automatic docking took over `nav`.
var _nav_before_dock: Dictionary = {}
var _auto_docking := false
var autopilot: AiPilot
var is_dead := false
var is_jumping := false
## What stops the travel drive right now, for the HUD.
var travel_block := ""

var _capture_time := 0.0
var _capture_from := Transform3D.IDENTITY
var _launch_time := 0.0
var _safe_time := 0.0
var _respawn_time := 0.0
var _last_pos := Vector3.ZERO
var _tick := 0
var _setting_orders := false
var _dock_camera_time := 0.0
var _dock_light: OmniLight3D


func _ready() -> void:
	process_physics_priority = -8  # after the player's hands, before other pilots and the ships
	# Bays may be on the night side: one work light, only while docked.
	_dock_light = OmniLight3D.new()
	_dock_light.name = "DockLight"
	_dock_light.light_color = Color(1.0, 0.93, 0.82)
	_dock_light.light_energy = 6.0
	_dock_light.omni_attenuation = 0.6
	_dock_light.visible = false
	add_child(_dock_light)


func setup(galaxy: GalaxySim) -> void:
	sim = galaxy
	sim.ship_undocked.connect(_on_sim_undocked)
	sim.ship_orders_changed.connect(_on_orders_changed)
	view.docked.connect(_on_pilot_docked)
	screens.waypoint_set.connect(_on_waypoint_set)
	screens.undock_requested.connect(undock)
	view.pilot_arrived.connect(_on_pilot_arrived)


# --- Taking over a ship -----------------------------------------------------------------------

## Puts the player into the simulation's player ship. The sector must be loaded.
func adopt(state: ShipState) -> void:
	is_dead = false
	if ship.ship_class != state.ship_class:
		_replace_body(state.ship_class)
	ship.sim_id = state.id
	ship.faction = state.owner
	ship.relation = ShipController.Relation.OWN
	ship.visible = true
	ship.freeze = false
	ship.collision_layer = 1
	ship.collision_mask = 1
	ship.reset_controls()
	ship.health.setup(state.def().hull, state.def().shield, state.hull, state.shield)
	if not ship.health.damaged.is_connected(_on_damaged):
		ship.health.damaged.connect(_on_damaged)
		ship.health.died.connect(_on_died)
		ship.crashed.connect(_on_crashed)
		ship.travel_changed.connect(_on_travel_changed)
	state.in_world = true
	dock_state = Dock.NONE
	var station := view.get_station(state.docked_at) if state.is_docked() else null
	if station != null:
		dock_station = station
		dock_index = maxi(station.reserve_dock(state.id, station.position, SectorView.is_large(state.ship_class)), 0)
		_settle_in_dock(false)
	else:
		ship.place(Transform3D(Basis(state.rot.normalized()), _free_spot(state.pos)), state.vel.limit_length(200.0))
		ship.set_throttle(maxf(ship.get_forward_speed(), 0.0) / ship.stats.max_speed_forward)
	_last_pos = ship.global_position
	camera_rig.reset_chase()
	flight_input.virtual_stick = Vector2.ZERO


func _replace_body(ship_class: StringName) -> void:
	var old := ship
	ship = ShipFactory.create_player(ship_class)
	old.name = "OldPlayerShip"
	old.get_parent().add_child(ship)
	ship.name = "PlayerShip"
	old.queue_free()
	view.player = ship
	ship_changed.emit(ship)


## Never start inside a station.
func _free_spot(pos: Vector3) -> Vector3:
	for station in view.stations:
		var from := pos - station.position
		if from.length() < station.radius * 0.8:
			return station.position + (from.normalized() if from.length() > 1.0 else Vector3.BACK) * (station.radius + 80.0)
	return pos


# --- Every tick -------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if sim == null or ship == null or view.sector == null:
		return
	_tick += 1
	flight_input.enabled = not is_dead and not is_jumping and dock_state != Dock.CAPTURE \
		and dock_state != Dock.DOCKED and not is_screen_open()
	if is_dead:
		_respawn_time -= delta
		if _respawn_time <= 0.0 and not is_jumping:
			_respawn()
		return
	if is_jumping:
		return
	if sim.player_ship_id != ship.sim_id and sim.player_ship() != null:
		_take_over()
		return
	_safe_time -= delta
	if _safe_time <= 0.0 and dock_state != Dock.CAPTURE and dock_state != Dock.DOCKED:
		ship.health.invulnerable = false
	_update_docking(delta)
	if dock_state == Dock.CAPTURE or dock_state == Dock.DOCKED:
		return
	if _launch_time > 0.0:
		_launch_time -= delta
		ship.command.reset()
		ship.throttle = 45.0 / ship.stats.max_speed_forward
	else:
		_update_autopilot(delta)
	_update_travel()
	ship.health.regenerate(delta)
	sim.report_motion(ship.sim_id, ship.global_position, ship.linear_velocity, ship.global_basis.get_rotation_quaternion())
	if _tick % 12 == 0 and ship.health.get_shield_fraction() != sim.player_ship().shield:
		sim.report_damage(ship.sim_id, ship.health.get_fraction(), ship.health.get_shield_fraction())
	for gate in view.gates:
		if gate.is_crossed(_last_pos, ship.global_position):
			_jump(gate)
			break
	_last_pos = ship.global_position


func is_screen_open() -> bool:
	return screens != null and screens.is_open()


# --- Navigation and autopilot --------------------------------------------------------------------

func set_nav(sector_id: int, pos: Vector3, station_id: int, label: String, ship_id := -1) -> void:
	nav = {sector = sector_id, pos = pos, station = station_id, label = label, ship = ship_id}


## The player picked a place on the map. Only marks it; the autopilot is a separate decision.
func _on_waypoint_set(sector_id: int, pos: Vector3, target_id: int) -> void:
	if autopilot != null:
		stop_autopilot()
	if not sim.sectors.has(sector_id):
		nav = {}
	elif sim.stations.has(target_id):
		set_nav(sector_id, pos, target_id, sim.stations[target_id].name)
	elif sim.ships.has(target_id):
		set_nav(sector_id, pos, -1, sim.ships[target_id].name, target_id)
	else:
		set_nav(sector_id, pos, -1, "Waypoint")


## The point to fly to next in this sector: {pos, label}, or {} without a destination.
func nav_point() -> Dictionary:
	if nav.is_empty() or view.sector == null:
		return {}
	var followed: ShipState = sim.ships.get(nav.ship)
	if followed != null:
		nav.sector = followed.sector_id
		nav.pos = followed.pos
	if nav.sector != view.sector.id:
		var route := sim.find_route(view.sector.id, nav.sector)
		if route.size() < 2:
			return {}
		var gate := view.get_gate(route[1])
		return {pos = gate.global_position, label = nav.label} if gate != null else {}
	return {pos = nav.pos, label = nav.label}


## The mission the player follows, else the first active one, else {}.
func current_mission() -> Dictionary:
	var first := {}
	for mission in sim.missions:
		if mission.get("state") != &"active":
			continue
		if mission.id == sim.tracked_mission_id:
			return mission
		if first.is_empty():
			first = mission
	return first


## Where the current mission leads, as a point in this sector: {pos, label}, or {}.
func mission_point() -> Dictionary:
	var mission := current_mission()
	if mission.is_empty() or view.sector == null:
		return {}
	var target := sim.mission_target(mission.id)
	if target.is_empty():
		return {}
	if target.sector == view.sector.id:
		return {} if target.station < 0 and target.ship < 0 else {pos = target.pos, label = mission.title}
	var route := sim.find_route(view.sector.id, target.sector)
	var gate := view.get_gate(route[1]) if route.size() > 1 else null
	return {pos = gate.global_position, label = mission.title} if gate != null else {}


func toggle_autopilot() -> void:
	if is_dead or is_jumping or dock_state == Dock.DOCKED or dock_state == Dock.CAPTURE:
		return
	if autopilot != null:
		stop_autopilot("AUTOPILOT OFF")
		return
	if nav.is_empty():
		_pick_destination()
	if nav.is_empty() and not mission_point().is_empty():
		var goal := sim.mission_target(current_mission().id)
		set_nav(goal.sector, goal.pos, goal.station, current_mission().title, goal.ship)
	if nav.is_empty():
		notice.emit("NO DESTINATION: POINT AT A STATION OR GATE")
		return
	start_autopilot()


func _engage_autopilot(state: ShipState) -> void:
	ship.cancel_full_stop()  # still braking from a full stop is not a hand on the controls
	_nav_before_dock = {}
	_auto_docking = false
	autopilot = AiPilot.new(ship, state, view)
	autopilot.autopilot = true


func start_autopilot() -> void:
	var state := sim.player_ship()
	if state == null or nav.is_empty():
		return
	_engage_autopilot(state)
	flight_input.virtual_stick = Vector2.ZERO
	# The order makes the simulation (and the map) know where we are heading.
	var order: Dictionary = {type = &"dock", station = nav.station} if nav.station >= 0 \
		else {type = &"move", sector = nav.sector, pos = nav.pos}
	_set_orders([order])
	notice.emit("AUTOPILOT: " + String(nav.label).to_upper())


func stop_autopilot(text := "") -> void:
	if autopilot == null:
		return
	autopilot = null
	ship.command.reset()
	ship.set_throttle(minf(ship.throttle, 0.5))
	ship.stop_travel()
	_set_orders([])
	if _auto_docking:
		_auto_docking = false
		nav = _nav_before_dock
	if not text.is_empty():
		notice.emit(text)


func _set_orders(orders: Array[Dictionary]) -> void:
	_setting_orders = true
	sim.set_orders(sim.player_ship_id, orders)
	_setting_orders = false


## Orders given on the map switch the autopilot on; clearing them switches it off.
func _on_orders_changed(state: ShipState) -> void:
	if _setting_orders or state.id != sim.player_ship_id or is_dead:
		return
	if state.orders.is_empty():
		if autopilot != null:
			autopilot = null
			ship.stop_travel()
		return
	var order := state.orders[0]
	match order.get("type"):
		&"move":
			var sector_id: int = order.get("sector", view.sector.id)
			set_nav(sector_id, order.pos, -1, "Waypoint" if sector_id == view.sector.id else sim.sectors[sector_id].name)
		&"dock":
			var station: StationState = sim.stations.get(int(order.station))
			if station != null:
				set_nav(station.sector_id, station.pos, station.id, station.name)
	if dock_state == Dock.NONE or dock_state == Dock.GRANTED:
		_engage_autopilot(state)
		notice.emit("AUTOPILOT ON")


## Chooses the station or gate closest to the nose.
func _pick_destination() -> void:
	var nose := -ship.global_basis.z
	var best := PICK_ANGLE
	for station in view.stations:
		var angle := nose.angle_to(station.global_position - ship.global_position)
		if angle < best:
			best = angle
			set_nav(view.sector.id, station.position, station.station_id, station.station.name)
	for gate in view.gates:
		var angle := nose.angle_to(gate.global_position - ship.global_position)
		if angle < best:
			best = angle
			var target := sim.sectors[gate.to_sector]
			var arrival: Vector3 = target.gate_to(view.sector.id).get("pos", Vector3.ZERO)
			set_nav(gate.to_sector, JumpGate.arrival_transform(arrival).origin, -1, target.name)


func _update_autopilot(delta: float) -> void:
	if autopilot == null:
		return
	var command := ship.command
	if flight_input.enabled and (command.translation.length() > 0.5 or absf(command.rotation.z) > 0.5
			or flight_input.virtual_stick.length() > 0.45 or ship.full_stop_active):
		stop_autopilot("MANUAL CONTROL")
		return
	autopilot.own_task = _next_task()
	autopilot.update(delta)


## The step that brings us closer to `nav`; {} leaves other orders to the simulation's task.
func _next_task() -> Dictionary:
	if nav.is_empty():
		return {}
	if nav.sector != view.sector.id:
		var route := sim.find_route(view.sector.id, nav.sector)
		if route.size() < 2:
			return {kind = &"idle"}
		return {kind = &"gate", target_id = route[1], pos = view.sector.gate_to(route[1]).pos}
	if nav.station >= 0:
		return {kind = &"dock", target_id = nav.station, pos = nav.pos}
	return {kind = &"goto", pos = nav.pos}


func _on_pilot_arrived(pilot: AiPilot) -> void:
	if pilot != autopilot:
		return
	nav = {}
	autopilot = null
	ship.command.reset()
	ship.set_throttle(0.0)
	sim.report_task_done(sim.player_ship_id)
	_set_orders([])
	notice.emit("ARRIVED")


# --- Travel drive ----------------------------------------------------------------------------------

func toggle_travel() -> void:
	if not flight_input.enabled or _launch_time > 0.0:
		return
	if ship.travel_state == ShipController.Travel.CHARGING or ship.travel_state == ShipController.Travel.ACTIVE:
		ship.stop_travel()
		return
	var block := view.travel_obstacle(ship, -ship.global_basis.z, 1500.0, null)
	if not block.is_empty():
		notice.emit("TRAVEL DRIVE BLOCKED: " + block.to_upper())
		return
	ship.engage_travel()


func _update_travel() -> void:
	travel_block = ""
	if ship.travel_state == ShipController.Travel.OFF:
		return
	if ship.command.translation.z < -0.5 and autopilot == null:
		ship.stop_travel()
		return
	if not ship.is_travelling():
		return
	var speed := ship.get_speed()
	var dir := ship.linear_velocity / maxf(speed, 1.0)
	# Sweep the ray over the hull's width, one spot per tick.
	var half := ship.get_half_length()
	var spin := Vector2.from_angle((_tick % 5) * TAU / 5.0) * half * (0.0 if _tick % 5 == 0 else 1.0)
	var offset := ship.global_basis.x * spin.x + ship.global_basis.y * spin.y
	var ignore: Node3D = null
	for gate in view.gates:
		if (gate.global_position - ship.global_position).normalized().dot(dir) > 0.99:
			ignore = gate  # on course through the opening: slow down for it, but do not panic
	var hard := speed * speed / (2.0 * ShipController.TRAVEL_HARD_BRAKE) + speed * 0.12 + 150.0
	var soft := ShipController.travel_brake_distance(speed) + speed * 0.05 + 150.0
	travel_block = view.travel_obstacle(ship, dir, hard, ignore, offset)
	if not travel_block.is_empty():
		_brake_for(travel_block, true)
		return
	if ship.travel_state != ShipController.Travel.ACTIVE:
		return
	travel_block = view.travel_obstacle(ship, dir, soft, ignore, offset)
	if travel_block.is_empty() and ignore != null:
		if ignore.global_position.distance_to(ship.global_position) < soft + 500.0:
			travel_block = "jump gate"
	if not travel_block.is_empty():
		_brake_for(travel_block, false)


## Ends the travel in front of something. A pilot flying by hand comes out slow, or the ship would
## coast into it; the autopilot keeps its speed because it steers on by itself.
func _brake_for(what: String, hard: bool) -> void:
	if autopilot != null or what == "jump gate":
		ship.stop_travel(what, hard)
		return
	ship.set_throttle(0.0)
	ship.stop_travel(what, hard, OBSTACLE_EXIT_SPEED)


func _on_travel_changed(state: ShipController.Travel, reason: String) -> void:
	if state == ShipController.Travel.BRAKING or state == ShipController.Travel.OFF:
		if not reason.is_empty():
			notice.emit("TRAVEL DRIVE OFF: " + reason.to_upper())
			if ship.throttle > 0.6:
				ship.throttle = 0.6


# --- Docking -----------------------------------------------------------------------------------------

func press_dock() -> void:
	if is_dead or is_jumping or dock_state == Dock.CAPTURE:
		return
	if dock_state == Dock.DOCKED:
		undock()
	elif dock_state == Dock.GRANTED:
		if autopilot != null and nav.get("station", -1) == dock_station.station_id:
			_cancel_docking("DOCKING CANCELLED")
			stop_autopilot()
		else:
			var before := nav
			set_nav(view.sector.id, dock_station.position, dock_station.station_id, dock_station.station.name)
			start_autopilot()
			_nav_before_dock = before
			_auto_docking = autopilot != null
			notice.emit("AUTO DOCK")
	else:
		request_dock(_station_for_docking())


func request_dock(station: WorldStation) -> void:
	if station == null:
		notice.emit("NO STATION WITHIN " + Units.distance(REQUEST_RANGE).to_upper())
		return
	if sim.is_hostile(&"player", station.station.owner):
		notice.emit("DOCKING DENIED: %s IS HOSTILE" % String(GameData.FACTIONS[station.station.owner].name).to_upper())
		return
	var dock := view.request_port(station, ship, ship.sim_id)
	if dock < 0:
		notice.emit("ALL PORTS TAKEN")
		return
	dock_station = station
	dock_index = dock
	dock_state = Dock.GRANTED
	notice.emit("DOCKING GRANTED: PORT " + station.dock_names[dock])


## The station the nose points at, else the nearest one in range.
func _station_for_docking() -> WorldStation:
	var best: WorldStation = null
	var best_score := INF
	for station in view.stations:
		var to := station.global_position - ship.global_position
		if to.length() > REQUEST_RANGE + station.radius:
			continue
		var score := to.length() * (1.0 if (-ship.global_basis.z).angle_to(to) < 0.4 else 4.0)
		if score < best_score:
			best_score = score
			best = station
	return best


func get_dock_target() -> Vector3:
	return dock_station.dock_position(dock_index, ship.get_half_length())


func _cancel_docking(text: String) -> void:
	if dock_station != null and is_instance_valid(dock_station):
		dock_station.release_dock(ship.sim_id)
	dock_station = null
	dock_state = Dock.NONE
	if not text.is_empty():
		notice.emit(text)


func _update_docking(delta: float) -> void:
	match dock_state:
		Dock.GRANTED:
			var distance := ship.global_position.distance_to(get_dock_target())
			if distance < CAPTURE_DISTANCE and ship.get_speed() < CAPTURE_SPEED:
				_begin_capture()
			elif distance > REQUEST_RANGE * 1.6:
				_cancel_docking("DOCKING CANCELLED: OUT OF RANGE")
		Dock.CAPTURE:
			_capture_time += delta
			var goal := Transform3D(_capture_from.basis, get_dock_target())
			var k := smoothstep(0.0, 1.0, clampf(_capture_time / CAPTURE_TIME, 0.0, 1.0))
			# Square the ship up with the port, keeping the end that is already closer inside.
			var out := dock_station.docks[dock_index].basis
			var facing := out if _capture_from.basis.z.dot(out.z) > 0.0 else out.rotated(out.y.normalized(), PI)
			goal.basis = facing
			ship.global_transform = Transform3D(
				_capture_from.basis.orthonormalized().slerp(goal.basis.orthonormalized(), k),
				_capture_from.origin.lerp(goal.origin, k))
			if _capture_time >= CAPTURE_TIME:
				_settle_in_dock(true)
		Dock.DOCKED:
			_dock_camera_time += delta
			view._turn_parked(ship, delta)


func _begin_capture() -> void:
	dock_state = Dock.CAPTURE
	autopilot = null
	nav = {}
	_capture_time = 0.0
	_capture_from = ship.global_transform
	ship.reset_controls()
	ship.linear_velocity = Vector3.ZERO
	ship.angular_velocity = Vector3.ZERO
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true
	ship.health.invulnerable = true


## `arrived`: false when the game starts docked.
func _settle_in_dock(arrived: bool) -> void:
	dock_state = Dock.DOCKED
	autopilot = null
	_dock_camera_time = 0.0
	ship.reset_controls()
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true
	ship.health.invulnerable = true
	ship.health.shield = ship.health.max_shield
	ship.set_meta(&"parked_basis", dock_station.docks[dock_index].basis)
	if not arrived:
		ship.global_transform = Transform3D(dock_station.docks[dock_index].basis, get_dock_target())
		ship.reset_physics_interpolation()
	sim.report_damage(ship.sim_id, ship.health.get_fraction(), 1.0)
	sim.report_motion(ship.sim_id, ship.global_position, Vector3.ZERO, ship.global_basis.get_rotation_quaternion())
	if arrived:
		sim.report_docked(ship.sim_id, dock_station.station_id)
		if not sim.player_ship().is_docked():
			_launch()  # refused after all
			return
	_last_pos = ship.global_position
	open_station_screen()


func open_station_screen() -> void:
	if dock_state != Dock.DOCKED:
		return
	flight_input.set_mouse_captured(false)
	screens.open(&"station", {station = dock_station.station_id})


func undock() -> void:
	if dock_state == Dock.DOCKED:
		sim.undock(ship.sim_id)
		if dock_state == Dock.DOCKED and not sim.player_ship().is_docked():
			_launch()


func _on_sim_undocked(state: ShipState, _station: StationState) -> void:
	if state.id == ship.sim_id and dock_state == Dock.DOCKED:
		_launch()


func _launch() -> void:
	if is_screen_open():
		screens.close()
	dock_state = Dock.NONE
	dock_station.release_dock(ship.sim_id)
	ship.freeze = false
	ship.place(Transform3D(dock_station.docks[dock_index].basis, ship.global_position),
		-dock_station.docks[dock_index].basis.z * 10.0)
	dock_station = null
	var state := sim.player_ship()
	ship.health.setup(state.def().hull, state.def().shield, state.hull, state.shield)
	ship.health.invulnerable = true
	_safe_time = 5.0
	_launch_time = 3.0
	_last_pos = ship.global_position
	camera_rig.reset_chase()
	if not flight_input.scripted:
		flight_input.set_mouse_captured(true)
	notice.emit("LAUNCHED")


func _on_pilot_docked(pilot: AiPilot, _station: WorldStation) -> void:
	if pilot == autopilot:
		dock_station = _station
		dock_index = _station.occupant_dock(ship.sim_id)
		_begin_capture()


func _process(_delta: float) -> void:
	if ship == null or camera_rig == null:
		return
	var show_dock := (dock_state == Dock.DOCKED or (dock_state == Dock.CAPTURE and _capture_time > 0.4)) and not is_jumping
	if show_dock:
		# A slow look at the ship from outside.
		var out := -dock_station.docks[dock_index].basis.z
		var size := ship.get_half_length()
		var up := dock_station.docks[dock_index].basis.y
		var side := out.cross(up).normalized() * (1.0 if dock_index % 2 else -1.0)
		var sway := sin(_dock_camera_time * 0.12) * 0.25
		# Stay inside the space the asset contract keeps free in front of a bay.
		var room := Vector2(21.0, 10.0) if dock_station.large_docks[dock_index] else Vector2(10.0, 4.5)
		var from := ship.global_position + out * (size * 2.4 + 8.0) * (1.0 + sway) + side * room.x * (0.75 - sway) + up * room.y * 0.8
		var at := ship.global_position - out * size * 0.4
		_dock_light.global_position = from + up * 2.0
		_dock_light.omni_range = size * 7.0 + 20.0
		camera_rig.override_transform = Transform3D(Basis.looking_at(at - from), from)
		camera_rig.override_blend_time = 1.4
		camera_rig.override_enabled = true
	_dock_light.visible = show_dock
	if not show_dock and camera_rig.override_enabled and camera_rig.override_blend_time > 0.0 and not is_dead:
		camera_rig.override_enabled = false


# --- Jump gates -----------------------------------------------------------------------------------------

func _jump(gate: JumpGate) -> void:
	is_jumping = true
	var to := gate.to_sector
	var from := view.sector.id
	var keep_autopilot := autopilot != null
	ship.health.invulnerable = true
	ship.stop_travel()
	if dock_state == Dock.GRANTED:
		_cancel_docking("")
	effects.add_glow(ship.global_position, ship.linear_velocity, Color(0.45, 0.75, 1.0) * 3.0, 60.0, 0.4)
	await transition.cover(0.35)
	ship.freeze = true
	sim.report_gate_jump(ship.sim_id, to)
	var state := sim.player_ship()
	state.in_world = true
	var gate_pos: Vector3 = sim.sectors[to].gate_to(from).get("pos", Vector3.ZERO)
	var xf := JumpGate.arrival_transform(gate_pos)
	ship.global_transform = xf
	await view.load_sector(to)
	sector_entered.emit(view.sector)
	# Two frames for the first draw of the new sector while still covered.
	await get_tree().process_frame
	await get_tree().process_frame
	ship.freeze = false
	ship.reset_controls()
	ship.place(xf, -xf.basis.z * 140.0)
	ship.set_throttle(140.0 / ship.stats.max_speed_forward)
	sim.report_motion(ship.sim_id, xf.origin, ship.linear_velocity, xf.basis.get_rotation_quaternion())
	_last_pos = xf.origin
	_safe_time = 3.0
	flight_input.virtual_stick = Vector2.ZERO
	camera_rig.reset_chase()
	if keep_autopilot and autopilot != null:
		autopilot = AiPilot.new(ship, state, view)
		autopilot.autopilot = true
	transition.reveal(0.7)
	is_jumping = false


# --- Damage and death --------------------------------------------------------------------------------------

func _on_crashed(delta_v: float) -> void:
	if is_dead or ship.freeze:
		return
	var damage := SectorView.crash_damage(delta_v)
	if ship.is_travelling():
		damage = minf(damage, (ship.health.max_health + ship.health.max_shield) * 0.6)
		ship.stop_travel("collision", true)
	camera_rig.add_shake(clampf(delta_v / 60.0, 0.1, 1.0))
	if damage > 0.5:
		ship.health.last_attacker_id = 0
		ship.health.apply_damage(damage)


func _on_damaged(amount: float) -> void:
	var health := ship.health
	var attacker := health.get_attacker() as ShipController
	sim.report_damage(ship.sim_id, health.get_fraction(), health.get_shield_fraction(),
		attacker.sim_id if attacker != null else -1)
	var from := attacker.global_position if attacker != null else ship.global_position
	var fraction := amount / maxf(health.max_health, 1.0)
	hurt.emit(from, fraction, health.shield > 0.0)
	camera_rig.add_shake(clampf(fraction * 6.0, 0.05, 0.5))
	if attacker != null:
		view.alarm(ship, attacker)
	if ship.travel_state != ShipController.Travel.OFF:
		ship.stop_travel("hit")


func _on_died() -> void:
	if is_dead:
		return
	is_dead = true
	_respawn_time = RESPAWN_DELAY
	autopilot = null
	nav = {}
	if dock_state == Dock.GRANTED:
		_cancel_docking("")
	var attacker := ship.health.get_attacker() as ShipController
	var killer := ""
	if attacker != null and sim.ships.has(attacker.sim_id):
		killer = "%s (%s)" % [sim.ships[attacker.sim_id].name, GameData.FACTIONS[attacker.faction].name]
	effects.explosion(ship.global_position, ship.linear_velocity * 0.3, 1.8)
	if audio != null:
		audio.play_explosion(ship.global_position)
	# Watch the wreck from a little further away.
	var back := camera_rig.global_transform
	back.origin += back.basis.z * 14.0 + Vector3.UP * 4.0
	camera_rig.override_transform = back
	camera_rig.override_blend_time = 2.5
	camera_rig.override_enabled = true
	ship.reset_controls()
	ship.visible = false
	ship.collision_layer = 0
	ship.collision_mask = 0
	ship.set_deferred("freeze", true)
	var id := ship.sim_id
	ship.sim_id = -1
	died.emit(killer)
	sim.report_destroyed(id, attacker.sim_id if attacker != null else -1)


func _respawn() -> void:
	is_jumping = true
	await transition.cover(0.6, false)
	await _enter_player_ship()
	is_jumping = false
	transition.reveal(0.9)


## The player changed ships at a station.
func _take_over() -> void:
	is_jumping = true
	autopilot = null
	if dock_state != Dock.NONE:
		_cancel_docking("")
	await transition.cover(0.3, false)
	var old: ShipState = sim.ships.get(ship.sim_id)
	if old != null:
		old.in_world = false
	await _enter_player_ship()
	is_jumping = false
	transition.reveal(0.5)


func _enter_player_ship() -> void:
	var state := sim.player_ship()
	if state.sector_id != view.sector.id:
		await view.load_sector(state.sector_id)
		sector_entered.emit(view.sector)
	elif view.bodies.has(state.id):
		view._remove_body(state.id, true)
	elif view.parked.has(state.id):
		view._free_parked(state.id)
	camera_rig.override_enabled = false
	camera_rig.override_blend_time = 0.0
	adopt(state)
	_safe_time = 6.0
	ship.health.invulnerable = true
