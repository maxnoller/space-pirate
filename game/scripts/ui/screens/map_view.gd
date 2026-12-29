class_name MapView
extends Control
## The drawn map: one continuous plane from the whole galaxy down to a single sector. Sectors are
## discs at their galaxy position with their inside drawn to scale, so zooming needs no mode switch.
##
## Everything is drawn by two layers instead of nodes: `_static` (sectors, gates, stations, labels)
## repaints when the camera moves or data is refreshed, `_live` (ships, routes, cursor) every frame. All
## ships go to the renderer as one triangle list.
##
## Coordinates: a "map point" is galaxy space with y down. Sector space maps x to x and z to y.

signal picked(target: Dictionary)
signal ships_picked(ids: Array[int])
signal context_requested(target: Dictionary, sector_id: int, pos: Vector3, at: Vector2)
signal placed(sector_id: int, pos: Vector3)
## Player pressed Enter / double-clicked a target.
signal activated(target: Dictionary)

const PICK_RADIUS := 13.0
const DRAG_START := 5.0
## Sector radius on screen (px) from which details appear.
const LOD_ICONS := 110.0
const LOD_NAMES := 210.0
const LOD_SHIP_NAMES := 900.0

var sim: GalaxySim
## {kind: &"ship" | &"station" | &"gate" | &"field" | &"sector", id: int, ...} or {}
var selection: Dictionary = {}
var selected_ships: Array[int] = []
var waypoint: Dictionary = {}
var filter_faction: StringName = &""
var filter_role: StringName = &""
var filter_ware: StringName = &""
var show_ships := true
var show_stations := true
var show_fields := true
## Station type being placed, &"" = not placing.
var placing: StringName = &""
## The place chosen so far while placing, {} or {sector_id, pos}.
var placed_at: Dictionary = {}

var center := Vector2.ZERO
var zoom := 100.0  # px per map unit
var draw_usec := 0  # cost of the last live repaint, for the performance test

var _goal_center := Vector2.ZERO
var _goal_zoom := 100.0
var _disc := 0.4  # sector radius in map units
var _bounds := Rect2()
var _static := Control.new()
var _live := Control.new()
var _known: Dictionary[int, bool] = {}
var _hover: Dictionary = {}
var _hover_stale := false
var _mouse := Vector2.ZERO
var _press_at := Vector2.INF
var _dragging := false
var _boxing := false
var _pad_cursor := false
var _routes: Array[Dictionary] = []  # {path, color}
var _routes_age := INF
var _taken: Array[Rect2] = []
## Where buttons lie on top of the map: no label goes there.
var keep_clear := Rect2()
var _ship_labels: Array[Rect2] = []
var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _blunt: Dictionary[StringName, bool] = {}


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	UiKit.expand(self)
	for layer: Control in [_static, _live]:
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
	_static.draw.connect(_draw_static)
	_live.draw.connect(_draw_live)
	resized.connect(_static.queue_redraw)
	mouse_exited.connect(func() -> void:
		_hover = {}
		_hover_stale = false)


func setup(galaxy: GalaxySim) -> void:
	if sim == galaxy:
		return
	sim = galaxy
	selection = {}
	selected_ships.clear()
	_known.clear()
	var nearest := INF
	var first := true
	for a: SectorState in sim.sectors.values():
		var p := _sector_point(a)
		_bounds = Rect2(p, Vector2.ZERO) if first else _bounds.expand(p)
		first = false
		for b: SectorState in sim.sectors.values():
			if a != b:
				nearest = minf(nearest, a.map_pos.distance_to(b.map_pos))
	_disc = nearest * 0.41 if nearest < INF else 0.4
	_bounds = _bounds.grow(_disc * 1.25)


# --- Coordinates -------------------------------------------------------------------------

static func _sector_point(sector: SectorState) -> Vector2:
	return Vector2(sector.map_pos.x, -sector.map_pos.y)


func map_point(sector_id: int, pos: Vector3) -> Vector2:
	var sector := sim.sectors[sector_id]
	return _sector_point(sector) + Vector2(pos.x, pos.z) * (_disc / sector.radius)


func to_screen(point: Vector2) -> Vector2:
	return (point - center) * zoom + size * 0.5


func to_map(at: Vector2) -> Vector2:
	return (at - size * 0.5) / zoom + center


func screen_pos(sector_id: int, pos: Vector3) -> Vector2:
	return to_screen(map_point(sector_id, pos))


## The place under a screen point: {sector_id, pos}, or {} between sectors.
func place_at(at: Vector2) -> Dictionary:
	var p := to_map(at)
	for sector: SectorState in sim.sectors.values():
		var offset := p - _sector_point(sector)
		if offset.length() <= _disc * 1.02:
			var local := offset * (sector.radius / _disc)
			return {sector_id = sector.id, pos = Vector3(local.x, 0.0, local.y)}
	return {}


func sector_radius_px() -> float:
	return _disc * zoom


# --- Camera ------------------------------------------------------------------------------

func min_zoom() -> float:
	return minf(size.x / _bounds.size.x, size.y / _bounds.size.y) * 0.92


func max_zoom() -> float:
	return size.y * 6.0 / _disc


func show_galaxy(instant := false) -> void:
	_fly_to(_bounds.get_center(), min_zoom(), instant)


func show_sector(sector_id: int, instant := false) -> void:
	# The title stands above the disc and needs its own room.
	_fly_to(_sector_point(sim.sectors[sector_id]), (size.y * 0.5 - 42.0) / _disc, instant)


func show_place(sector_id: int, pos: Vector3, instant := false) -> void:
	_fly_to(map_point(sector_id, pos), maxf(size.y * 0.9 / _disc, _goal_zoom), instant)


func _fly_to(point: Vector2, new_zoom: float, instant: bool) -> void:
	_goal_center = point
	_goal_zoom = clampf(new_zoom, min_zoom() * 0.8, max_zoom())
	if instant:
		center = _goal_center
		zoom = _goal_zoom
	_static.queue_redraw()


## Zooms so that the point under `at` stays where it is.
func zoom_at(at: Vector2, factor: float) -> void:
	var anchor := (at - size * 0.5) / _goal_zoom + _goal_center
	_goal_zoom = clampf(_goal_zoom * factor, min_zoom() * 0.8, max_zoom())
	_goal_center = anchor - (at - size * 0.5) / _goal_zoom
	_clamp_center()


func pan(pixels: Vector2) -> void:
	_goal_center -= pixels / _goal_zoom
	_clamp_center()


func _clamp_center() -> void:
	_goal_center = _goal_center.clamp(_bounds.position, _bounds.end)


func _process(delta: float) -> void:
	if sim == null or not is_visible_in_tree():
		return
	_poll_pad(delta)
	if _hover_stale and not _dragging:
		_hover_stale = false
		_hover = target_at(_mouse)
	if not center.is_equal_approx(_goal_center) or not is_equal_approx(zoom, _goal_zoom):
		var k := 1.0 - exp(-14.0 * delta)
		# Zoom moves on a log scale and drags the centre along, so the anchor under the cursor stays put.
		var before := zoom
		zoom = exp(lerpf(log(zoom), log(_goal_zoom), k))
		if absf(zoom / _goal_zoom - 1.0) < 0.001:
			zoom = _goal_zoom
		var share := (1.0 / before - 1.0 / zoom) / (1.0 / before - 1.0 / _goal_zoom) if absf(_goal_zoom / before - 1.0) > 0.001 else k
		center = center.lerp(_goal_center, clampf(share, 0.0, 1.0))
		if center.distance_to(_goal_center) * zoom < 0.2:
			center = _goal_center
		_static.queue_redraw()
	_routes_age += delta
	if _routes_age > 0.3:
		_update_routes()
	_live.queue_redraw()


## Data changed (stock, owners, filters): repaint what is not drawn every frame anyway.
func refresh() -> void:
	for sector: SectorState in sim.sectors.values():
		_known[sector.id] = SimAdapter.sector_known(sector)
	_static.queue_redraw()
	_routes_age = INF


# --- Picking -----------------------------------------------------------------------------

func ship_visible(ship: ShipState) -> bool:
	if ship.owner == &"player" and (ship.id == sim.player_ship_id or ship.id in selected_ships):
		return true
	return show_ships and (_known.get(ship.sector_id, true) or ship.owner == &"player") and (filter_faction == &"" or ship.owner == filter_faction) \
		and (filter_role == &"" or ship.def().role == filter_role)


func station_visible(station: StationState) -> bool:
	return show_stations and (_known.get(station.sector_id, true) or station.owner == &"player")


## Stations that do not match the filters stay as faint landmarks.
func station_matches(station: StationState) -> bool:
	return (filter_faction == &"" or station.owner == filter_faction) and (filter_ware == &"" or station.trades(filter_ware))


func target_at(at: Vector2) -> Dictionary:
	var best := {}
	var point := to_map(at)
	var icons := sector_radius_px() > LOD_ICONS * 0.5
	var reach := PICK_RADIUS / zoom
	for sector: SectorState in sim.sectors.values():
		var offset := point - _sector_point(sector)
		if offset.length() > _disc * 1.1 + reach:
			continue
		if icons:
			# Compared in sector space, so a ship costs one subtraction and not a projection.
			var metres := sector.radius / _disc
			var x := offset.x * metres
			var y := offset.y * metres
			var px := zoom / metres
			var best_d := PICK_RADIUS
			for ship: ShipState in sim.ships.values():
				if ship.sector_id != sector.id or ship.docked_at >= 0:
					continue
				var d := Vector2(ship.pos.x - x, ship.pos.z - y).length() * px
				if d > PICK_RADIUS + 4.0 or not ship_visible(ship):
					continue
				# Small and moving things win over the big ones below them; own ships over all.
				d -= 4.0 if ship.owner == &"player" else 1.0
				if d < best_d:
					best_d = d
					best = {kind = &"ship", id = ship.id}
			for station: StationState in sim.stations.values():
				if station.sector_id == sector.id:
					var d := Vector2(station.pos.x - x, station.pos.z - y).length() * px
					if d < best_d and station_visible(station):
						best_d = d
						best = {kind = &"station", id = station.id}
			if not best.is_empty():
				return best
			for gate in sector.gates:
				if Vector2(gate.pos.x - x, gate.pos.z - y).length() * px < PICK_RADIUS:
					return {kind = &"gate", id = sector.id, to = gate.to}
			if show_fields and _known.get(sector.id, true):
				for i in sector.resources.size():
					if Vector2(sector.resources[i].pos.x - x, sector.resources[i].pos.z - y).length() * px < 16.0:
						return {kind = &"field", id = sector.id, index = i}
		if offset.length() <= _disc * 1.02:
			best = {kind = &"sector", id = sector.id}
	return best


## Sector and position of any target, {} if it is gone.
func place_of(target: Dictionary) -> Dictionary:
	match target.get("kind", &""):
		&"ship":
			if sim.ships.has(target.id):
				return {sector_id = sim.ships[target.id].sector_id, pos = sim.ships[target.id].pos}
		&"station":
			if sim.stations.has(target.id):
				return {sector_id = sim.stations[target.id].sector_id, pos = sim.stations[target.id].pos}
		&"gate":
			return {sector_id = target.id, pos = sim.sectors[target.id].gate_to(target.to).get("pos", Vector3.ZERO)}
		&"field":
			return {sector_id = target.id, pos = sim.sectors[target.id].resources[target.index].pos}
		&"sector":
			return {sector_id = target.id, pos = Vector3.ZERO}
	return {}


## Selects like a click. Own ships become the ones that receive orders.
func pick(target: Dictionary, add := false) -> void:
	var own: bool = target.get("kind", &"") == &"ship" and sim.ships.has(target.id) and sim.ships[target.id].owner == &"player"
	if add and own:
		if target.id in selected_ships:
			selected_ships.erase(target.id)
		else:
			selected_ships.append(target.id)
	else:
		selected_ships.clear()
		if own:
			selected_ships.append(target.id)
	selection = target
	_routes_age = INF
	_static.queue_redraw()
	picked.emit(target)


# --- Input ---------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventMouseMotion:
		_mouse = event.position
		_pad_cursor = false
		var moved := _press_at.is_finite() and _press_at.distance_to(_mouse) > DRAG_START
		if moved and not _boxing and (event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_MIDDLE)):
			_dragging = true
			pan(event.relative)
			center = _goal_center
			zoom = _goal_zoom
			_static.queue_redraw()
		_hover_stale = true  # looked up once per frame; a fast mouse sends many of these
	elif event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventPanGesture:
		pan(-event.delta * 20.0)
	elif event is InputEventMagnifyGesture:
		zoom_at(event.position, event.factor)
	elif event is InputEventKey and event.pressed:
		_key(event)
	elif event is InputEventJoypadButton and event.pressed:
		_pad_cursor = true
		if event.button_index == JOY_BUTTON_A:
			_primary(size * 0.5, false)
			accept_event()
		elif event.button_index == JOY_BUTTON_X:
			_secondary(size * 0.5)
			accept_event()


func _mouse_button(event: InputEventMouseButton) -> void:
	_mouse = event.position
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				zoom_at(_mouse, 1.22 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.22)
			accept_event()
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
			accept_event()
			if event.pressed:
				grab_focus(true)
				_press_at = _mouse
				_dragging = false
				_boxing = event.shift_pressed and event.button_index == MOUSE_BUTTON_LEFT
				if event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
					_press_at = Vector2.INF
					_activate(target_at(_mouse))
			elif _press_at.is_finite():
				if _boxing and _press_at.distance_to(_mouse) > DRAG_START:
					_pick_box(Rect2(_press_at, _mouse - _press_at).abs())
				elif not _dragging and event.button_index == MOUSE_BUTTON_LEFT:
					_primary(_mouse, event.shift_pressed)
				_press_at = Vector2.INF
				_dragging = false
				_boxing = false
		MOUSE_BUTTON_RIGHT:
			accept_event()
			if event.pressed:
				grab_focus(true)
				_secondary(_mouse)


func _primary(at: Vector2, add: bool) -> void:
	if placing != &"":
		var place := place_at(at)
		if not place.is_empty():
			placed.emit(place.sector_id, place.pos)
		return
	pick(target_at(at), add)


func _secondary(at: Vector2) -> void:
	var place := place_at(at)
	var target := target_at(at)
	if target.is_empty() and place.is_empty():
		return
	context_requested.emit(target, place.get("sector_id", target.get("id", -1)), place.get("pos", Vector3.ZERO),
		get_screen_position() + at)


func _activate(target: Dictionary) -> void:
	if target.is_empty():
		return
	pick(target)
	if target.kind == &"sector":
		show_sector(target.id)
	else:
		var place := place_of(target)
		show_place(place.sector_id, place.pos)
	activated.emit(target)


func _pick_box(rect: Rect2) -> void:
	selected_ships.clear()
	for ship: ShipState in sim.ships.values():
		if ship.owner == &"player" and ship.id != sim.player_ship_id and rect.has_point(screen_pos(ship.sector_id, ship.pos)):
			selected_ships.append(ship.id)
	selection = {kind = &"ship", id = selected_ships[0]} if not selected_ships.is_empty() else {}
	_routes_age = INF
	ships_picked.emit(selected_ships)
	picked.emit(selection)


func _key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_PLUS, KEY_KP_ADD, KEY_EQUAL:
			zoom_at(size * 0.5, 1.25)
		KEY_MINUS, KEY_KP_SUBTRACT:
			zoom_at(size * 0.5, 0.8)
		KEY_HOME:
			var ship := sim.player_ship()
			if ship != null:
				show_place(ship.sector_id, ship.pos)
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			_pad_cursor = true
			pan(-Vector2(int(event.keycode == KEY_RIGHT) - int(event.keycode == KEY_LEFT),
				int(event.keycode == KEY_DOWN) - int(event.keycode == KEY_UP)) * 60.0)
			_hover = target_at(size * 0.5)
		KEY_ENTER, KEY_KP_ENTER:
			_primary(size * 0.5 if _pad_cursor else _mouse, false)
		KEY_MENU:
			_secondary(size * 0.5 if _pad_cursor else _mouse)
		_:
			return
	accept_event()


## Sticks and triggers are levels, not events. They steer the crosshair in the middle of the map.
func _poll_pad(delta: float) -> void:
	if not has_focus() or Input.get_connected_joypads().is_empty():
		return
	var pad: int = Input.get_connected_joypads()[0]
	var stick := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.2:
		_pad_cursor = true
		pan(-stick * 900.0 * delta)
		_hover = target_at(size * 0.5)
	var lever := Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
	if absf(lever) > 0.1:
		zoom_at(size * 0.5, exp(lever * 2.0 * delta))


# --- Static layer ----------------------------------------------------------------------------

func _draw_static() -> void:
	if sim == null:
		return
	_taken.clear()
	_taken.append(keep_clear)
	var r := sector_radius_px()
	var view := Rect2(Vector2.ZERO, size).grow(r)
	for sector: SectorState in sim.sectors.values():
		for gate in sector.gates:
			if gate.to > sector.id and sim.sectors.has(gate.to):
				var a := screen_pos(sector.id, gate.pos)
				var b := screen_pos(gate.to, sim.sectors[gate.to].gate_to(sector.id).get("pos", Vector3.ZERO))
				_static.draw_line(a, b, UiTheme.LINE_STRONG if _is_selected_gate(sector.id, gate.to) else UiTheme.LINE, 1.0, true)
	for sector: SectorState in sim.sectors.values():
		var c := to_screen(_sector_point(sector))
		if view.has_point(c):
			_draw_sector(sector, c, r)
	if show_stations and r > LOD_ICONS * 0.35:
		_draw_stations(r)
	if r < LOD_NAMES * 2.2:
		for sector: SectorState in sim.sectors.values():
			var c := to_screen(_sector_point(sector))
			if view.has_point(c):
				_draw_sector_title(sector, c, r)


func _is_selected_gate(a: int, b: int) -> bool:
	return selection.get("kind", &"") == &"gate" and selection.id in [a, b] and selection.to in [a, b]


func _draw_sector(sector: SectorState, c: Vector2, r: float) -> void:
	var color := SimAdapter.faction_color(sector.owner)
	var chosen: bool = selection.get("kind", &"") == &"sector" and selection.id == sector.id
	_static.draw_circle(c, r, Color(color, 0.055 if r < size.y else 0.025), true, -1.0, true)
	_static.draw_arc(c, r, 0.0, TAU, clampi(int(r * 0.6), 48, 256), Color(color, 0.95 if chosen else 0.42), 2.0 if chosen else 1.0, true)
	if r > LOD_NAMES:
		# Range rings every 10 km give a feeling for distances.
		for ring in range(1, int(sector.radius / 10000.0) + 1):
			var rr := r * ring * 10000.0 / sector.radius
			if rr < r * 0.99:
				_static.draw_arc(c, rr, 0.0, TAU, 96, ScreenTheme.HAIRLINE, 1.0, true)
			_text(c + Vector2(4, -rr + 14), "%d km" % (ring * 10), Color(UiTheme.TEXT_DIM, 0.55), ScreenTheme.FONT_SMALL - 1)
		_static.draw_line(c - Vector2(6, 0), c + Vector2(6, 0), ScreenTheme.HAIRLINE)
		_static.draw_line(c - Vector2(0, 6), c + Vector2(0, 6), ScreenTheme.HAIRLINE)
	if show_fields and _known.get(sector.id, true):
		for i in sector.resources.size():
			_draw_field(sector, i, r)
	if r > LOD_ICONS * 0.35:
		for gate in sector.gates:
			var p := screen_pos(sector.id, gate.pos)
			var g := clampf(r * 0.02, 3.0, 7.0)
			var lit := _is_selected_gate(sector.id, gate.to)
			_static.draw_circle(p, g + 2.0, UiTheme.BG)
			_static.draw_arc(p, g, 0.0, TAU, 20, Color.WHITE if lit else UiTheme.TEXT_DIM, 2.0, true)
			if r > LOD_NAMES:
				_label(p, g + 5.0, "Gate to " + SimAdapter.sector_name(sim, gate.to), UiTheme.TEXT_DIM, false)


func _draw_field(sector: SectorState, index: int, r: float) -> void:
	var field := sector.resources[index]
	var p := screen_pos(sector.id, field.pos)
	var fr := maxf(float(field.radius) / sector.radius * r, 5.0)
	var chosen: bool = selection.get("kind", &"") == &"field" and selection.id == sector.id and selection.index == index
	var color := UiTheme.TEXT if chosen or (filter_ware != &"" and filter_ware == field.ware) else UiTheme.TEXT_DIM
	var n := clampi(int(fr * 0.45), 8, 40)
	var dot := clampf(fr * 0.035, 0.8, 1.8)
	# Dotted rings read as "loose rocks" and stay apart from the solid lines of sectors and ranges.
	for ring: float in [1.0, 0.62]:
		for i in n:
			var angle := TAU * i / n + ring
			_static.draw_circle(p + Vector2.from_angle(angle) * fr * ring, dot, Color(color, 0.55 if ring == 1.0 else 0.35))
	if r > LOD_ICONS:
		_label(p, -4.0, GameData.ware_name(field.ware), Color(color, 0.85), false)


func _draw_stations(r: float) -> void:
	var s := clampf(r * 0.022, 2.2, 6.5)
	var ordered: Array[StationState] = []
	for station: StationState in sim.stations.values():
		if not station_visible(station):
			continue
		# Own and matching stations claim label space first.
		if station.owner == &"player" or (selection.get("kind", &"") == &"station" and selection.id == station.id):
			ordered.push_front(station)
		else:
			ordered.append(station)
	var view := Rect2(Vector2.ZERO, size).grow(20.0)
	for station in ordered:
		var p := screen_pos(station.sector_id, station.pos)
		if not view.has_point(p):
			continue
		var on := station_matches(station)
		var color := SimAdapter.faction_color(station.owner)
		draw_station_icon(_static, p, s, station, color if on else Color(color, 0.22))
		_taken.append(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0))
	if r < LOD_NAMES and filter_ware == &"":
		return
	for station in ordered:
		var p := screen_pos(station.sector_id, station.pos)
		if not view.has_point(p) or not station_matches(station):
			continue
		if filter_ware != &"":
			_label(p, s + 5.0, _price_tag(station) if r > LOD_ICONS else str(station.price(filter_ware)), UiTheme.TEXT, true)
		if r > LOD_NAMES:
			_label(p, s + 5.0, station.name, UiTheme.TEXT if station.owner == &"player" else Color(UiTheme.TEXT, 0.8), false)


func _price_tag(station: StationState) -> String:
	var verb := "Sells" if station.sells(filter_ware) else "Buys"
	if station.sells(filter_ware) and station.buys(filter_ware):
		verb = "Trades"
	return "%s at %d" % [verb, station.price(filter_ware)]


## Shape tells the kind of station: diamond = trade, hexagon = ships, square = production.
static func draw_station_icon(on: CanvasItem, p: Vector2, s: float, station: StationState, color: Color) -> void:
	var sides := 4
	var turn := PI * 0.25
	var radius := s * 1.3
	if station.type == &"trade_hub":
		turn = 0.0
		radius = s * 1.6
	elif SimAdapter.is_shipyard(station):
		sides = 6
		radius = s * 1.35
	var shape := PackedVector2Array()
	for i in sides:
		shape.append(p + Vector2.from_angle(turn + TAU * i / sides) * radius)
	var halo := PackedVector2Array()
	for v in shape:
		halo.append(p + (v - p) * (1.0 + 2.0 / radius))
	on.draw_colored_polygon(halo, Color(0.016, 0.022, 0.03))
	on.draw_colored_polygon(shape, color)
	if s > 4.0 and SimAdapter.under_construction(station):
		on.draw_circle(p, s * 0.55, Color(0.016, 0.022, 0.03))


func _draw_sector_title(sector: SectorState, c: Vector2, r: float) -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT if r > 60.0 else ScreenTheme.FONT_SMALL
	var top := c.y - r - 20.0
	var w := font.get_string_size(sector.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_static.draw_string(font, Vector2(c.x - w * 0.5, top), sector.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)
	if r > 48.0:
		var sub := SimAdapter.security_name(sector.security) if _known.get(sector.id, true) else "Not visited yet"
		var sw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL).x
		_static.draw_string(font, Vector2(c.x - sw * 0.5, top + 15.0), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL,
			SimAdapter.security_color(sector.security) if sector.security < 0.4 else UiTheme.TEXT_DIM)


func _text(at: Vector2, content: String, color: Color, fs: int) -> void:
	_static.draw_string(get_theme_default_font(), at, content, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


## Text beside a point that gives way when another label is already there.
func _label(p: Vector2, gap: float, content: String, color: Color, important: bool) -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT_SMALL
	var extent := Vector2(font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, 15.0)
	var spots: Array[Vector2] = [p + Vector2(gap, -7.0), p + Vector2(gap, 8.0), p + Vector2(-gap - extent.x, -7.0), p + Vector2(-gap - extent.x, 8.0)]
	if gap < 0.0:
		spots = [p - Vector2(extent.x * 0.5, 7.0)]
	for spot in spots:
		var rect := Rect2(spot, extent)
		if not _taken.any(func(other: Rect2) -> bool: return other.intersects(rect)):
			_taken.append(rect)
			_static.draw_string(font, spot + Vector2(0, 12), content, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
			return
	if important:
		_static.draw_string(font, spots[0] + Vector2(0, 12), content, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


# --- Live layer --------------------------------------------------------------------------------

func _draw_live() -> void:
	if sim == null:
		return
	var start := Time.get_ticks_usec()
	for route in _routes:
		_draw_route(route)
	_draw_waypoint()
	_draw_ships()
	_draw_selection()
	_draw_player()
	if placing != &"":
		_draw_placing()
	elif _boxing and _press_at.is_finite():
		var rect := Rect2(_press_at, _mouse - _press_at).abs()
		_live.draw_rect(rect, Color(UiTheme.ACCENT, 0.08))
		_live.draw_rect(rect, UiTheme.ACCENT, false)
	else:
		_draw_hover()
	if _pad_cursor:
		var c := size * 0.5
		for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_live.draw_line(c + d * 6.0, c + d * 16.0, UiTheme.TEXT, 1.5, true)
	draw_usec = Time.get_ticks_usec() - start


func _draw_ships() -> void:
	var r := sector_radius_px()
	var s := clampf(r * 0.013, 1.6, 6.5)
	var detail := s > 2.6
	# At most two triangles per ship; the arrays keep their size between frames.
	var need := sim.ships.size() * 6
	if _points.size() < need or _points.size() > need * 2 + 600:
		_points.resize(need + 120)
		_colors.resize(need + 120)
	var half := size * 0.5
	var w := size.x + 10.0
	var h := size.y + 10.0
	var names := r > LOD_SHIP_NAMES
	var origins: Dictionary[int, Vector2] = {}
	var scales: Dictionary[int, float] = {}
	for sector: SectorState in sim.sectors.values():
		var origin := (_sector_point(sector) - center) * zoom + half
		# Whole sectors off screen are skipped with one lookup per ship.
		if origin.x > -r and origin.y > -r and origin.x < w + r and origin.y < h + r:
			origins[sector.id] = origin
			scales[sector.id] = r / sector.radius
	var tints: Dictionary[StringName, Color] = {}
	var any_filter := filter_faction != &"" or filter_role != &"" or not show_ships or _known.values().has(false)
	var used := 0
	_ship_labels.clear()
	for ship: ShipState in sim.ships.values():
		var sector_id := ship.sector_id
		if ship.docked_at >= 0 or not origins.has(sector_id) or ship.id == sim.player_ship_id:
			continue
		if any_filter and not ship_visible(ship):
			continue
		var k := scales[sector_id]
		var pos := ship.pos
		var p := origins[sector_id] + Vector2(pos.x * k, pos.z * k)
		if p.x < -10.0 or p.y < -10.0 or p.x > w or p.y > h:
			continue
		var faction := ship.owner
		var own := faction == &"player"
		if not tints.has(faction):
			tints[faction] = Color(SimAdapter.faction_color(faction), 1.0 if own else 0.85 if detail else 0.6)
		var color := tints[faction]
		var m := s * 1.35 if own else s
		# Far out every ship is a speck; its class and heading appear when there is room for them.
		var a := p + Vector2(0.0, -m)
		var b := p + Vector2(-m, m)
		var c := p + Vector2(m, m)
		if detail or own:
			var dir := Vector2(ship.vel.x, ship.vel.z)
			dir = dir.normalized() * m if dir.length_squared() > 1.0 else Vector2(0.0, -m)
			var side := Vector2(-dir.y, dir.x)
			if _is_blunt(ship.ship_class):
				# Blunt hull for the workers, dart for the fighters.
				a = p + dir * 1.3 + side * 0.45
				b = p - dir - side * 0.8
				c = p - dir + side * 0.8
				_points[used] = a
				_points[used + 1] = p + dir * 1.3 - side * 0.45
				_points[used + 2] = b
				_colors[used] = color
				_colors[used + 1] = color
				_colors[used + 2] = color
				used += 3
			else:
				a = p + dir * 1.7
				b = p - dir - side * 0.9
				c = p - dir + side * 0.9
		_points[used] = a
		_points[used + 1] = b
		_points[used + 2] = c
		_colors[used] = color
		_colors[used + 1] = color
		_colors[used + 2] = color
		used += 3
		if names or (own and r > LOD_NAMES):
			_ship_label(p, m + 6.0, ship.name, UiTheme.ACCENT if own else Color(UiTheme.TEXT_DIM, 0.8))
	if used == 0:
		return
	while _indices.size() < _points.size():
		_indices.append(_indices.size())
	RenderingServer.canvas_item_add_triangle_array(_live.get_canvas_item(), _indices.slice(0, used), _points.slice(0, used),
		_colors.slice(0, used))


## A ship's name goes where no other name stands, or is left out: hovering still shows it.
func _ship_label(p: Vector2, gap: float, content: String, color: Color) -> void:
	var font := get_theme_default_font()
	var extent := Vector2(font.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL).x, 15.0)
	for spot: Vector2 in [p + Vector2(gap, -7.0), p + Vector2(-gap - extent.x, -7.0), p + Vector2(-extent.x * 0.5, -gap - 15.0), p + Vector2(-extent.x * 0.5, gap)]:
		var rect := Rect2(spot, extent)
		var free := true
		for list: Array[Rect2] in [_taken, _ship_labels]:
			for other in list:
				if other.intersects(rect):
					free = false
					break
			if not free:
				break
		if free:
			_ship_labels.append(rect)
			_live.draw_string(font, spot + Vector2(0, 12), content, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL, color)
			return


func _is_blunt(ship_class: StringName) -> bool:
	if not _blunt.has(ship_class):
		_blunt[ship_class] = GameData.SHIP_CLASSES[ship_class].role in [&"freighter", &"miner"]
	return _blunt[ship_class]


## The needle marks the player, always and on every zoom level.
func _draw_player() -> void:
	var ship := sim.player_ship()
	if ship == null:
		return
	var p := screen_pos(ship.sector_id, ship.pos)
	var dir := (ship.rot * Vector3.FORWARD)
	var d := Vector2(dir.x, dir.z)
	d = d.normalized() if d.length() > 0.05 else Vector2.UP
	var side := Vector2(-d.y, d.x)
	_live.draw_arc(p, 13.0, 0.0, TAU, 32, UiTheme.NEEDLE, 1.5, true)
	_live.draw_colored_polygon(PackedVector2Array([p + d * 9.0, p - d * 6.0 - side * 5.0, p - d * 3.0, p - d * 6.0 + side * 5.0]), Color.WHITE)


func _draw_selection() -> void:
	for id in selected_ships:
		if sim.ships.has(id) and id != sim.player_ship_id:
			_live.draw_arc(screen_pos(sim.ships[id].sector_id, sim.ships[id].pos), 11.0, 0.0, TAU, 28, UiTheme.ACCENT, 1.5, true)
	var place := place_of(selection)
	if not place.is_empty() and selection.kind in [&"ship", &"station", &"gate", &"field"] and selection.id not in selected_ships:
		_live.draw_arc(screen_pos(place.sector_id, place.pos), 13.0, 0.0, TAU, 32, UiTheme.TEXT, 1.5, true)


func _draw_hover() -> void:
	if _hover.is_empty() or _hover.kind == &"sector":
		return
	var place := place_of(_hover)
	if place.is_empty():
		_hover = {}
		return
	var p := screen_pos(place.sector_id, place.pos)
	_live.draw_arc(p, 11.0, 0.0, TAU, 28, Color(UiTheme.TEXT, 0.6), 1.0, true)
	var title := ""
	var sub := ""
	match _hover.kind:
		&"ship":
			var ship := sim.ships[_hover.id]
			title = ship.name
			sub = "%s  ·  %s" % [SimAdapter.faction_name(ship.owner), SimAdapter.task_text(sim, ship)]
		&"station":
			var station := sim.stations[_hover.id]
			title = station.name
			sub = "%s  ·  %s" % [station.def().name, SimAdapter.faction_name(station.owner)]
		&"gate":
			title = "Gate to " + SimAdapter.sector_name(sim, _hover.to)
		&"field":
			title = "%s field" % GameData.ware_name(sim.sectors[_hover.id].resources[_hover.index].ware)
	_card(p + Vector2(18, 12), title, sub)


func _card(at: Vector2, title: String, sub: String) -> void:
	var font := get_theme_default_font()
	var fs := ScreenTheme.FONT_SMALL + 1
	var w := maxf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
		font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL).x) + 20.0
	var h := 42.0 if not sub.is_empty() else 25.0
	at = at.clamp(Vector2(4, 4), size - Vector2(w + 4.0, h + 4.0))
	_live.draw_rect(Rect2(at, Vector2(w, h)), ScreenTheme.HEAD)
	_live.draw_rect(Rect2(at, Vector2(w, h)), UiTheme.LINE_STRONG, false)
	_live.draw_string(font, at + Vector2(10, 17), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)
	_live.draw_string(font, at + Vector2(10, 34), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenTheme.FONT_SMALL, UiTheme.TEXT_DIM)


func _update_routes() -> void:
	_routes_age = 0.0
	_routes.clear()
	var ids := selected_ships.duplicate()
	if selection.get("kind", &"") == &"ship" and selection.id not in ids:
		ids.append(selection.id)
	for id in ids:
		var ship: ShipState = sim.ships.get(id)
		if ship != null and id != sim.player_ship_id:
			var kind: StringName = ship.orders[0].get("type", &"") if not ship.orders.is_empty() else &""
			_routes.append({ship = id, path = SimAdapter.ship_path(sim, ship), dashed = false,
				color = UiTheme.bad() if kind in [&"attack", &"raid"] else UiTheme.ACCENT if ship.owner == &"player" else UiTheme.TEXT_DIM})
	var me := sim.player_ship()
	if me != null and not waypoint.is_empty():
		var goal := waypoint_place()
		_routes.append({ship = me.id, dashed = true, color = UiTheme.TEXT,
			path = SimAdapter.path_to(sim, me.sector_id, me.pos, [{sector = goal.sector_id, pos = goal.pos}] as Array[Dictionary])})


## Current place of the waypoint; it follows a moving ship.
func waypoint_place() -> Dictionary:
	var ship: ShipState = sim.ships.get(waypoint.target_id)
	return {sector_id = ship.sector_id, pos = ship.pos} if ship != null else waypoint


func _draw_route(route: Dictionary) -> void:
	var path: Array[Dictionary] = route.path
	var ship: ShipState = sim.ships.get(route.ship)
	if ship == null or path.size() < 2:
		return
	var from := screen_pos(ship.sector_id, ship.pos)
	for i in range(1, path.size()):
		var to := screen_pos(path[i].sector, path[i].pos)
		if route.dashed:
			_live.draw_dashed_line(from, to, Color(route.color, 0.8), 1.5, 7.0, true, true)
		else:
			_live.draw_line(from, to, Color(route.color, 0.75), 1.5, true)
		from = to
	_live.draw_circle(from, 3.5, route.color, true, -1.0, true)


func _draw_waypoint() -> void:
	if waypoint.is_empty():
		return
	var place := waypoint_place()
	var p := screen_pos(place.sector_id, place.pos)
	_live.draw_line(p, p - Vector2(0, 20), UiTheme.TEXT, 1.5, true)
	_live.draw_colored_polygon(PackedVector2Array([p - Vector2(0, 21), p + Vector2(13, -16), p - Vector2(0, 11)]), UiTheme.TEXT)


func _draw_placing() -> void:
	if not placed_at.is_empty():
		var chosen := screen_pos(placed_at.sector_id, placed_at.pos)
		_live.draw_rect(Rect2(chosen - Vector2(7, 7), Vector2(14, 14)), UiTheme.ACCENT)
		_live.draw_arc(chosen, 16.0, 0.0, TAU, 32, UiTheme.ACCENT, 1.5, true)
	var at := size * 0.5 if _pad_cursor else _mouse
	if not _pad_cursor and not get_global_rect().has_point(get_global_mouse_position()):
		return
	var place := place_at(at)
	if place.is_empty():
		_card(at + Vector2(14, 10), "Choose a place inside a sector", "")
		return
	var near := ""
	var near_d := INF
	for station: StationState in sim.stations_in_sector(place.sector_id):
		var d: float = Vector2(station.pos.x - place.pos.x, station.pos.z - place.pos.z).length()
		if d < near_d:
			near_d = d
			near = station.name
	var problem := SimAdapter.can_build_at(sim, placing, place.sector_id, place.pos)
	_live.draw_rect(Rect2(at - Vector2(7, 7), Vector2(14, 14)), UiTheme.ACCENT if problem.is_empty() else UiTheme.bad(), false, 2.0)
	_card(at + Vector2(14, 10), "%s in %s" % [GameData.STATION_TYPES[placing].name, SimAdapter.sector_name(sim, place.sector_id)],
		problem if not problem.is_empty() else "%s to %s" % [UiKit.distance(near_d), near] if near_d < INF else "No other station here")
