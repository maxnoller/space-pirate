class_name EngineGlows
extends Node3D
## Engines of every computer-flown ship in two draw calls: a glow and a flame per nozzle.
## Ships too far away for a body show as a small light, so a busy sector looks busy.

const MAX_GLOWS := 420
const MAX_FLAMES := 160
const FLAME_RANGE := 5000.0
const BEACON_RANGE := 7000.0
const TINTS := {
	&"player": Color(0.35, 0.75, 1.0), &"red_wake": Color(1.0, 0.32, 0.14),
	&"free_haulers": Color(0.45, 1.0, 0.7), &"meridian": Color(1.0, 0.75, 0.4),
}
const DEFAULT_TINT := Color(0.5, 0.7, 1.0)

var view: SectorView

var _glow_material: ShaderMaterial
var _flame_material: ShaderMaterial
var _glows: MultiMesh
var _flames: MultiMesh
var _drawn := 0
var _time := 0.0
## Smoothed positions of ships the simulation moves in steps: ship id -> Vector3.
var _smooth: Dictionary[int, Vector3] = {}


func _ready() -> void:
	process_priority = 10  # after the camera
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = CombatEffects.GLOW_SHADER
	_flame_material = ShaderMaterial.new()
	_flame_material.shader = CombatEffects.STREAK_SHADER
	_glows = CombatEffects.make_batch(self, "Glows", _glow_material, MAX_GLOWS)
	_flames = CombatEffects.make_batch(self, "Flames", _flame_material, MAX_FLAMES)


func get_batch_materials() -> Array[Material]:
	return [_glow_material, _flame_material]


func _process(delta: float) -> void:
	_drawn = 0
	var flames := 0
	var cam := get_viewport().get_camera_3d()
	if view.sector == null or cam == null:
		_glows.visible_instance_count = 0
		_flames.visible_instance_count = 0
		return
	var eye := cam.global_position
	for id in view.bodies:
		var ship := view.bodies[id]
		var hull := ShipHull.of(ship.ship_class)
		var xf := ship.get_global_transform_interpolated()
		var distance := xf.origin.distance_to(eye)
		var tint: Color = TINTS.get(ship.faction, DEFAULT_TINT)
		var travelling := ship.travel_state == ShipController.Travel.ACTIVE
		var power := 2.4 if travelling else maxf(minf(ship.main_engine_output, 2.2), ship.throttle * 0.55)
		if distance > 1800.0:
			# One light for all nozzles; never smaller than a pixel or two.
			_glow(xf * Vector3(0.0, 0.0, hull.bounds.end.z), tint * (0.9 + 0.6 * power), maxf(hull.nozzle_radii[0] * (3.2 + 1.8 * power), distance * 0.0042))
		else:
			for i in hull.nozzles.size():
				_glow(xf * hull.nozzles[i], tint * (0.22 + 0.8 * power), hull.nozzle_radii[i] * (2.0 + 1.1 * power))
		if distance < FLAME_RANGE and power > 0.08 and flames + hull.nozzles.size() <= MAX_FLAMES:
			for i in hull.nozzles.size():
				var length := hull.nozzle_radii[i] * (3.0 + 9.0 * power) * (12.0 if travelling else 1.0)
				var axis := xf.basis.z * length * randf_range(0.93, 1.07)
				_flames.set_instance_transform(flames, CombatEffects.streak_transform(
					xf * hull.nozzles[i] + axis * 0.42, axis, hull.nozzle_radii[i] * (1.5 + 0.3 * power)))
				_flames.set_instance_color(flames, Color(tint * (0.6 + 1.1 * power), 1.0))
				flames += 1
	_far_lights(eye, delta)
	_time += delta
	for station in view.stations:
		_blink(station.beacons, station.beacon_colors, eye)
	for gate in view.gates:
		_blink(gate.beacons, gate.beacon_colors, eye)
	_glows.visible_instance_count = _drawn
	_flames.visible_instance_count = flames


## Signal lamps of stations and gates: red and amber ones blink, the others burn steadily.
func _blink(lamps: Array[Node3D], colors: PackedColorArray, eye: Vector3) -> void:
	for i in lamps.size():
		var pos := lamps[i].global_position
		var distance := pos.distance_to(eye)
		if distance > BEACON_RANGE:
			return
		var color := colors[i]
		var level := 1.0
		if color.r > color.b * 2.0:
			level = smoothstep(0.75, 1.0, sin(_time * 2.6 + i * 0.35)) * 2.2
		if level > 0.02:
			_glow(pos, color * level, maxf(2.2, distance * 0.003))


func _far_lights(eye: Vector3, delta: float) -> void:
	for state in view.contacts:
		if state.in_world:
			_smooth.erase(state.id)
			continue
		var pos := get_contact_position(state)
		pos += state.vel * delta
		pos = pos.lerp(state.pos, 1.0 - exp(-3.0 * delta)) if pos.distance_to(state.pos) < 6000.0 else state.pos
		_smooth[state.id] = pos
		var distance := pos.distance_to(eye)
		var tint: Color = TINTS.get(state.owner, DEFAULT_TINT)
		_glow(pos, tint * 1.3, distance * 0.0042)


## Where a ship without a body is drawn.
func get_contact_position(state: ShipState) -> Vector3:
	return _smooth.get(state.id, state.pos)


func _glow(pos: Vector3, color: Color, size: float) -> void:
	if _drawn >= MAX_GLOWS:
		return
	_glows.set_instance_transform(_drawn, Transform3D(Basis.from_scale(Vector3.ONE * size), pos))
	_glows.set_instance_color(_drawn, Color(color, 1.0))
	_drawn += 1
