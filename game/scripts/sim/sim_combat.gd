class_name SimCombat
extends RefCounted
## Who fights whom, how fights between ships outside the loaded sector end, and what follows from a kill.
## Ships in the loaded sector (`in_world`) only get their targets here; the 3D world does the shooting.

const WEAPON_RANGE := 2500.0
const SENSOR_RANGE := 9000.0
const LURK_RANGE := 5500.0  # raiders run dark: patrols see them only this close, or after a distress call
const RAID_RANGE := 13000.0
const CALL_TIME := 20.0  # until a distress call has patrols on their way
const SCAN_INTERVAL := 3.0
const ALARM_TIME := 60.0
const RETREAT_HULL := 0.35
const BOUNTY_SHARE := 0.06
const GRACE_PERIOD := 1200.0  # pirates leave a new player alone this long
const EVASION := {"S": 0.55, "M": 0.85, "L": 1.0}
const WARSHIP_EVASION := 0.4  # they dodge, turn away to recharge, break off


static func wants_out(ship: ShipState) -> bool:
	return ship.hull < RETREAT_HULL


static func can_attack(ship: ShipState, target: ShipState) -> bool:
	return target.docked_at < 0 and target.sector_id == ship.sector_id and target.owner != ship.owner


## The living target of an attack task that can still be reached, or null.
static func target_of(sim: GalaxySim, ship: ShipState) -> ShipState:
	var target: ShipState = sim.ships.get(ship.task.get("target_id", -1))
	return target if target != null and can_attack(ship, target) else null


## Ships on patrol, escort, raid or guard look for targets every few seconds. True if one was found.
static func look_around(sim: GalaxySim, ship: ShipState) -> bool:
	if ship.clock < ship.next_scan or ship.orders.is_empty() or ship.docked_at >= 0 or ship.id == sim.player_ship_id \
			or ship.task.kind == &"flee" or wants_out(ship):
		return false
	ship.next_scan = ship.clock + SCAN_INTERVAL
	var order: StringName = ship.orders[0].type
	if not (order == &"patrol" or order == &"raid" or order == &"escort" or order == &"hold") or not GameData.is_combat_ship(ship.ship_class):
		return false
	var raiding := order == &"raid"
	var hostile := sim.hostile_map(ship.owner)
	var reach := RAID_RANGE if raiding else SENSOR_RANGE
	if order == &"patrol":
		var since := sim.time - sim.sectors[ship.sector_id].alarm_time
		if since > CALL_TIME and since < ALARM_TIME:
			reach = 25000.0
	var spare_player := raiding and (sim.time < GRACE_PERIOD or (sim.difficulty == &"easy" and ship.id % 2 == 0))
	var alarmed := reach > SENSOR_RANGE
	var best: ShipState = null
	var best_distance := reach * reach
	var guards := 0
	for other: ShipState in sim._sector_ships[ship.sector_id]:
		if other.docked_at >= 0 or not hostile[other.owner]:
			continue
		var distance := ship.pos.distance_squared_to(other.pos)
		if distance >= best_distance or other.sector_id != ship.sector_id:
			continue
		if not raiding and order != &"hold" and other.owner != GalaxySim.PLAYER and not GameData.is_combat_ship(other.ship_class) \
				and not GameData.FACTIONS[other.owner].has("pirate"):
			continue  # even at war, warships leave the enemy's freighters alone
		if not raiding and not alarmed and distance > LURK_RANGE * LURK_RANGE and not other.orders.is_empty() \
				and other.orders[0].type == &"raid":
			continue
		if raiding and GameData.is_combat_ship(other.ship_class) and other.owner != GalaxySim.PLAYER:
			guards += 1
			continue
		if spare_player and other.owner == GalaxySim.PLAYER:
			continue
		best = other
		best_distance = distance
	if best == null or guards >= 3:
		return false  # nobody robs a freighter in front of a fleet
	SimShips.set_task(sim, ship, &"attack", best.id, best.pos)
	return true


## Chases and shoots for `left` seconds. False if there is nothing to attack any more.
static func fight(sim: GalaxySim, ship: ShipState, left: float) -> bool:
	var target := target_of(sim, ship)
	if target == null:
		return false
	if wants_out(ship):
		run_away(sim, ship)
		return true
	ship.task.pos = target.pos
	var way := target.pos - ship.pos
	var distance := way.length()
	if distance > WEAPON_RANGE:
		if target.task.kind == &"flee" and (ship.orders.is_empty() or ship.orders[0].type != &"attack") and GameData.is_combat_ship(target.ship_class):
			ship.next_scan = ship.clock + 20.0  # driven off, that will do
			return false
		var hit_lately := ship.clock - ship.attacked_at < SimShips.HIT_SLOWS_FOR
		var speed := float(ship.def().travel_speed) if distance > 6000.0 and not hit_lately else SimShips.CHASE_SPEED
		var step := minf(speed * left, distance - WEAPON_RANGE * 0.8)
		ship.pos += way * (step / distance)
		ship.vel = way * (speed / distance)
		ship.clock += maxf(step / speed, 0.01)
		return true
	ship.vel = target.vel
	ship.clock = sim.time
	if target.in_world:
		return true  # a real ship can only be hurt by real shots
	var damage := float(GameData.SHIP_WORK[ship.ship_class].dps) * (0.7 + 0.12 * ship.pilot_skill) * left \
		* sim.rng.randf_range(0.5, 1.3) * float(EVASION[target.def().size]) \
		* (WARSHIP_EVASION if GameData.is_combat_ship(target.ship_class) else 1.0)
	hit(sim, target, damage, ship)
	return true


static func hit(sim: GalaxySim, target: ShipState, damage: float, attacker: ShipState) -> void:
	var def := target.def()
	var absorbed := minf(damage, target.shield * float(def.shield))
	target.shield = maxf(target.shield - absorbed / float(def.shield), 0.0)
	target.hull -= (damage - absorbed) / float(def.hull)
	if target.hull <= 0.0:
		target.hull = 0.0
		sim.report_destroyed(target.id, attacker.id)
	else:
		attacked(sim, target, attacker)


## Reaction to being shot at, for ships of either kind.
static func attacked(sim: GalaxySim, ship: ShipState, attacker: ShipState) -> void:
	var fresh := sim.time - ship.attacked_at > 60.0 or ship.attacker_id != attacker.id
	ship.attacker_id = attacker.id
	ship.attacked_at = sim.time
	if not GameData.FACTIONS[ship.owner].has("pirate"):
		sim.sectors[ship.sector_id].alarm_time = sim.time
	if fresh and attacker.owner == GalaxySim.PLAYER and not sim.is_hostile(GalaxySim.PLAYER, ship.owner):
		SimFactions.change_reputation(sim, ship.owner, -0.02)
	if ship.owner == GalaxySim.PLAYER and fresh and ship.id != sim.player_ship_id:
		sim.message.emit(&"combat", "%s is under attack in %s" % [ship.name, sim.sectors[ship.sector_id].name])
	if ship.id == sim.player_ship_id or ship.docked_at >= 0 or ship.task.kind == &"flee" or attacker.owner == ship.owner:
		return
	if ship.in_world:
		ship.clock = maxf(ship.clock, sim.time)
	if not ship.orders.is_empty() and ship.orders[0].type == &"raid" and GameData.is_combat_ship(attacker.ship_class):
		ship.plan.lie_low = true  # raiders want freight, not a fair fight
		if ship.task.kind == &"gate":
			ship.wake = ship.clock
		else:
			run_away(sim, ship)
		return
	if GameData.is_combat_ship(ship.ship_class) and not wants_out(ship):
		if ship.task.kind != &"attack" and can_attack(ship, attacker):
			SimShips.set_task(sim, ship, &"attack", attacker.id, attacker.pos)
	elif ship.task.kind == &"dock" or (ship.task.kind == &"gate" and ship.pos.distance_squared_to(ship.task.pos) < 9.0e6):
		if not ship.task.has("landing"):
			ship.wake = ship.clock  # already heading for shelter, skip the rest of the run-up
	else:
		run_away(sim, ship)


## To the nearest friendly station, or a gate if there is none.
static func run_away(sim: GalaxySim, ship: ShipState) -> void:
	var station := SimShips.nearest_station(sim, ship)
	if station != null:
		SimShips.set_task(sim, ship, &"flee", station.id, station.pos)
		return
	var gates := sim.sectors[ship.sector_id].gates
	var best: Dictionary = {}
	for gate in gates:
		if best.is_empty() or ship.pos.distance_squared_to(gate.pos) < ship.pos.distance_squared_to(best.pos):
			best = gate
	SimShips.set_task(sim, ship, &"flee", -1, best.get("pos", Vector3.ZERO))
	if not best.is_empty():
		ship.task.gate = best.to


## Everything that follows from a loss. The ship is already out of the lists.
static func destroyed(sim: GalaxySim, ship: ShipState, killer: ShipState) -> void:
	sim.count_stat(&"ships_lost")
	sim.count_stat(StringName("lost_" + ship.def().role))
	var sector := sim.sectors[ship.sector_id]
	var pirate: bool = GameData.FACTIONS[ship.owner].has("pirate")
	if ship.owner != GalaxySim.PLAYER and not ship.duty.is_empty():
		sim.rebuilds.append({ship_class = ship.ship_class, owner = ship.owner, duty = ship.duty.duplicate(true), since = sim.time})
	if ship.owner == GalaxySim.PLAYER and ship.id != sim.player_ship_id:
		sim.message.emit(&"combat", "%s was destroyed in %s%s" % [ship.name, sector.name,
			" by " + killer.name if killer != null else ""])
	if killer != null:
		killer.kills += 1
		killer.pilot_skill = minf(killer.pilot_skill + 0.1, 5.0)
		_loot(sim, ship, killer)
		if killer.owner == GalaxySim.PLAYER and ship.owner != GalaxySim.PLAYER:
			sim.count_stat(&"player_kills")
			if pirate and not GameData.FACTIONS[sector.owner].has("pirate"):
				var bounty := roundi(float(ship.def().price) * BOUNTY_SHARE)
				sim.add_credits(bounty, "Bounty for %s" % ship.name, &"bounties", killer.id)
				sim.message.emit(&"combat", "%s destroyed. Bounty: %d Cr" % [ship.name, bounty])
			SimFactions.judge_kill(sim, ship, sector)
	SimMissions.on_destroyed(sim, ship, killer)


## Part of the cargo changes hands, as far as it fits.
static func _loot(sim: GalaxySim, ship: ShipState, killer: ShipState) -> void:
	var found: Array[String] = []
	for ware: StringName in ship.cargo:
		var units := mini(int(int(ship.cargo[ware]) * 0.5), int(killer.cargo_free() / float(GameData.WARES[ware].volume)))
		if units > 0:
			killer.cargo[ware] = int(killer.cargo.get(ware, 0)) + units
			found.append("%d %s" % [units, GameData.ware_name(ware)])
	if killer.id == sim.player_ship_id and not found.is_empty():
		sim.message.emit(&"combat", "Salvaged " + ", ".join(found))
