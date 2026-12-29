extends SceneTree
## Headless tests of the loaded sector: bodies for simulated ships, AI pilots, jump gates and
## the player's docking, death and replacement. Run from the repo root:
##   godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_world.gd
## Exit code 0 = all passed.
##
## Every test builds its own small galaxy, so nothing depends on GalaxyBuilder.

const DT := 1.0 / 60.0

var _passed := 0
var _failed := 0
var _main: Node3D
var _sim: GalaxySim
var _view: SectorView
var _session: PlayerSession


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 4711)
	var only := OS.get_cmdline_user_args()
	for test: Array in [
		["bodies", _test_bodies], ["classes", _test_ship_classes], ["health", _test_health],
		["stations", _test_flight_between_stations], ["dogfight", _test_dogfight], ["flee", _test_fleeing_freighter],
		["help", _test_faction_help], ["targeting", _test_targeting], ["npc_gate", _test_npc_gate], ["player_gate", _test_player_gate],
		["travel", _test_travel_drive], ["dock", _test_player_docking], ["autopilot", _test_autopilot],
		["death", _test_player_death], ["swap", _test_ship_swap], ["cost", _test_cost],
	]:
		if not only.is_empty() and test[0] not in only:
			continue
		print("== %s ==" % test[0])
		await (test[1] as Callable).call()
		await _close()
	print("== %d passed, %d failed ==" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- helpers -----------------------------------------------------------------------------------

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
		push_error("FAIL " + label)


## Two sectors joined by a gate, three stations in the first, no traffic. The simulation stands
## still so that only the world layer acts.
func _open(player_pos := Vector3(3000, 0, 3000), at_station := -1) -> void:
	_sim = QuietSim.new()
	_sim.rng.seed = 3
	_sim.credits = 1000
	_sim.reputation = {&"meridian": 0.0, &"free_haulers": 0.0, &"red_wake": -1.0}
	if &"relations" in _sim:
		_sim.set(&"relations", {&"meridian": {&"red_wake": -1.0}, &"free_haulers": {&"red_wake": -1.0},
			&"red_wake": {&"meridian": -1.0, &"free_haulers": -1.0}})
	for sector_name: String in ["Alpha", "Beta"]:
		var sector := SectorState.new()
		sector.name = sector_name
		sector.owner = &"meridian"
		_sim.add_sector(sector)
	var a := _sector(0)
	var b := _sector(1)
	a.gates.append({to = b.id, pos = Vector3(12000, 0, 0)})
	b.gates.append({to = a.id, pos = Vector3(-12000, 300, 0)})
	_sim.add_station(&"trade_hub", "Hub", a.id, Vector3.ZERO, &"meridian")
	_sim.add_station(&"refinery", "Smelter", a.id, Vector3(6000, 200, -4000), &"meridian")
	_sim.add_station(&"farm", "Greens", a.id, Vector3(-3000, 0, -2500), &"free_haulers")
	_sim.add_station(&"factory", "Works", b.id, Vector3(0, 0, 5000), &"free_haulers")
	var player := _sim.add_ship(&"marlin", a.id, player_pos, &"player", "Marlin")
	_sim.player_ship_id = player.id
	if at_station >= 0:
		_sim.report_docked(player.id, _station(at_station).id)
	Game.sim = _sim
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_view = _main.sector_view
	_session = _main.session
	_main.flight_input.scripted = true
	await physics_frame


func _close() -> void:
	if _main != null:
		_main.queue_free()
		await physics_frame
		await physics_frame
	_main = null
	Game.sim = null


func _sector(index: int) -> SectorState:
	return _sim.sectors.values()[index]


func _station(index: int) -> StationState:
	return _sim.stations.values()[index]


func _add_ship(ship_class: StringName, pos: Vector3, owner: StringName, task := {kind = &"idle"}) -> ShipState:
	var state := _sim.add_ship(ship_class, _sector(0).id, pos, owner)
	state.task = task
	return state


func _run_for(seconds: float) -> void:
	for i in int(round(seconds / DT)):
		await physics_frame


## Steps physics until cond() is true. Returns elapsed seconds or -1 on timeout.
func _run_until(cond: Callable, timeout: float) -> float:
	var t := 0.0
	while t < timeout:
		await physics_frame
		t += DT
		if cond.call():
			return t
	return -1.0


## A galaxy whose tasks only change when a test says so.
class QuietSim extends GalaxySim:
	var done: Array[int] = []

	func advance(delta: float) -> void:
		time += delta

	func report_task_done(ship_id: int) -> void:
		done.append(ship_id)


# --- tests ---------------------------------------------------------------------------------------

func _test_bodies() -> void:
	await _open()
	_check(_view.stations.size() == 3 and _view.gates.size() == 1, "the sector shows its stations and gate")
	var docks := true
	for station in _view.stations:
		docks = docks and station.docks.size() >= 2 and station.radius > 80.0 and station.radius < 600.0
	_check(docks, "every station has docking ports")
	var near := _add_ship(&"mule", Vector3(4000, 0, 3500), &"free_haulers")
	near.hull = 0.5
	near.vel = Vector3(0, 0, -50)
	var far := _add_ship(&"mule", Vector3(-20000, 0, 3500), &"free_haulers")
	await _run_for(0.5)
	_check(_view.bodies.has(near.id) and near.in_world and not _view.bodies.has(far.id) and not far.in_world,
		"near ships get a body, far ones stay simulated")
	var body := _view.bodies[near.id]
	_check(absf(body.health.get_fraction() - 0.5) < 0.01, "the body has the hull of the simulated ship")
	near.task = {kind = &"goto", pos = Vector3(5000, 0, 1500)}
	await _run_for(8.0)
	_check(near.pos.distance_to(body.global_position) < 20.0 and near.vel.length() > 30.0, "its motion is reported back")
	_check(_view.contacts.has(far), "far ships are contacts")
	near.pos = Vector3(-25000, 0, 0)
	body.place(Transform3D(Basis.IDENTITY, near.pos))
	await _run_for(0.6)
	_check(not _view.bodies.has(near.id) and not near.in_world and _sim.ships.has(near.id), "ships that leave go back to the simulation")
	for i in 60:
		_add_ship(&"jackal", Vector3(3000 + (i % 10) * 120, 400 + (i / 10) * 120, 4200), &"meridian")
	await _run_for(1.5)
	_check(_view.bodies.size() == SectorView.MAX_BODIES, "never more than %d bodies" % SectorView.MAX_BODIES)
	var gone: ShipState = _sim.ships[_view.bodies.keys()[0]]
	_sim.report_destroyed(gone.id)
	await _run_for(0.1)
	_check(not _view.bodies.has(gone.id), "a ship destroyed by the simulation loses its body")


func _test_ship_classes() -> void:
	for ship_class: StringName in GameData.SHIP_CLASSES:
		var npc := ShipFactory.create_npc(ship_class)
		var own := ShipFactory.create_player(ship_class)
		root.add_child(npc)
		root.add_child(own)
		npc.position.x = 100.0
		await physics_frame
		npc.set_throttle(1.0)
		await _run_for(1.0)
		var lights := npc.find_children("*", "Light3D", true, false).size()
		var draws := 0
		for mi in npc.find_children("*", "MeshInstance3D", true, false):
			draws += (mi as MeshInstance3D).mesh.get_surface_count()
		_check(npc.get_forward_speed() > 5.0 and lights == 0 and draws <= (20 if npc.turrets != null else 8) and own.weapon != null
			and own.model.cockpit_eye != null, "%s flies; as a computer ship it has no lights and %d draw calls" % [ship_class, draws])
		npc.queue_free()
		own.queue_free()
		await physics_frame


func _test_health() -> void:
	var health := ShipHealth.new()
	root.add_child(health)
	health.setup(100.0, 50.0)
	health.apply_damage(30.0)
	_check(health.shield == 20.0 and health.current == 100.0, "the shield takes damage first")
	_check(not health.apply_damage(40.0) and health.shield == 0.0 and health.current == 80.0, "the rest reaches the hull")
	health.regenerate(3.0)
	_check(health.shield == 0.0, "no recharge right after a hit")
	health.regenerate(4.0)
	health.regenerate(5.0)
	_check(health.shield > 10.0 and health.current == 80.0, "later the shield recharges, the hull does not")
	_check(health.apply_damage(500.0) and not health.is_alive(), "overkill kills")
	health.free()


func _test_flight_between_stations() -> void:
	await _open(Vector3(3000, 0, -1500))
	# From next to the hub to the smelter, past the hub's far side.
	var ship := _add_ship(&"mule", Vector3(-700, 0, 400), &"free_haulers", {kind = &"dock", target_id = _station(1).id})
	var worst := [INF]
	var t := await _run_until(func() -> bool:
		var body: ShipController = _view.bodies.get(ship.id)
		if body != null:
			worst[0] = minf(worst[0], body.global_position.length())
		return ship.is_docked(), 180.0)
	print("    freighter docked after %.0f s, closest to the hub's centre %.0f m, hull %.0f%%" % [t, worst[0], ship.hull * 100.0])
	_check(t > 0.0 and ship.docked_at == _station(1).id, "a freighter flies to a station and docks")
	_check(ship.hull > 0.99, "without scratching anything")
	_check(_view.parked.has(ship.id) and not ship.in_world, "the docked ship stays visible at its port")
	ship.task = {kind = &"dock", target_id = _station(2).id}
	_sim.undock(ship.id)
	t = await _run_until(func() -> bool: return ship.docked_at == _station(2).id, 300.0)
	print("    second leg took %.0f s, hull %.0f%%" % [t, ship.hull * 100.0])
	_check(t > 0.0 and ship.hull > 0.99, "it undocks and flies on to the next station")
	var racer := _add_ship(&"jackal", Vector3(1200, 100, 900), &"meridian", {kind = &"goto", pos = Vector3(8000, 0, 6000)})
	t = await _run_until(func() -> bool: return _sim.done.has(racer.id), 90.0)
	print("    fighter covered 8.5 km in %.0f s" % t)
	_check(t > 0.0 and t < 45.0, "ships use the travel drive for long ways")


func _test_dogfight() -> void:
	await _open()
	var target := _add_ship(&"jackal", Vector3(3600, 0, 5200), &"meridian")
	var hunter := _add_ship(&"jackal", Vector3(3000, 0, 7000), &"red_wake", {kind = &"attack", target_id = target.id})
	await _run_for(0.5)
	var pilot := _view.pilot_of(target.id)
	pilot._armed = false  # passive: just sits there
	pilot.autopilot = true
	pilot.own_task = {kind = &"idle"}
	pilot.is_fighting = false
	_view.bodies[target.id].command.fire = false
	var t := await _run_until(func() -> bool: return not _sim.ships.has(target.id), 120.0)
	print("    passive target destroyed after %.0f s, hunter hull %.0f%%" % [t, hunter.hull * 100.0])
	_check(t > 0.0, "a fighter wins against a passive target")
	_check(hunter.hull > 0.7, "without ramming it")
	# Two of a kind: it should last a while and end with a winner or both alive, not in a crash.
	var a := _add_ship(&"jackal", Vector3(3000, 500, 5000), &"meridian")
	var over := -1.0
	var shots := 0
	var top_speed := 0.0
	var closest := INF
	hunter.hull = 1.0
	_view.bodies[hunter.id].health.reset()
	for i in 90 * 60:
		await physics_frame
		if not (_view.bodies.has(a.id) and _view.bodies.has(hunter.id)):
			if i > 60:
				over = i * DT
				break
			continue
		var ba := _view.bodies[a.id]
		var bh := _view.bodies[hunter.id]
		shots = maxi(shots, ba.weapon.shots_fired + bh.weapon.shots_fired)
		top_speed = maxf(top_speed, ba.get_speed())
		closest = minf(closest, ba.global_position.distance_to(bh.global_position))
	print("    duel: over after %.0f s, %d rounds, top speed %.0f, closest %.0f m, alive: %s %s" % [over, shots, top_speed, closest,
		_sim.ships.has(a.id), _sim.ships.has(hunter.id)])
	_check(shots > 40 and top_speed > 110.0 and closest < 500.0, "two fighters really fight each other")


func _test_fleeing_freighter() -> void:
	await _open()
	var victim := _add_ship(&"mule", Vector3(3000, 0, 5000), &"free_haulers", {kind = &"goto", pos = Vector3(3000, 0, 12000)})
	await _run_for(1.0)
	var body := _view.bodies[victim.id]
	var ship: ShipController = _main.ship
	_check(body.relation == ShipController.Relation.NEUTRAL, "a free hauler is neutral")
	body.health.last_attacker_id = ship.get_instance_id()
	body.health.apply_damage(300.0)
	_check(absf(victim.shield - 0.5) < 0.01, "damage is reported")
	var start := body.global_position.distance_to(ship.global_position)
	await _run_for(12.0)
	var pilot := _view.pilot_of(victim.id)
	var gained := victim.pos.distance_to(ship.global_position) - start
	print("    freighter ran %.0f m in 12 s" % gained)
	_check(pilot == null or pilot.is_fleeing or gained > 3000.0, "an attacked freighter flees")
	_check(gained > 500.0, "away from the attacker")


func _test_faction_help() -> void:
	await _open()
	var victim := _add_ship(&"mule", Vector3(3000, 0, 5000), &"meridian")
	var guard := _add_ship(&"warden", Vector3(4500, 0, 6500), &"meridian")
	var stranger := _add_ship(&"jackal", Vector3(2500, 0, 6500), &"free_haulers")
	await _run_for(1.0)
	var body := _view.bodies[victim.id]
	body.health.last_attacker_id = _main.ship.get_instance_id()
	body.health.apply_damage(50.0)
	await _run_for(2.0)
	_check(_view.pilot_of(guard.id).is_fighting and _view.pilot_of(guard.id).enemy == _main.ship, "a warship helps its faction's freighter")
	_check(_view.bodies[guard.id].relation == ShipController.Relation.HOSTILE, "and is shown as hostile meanwhile")
	_check(not _view.pilot_of(stranger.id).is_fighting, "other factions stay out of it")


func _test_targeting() -> void:
	await _open()
	var ship: ShipController = _main.ship
	ship.place(Transform3D(Basis.IDENTITY, Vector3(3000, 0, 6000)))
	var tracker: TargetTracker = _main.target_tracker
	var neutral := _add_ship(&"mule", Vector3(3000, 0, 5000), &"free_haulers")
	var pirate := _add_ship(&"mule", Vector3(3300, 0, 4800), &"red_wake")
	await _run_for(1.0)
	_check(tracker.target == _view.bodies[pirate.id], "only the enemy is picked up on its own")
	tracker.cycle_target()
	_check(tracker.target == _view.bodies[neutral.id] and tracker.manual_lock, "neutrals can be chosen by hand")
	_check(HudOverlay.relation_color(TargetTracker.relation_of(tracker.target)) != HudOverlay.COLOR_HOSTILE, "and are not drawn as enemies")


func _test_npc_gate() -> void:
	await _open(Vector3(10500, 0, 1500))
	var ship := _add_ship(&"mule", Vector3(8000, 300, 800), &"free_haulers",
		{kind = &"gate", target_id = _sector(1).id, pos = Vector3(12000, 0, 0)})
	var t := await _run_until(func() -> bool: return ship.sector_id == _sector(1).id, 120.0)
	print("    through the gate after %.0f s, hull %.0f%%" % [t, ship.hull * 100.0])
	_check(t > 0.0 and ship.hull > 0.99, "a freighter flies through the jump gate")
	await _run_for(0.5)
	_check(not _view.bodies.has(ship.id) and not ship.in_world, "and leaves the shown sector")


func _test_player_gate() -> void:
	await _open(Vector3(11500, 0, 0))
	var ship: ShipController = _main.ship
	var gate := _view.gates[0]
	ship.place(Transform3D(gate.global_basis.rotated(Vector3.UP, PI), gate.global_position - gate.global_basis.z * 300.0),
		gate.global_basis.z * 150.0)
	ship.set_throttle(0.8)
	var t := await _run_until(func() -> bool: return _view.sector == _sector(1) and not _session.is_jumping, 10.0)
	print("    jump took %.1f s" % t)
	_check(t > 0.0 and _sim.player_ship().sector_id == _sector(1).id, "flying through a gate changes the sector")
	_check(_view.stations.size() == 1 and _view.gates[0].to_sector == _sector(0).id, "the new sector is shown")
	var from_gate := ship.global_position.distance_to(_view.gates[0].global_position)
	await _run_for(1.0)
	_check(from_gate < 600.0 and ship.global_position.distance_to(_view.gates[0].global_position) > from_gate,
		"the ship leaves the other gate nose first")
	_check(_main.drone_range.drones[0].get_parent() == null, "the training drones stay at home")


func _test_travel_drive() -> void:
	await _open(Vector3(0, 0, 9000))
	var ship: ShipController = _main.ship
	ship.place(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 2000)))
	_session.toggle_travel()
	_check(ship.travel_state == ShipController.Travel.CHARGING, "the drive charges first")
	var t := await _run_until(func() -> bool: return ship.get_speed() > 2000.0, 12.0)
	print("    2 km/s after %.1f s" % t)
	_check(t > 2.0, "then it takes the ship beyond 2 km/s")
	ship.health.apply_damage(5.0)
	t = await _run_until(func() -> bool: return ship.travel_state == ShipController.Travel.OFF, 6.0)
	_check(t > 0.0 and ship.get_speed() < 300.0, "a hit ends the travel (%.1f s to brake)" % t)
	# Straight at the hub: it must stop by itself.
	ship.health.reset()
	ship.place(Transform3D(Basis.IDENTITY, Vector3(100, 0, 9000)))
	_session.toggle_travel()
	await _run_until(func() -> bool: return ship.travel_state == ShipController.Travel.ACTIVE, 4.0)
	await _run_until(func() -> bool: return ship.travel_state == ShipController.Travel.OFF, 12.0)
	print("    stopped %.0f m from the station's centre" % ship.global_position.length())
	_check(ship.global_position.length() > 200.0 and ship.global_position.length() < 2500.0 and ship.health.get_fraction() == 1.0,
		"travelling at a station ends safely in front of it")
	_session.toggle_travel()
	_check(ship.travel_state == ShipController.Travel.OFF, "no travel drive with a station ahead")
	await _run_for(12.0)
	_check(ship.throttle == 0.0 and ship.get_speed() < 1.0 and ship.health.get_fraction() == 1.0, "left alone, the ship comes to rest there")
	_session.camera_rig.reset_chase()
	var hull := ship.model.compute_local_aabb()
	_check(hull.size.length() < 40.0 and hull.get_center().length() < 10.0, "far from the centre of the sector the ship is still measured without its trail")


func _test_player_docking() -> void:
	await _open(Vector3(1500, 200, 1500))
	var ship: ShipController = _main.ship
	_session.press_dock()
	_check(_session.dock_state == PlayerSession.Dock.GRANTED and _session.dock_station.station_id == _station(0).id, "docking is granted in range")
	_session.press_dock()
	_check(_session.autopilot != null, "asking again starts the automatic docking")
	ship.request_full_stop()
	await _run_for(0.1)
	_check(_session.autopilot == null and _session.nav.is_empty(), "a full stop ends it, and the port is no destination any more")
	ship.linear_velocity = -ship.global_basis.z * 150.0
	_session.press_dock()
	await _run_for(0.5)
	_check(_session.autopilot != null and not ship.full_stop_active, "it can start while the ship still brakes")
	var signs := _session.dock_station.dock_names
	_check(signs.size() == _session.dock_station.docks.size() and signs[0].length() == 2, "ports are called what their sign says")
	var t := await _run_until(func() -> bool: return _sim.player_ship().is_docked(), 120.0)
	print("    auto dock took %.0f s, hull %.0f%%" % [t, ship.health.get_fraction() * 100.0])
	_check(t > 0.0 and _session.dock_state == PlayerSession.Dock.DOCKED and ship.health.get_fraction() == 1.0, "the ship docks by itself")
	await _run_for(7.0)
	_session.undock()
	_check(not _sim.player_ship().is_docked() and _session.dock_state == PlayerSession.Dock.NONE, "undocking goes through the simulation")
	var hub := ship.global_position
	await _run_for(4.0)
	_check(ship.global_position.distance_to(hub) > 60.0 and ship.health.get_fraction() == 1.0, "the ship is launched away from the port")
	await _run_for(2.0)
	_sim.reputation[&"meridian"] = -0.9
	_session.press_dock()
	_check(_session.dock_state == PlayerSession.Dock.NONE, "enemies are not allowed to dock")
	await _close()
	await _open(Vector3.ZERO, 0)
	_check(_session.dock_state == PlayerSession.Dock.DOCKED and _main.ship.freeze, "a game saved while docked starts docked")
	_session.undock()
	await _run_for(4.0)
	_check(_session.dock_state == PlayerSession.Dock.NONE and _main.ship.get_speed() > 20.0, "and can launch")


func _test_autopilot() -> void:
	await _open(Vector3(1500, 0, 2500))
	var ship: ShipController = _main.ship
	_sim.set_orders(_sim.player_ship_id, [{type = &"dock", station = _station(3).id}] as Array[Dictionary])
	_check(_session.autopilot != null and _session.nav.station == _station(3).id, "an order from the map engages the autopilot")
	var t := await _run_until(func() -> bool: return _sim.player_ship().is_docked(), 240.0)
	print("    12 km, a gate, 13 km and docking in %.0f s" % t)
	_check(t > 0.0 and _sim.player_ship().docked_at == _station(3).id, "it crosses the gate and docks in the other sector")
	_check(ship.health.get_fraction() == 1.0 and _session.autopilot == null, "undamaged")
	_session.undock()
	await _run_for(4.0)
	_session.set_nav(_sector(1).id, Vector3(4000, 0, 2000), -1, "Waypoint")
	_session.toggle_autopilot()
	await _run_for(1.0)
	_check(_session.autopilot != null, "it flies to a waypoint")
	_main.flight_input.scripted_translation = Vector3(0, 0, -1)
	await _run_for(0.1)
	_main.flight_input.scripted_translation = Vector3.ZERO
	_check(_session.autopilot == null and not _session.nav.is_empty(), "taking the controls ends it but keeps the waypoint")


func _test_player_death() -> void:
	await _open()
	var ship: ShipController = _main.ship
	var pirate := _add_ship(&"jackal", Vector3(3000, 0, 2000), &"red_wake")
	await _run_for(0.5)
	var destroyed := [&""]
	_sim.ship_destroyed.connect(func(state: ShipState, killer: StringName) -> void:
		if state.owner == &"player":
			destroyed[0] = killer)
	var old := _sim.player_ship_id
	ship.health.last_attacker_id = _view.bodies[pirate.id].get_instance_id()
	ship.health.apply_damage(5000.0)
	_check(_session.is_dead and not ship.visible and destroyed[0] == &"red_wake", "losing all hull destroys the ship")
	_check(_main.combat_effects.get_active_count() > 20, "with an explosion")
	var t := await _run_until(func() -> bool: return not _session.is_dead and not _session.is_jumping, 15.0)
	ship = _main.ship  # the insurance may only pay for a smaller ship
	_check(t > 3.0 and _sim.player_ship() != null and ship.visible and ship.sim_id == _sim.player_ship_id, "after a moment the player gets a ship again")
	_check(_sim.player_ship_id != old or not _sim.ships.has(old), "it is a new one")
	if _sim.player_ship().is_docked():
		_session.undock()
		await _run_for(6.0)
	_check(ship.health.get_fraction() == 1.0, "in good order")
	# Ramming hurts.
	ship.health.invulnerable = false
	var before := ship.health.shield
	_session._on_crashed(90.0) if not ship.freeze else null
	_check(ship.freeze or ship.health.shield < before, "collisions damage the shield and hull")


func _test_ship_swap() -> void:
	await _open()
	var mule := _add_ship(&"mule", Vector3(2000, 0, 3000), &"player")
	await _run_for(0.5)
	_sim.player_ship_id = mule.id
	await _run_until(func() -> bool: return _main.ship.sim_id == mule.id and not _session.is_jumping, 5.0)
	var ship: ShipController = _main.ship
	_check(ship.ship_class == &"mule" and ship.sim_id == mule.id and not ship.simple, "the player can change into another ship")
	_main.flight_input.scripted_translation = Vector3(0, 0, 1)
	_main.flight_input.scripted_fire = true
	await _run_for(3.0)
	_main.flight_input.scripted_fire = false
	_check(ship.get_forward_speed() > 15.0 and ship.weapon.shots_fired > 5 and _main.camera_rig.ship == ship, "and fly and shoot it")


func _test_cost() -> void:
	await _open(Vector3(3000, 0, 5000))
	var base := await _measure(3.0)
	for i in 40:
		var owner: StringName = &"red_wake" if i % 2 else &"meridian"
		var pos := Vector3(3000 + (i % 8) * 260, (i / 8) * 260 - 500, 3400 + (i % 2) * 1500)
		if i < 24:
			_add_ship(&"jackal" if i % 4 else &"warden", pos, owner)
		else:
			_add_ship(&"mule", pos, &"free_haulers", {kind = &"dock", target_id = _station(i % 3).id})
	await _run_for(2.0)
	var fighting := 0
	for pilot in _view.pilots:
		fighting += int(pilot.is_fighting)
	var cost := await _measure(6.0)
	print("    %d bodies, %d of them fighting: %.2f ms per physics tick (empty sector %.2f), 95%% of ticks below %.2f ms" % [
		_view.bodies.size(), fighting, cost.x, base.x, cost.y])
	_check(cost.x - base.x < 4.0, "40 ships fit into the physics budget")


## (median, 95th percentile) milliseconds of main thread time per headless physics tick. On Linux
## this is processor time; the median also ignores ticks in which other programs held up the
## physics threads.
func _measure(seconds: float) -> Vector2:
	var ticks := int(seconds / DT)
	var times := PackedFloat32Array()
	var last := _cpu_usec()
	for i in ticks:
		await physics_frame
		var now := _cpu_usec()
		times.append((now - last) / 1000.0)
		last = now
	times.sort()
	return Vector2(times[ticks / 2], times[ticks * 95 / 100])


func _cpu_usec() -> float:
	var file := FileAccess.open("/proc/self/schedstat", FileAccess.READ)
	if file == null:
		return float(Time.get_ticks_usec())
	return file.get_line().get_slice(" ", 0).to_float() / 1000.0
