class_name ScreenManager
extends CanvasLayer
## Owns the full-screen pages of the running game (map, station, company, missions, encyclopedia), the
## bar above them and the player's navigation waypoint. Lives in main.tscn as "Screens".
## The galaxy keeps running while a page is open; only the mouse and the keys belong to the page.

signal opened(name: StringName)
signal closed
## The player picked a destination. sector_id is -1 when the waypoint was cleared; target_id is the
## ship or station there, or -1 for a point in space.
signal waypoint_set(sector_id: int, pos: Vector3, target_id: int)
## The player wants to leave the station. Without a listener the simulation is told directly.
signal undock_requested

## id, class, tab title, tooltip. The order is the order of the tabs.
const PAGES: Array[Array] = [
	[&"map", preload("map_screen.gd"), "Map", "Galaxy and sector map, orders for your ships"],
	[&"station", preload("station_screen.gd"), "Station", "Trade, ships and services at a station"],
	[&"company", preload("company_screen.gd"), "Company", "Your money, ships and stations"],
	[&"missions", preload("missions_screen.gd"), "Missions", "Offers and active missions"],
	[&"encyclopedia", preload("encyclopedia_screen.gd"), "Encyclopedia", "Wares, ships, stations and factions"],
]

## {} or {sector_id: int, pos: Vector3, target_id: int}
var waypoint: Dictionary = {}
var current: StringName = &""

var _root := Control.new()
var _host := Control.new()
var _tabs := {}
var _screens: Dictionary[StringName, GameScreen] = {}
var _credits: Label
var _sector: Label
var _clock: Label
var _status: Label
var _hint: Label
var _status_left := 0.0
var _mouse_before := Input.MOUSE_MODE_VISIBLE
var _heard: GalaxySim


func _ready() -> void:
	layer = maxi(layer, 10)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = ScreenTheme.get_theme()
	_root.visible = false
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var back := ColorRect.new()
	back.color = ScreenTheme.BACKDROP
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(back)
	var column := UiKit.vbox(0)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(column)
	column.add_child(_build_top_bar())
	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 6)
	UiKit.expand(margin)
	column.add_child(margin)
	_host.clip_contents = true
	margin.add_child(_host)
	column.add_child(_build_status_line())
	add_child(PriceLog.new())


func _exit_tree() -> void:
	if is_open():
		Input.mouse_mode = _mouse_before


# --- Opening and closing -----------------------------------------------------------------

## Shows a page. Returns false for unknown names, without a game, or for a station page with no station.
func open(page: StringName, args: Dictionary = {}) -> bool:
	if Game.sim == null or not _tabs.has(page):
		return false
	if page == &"station":
		var ship := Game.sim.player_ship()
		args = args.duplicate()
		args.station = args.get("station", ship.docked_at if ship != null else -1)
		if not Game.sim.stations.has(args.station):
			return false
	var was_open := is_open()
	if was_open:
		_screens[current].visible = false
	else:
		_mouse_before = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_listen()
	if not _screens.has(page):
		for entry in PAGES:
			if entry[0] == page:
				var screen: GameScreen = entry[1].new()
				screen.name = String(page).capitalize()
				screen.manager = self
				_screens[page] = screen
				_host.add_child(screen)
	current = page
	_root.visible = true
	set_hint("")
	_screens[page].visible = true
	_screens[page].open(args)
	UiKit.show_tab(_tabs, page)
	_update_bar()
	var focus := _screens[page].first_focus()
	if focus != null:
		focus.grab_focus(true)
	opened.emit(page)
	return true


func close() -> void:
	if not is_open():
		return
	_screens[current].visible = false
	current = &""
	_root.visible = false
	get_viewport().gui_release_focus()
	Input.mouse_mode = _mouse_before
	closed.emit()


func is_open() -> bool:
	return current != &""


func toggle(page: StringName) -> void:
	if current == page:
		close()
	else:
		open(page)


## The page object, e.g. for tests. Null until it was opened once.
func get_screen(page: StringName) -> GameScreen:
	return _screens.get(page)


## Opens the map centred on something: {ship}, {station}, {sector} or {sector, pos}.
func show_on_map(what: Dictionary) -> void:
	open(&"map", {focus = what})


# --- Waypoint and undocking ----------------------------------------------------------------

func set_waypoint(sector_id: int, pos: Vector3, target_id := -1) -> void:
	waypoint = {sector_id = sector_id, pos = pos, target_id = target_id}
	waypoint_set.emit(sector_id, pos, target_id)


func clear_waypoint() -> void:
	waypoint = {}
	waypoint_set.emit(-1, Vector3.ZERO, -1)


func request_undock() -> void:
	close()
	if undock_requested.has_connections():
		undock_requested.emit()
	elif Game.sim != null:
		Game.sim.undock(Game.sim.player_ship_id)


# --- Bars ----------------------------------------------------------------------------------

## A line at the bottom about what just happened. Failures stay longer: they need reading.
func notify(message: String, good := true) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", UiTheme.TEXT if good else UiTheme.warn())
	_status_left = 5.0 if good else 9.0


func status_text() -> String:
	return _status.text


func set_hint(hint: String) -> void:
	_hint.text = hint + ("     " if not hint.is_empty() else "") + "Esc  Close"


func _build_top_bar() -> Control:
	var bar := PanelContainer.new()
	var box := UiTheme.box(UiTheme.PANEL, Color.TRANSPARENT, 0, 0.0)
	box.border_color = UiTheme.LINE
	box.border_width_bottom = 1
	box.content_margin_left = 14.0
	box.content_margin_right = 18.0
	bar.add_theme_stylebox_override("panel", box)
	var row := UiKit.hbox(4)
	bar.add_child(row)
	var items: Array = []
	for entry in PAGES:
		items.append([entry[0], entry[2]])
	_tabs = UiKit.tabs(row, items, func(id: StringName) -> void: _tab_pressed(id))
	var keys := {&"map": GameInput.OPEN_MAP, &"company": GameInput.OPEN_COMPANY, &"missions": GameInput.OPEN_MISSIONS}
	for entry in PAGES:
		var b: Button = _tabs[entry[0]]
		b.tooltip_text = entry[3] + (" (%s)" % _key_name(keys[entry[0]]) if keys.has(entry[0]) else "")
	row.add_child(UiKit.spacer())
	_sector = UiKit.label("", UiTheme.DIM)
	_clock = UiKit.label("", UiTheme.DIM)
	_credits = UiKit.label("", UiTheme.HEADING)
	_credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_credits.custom_minimum_size.x = 130
	for l: Label in [_sector, _clock, _credits]:
		row.add_child(l)
		if l != _credits:
			var gap := Control.new()
			gap.custom_minimum_size.x = 18
			row.add_child(gap)
	return bar


func _build_status_line() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 8)
	var row := UiKit.hbox(20)
	margin.add_child(row)
	_status = UiKit.label()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status)
	_hint = UiKit.label("", UiTheme.DIM)
	_hint.add_theme_font_size_override("font_size", ScreenTheme.FONT_SMALL)
	row.add_child(_hint)
	return margin


func _tab_pressed(page: StringName) -> void:
	if page != current:
		open(page)


func _process(delta: float) -> void:
	if not is_open():
		return
	if Game.sim == null:
		close()
		return
	_status_left -= delta
	if _status_left <= 0.0:
		_status.text = ""
	_update_bar()


func _update_bar() -> void:
	var sim := Game.sim
	var ship := sim.player_ship()
	_credits.text = UiTheme.credits(sim.credits)
	_clock.text = UiKit.clock(sim.time)
	_sector.text = SimAdapter.location(sim, ship) if ship != null else ""
	var docked := ship != null and ship.is_docked()
	_tabs[&"station"].disabled = not docked and current != &"station"
	_tabs[&"station"].tooltip_text = "Trade, ships and services at this station" if docked \
		else "Dock at a station first. On the map you can look into any station's market."


## Messages of the simulation appear in the status line while a page hides the HUD.
func _listen() -> void:
	if _heard == Game.sim:
		return
	if _heard != null:
		_heard.message.disconnect(_on_message)
	_heard = Game.sim
	_heard.message.connect(_on_message)


func _on_message(_category: StringName, content: String) -> void:
	if is_open():
		notify(content)


# --- Input -----------------------------------------------------------------------------------

## Runs after the controls (typing in a search field wins) and before the flight scene, which must
## not see a key while a page is open.
func _shortcut_input(event: InputEvent) -> void:
	var viewport := get_viewport()
	if event.is_pressed() and not event.is_echo():
		for pair: Array in [[GameInput.OPEN_MAP, &"map"], [GameInput.OPEN_COMPANY, &"company"], [GameInput.OPEN_MISSIONS, &"missions"]]:
			if InputMap.has_action(pair[0]) and event.is_action_pressed(pair[0]) and Game.sim != null:
				toggle(pair[1])
				viewport.set_input_as_handled()
				return
	if not is_open():
		return
	if event.is_action_pressed(&"ui_cancel"):
		if not _screens[current].handle_cancel():
			close()
	elif event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		_step_tab(1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1)
	elif event is InputEventKey and event.keycode >= KEY_F1 and event.keycode <= KEY_F12:
		return
	viewport.set_input_as_handled()


func _step_tab(step: int) -> void:
	var ids: Array = _tabs.keys()
	var i := ids.find(current)
	for n in ids.size():
		i = posmod(i + step, ids.size())
		if not _tabs[ids[i]].disabled and open(ids[i]):
			return


static func _key_name(action: StringName) -> String:
	if InputMap.has_action(action):
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
				return OS.get_keycode_string(key)
	return "no key"
