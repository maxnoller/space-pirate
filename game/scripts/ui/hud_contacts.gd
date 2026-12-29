class_name HudContacts
extends Control
## Markers for what is out there: stations, gates, ships, the waypoint and the docking approach,
## with arrows at the screen edge for the few things worth turning round for.
##
## To stay readable, names are only written for stations, gates, enemies and whatever is near the
## crosshair, and never on top of each other. The list is rebuilt a few times per second; the
## markers follow every frame.

enum Kind { STATION, GATE, SHIP, WAYPOINT, SPOT }

const REFRESH := 0.2
const MAX_CONTACTS := 72
const SHIP_RANGE := 14000.0
const HOSTILE_LABEL_RANGE := 5000.0
const EDGE_MARGIN := 46.0


class Contact:
	var kind := Kind.SHIP
	var label := ""
	var detail := ""
	var color := Color.WHITE
	var pos := Vector3.ZERO
	var body: Node3D
	var state: ShipState
	var priority := 0
	var edge := false
	var always_named := false
	var hide_within := 0.0


var session: PlayerSession
var view: SectorView
var tracker: TargetTracker
## Size of the instruments, 1 = designed size (gameplay/hud_scale).
var scale_factor := 1.0

var _pool: Array[Contact] = []
var _count := 0
var _wait := 0.0
var _taken: Array[Rect2] = []
var _hurt_angle := 0.0
var _hurt_time := 0.0
var _hurt_shield := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 19
	for i in MAX_CONTACTS:
		_pool.append(Contact.new())


## Shows where a hit came from, as an arc around the crosshair.
func notify_hurt(from: Vector3, on_shield: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or session.ship == null or from.distance_to(session.ship.global_position) < 5.0:
		return  # a collision has no direction to warn about
	var local := cam.global_transform.affine_inverse() * from
	_hurt_angle = atan2(-local.y, local.x)
	_hurt_shield = on_shield
	_hurt_time = 0.8


func _process(delta: float) -> void:
	_hurt_time -= delta
	_wait -= delta
	if _wait <= 0.0:
		_wait = REFRESH
		_refresh()
	queue_redraw()


# --- List ------------------------------------------------------------------------------------

func _refresh() -> void:
	_count = 0
	if session == null or view.sector == null or session.ship == null:
		return
	var eye := session.ship.global_position
	var point := session.nav_point()
	if not point.is_empty():
		var c := _next(Kind.WAYPOINT, point.label, HudOverlay.COLOR_PLASMA, point.pos, 100, eye)
		c.edge = true
		c.always_named = true
	var goal := session.mission_point()
	if not goal.is_empty() and (point.is_empty() or point.pos.distance_to(goal.pos) > 50.0):
		var c := _next(Kind.WAYPOINT, goal.label, HudOverlay.COLOR_GOOD, goal.pos, 90, eye)
		c.edge = true
		c.always_named = true
	for station in view.stations:
		var c := _next(Kind.STATION, station.station.name, _faction_color(station.station.owner), station.global_position, 60, eye)
		c.always_named = true
		c.hide_within = station.radius * 1.6
	for gate in view.gates:
		var c := _next(Kind.GATE, "Gate: " + gate.sector_name, Color(0.55, 0.75, 1.0), gate.global_position, 50, eye)
		c.always_named = true
		c.hide_within = 400.0
	if view.is_home() and eye.distance_to(SectorView.TRAINING_SPOT) > 400.0:
		_next(Kind.SPOT, "Training Range", HudOverlay.COLOR_NEUTRAL, SectorView.TRAINING_SPOT, 20, eye)
	for state in view.contacts:
		if _count >= MAX_CONTACTS:
			break
		var body: ShipController = view.bodies.get(state.id)
		var pos := body.global_position if body != null else view.glows.get_contact_position(state)
		var distance := pos.distance_to(eye)
		if distance > SHIP_RANGE:
			continue
		var relation := body.relation if body != null else view.relation_to_player(state.owner)
		var hostile := relation == ShipController.Relation.HOSTILE
		var color := HudOverlay.COLOR_HOSTILE if hostile \
			else HudOverlay.COLOR_MAIN if relation == ShipController.Relation.OWN else _faction_color(state.owner)
		var c := _next(Kind.SHIP, state.name, color, pos, 80 if hostile else 30, eye)
		c.body = body
		c.state = state
		c.always_named = hostile and distance < HOSTILE_LABEL_RANGE
		c.edge = hostile and distance < 3500.0


func _next(kind: Kind, label: String, color: Color, pos: Vector3, priority: int, eye: Vector3) -> Contact:
	var c := _pool[mini(_count, MAX_CONTACTS - 1)]
	_count = mini(_count + 1, MAX_CONTACTS)
	c.kind = kind
	c.label = label
	c.color = color
	c.pos = pos
	c.priority = priority
	c.body = null
	c.state = null
	c.edge = false
	c.always_named = false
	c.hide_within = 0.0
	c.detail = Units.distance(pos.distance_to(eye))
	return c


static func _faction_color(faction: StringName) -> Color:
	return GameData.FACTIONS[faction].color if GameData.FACTIONS.has(faction) else HudOverlay.COLOR_NEUTRAL


# --- Drawing -----------------------------------------------------------------------------------

func _draw() -> void:
	if session == null or session.ship == null or view.sector == null or session.is_dead or session.is_jumping \
			or session.dock_state == PlayerSession.Dock.DOCKED or session.dock_state == PlayerSession.Dock.CAPTURE:
		return
	var cam := get_viewport().get_camera_3d()
	var vp := get_viewport_rect().size
	if cam == null or vp.y < 120.0:
		return
	var ui := vp.y / 1080.0 * scale_factor
	var font := ThemeDB.fallback_font
	var center := vp * 0.5
	_taken.clear()
	# The middle belongs to the crosshair and the gauges.
	_taken.append(Rect2(center - Vector2(60, 60) * ui, Vector2(120, 120) * ui))
	_draw_docking(cam, ui, font)
	_draw_hurt(center, ui)
	var target := tracker.target if tracker != null and is_instance_valid(tracker.target) else null
	for i in _count:
		var c := _pool[i]
		var pos := c.pos
		if c.kind == Kind.SHIP:
			if is_instance_valid(c.body) and c.body.is_inside_tree():
				pos = c.body.get_global_transform_interpolated().origin
			elif c.state != null:
				pos = view.glows.get_contact_position(c.state)
		var behind := cam.is_position_behind(pos)
		var p := cam.unproject_position(pos)
		var on_screen := not behind and p.x > 12.0 and p.y > 12.0 and p.x < vp.x - 12.0 and p.y < vp.y - 12.0
		if not on_screen:
			if c.edge or c.body != null and c.body == target:
				_draw_edge(cam, pos, center, vp, c, ui, font)
			continue
		if c.body != null and c.body == target:
			continue  # has its own bracket
		if c.hide_within > 0.0 and cam.global_position.distance_to(pos) < c.hide_within:
			continue
		var off := p.distance_to(center) / vp.y
		var strength := lerpf(1.0, 0.72, smoothstep(0.08, 0.5, off))
		if c.kind == Kind.WAYPOINT:
			strength = 1.0
		_draw_icon(c, p, ui, strength)
		if c.always_named or off < 0.075:
			_draw_label(c, p, ui, font, strength)


func _draw_icon(c: Contact, p: Vector2, ui: float, strength: float) -> void:
	var w := maxf(1.4 * ui, 1.0)
	var col := Color(c.color, 0.9 * strength)
	match c.kind:
		Kind.STATION:
			var r := 6.5 * ui
			draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col, false, w)
			draw_circle(p, 1.8 * ui, col)
		Kind.GATE:
			draw_arc(p, 8.0 * ui, 0.0, TAU, 20, col, w * 1.3, true)
			draw_arc(p, 4.0 * ui, 0.0, TAU, 14, Color(col, col.a * 0.5), w, true)
		Kind.WAYPOINT:
			_diamond(p, 11.0 * ui, col, w * 1.5)
			_diamond(p, 4.0 * ui, col, w)
		Kind.SPOT:
			draw_arc(p, 5.0 * ui, 0.0, TAU, 14, Color(col, col.a * 0.6), w, true)
		Kind.SHIP:
			var hostile := c.priority >= 80
			var r := (5.5 if hostile else 4.0) * ui
			draw_line(p + Vector2(-r, r * 0.8), p + Vector2(0, -r), col, w * (1.5 if hostile else 1.1), true)
			draw_line(p + Vector2(0, -r), p + Vector2(r, r * 0.8), col, w * (1.5 if hostile else 1.1), true)


func _diamond(p: Vector2, r: float, col: Color, w: float) -> void:
	for i in 4:
		draw_line(p + Vector2.from_angle(i * PI * 0.5) * r, p + Vector2.from_angle((i + 1) * PI * 0.5) * r, col, w, true)


func _draw_label(c: Contact, p: Vector2, ui: float, font: Font, strength: float) -> void:
	var size := int(14 * ui)
	var at := p + Vector2(15.0, -1.0) * ui
	var box := Rect2(at - Vector2(0, 14.0) * ui, Vector2(font.get_string_size(c.label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, 32.0 * ui))
	if box.end.x > get_viewport_rect().size.x - 8.0:
		at.x = p.x - 15.0 * ui - box.size.x
		box.position.x = at.x
	for other in _taken:
		if box.intersects(other):
			return
	_taken.append(box)
	var second := at + Vector2(0, 15.0) * ui
	draw_string_outline(font, at, c.label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, HudOverlay.COLOR_SHADOW)
	draw_string(font, at, c.label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(c.color, strength))
	draw_string_outline(font, second, c.detail, HORIZONTAL_ALIGNMENT_LEFT, -1, size - 1, 4, HudOverlay.COLOR_SHADOW)
	draw_string(font, second, c.detail, HORIZONTAL_ALIGNMENT_LEFT, -1, size - 1, Color(c.color, strength * 0.8))


## Arrow on an ellipse around the middle, pointing to something out of view.
func _draw_edge(cam: Camera3D, pos: Vector3, center: Vector2, vp: Vector2, c: Contact, ui: float, font: Font) -> void:
	var local := cam.global_transform.affine_inverse() * pos
	var dir := Vector2(local.x, -local.y)
	dir = dir.normalized() if dir.length() > 0.001 else Vector2.DOWN
	var p := center + dir * (vp * 0.5 - Vector2.ONE * EDGE_MARGIN * ui) * 0.86
	var side := dir.orthogonal()
	var w := maxf(2.0 * ui, 1.0)
	var r := 9.0 * ui
	draw_line(p + side * r - dir * r, p + dir * r * 0.4, c.color, w, true)
	draw_line(p - side * r - dir * r, p + dir * r * 0.4, c.color, w, true)
	if c.kind == Kind.WAYPOINT:
		var at := p - dir * 26.0 * ui
		draw_string_outline(font, at - Vector2(100, -4) * ui, c.detail, HORIZONTAL_ALIGNMENT_CENTER, 200 * ui, int(13 * ui), 3, HudOverlay.COLOR_SHADOW)
		draw_string(font, at - Vector2(100, -4) * ui, c.detail, HORIZONTAL_ALIGNMENT_CENTER, 200 * ui, int(13 * ui), c.color)


## Rings along the approach line, and what to do next.
func _draw_docking(cam: Camera3D, ui: float, font: Font) -> void:
	if session.dock_state != PlayerSession.Dock.GRANTED or not is_instance_valid(session.dock_station):
		return
	var station := session.dock_station
	var out := -station.docks[session.dock_index].basis.z
	var target := session.get_dock_target()
	var ship := session.ship
	var offset := ship.global_position - target
	var distance := offset.length()
	var vp := get_viewport_rect().size
	var focal := vp.y * 0.5 / tan(deg_to_rad(cam.fov * 0.5))
	for i in 7:
		var at := target + out * (i * 45.0)
		if cam.is_position_behind(at):
			continue
		var depth := cam.global_position.distance_to(at)
		if depth < 14.0:
			continue
		var r := 13.0 * focal / depth
		if r > vp.y * 0.4 or r < 1.5:
			continue
		var col := HudOverlay.COLOR_GOOD if i == 0 else HudOverlay.COLOR_MAIN
		draw_arc(cam.unproject_position(at), r, 0.0, TAU, 40, Color(col, 0.85 if i == 0 else 0.42 - i * 0.03), maxf(1.6 * ui, 1.0), true)
	var closing := maxf(-ship.linear_velocity.dot(offset / maxf(distance, 0.01)), 0.0)
	var limit := PlayerSession.CAPTURE_SPEED if distance < 250.0 else INF
	var too_fast := closing > limit and session.autopilot == null
	var line := "PORT %s   %s" % [session.dock_station.dock_names[session.dock_index], Units.distance(distance)]
	var hint := "SLOW DOWN: MAX " + Units.speed(PlayerSession.CAPTURE_SPEED).to_upper() if too_fast \
		else "AUTO DOCK ON" if session.autopilot != null else GameInput.action_text(GameInput.DOCK).to_upper() + "  AUTO DOCK     FLY INTO THE GREEN RING"
	var pos := Vector2(vp.x * 0.5, vp.y * 0.76)
	_centered(font, pos, line, int(20 * ui), HudOverlay.COLOR_GOOD)
	_centered(font, pos + Vector2(0, 22 * ui), hint, int(14 * ui), HudOverlay.COLOR_WARN if too_fast else HudOverlay.COLOR_MAIN)


func _draw_hurt(center: Vector2, ui: float) -> void:
	if _hurt_time <= 0.0:
		return
	var a := clampf(_hurt_time / 0.6, 0.0, 1.0)
	var col := Color(0.45, 0.72, 1.0, a) if _hurt_shield else Color(HudOverlay.COLOR_HOSTILE, a)
	draw_arc(center, 92.0 * ui, _hurt_angle - 0.32, _hurt_angle + 0.32, 18, col, 5.0 * ui, true)


func _centered(font: Font, pos: Vector2, text: String, size: int, color: Color) -> void:
	var p := pos - Vector2(300, 0)
	draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_CENTER, 600, size, maxi(size / 6, 2), HudOverlay.COLOR_SHADOW)
	draw_string(font, p, text, HORIZONTAL_ALIGNMENT_CENTER, 600, size, color)
